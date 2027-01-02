import Foundation
import Observation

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
    @ObservationIgnored public var onSessionChanged: (@MainActor () -> Void)?
    private static let preferredQualityKey = "audio.preferred_quality.v1"
    private static let resolvedVideoMapKey = "lastwave.spotify_video_map.v2"
    private static let maxResolvedVideoEntries = 500
    private var resolvedTrackVideoIds: [String: String] = [:]
    private var activeSponsorSegments: [SponsorBlockSegment] = []
    private var trackStartedAt: Date?
    private var didScrobbleCurrent = false
    private var syncTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?
    private var canvasLoadTask: Task<Void, Never>?
    private var canvasLoadTrackId: String?
    private var playRequestToken: Int = 0
    private var didTriggerCrossfadeTrackId: String?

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
        if let savedMap = appGroup.defaults.dictionary(forKey: Self.resolvedVideoMapKey) as? [String: String] {
            self.resolvedTrackVideoIds = savedMap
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
        audioEngine.onPlaybackStateChanged = { [weak self] in
            guard let self else { return }
            self.state.isPlaying = self.audioEngine.isPlaying
            self.state.positionMs = self.audioEngine.currentPositionMs
            if self.audioEngine.durationMs > 0 {
                self.state.durationMs = self.audioEngine.durationMs
            }
            self.publishWidgetSnapshot()
        }

        PlaybackIntentBridge.shared.registerHandler { [weak self] cmd in
            await self?.handleCommand(cmd)
        }
        audioEngine.setSystemNowPlayingSuppressed(DynamicIslandPreferencesStore.shared.preferCustomDynamicIsland)
        audioEngine.effects.crossfadeSeconds = CrossfadeCoordinator.shared.crossfadeSeconds
        audioEngine.effects.gaplessEnabled = CrossfadeCoordinator.shared.gaplessEnabled
        audioEngine.onRouteChanged = { [weak self] route in
            guard let self, OutputEQPresetStore.shared.autoApplyEnabled else { return }
            if let saved = OutputEQPresetStore.shared.profile(for: route) {
                self.audioEngine.effects.eqBands = saved.bands
                self.audioEngine.effects.preampDb = saved.preampDb
                self.audioEngine.effects.eqEnabled = saved.enabled
                self.audioEngine.applyEQBands(saved.bands, preampDb: saved.preampDb, enabled: saved.enabled)
            }
        }
        DynamicIslandPreferencesStore.shared.onConfigChanged = { [weak self] in
            self?.syncLiveActivity(force: true)
        }
        DynamicIslandPreferencesStore.shared.onPreferCustomDynamicIslandChanged = { [weak self] enabled in
            guard let self else { return }
            self.audioEngine.setSystemNowPlayingSuppressed(enabled)
            self.syncLiveActivity(force: true)
        }
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let stored = UserDefaults.standard.bool(forKey: AppGroupKeys.preferCustomDynamicIsland)
                if stored != self.audioEngine.isSystemNowPlayingSuppressed {
                    DynamicIslandPreferencesStore.shared.syncPreferCustomFromDefaults()
                }
            }
        }
        startTelemetrySync()
    }

    public func play(tracks: [PlayableTrack], startIndex: Int, sourceLabel: String = "LastWave") async {
        await play(tracks: tracks, startIndex: startIndex, sourceLabel: sourceLabel, startAtMs: 0)
    }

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
                state.queue.shuffleOrder = Self.makeShuffleOrder(count: count, startingAt: current)
                return
            }
            if pos + 1 < order.count {
                state.queue.currentIndex = order[pos + 1]
                await startCurrentTrack()
            } else if state.queue.repeatMode == .all {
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
        publishWidgetSnapshot()
    }

    public func cycleRepeatMode() {
        defer { notifySessionChanged() }
        state.queue.repeatMode = state.queue.repeatMode.next
    }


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

    public func jumpToQueueIndex(_ index: Int) async {
        guard state.queue.items.indices.contains(index) else { return }
        defer { notifySessionChanged() }
        state.queue.currentIndex = index
        didTriggerCrossfadeTrackId = nil
        await startCurrentTrack()
    }

    public func setCrossfadeSeconds(_ seconds: Double) {
        CrossfadeCoordinator.shared.crossfadeSeconds = seconds
        audioEngine.effects.crossfadeSeconds = CrossfadeCoordinator.shared.crossfadeSeconds
        notifySessionChanged()
    }

    public func setGaplessEnabled(_ enabled: Bool) {
        CrossfadeCoordinator.shared.gaplessEnabled = enabled
        audioEngine.effects.gaplessEnabled = enabled
        notifySessionChanged()
    }

    public func saveCurrentEQForActiveRoute() {
        guard let route = audioEngine.activeRoute else { return }
        OutputEQPresetStore.shared.saveProfile(
            for: route,
            bands: audioEngine.effects.eqBands,
            preampDb: audioEngine.effects.preampDb,
            enabled: audioEngine.effects.eqEnabled
        )
    }

    public func cycleSleepTimer() {
        if state.sleepTimerEndOfTrack {
            clearSleepTimer()
        } else if let rem = state.sleepTimerTotalSeconds {
            switch rem {
            case 900: setSleepTimer(seconds: 1800)
            case 1800: setSleepTimer(seconds: 3600)
            default: setSleepTimerAtEndOfTrack()
            }
        } else {
            setSleepTimer(seconds: 900)
        }
        publishWidgetSnapshot()
    }

    public func cyclePlaybackSpeed() {
        let steps: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
        let current = audioEngine.effects.rate
        let nextIndex = (steps.firstIndex(where: { abs($0 - current) < 0.05 }).map { $0 + 1 } ?? 0) % steps.count
        let nextRate = steps[nextIndex]
        audioEngine.setRateAndPitch(rate: nextRate, pitchCents: audioEngine.effects.pitchCents)
        publishWidgetSnapshot()
        notifySessionChanged()
    }

    public func clearError() {
        state.errorMessage = nil
    }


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
        state.activeSponsorSegments = []
        lyricsState.current = nil
        lyricsState.activeLineIndex = nil
        resetCanvasForTrackChange()

        if let cacheStore {
            Task { @MainActor [weak self] in
                let fav = (try? await cacheStore.isFavorite(trackId: track.id)) ?? false
                guard let self, self.playRequestToken == token, self.state.currentTrack?.id == track.id else { return }
                self.state.isFavorite = fav
                self.publishWidgetSnapshot()
                try? await cacheStore.upsertTrack(track, markPlayed: true)
            }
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

            if canvasState.isEnabled {
                Task { @MainActor [weak self] in
                    guard let self, self.playRequestToken == token, self.state.currentTrack?.id == track.id else { return }
                    await self.prepareCanvasArtwork(for: track, reuseResolvedCanvas: false)
                }
            }
            if let nextTrack = nextQueuedTrack(), let nextVideoId = effectiveVideoId(for: nextTrack) {
                let service = innerTube
                Task(priority: .utility) {
                    await service.prewarmStream(videoId: nextVideoId)
                }
            }
            if let cacheStore {
                let qTracks = state.queue.items
                let qIdx = state.queue.currentIndex
                let pref = preferredQuality
                Task { @MainActor in
                    await SmartCacheManager.shared.prefetchUpcoming(
                        tracks: qTracks,
                        currentIndex: qIdx,
                        preferredQuality: pref,
                        cacheStore: cacheStore
                    )
                }
            }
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

        let directVideoId = (track.videoId?.isEmpty == false) ? track.videoId : nil
        let cachedVideoId = (directVideoId == nil) ? track.internalTrackId.flatMap { resolvedTrackVideoIds[$0] } : nil
        let targetVideoId = directVideoId ?? cachedVideoId
        var triedAddon = false

        if preferredQuality != .youtube {
            triedAddon = true
            if let videoId = targetVideoId {
                let service = innerTube
                async let addonTask = addonRegistry.resolveLosslessStream(for: track, preferredQuality: preferredQuality)
                async let ytTask = Self.resolveYouTubeStreamResult(innerTube: service, videoId: videoId)
                if let lossless = await addonTask {
                    return lossless
                }
                do {
                    return try (await ytTask).get()
                } catch {
                    if error is CancellationError { throw error }
                    if case LastWaveError.cancelled = error { throw error }
                    if cachedVideoId != nil {
                        forgetResolvedVideoId(for: track)
                    } else {
                        throw error
                    }
                }
            } else if let lossless = await addonRegistry.resolveLosslessStream(for: track, preferredQuality: preferredQuality) {
                return lossless
            }
        } else if let videoId = targetVideoId {
            do {
                return try await innerTube.resolveStream(videoId: videoId)
            } catch {
                if error is CancellationError { throw error }
                if case LastWaveError.cancelled = error { throw error }
                if cachedVideoId != nil {
                    forgetResolvedVideoId(for: track)
                } else {
                    throw error
                }
            }
        }

        if !triedAddon, preferredQuality != .youtube,
           let lossless = await addonRegistry.resolveLosslessStream(for: track, preferredQuality: preferredQuality) {
            return lossless
        }

        let ranked = try await innerTube.searchOfficialSongs(
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationMs: track.durationMs,
            isExplicit: track.isExplicit
        )
        guard !ranked.isEmpty else {
            throw LastWaveError.notFound("No stream found for \(track.title).")
        }
        var lastError: Error?
        for hit in ranked.prefix(3) {
            guard let vid = hit.videoId, !vid.isEmpty else { continue }
            do {
                let stream = try await innerTube.resolveStream(videoId: vid)
                rememberResolvedVideoId(vid, for: track)
                return stream
            } catch {
                if error is CancellationError { throw error }
                if case LastWaveError.cancelled = error { throw error }
                lastError = error
            }
        }
        throw lastError ?? LastWaveError.notFound("No stream found for \(track.title).")
    }


    private nonisolated static func resolveYouTubeStreamResult(
        innerTube: InnerTubeService,
        videoId: String
    ) async -> Result<ResolvedAudioStream, Error> {
        do {
            return .success(try await innerTube.resolveStream(videoId: videoId))
        } catch {
            return .failure(error)
        }
    }

    private func nextQueuedTrack() -> PlayableTrack? {
        let items = state.queue.items
        guard !items.isEmpty, state.queue.repeatMode != .one else { return nil }
        let current = state.queue.currentIndex
        if state.queue.shuffleEnabled {
            let order = state.queue.shuffleOrder
            guard order.count == items.count, let pos = order.firstIndex(of: current) else { return nil }
            if pos + 1 < order.count {
                let nextIndex = order[pos + 1]
                return items.indices.contains(nextIndex) ? items[nextIndex] : nil
            }
            return nil
        }
        let nextIndex = current + 1
        if items.indices.contains(nextIndex) {
            return items[nextIndex]
        }
        if state.queue.repeatMode == .all {
            return items.first
        }
        return nil
    }

    private func effectiveVideoId(for track: PlayableTrack) -> String? {
        if let vid = track.videoId, !vid.isEmpty { return vid }
        if let key = track.internalTrackId, let cached = resolvedTrackVideoIds[key], !cached.isEmpty {
            return cached
        }
        return nil
    }

    private func rememberResolvedVideoId(_ videoId: String, for track: PlayableTrack) {
        guard let key = track.internalTrackId, key.hasPrefix("sp:"), !videoId.isEmpty else { return }
        if resolvedTrackVideoIds[key] == videoId { return }
        resolvedTrackVideoIds[key] = videoId
        if resolvedTrackVideoIds.count > Self.maxResolvedVideoEntries {
            let overflow = resolvedTrackVideoIds.count - Self.maxResolvedVideoEntries
            for staleKey in resolvedTrackVideoIds.keys.sorted().prefix(overflow) {
                resolvedTrackVideoIds.removeValue(forKey: staleKey)
            }
        }
        appGroup.defaults.set(resolvedTrackVideoIds, forKey: Self.resolvedVideoMapKey)
    }

    private func forgetResolvedVideoId(for track: PlayableTrack) {
        guard let key = track.internalTrackId, resolvedTrackVideoIds.removeValue(forKey: key) != nil else { return }
        appGroup.defaults.set(resolvedTrackVideoIds, forKey: Self.resolvedVideoMapKey)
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
                state.activeSponsorSegments = segments
        }
    }

    private func fetchSponsorSegmentsIfEnabled(enabled: Bool, videoId: String?) async -> [SponsorBlockSegment] {
        guard enabled, let videoId else { return [] }
        return await addonRegistry.fetchSponsorBlockSegments(videoId: videoId)
    }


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
            clearCanvasKeyframe()
            return
        }
        guard let track = state.currentTrack else { return }
        Task { @MainActor [weak self] in
            guard let self, self.state.currentTrack?.id == track.id else { return }
            await self.prepareCanvasArtwork(for: track, reuseResolvedCanvas: self.canvasState.current != nil)
        }
    }

    public func prepareCanvasForCurrentTrackIfNeeded() async {
        guard canvasState.isEnabled, let track = state.currentTrack else { return }
        if canvasState.current != nil, canvasState.localKeyframePath != nil { return }
        await prepareCanvasArtwork(for: track, reuseResolvedCanvas: canvasState.current != nil)
    }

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
                let enginePosition = self.audioEngine.currentPositionMs
                if self.state.positionMs != enginePosition {
                    self.state.positionMs = enginePosition
                }
                var needsExternalSync = false
                let engineDuration = self.audioEngine.durationMs
                if engineDuration > 0, self.state.durationMs != engineDuration {
                    if abs(self.state.durationMs - engineDuration) > 500 {
                        needsExternalSync = true
                    }
                    self.state.durationMs = engineDuration
                }
                let engineIsPlaying = self.audioEngine.isPlaying
                if self.state.isPlaying != engineIsPlaying {
                    self.state.isPlaying = engineIsPlaying
                    needsExternalSync = true
                }
                if needsExternalSync {
                    self.publishWidgetSnapshot()
                }
                let routeName = self.audioEngine.activeRoute?.name ?? "Speaker"
                if self.state.outputRouteName != routeName {
                    self.state.outputRouteName = routeName
                }

                let fadeSec = CrossfadeCoordinator.shared.crossfadeSeconds
                if fadeSec >= 0.5,
                   self.state.isPlaying,
                   !self.state.sleepTimerEndOfTrack,
                   let currentId = self.state.currentTrack?.id,
                   self.didTriggerCrossfadeTrackId != currentId,
                   self.state.durationMs > Int64((fadeSec + 4.0) * 1000.0) {
                    let remainingSec = Double(max(0, self.state.durationMs - self.state.positionMs)) / 1000.0
                    if remainingSec > 0.25 && remainingSec <= fadeSec,
                       let nextTrack = self.nextQueuedTrack() {
                        self.didTriggerCrossfadeTrackId = currentId
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            do {
                                let nextStream = try await self.resolveBestStream(for: nextTrack)
                                try await self.audioEngine.prepareStandby(stream: nextStream, track: nextTrack)
                                guard self.state.currentTrack?.id == currentId else { return }
                                await self.audioEngine.triggerCrossfade(durationSeconds: fadeSec)
                                if let nextIdx = self.state.queue.items.firstIndex(where: { $0.id == nextTrack.id }) {
                                    self.state.queue.currentIndex = nextIdx
                                }
                                self.state.currentTrack = nextTrack
                                self.state.positionMs = 0
                                if let dur = nextTrack.durationMs, dur > 0 {
                                    self.state.durationMs = dur
                                }
                                self.didTriggerCrossfadeTrackId = nil
                                self.publishWidgetSnapshot()
                                self.notifySessionChanged()
                            } catch {
                                self.didTriggerCrossfadeTrackId = nil
                            }
                        }
                    }
                }

                if self.addonsState.sponsorBlockEnabled, self.state.isPlaying {
                    let posSec = Double(self.state.positionMs) / 1000.0
                    if let seg = self.activeSponsorSegments.first(where: {
                        self.addonsState.enabledSponsorCategories.contains($0.category)
                        && posSec >= $0.startTimeSeconds && posSec < $0.endTimeSeconds - 0.5
                    }) {
                        await self.seek(toMs: Int64(seg.endTimeSeconds * 1000))
                    }
                }

                if let lines = self.lyricsState.current?.lines, !lines.isEmpty {
                    let pos = self.state.positionMs
                    let activeLine = lines.lastIndex(where: { $0.startMs <= pos })
                    if self.lyricsState.activeLineIndex != activeLine {
                        self.lyricsState.activeLineIndex = activeLine
                        if DynamicIslandPreferencesStore.shared.config.isEnabled
                            && DynamicIslandPreferencesStore.shared.config.showLyricsSnippet {
                            self.syncLiveActivity(force: false)
                        }
                    }
                }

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
        case .switchGuest:
            _ = LivePlaybackStateStore.shared.consumePendingGuestBundleID()
        case .jumpToQueueIndex:
            if let idx = LivePlaybackStateStore.shared.consumePendingJumpQueueIndex() {
                await jumpToQueueIndex(idx)
            }
        case .cycleSleepTimer:
            cycleSleepTimer()
        case .cyclePlaybackSpeed:
            cyclePlaybackSpeed()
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
        let lyricLines = lyricsState.current?.lines ?? []
        let activeLyric: String?
        let nextLyric: String?
        if let index = lyricsState.activeLineIndex, lyricLines.indices.contains(index) {
            activeLyric = lyricLines[index].text
            nextLyric = lyricLines.indices.contains(index + 1) ? lyricLines[index + 1].text : nil
        } else {
            activeLyric = nil
            nextLyric = nil
        }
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
            qualityBadge: state.playingQualityTier?.displayName,
            isShuffleEnabled: state.queue.shuffleEnabled,
            activeLyricLine: activeLyric,
            activeLyricNextLine: nextLyric
        )
        appGroup.saveSnapshot(snapshot)
        let artPath = appGroup.widgetArtworkURL()?.path ?? appGroup.canvasKeyframeURL()?.path
        let upNextItems: [MiniQueueItem] = {
            guard !state.queue.items.isEmpty else { return [] }
            let start = max(0, state.queue.currentIndex + 1)
            let end = min(state.queue.items.count, start + 4)
            guard start < end else { return [] }
            return (start..<end).map { idx in
                let t = state.queue.items[idx]
                return MiniQueueItem(
                    id: t.id,
                    title: t.title,
                    artist: t.artist,
                    durationSeconds: Double(max(0, t.durationMs ?? 0)) / 1000.0,
                    artworkUrl: t.artworkUrl,
                    index: idx
                )
            }
        }()
        let sleepEnd: Date? = state.sleepTimerRemainingSeconds.map { Date().addingTimeInterval(TimeInterval($0)) }
        let liveState = LivePlaybackState(
            trackTitle: state.currentTrack?.title ?? "Not Playing",
            artist: state.currentTrack?.artist ?? "LastWave",
            albumArtPath: artPath,
            isPlaying: state.isPlaying,
            elapsedSeconds: Double(max(0, state.positionMs)) / 1000.0,
            durationSeconds: Double(max(0, state.durationMs)) / 1000.0,
            updatedAt: Date(),
            activeGuestBundleID: Bundle.main.bundleIdentifier,
            upNext: upNextItems.isEmpty ? nil : upNextItems,
            sleepEndDate: sleepEnd,
            sleepAtEndOfTrack: state.sleepTimerEndOfTrack ? true : nil,
            playbackSpeed: Double(audioEngine.effects.rate)
        )
        LivePlaybackStateStore.shared.save(liveState)
        if DynamicIslandPreferencesStore.shared.preferCustomDynamicIsland {
            if state.currentTrack != nil {
                if LiveActivityManager.shared.isActivityActive {
                    LiveActivityManager.shared.update(state: liveState, force: true)
                } else {
                    LiveActivityManager.shared.start(state: liveState)
                }
            } else if !LiveActivityManager.shared.isPreviewActive {
                LiveActivityManager.shared.end()
            }
        } else if !LiveActivityManager.shared.isPreviewActive {
            LiveActivityManager.shared.end()
        }
        syncLiveActivity(force: true)
    }

    private func syncLiveActivity(force: Bool) {
        let lyricText: String? = {
            guard let index = lyricsState.activeLineIndex,
                  let lines = lyricsState.current?.lines,
                  lines.indices.contains(index) else { return nil }
            return lines[index].text
        }()
        let hasArt = appGroup.widgetArtworkURL() != nil || (canvasState.isEnabled && canvasState.localKeyframePath != nil)
        NowPlayingLiveActivityController.shared.sync(
            track: state.currentTrack,
            isPlaying: state.isPlaying,
            isFavorite: state.isFavorite,
            isHapticsEnabled: hapticsEngine.state.config.enabled,
            positionMs: state.positionMs,
            durationMs: state.durationMs,
            qualityBadge: state.playingQualityTier?.displayName,
            lyricLine: lyricText,
            hasArtwork: hasArt,
            force: force
        )
    }
}
