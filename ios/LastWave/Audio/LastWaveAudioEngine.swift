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

@MainActor
@Observable
public final class LastWaveAudioEngine: AudioEngineProtocol {
    public var effects: AudioEffectsSettings = .default {
        didSet { applyEffectsSettings() }
    }
    public private(set) var activeRoute: AudioOutputRoute?
    public private(set) var spectrumLevels: [Float] = Array(repeating: 0, count: 32)
    public private(set) var currentPositionMs: Int64 = 0
    public private(set) var durationMs: Int64 = 0
    public private(set) var isPlaying: Bool = false

    public var onTrackEnded: (@MainActor @Sendable () async -> Void)?
    public var onRemoteCommand: (@MainActor @Sendable (PendingIntentCommand) async -> Void)?
    public var onSeekCommand: (@MainActor @Sendable (Int64) async -> Void)?

    private let audioEngine = AVAudioEngine()
    private let deckA = AVAudioPlayerNode()
    private let deckB = AVAudioPlayerNode()
    private let deckAMixer = AVAudioMixerNode()
    private let deckBMixer = AVAudioMixerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eq = AVAudioUnitEQ(numberOfBands: 15)
    private let masterMixer = AVAudioMixerNode()

    private var activeDeckIsA = true
    private var activeFile: AVAudioFile?
    private var standbyFile: AVAudioFile?
    private var activeStartFrame: AVAudioFramePosition = 0
    private var activeStream: ResolvedAudioStream?
    private var currentTrack: PlayableTrack?
    private var userVolume: Float = 1.0
    private var replayGainLinear: Float = 1.0

    /// Fallback player for remote HTTPS/HLS/Dolby Atmos streams until cached locally.
    private var streamingPlayer: AVPlayer?
    private var standbyPlayer: AVPlayer?
    private var isUsingStreamingPlayer = false
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?

    private var skipSilenceFrameCounter = 0
    private var positionTimer: Task<Void, Never>?
    private var hapticsEngine: MusicHapticsEngine?
    private var isConfigured = false

    public init() {
        self.hapticsEngine = MusicHapticsEngine { [weak self] bars in
            self?.spectrumLevels = bars
        }
        setupAudioSession(preferredSampleRate: nil)
        setupEngineGraph()
        setupRemoteCommands()
        observeSystemNotifications()
        refreshActiveRoute()
    }

