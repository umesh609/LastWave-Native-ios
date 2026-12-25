import Accelerate
import AVFoundation
import Foundation
import MediaPlayer
import Observation
#if canImport(UIKit)
import UIKit
#endif

public enum AutoEQParser {
    /// Parses standard AutoEQ / EqualizerAPO ParametricEQ text (`Preamp: -X dB`, `Filter N: ON PK Fc ... Gain ... Q ...`).
    public static func parse(parametricText: String, name: String, source: String = "AutoEQ") throws -> AutoEQProfile {
        var preampDb: Float = 0
        var parsedFilters: [(freq: Float, gain: Float, q: Float)] = []

        let lines = parametricText.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.lowercased().hasPrefix("preamp:") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if let valIdx = parts.firstIndex(where: { Float($0) != nil }),
                   let val = Float(parts[valIdx]) {
                    preampDb = max(-24, min(24, val))
                }
                continue
            }
            if line.lowercased().hasPrefix("filter") && line.uppercased().contains("ON") {
                let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
                var fc: Float?
                var gain: Float?
                var q: Float = 1.41
                for idx in tokens.indices {
                    let t = tokens[idx].uppercased()
                    if t == "FC", idx + 1 < tokens.count { fc = Float(tokens[idx + 1]) }
                    if t == "GAIN", idx + 1 < tokens.count { gain = Float(tokens[idx + 1]) }
                    if t == "Q", idx + 1 < tokens.count { q = Float(tokens[idx + 1]) ?? 1.41 }
                }
                if let fc, let gain {
                    parsedFilters.append((fc, gain, max(0.1, q)))
                }
            }
        }

        guard !parsedFilters.isEmpty else {
            throw LastWaveError.decodingFailure("No valid ParametricEQ filter lines found.")
        }

        // Map parametric filters onto the 15 ISO bands (nearest band wins with gain accumulation).
        var bands = AudioEffectsSettings.default15Bands
        for filter in parsedFilters {
            guard let nearestIndex = bands.indices.min(by: {
                abs(log2(bands[$0].frequencyHz / filter.freq)) < abs(log2(bands[$1].frequencyHz / filter.freq))
            }) else { continue }
            bands[nearestIndex].gainDb = max(-18, min(18, bands[nearestIndex].gainDb + filter.gain))
            let bandwidthOct = max(0.1, min(4.0, 2.0 * asinh(1.0 / (2.0 * filter.q)) / log(2.0)))
            bands[nearestIndex].bandwidthOctaves = bandwidthOct
        }

        return AutoEQProfile(
            id: UUID().uuidString,
            name: name,
            source: source,
            preampDb: preampDb,
            bands: bands
        )
    }
}

/// Thread-safe holder for the realtime audio tap's haptics bridge.
/// The tap runs on the audio render thread while `attachHapticsEngine` swaps the bridge on the main actor.
private final class HapticsTapBridgeBox: @unchecked Sendable {
    typealias Bridge = MusicHapticsEngine.HapticsTapBridge

    private let lock = NSLock()
    private var bridge: Bridge?

    init(_ bridge: Bridge?) {
        self.bridge = bridge
    }

    func set(_ bridge: Bridge?) {
        lock.lock()
        self.bridge = bridge
        lock.unlock()
    }

    func process(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double) {
        lock.lock()
        let current = bridge
        lock.unlock()
        current?.processPCM(samples: samples, frameCount: frameCount, sampleRate: sampleRate)
    }
}

@MainActor
@Observable
public final class LastWaveAudioEngine: AudioEngineProtocol {
    public var effects: AudioEffectsSettings = .default {
        didSet {
            applyEffectsSettings()
            persistEffects()
        }
    }
    public private(set) var activeRoute: AudioOutputRoute?
    public private(set) var spectrumLevels: [Float] = Array(repeating: 0, count: 32)
    public private(set) var currentPositionMs: Int64 = 0
    public private(set) var durationMs: Int64 = 0
    public private(set) var isPlaying: Bool = false
    /// Last runtime playback failure (stream error, engine failure). Cleared on the next load.
    public private(set) var playbackErrorMessage: String?

    public var onTrackEnded: (@MainActor @Sendable () async -> Void)?
    public var onRemoteCommand: (@MainActor @Sendable (PendingIntentCommand) async -> Void)?
    public var onSeekCommand: (@MainActor @Sendable (Int64) async -> Void)?
    public var onPlaybackError: (@MainActor @Sendable (String) async -> Void)?

    /// True when there is a live local file or remote stream that `resume()` can restart.
    public var hasActiveMedia: Bool {
        if isUsingStreamingPlayer {
            return streamingPlayer != nil && !remotePlaybackFailed
        }
        return activeFile != nil && activeDeckScheduled
    }

    // MARK: Audio Graph

    private let audioEngine = AVAudioEngine()
    private let deckA = AVAudioPlayerNode()
    private let deckB = AVAudioPlayerNode()
    private let deckAMixer = AVAudioMixerNode()
    private let deckBMixer = AVAudioMixerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eq = AVAudioUnitEQ(numberOfBands: 15)
    private let masterMixer = AVAudioMixerNode()

