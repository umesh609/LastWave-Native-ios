import Accelerate
import CoreHaptics
import Foundation
import os
#if canImport(AudioToolbox)
import AudioToolbox
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - LiveContainer-Safe Taptic Engine Fallback

@MainActor
private enum TapticFallback {
    #if canImport(UIKit)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    #endif
    private static var lastFireTime: TimeInterval = 0

    static func prepare() {
        #if canImport(UIKit)
        heavy.prepare()
        rigid.prepare()
        medium.prepare()
        #endif
    }

    static func pulseKick(strength: Float, isSharp: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFireTime >= 0.088 else { return }
        lastFireTime = now
        #if canImport(UIKit)
        let intensity = CGFloat(max(0.60, min(1.0, strength)))
        if isSharp {
            rigid.impactOccurred(intensity: intensity)
            rigid.prepare()
        } else {
            heavy.impactOccurred(intensity: intensity)
            heavy.prepare()
        }
        #endif
        #if canImport(AudioToolbox)
        // Silent Taptic Engine "Pop" (1520) passes through sandboxed hosts like LiveContainer.
        AudioServicesPlaySystemSound(1520)
        #endif
    }

    static func pulseAccent(strength: Float, isHigh: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFireTime >= 0.105 else { return }
        lastFireTime = now
        #if canImport(UIKit)
        let intensity = CGFloat(max(0.45, min(0.95, strength)))
        if isHigh {
            rigid.impactOccurred(intensity: intensity * 0.85)
            rigid.prepare()
        } else {
            medium.impactOccurred(intensity: intensity)
            medium.prepare()
        }
        #endif
        #if canImport(AudioToolbox)
        AudioServicesPlaySystemSound(1519)
        #endif
    }

    static func playPreviewGroove(scale: Float) {
        let kick = max(0.70, min(1.0, scale))
        let tick = max(0.55, min(0.95, 0.82 * scale))
        #if canImport(UIKit)
        heavy.impactOccurred(intensity: CGFloat(kick))
        heavy.prepare()
        #endif
        #if canImport(AudioToolbox)
        AudioServicesPlaySystemSound(1520)
        #endif
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(165))
            #if canImport(UIKit)
            rigid.impactOccurred(intensity: CGFloat(tick))
            rigid.prepare()
            #endif
            #if canImport(AudioToolbox)
            AudioServicesPlaySystemSound(1519)
            #endif
            try? await Task.sleep(for: .milliseconds(130))
            #if canImport(UIKit)
            medium.impactOccurred(intensity: CGFloat(kick * 0.9))
            medium.prepare()
            #endif
            try? await Task.sleep(for: .milliseconds(110))
            #if canImport(UIKit)
            heavy.impactOccurred(intensity: CGFloat(kick))
            heavy.prepare()
            #endif
            #if canImport(AudioToolbox)
            AudioServicesPlaySystemSound(1520)
            #endif
        }
    }
}

// MARK: - Accelerate / vDSP 3-Band FFT Beat & Onset Analyzer

/// Rebuilt from umesh609/LastWave-Native-ios `feat/ios-port` `MusicHapticsEngine.swift`.
/// Analyzes sub-bass kick (28–165 Hz), vocal phrasing (260–2400 Hz), and crisp hi-hat/snare (2400–8500 Hz)
/// using pre-allocated scratch buffers so real-time audio taps stay jitter-free.
final class HapticFFTAnalyzer: @unchecked Sendable {
    enum PulseKind: Sendable {
        case none
        case kick
        case vocal
        case crispHigh
    }

    struct Result: Sendable {
        let bassEnergy: Float
        let overallEnergy: Float
        let kind: PulseKind
        let drive: Float
        let isSharp: Bool
        let spectrum32: [Float]?
    }

    private let fftSize = 1024
    private let halfFFT = 512
    private let fftSetup: FFTSetup?
    private let window: [Float]
    private let lock = NSLock()

