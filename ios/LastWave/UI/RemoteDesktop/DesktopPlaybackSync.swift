import Foundation
import Observation
import SwiftUI


enum DesktopPlaybackSyncMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case ask
    case followDesktop
    case independent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return "Ask me"
        case .followDesktop: return "Follow desktop"
        case .independent: return "Independent"
        }
    }

    var symbol: String {
        switch self {
        case .ask: return "questionmark.circle.fill"
        case .followDesktop: return "arrow.triangle.2.circlepath"
        case .independent: return "iphone.gen3"
        }
    }

    var detail: String {
        switch self {
        case .ask: return "Ask before syncing playback with LastWave Desktop. Different songs? You decide."
        case .followDesktop: return "Mirror the desktop's song, play/pause and position on this iPhone."
        case .independent: return "Never sync or prompt. This iPhone keeps its own music and output."
        }
    }

    var isFollowing: Bool { self == .followDesktop }
}

enum DesktopPlaybackOutput: String, Codable, Sendable, CaseIterable, Identifiable {
    case phone
    case desktop
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .phone: return "iPhone only"
        case .desktop: return "Desktop only"
        case .both: return "Both devices"
        }
    }

    var symbol: String {
        switch self {
        case .phone: return "iphone"
        case .desktop: return "desktopcomputer"
        case .both: return "hifispeaker.2.fill"
        }
    }

    var detail: String {
        switch self {
        case .phone: return "Pause LastWave Desktop and play through this iPhone's output."
        case .desktop: return "Pause this iPhone and keep the music on the desktop's output."
        case .both: return "Play on both outputs. Use headphones or one output if they are in the same room."
        }
    }
}


