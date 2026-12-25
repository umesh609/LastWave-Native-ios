import Foundation
import Observation
import SwiftUI

/// App-side controller for the LastWave Desktop LAN companion.
///
/// Transport lives in `CompanionClient` (HTTPS on desktop port 47457, certificate-pinned using the
/// fingerprint embedded in the pairing QR code). Polls `/v1/state` while the Remote Desktop screen is visible.
@MainActor
@Observable
final class RemoteDesktopManager {
    static let shared = RemoteDesktopManager()

    // MARK: State

    private(set) var isReady = false
    private(set) var isPairing = false
    private(set) var isOnline = false
    private(set) var isCommanding = false
    private(set) var isSearching = false
    private(set) var hasSearched = false
    private(set) var isSyncingLibrary = false
    private(set) var librarySyncComplete = false
    private(set) var isTransferringToDesktop = false
    private(set) var address: String?
    private(set) var snapshot: CompanionSnapshot?
    private(set) var searchResults: [CompanionSearchTrack] = []
    var connectionError: String?
    var actionError: String?
    /// Set by `RemoteDesktopView` while it is on screen so background polling can slow down.
    var isRemoteScreenVisible = false

    var isPaired: Bool { address != nil }
    var canControl: Bool { isOnline && !isCommanding }

    // MARK: Private

    private let credentialStore = KeychainStore(service: "com.lastwave.ios.desktop-companion")
    private let credentialsKey = "desktop-companion.credentials.v1"
    private var client: CompanionClient?
    private var isRefreshing = false
    private var monitorTask: Task<Void, Never>?
    private var queuedCommands: [[String: Any]] = []

    private init() {}

    // MARK: Lifecycle

    func prepare() async {
        guard !isReady else { return }
        defer { isReady = true }
        guard let data = await credentialStore.data(forKey: credentialsKey),
              let credentials = try? JSONDecoder().decode(CompanionCredentials.self, from: data) else {
            return
        }
        activate(credentials)
    }