    // Reusable scratch buffers
    private var monoBuf = [Float](repeating: 0, count: 1024)
    private var realBuf = [Float](repeating: 0, count: 512)
    private var imagBuf = [Float](repeating: 0, count: 512)
    private var magBuf = [Float](repeating: 0, count: 512)
    private var barsBuf = [Float](repeating: 0, count: 32)
    private var smoothedSpectrum = [Float](repeating: 0, count: 32)

    // 3-band adaptive envelope state
    private var fastBassEnv: Float = 0
    private var slowBassEnv: Float = 0.01
    private var fastVocalEnv: Float = 0
    private var slowVocalEnv: Float = 0.01
    private var fastHighEnv: Float = 0
    private var slowHighEnv: Float = 0.006
    private var bassPeak: Float = 0.05
    private var vocalPeak: Float = 0.05
    private var highPeak: Float = 0.03
    private var lastTriggerTime: TimeInterval = 0
    private var lastKickTime: TimeInterval = 0
    private var lastHighTime: TimeInterval = 0
    private var lastWasKick = false
    private var lastSpectrumEmitTime: TimeInterval = 0

    private let minPulseSpacingSec: TimeInterval = 0.068
    private let bassCooldownSec: TimeInterval = 0.090
    private let highCooldownSec: TimeInterval = 0.100

