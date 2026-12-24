import Foundation
import Observation

/// Central @MainActor playback coordinator connecting AudioEngine, MusicHaptics, Addons,
/// InnerTube, Canvas, Lyrics, SponsorBlock, Scrobbler, Discord, Jam, SwiftData, Widgets, and Intents.
@MainActor
@Observable
public final class PlaybackController: PlaybackControllerProtocol {
    public let state = PlaybackState()
    public let lyricsState = LyricsState()
    public let canvasState = CanvasState()
    public let addonsState = AddonRegistryState()
    public let authState = AuthSyncState()

    public let audioEngine: LastWaveAudioEngine
    public let hapticsEngine: MusicHapticsEngine
    private let innerTube: InnerTubeService
    private let addonRegistry: AddonRegistry
    private let lyricsService: LRCLIBService
    private let canvasManager: CanvasMediaManager
    private let scrobbler: LastFMScrobbler
    private let discord: DiscordPresenceService
    private let jam: JamSessionService
    private let appGroup: AppGroupSync
    private let cacheStore: OfflineCacheStore?

    public var preferredQuality: AudioQualityTier = .maxHiRes192
    private var activeSponsorSegments: [SponsorBlockSegment] = []
    private var trackStartedAt: Date?
    private var didScrobbleCurrent = false
    private var syncTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?

    public init(
        audioEngine: LastWaveAudioEngine = LastWaveAudioEngine(),
        hapticsEngine: MusicHapticsEngine = .shared,
        innerTube: InnerTubeService = .shared,
        addonRegistry: AddonRegistry = .shared,
        lyricsService: LRCLIBService = .shared,
        canvasManager: CanvasMediaManager = .shared,
        scrobbler: LastFMScrobbler = .shared,
        discord: DiscordPresenceService = .shared,
        jam: JamSessionService = .shared,
        appGroup: AppGroupSync = .shared,
        cacheStore: OfflineCacheStore? = nil
    ) {
        self.audioEngine = audioEngine
        self.hapticsEngine = hapticsEngine
        self.innerTube = innerTube
        self.addonRegistry = addonRegistry
        self.lyricsService = lyricsService
        self.canvasManager = canvasManager
        self.scrobbler = scrobbler
        self.discord = discord
        self.jam = jam
        self.appGroup = appGroup
        self.cacheStore = cacheStore

        audioEngine.attachHapticsEngine(hapticsEngine)
        audioEngine.onTrackEnded = { [weak self] in
            await self?.skipNext()
        }
        audioEngine.onRemoteCommand = { [weak self] cmd in
            await self?.handleCommand(cmd)
        }
        audioEngine.onSeekCommand = { [weak self] ms in
            await self?.seek(toMs: ms)
        }
        audioEngine.onPlaybackError = { [weak self] message in
            guard let self else { return }
            self.state.isPlaying = false
            self.state.isBuffering = false
            self.state.errorMessage = message
            self.publishWidgetSnapshot()
        }

        PlaybackIntentBridge.shared.registerHandler { [weak self] cmd in
            await self?.handleCommand(cmd)
        }
        startTelemetrySync()
    }

    public func play(tracks: [PlayableTrack], startIndex: Int, sourceLabel: String = "LastWave") async {
        await play(tracks: tracks, startIndex: startIndex, sourceLabel: sourceLabel, startAtMs: 0)
    }

    /// Starts a queue at `startAtMs`. Used by Desktop continuity handoff so the stream opens
    /// directly at the other device's position instead of starting at zero and seeking after.
    public func play(tracks: [PlayableTrack], startIndex: Int, sourceLabel: String, startAtMs: Int64) async {
        guard !tracks.isEmpty, tracks.indices.contains(startIndex) else { return }
        state.queue = QueueState(
            items: tracks,
            currentIndex: startIndex,
            shuffleOrder: Array(tracks.indices),
            shuffleEnabled: state.queue.shuffleEnabled,
            repeatMode: state.queue.repeatMode,
            sourceLabel: sourceLabel,
            isEndlessRadio: false
        )
        await startCurrentTrack(startAtMs: max(0, startAtMs))
    }

    public func enqueueNext(_ track: PlayableTrack) {
        guard !state.queue.items.isEmpty else {
            state.queue.items = [track]
            state.queue.currentIndex = 0
            return
        }
        let insertIndex = min(state.queue.items.count, state.queue.currentIndex + 1)
        state.queue.items.insert(track, at: insertIndex)
    }

    public func enqueueEnd(_ track: PlayableTrack) {
        state.queue.items.append(track)
    }

    public func removeFromQueue(at index: Int) {
        guard state.queue.items.indices.contains(index) else { return }
        state.queue.items.remove(at: index)
        if index < state.queue.currentIndex {
            state.queue.currentIndex -= 1
        }
    }