    /// Fixed Float32 stereo format used between the mixers and effects. Individual decks are
    /// connected to their deck mixers with each file's own processing format (the mixer resamples),
    /// so `AVAudioPlayerNode.scheduleSegment` can never hit a format-mismatch exception.
    private var canonicalFormat: AVAudioFormat?
    private var deckFormatA: AVAudioFormat?
    private var deckFormatB: AVAudioFormat?
    private var analysisTapInstalled = false

    // MARK: Playback State

    private var activeDeckIsA = true
    private var activeFile: AVAudioFile?
    private var standbyFile: AVAudioFile?
    private var activeStartFrame: AVAudioFramePosition = 0
    private var activeStream: ResolvedAudioStream?
    private var currentTrack: PlayableTrack?
    private var userVolume: Float = 1.0
    private var replayGainLinear: Float = 1.0
    private var activeDeckScheduled = false
    /// Identity of the active deck's scheduled segment; stale completion handlers are ignored.
    private var activeToken = UUID()
    private var standbyToken: UUID?

    /// Fallback player for remote HTTPS/HLS streams.
    private var streamingPlayer: AVPlayer?
    private var standbyPlayer: AVPlayer?
    private var standbyItem: AVPlayerItem?
    /// Identity of the active remote stream's player/item; stale notifications and ticker
    /// failures are checked against this token instead of capturing non-Sendable AVPlayer refs.
    private var remotePlayerToken = UUID()
    private var isUsingStreamingPlayer = false
    private var remotePlaybackFailed = false
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var configurationObserver: NSObjectProtocol?

    private var wasPlayingBeforeInterruption = false
    private var skipSilenceFrameCounter = 0
    private var positionTimer: Task<Void, Never>?
    private var hapticsEngine: MusicHapticsEngine?
    private let tapBridgeBox: HapticsTapBridgeBox = HapticsTapBridgeBox(nil)
    private var isConfigured = false
    private static let effectsDefaultsKey = "audio.effects.v1"

    private var nowPlayingArtworkKey: String?
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var canvasKeyframePath: String?
    private var canvasTrackId: String?
    private var canvasArtwork: MPMediaItemArtwork?
    private var nowPlayingTrackId: String?
    private var nowPlayingElapsedCounter = 0

    public init() {
        // Restore the user's saved EQ, effects, speed and DAC preferences before the graph is built.
        if let data = AppGroupSync.shared.defaults.data(forKey: Self.effectsDefaultsKey),
           let saved = try? JSONDecoder().decode(AudioEffectsSettings.self, from: data) {
            self.effects = saved
        }
        // The haptics engine / tap bridge is attached by `PlaybackController` through
        // `attachHapticsEngine`; the analysis tap reads the bridge box lazily.
        setupAudioSession(preferredSampleRate: nil)
        setupEngineGraph()
        setupRemoteCommands()
        observeSystemNotifications()
        refreshActiveRoute()
    }

    public func attachHapticsEngine(_ haptics: MusicHapticsEngine) {
        self.hapticsEngine = haptics
        tapBridgeBox.set(haptics.makeTapBridge())
        haptics.setSpectrumHandler { [weak self] bars in
            self?.spectrumLevels = bars
        }
    }

    // MARK: Audio Session