    init() {
        self.fftSetup = vDSP_create_fftsetup(vDSP_Length(10), FFTRadix(kFFTRadix2))
        var w = [Float](repeating: 0, count: 1024)
        vDSP_hann_window(&w, 1024, Int32(vDSP_HANN_NORM))
        self.window = w
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    func analyze(
        samples: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Double,
        config: MusicHapticsConfig,
        highRefreshSpectrum: Bool
    ) -> Result? {
        guard frameCount >= 64, sampleRate >= 8_000 else { return nil }
        lock.lock()
        defer { lock.unlock() }

        let copyCount = min(frameCount, fftSize)
        for i in 0..<copyCount {
            monoBuf[i] = samples[i]
        }
        if copyCount < fftSize {
            for i in copyCount..<fftSize {
                monoBuf[i] = 0
            }
        }

        monoBuf.withUnsafeMutableBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            vDSP_vmul(base, 1, window, 1, base, 1, vDSP_Length(fftSize))
        }

        realBuf.withUnsafeMutableBufferPointer { rBuf in
            imagBuf.withUnsafeMutableBufferPointer { iBuf in
                guard let realPtr = rBuf.baseAddress, let imagPtr = iBuf.baseAddress else { return }
                var split = DSPSplitComplex(realp: realPtr, imagp: imagPtr)
                monoBuf.withUnsafeBytes { raw in
                    if let complexPtr = raw.bindMemory(to: DSPComplex.self).baseAddress {
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfFFT))
                    }
                }
                if let setup = fftSetup {
                    vDSP_fft_zrip(setup, &split, 1, vDSP_Length(10), FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &magBuf, 1, vDSP_Length(halfFFT))
                }
            }
        }

        let binHz = Float(sampleRate) / Float(fftSize)
        let maxBin = max(1, magBuf.count - 1)
        let bassStart = min(maxBin, max(1, Int(28 / binHz)))
        let bassEnd = min(maxBin, max(bassStart + 1, Int(165 / binHz)))
        let vocalStart = min(maxBin, max(bassEnd + 1, Int(260 / binHz)))
        let vocalEnd = min(maxBin, max(vocalStart, Int(2_400 / binHz)))
        let highStart = min(maxBin, max(vocalEnd + 1, Int(2_400 / binHz)))
        let highEnd = min(maxBin, max(highStart, Int(8_500 / binHz)))

        let bassBoost = config.preset.bassBoostMultiplier
        let bassEnergy = bandRMS(start: bassStart, end: bassEnd) * bassBoost
        let vocalEnergy = bandRMS(start: vocalStart, end: vocalEnd)
        let highEnergy = bandRMS(start: highStart, end: highEnd)

        fastBassEnv = bassEnergy > fastBassEnv ? (fastBassEnv * 0.42 + bassEnergy * 0.58) : (fastBassEnv * 0.85 + bassEnergy * 0.15)
        slowBassEnv = slowBassEnv * 0.96 + bassEnergy * 0.04
        fastVocalEnv = vocalEnergy > fastVocalEnv ? (fastVocalEnv * 0.48 + vocalEnergy * 0.52) : (fastVocalEnv * 0.88 + vocalEnergy * 0.12)
        slowVocalEnv = slowVocalEnv * 0.95 + vocalEnergy * 0.05
        fastHighEnv = highEnergy > fastHighEnv ? (fastHighEnv * 0.35 + highEnergy * 0.65) : (fastHighEnv * 0.82 + highEnergy * 0.18)
        slowHighEnv = slowHighEnv * 0.94 + highEnergy * 0.06

        bassPeak = max(fastBassEnv, max(bassPeak * 0.994, 0.006))
        vocalPeak = max(fastVocalEnv, max(vocalPeak * 0.994, 0.006))
        highPeak = max(fastHighEnv, max(highPeak * 0.993, 0.004))

        let normBass = min(1, max(0, fastBassEnv / bassPeak))
        let normVocal = min(1, max(0, fastVocalEnv / vocalPeak))
        let normHigh = min(1, max(0, fastHighEnv / highPeak))

        let bassRatio = fastBassEnv / max(slowBassEnv, 0.003)
        let vocalRatio = fastVocalEnv / max(slowVocalEnv, 0.003)
        let highRatio = fastHighEnv / max(slowHighEnv, 0.0025)

        let now = ProcessInfo.processInfo.systemUptime
        let isKick = (now - lastKickTime >= bassCooldownSec) && fastBassEnv > 0.0045 && bassRatio > 1.18 && normBass > 0.34
        let isAccent = fastVocalEnv > 0.004 && vocalRatio > 1.20 && normVocal > 0.36
        let isCrispHigh = (now - lastHighTime >= highCooldownSec) && fastHighEnv > 0.003 && highRatio > 1.38 && normHigh > 0.42

        var drive: Float = 0
        var kind: PulseKind = .none
        var sharp = false

        if isKick || isAccent || isCrispHigh {
            let preempts = isKick && !lastWasKick
            if preempts || (now - lastTriggerTime >= minPulseSpacingSec) {
                switch config.mode {
                case .bassAndBeats:
                    if isKick {
                        drive = max(powf(normBass, 0.72), 0.72)
                        kind = .kick
                        sharp = bassRatio > 1.38
                    }
                case .vocalsOnly:
                    if !isKick && isAccent {
                        drive = max(powf(normVocal, 0.75), 0.58)
                        kind = .vocal
                        sharp = vocalRatio > 1.32
                    }
                case .wholeSong:
                    if isKick {
                        drive = max(powf(normBass, 0.72), 0.72)
                        kind = .kick
                        sharp = bassRatio > 1.38
                    } else if isAccent {
                        drive = max(powf(normVocal, 0.78) * 0.92, 0.54)
                        kind = .vocal
                        sharp = vocalRatio > 1.32
                    } else if isCrispHigh {
                        drive = min(0.86, max(0.45, normHigh * 0.88))
                        kind = .crispHigh
                        sharp = true
                    }
                }
                if kind != .none && drive >= 0.08 {
                    lastTriggerTime = now
                    lastWasKick = (kind == .kick)
                    if kind == .kick { lastKickTime = now }
                    if kind == .crispHigh { lastHighTime = now }
                }
            }
        }

        // Compute log-spaced 32-bar spectrum at ~22 Hz (or ~55 Hz on ProMotion).
        var emittedSpectrum: [Float]?
        let minStep = (highRefreshSpectrum && !ProcessInfo.processInfo.isLowPowerModeEnabled) ? 0.018 : 0.045
        if now - lastSpectrumEmitTime >= minStep {
            lastSpectrumEmitTime = now
            let minHz: Float = 36
            let maxHz: Float = min(14_000, Float(sampleRate) * 0.45)
            let logRatio = log(maxHz / minHz)
            for b in 0..<32 {
                let f0 = minHz * exp(logRatio * Float(b) / 32.0)
                let f1 = minHz * exp(logRatio * Float(b + 1) / 32.0)
                let i0 = min(maxBin, max(1, Int(f0 / binHz)))
                let i1 = min(maxBin, max(i0, Int(f1 / binHz)))
                let rms = bandRMS(start: i0, end: i1)
                let raw = min(1.0, max(0.0, powf(rms * 26.0, 0.58)))
                let prev = smoothedSpectrum[b]
                smoothedSpectrum[b] = raw > prev ? (prev * 0.35 + raw * 0.65) : (prev * 0.72 + raw * 0.28)
                barsBuf[b] = smoothedSpectrum[b]
            }
            emittedSpectrum = barsBuf
        }

        return Result(
            bassEnergy: normBass,
            overallEnergy: max(normBass, max(normVocal * 0.82, normHigh * 0.55)),
            kind: kind,
            drive: drive,
            isSharp: sharp,
            spectrum32: emittedSpectrum
        )
    }

    private func bandRMS(start: Int, end: Int) -> Float {
        guard start <= end else { return 0 }
        var sum: Float = 0
        for i in start...end { sum += magBuf[i] }
        return sqrt(sum / Float(end - start + 1)) / Float(fftSize)
    }
}