    /// Starts the app-lifetime polling loop once. It refreshes every second while the Remote
    /// Desktop screen is open, every two seconds while desktop playback sync is enabled, and
    /// stays idle otherwise. Pairing triggers its own immediate refresh.
    func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { @MainActor [weak self] in
            await self?.monitorLoop()
        }
    }

    private func monitorLoop() async {
        await prepare()
        while !Task.isCancelled {
            let visible = isRemoteScreenVisible
            let wantsSync = DesktopPlaybackSyncCoordinator.shared.needsDesktopPolling
            var delay: Duration = .seconds(3)
            if client == nil {
                delay = .seconds(3)
            } else if visible {
                await refresh()
                delay = (address != nil && !isOnline) ? .seconds(2) : .seconds(1)
            } else if wantsSync {
                await refresh()
                delay = (address != nil && !isOnline) ? .seconds(4) : .seconds(2)
            } else {
                delay = .seconds(6)
            }
            do {
                try await Task.sleep(for: delay)
            } catch {
                break
            }
        }
    }

    private func activate(_ credentials: CompanionCredentials) {
        do {
            let client = try CompanionClient(endpoint: credentials.endpoint, token: credentials.token)
            self.client?.invalidate()
            self.client = client
            address = credentials.endpoint.displayAddress
            snapshot = nil
            isOnline = false
            connectionError = nil
            queuedCommands.removeAll()
        } catch {
            actionError = "The saved desktop pairing couldn't be read. Pair again."
        }
    }

    // MARK: Pairing

    func pair(code: String) async {
        guard !isPairing else { return }
        guard let invite = CompanionInvite.parse(code) else {
            actionError = CompanionClientError.invalidInvite.errorDescription
            return
        }
        isPairing = true
        actionError = nil
        connectionError = nil

        let pairingClient: CompanionClient
        do {
            pairingClient = try CompanionClient(endpoint: invite.endpoint)
        } catch {
            isPairing = false
            actionError = Self.message(for: error)
            return
        }

        do {
            let token = try await pairingClient.pair(ticket: invite.ticket)
            let authedClient = try CompanionClient(endpoint: invite.endpoint, token: token)
            pairingClient.invalidate()
            if let data = try? JSONEncoder().encode(CompanionCredentials(endpoint: invite.endpoint, token: token)) {
                try? await credentialStore.setData(data, forKey: credentialsKey)
            }
            self.client?.invalidate()
            self.client = authedClient
            address = invite.endpoint.displayAddress
            snapshot = nil
            searchResults = []
            hasSearched = false
            isOnline = false
            librarySyncComplete = false
            await refresh()
        } catch {
            pairingClient.invalidate()
            actionError = Self.pairingMessage(for: error)
        }
        isPairing = false
    }

    /// Removes the paired desktop and its token from the keychain.
    func forget() {
        client?.invalidate()
        client = nil
        address = nil
        snapshot = nil
        isOnline = false
        isCommanding = false
        isSearching = false
        hasSearched = false
        searchResults = []
        librarySyncComplete = false
        connectionError = nil
        queuedCommands.removeAll()
        let store = credentialStore
        let key = credentialsKey
        Task {
            await store.removeValue(forKey: key)
        }
    }

    private func handleRevocation() {
        forget()
        actionError = "LastWave Desktop revoked this phone's pairing. Pair again from Desktop → Settings → Desktop remote."
    }

    // MARK: Polling

    /// Manual retry for the connection banner; normal polling runs from `monitor()`.
    func refreshNow() async {
        await refresh()
    }

    private func refresh() async {
        guard let client, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let next = try await client.snapshot(previous: snapshot)
            guard self.client === client else { return }
            snapshot = next
            isOnline = true
            connectionError = nil
        } catch {
            if Task.isCancelled { return }
            guard self.client === client else { return }
            if let clientError = error as? CompanionClientError, case .httpStatus(401) = clientError {
                handleRevocation()
                return
            }
            isOnline = false
            connectionError = Self.message(for: error)
        }
    }

    // MARK: Remote Commands

    func togglePlayPause() {
        guard let snapshot else { return }
        sendCommand(["action": snapshot.isPlaying ? "pause" : "play"])
    }

    func play() {
        sendCommand(["action": "play"])
    }

    func pause() {
        sendCommand(["action": "pause"])
    }

    func previous() {
        sendCommand(["action": "previous"])
    }

    func next() {
        sendCommand(["action": "next"])
    }

    func seek(toMs positionMs: Int64) {
        sendCommand(["action": "seek", "positionMs": max(0, positionMs)])
    }

    func setVolume(_ volume: Double) {
        sendCommand(["action": "volume", "volume": min(max(volume, 0), 1)])
    }

    func selectQueueItem(at index: Int) {
        guard let snapshot, index >= 0 else { return }
        sendCommand([
            "action": "select",
            "index": index,
            "queueVersion": snapshot.queueVersion,
            "session": snapshot.session
        ])
    }

    func addSearchResult(_ track: CompanionSearchTrack) {
        sendCommand(["action": "add", "id": track.id])
    }

    // MARK: Continuity Handoff (iPhone → Desktop)

    /// Transfers the iPhone's current playback to LastWave Desktop using the companion's own
    /// command semantics: search → add → select → play/pause → seek. Waits for the desktop to
    /// load the selected stream before seeking so the position lands on the new player.
    @discardableResult
    func continuePlaybackOnDesktop(track: PlayableTrack, positionMs: Int64, shouldPlay: Bool) async -> Bool {
        guard let client, isOnline, !isTransferringToDesktop else { return false }
        isTransferringToDesktop = true
        actionError = nil
        defer { isTransferringToDesktop = false }
        do {
            let results = try await client.search(query: Self.desktopSearchQuery(for: track))
            guard let match = Self.bestDesktopMatch(for: track, in: results) else {
                actionError = "LastWave Desktop couldn't find “\(track.title)” in YouTube Music."
                return false
            }

            let before = try await client.snapshot(previous: nil)
            guard self.client === client else { return false }
            snapshot = before
            let beforeCount = before.queue?.count ?? 0

            try await client.sendCommand(body: try Self.commandBody(["action": "add", "id": match.id]))

            // Wait for the desktop queue to include the added track and capture its new version.
            var queued: CompanionSnapshot?
            var addedIndex: Int?
            for _ in 0..<40 {
                if Task.isCancelled { return false }
                try await Task.sleep(for: .milliseconds(120))
                let next = try await client.snapshot(previous: nil)
                guard self.client === client else { return false }
                self.snapshot = next
                if let queue = next.queue, queue.count > beforeCount,
                   let index = Self.indexOfAddedTrack(match, in: queue) {
                    queued = next
                    addedIndex = index
                    break
                }
            }
            guard let queued, let addedIndex else {
                actionError = "LastWave Desktop didn't add the track to its queue. Try again."
                return false
            }

            try await client.sendCommand(body: try Self.commandBody([
                "action": "select",
                "index": addedIndex,
                "queueVersion": queued.queueVersion,
                "session": queued.session
            ]))

            // Wait until the desktop has selected the added track as its current item.
            var selected = queued
            var didSelect = false
            for _ in 0..<40 {
                if Task.isCancelled { return false }
                try await Task.sleep(for: .milliseconds(150))
                let next = try await client.snapshot(previous: nil)
                guard self.client === client else { return false }
                self.snapshot = next
                if next.session == queued.session, next.currentIndex == addedIndex,
                   let current = next.current, Self.track(current, matches: match) {
                    selected = next
                    didSelect = true
                    break
                }
            }
            guard didSelect else {
                actionError = "LastWave Desktop couldn't switch to “\(track.title)”. Try again."
                return false
            }

            if shouldPlay {
                if !selected.isPlaying || selected.isBuffering {
                    try await client.sendCommand(body: try Self.commandBody(["action": "play"]))
                }
            } else if selected.isPlaying {
                try await client.sendCommand(body: try Self.commandBody(["action": "pause"]))
            }

            // Wait for the desktop player to finish opening the stream so a seek lands on the
            // new player instead of the previous one.
            if shouldPlay {
                for _ in 0..<50 {
                    if Task.isCancelled { return false }
                    try await Task.sleep(for: .milliseconds(150))
                    let next = try await client.snapshot(previous: nil)
                    guard self.client === client else { return false }
                    self.snapshot = next
                    if next.isPlaying, !next.isBuffering { break }
                }
            }

            let durationMs = selected.durationMs > 0 ? selected.durationMs : match.durationMs
            let targetMs = Self.clampedPosition(positionMs, durationMs: durationMs)
            if targetMs > 500 {
                for attempt in 0..<2 {
                    try await client.sendCommand(body: try Self.commandBody(["action": "seek", "positionMs": targetMs]))
                    try await Task.sleep(for: .milliseconds(350))
                    let next = try await client.snapshot(previous: nil)
                    guard self.client === client else { return false }
                    self.snapshot = next
                    if abs(next.positionMs - targetMs) < 2_500 { break }
                    if attempt == 1 { break }
                }
            }

            return true
        } catch {
            if Task.isCancelled { return false }
            if let clientError = error as? CompanionClientError {
                switch clientError {
                case .httpStatus(401):
                    handleRevocation()
                case .httpStatus(409):
                    actionError = "LastWave Desktop changed its queue before the handoff arrived. Try again."
                default:
                    actionError = Self.message(for: error)
                }
            } else {
                actionError = Self.message(for: error)
            }
            return false
        }
    }

    private static func desktopSearchQuery(for track: PlayableTrack) -> String {
        let raw = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        var bytes = 0
        for character in raw {
            let size = String(character).utf8.count
            if bytes + size > 300 { break }
            result.append(character)
            bytes += size
        }
        return result.isEmpty ? track.title : result
    }

    private static func bestDesktopMatch(for track: PlayableTrack, in results: [CompanionSearchTrack]) -> CompanionSearchTrack? {
        guard !results.isEmpty else { return nil }
        let wanted = DesktopSyncTrack(track: track)
        var best: (track: CompanionSearchTrack, score: Int)?
        for candidate in results {
            let summary = DesktopSyncTrack(
                id: candidate.id,
                title: candidate.title,
                artist: candidate.artist,
                album: candidate.album,
                durationMs: candidate.durationMs
            )
            guard wanted.matches(summary) else { continue }
            var score = wanted.normalizedTitle == summary.normalizedTitle ? 6 : 3
            if !wanted.normalizedArtist.isEmpty {
                score += wanted.normalizedArtist == summary.normalizedArtist ? 3 : 1
            }
            if let wantedDuration = track.durationMs, wantedDuration > 0, candidate.durationMs > 0,
               abs(wantedDuration - candidate.durationMs) < 5_000 {
                score += 2
            }
            if score > (best?.score ?? -1) {
                best = (candidate, score)
            }
        }
        return best?.track ?? results.first
    }

    private static func indexOfAddedTrack(_ match: CompanionSearchTrack, in queue: [CompanionTrack]) -> Int? {
        let summary = DesktopSyncTrack(companion: match.asTrack)
        for index in stride(from: queue.count - 1, through: 0, by: -1) {
            let candidate = queue[index]
            if DesktopSyncTrack(companion: candidate).matches(summary)
                || (candidate.title == match.title && candidate.artist == match.artist) {
                return index
            }
        }
        return nil
    }

    private static func track(_ current: CompanionTrack, matches match: CompanionSearchTrack) -> Bool {
        DesktopSyncTrack(companion: current).matches(DesktopSyncTrack(companion: match.asTrack))
            || (current.title == match.title && current.artist == match.artist)
    }

    private static func clampedPosition(_ positionMs: Int64, durationMs: Int64) -> Int64 {
        let position = max(0, positionMs)
        guard durationMs > 2_000 else { return durationMs > 0 ? min(position, durationMs) : position }
        return min(position, durationMs - 1_000)
    }

    private static func commandBody(_ payload: [String: Any]) throws -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw CompanionClientError.invalidResponse
        }
    }

    private func sendCommand(_ payload: [String: Any]) {
        guard isOnline else { return }
        guard !isCommanding else {
            // Commands such as "play" followed immediately by "seek" are queued instead of dropped.
            if queuedCommands.count < 8 {
                queuedCommands.append(payload)
            }
            return
        }
        guard let client, let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        isCommanding = true
        actionError = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isCommanding = false
                if self.client === client {
                    self.drainQueuedCommands()
                } else {
                    self.queuedCommands.removeAll()
                }
            }
            do {
                try await client.sendCommand(body: body)
                guard self.client === client else { return }
                await self.refresh()
            } catch {
                if Task.isCancelled { return }
                guard self.client === client else { return }
                if let clientError = error as? CompanionClientError, case .httpStatus(409) = clientError {
                    await self.refresh()
                    self.actionError = "The desktop queue changed before the command arrived. Showing the latest state."
                } else {
                    self.fail(client: client, error: error)
                }
            }
        }
    }

    private func drainQueuedCommands() {
        guard isOnline, client != nil, !queuedCommands.isEmpty else {
            queuedCommands.removeAll()
            return
        }
        let next = queuedCommands.removeFirst()
        sendCommand(next)
    }

    private func fail(client: CompanionClient, error: Error) {
        guard self.client === client else { return }
        if let clientError = error as? CompanionClientError, case .httpStatus(401) = clientError {
            handleRevocation()
            return
        }
        isOnline = false
        actionError = Self.message(for: error)
    }

    // MARK: Search

    func search(query: String) async {
        let terms = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client, isOnline, !terms.isEmpty, !isSearching else { return }
        isSearching = true
        actionError = nil
        searchResults = []
        hasSearched = false
        defer { isSearching = false }
        do {
            let results = try await client.search(query: terms)
            guard self.client === client, !Task.isCancelled else { return }
            searchResults = results
            hasSearched = true
        } catch {
            if Task.isCancelled { return }
            guard self.client === client else { return }
            if let clientError = error as? CompanionClientError, case .httpStatus(401) = clientError {
                handleRevocation()
            } else {
                actionError = Self.message(for: error)
            }
        }
    }

    func suggestions(for query: String) async -> [CompanionSuggestion] {
        let terms = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client, isOnline, !terms.isEmpty else { return [] }
        return (try? await client.suggestions(query: terms)) ?? []
    }

    // MARK: Library Sync

    func syncLibrary(with appModel: LastWaveAppModel) async {
        guard let client, isOnline, snapshot?.librarySyncEnabled == true, !isSyncingLibrary else { return }
        isSyncingLibrary = true
        librarySyncComplete = false
        actionError = nil
        defer { isSyncingLibrary = false }
        do {
            let local = CompanionLibraryBridge.exportSnapshot(from: appModel)
            let remote = try await client.syncLibrary(local)
            guard self.client === client, !Task.isCancelled else { return }
            await CompanionLibraryBridge.merge(remote, into: appModel)
            guard self.client === client else { return }
            librarySyncComplete = true
            appModel.showToast("Desktop library synced")
        } catch {
            if Task.isCancelled { return }
            guard self.client === client else { return }
            if let clientError = error as? CompanionClientError {
                switch clientError {
                case .httpStatus(401):
                    handleRevocation()
                case .httpStatus(403):
                    actionError = "Library sync is turned off in LastWave Desktop settings."
                case .bodyTooLarge, .libraryTooLarge:
                    actionError = "The library is too large to sync with the desktop."
                default:
                    actionError = Self.message(for: error)
                }
            } else {
                actionError = Self.message(for: error)
            }
        }
    }

    // MARK: Messages

    static func message(for error: Error) -> String {
        if let clientError = error as? CompanionClientError {
            return clientError.errorDescription ?? "Something went wrong talking to LastWave Desktop."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
                 .networkConnectionLost, .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
                return "Couldn't reach LastWave Desktop. Make sure it's open, LAN remote control is enabled, and both devices are on the same Wi-Fi network."
            default:
                return "Couldn't reach LastWave Desktop. \(urlError.localizedDescription)"
            }
        }
        return error.localizedDescription
    }

    private static func pairingMessage(for error: Error) -> String {
        if let clientError = error as? CompanionClientError {
            switch clientError {
            case .httpStatus(401):
                return "This pairing code expired or was already used. Generate a fresh QR code in LastWave Desktop."
            case .httpStatus(403):
                return "LastWave Desktop didn't accept the pairing from this network. Make sure both devices are on the same Wi-Fi network."
            default:
                return clientError.errorDescription ?? message(for: error)
            }
        }
        return message(for: error)
    }
}