    private func setupAudioSession(preferredSampleRate: Double?) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [.allowAirPlay])
            if let rate = preferredSampleRate, effects.hiResDacEnabled {
                let capped = min(max(rate, 44_100), 192_000)
                try? session.setPreferredSampleRate(capped)
            }
            try session.setActive(true)
        } catch {
            // Best-effort on environments without a hardware route (e.g. Simulator).
        }
    }

    private static func makeCanonicalFormat() -> AVAudioFormat {
        let sessionRate = AVAudioSession.sharedInstance().sampleRate
        let rate = sessionRate >= 8_000 ? sessionRate : 48_000
        if let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) {
            return format
        }
        if let fallback = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) {
            return fallback
        }
        preconditionFailure("Unable to create a standard Float32 stereo audio format")
    }

    private func setupEngineGraph() {
        guard !isConfigured else { return }
        let format = Self.makeCanonicalFormat()
        canonicalFormat = format

        audioEngine.attach(deckA)
        audioEngine.attach(deckB)
        audioEngine.attach(deckAMixer)
        audioEngine.attach(deckBMixer)
        audioEngine.attach(timePitch)
        audioEngine.attach(eq)
        audioEngine.attach(masterMixer)

        // Both decks sum into separate buses of masterMixer before time/pitch and EQ. (Connecting two
        // nodes to the same input bus of a non-mixer effect would replace the first connection.)
        audioEngine.connect(deckAMixer, to: masterMixer, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(deckBMixer, to: masterMixer, fromBus: 0, toBus: 1, format: format)
        audioEngine.connect(masterMixer, to: timePitch, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(timePitch, to: eq, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(eq, to: audioEngine.mainMixerNode, fromBus: 0, toBus: 0, format: format)

        applyEQBands(effects.eqBands, preampDb: effects.preampDb, enabled: effects.eqEnabled)
        installAnalysisTap()
        audioEngine.prepare()
        isConfigured = true
    }

    /// Connects (or reconnects) a player deck to its mixer using the exact processing format of the
    /// file it will play. `AVAudioPlayerNode` throws an uncatchable ObjC exception when a scheduled
    /// file's format differs from the deck's connected output format, so this must happen before scheduling.
    private func connectDeck(
        _ deck: AVAudioPlayerNode,
        to mixer: AVAudioMixerNode,
        format: AVAudioFormat,
        deckIsA: Bool,
        allowEngineStop: Bool
    ) {
        if let existing = deckIsA ? deckFormatA : deckFormatB, existing.isEqual(format) {
            return
        }
        deck.stop()
        if allowEngineStop, audioEngine.isRunning {
            // Reconfiguring the graph is safest while the engine is stopped. The caller restarts it.
            audioEngine.stop()
        }
        audioEngine.disconnectNodeOutput(deck)
        audioEngine.connect(deck, to: mixer, fromBus: 0, toBus: 0, format: format)
        if deckIsA {
            deckFormatA = format
        } else {
            deckFormatB = format
        }
    }

    private func installAnalysisTap() {
        guard !analysisTapInstalled else { return }
        let mixer = masterMixer
        // masterMixer's output bus is wired to timePitch with the canonical format, so tapping it
        // with the same format always matches (querying hardware formats before start can be empty).
        guard let format = canonicalFormat, format.sampleRate > 0, format.channelCount > 0 else { return }
        let sampleRate = format.sampleRate
        let bridgeBox = tapBridgeBox
        mixer.removeTap(onBus: 0)
        mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }

            // Compute RMS dB and run FFT synchronously while buffer memory is valid.
            var rms: Float = 0
            vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))
            let db = 20.0 * log10(max(rms, 0.000_01))

            bridgeBox.process(samples: channelData, frameCount: frameCount, sampleRate: sampleRate)

            Task { @MainActor [weak self] in
                self?.evaluateSkipSilence(rmsDb: db)
            }
        }
        analysisTapInstalled = true
    }

    private func evaluateSkipSilence(rmsDb: Float) {
        guard effects.skipSilenceEnabled, isPlaying, !isUsingStreamingPlayer else {
            skipSilenceFrameCounter = 0
            return
        }
        if rmsDb < effects.skipSilenceThresholdDb {
            skipSilenceFrameCounter += 1
            if skipSilenceFrameCounter >= 6 {
                skipSilenceFrameCounter = 0
                seek(toMs: min(durationMs, currentPositionMs + 450))
            }
        } else {
            skipSilenceFrameCounter = 0
        }
    }

    // MARK: Loading & Transport

    public func loadAndPlay(stream: ResolvedAudioStream, track: PlayableTrack, startPositionMs: Int64 = 0) async throws {
        stopTimersAndPlayers()
        isPlaying = false
        activeStream = stream
        currentTrack = track
        playbackErrorMessage = nil
        replayGainLinear = computeReplayGainLinear(trackLoudnessDb: stream.loudnessDb)

        if effects.hiResDacEnabled, let rate = stream.sampleRateHz, rate > 48_000 {
            setupAudioSession(preferredSampleRate: rate)
        } else {
            setupAudioSession(preferredSampleRate: nil)
        }
        refreshActiveRoute()

        if stream.url.isFileURL {
            try playLocalFile(url: stream.url, startPositionMs: startPositionMs)
        } else {
            playRemoteStream(stream: stream, startPositionMs: startPositionMs)
        }

        if isPlaying {
            hapticsEngine?.start()
        }
        updateNowPlaying(track: track, stream: stream)
        startPositionTicker()
    }

    public func prepareStandby(stream: ResolvedAudioStream, track: PlayableTrack) async throws {
        if stream.url.isFileURL {
            let file = try AVAudioFile(forReading: stream.url)
            guard file.length > 0, file.processingFormat.sampleRate > 0 else { return }
            self.standbyFile = file
            let standbyIsA = !activeDeckIsA
            let standbyDeck = standbyIsA ? deckA : deckB
            let standbyMixer = standbyIsA ? deckAMixer : deckBMixer
            standbyDeck.stop()
            connectDeck(
                standbyDeck,
                to: standbyMixer,
                format: file.processingFormat,
                deckIsA: standbyIsA,
                allowEngineStop: false
            )
            standbyMixer.outputVolume = 0
            let token = UUID()
            standbyToken = token
            standbyDeck.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.activeToken == token, self.isPlaying, !self.isUsingStreamingPlayer else { return }
                    self.activeDeckScheduled = false
                    self.isPlaying = false
                    await self.onTrackEnded?()
                }
            }
        } else {
            let asset = AVURLAsset(
                url: stream.url,
                options: stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
            )
            let item = AVPlayerItem(asset: asset)
            let player = AVPlayer(playerItem: item)
            player.volume = 0
            standbyPlayer = player
            standbyItem = item
        }
    }

    private func framePosition(forMs ms: Int64, in file: AVAudioFile) -> AVAudioFramePosition {
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return 0 }
        let raw = (Double(max(0, ms)) / 1000.0 * sampleRate).rounded()
        guard raw.isFinite, raw > 0 else { return 0 }
        return max(0, min(file.length, AVAudioFramePosition(raw)))
    }

    private func ensureEngineRunning() throws {
        guard !audioEngine.isRunning else { return }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            throw LastWaveError.audioEngineFailure("The audio engine could not start. \(error.localizedDescription)")
        }
    }

    /// Schedules the active deck from `startFrame` and binds the completion handler to a fresh token.
    /// Returns false when there are no frames left (caller decides whether to advance the queue).
    @discardableResult
    private func scheduleActiveDeck(file: AVAudioFile, startFrame: AVAudioFramePosition) -> Bool {
        let deckIsA = activeDeckIsA
        let deck = deckIsA ? deckA : deckB
        let clampedStart = max(0, min(file.length, startFrame))
        let remaining = file.length - clampedStart
        deck.stop()
        activeStartFrame = clampedStart
        let token = UUID()
        activeToken = token
        guard remaining > 0 else {
            activeDeckScheduled = false
            return false
        }
        let frameCount = AVAudioFrameCount(clamping: remaining)
        activeDeckScheduled = true
        deck.scheduleSegment(
            file,
            startingFrame: clampedStart,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.activeToken == token,
                      self.activeDeckIsA == deckIsA,
                      self.isPlaying,
                      !self.isUsingStreamingPlayer,
                      self.activeDeckScheduled else { return }
                self.activeDeckScheduled = false
                self.isPlaying = false
                await self.onTrackEnded?()
            }
        }
        return true
    }

    private func playLocalFile(url: URL, startPositionMs: Int64) throws {
        isUsingStreamingPlayer = false
        remotePlaybackFailed = false

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw LastWaveError.audioEngineFailure("The audio file couldn't be opened. \(error.localizedDescription)")
        }
        let format = file.processingFormat
        guard file.length > 0, format.sampleRate > 0, format.channelCount > 0 else {
            throw LastWaveError.audioEngineFailure("The audio file is empty or uses an unsupported format.")
        }

        let deckIsA = activeDeckIsA
        let deck = deckIsA ? deckA : deckB
        let otherDeck = deckIsA ? deckB : deckA
        let mixer = deckIsA ? deckAMixer : deckBMixer
        let otherMixer = deckIsA ? deckBMixer : deckAMixer

        deck.stop()
        otherDeck.stop()
        otherMixer.outputVolume = 0
        connectDeck(deck, to: mixer, format: format, deckIsA: deckIsA, allowEngineStop: true)

        activeFile = file
        standbyFile = nil
        standbyToken = nil
        let sampleRate = format.sampleRate
        durationMs = Int64((Double(file.length) / sampleRate) * 1000.0)
        let startFrame = framePosition(forMs: startPositionMs, in: file)
        activeStartFrame = startFrame
        currentPositionMs = Int64((Double(startFrame) / sampleRate) * 1000.0)
        activeDeckScheduled = false

        try ensureEngineRunning()
        mixer.outputVolume = userVolume * replayGainLinear
        applyEffectsSettings()

        guard startFrame < file.length else {
            // Started at/after the end of the file: nothing to schedule, advance the queue instead.
            isPlaying = false
            activeToken = UUID()
            Task { @MainActor [weak self] in
                guard let self, !self.isUsingStreamingPlayer else { return }
                await self.onTrackEnded?()
            }
            return
        }

        guard scheduleActiveDeck(file: file, startFrame: startFrame) else {
            throw LastWaveError.audioEngineFailure("The audio file couldn't be scheduled for playback.")
        }
        isPlaying = true
        deck.play()
    }

    private func playRemoteStream(stream: ResolvedAudioStream, startPositionMs: Int64) {
        isUsingStreamingPlayer = true
        remotePlaybackFailed = false
        activeFile = nil
        standbyFile = nil
        standbyToken = nil
        activeDeckScheduled = false
        activeToken = UUID()
        deckA.stop()
        deckB.stop()

        let asset = AVURLAsset(
            url: stream.url,
            options: stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        )
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.volume = userVolume * replayGainLinear
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = clampedRate(effects.rate)
        self.streamingPlayer = player
        let token = UUID()
        remotePlayerToken = token
        observeRemoteItem(item, token: token)

        durationMs = currentTrack?.durationMs ?? 0
        let startMs = max(0, startPositionMs)
        currentPositionMs = startMs
        if startMs > 0 {
            let target = CMTime(seconds: Double(startMs) / 1000.0, preferredTimescale: 1000)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        isPlaying = true
        player.playImmediately(atRate: clampedRate(effects.rate))
    }

    private func observeRemoteItem(_ item: AVPlayerItem, token: UUID) {
        removeRemoteObservers()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.remotePlayerToken == token,
                      self.isUsingStreamingPlayer,
                      self.isPlaying else { return }
                self.isPlaying = false
                await self.onTrackEnded?()
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            let message = error?.localizedDescription ?? "The audio stream stopped unexpectedly."
            Task { @MainActor [weak self] in
                await self?.handleRemoteFailure(message, token: token)
            }
        }
    }

    private func removeRemoteObservers() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failureObserver {
            NotificationCenter.default.removeObserver(failureObserver)
            self.failureObserver = nil
        }
    }

    private func handleRemoteFailure(_ message: String, token: UUID) async {
        guard remotePlayerToken == token else { return }
        guard isUsingStreamingPlayer, !remotePlaybackFailed else { return }
        remotePlaybackFailed = true
        isPlaying = false
        streamingPlayer?.pause()
        let friendly = "Playback stopped: \(message)"
        playbackErrorMessage = friendly
        hapticsEngine?.stop()
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
        await onPlaybackError?(friendly)
    }

    private func reportLocalFailure(_ error: Error) {
        let message = error.localizedDescription
        playbackErrorMessage = message
        isPlaying = false
        activeDeckScheduled = false
        hapticsEngine?.stop()
        Task { @MainActor [weak self] in
            await self?.onPlaybackError?(message)
        }
    }

    public func pause() {
        guard isPlaying else { return }
        isPlaying = false
        if isUsingStreamingPlayer {
            streamingPlayer?.pause()
        } else if audioEngine.isRunning {
            (activeDeckIsA ? deckA : deckB).pause()
        }
        hapticsEngine?.stop()
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
    }

    public func resume() {
        // LiveContainer (and interruptions / route changes) can deactivate or reset the shared
        // audio session while paused; always reactivate before playing. Never call `play()` on a
        // deck that has no scheduled audio or an engine that isn't running (that raises an ObjC exception).
        guard let track = currentTrack, let stream = activeStream else { return }
        setupAudioSession(preferredSampleRate: nil)

        if isUsingStreamingPlayer {
            guard let player = streamingPlayer, !remotePlaybackFailed else { return }
            playbackErrorMessage = nil
            isPlaying = true
            player.playImmediately(atRate: clampedRate(effects.rate))
        } else {
            guard let file = activeFile else { return }
            let deck = activeDeckIsA ? deckA : deckB
            let engineWasRunning = audioEngine.isRunning
            do {
                try ensureEngineRunning()
            } catch {
                reportLocalFailure(error)
                return
            }
            if !engineWasRunning || !activeDeckScheduled {
                // The engine was stopped (interruption, route change, media services reset) or the
                // deck lost its schedule. Restart from the last known position.
                let startFrame = framePosition(forMs: currentPositionMs, in: file)
                guard scheduleActiveDeck(file: file, startFrame: startFrame) else {
                    isPlaying = false
                    Task { @MainActor [weak self] in
                        await self?.onTrackEnded?()
                    }
                    return
                }
            }
            isPlaying = true
            deck.play()
        }
        hapticsEngine?.start()
        updateNowPlaying(track: track, stream: stream)
    }

    public func seek(toMs positionMs: Int64) {
        let clamped = max(0, durationMs > 0 ? min(durationMs, positionMs) : positionMs)
        currentPositionMs = clamped

        if isUsingStreamingPlayer {
            let cmTime = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 1000)
            streamingPlayer?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let file = activeFile {
            let wasPlaying = isPlaying
            let startFrame = framePosition(forMs: clamped, in: file)
            let deck = activeDeckIsA ? deckA : deckB
            let scheduled = scheduleActiveDeck(file: file, startFrame: startFrame)
            if scheduled {
                if wasPlaying {
                    do {
                        try ensureEngineRunning()
                        deck.play()
                    } catch {
                        reportLocalFailure(error)
                    }
                }
            } else if wasPlaying {
                // Seeking to the very end of the file: move to the next queued track.
                isPlaying = false
                Task { @MainActor [weak self] in
                    await self?.onTrackEnded?()
                }
            }
        }
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
    }

    public func setVolume(_ volume: Float) {
        let finite = volume.isFinite ? volume : 1.0
        userVolume = max(0, min(1, finite))
        let gain = userVolume * replayGainLinear
        if isUsingStreamingPlayer {
            streamingPlayer?.volume = gain
        } else {
            (activeDeckIsA ? deckAMixer : deckBMixer).outputVolume = gain
        }
    }

    public func setRateAndPitch(rate: Float, pitchCents: Float) {
        effects.rate = max(0.25, min(3.0, rate))
        effects.pitchCents = max(-1200, min(1200, pitchCents))
        applyEffectsSettings()
    }

    public func applyEQBands(_ bands: [EQBand], preampDb: Float, enabled: Bool) {
        eq.globalGain = enabled ? max(-24, min(24, preampDb)) : 0
        eq.bypass = !enabled
        for (idx, band) in bands.prefix(eq.bands.count).enumerated() {
            let avBand = eq.bands[idx]
            avBand.filterType = .parametric
            avBand.frequency = max(20, min(20_000, band.frequencyHz))
            avBand.gain = max(-18, min(18, band.gainDb))
            avBand.bandwidth = max(0.1, min(5.0, band.bandwidthOctaves))
            avBand.bypass = band.isBypassed
        }
    }

    public func importAutoEQ(parametricText: String, name: String) throws -> AutoEQProfile {
        let profile = try AutoEQParser.parse(parametricText: parametricText, name: name)
        effects.eqBands = profile.bands
        effects.preampDb = profile.preampDb
        effects.eqEnabled = true
        effects.activeAutoEQName = profile.name
        applyEQBands(profile.bands, preampDb: profile.preampDb, enabled: true)
        return profile
    }

    public func triggerCrossfade(durationSeconds: Double) async {
        let steps = max(8, Int(durationSeconds * 15))
        let sleepNs = UInt64((max(0.2, durationSeconds) / Double(steps)) * 1_000_000_000)

        if !isUsingStreamingPlayer, let incomingFile = standbyFile, let standbyToken, audioEngine.isRunning {
            let incomingDeck = activeDeckIsA ? deckB : deckA
            let outgoingDeck = activeDeckIsA ? deckA : deckB
            let outgoingMixer = activeDeckIsA ? deckAMixer : deckBMixer
            let incomingMixer = activeDeckIsA ? deckBMixer : deckAMixer
            incomingDeck.play()

            for step in 1...steps {
                let progress = Float(step) / Float(steps)
                // Equal-power crossfade curve prevents mid-fade volume dip.
                let outGain = cos(progress * .pi * 0.5) * userVolume * replayGainLinear
                let inGain = sin(progress * .pi * 0.5) * userVolume * replayGainLinear
                outgoingMixer.outputVolume = outGain
                incomingMixer.outputVolume = inGain
                try? await Task.sleep(nanoseconds: sleepNs)
            }
            outgoingDeck.stop()
            outgoingMixer.outputVolume = 0
            incomingMixer.outputVolume = userVolume * replayGainLinear
            activeDeckIsA.toggle()
            activeFile = incomingFile
            activeStartFrame = 0
            activeToken = standbyToken
            activeDeckScheduled = true
            standbyFile = nil
            self.standbyToken = nil
        } else if let incoming = standbyPlayer {
            let outgoing = streamingPlayer
            incoming.playImmediately(atRate: clampedRate(effects.rate))
            for step in 1...steps {
                let progress = Float(step) / Float(steps)
                outgoing?.volume = cos(progress * .pi * 0.5) * userVolume * replayGainLinear
                incoming.volume = sin(progress * .pi * 0.5) * userVolume * replayGainLinear
                try? await Task.sleep(nanoseconds: sleepNs)
            }
            outgoing?.pause()
            streamingPlayer = incoming
            standbyPlayer = nil
            isUsingStreamingPlayer = true
            remotePlaybackFailed = false
            let token = UUID()
            remotePlayerToken = token
            if let item = standbyItem {
                observeRemoteItem(item, token: token)
                standbyItem = nil
            }
            activeFile = nil
            activeDeckScheduled = false
        }
    }

    public func stop() {
        stopTimersAndPlayers()
        isPlaying = false
        currentPositionMs = 0
        durationMs = 0
        activeStream = nil
        currentTrack = nil
        playbackErrorMessage = nil
        remotePlaybackFailed = false
        canvasKeyframePath = nil
        canvasTrackId = nil
        canvasArtwork = nil
        nowPlayingTrackId = nil
        nowPlayingArtwork = nil
        nowPlayingArtworkKey = nil
        hapticsEngine?.stop()
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }

    public func buildSpecs(for stream: ResolvedAudioStream) -> TrackAudioSpecs {
        let outRate = AVAudioSession.sharedInstance().sampleRate
        let depth = stream.bitDepth
        let isHiRes = stream.isLossless && ((depth ?? 0) > 16 || (stream.sampleRateHz ?? 0) > 48_000)
        let pathParts = [
            stream.sourceName,
            stream.codec?.uppercased() ?? stream.mimeType,
            activeRoute?.isExternalDac == true ? "USB DAC" : (activeRoute?.name ?? "Output"),
            "\(Int(outRate)) Hz"
        ]
        return TrackAudioSpecs(
            codec: stream.codec,
            bitrateKbps: stream.bitrateKbps,
            bitDepth: depth,
            sampleRateHz: stream.sampleRateHz,
            outputSampleRateHz: outRate,
            isLossless: stream.isLossless,
            isHiRes: isHiRes,
            isDolbyAtmos: stream.isDolbyAtmos,
            signalPath: pathParts.joined(separator: " → "),
            sourceName: stream.sourceName
        )
    }

    // MARK: - Helpers

    private func clampedRate(_ rate: Float) -> Float {
        let finite = rate.isFinite ? rate : 1.0
        return max(0.25, min(3.0, finite))
    }

    private func persistEffects() {
        guard let data = try? JSONEncoder().encode(effects) else { return }
        AppGroupSync.shared.defaults.set(data, forKey: Self.effectsDefaultsKey)
    }

    private func applyEffectsSettings() {
        guard isConfigured else { return }
        let rate = clampedRate(effects.rate)
        timePitch.rate = rate
        timePitch.pitch = effects.pitchCents
        if let player = streamingPlayer {
            player.rate = isPlaying ? rate : 0
        }
        applyEQBands(effects.eqBands, preampDb: effects.preampDb, enabled: effects.eqEnabled)
        replayGainLinear = computeReplayGainLinear(trackLoudnessDb: activeStream?.loudnessDb)
        setVolume(userVolume)
    }

    private func computeReplayGainLinear(trackLoudnessDb: Double?) -> Float {
        guard effects.replayGainEnabled, let loudness = trackLoudnessDb else { return 1.0 }
        let deltaDb = max(-12.0, min(6.0, effects.targetLufs - loudness))
        return Float(pow(10.0, deltaDb / 20.0))
    }

    private func stopTimersAndPlayers() {
        positionTimer?.cancel()
        positionTimer = nil
        deckA.stop()
        deckB.stop()
        streamingPlayer?.pause()
        streamingPlayer = nil
        standbyPlayer?.pause()
        standbyPlayer = nil
        standbyItem = nil
        removeRemoteObservers()
        remotePlayerToken = UUID()
        activeFile = nil
        standbyFile = nil
        activeStartFrame = 0
        activeDeckScheduled = false
        activeToken = UUID()
        standbyToken = nil
    }

    private func startPositionTicker() {
        positionTimer?.cancel()
        nowPlayingElapsedCounter = 0
        positionTimer = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isPlaying {
                    if self.isUsingStreamingPlayer, let player = self.streamingPlayer {
                        if !self.remotePlaybackFailed,
                           let item = player.currentItem,
                           item.status == .failed {
                            let message = item.error?.localizedDescription ?? "The audio stream could not be played."
                            await self.handleRemoteFailure(message, token: self.remotePlayerToken)
                        } else {
                            let seconds = CMTimeGetSeconds(player.currentTime())
                            if seconds.isFinite && seconds >= 0 {
                                let ms = Int64(seconds * 1000)
                                if ms != self.currentPositionMs {
                                    self.currentPositionMs = ms
                                }
                            }
                            if let duration = player.currentItem?.duration {
                                let durationSeconds = CMTimeGetSeconds(duration)
                                if durationSeconds.isFinite && durationSeconds > 0 {
                                    let ms = Int64(durationSeconds * 1000)
                                    if abs(ms - self.durationMs) > 250 {
                                        self.durationMs = ms
                                    }
                                }
                            }
                        }
                    } else if let file = self.activeFile, self.activeDeckScheduled {
                        let deck = self.activeDeckIsA ? self.deckA : self.deckB
                        if let nodeTime = deck.lastRenderTime,
                           nodeTime.isSampleTimeValid,
                           let playerTime = deck.playerTime(forNodeTime: nodeTime),
                           playerTime.sampleTime >= 0 {
                            let frame = self.activeStartFrame + playerTime.sampleTime
                            let sampleRate = file.processingFormat.sampleRate
                            if sampleRate > 0 {
                                self.currentPositionMs = Int64((Double(max(0, frame)) / sampleRate) * 1000.0)
                            }
                        }
                    }
                    self.nowPlayingElapsedCounter += 1
                    if self.nowPlayingElapsedCounter >= 10 {
                        self.nowPlayingElapsedCounter = 0
                        self.updateNowPlayingElapsed()
                    }
                }
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch {
                    break
                }
            }
        }
    }

    private func refreshActiveRoute() {
        let output = AVAudioSession.sharedInstance().currentRoute.outputs.first
        let portType = output?.portType.rawValue ?? "Speaker"
        let isExternal = output?.portType == .usbAudio || output?.portType == .lineOut || output?.portType == .headphones
        activeRoute = AudioOutputRoute(
            id: output?.uid ?? "default",
            name: output?.portName ?? "Speaker",
            portType: portType,
            maxSampleRateHz: AVAudioSession.sharedInstance().sampleRate,
            isExternalDac: isExternal
        )
    }

    private func observeSystemNotifications() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshActiveRoute()
            }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                guard let self, let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.isPlaying
                    self.pause()
                case .ended:
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if opts.contains(.shouldResume), self.wasPlayingBeforeInterruption {
                        self.wasPlayingBeforeInterruption = false
                        self.resume()
                    }
                @unknown default:
                    break
                }
            }
        }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEngineConfigurationChange()
            }
        }
    }

    private func handleEngineConfigurationChange() {
        refreshActiveRoute()
        guard !isUsingStreamingPlayer, let file = activeFile, isPlaying else { return }
        setupAudioSession(preferredSampleRate: nil)
        isPlaying = false
        let startFrame = framePosition(forMs: currentPositionMs, in: file)
        do {
            try ensureEngineRunning()
            if scheduleActiveDeck(file: file, startFrame: startFrame) {
                isPlaying = true
                (activeDeckIsA ? deckA : deckB).play()
            }
        } catch {
            reportLocalFailure(error)
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: 15), NSNumber(value: 30)]
        center.skipForwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: 15), NSNumber(value: 30)]
        center.skipBackwardCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.hasActiveMedia {
                    self.resume()
                } else if let callback = self.onRemoteCommand {
                    await callback(.playPause)
                }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let cb = self.onRemoteCommand { await cb(.playPause) }
                else { self.isPlaying ? self.pause() : self.resume() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in await self?.onRemoteCommand?(.nextTrack) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in await self?.onRemoteCommand?(.previousTrack) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let targetMs = Int64(posEvent.positionTime * 1000)
            Task { @MainActor [weak self] in
                if let cb = self?.onSeekCommand { await cb(targetMs) }
                else { self?.seek(toMs: targetMs) }
            }
            return .success
        }
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor [weak self] in
                await self?.handleRemoteSkip(intervalSeconds: interval)
            }
            return .success
        }
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor [weak self] in
                await self?.handleRemoteSkip(intervalSeconds: -interval)
            }
            return .success
        }
    }

    private func handleRemoteSkip(intervalSeconds: TimeInterval) async {
        let raw = currentPositionMs + Int64(intervalSeconds * 1000)
        let target = durationMs > 0 ? max(0, min(durationMs, raw)) : max(0, raw)
        if let cb = onSeekCommand {
            await cb(target)
        } else {
            seek(toMs: target)
        }
    }

    // MARK: - Canvas Lock-Screen Artwork

    /// Uses the Canvas keyframe as the Lock Screen / Control Center artwork while Canvas is
    /// active, falling back to the track artwork when `nil`. iOS does not allow third-party
    /// apps to play video on the Lock Screen, so this mirrors the live Canvas loop shown in
    /// Now Playing with its keyframe image.
    public func setCanvasKeyframe(_ url: URL?, trackId: String? = nil) {
        guard let url else {
            let hadCanvas = canvasKeyframePath != nil || canvasArtwork != nil
            canvasKeyframePath = nil
            canvasTrackId = nil
            canvasArtwork = nil
            if hadCanvas { refreshNowPlayingArtworkOverride() }
            return
        }
        let path = url.path
        guard canvasKeyframePath != path else { return }
        canvasKeyframePath = path
        canvasTrackId = trackId
        canvasArtwork = nil
        Task { @MainActor [weak self] in
            let data = await Task.detached(priority: .utility) {
                try? Data(contentsOf: url)
            }.value
            guard let self,
                  !Task.isCancelled,
                  self.canvasKeyframePath == path,
                  self.canvasTrackId == trackId else { return }
            #if canImport(UIKit)
            guard let data, let image = UIImage(data: data) else {
                self.canvasKeyframePath = nil
                return
            }
            self.canvasArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            #else
            _ = data
            #endif
            self.refreshNowPlayingArtworkOverride()
        }
    }

    /// Re-applies the artwork slot on `MPNowPlayingInfoCenter` without touching the rest of the
    /// metadata: prefers the Canvas keyframe **only when it belongs to the track currently
    /// published on the Lock Screen**, otherwise falls back to that track's cached artwork.
    private func refreshNowPlayingArtworkOverride() {
        let center = MPNowPlayingInfoCenter.default()
        guard var info = center.nowPlayingInfo else { return }
        let canvasBelongsToNowPlaying = canvasTrackId == nil
            ? (canvasArtwork != nil)
            : (canvasTrackId == nowPlayingTrackId)
        if let canvasArtwork, canvasBelongsToNowPlaying {
            info[MPMediaItemPropertyArtwork] = canvasArtwork
        } else if let key = currentTrack?.artworkUrl,
                  let cached = nowPlayingArtwork,
                  nowPlayingArtworkKey == key,
                  nowPlayingTrackId == currentTrack?.id {
            info[MPMediaItemPropertyArtwork] = cached
        } else {
            info.removeValue(forKey: MPMediaItemPropertyArtwork)
        }
        center.nowPlayingInfo = info
    }

    // MARK: Now Playing

    private func updateNowPlaying(track: PlayableTrack, stream: ResolvedAudioStream) {
        nowPlayingTrackId = track.id
        let totalMs = max(durationMs, track.durationMs ?? 0)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: Double(totalMs) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(currentPositionMs) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(clampedRate(effects.rate)) : 0.0
        ]
        if let album = track.album, !album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let canvasArtwork, canvasTrackId == nil || canvasTrackId == track.id {
            info[MPMediaItemPropertyArtwork] = canvasArtwork
        } else if let key = track.artworkUrl, let cached = nowPlayingArtwork, nowPlayingArtworkKey == key {
            info[MPMediaItemPropertyArtwork] = cached
        }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
        nowPlayingElapsedCounter = 0
        loadNowPlayingArtworkIfNeeded(track: track)
        _ = stream
    }

    private func loadNowPlayingArtworkIfNeeded(track: PlayableTrack) {
        guard let artworkString = track.artworkUrl,
              !artworkString.isEmpty,
              let artworkURL = URL(string: artworkString) else {
            nowPlayingArtworkKey = nil
            nowPlayingArtwork = nil
            return
        }
        if nowPlayingArtworkKey == artworkString, nowPlayingArtwork != nil { return }
        nowPlayingArtworkKey = artworkString
        nowPlayingArtwork = nil
        let trackID = track.id
        Task { @MainActor [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: artworkURL), !Task.isCancelled else { return }
            guard let self,
                  self.nowPlayingArtworkKey == artworkString,
                  self.currentTrack?.id == trackID,
                  self.nowPlayingTrackId == trackID else { return }
            #if canImport(UIKit)
            guard let image = UIImage(data: data) else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.nowPlayingArtwork = artwork
            // Keep the Canvas keyframe on the Lock Screen while it is the active artwork.
            guard self.canvasArtwork == nil else { return }
            guard var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
            updated[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
            #endif
        }
    }

    private func updateNowPlayingElapsed() {
        let center = MPNowPlayingInfoCenter.default()
        guard var info = center.nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(currentPositionMs) / 1000.0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(clampedRate(effects.rate)) : 0.0
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }
}