// MARK: - CoreHaptics + Taptic Fallback Engine

/// CoreHaptics + Accelerate/vDSP 3-band FFT engine rebuilt from umesh609/LastWave-Native-ios `feat/ios-port`.
/// Keeps `isAutoShutdownEnabled = false` during active playback for zero-latency bass drops, plays layered
/// transient + resonant sub-bass decay curves, and automatically switches to LiveContainer-safe Taptic
/// fallback (`UIImpactFeedbackGenerator` + `AudioServicesPlaySystemSound(1520/1519)`) if CoreHaptics stops.
@MainActor
public final class MusicHapticsEngine: MusicHapticsEngineProtocol {
    public static let shared = MusicHapticsEngine()

    public let state = MusicHapticsState()
    public private(set) var activeBackendLabel: String = "CoreHaptics (Auto)"

    fileprivate struct SharedRuntimeState: Sendable {
        var config = MusicHapticsConfig()
        var isPlaying = false
        var highRefreshSpectrum = false
        var coreHapticsFailed = false
        var recentStops: [TimeInterval] = []
    }

    public final class HapticsTapBridge: Sendable {
        private let analyzer: HapticFFTAnalyzer
        private let runtimeLock: OSAllocatedUnfairLock<SharedRuntimeState>
        private let emit: @Sendable ([Float]?, Float, Bool, HapticFFTAnalyzer.PulseKind, Float, Bool) -> Void

        fileprivate init(
            analyzer: HapticFFTAnalyzer,
            runtimeLock: OSAllocatedUnfairLock<SharedRuntimeState>,
            emit: @escaping @Sendable ([Float]?, Float, Bool, HapticFFTAnalyzer.PulseKind, Float, Bool) -> Void
        ) {
            self.analyzer = analyzer
            self.runtimeLock = runtimeLock
            self.emit = emit
        }

        public func processPCM(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double) {
            let snapshot = runtimeLock.withLock { $0 }
            guard let result = analyzer.analyze(
                samples: samples,
                frameCount: frameCount,
                sampleRate: sampleRate,
                config: snapshot.config,
                highRefreshSpectrum: snapshot.highRefreshSpectrum
            ) else { return }

            let shouldPulse = snapshot.isPlaying
                && snapshot.config.enabled
                && result.kind != .none
                && !(snapshot.config.pauseInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled)

            if result.spectrum32 != nil || shouldPulse {
                let scaled = min(1.0, result.drive * MusicHapticsEngine.effectiveAmplitudeScale(for: snapshot.config.preset))
                emit(result.spectrum32, result.bassEnergy, shouldPulse, result.kind, scaled, result.isSharp)
            }
        }
    }