struct DesktopSyncTrack: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let artworkUrl: String?
    let durationMs: Int64

    init(id: String, title: String, artist: String, album: String = "", artworkUrl: String? = nil, durationMs: Int64 = 0) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.durationMs = durationMs
    }

    init(track: PlayableTrack) {
        self.init(
            id: "phone:\(track.id)",
            title: track.title,
            artist: track.artist,
            album: track.album ?? "",
            artworkUrl: track.artworkUrl,
            durationMs: track.durationMs ?? 0
        )
    }

    init(companion: CompanionTrack) {
        let artwork = companion.artworkURL?.absoluteString ?? companion.artworkUrl
        self.init(
            id: "desktop:\(Self.normalizeTitle(companion.title))|\(Self.normalizeArtist(companion.artist))",
            title: companion.title,
            artist: companion.artist,
            album: companion.album,
            artworkUrl: artwork.isEmpty ? nil : artwork,
            durationMs: companion.durationMs
        )
    }

    var matchKey: String { "\(Self.normalizeTitle(title))|\(Self.normalizeArtist(artist))" }

    var normalizedTitle: String { Self.normalizeTitle(title) }
    var normalizedArtist: String { Self.normalizeArtist(artist) }

    static func normalizeTitle(_ raw: String) -> String {
        var text = raw.lowercased()
        let junkTokens = [
            "(official video)", "[official video]", "(official audio)", "[official audio]",
            "(lyric video)", "[lyric video]", "(lyrics)", "[lyrics]",
            "(audio)", "[audio]", "(visualizer)", "[visualizer]", "(mv)", "[mv]",
            "(hd)", "[hd]", "(explicit)", "[explicit]"
        ]
        for token in junkTokens {
            text = text.replacingOccurrences(of: token, with: " ")
        }
        if let regex = try? NSRegularExpression(pattern: "[\\(\\[\\{].*?[\\)\\]\\}]", options: []) {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        return clean(text)
    }

    static func normalizeArtist(_ raw: String) -> String {
        var text = raw.lowercased()
        for marker in ["feat.", "feat ", "ft.", " & ", " x "] {
            if let range = text.range(of: marker) {
                text = String(text[..<range.lowerBound])
            }
        }
        if let comma = text.range(of: ",") {
            text = String(text[..<comma.lowerBound])
        }
        return clean(text)
    }

    private static func clean(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
        var cleaned = ""
        for scalar in raw.unicodeScalars {
            if allowed.contains(scalar) {
                cleaned.unicodeScalars.append(scalar)
            } else {
                cleaned.append(" ")
            }
        }
        return cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func matches(_ other: DesktopSyncTrack) -> Bool {
        let titleA = normalizedTitle
        let titleB = other.normalizedTitle
        guard !titleA.isEmpty, !titleB.isEmpty else { return false }
        let titlesMatch = titleA == titleB
            || (min(titleA.count, titleB.count) >= 6 && (titleA.contains(titleB) || titleB.contains(titleA)))
        guard titlesMatch else { return false }
        let artistA = normalizedArtist
        let artistB = other.normalizedArtist
        if artistA.isEmpty || artistB.isEmpty { return true }
        return artistA == artistB || artistA.contains(artistB) || artistB.contains(artistA)
    }
}


enum DesktopSyncPromptKind: Equatable, Sendable {
    case chooseOutput(track: DesktopSyncTrack, desktopIsPlaying: Bool, phoneIsPlaying: Bool)
    case differentTracks(phone: DesktopSyncTrack?, desktop: DesktopSyncTrack, desktopIsPlaying: Bool, phoneIsPlaying: Bool)
    case desktopIdle(phone: DesktopSyncTrack, phoneIsPlaying: Bool)
}

struct DesktopSyncPrompt: Identifiable, Equatable, Sendable {
    let id: String
    let kind: DesktopSyncPromptKind
}


@MainActor
@Observable
final class DesktopPlaybackSyncCoordinator {
    static let shared = DesktopPlaybackSyncCoordinator()

    private enum Keys {
        static let mode = "remote_desktop.playback_sync_mode.v1"
        static let output = "remote_desktop.playback_output.v1"
    }

    var mode: DesktopPlaybackSyncMode {
        didSet {
            guard oldValue != mode else { return }
            defaults.set(mode.rawValue, forKey: Keys.mode)
            if mode != .followDesktop {
                followDesktopActive = false
                pendingFollowKey = nil
            }
            if mode != .ask {
                prompt = nil
                lastPromptID = nil
            } else {
                dismissedPromptKeys.removeAll()
            }
            aheadSince = nil
        }
    }

    private(set) var preferredOutput: DesktopPlaybackOutput
    private(set) var followDesktopActive = false
    private(set) var isTransferring = false
    var prompt: DesktopSyncPrompt?
    private(set) var statusText = "Pair a desktop to sync playback"

    private let defaults = AppGroupSync.shared.defaults
    @ObservationIgnored private weak var appModel: LastWaveAppModel?
    @ObservationIgnored private var dismissedPromptKeys = Set<String>()
    @ObservationIgnored private var pendingFollowKey: String?
    @ObservationIgnored private var lastPromptID: String?
    @ObservationIgnored private var lastDesktopSignature = ""
    @ObservationIgnored private var evaluationTask: Task<Void, Never>?
    @ObservationIgnored private var isApplyingChoice = false
    @ObservationIgnored private var lastFollowActionAt = Date.distantPast
    @ObservationIgnored private var resolvedVideoIds: [String: String] = [:]
    @ObservationIgnored private var aheadSince: Date?
    @ObservationIgnored private var lastAheadSelectAt = Date.distantPast
    @ObservationIgnored private var lastAheadSelectKey = ""

    var needsDesktopPolling: Bool { mode != .independent }

    private init() {
        self.mode = defaults.string(forKey: Keys.mode).flatMap(DesktopPlaybackSyncMode.init(rawValue:)) ?? .ask
        self.preferredOutput = defaults.string(forKey: Keys.output).flatMap(DesktopPlaybackOutput.init(rawValue:)) ?? .both
    }


    func bind(appModel: LastWaveAppModel) {
        self.appModel = appModel
        guard evaluationTask == nil else { return }
        evaluationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.evaluate()
                do {
                    try await Task.sleep(for: .milliseconds(400))
                } catch {
                    break
                }
            }
        }
    }

    func setMode(_ newMode: DesktopPlaybackSyncMode) {
        mode = newMode
    }

    func setPreferredOutput(_ output: DesktopPlaybackOutput) {
        preferredOutput = output
        defaults.set(output.rawValue, forKey: Keys.output)
    }


    func evaluate(force: Bool = false) {
        guard let appModel, !isApplyingChoice, !isTransferring else { return }
        let remote = RemoteDesktopManager.shared
        let phoneState = appModel.playback.state
        let phoneTrack = phoneState.currentTrack.map { DesktopSyncTrack(track: $0) }

        guard remote.isReady, remote.isPaired, remote.isOnline, let snapshot = remote.snapshot else {
            if followDesktopActive {
                statusText = "Waiting for LastWave Desktop"
            } else if !remote.isPaired {
                statusText = "Pair a desktop to sync playback"
            } else if !remote.isReady {
                statusText = "Checking saved desktop pairing..."
            } else {
                statusText = "LastWave Desktop is offline"
            }
            return
        }

        let desktopTrack = snapshot.current.map { DesktopSyncTrack(companion: $0) }
        let desktopSignature = Self.desktopSignature(for: snapshot)
        if desktopSignature != lastDesktopSignature {
            lastDesktopSignature = desktopSignature
            dismissedPromptKeys.removeAll()
            aheadSince = nil
        }

        switch mode {
        case .independent:
            if followDesktopActive { followDesktopActive = false }
            pendingFollowKey = nil
            aheadSince = nil
            statusText = "Independent — this iPhone plays on its own"
            return

        case .followDesktop:
            if let desktopTrack {
                statusText = snapshot.isPlaying ? "Following desktop · \(desktopTrack.title)" : "Following desktop when it plays"
            } else {
                statusText = "Following desktop · waiting for playback"
            }
            follow(
                appModel: appModel,
                snapshot: snapshot,
                phoneTrack: phoneTrack,
                desktopTrack: desktopTrack,
                force: true
            )
            return

        case .ask:
            if followDesktopActive, let desktopTrack, phoneTrack?.matches(desktopTrack) == true {
                statusText = "Synced with desktop · \(desktopTrack.title)"
                follow(
                    appModel: appModel,
                    snapshot: snapshot,
                    phoneTrack: phoneTrack,
                    desktopTrack: desktopTrack,
                    force: true
                )
                return
            }
            if prompt != nil { return }
            if followDesktopActive, pendingFollowKey == nil, phoneState.isPlaying,
               let phoneTrack, let desktopTrack, !phoneTrack.matches(desktopTrack),
               continuePhoneAhead(phoneTrack: phoneTrack, snapshot: snapshot) {
                statusText = "Continuing through the desktop queue"
                return
            }
            guard let desktopTrack else {
                if followDesktopActive {
                    followDesktopActive = false
                    pendingFollowKey = nil
                    aheadSince = nil
                    if let phoneTrack { dismissedPromptKeys.insert("handoff|\(phoneTrack.id)") }
                    statusText = "Synced · desktop is idle"
                } else if phoneState.isPlaying, let phoneTrack {
                    let key = "handoff|\(phoneTrack.id)"
                    if !force, dismissedPromptKeys.contains(key) {
                        statusText = "Playing on this iPhone"
                        return
                    }
                    lastPromptID = key
                    prompt = DesktopSyncPrompt(
                        id: key,
                        kind: .desktopIdle(phone: phoneTrack, phoneIsPlaying: phoneState.isPlaying)
                    )
                    statusText = "Ask before syncing"
                } else {
                    statusText = "Desktop is idle"
                }
                return
            }
            if followDesktopActive,
               pendingFollowKey == nil,
               phoneState.isPlaying,
               phoneTrack?.matches(desktopTrack) != true {
                if let phoneTrack, continuePhoneAhead(phoneTrack: phoneTrack, snapshot: snapshot) {
                    statusText = "Continuing through the desktop queue"
                    return
                }
                followDesktopActive = false
                let takeoverKey = "different|\(phoneTrack?.id ?? "none")|\(desktopTrack.matchKey)"
                dismissedPromptKeys.insert(takeoverKey)
                statusText = "Independent · iPhone playback"
                return
            }
            if let phoneTrack, phoneTrack.matches(desktopTrack) {
                let key = "output|\(desktopTrack.matchKey)"
                if !force, dismissedPromptKeys.contains(key) {
                    if snapshot.isPlaying && !phoneState.isPlaying {
                        statusText = "Playing on LastWave Desktop · \(desktopTrack.title)"
                    } else if phoneState.isPlaying && !snapshot.isPlaying {
                        statusText = "Playing on this iPhone · \(desktopTrack.title)"
                    } else {
                        statusText = "Synced with desktop · \(desktopTrack.title)"
                    }
                    return
                }
                statusText = followDesktopActive ? "Synced with desktop" : "Ask before syncing"
                lastPromptID = key
                prompt = DesktopSyncPrompt(
                    id: key,
                    kind: .chooseOutput(
                        track: desktopTrack,
                        desktopIsPlaying: snapshot.isPlaying,
                        phoneIsPlaying: phoneState.isPlaying
                    )
                )
            } else {
                let key = "different|\(phoneTrack?.id ?? "none")|\(desktopTrack.matchKey)"
                if !force {
                    if dismissedPromptKeys.contains(key) { return }
                    if !snapshot.isPlaying && !phoneState.isPlaying && phoneTrack != nil { return }
                }
                statusText = followDesktopActive ? "Synced with desktop" : "Ask before syncing"
                lastPromptID = key
                prompt = DesktopSyncPrompt(
                    id: key,
                    kind: .differentTracks(
                        phone: phoneTrack,
                        desktop: desktopTrack,
                        desktopIsPlaying: snapshot.isPlaying,
                        phoneIsPlaying: phoneState.isPlaying
                    )
                )
            }
        }
    }

    private static func desktopSignature(for snapshot: CompanionSnapshot) -> String {
        let key = snapshot.current.map { DesktopSyncTrack(companion: $0).matchKey } ?? "idle"
        return [snapshot.session, String(snapshot.currentIndex), key].joined(separator: "|")
    }

    func promptNow() {
        guard appModel != nil, RemoteDesktopManager.shared.isOnline else { return }
        dismissedPromptKeys.removeAll()
        lastDesktopSignature = ""
        prompt = nil
        evaluate(force: true)
    }


    private func follow(
        appModel: LastWaveAppModel,
        snapshot: CompanionSnapshot,
        phoneTrack: DesktopSyncTrack?,
        desktopTrack: DesktopSyncTrack?,
        force: Bool
    ) {
        guard let desktopTrack else { return }
        let key = desktopTrack.matchKey
        let phoneState = appModel.playback.state
        let sameTrack = phoneTrack?.matches(desktopTrack) == true

        guard sameTrack else {
            if pendingFollowKey == nil, phoneState.isPlaying, let phoneTrack,
               continuePhoneAhead(phoneTrack: phoneTrack, snapshot: snapshot) {
                statusText = "Continuing through the desktop queue"
                return
            }
            if !force, followDesktopActive, pendingFollowKey != key, phoneState.isPlaying {
                followDesktopActive = false
                statusText = "Independent"
                return
            }
            if pendingFollowKey == key { return }
            guard snapshot.isPlaying || followDesktopActive || mode == .followDesktop || force else { return }
            pendingFollowKey = key
            followDesktopActive = true
            isTransferring = true
            let handoffSnapshot = snapshot
            Task { @MainActor [weak self, weak appModel] in
                guard let self, let appModel else { return }
                self.isApplyingChoice = true
                defer {
                    self.isApplyingChoice = false
                    self.isTransferring = false
                }
                let error = await self.transferToPhone(
                    appModel: appModel,
                    snapshot: handoffSnapshot,
                    desktopTrack: desktopTrack,
                    phoneTrack: phoneTrack
                )
                self.pendingFollowKey = nil
                if let error {
                    self.followDesktopActive = false
                    self.dismissedPromptKeys.insert("different|\(phoneTrack?.id ?? "none")|\(desktopTrack.matchKey)")
                    self.statusText = "Couldn't continue on this iPhone: \(error)"
                    appModel.showToast("Couldn't play desktop song: \(error)")
                } else {
                    self.statusText = "Synced with desktop · \(desktopTrack.title)"
                    if let loaded = appModel.playback.state.currentTrack {
                        self.dismissedPromptKeys.insert("handoff|phone:\(loaded.id)")
                    }
                }
            }
            return
        }

        pendingFollowKey = nil
        aheadSince = nil

        if snapshot.isPlaying {
            if snapshot.isBuffering { return }
            if !phoneState.isPlaying && !phoneState.isBuffering {
                guard canFollowAct() else { return }
                Task { @MainActor [weak appModel] in await appModel?.playback.togglePlayPause() }
            } else if phoneState.isPlaying && abs(phoneState.positionMs - snapshot.positionMs) > 3_500 {
                guard canFollowAct() else { return }
                let target = snapshot.positionMs
                Task { @MainActor [weak appModel] in await appModel?.playback.seek(toMs: target) }
            }
        } else if phoneState.isPlaying {
            guard canFollowAct() else { return }
            Task { @MainActor [weak appModel] in await appModel?.playback.togglePlayPause() }
        }
    }

    private func canFollowAct() -> Bool {
        let now = Date()
        guard now.timeIntervalSince(lastFollowActionAt) > 1.2 else { return false }
        lastFollowActionAt = now
        return true
    }

    private func continuePhoneAhead(phoneTrack: DesktopSyncTrack, snapshot: CompanionSnapshot) -> Bool {
        let queue = snapshot.queue ?? []
        let currentIndex = snapshot.currentIndex
        guard queue.indices.contains(currentIndex), currentIndex + 1 < queue.count else { return false }
        var matchedIndex: Int?
        for index in (currentIndex + 1)..<queue.count where phoneTrack.matches(DesktopSyncTrack(companion: queue[index])) {
            matchedIndex = index
            break
        }
        guard let matchedIndex else { return false }
        let now = Date()
        if aheadSince == nil { aheadSince = now }
        let selectKey = "\(snapshot.session)|\(snapshot.queueVersion)|\(matchedIndex)"
        if let since = aheadSince, now.timeIntervalSince(since) > 1.2,
           now.timeIntervalSince(lastAheadSelectAt) > 3,
           lastAheadSelectKey != selectKey {
            lastAheadSelectAt = now
            lastAheadSelectKey = selectKey
            RemoteDesktopManager.shared.selectQueueItem(at: matchedIndex)
        }
        return true
    }


    private struct PhoneHandoffPlan {
        let tracks: [PlayableTrack]
        let index: Int
    }

    private func transferToPhone(
        appModel: LastWaveAppModel,
        snapshot: CompanionSnapshot,
        desktopTrack: DesktopSyncTrack,
        phoneTrack: DesktopSyncTrack?
    ) async -> String? {
        let phoneState = appModel.playback.state
        let alreadyLoaded = phoneTrack?.matches(desktopTrack) == true
        if alreadyLoaded {
            if snapshot.isPlaying {
                if !phoneState.isPlaying, !phoneState.isBuffering {
                    await appModel.playback.togglePlayPause()
                    if snapshot.positionMs > 3_500 {
                        await appModel.playback.seek(toMs: snapshot.positionMs)
                    }
                } else if phoneState.isPlaying, abs(phoneState.positionMs - snapshot.positionMs) > 3_500 {
                    await appModel.playback.seek(toMs: snapshot.positionMs)
                }
            } else if phoneState.isPlaying {
                await appModel.playback.togglePlayPause()
            }
            return nil
        }

        if phoneState.isPlaying {
            await appModel.playback.togglePlayPause()
        }

        let candidates = Self.phoneCandidates(from: appModel)
        guard let plan = await buildPhoneHandoffPlan(
            appModel: appModel,
            snapshot: snapshot,
            desktopTrack: desktopTrack,
            candidates: candidates
        ) else {
            return "No matching stream found"
        }
        let currentDuration = plan.tracks[plan.index].durationMs ?? snapshot.durationMs
        let startMs = Self.clampedPosition(snapshot.positionMs, durationMs: currentDuration)
        await appModel.play(tracks: plan.tracks, startIndex: plan.index, source: "LastWave Desktop", startAtMs: startMs)

        let after = appModel.playback.state
        if let error = after.errorMessage, !error.isEmpty {
            resolvedVideoIds.removeValue(forKey: desktopTrack.matchKey)
            return error
        }
        guard let loaded = after.currentTrack, DesktopSyncTrack(track: loaded).matches(desktopTrack) else {
            resolvedVideoIds.removeValue(forKey: desktopTrack.matchKey)
            return "The desktop song couldn't be loaded"
        }
        if !snapshot.isPlaying {
            if appModel.playback.state.isPlaying {
                await appModel.playback.togglePlayPause()
            }
            if startMs > 0 {
                await appModel.playback.seek(toMs: startMs)
            }
        }
        return nil
    }

    private func buildPhoneHandoffPlan(
        appModel: LastWaveAppModel,
        snapshot: CompanionSnapshot,
        desktopTrack: DesktopSyncTrack,
        candidates: [PlayableTrack]
    ) async -> PhoneHandoffPlan? {
        var rawQueue = snapshot.queue ?? []
        if rawQueue.isEmpty, let current = snapshot.current {
            rawQueue = [current]
        }
        if rawQueue.isEmpty {
            rawQueue = [CompanionTrack(
                title: desktopTrack.title,
                artist: desktopTrack.artist,
                album: desktopTrack.album,
                artworkUrl: desktopTrack.artworkUrl ?? "",
                durationMs: desktopTrack.durationMs
            )]
        }
        var currentIndex = snapshot.currentIndex
        if !rawQueue.indices.contains(currentIndex)
            || !DesktopSyncTrack(companion: rawQueue[currentIndex]).matches(desktopTrack) {
            currentIndex = rawQueue.firstIndex(where: { DesktopSyncTrack(companion: $0).matches(desktopTrack) }) ?? 0
        }

        let resolvedCurrent = await resolvePhoneTrack(for: desktopTrack, appModel: appModel, candidates: candidates)

        var tracks: [PlayableTrack] = []
        tracks.reserveCapacity(rawQueue.count)
        for (index, item) in rawQueue.enumerated() {
            let summary = DesktopSyncTrack(companion: item)
            if index == currentIndex, let resolvedCurrent {
                tracks.append(resolvedCurrent)
                continue
            }
            if let known = Self.findKnownTrack(matching: summary, in: candidates) {
                tracks.append(Self.mergedDesktopTrack(summary: summary, source: known))
            } else if let cachedVideoId = resolvedVideoIds[summary.matchKey] {
                tracks.append(PlayableTrack(
                    title: summary.title,
                    artist: summary.artist,
                    album: summary.album.isEmpty ? nil : summary.album,
                    artworkUrl: summary.artworkUrl,
                    videoId: cachedVideoId,
                    durationMs: summary.durationMs > 0 ? summary.durationMs : nil
                ))
            } else {
                tracks.append(PlayableTrack(
                    title: summary.title,
                    artist: summary.artist,
                    album: summary.album.isEmpty ? nil : summary.album,
                    artworkUrl: summary.artworkUrl,
                    durationMs: summary.durationMs > 0 ? summary.durationMs : nil
                ))
            }
        }
        guard tracks.indices.contains(currentIndex) else { return nil }
        return PhoneHandoffPlan(tracks: tracks, index: currentIndex)
    }

    private func resolvePhoneTrack(
        for desktopTrack: DesktopSyncTrack,
        appModel: LastWaveAppModel,
        candidates: [PlayableTrack]
    ) async -> PlayableTrack? {
        if let known = Self.findKnownTrack(matching: desktopTrack, in: candidates) {
            return Self.mergedDesktopTrack(summary: desktopTrack, source: known)
        }
        if let cached = resolvedVideoIds[desktopTrack.matchKey] {
            return PlayableTrack(
                title: desktopTrack.title,
                artist: desktopTrack.artist,
                album: desktopTrack.album.isEmpty ? nil : desktopTrack.album,
                artworkUrl: desktopTrack.artworkUrl,
                videoId: cached,
                durationMs: desktopTrack.durationMs > 0 ? desktopTrack.durationMs : nil
            )
        }
        let query = "\(desktopTrack.title) \(desktopTrack.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty, let hits = try? await appModel.innerTube.search(query: query), !hits.isEmpty {
            let best = hits.max(by: { Self.hitScore($0, wanted: desktopTrack) < Self.hitScore($1, wanted: desktopTrack) })
            if let best, Self.hitScore(best, wanted: desktopTrack) > 0,
               let videoId = best.videoId, !videoId.isEmpty {
                resolvedVideoIds[desktopTrack.matchKey] = videoId
                return PlayableTrack(
                    title: desktopTrack.title,
                    artist: desktopTrack.artist,
                    album: desktopTrack.album.isEmpty ? nil : desktopTrack.album,
                    artworkUrl: desktopTrack.artworkUrl ?? best.artworkUrl,
                    videoId: videoId,
                    durationMs: desktopTrack.durationMs > 0 ? desktopTrack.durationMs : best.durationMs
                )
            }
        }
        return PlayableTrack(
            title: desktopTrack.title,
            artist: desktopTrack.artist,
            album: desktopTrack.album.isEmpty ? nil : desktopTrack.album,
            artworkUrl: desktopTrack.artworkUrl,
            durationMs: desktopTrack.durationMs > 0 ? desktopTrack.durationMs : nil
        )
    }

    private static func phoneCandidates(from appModel: LastWaveAppModel) -> [PlayableTrack] {
        var seen = Set<String>()
        var result: [PlayableTrack] = []
        func add(_ tracks: [PlayableTrack]) {
            for track in tracks where seen.insert(track.id).inserted {
                result.append(track)
            }
        }
        add(appModel.playback.state.queue.items)
        add(appModel.favorites)
        add(appModel.downloads)
        add(appModel.history)
        for playlist in appModel.syncedPlaylists {
            add(playlist.tracks)
        }
        return result
    }

    private static func findKnownTrack(matching desktopTrack: DesktopSyncTrack, in candidates: [PlayableTrack]) -> PlayableTrack? {
        let matches = candidates.filter { DesktopSyncTrack(track: $0).matches(desktopTrack) }
        if let playable = matches.first(where: { $0.videoId?.isEmpty == false || $0.playbackUrl?.isEmpty == false }) {
            return playable
        }
        return matches.first
    }

    private static func mergedDesktopTrack(summary: DesktopSyncTrack, source: PlayableTrack) -> PlayableTrack {
        PlayableTrack(
            title: summary.title.isEmpty ? source.title : summary.title,
            artist: summary.artist.isEmpty ? source.artist : summary.artist,
            album: summary.album.isEmpty ? source.album : summary.album,
            artworkUrl: summary.artworkUrl ?? source.artworkUrl,
            videoId: source.videoId,
            internalTrackId: source.internalTrackId,
            playbackUrl: source.playbackUrl,
            playbackMimeType: source.playbackMimeType,
            durationMs: summary.durationMs > 0 ? summary.durationMs : source.durationMs,
            mediaType: source.mediaType,
            showId: source.showId,
            trackNumber: source.trackNumber,
            isExplicit: source.isExplicit
        )
    }

    private static func hitScore(_ hit: PlayableTrack, wanted: DesktopSyncTrack) -> Int {
        let hitTrack = DesktopSyncTrack(
            id: hit.id,
            title: hit.title,
            artist: hit.artist,
            album: hit.album ?? "",
            artworkUrl: hit.artworkUrl,
            durationMs: hit.durationMs ?? 0
        )
        let wantedTitle = wanted.normalizedTitle
        let hitTitle = hitTrack.normalizedTitle
        guard !wantedTitle.isEmpty, !hitTitle.isEmpty else { return 0 }
        var score = 0
        if wantedTitle == hitTitle {
            score += 6
        } else if min(wantedTitle.count, hitTitle.count) >= 4,
                  wantedTitle.contains(hitTitle) || hitTitle.contains(wantedTitle) {
            score += 3
        } else {
            return 0
        }
        let wantedArtist = wanted.normalizedArtist
        let hitArtist = hitTrack.normalizedArtist
        if !wantedArtist.isEmpty, !hitArtist.isEmpty {
            if wantedArtist == hitArtist {
                score += 3
            } else if wantedArtist.contains(hitArtist) || hitArtist.contains(wantedArtist) {
                score += 2
            } else {
                score -= 1
            }
        }
        if wanted.durationMs > 0, let duration = hit.durationMs, duration > 0,
           abs(wanted.durationMs - duration) < 5_000 {
            score += 2
        }
        return score
    }

    private static func clampedPosition(_ positionMs: Int64, durationMs: Int64) -> Int64 {
        let position = max(0, positionMs)
        guard durationMs > 2_000 else { return durationMs > 0 ? min(position, durationMs) : position }
        return min(position, durationMs - 1_000)
    }


    func dismissPrompt() {
        if let prompt {
            dismissedPromptKeys.insert(prompt.id)
        }
        prompt = nil
        lastPromptID = nil
    }

    func handleSheetDismissed() {
        if let id = lastPromptID ?? prompt?.id {
            dismissedPromptKeys.insert(id)
        }
        if prompt != nil {
            prompt = nil
        }
        lastPromptID = nil
    }

    func chooseOutput(for track: DesktopSyncTrack, output: DesktopPlaybackOutput) {
        let key = "output|\(track.matchKey)"
        dismissedPromptKeys.insert(key)
        prompt = nil
        lastPromptID = nil
        preferredOutput = output
        defaults.set(output.rawValue, forKey: Keys.output)
        guard let appModel else { return }
        let remote = RemoteDesktopManager.shared
        let snapshot = remote.snapshot
        let desktopPosition = snapshot?.positionMs ?? 0
        followDesktopActive = output == .both

        Task { @MainActor [weak self, weak appModel] in
            guard let self, let appModel else { return }
            self.isApplyingChoice = true
            defer { self.isApplyingChoice = false }
            let playback = appModel.playback
            let phonePosition = playback.state.positionMs

            switch output {
            case .phone:
                self.followDesktopActive = false
                if remote.isOnline, snapshot?.isPlaying == true {
                    remote.pause()
                }
                if !playback.state.isPlaying {
                    await playback.togglePlayPause()
                }
                if playback.state.isPlaying, desktopPosition > 0 {
                    await playback.seek(toMs: desktopPosition)
                }
                appModel.showToast("Playing on this iPhone")

            case .desktop:
                self.followDesktopActive = false
                if playback.state.isPlaying {
                    await playback.togglePlayPause()
                }
                if remote.isOnline {
                    if snapshot?.isPlaying != true {
                        remote.play()
                        if phonePosition > 0 {
                            remote.seek(toMs: phonePosition)
                        }
                    }
                }
                appModel.showToast("Playing on LastWave Desktop")

            case .both:
                self.followDesktopActive = true
                if remote.isOnline, snapshot?.isPlaying != true {
                    remote.play()
                }
                if !playback.state.isPlaying {
                    await playback.togglePlayPause()
                }
                let target = desktopPosition > 0 ? desktopPosition : phonePosition
                if target > 0 {
                    await playback.seek(toMs: target)
                    if remote.isOnline {
                        remote.seek(toMs: target)
                    }
                }
                appModel.showToast("Playing on iPhone and Desktop")
            }
        }
    }

    func syncWithDesktopFromPrompt() {
        guard let prompt else { return }
        dismissedPromptKeys.insert(prompt.id)
        self.prompt = nil
        lastPromptID = nil
        pendingFollowKey = nil
        guard let appModel else { return }
        let desktopTrack: DesktopSyncTrack
        switch prompt.kind {
        case .differentTracks(_, let desktop, _, _):
            desktopTrack = desktop
        case .chooseOutput(let track, _, _):
            desktopTrack = track
        case .desktopIdle:
            return
        }
        let remote = RemoteDesktopManager.shared
        let phoneTrack = appModel.playback.state.currentTrack.map { DesktopSyncTrack(track: $0) }
        followDesktopActive = true
        pendingFollowKey = desktopTrack.matchKey
        isTransferring = true

        Task { @MainActor [weak self, weak appModel] in
            guard let self, let appModel else { return }
            self.isApplyingChoice = true
            defer {
                self.isApplyingChoice = false
                self.isTransferring = false
            }
            let error: String?
            if let snapshot = remote.snapshot {
                error = await self.transferToPhone(
                    appModel: appModel,
                    snapshot: snapshot,
                    desktopTrack: desktopTrack,
                    phoneTrack: phoneTrack
                )
            } else {
                error = "LastWave Desktop went offline"
            }
            self.pendingFollowKey = nil
            if let error {
                self.followDesktopActive = false
                let key = "different|\(phoneTrack?.id ?? "none")|\(desktopTrack.matchKey)"
                self.dismissedPromptKeys.insert(key)
                self.statusText = "Couldn't continue on this iPhone: \(error)"
                appModel.showToast("Couldn't play desktop song: \(error)")
            } else {
                self.statusText = "Synced with desktop · \(desktopTrack.title)"
                if let loaded = appModel.playback.state.currentTrack {
                    self.dismissedPromptKeys.insert("handoff|phone:\(loaded.id)")
                }
                appModel.showToast("Continuing on this iPhone")
            }
        }
    }

    func continueOnPhoneNow() {
        guard let appModel else { return }
        let remote = RemoteDesktopManager.shared
        guard remote.isOnline, let snapshot = remote.snapshot, let desktopCurrent = snapshot.current else {
            appModel.showToast("Nothing is loaded on LastWave Desktop")
            return
        }
        let desktopTrack = DesktopSyncTrack(companion: desktopCurrent)
        prompt = nil
        lastPromptID = nil
        dismissedPromptKeys.insert("output|\(desktopTrack.matchKey)")
        followDesktopActive = true
        pendingFollowKey = desktopTrack.matchKey
        isTransferring = true

        Task { @MainActor [weak self, weak appModel] in
            guard let self, let appModel else { return }
            self.isApplyingChoice = true
            defer {
                self.isApplyingChoice = false
                self.isTransferring = false
            }
            let phoneTrack = appModel.playback.state.currentTrack.map { DesktopSyncTrack(track: $0) }
            let error = await self.transferToPhone(
                appModel: appModel,
                snapshot: snapshot,
                desktopTrack: desktopTrack,
                phoneTrack: phoneTrack
            )
            self.pendingFollowKey = nil
            if let error {
                self.followDesktopActive = false
                self.statusText = "Couldn't continue on this iPhone: \(error)"
                appModel.showToast("Couldn't play desktop song: \(error)")
            } else {
                self.statusText = snapshot.isPlaying
                    ? "Continuing on iPhone · \(desktopTrack.title)"
                    : "Ready on iPhone · \(desktopTrack.title)"
                if let loaded = appModel.playback.state.currentTrack {
                    self.dismissedPromptKeys.insert("handoff|phone:\(loaded.id)")
                }
                appModel.showToast("Continuing on this iPhone")
            }
        }
    }

    func continueOnDesktopFromPrompt() {
        prompt = nil
        lastPromptID = nil
        continueOnDesktop()
    }

    func keepOnPhoneFromPrompt() {
        if let prompt {
            dismissedPromptKeys.insert(prompt.id)
        }
        prompt = nil
        lastPromptID = nil
        appModel?.showToast("Keeping playback on this iPhone")
    }

    func continueOnDesktop() {
        guard let appModel else { return }
        let remote = RemoteDesktopManager.shared
        guard remote.isOnline else {
            appModel.showToast("LastWave Desktop is offline")
            return
        }
        guard let track = appModel.playback.state.currentTrack else {
            appModel.showToast("Play something on this iPhone first")
            return
        }
        let positionMs = appModel.playback.state.positionMs
        let wasPlaying = appModel.playback.state.isPlaying
        if mode == .followDesktop {
            mode = .ask
        }
        followDesktopActive = false
        pendingFollowKey = nil
        prompt = nil
        lastPromptID = nil
        let summary = DesktopSyncTrack(track: track)
        dismissedPromptKeys.insert("handoff|\(summary.id)")
        dismissedPromptKeys.insert("output|\(summary.matchKey)")
        statusText = "Moving playback to LastWave Desktop…"
        isTransferring = true

        Task { @MainActor [weak self, weak appModel] in
            guard let self, let appModel else { return }
            defer { self.isTransferring = false }
            let ok = await remote.continuePlaybackOnDesktop(
                track: track,
                positionMs: positionMs,
                shouldPlay: wasPlaying
            )
            if ok {
                if wasPlaying, appModel.playback.state.isPlaying {
                    await appModel.playback.togglePlayPause()
                }
                self.followDesktopActive = false
                self.statusText = wasPlaying
                    ? "Continuing on LastWave Desktop · \(track.title)"
                    : "Ready on LastWave Desktop · \(track.title)"
                if let latest = remote.snapshot, let current = latest.current {
                    let desktopKey = DesktopSyncTrack(companion: current).matchKey
                    self.lastDesktopSignature = Self.desktopSignature(for: latest)
                    self.dismissedPromptKeys.insert("output|\(desktopKey)")
                }
                self.dismissedPromptKeys.insert("handoff|\(summary.id)")
                appModel.showToast("Continuing on LastWave Desktop")
            } else {
                let message = remote.actionError ?? "Try again"
                self.statusText = "Couldn't continue on LastWave Desktop: \(message)"
                if let current = remote.snapshot?.current {
                    let desktopKey = DesktopSyncTrack(companion: current).matchKey
                    self.dismissedPromptKeys.insert("different|\(summary.id)|\(desktopKey)")
                }
                appModel.showToast("Couldn't continue on desktop")
            }
        }
    }

    func keepIndependentFromPrompt() {
        guard let prompt else { return }
        dismissedPromptKeys.insert(prompt.id)
        self.prompt = nil
        lastPromptID = nil
        followDesktopActive = false
        pendingFollowKey = nil
        appModel?.showToast("Keeping this iPhone independent")
    }

    func pauseDesktopFromPrompt() {
        guard let prompt else { return }
        dismissedPromptKeys.insert(prompt.id)
        self.prompt = nil
        lastPromptID = nil
        followDesktopActive = false
        pendingFollowKey = nil
        RemoteDesktopManager.shared.pause()
        appModel?.showToast("Paused LastWave Desktop")
    }
}