    public func moveQueueItem(from source: Int, to destination: Int) {
        guard state.queue.items.indices.contains(source),
              destination >= 0, destination <= state.queue.items.count else { return }
        let moved = state.queue.items.remove(at: source)
        let target = destination > source ? destination - 1 : destination
        state.queue.items.insert(moved, at: max(0, min(state.queue.items.count, target)))
    }

    public func togglePlayPause() async {
        if state.isPlaying {
            audioEngine.pause()
            state.isPlaying = false
        } else if audioEngine.hasActiveMedia {
            audioEngine.resume()
            state.isPlaying = audioEngine.isPlaying
        } else if state.currentTrack != nil {
            // Nothing live on the engine (first launch, restored session, or a prior stream failure):
            // resolve and start the current queue item instead of calling play() on an idle deck.
            await startCurrentTrack()
            return
        }
        await broadcastExternalPresence()
        publishWidgetSnapshot()
    }

    public func seek(toMs positionMs: Int64) async {
        audioEngine.seek(toMs: positionMs)
        state.positionMs = positionMs
        await broadcastExternalPresence()
        publishWidgetSnapshot()
    }

    public func skipNext() async {
        guard !state.queue.items.isEmpty else { return }
        if state.queue.repeatMode == .one {
            await seek(toMs: 0)
            return
        }
        let nextIndex = state.queue.currentIndex + 1
        if state.queue.items.indices.contains(nextIndex) {
            state.queue.currentIndex = nextIndex
            await startCurrentTrack()
        } else if state.queue.repeatMode == .all {
            state.queue.currentIndex = 0
            await startCurrentTrack()
        }
    }

    public func skipPrevious() async {
        if state.positionMs > 3_500 {
            await seek(toMs: 0)
            return
        }
        let prevIndex = state.queue.currentIndex - 1
        if state.queue.items.indices.contains(prevIndex) {
            state.queue.currentIndex = prevIndex
            await startCurrentTrack()
        } else {
            await seek(toMs: 0)
        }
    }

    public func toggleShuffle() {
        state.queue.shuffleEnabled.toggle()
        if state.queue.shuffleEnabled {
            var order = Array(state.queue.items.indices)
            order.shuffle()
            state.queue.shuffleOrder = order
        } else {
            state.queue.shuffleOrder = Array(state.queue.items.indices)
        }
    }

    public func cycleRepeatMode() {
        state.queue.repeatMode = state.queue.repeatMode.next
    }

    public func toggleFavoriteCurrent() async {
        guard let track = state.currentTrack else { return }
        state.isFavorite.toggle()
        if let cacheStore {
            try? await cacheStore.upsertTrack(track, isFavorite: state.isFavorite)
        }
        publishWidgetSnapshot()
    }