    private let analyzer = HapticFFTAnalyzer()
    private let runtimeLock = OSAllocatedUnfairLock(initialState: SharedRuntimeState())
    private let workQueue = DispatchQueue(label: "com.lastwave.ios.haptics", qos: .userInteractive)
    private var engine: CHHapticEngine?
    private var engineStarted = false
    private var onSpectrumUpdate: (@MainActor @Sendable ([Float]) -> Void)?
    private var powerObserver: NSObjectProtocol?

    public init(onSpectrumUpdate: (@MainActor @Sendable ([Float]) -> Void)? = nil) {
        self.onSpectrumUpdate = onSpectrumUpdate
        state.isHardwareSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        loadPersistedConfig()
        refreshBackendLabel()
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcileEngine()
            }
        }
    }

    public func setSpectrumHandler(_ handler: (@MainActor @Sendable ([Float]) -> Void)?) {
        self.onSpectrumUpdate = handler
    }

    public func setHighRefreshEnabled(_ enabled: Bool) {
        runtimeLock.withLock { $0.highRefreshSpectrum = enabled }
    }

    public func updateConfig(_ config: MusicHapticsConfig) {
        state.config = config
        runtimeLock.withLock {
            let modeChanged = $0.config.engineMode != config.engineMode
            $0.config = config
            if modeChanged {
                $0.coreHapticsFailed = false
                $0.recentStops.removeAll()
            }
        }
        persistConfig(config)
        refreshBackendLabel()
        reconcileEngine()
    }

    public func setEnabled(_ enabled: Bool) {
        var next = state.config
        next.enabled = enabled
        updateConfig(next)
    }

    public func toggle() {
        setEnabled(!state.config.enabled)
    }

    public func start() {
        runtimeLock.withLock { $0.isPlaying = true }
        reconcileEngine()
    }

    public func stop() {
        runtimeLock.withLock { $0.isPlaying = false }
        engineStarted = false
        state.isActive = false
        state.currentBassEnergy = 0
        engine?.stop(completionHandler: nil)
    }

    /// Plays the 3-beat groove preview (kick thump, crisp snare tick, double-kick finish).
    public func triggerPreviewPulse() {
        let scale = Self.effectiveAmplitudeScale(for: state.config.preset)
        if shouldUseTapticFallback() {
            TapticFallback.playPreviewGroove(scale: scale)
            return
        }
        ensureEngineStarted()
        guard !shouldUseTapticFallback(), let engine else {
            TapticFallback.playPreviewGroove(scale: scale)
            return
        }
        let kickStrong = max(0.56, min(1.0, scale))
        let tickStrong = max(0.42, min(0.95, 0.78 * scale))
        let events: [CHHapticEvent] = [
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: kickStrong),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.78)
                ],
                relativeTime: 0.0
            ),
            CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: kickStrong * 0.85),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22)
                ],
                relativeTime: 0.008,
                duration: 0.072
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: tickStrong),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.92)
                ],
                relativeTime: 0.165
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: kickStrong * 0.88),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.66)
                ],
                relativeTime: 0.295
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: kickStrong),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.85)
                ],
                relativeTime: 0.405
            ),
            CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: kickStrong * 0.82),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.18)
                ],
                relativeTime: 0.413,
                duration: 0.088
            )
        ]
        guard let pattern = try? CHHapticPattern(events: events, parameters: []),
              let player = try? engine.makePlayer(with: pattern) else {
            TapticFallback.playPreviewGroove(scale: scale)
            return
        }
        do {
            try player.start(atTime: 0)
        } catch {
            markCoreHapticsFailure()
            TapticFallback.playPreviewGroove(scale: scale)
        }
    }

    public func processPCMBuffer(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double) {
        analyzeAndDispatchPCM(samples: samples, frameCount: frameCount, sampleRate: sampleRate)
    }

    /// Safe to invoke directly from an `AVAudioEngine` tap thread.
    public nonisolated func analyzeAndDispatchPCM(
        samples: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Double
    ) {
        let snapshot = runtimeLock.withLock { $0 }
        guard let result = analyzer.analyze(
            samples: samples,
            frameCount: frameCount,
            sampleRate: sampleRate,
            config: snapshot.config,
            highRefreshSpectrum: snapshot.highRefreshSpectrum
        ) else { return }

        let shouldPulse = snapshot.isPlaying
            && snapshot.config.enabled
            && result.kind != .none
            && !(snapshot.config.pauseInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled)

        if result.spectrum32 != nil || shouldPulse {
            let scaled = min(1.0, result.drive * Self.effectiveAmplitudeScale(for: snapshot.config.preset))
            let kind = result.kind
            let isSharp = result.isSharp
            let spectrum = result.spectrum32
            let bass = result.bassEnergy
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let spectrum {
                    self.state.currentBassEnergy = bass
                    self.onSpectrumUpdate?(spectrum)
                }
                if shouldPulse {
                    self.state.lastBeatTimestamp = Date()
                    self.dispatchPulse(kind: kind, strength: scaled, isSharp: isSharp)
                }
            }
        }
    }

    /// Creates a Sendable tap bridge so AVAudioEngine render threads never hop to @MainActor for FFT work.
    public func makeTapBridge() -> HapticsTapBridge {
        Self.makeTapBridgeNonisolated(analyzer: analyzer, runtimeLock: runtimeLock, owner: self)
    }

    private nonisolated static func makeTapBridgeNonisolated(
        analyzer: HapticFFTAnalyzer,
        runtimeLock: OSAllocatedUnfairLock<SharedRuntimeState>,
        owner: MusicHapticsEngine
    ) -> HapticsTapBridge {
        HapticsTapBridge(analyzer: analyzer, runtimeLock: runtimeLock) { [weak owner] spectrum, bass, shouldPulse, kind, strength, isSharp in
            Task { @MainActor [weak owner] in
                guard let owner else { return }
                if let spectrum {
                    owner.state.currentBassEnergy = bass
                    owner.onSpectrumUpdate?(spectrum)
                }
                if shouldPulse {
                    owner.state.lastBeatTimestamp = Date()
                    owner.dispatchPulse(kind: kind, strength: strength, isSharp: isSharp)
                }
            }
        }
    }

    // Stronger scaling ported from feat/ios-port (.light 0.62, .medium 0.88, .strong 1.00).
    fileprivate nonisolated static func effectiveAmplitudeScale(for preset: MusicHapticsPreset) -> Float {
        switch preset {
        case .subtle: return 0.62
        case .balanced: return 0.88
        case .bassBoost: return 1.00
        }
    }

    private func dispatchPulse(kind: HapticFFTAnalyzer.PulseKind, strength: Float, isSharp: Bool) {
        // When user explicitly chooses iOS 18 system Music Haptics, yield tactile rendering to the OS.
        if state.config.engineMode == .iosMusicHaptics { return }

        if shouldUseTapticFallback() {
            switch kind {
            case .kick: TapticFallback.pulseKick(strength: strength, isSharp: isSharp)
            case .vocal: TapticFallback.pulseAccent(strength: strength, isHigh: false)
            case .crispHigh: TapticFallback.pulseAccent(strength: strength, isHigh: true)
            case .none: break
            }
            return
        }

        ensureEngineStarted()
        if shouldUseTapticFallback() || !engineStarted {
            switch kind {
            case .kick: TapticFallback.pulseKick(strength: strength, isSharp: isSharp)
            case .vocal: TapticFallback.pulseAccent(strength: strength, isHigh: false)
            case .crispHigh: TapticFallback.pulseAccent(strength: strength, isHigh: true)
            case .none: break
            }
            return
        }

        switch kind {
        case .kick: playKickPulse(strength: strength, isSharp: isSharp)
        case .vocal: playVocalPulse(strength: strength, isSharp: isSharp)
        case .crispHigh: playCrispTick(strength: strength)
        case .none: break
        }
    }

    private func shouldUseTapticFallback() -> Bool {
        let (mode, failed) = runtimeLock.withLock { ($0.config.engineMode, $0.coreHapticsFailed) }
        switch mode {
        case .iosMusicHaptics:
            return false
        case .coreHapticsDsp:
            return !CHHapticEngine.capabilitiesForHardware().supportsHaptics
        case .auto:
            if !CHHapticEngine.capabilitiesForHardware().supportsHaptics { return true }
            return failed
        }
    }

    private func refreshBackendLabel() {
        let (mode, failed) = runtimeLock.withLock { ($0.config.engineMode, $0.coreHapticsFailed) }
        switch mode {
        case .iosMusicHaptics:
            activeBackendLabel = "iOS 18 Music Haptics"
        case .coreHapticsDsp:
            activeBackendLabel = CHHapticEngine.capabilitiesForHardware().supportsHaptics && !failed
                ? "CoreHaptics" : "CoreHaptics Unavailable"
        case .auto:
            if !CHHapticEngine.capabilitiesForHardware().supportsHaptics {
                activeBackendLabel = "Taptic Fallback (No CoreHaptics)"
            } else {
                activeBackendLabel = failed ? "Taptic Fallback (Auto-switched)" : "CoreHaptics (Auto)"
            }
        }
    }

    private func markCoreHapticsFailure() {
        runtimeLock.withLock {
            if $0.config.engineMode == .auto {
                $0.coreHapticsFailed = true
            }
        }
        refreshBackendLabel()
    }

    private func recordEngineStop() {
        let now = ProcessInfo.processInfo.systemUptime
        let switched = runtimeLock.withLock { s -> Bool in
            s.recentStops.removeAll { now - $0 > 4.0 }
            s.recentStops.append(now)
            if s.config.engineMode == .auto && s.recentStops.count >= 2 {
                s.coreHapticsFailed = true
                return true
            }
            return false
        }
        if switched {
            refreshBackendLabel()
            TapticFallback.prepare()
        }
    }

    private func reconcileEngine() {
        let snapshot = runtimeLock.withLock { $0 }
        let shouldRun = snapshot.isPlaying && snapshot.config.enabled
        if !shouldRun || (snapshot.config.pauseInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled) {
            if engineStarted {
                engineStarted = false
                engine?.stop(completionHandler: nil)
            }
            state.isActive = false
            return
        }
        if snapshot.config.engineMode == .iosMusicHaptics {
            state.isActive = true
            return
        }
        if shouldUseTapticFallback() {
            if engineStarted {
                engineStarted = false
                engine?.stop(completionHandler: nil)
            }
            TapticFallback.prepare()
            state.isActive = true
        } else {
            ensureEngineStarted()
        }
    }

    private func ensureEngineStarted() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            do {
                let created = try CHHapticEngine()
                // Purely tactile so CoreHaptics never steals AVAudioEngine audio routing.
                created.playsHapticsOnly = true
                // Stay warm during active playback so sub-bass drops never incur wake latency.
                created.isAutoShutdownEnabled = false
                created.stoppedHandler = Self.makeStoppedHandler(owner: self)
                created.resetHandler = Self.makeResetHandler(owner: self)
                self.engine = created
            } catch {
                markCoreHapticsFailure()
                return
            }
        }
        guard !engineStarted else { return }
        do {
            try engine?.start()
            engineStarted = true
            state.isActive = true
        } catch {
            engineStarted = false
            state.isActive = false
            markCoreHapticsFailure()
        }
    }

    /// Created in a `nonisolated` context so CoreHaptics' background callbacks never trigger
    /// Swift 6 `@MainActor` dynamic isolation traps.
    private nonisolated static func makeStoppedHandler(owner: MusicHapticsEngine) -> @Sendable (CHHapticEngine.StoppedReason) -> Void {
        { [weak owner] _ in
            Task { @MainActor [weak owner] in
                owner?.engineStarted = false
                owner?.state.isActive = false
                owner?.recordEngineStop()
            }
        }
    }

    private nonisolated static func makeResetHandler(owner: MusicHapticsEngine) -> @Sendable () -> Void {
        { [weak owner] in
            Task { @MainActor [weak owner] in
                guard let owner else { return }
                owner.engineStarted = false
                owner.recordEngineStop()
                owner.reconcileEngine()
            }
        }
    }

    /// Layered kick drum: full-strength transient snap + deep resonant sub-bass decay body.
    private func playKickPulse(strength: Float, isSharp: Bool) {
        guard let engine else { return }
        let clamped = max(0.46, min(1.0, strength))
        let bodyDuration: TimeInterval = isSharp ? 0.096 : 0.078
        let attack = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: isSharp ? 0.94 : 0.78)
            ],
            relativeTime: 0
        )
        let body = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: min(1.0, clamped * 0.98)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.14)
            ],
            relativeTime: 0.004,
            duration: bodyDuration
        )
        let decayCurve = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                .init(relativeTime: 0.0, value: 1.0),
                .init(relativeTime: 0.022, value: 0.96),
                .init(relativeTime: 0.052, value: 0.70),
                .init(relativeTime: 0.004 + bodyDuration, value: 0.12)
            ],
            relativeTime: 0
        )
        guard let pattern = try? CHHapticPattern(events: [attack, body], parameterCurves: [decayCurve]),
              let player = try? engine.makePlayer(with: pattern) else { return }
        do {
            try player.start(atTime: 0)
        } catch {
            engineStarted = false
            markCoreHapticsFailure()
            TapticFallback.pulseKick(strength: clamped, isSharp: isSharp)
        }
    }

    /// Expressive vocal accent: crisp phrasing transient on strong onsets or fuller warm swell.
    private func playVocalPulse(strength: Float, isSharp: Bool) {
        guard let engine else { return }
        let clamped = max(0.36, min(1.0, strength))
        let events: [CHHapticEvent]
        var curves: [CHHapticParameterCurve] = []
        if isSharp {
            events = [
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.78)
                    ],
                    relativeTime: 0
                ),
                CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped * 0.68),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.28)
                    ],
                    relativeTime: 0.004,
                    duration: 0.044
                )
            ]
        } else {
            events = [
                CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped * 0.88),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.26)
                    ],
                    relativeTime: 0,
                    duration: 0.058
                )
            ]
            curves = [
                CHHapticParameterCurve(
                    parameterID: .hapticIntensityControl,
                    controlPoints: [
                        .init(relativeTime: 0.0, value: 0.50),
                        .init(relativeTime: 0.018, value: 1.0),
                        .init(relativeTime: 0.058, value: 0.16)
                    ],
                    relativeTime: 0
                )
            ]
        }
        guard let pattern = try? CHHapticPattern(events: events, parameterCurves: curves),
              let player = try? engine.makePlayer(with: pattern) else { return }
        do {
            try player.start(atTime: 0)
        } catch {
            engineStarted = false
            markCoreHapticsFailure()
            TapticFallback.pulseAccent(strength: clamped, isHigh: false)
        }
    }

    /// Ultra-crisp hi-hat / snare sparkle tick for Whole Song mode.
    private func playCrispTick(strength: Float) {
        guard let engine else { return }
        let clamped = max(0.32, min(0.88, strength))
        let tick = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.98)
            ],
            relativeTime: 0
        )
        guard let pattern = try? CHHapticPattern(events: [tick], parameters: []),
              let player = try? engine.makePlayer(with: pattern) else { return }
        do {
            try player.start(atTime: 0)
        } catch {
            engineStarted = false
            markCoreHapticsFailure()
            TapticFallback.pulseAccent(strength: clamped, isHigh: true)
        }
    }

    private func loadPersistedConfig() {
        let defaults = AppGroupSync.shared.defaults
        guard let data = defaults.data(forKey: "haptics.config.v1"),
              let decoded = try? JSONDecoder().decode(MusicHapticsConfig.self, from: data) else {
            return
        }
        state.config = decoded
        runtimeLock.withLock { $0.config = decoded }
    }

    private func persistConfig(_ config: MusicHapticsConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        AppGroupSync.shared.defaults.set(data, forKey: "haptics.config.v1")
    }
}
