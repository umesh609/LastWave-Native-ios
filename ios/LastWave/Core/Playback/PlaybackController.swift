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

    public var preferredQuality: AudioQualityTier = .maxHiRes192 {
        didSet {
            appGroup.defaults.set(preferredQuality.rawValue, forKey: Self.preferredQualityKey)
        }
    }
    /// Called whenever queue/transport state changes so the app can persist the session.
    @ObservationIgnored public var onSessionChanged: (@MainActor () -> Void)?
    private static let preferredQualityKey = "audio.preferred_quality.v1"
    private var activeSponsorSegments: [SponsorBlockSegment] = []
    private var trackStartedAt: Date?
    private var didScrobbleCurrent = false
    private var syncTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?
    private var canvasLoadTask: Task<Void, Never>?
    private var canvasLoadTrackId: String?
    private var playRequestToken: Int = 0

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

        if let savedRaw = appGroup.defaults.object(forKey: Self.preferredQualityKey) as? Int,
           let saved = AudioQualityTier(rawValue: savedRaw) {
            self.preferredQuality = saved
        }

        audioEngine.attachHapticsEngine(hapticsEngine)
        audioEngine.onTrackEnded = { [weak self] in
            await self?.handleTrackEnded()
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
            self.notifySessionChanged()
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
        defer { notifySessionChanged() }
        let shuffleEnabled = state.queue.shuffleEnabled
        let order = shuffleEnabled
            ? Self.makeShuffleOrder(count: tracks.count, startingAt: startIndex)
            : Array(tracks.indices)
        state.queue = QueueState(
            items: tracks,
            currentIndex: startIndex,
            shuffleOrder: order,
            shuffleEnabled: shuffleEnabled,
            repeatMode: state.queue.repeatMode,
            sourceLabel: sourceLabel,
            isEndlessRadio: false
        )
        await startCurrentTrack(startAtMs: max(0, startAtMs))
    }

    public func enqueueNext(_ track: PlayableTrack) {
        defer { notifySessionChanged() }
        guard !state.queue.items.isEmpty else {
            state.queue.items = [track]
            state.queue.currentIndex = 0
            state.queue.shuffleOrder = [0]
            return
        }
        let shuffleEnabled = state.queue.shuffleEnabled
        let oldOrder = shuffleEnabled ? normalizedShuffleOrder() : []
        let oldCurrent = state.queue.currentIndex
        let insertIndex = min(state.queue.items.count, oldCurrent + 1)
        state.queue.items.insert(track, at: insertIndex)
        if shuffleEnabled {
            var mapped = oldOrder.map { $0 >= insertIndex ? $0 + 1 : $0 }
            if let pos = mapped.firstIndex(of: oldCurrent) {
                mapped.insert(insertIndex, at: pos + 1)
            } else {
                mapped.append(insertIndex)
            }
            state.queue.shuffleOrder = mapped
        } else {
            state.queue.shuffleOrder = Array(state.queue.items.indices)
        }
    }

    public func enqueueEnd(_ track: PlayableTrack) {
        defer { notifySessionChanged() }
        let shuffleEnabled = state.queue.shuffleEnabled
        let oldOrder = shuffleEnabled ? normalizedShuffleOrder() : []
        state.queue.items.append(track)
        let newIndex = state.queue.items.count - 1
        if shuffleEnabled {
            state.queue.shuffleOrder = oldOrder + [newIndex]
        } else {
            state.queue.shuffleOrder = Array(state.queue.items.indices)
        }
    }

    public func removeFromQueue(at index: Int) {
        guard state.queue.items.indices.contains(index) else { return }
        defer { notifySessionChanged() }
        let shuffleEnabled = state.queue.shuffleEnabled
        var order = shuffleEnabled ? normalizedShuffleOrder() : []
        state.queue.items.remove(at: index)
        if index < state.queue.currentIndex {
            state.queue.currentIndex -= 1
        }
        if state.queue.currentIndex >= state.queue.items.count {
            state.queue.currentIndex = state.queue.items.count - 1
        }
        if shuffleEnabled {
            order.removeAll { $0 == index }
            state.queue.shuffleOrder = order.map { $0 > index ? $0 - 1 : $0 }
        } else {
            state.queue.shuffleOrder = Array(state.queue.items.indices)
        }
    }

    /// Removes every queued track except the current one without interrupting playback.
    public func clearUpcomingQueue() {
        guard state.queue.items.indices.contains(state.queue.currentIndex),
              state.queue.items.count > 1 else { return }
        defer { notifySessionChanged() }
        let current = state.queue.items[state.queue.currentIndex]
        state.queue.items = [current]
        state.queue.currentIndex = 0
        state.queue.shuffleOrder = [0]
        state.queue.isEndlessRadio = false
    }

    public func moveQueueItem(from source: Int, to destination: Int) {
        guard state.queue.items.indices.contains(source),
              destination >= 0, destination <= state.queue.items.count else { return }
        defer { notifySessionChanged() }
        let shuffleEnabled = state.queue.shuffleEnabled
        let order = shuffleEnabled ? normalizedShuffleOrder() : []
        let oldCount = state.queue.items.count
        let moved = state.queue.items.remove(at: source)
        let target = max(0, min(state.queue.items.count, destination > source ? destination - 1 : destination))
        state.queue.items.insert(moved, at: target)
        if shuffleEnabled {
            state.queue.shuffleOrder = order.map {
                Self.mapIndexAfterMove($0, from: source, to: target, oldCount: oldCount)
            }
        } else {
            state.queue.shuffleOrder = Array(state.queue.items.indices)
        }
    }

    public func togglePlayPause() async {
        defer { notifySessionChanged() }
        if state.isPlaying {
            audioEngine.pause()
            state.isPlaying = false
        } else if audioEngine.hasActiveMedia {
            audioEngine.resume()
            state.isPlaying = audioEngine.isPlaying
        } else if state.currentTrack != nil {
            // Nothing live on the engine (first launch, restored session, or a prior stream failure):
            // resolve and start the current queue item from the saved position.
            let duration = state.durationMs
            let saved = max(0, state.positionMs)
            let resumeMs = (duration > 1_500 && saved >= duration - 1_000) ? 0 : saved
            await startCurrentTrack(startAtMs: resumeMs)
            return
        }
        await broadcastExternalPresence()
        publishWidgetSnapshot()
    }

    public func seek(toMs positionMs: Int64) async {
        defer { notifySessionChanged() }
        audioEngine.seek(toMs: positionMs)
        state.positionMs = positionMs
        await broadcastExternalPresence()
        publishWidgetSnapshot()
    }

    public func skipNext() async {
        guard !state.queue.items.isEmpty else { return }
        defer { notifySessionChanged() }
        if state.queue.repeatMode == .one {
            await seek(toMs: 0)
            return
        }
        let count = state.queue.items.count
        let current = state.queue.currentIndex
        if state.queue.shuffleEnabled {
            let order = normalizedShuffleOrder()
            guard let pos = order.firstIndex(of: current) else {
                // Current item vanished from the shuffle order: rebuild from the current track.
                state.queue.shuffleOrder = Self.makeShuffleOrder(count: count, startingAt: current)
                return
            }
            if pos + 1 < order.count {
                state.queue.currentIndex = order[pos + 1]
                await startCurrentTrack()
            } else if state.queue.repeatMode == .all {
                // Finished a full pass through the shuffled queue: reshuffle and start again.
                let first = Self.makeShuffleOrder(count: count, startingAt: nil, avoiding: current).first ?? 0
                state.queue.shuffleOrder = Self.makeShuffleOrder(count: count, startingAt: first)
                state.queue.currentIndex = first
                await startCurrentTrack()
            }
            return
        }
        let nextIndex = current + 1
        if state.queue.items.indices.contains(nextIndex) {
            state.queue.currentIndex = nextIndex
            await startCurrentTrack()
        } else if state.queue.repeatMode == .all {
            state.queue.currentIndex = 0
            await startCurrentTrack()
        }
    }

    public func skipPrevious() async {
        defer { notifySessionChanged() }
        if state.positionMs > 3_500 {
            await seek(toMs: 0)
            return
        }
        let count = state.queue.items.count
        let current = state.queue.currentIndex
        if state.queue.shuffleEnabled, count > 0 {
            let order = normalizedShuffleOrder()
            if let pos = order.firstIndex(of: current), pos > 0 {
                state.queue.currentIndex = order[pos - 1]
                await startCurrentTrack()
                return
            }
            await seek(toMs: 0)
            return
        }
        let prevIndex = current - 1
        if state.queue.items.indices.contains(prevIndex) {
            state.queue.currentIndex = prevIndex
            await startCurrentTrack()
        } else {
            await seek(toMs: 0)
        }
    }

    public func toggleShuffle() {
        defer { notifySessionChanged() }
        state.queue.shuffleEnabled.toggle()
        let count = state.queue.items.count
        if state.queue.shuffleEnabled {
            state.queue.shuffleOrder = Self.makeShuffleOrder(count: count, startingAt: state.queue.currentIndex)
        } else {
            state.queue.shuffleOrder = Array(0..<count)
        }
    }

    public func cycleRepeatMode() {
        defer { notifySessionChanged() }
        state.queue.repeatMode = state.queue.repeatMode.next
    }

    // MARK: - Shuffle Order Helpers

    /// Builds a play order with `first` at position 0 and every other index shuffled after it.
    private static func makeShuffleOrder(count: Int, startingAt first: Int?, avoiding avoided: Int? = nil) -> [Int] {
        guard count > 0 else { return [] }
        var remaining = Array(0..<count)
        if let first, first >= 0, first < count {
            remaining.removeAll { $0 == first }
            remaining.shuffle()
            return [first] + remaining
        }
        if let avoided, avoided >= 0, avoided < count, count > 1 {
            remaining.removeAll { $0 == avoided }
            remaining.shuffle()
            if let next = remaining.first {
                remaining.removeAll { $0 == next }
                remaining.shuffle()
                return [next] + remaining
            }
        }
        remaining.shuffle()
        return remaining
    }

    /// Drops stale/duplicate indices from the shuffle order and appends any queue items that
    /// were added before shuffle was enabled.
    @discardableResult
    private func normalizedShuffleOrder() -> [Int] {
        let count = state.queue.items.count
        var seen = Set<Int>()
        var result: [Int] = []
        for index in state.queue.shuffleOrder where index >= 0 && index < count && seen.insert(index).inserted {
            result.append(index)
        }
        for index in 0..<count where seen.insert(index).inserted {
            result.append(index)
        }
        if result != state.queue.shuffleOrder {
            state.queue.shuffleOrder = result
        }
        return result
    }

    private static func mapIndexAfterMove(_ index: Int, from source: Int, to target: Int, oldCount: Int) -> Int {
        if index == source { return target }
        if source < target {
            if index > source && index <= target { return index - 1 }
        } else if target < source {
            if index >= target && index < source { return index + 1 }
        }
        return max(0, min(oldCount - 1, index))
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
        state.sleepTimerEndOfTrack = false
        let total = (seconds ?? 0) > 0 ? seconds : nil
        state.sleepTimerRemainingSeconds = total
        state.sleepTimerTotalSeconds = total
        notifySessionChanged()
        guard let seconds = total else { return }
        sleepTimerTask = Task { @MainActor [weak self] in
            var remaining = seconds
            while remaining > 0 {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                remaining -= 1
                guard let self, !Task.isCancelled else { return }
                self.state.sleepTimerRemainingSeconds = remaining
            }
            guard let self, !Task.isCancelled else { return }
            self.audioEngine.pause()
            self.state.isPlaying = false
            self.state.sleepTimerRemainingSeconds = nil
            self.state.sleepTimerTotalSeconds = nil
            self.state.sleepTimerEndOfTrack = false
            self.publishWidgetSnapshot()
            self.notifySessionChanged()
        }
    }

    /// Stops playback once the current track finishes instead of advancing the queue.
    public func setSleepTimerAtEndOfTrack() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        state.sleepTimerRemainingSeconds = nil
        state.sleepTimerTotalSeconds = nil
        state.sleepTimerEndOfTrack = true
        notifySessionChanged()
    }

    public func clearSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        state.sleepTimerRemainingSeconds = nil
        state.sleepTimerTotalSeconds = nil
        state.sleepTimerEndOfTrack = false
        notifySessionChanged()
    }

    public func clearError() {
        state.errorMessage = nil
    }

    // MARK: - Track End & Session Persistence

    /// Handles natural track completion (or repeat-one): honours an end-of-track sleep timer,
    /// restarts the current song for repeat-one, otherwise advances the queue safely.
    private func handleTrackEnded() async {
        state.isPlaying = false
        state.isBuffering = false
        if state.durationMs > 0 {
            state.positionMs = state.durationMs
        }
        hapticsEngine.stop()
        if state.sleepTimerEndOfTrack {
            clearSleepTimer()
            publishWidgetSnapshot()
            return
        }
        guard !state.queue.items.isEmpty else {
            notifySessionChanged()
            publishWidgetSnapshot()
            return
        }
        if state.queue.repeatMode == .one {
            await seek(toMs: 0)
            await togglePlayPause()
            return
        }
        await skipNext()
        publishWidgetSnapshot()
    }

    private func notifySessionChanged() {
        onSessionChanged?()
    }

    // MARK: - Track Activation Pipeline

    private func startCurrentTrack(startAtMs: Int64 = 0) async {
        guard let track = state.queue.currentTrack else { return }
        playRequestToken += 1
        let token = playRequestToken

        state.currentTrack = track
        state.isBuffering = true
        state.errorMessage = nil
        state.positionMs = max(0, startAtMs)
        state.durationMs = track.durationMs ?? 0
        didScrobbleCurrent = false
        trackStartedAt = Date()
        activeSponsorSegments = []
        lyricsState.current = nil
        lyricsState.activeLineIndex = nil
        resetCanvasForTrackChange()
        // Start Canvas resolution in parallel with stream resolution so the hero loop + Lock
        // Screen keyframe are ready as soon as playback begins (instead of waiting on lyrics).
        if canvasState.isEnabled {
            Task { @MainActor [weak self] in
                guard let self, self.playRequestToken == token, self.state.currentTrack?.id == track.id else { return }
                await self.prepareCanvasArtwork(for: track, reuseResolvedCanvas: false)
            }
        }

        if let cacheStore {
            let fav = (try? await cacheStore.isFavorite(trackId: track.id)) ?? false
            guard playRequestToken == token, state.currentTrack?.id == track.id else { return }
            state.isFavorite = fav
            try? await cacheStore.upsertTrack(track, markPlayed: true)
            guard playRequestToken == token, state.currentTrack?.id == track.id else { return }
        }

        do {
            let stream = try await resolveBestStream(for: track)
            guard playRequestToken == token, state.currentTrack?.id == track.id else { return }
            try await audioEngine.loadAndPlay(stream: stream, track: track, startPositionMs: max(0, startAtMs))
            guard playRequestToken == token, state.currentTrack?.id == track.id else { return }
            state.isPlaying = true
            state.isBuffering = false
            state.playingQualityTier = stream.qualityTier
            state.audioSpecs = audioEngine.buildSpecs(for: stream)
            state.outputRouteName = audioEngine.activeRoute?.name ?? "Speaker"

            Task { await scrobbler.updateNowPlaying(track) }
            Task { await fetchSidecarMetadata(for: track, requestToken: token) }
            await broadcastExternalPresence()
            guard playRequestToken == token else { return }
            publishWidgetSnapshot()
        } catch {
            guard playRequestToken == token, state.currentTrack?.id == track.id else { return }
            if error is CancellationError { return }
            if case LastWaveError.cancelled = error { return }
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

        // 2. Direct playback URL if already provided (e.g. remote stream or existing local file).
        // A missing local path (e.g. an imported M3U from another device) falls through to the
        // addon / InnerTube search resolution below instead of failing immediately.
        if let rawURL = track.playbackUrl, let url = URL(string: rawURL) {
            if !url.isFileURL || FileManager.default.fileExists(atPath: url.path) {
                return ResolvedAudioStream(
                    url: url,
                    mimeType: track.playbackMimeType ?? "audio/mp4",
                    qualityTier: .youtube,
                    sourceName: "Direct"
                )
            }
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

    private func fetchSidecarMetadata(for track: PlayableTrack, requestToken: Int) async {
        lyricsState.isLoading = true
        let language = lyricsState.translationLanguage
        let shouldFetchSponsor = addonsState.sponsorBlockEnabled && track.videoId != nil
        let videoId = track.videoId

        async let lyricsTask = lyricsService.fetchLyrics(for: track, preferredLanguage: language)
        async let sponsorTask = fetchSponsorSegmentsIfEnabled(enabled: shouldFetchSponsor, videoId: videoId)

        let lyrics = await lyricsTask
        if playRequestToken == requestToken, state.currentTrack?.id == track.id {
            lyricsState.current = lyrics
            lyricsState.isLoading = false
        }

        if playRequestToken == requestToken, state.currentTrack?.id == track.id, canvasState.isEnabled {
            await prepareCanvasArtwork(for: track, reuseResolvedCanvas: true)
        }

        let segments = await sponsorTask
        if shouldFetchSponsor, playRequestToken == requestToken, state.currentTrack?.id == track.id {
            activeSponsorSegments = segments
        }
    }

    private func fetchSponsorSegmentsIfEnabled(enabled: Bool, videoId: String?) async -> [SponsorBlockSegment] {
        guard enabled, let videoId else { return [] }
        return await addonRegistry.fetchSponsorBlockSegments(videoId: videoId)
    }

    // MARK: - Canvas Lifecycle

    /// Toggles Canvas (looping hero artwork in Now Playing + mini player, keyframe on the Lock Screen).
    public func toggleCanvas() {
        setCanvasEnabled(!canvasState.isEnabled)
    }

    public func setCanvasEnabled(_ enabled: Bool) {
        guard canvasState.isEnabled != enabled else { return }
        canvasState.isEnabled = enabled
        if !enabled {
            canvasLoadTask?.cancel()
            canvasLoadTask = nil
            canvasLoadTrackId = nil
            canvasState.isMutedLoopReady = false
            // Keep the resolved Canvas for this track so re-enabling is instant, but drop the
            // shared keyframe/Lock Screen override right away.
            clearCanvasKeyframe()
            return
        }
        guard let track = state.currentTrack else { return }
        Task { @MainActor [weak self] in
            guard let self, self.state.currentTrack?.id == track.id else { return }
            await self.prepareCanvasArtwork(for: track, reuseResolvedCanvas: self.canvasState.current != nil)
        }
    }

    /// Resolves Canvas for the restored/current track without starting playback.
    public func prepareCanvasForCurrentTrackIfNeeded() async {
        guard canvasState.isEnabled, let track = state.currentTrack else { return }
        if canvasState.current != nil, canvasState.localKeyframePath != nil { return }
        await prepareCanvasArtwork(for: track, reuseResolvedCanvas: canvasState.current != nil)
    }

    /// Clears the Canvas disk cache + keyframe, then resolves the current track again if Canvas is on.
    public func clearCanvasCacheAndReload() async {
        canvasLoadTask?.cancel()
        canvasLoadTask = nil
        canvasLoadTrackId = nil
        await canvasManager.clearCache()
        canvasState.current = nil
        canvasState.localKeyframePath = nil
        canvasState.isMutedLoopReady = false
        audioEngine.setCanvasMedia(nil, trackId: nil)
        audioEngine.setCanvasKeyframe(nil)
        publishWidgetSnapshot()
        guard canvasState.isEnabled, let track = state.currentTrack else { return }
        await prepareCanvasArtwork(for: track, reuseResolvedCanvas: false)
    }

    private func resetCanvasForTrackChange() {
        canvasLoadTask?.cancel()
        canvasLoadTask = nil
        canvasLoadTrackId = nil
        canvasState.current = nil
        canvasState.isMutedLoopReady = false
        canvasState.localKeyframePath = nil
        appGroup.removeCanvasKeyframe(fileName: AppGroupKeys.canvasKeyframeFile)
        audioEngine.setCanvasMedia(nil, trackId: nil)
        audioEngine.setCanvasKeyframe(nil)
    }

    private func clearCanvasKeyframe() {
        canvasState.localKeyframePath = nil
        appGroup.removeCanvasKeyframe(fileName: AppGroupKeys.canvasKeyframeFile)
        audioEngine.setCanvasMedia(nil, trackId: nil)
        audioEngine.setCanvasKeyframe(nil)
        publishWidgetSnapshot()
    }

    private func prepareCanvasArtwork(for track: PlayableTrack, reuseResolvedCanvas: Bool) async {
        guard canvasState.isEnabled, state.currentTrack?.id == track.id else { return }
        // Already resolved + keyframe cached for this track: avoid re-downloading the keyframe.
        if reuseResolvedCanvas, canvasState.current != nil, canvasState.localKeyframePath != nil { return }
        if let existing = canvasLoadTask, canvasLoadTrackId == track.id {
            await existing.value
            return
        }
        let trackId = track.id
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performCanvasPreparation(for: track, reuseResolvedCanvas: reuseResolvedCanvas)
        }
        canvasLoadTask = task
        canvasLoadTrackId = trackId
        await task.value
        if canvasLoadTrackId == trackId {
            canvasLoadTask = nil
            canvasLoadTrackId = nil
        }
    }

    private func performCanvasPreparation(for track: PlayableTrack, reuseResolvedCanvas: Bool) async {
        let canvas: CanvasArtwork?
        if reuseResolvedCanvas, let existing = canvasState.current {
            canvas = existing
        } else {
            canvas = await canvasManager.resolveCanvas(for: track)
        }
        guard !Task.isCancelled, state.currentTrack?.id == track.id, canvasState.isEnabled else { return }
        guard let canvas else {
            canvasState.current = nil
            canvasState.isMutedLoopReady = false
            clearCanvasKeyframe()
            return
        }
        canvasState.current = canvas
        canvasState.isMutedLoopReady = true

        // Download/cache static keyframe and muted local MP4 loops concurrently.
        async let keyframeTask = canvasManager.cacheKeyframe(from: canvas, for: track.id)
        async let videosTask = canvasManager.cacheVideos(from: canvas, for: track.id)

        if let keyframe = await keyframeTask {
            guard !Task.isCancelled, state.currentTrack?.id == track.id, canvasState.isEnabled else { return }
            canvasState.localKeyframePath = keyframe.path
            audioEngine.setCanvasKeyframe(keyframe, trackId: track.id)
            publishWidgetSnapshot()
        } else {
            guard !Task.isCancelled, state.currentTrack?.id == track.id, canvasState.isEnabled else { return }
            canvasState.localKeyframePath = nil
            appGroup.removeCanvasKeyframe(fileName: AppGroupKeys.canvasKeyframeFile)
            audioEngine.setCanvasKeyframe(nil)
            publishWidgetSnapshot()
        }

        let mediaBundle = await videosTask
        guard !Task.isCancelled, state.currentTrack?.id == track.id, canvasState.isEnabled else { return }

        if !mediaBundle.isEmpty {
            let enriched = canvasManager.hydratedWithLocalFiles(canvas, trackId: track.id)
            if canvasState.current != enriched {
                canvasState.current = enriched
            }
            audioEngine.setCanvasMedia(mediaBundle, trackId: track.id)
        } else {
            audioEngine.setCanvasMedia(nil, trackId: nil)
        }
    }

    private func startTelemetrySync() {
        syncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                // Only publish values that actually changed so SwiftUI views observing
                // `PlaybackState` are not invalidated on every 250 ms telemetry tick.
                let enginePosition = self.audioEngine.currentPositionMs
                if self.state.positionMs != enginePosition {
                    self.state.positionMs = enginePosition
                }
                let engineDuration = self.audioEngine.durationMs
                if engineDuration > 0, self.state.durationMs != engineDuration {
                    self.state.durationMs = engineDuration
                }
                let engineIsPlaying = self.audioEngine.isPlaying
                if self.state.isPlaying != engineIsPlaying {
                    self.state.isPlaying = engineIsPlaying
                }
                let routeName = self.audioEngine.activeRoute?.name ?? "Speaker"
                if self.state.outputRouteName != routeName {
                    self.state.outputRouteName = routeName
                }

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
                    let activeLine = lines.lastIndex(where: { $0.startMs <= pos })
                    if self.lyricsState.activeLineIndex != activeLine {
                        self.lyricsState.activeLineIndex = activeLine
                    }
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
            keyframeRelativePath: (canvasState.isEnabled && canvasState.localKeyframePath != nil)
                ? AppGroupKeys.canvasKeyframeFile : nil,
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