    public func attachHapticsEngine(_ haptics: MusicHapticsEngine) {
        self.hapticsEngine = haptics
        if isConfigured {
            installAnalysisTap()
        }
    }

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
            // Leave session best-effort on Simulator environments without hardware route.
        }
    }

    private func setupEngineGraph() {
        guard !isConfigured else { return }
        audioEngine.attach(deckA)
        audioEngine.attach(deckB)
        audioEngine.attach(deckAMixer)
        audioEngine.attach(deckBMixer)
        audioEngine.attach(timePitch)
        audioEngine.attach(eq)
        audioEngine.attach(masterMixer)

        audioEngine.connect(deckA, to: deckAMixer, format: nil)
        audioEngine.connect(deckB, to: deckBMixer, format: nil)
        audioEngine.connect(deckAMixer, to: timePitch, format: nil)
        audioEngine.connect(deckBMixer, to: timePitch, format: nil)
        audioEngine.connect(timePitch, to: eq, format: nil)
        audioEngine.connect(eq, to: masterMixer, format: nil)
        audioEngine.connect(masterMixer, to: audioEngine.mainMixerNode, format: nil)

        applyEQBands(effects.eqBands, preampDb: effects.preampDb, enabled: effects.eqEnabled)
        installAnalysisTap()
        audioEngine.prepare()
        isConfigured = true
    }

    private func installAnalysisTap() {
        let mixer = masterMixer
        let format = mixer.outputFormat(forBus: 0)
        let sampleRate = format.sampleRate
        guard sampleRate > 0 else { return }
        let bridge = self.hapticsEngine?.makeTapBridge()
        mixer.removeTap(onBus: 0)
        mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }

            // Compute RMS dB and run FFT synchronously while buffer memory is valid.
            var rms: Float = 0
            vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))
            let db = 20.0 * log10(max(rms, 0.000_01))

            bridge?.processPCM(samples: channelData, frameCount: frameCount, sampleRate: sampleRate)

            Task { @MainActor [weak self] in
                self?.evaluateSkipSilence(rmsDb: db)
            }
        }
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

    public func loadAndPlay(stream: ResolvedAudioStream, track: PlayableTrack, startPositionMs: Int64 = 0) async throws {
        stopTimersAndPlayers()
        self.activeStream = stream
        self.currentTrack = track
        self.replayGainLinear = computeReplayGainLinear(trackLoudnessDb: stream.loudnessDb)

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

        hapticsEngine?.start()
        updateNowPlaying(track: track, stream: stream)
        startPositionTicker()
    }

    public func prepareStandby(stream: ResolvedAudioStream, track: PlayableTrack) async throws {
        if stream.url.isFileURL {
            let file = try AVAudioFile(forReading: stream.url)
            self.standbyFile = file
            let standbyDeck = activeDeckIsA ? deckB : deckA
            let standbyMixer = activeDeckIsA ? deckBMixer : deckAMixer
            standbyDeck.stop()
            standbyMixer.outputVolume = 0
            standbyDeck.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.onTrackEnded?()
                }
            }
        } else {
            let asset = AVURLAsset(
                url: stream.url,
                options: stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
            )
            let item = AVPlayerItem(asset: asset)
            standbyPlayer = AVPlayer(playerItem: item)
            standbyPlayer?.volume = 0
        }
    }

    private func playLocalFile(url: URL, startPositionMs: Int64) throws {
        isUsingStreamingPlayer = false
        let file = try AVAudioFile(forReading: url)
        self.activeFile = file
        let sampleRate = file.processingFormat.sampleRate
        self.durationMs = Int64((Double(file.length) / sampleRate) * 1000.0)
        self.activeStartFrame = max(0, min(file.length, AVAudioFramePosition(Double(startPositionMs) / 1000.0 * sampleRate)))
        self.currentPositionMs = startPositionMs

        let deck = activeDeckIsA ? deckA : deckB
        let mixer = activeDeckIsA ? deckAMixer : deckBMixer
        let otherMixer = activeDeckIsA ? deckBMixer : deckAMixer

        deck.stop()
        if !audioEngine.isRunning {
            try audioEngine.start()
        }

        mixer.outputVolume = userVolume * replayGainLinear
        otherMixer.outputVolume = 0
        applyEffectsSettings()

        let framesRemaining = AVAudioFrameCount(max(0, file.length - activeStartFrame))
        deck.scheduleSegment(
            file,
            startingFrame: activeStartFrame,
            frameCount: framesRemaining,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, !self.isUsingStreamingPlayer else { return }
                await self.onTrackEnded?()
            }
        }
        deck.play()
        isPlaying = true
    }

    private func playRemoteStream(stream: ResolvedAudioStream, startPositionMs: Int64) {
        isUsingStreamingPlayer = true
        let asset = AVURLAsset(
            url: stream.url,
            options: stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        )
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.volume = userVolume * replayGainLinear
        player.automaticallyWaitsToMinimizeStalling = true
        self.streamingPlayer = player

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.onTrackEnded?()
            }
        }

        if startPositionMs > 0 {
            let target = CMTime(seconds: Double(startPositionMs) / 1000.0, preferredTimescale: 1000)
            player.seek(to: target)
        }
        player.rate = effects.rate
        isPlaying = true
        durationMs = currentTrack?.durationMs ?? 0
    }

    public func pause() {
        isPlaying = false
        if isUsingStreamingPlayer {
            streamingPlayer?.pause()
        } else {
            (activeDeckIsA ? deckA : deckB).pause()
        }
        hapticsEngine?.stop()
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
    }

    public func resume() {
        // LiveContainer (and interruptions / route changes) can deactivate or reset the
        // shared audio session while we're paused; always reactivate before playing so
        // background audio and lock-screen transport controls keep working.
        setupAudioSession(preferredSampleRate: nil)
        isPlaying = true
        if isUsingStreamingPlayer {
            streamingPlayer?.playImmediately(atRate: effects.rate)
        } else {
            if !audioEngine.isRunning {
                try? audioEngine.start()
            }
            (activeDeckIsA ? deckA : deckB).play()
        }
        hapticsEngine?.start()
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
    }

    public func seek(toMs positionMs: Int64) {
        let clamped = max(0, durationMs > 0 ? min(durationMs, positionMs) : positionMs)
        currentPositionMs = clamped
        if isUsingStreamingPlayer {
            let cmTime = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 1000)
            streamingPlayer?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let file = activeFile {
            let wasPlaying = isPlaying
            let sr = file.processingFormat.sampleRate
            let frame = max(0, min(file.length, AVAudioFramePosition(Double(clamped) / 1000.0 * sr)))
            activeStartFrame = frame
            let deck = activeDeckIsA ? deckA : deckB
            deck.stop()
            let remaining = AVAudioFrameCount(max(0, file.length - frame))
            deck.scheduleSegment(file, startingFrame: frame, frameCount: remaining, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isPlaying, !self.isUsingStreamingPlayer else { return }
                    await self.onTrackEnded?()
                }
            }
            if wasPlaying { deck.play() }
        }
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
    }

    public func setVolume(_ volume: Float) {
        userVolume = max(0, min(1, volume))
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

        if !isUsingStreamingPlayer, standbyFile != nil {
            let outgoingMixer = activeDeckIsA ? deckAMixer : deckBMixer
            let incomingMixer = activeDeckIsA ? deckBMixer : deckAMixer
            let incomingDeck = activeDeckIsA ? deckB : deckA
            let outgoingDeck = activeDeckIsA ? deckA : deckB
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
            activeDeckIsA.toggle()
            activeFile = standbyFile
            standbyFile = nil
            activeStartFrame = 0
        } else if let incoming = standbyPlayer {
            let outgoing = streamingPlayer
            incoming.playImmediately(atRate: effects.rate)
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
        }
    }

    public func stop() {
        stopTimersAndPlayers()
        isPlaying = false
        currentPositionMs = 0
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

    private func applyEffectsSettings() {
        timePitch.rate = effects.rate
        timePitch.pitch = effects.pitchCents
        streamingPlayer?.rate = isPlaying ? effects.rate : 0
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
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    private func startPositionTicker() {
        positionTimer?.cancel()
        positionTimer = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isPlaying {
                    if self.isUsingStreamingPlayer, let player = self.streamingPlayer {
                        let seconds = CMTimeGetSeconds(player.currentTime())
                        if seconds.isFinite && seconds >= 0 {
                            self.currentPositionMs = Int64(seconds * 1000)
                        }
                        if let dur = player.currentItem?.duration {
                            let dSec = CMTimeGetSeconds(dur)
                            if dSec.isFinite && dSec > 0 {
                                self.durationMs = Int64(dSec * 1000)
                            }
                        }
                    } else if let file = self.activeFile {
                        let deck = self.activeDeckIsA ? self.deckA : self.deckB
                        if let nodeTime = deck.lastRenderTime,
                           let playerTime = deck.playerTime(forNodeTime: nodeTime) {
                            let frame = self.activeStartFrame + playerTime.sampleTime
                            let seconds = Double(max(0, frame)) / file.processingFormat.sampleRate
                            self.currentPositionMs = Int64(seconds * 1000)
                        }
                    }
                    self.updateNowPlayingElapsed()
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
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
                    self.pause()
                case .ended:
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if opts.contains(.shouldResume) {
                        self.resume()
                    }
                @unknown default:
                    break
                }
            }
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

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.resume() }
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
    }

    private func updateNowPlaying(track: PlayableTrack, stream: ResolvedAudioStream) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: Double(max(durationMs, track.durationMs ?? 0)) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(currentPositionMs) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? effects.rate : 0.0
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused

        if let artworkString = track.artworkUrl, let artworkURL = URL(string: artworkString) {
            Task.detached(priority: .utility) {
                guard let (data, _) = try? await URLSession.shared.data(from: artworkURL) else { return }
                #if canImport(UIKit)
                guard let image = UIImage(data: data) else { return }
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                await MainActor.run {
                    var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    updated[MPMediaItemPropertyArtwork] = artwork
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
                }
                #endif
            }
        }
        _ = stream
    }

    private func updateNowPlayingElapsed() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(currentPositionMs) / 1000.0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? effects.rate : 0.0
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }
}