    public func setSleepTimer(seconds: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        state.sleepTimerRemainingSeconds = seconds
        guard let seconds, seconds > 0 else { return }
        sleepTimerTask = Task { @MainActor [weak self] in
            var remaining = seconds
            while remaining > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                remaining -= 1
                self?.state.sleepTimerRemainingSeconds = remaining
            }
            if !Task.isCancelled, let self {
                self.audioEngine.pause()
                self.state.isPlaying = false
                self.state.sleepTimerRemainingSeconds = nil
                self.publishWidgetSnapshot()
            }
        }
    }

    public func clearError() {
        state.errorMessage = nil
    }

    // MARK: - Track Activation Pipeline

    private func startCurrentTrack(startAtMs: Int64 = 0) async {
        guard let track = state.queue.currentTrack else { return }
        state.currentTrack = track
        state.isBuffering = true
        state.errorMessage = nil
        state.positionMs = max(0, startAtMs)
        state.durationMs = track.durationMs ?? 0
        didScrobbleCurrent = false
        trackStartedAt = Date()
        activeSponsorSegments = []

        if let cacheStore {
            state.isFavorite = (try? await cacheStore.isFavorite(trackId: track.id)) ?? false
            try? await cacheStore.upsertTrack(track, markPlayed: true)
        }

        do {
            let stream = try await resolveBestStream(for: track)
            try await audioEngine.loadAndPlay(stream: stream, track: track, startPositionMs: max(0, startAtMs))
            state.isPlaying = true
            state.isBuffering = false
            state.playingQualityTier = stream.qualityTier
            state.audioSpecs = audioEngine.buildSpecs(for: stream)
            state.outputRouteName = audioEngine.activeRoute?.name ?? "Speaker"

            Task { await scrobbler.updateNowPlaying(track) }
            Task { await fetchSidecarMetadata(for: track) }
            await broadcastExternalPresence()
            publishWidgetSnapshot()
        } catch {
            state.isBuffering = false
            state.isPlaying = false
            state.errorMessage = error.localizedDescription
        }
    }

    private func resolveBestStream(for track: PlayableTrack) async throws -> ResolvedAudioStream {
        // 1. Offline local download takes immediate priority.
        if let cacheStore, let localURL = try? await cacheStore.localFileURL(for: track.id) {
            return ResolvedAudioStream(
                url: localURL,
                mimeType: localURL.pathExtension.lowercased() == "flac" ? "audio/flac" : "audio/mp4",
                codec: localURL.pathExtension.lowercased(),
                qualityTier: .cdLossless,
                sourceName: "Offline Cache",
                isLossless: localURL.pathExtension.lowercased() == "flac"
            )
        }

        // 2. Direct playback URL if already provided (e.g. local file).
        if let rawURL = track.playbackUrl, let url = URL(string: rawURL) {
            return ResolvedAudioStream(
                url: url,
                mimeType: track.playbackMimeType ?? "audio/mp4",
                qualityTier: .youtube,
                sourceName: "Direct"
            )
        }

        // 3. Hi-Res Lossless FLAC addon registry (up to 24-bit/192 kHz).
        if preferredQuality != .youtube,
           let lossless = await addonRegistry.resolveLosslessStream(for: track, preferredQuality: preferredQuality) {
            return lossless
        }

        // 4. InnerTube fallback (iOS-safe AAC/WebM formats).
        if let videoId = track.videoId, !videoId.isEmpty {
            return try await innerTube.resolveStream(videoId: videoId)
        }

        // 5. Search InnerTube by title/artist for imported / desktop-continuity tracks.
        // Rank every hit against the wanted title + artist instead of trusting the first result
        // (search often puts covers, live versions or shorts ahead of the actual song), then
        // try the best few playable candidates.
        let hits = try await innerTube.search(query: "\(track.title) \(track.artist)")
        let ranked = Self.rankSearchHits(hits, title: track.title, artist: track.artist)
        guard !ranked.isEmpty else {
            throw LastWaveError.notFound("No stream found for \(track.title).")
        }
        var lastError: Error?
        for hit in ranked.prefix(3) {
            guard let vid = hit.videoId, !vid.isEmpty else { continue }
            do {
                return try await innerTube.resolveStream(videoId: vid)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? LastWaveError.notFound("No stream found for \(track.title).")
    }

    // MARK: - Search Hit Ranking

    private static func rankSearchHits(_ hits: [PlayableTrack], title: String, artist: String) -> [PlayableTrack] {
        let wantedTitle = normalizeForMatch(title)
        let wantedArtist = normalizeForMatch(artist)
        let scored: [(hit: PlayableTrack, score: Int, order: Int)] = hits.enumerated().compactMap { order, hit -> (hit: PlayableTrack, score: Int, order: Int)? in
            guard let videoId = hit.videoId, !videoId.isEmpty else { return nil }
            let hitTitle = normalizeForMatch(hit.title)
            let hitArtist = normalizeForMatch(hit.artist)
            var score = 0
            if !wantedTitle.isEmpty, !hitTitle.isEmpty {
                if hitTitle == wantedTitle {
                    score += 6
                } else if min(hitTitle.count, wantedTitle.count) >= 4,
                          hitTitle.contains(wantedTitle) || wantedTitle.contains(hitTitle) {
                    score += 3
                } else {
                    return nil
                }
            }
            if !wantedArtist.isEmpty, !hitArtist.isEmpty {
                if hitArtist == wantedArtist {
                    score += 3
                } else if hitArtist.contains(wantedArtist) || wantedArtist.contains(hitArtist) {
                    score += 2
                } else {
                    score -= 2
                }
            }
            return (hit, score, order)
        }
        let sorted = scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.order < rhs.order
        }
        var seen = Set<String>()
        var result: [PlayableTrack] = []
        for entry in sorted {
            guard let videoId = entry.hit.videoId, seen.insert(videoId).inserted else { continue }
            result.append(entry.hit)
        }
        return result
    }

    private static func normalizeForMatch(_ raw: String) -> String {
        var text = raw.lowercased()
        for token in ["(official video)", "[official video]", "(official audio)", "[official audio]",
                      "(lyric video)", "[lyric video]", "(lyrics)", "[lyrics]", "(audio)", "[audio]",
                      "(visualizer)", "[visualizer]", "(mv)", "[mv]", "(hd)", "[hd]", "(explicit)", "[explicit]"] {
            text = text.replacingOccurrences(of: token, with: " ")
        }
        if let regex = try? NSRegularExpression(pattern: "[\\(\\[\\{].*?[\\)\\]\\}]", options: []) {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        for marker in ["feat.", "feat ", "ft.", " & ", " x "] {
            if let range = text.range(of: marker) {
                text = String(text[..<range.lowerBound])
            }
        }
        let allowed = CharacterSet.alphanumerics
        var cleaned = ""
        for scalar in text.unicodeScalars {
            if allowed.contains(scalar) {
                cleaned.unicodeScalars.append(scalar)
            } else {
                cleaned.append(" ")
            }
        }
        return cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func fetchSidecarMetadata(for track: PlayableTrack) async {
        // Lyrics
        lyricsState.isLoading = true
        let lyrics = await lyricsService.fetchLyrics(for: track, preferredLanguage: lyricsState.translationLanguage)
        lyricsState.current = lyrics
        lyricsState.isLoading = false

        // Canvas + App Group keyframe
        if canvasState.isEnabled {
            let canvas = await canvasManager.resolveCanvas(for: track)
            canvasState.current = canvas
            canvasState.isMutedLoopReady = canvas != nil
            if let canvas, let kf = await canvasManager.cacheKeyframe(from: canvas, for: track.id) {
                canvasState.localKeyframePath = kf.path
                publishWidgetSnapshot()
            }
        }

        // SponsorBlock
        if addonsState.sponsorBlockEnabled, let videoId = track.videoId {
            activeSponsorSegments = await addonRegistry.fetchSponsorBlockSegments(videoId: videoId)
        }
    }

    private func startTelemetrySync() {
        syncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                self.state.positionMs = self.audioEngine.currentPositionMs
                if self.audioEngine.durationMs > 0 {
                    self.state.durationMs = self.audioEngine.durationMs
                }
                self.state.isPlaying = self.audioEngine.isPlaying
                self.state.outputRouteName = self.audioEngine.activeRoute?.name ?? "Speaker"

                // SponsorBlock auto-skip
                if self.addonsState.sponsorBlockEnabled, self.state.isPlaying {
                    let posSec = Double(self.state.positionMs) / 1000.0
                    if let seg = self.activeSponsorSegments.first(where: {
                        self.addonsState.enabledSponsorCategories.contains($0.category)
                        && posSec >= $0.startTimeSeconds && posSec < $0.endTimeSeconds - 0.5
                    }) {
                        await self.seek(toMs: Int64(seg.endTimeSeconds * 1000))
                    }
                }

                // Active lyrics line highlight
                if let lines = self.lyricsState.current?.lines, !lines.isEmpty {
                    let pos = self.state.positionMs
                    self.lyricsState.activeLineIndex = lines.lastIndex(where: { $0.startMs <= pos })
                }

                // Last.fm scrobble threshold (>= 50% or >= 240s)
                if !self.didScrobbleCurrent,
                   let track = self.state.currentTrack,
                   let started = self.trackStartedAt,
                   self.state.durationMs > 30_000 {
                    let playedEnough = self.state.positionMs >= min(self.state.durationMs / 2, 240_000)
                    if playedEnough {
                        self.didScrobbleCurrent = true
                        Task { await self.scrobbler.scrobble(track, startedAt: started) }
                    }
                }

                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func handleCommand(_ command: PendingIntentCommand) async {
        switch command {
        case .playPause:
            await togglePlayPause()
        case .nextTrack:
            await skipNext()
        case .previousTrack:
            await skipPrevious()
        case .toggleFavorite:
            await toggleFavoriteCurrent()
        case .toggleMusicHaptics:
            hapticsEngine.toggle()
            publishWidgetSnapshot()
        }
    }

    private func broadcastExternalPresence() async {
        if authState.discordEnabled {
            await discord.updatePresence(track: state.currentTrack, isPlaying: state.isPlaying, positionMs: state.positionMs)
        }
        if authState.jamRoomCode != nil {
            await jam.broadcastState(track: state.currentTrack, positionMs: state.positionMs, isPlaying: state.isPlaying)
        }
    }

    private func publishWidgetSnapshot() {
        let snapshot = WidgetSnapshot(
            trackId: state.currentTrack?.id,
            title: state.currentTrack?.title ?? "Not Playing",
            artist: state.currentTrack?.artist ?? "LastWave",
            artworkUrl: state.currentTrack?.artworkUrl,
            keyframeRelativePath: canvasState.localKeyframePath != nil ? AppGroupKeys.canvasKeyframeFile : nil,
            isPlaying: state.isPlaying,
            isFavorite: state.isFavorite,
            isHapticsEnabled: hapticsEngine.state.config.enabled,
            positionMs: state.positionMs,
            durationMs: state.durationMs,
            qualityBadge: state.playingQualityTier?.displayName
        )
        appGroup.saveSnapshot(snapshot)
    }
}