struct DesktopPlaybackSyncSheet: View {
    let prompt: DesktopSyncPrompt
    let coordinator: DesktopPlaybackSyncCoordinator

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    var body: some View {
        ZStack {
            AppBackdrop(
                accentColors: appModel.artworkMeshColors.isEmpty ? nil : appModel.artworkMeshColors,
                transitionKey: "desktop-sync-\(prompt.id)"
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SheetHeader(
                        title: headerTitle,
                        subtitle: headerSubtitle,
                        onDismiss: { coordinator.dismissPrompt() }
                    )

                    switch prompt.kind {
                    case .chooseOutput(let track, let desktopIsPlaying, let phoneIsPlaying):
                        outputContent(
                            track: track,
                            desktopIsPlaying: desktopIsPlaying,
                            phoneIsPlaying: phoneIsPlaying
                        )
                    case .differentTracks(let phone, let desktop, let desktopIsPlaying, let phoneIsPlaying):
                        differentContent(
                            phone: phone,
                            desktop: desktop,
                            desktopIsPlaying: desktopIsPlaying,
                            phoneIsPlaying: phoneIsPlaying
                        )
                    case .desktopIdle(let phone, let phoneIsPlaying):
                        desktopIdleContent(phone: phone, phoneIsPlaying: phoneIsPlaying)
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var headerTitle: String {
        switch prompt.kind {
        case .chooseOutput: return "Same Song on Both Devices"
        case .differentTracks(let phone, _, _, _): return phone == nil ? "Continue on This iPhone?" : "Different Songs Playing"
        case .desktopIdle: return "Continue on LastWave Desktop?"
        }
    }

    private var headerSubtitle: String {
        switch prompt.kind {
        case .chooseOutput: return "Pick which output should play"
        case .differentTracks: return "Decide whether to sync with LastWave Desktop"
        case .desktopIdle: return "Hand off this iPhone's playback"
        }
    }


    static func recommendedOutput(desktopIsPlaying: Bool, phoneIsPlaying: Bool) -> DesktopPlaybackOutput {
        if phoneIsPlaying && !desktopIsPlaying { return .phone }
        if desktopIsPlaying && !phoneIsPlaying { return .desktop }
        return .both
    }

    private func outputContent(track: DesktopSyncTrack, desktopIsPlaying: Bool, phoneIsPlaying: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SurfaceCard(cornerRadius: 26, padding: 16, tint: theme.accent) {
                VStack(alignment: .leading, spacing: 12) {
                    trackRow(track)
                    HStack(spacing: 8) {
                        StatusBadge(
                            text: phoneIsPlaying ? "Playing on iPhone" : "Paused on iPhone",
                            symbol: "iphone",
                            tint: phoneIsPlaying ? .green : theme.secondaryText
                        )
                        StatusBadge(
                            text: desktopIsPlaying ? "Playing on Desktop" : "Paused on Desktop",
                            symbol: "desktopcomputer",
                            tint: desktopIsPlaying ? .green : theme.secondaryText
                        )
                    }
                    Text("Both devices have the same song loaded. Choose where it should play — the other device pauses so the music follows your selection.")
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            let recommended = Self.recommendedOutput(
                desktopIsPlaying: desktopIsPlaying,
                phoneIsPlaying: phoneIsPlaying
            )
            let orderedOutputs = [recommended] + DesktopPlaybackOutput.allCases.filter { $0 != recommended }
            ForEach(orderedOutputs) { output in
                Button {
                    coordinator.chooseOutput(for: track, output: output)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: output.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(output.title)
                                    .font(.system(.subheadline, weight: .bold))
                                if output == recommended {
                                    Text("Recommended")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.white.opacity(0.22), in: Capsule())
                                }
                            }
                            Text(output.detail)
                                .font(.system(.caption))
                                .opacity(0.8)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .opacity(0.7)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(LinearGradient(
                                colors: [theme.accent, theme.accentSecondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play on \(output.title)")
                .accessibilityHint(output.detail)
            }

            Button {
                coordinator.dismissPrompt()
            } label: {
                Text("Not now")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
            .accessibilityLabel("Decide later")
        }
    }


    private func differentContent(
        phone: DesktopSyncTrack?,
        desktop: DesktopSyncTrack,
        desktopIsPlaying: Bool,
        phoneIsPlaying: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SurfaceCard(cornerRadius: 26, padding: 16, tint: theme.accent) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("LastWave Desktop", systemImage: "desktopcomputer")
                            .font(.system(.caption, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        trackRow(desktop)
                        StatusBadge(
                            text: desktopIsPlaying ? "Playing on Desktop" : "Paused on Desktop",
                            symbol: desktopIsPlaying ? "waveform" : "pause.fill",
                            tint: desktopIsPlaying ? .green : theme.secondaryText
                        )
                    }

                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("This iPhone", systemImage: "iphone")
                            .font(.system(.caption, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        if let phone {
                            trackRow(phone)
                            StatusBadge(
                                text: phoneIsPlaying ? "Playing on iPhone" : "Paused on iPhone",
                                symbol: phoneIsPlaying ? "waveform" : "pause.fill",
                                tint: phoneIsPlaying ? .green : theme.secondaryText
                            )
                        } else {
                            Text("Nothing playing on this iPhone")
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                }
            }

            Text(phone == nil
                 ? "LastWave Desktop is playing something else. Bring it over to this iPhone and keep both devices in sync?"
                 : "Each device has a different song. Continue the desktop's song on this iPhone, or hand this iPhone's playback over to LastWave Desktop?")
                .font(.system(.footnote, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                coordinator.syncWithDesktopFromPrompt()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: phone == nil ? "iphone" : "arrow.triangle.2.circlepath")
                    Text(phone == nil ? "Play Desktop Song on iPhone" : "Continue Desktop on iPhone")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
            .accessibilityLabel("Continue the desktop song on this iPhone")
            .accessibilityHint("Loads the desktop's current song and queue on this iPhone at the same position and play state")

            if let phone {
                Button {
                    coordinator.continueOnDesktopFromPrompt()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "desktopcomputer")
                        Text("Continue iPhone on Desktop")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
                .accessibilityLabel("Continue \(phone.title) on LastWave Desktop")
                .accessibilityHint("Moves this iPhone's playback to LastWave Desktop at the same position, then pauses the iPhone")
            }

            Button {
                coordinator.keepIndependentFromPrompt()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "iphone.gen3")
                    Text(phone == nil ? "Keep iPhone Independent" : "Keep Both Independent")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
            .accessibilityLabel("Keep this iPhone independent")
            .accessibilityHint("Leaves both devices playing separately and won't ask again for these songs")

            if desktopIsPlaying {
                Button {
                    coordinator.pauseDesktopFromPrompt()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "pause.fill")
                        Text("Pause LastWave Desktop")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCapsuleButtonStyle(tint: .orange))
                .accessibilityLabel("Pause LastWave Desktop and keep this iPhone independent")
            }
        }
    }


    private func desktopIdleContent(phone: DesktopSyncTrack, phoneIsPlaying: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SurfaceCard(cornerRadius: 26, padding: 16, tint: theme.accent) {
                VStack(alignment: .leading, spacing: 10) {
                    Label("This iPhone", systemImage: "iphone")
                        .font(.system(.caption, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                    trackRow(phone)
                    StatusBadge(
                        text: phoneIsPlaying ? "Playing on iPhone" : "Paused on iPhone",
                        symbol: phoneIsPlaying ? "waveform" : "pause.fill",
                        tint: phoneIsPlaying ? .green : theme.secondaryText
                    )
                    HStack(spacing: 8) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                        Text("LastWave Desktop is idle and ready to take over.")
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
            }

            Text("Hand this song off to LastWave Desktop and keep going from the exact same spot. The iPhone pauses once the desktop starts playing.")
                .font(.system(.footnote, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                coordinator.continueOnDesktopFromPrompt()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "desktopcomputer")
                    Text("Continue on LastWave Desktop")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent, prominent: true))
            .accessibilityLabel("Continue \(phone.title) on LastWave Desktop")
            .accessibilityHint("Plays this iPhone's song on LastWave Desktop at the same position and pauses the iPhone")

            Button {
                coordinator.keepOnPhoneFromPrompt()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "iphone.gen3")
                    Text("Keep Playing on iPhone")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
            .accessibilityLabel("Keep playing on this iPhone")
            .accessibilityHint("Playback stays on this iPhone and won't ask again for this song")
        }
    }


    private func trackRow(_ track: DesktopSyncTrack) -> some View {
        HStack(spacing: 12) {
            ArtworkImage(
                url: track.artworkUrl,
                cornerRadius: 14,
                symbol: "music.note",
                size: 52
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)
                Text(track.artist)
                    .font(.system(.caption, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                if !track.album.isEmpty {
                    Text(track.album)
                        .font(.system(.caption2))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
