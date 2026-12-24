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
