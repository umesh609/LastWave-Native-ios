import Accelerate
import CoreHaptics
import Foundation
import os
import Synchronization
#if canImport(AudioToolbox)
import AudioToolbox
#endif
#if canImport(UIKit)
import UIKit
#endif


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

    private var monoBuf = [Float](repeating: 0, count: 1024)
    private var realBuf = [Float](repeating: 0, count: 512)
    private var imagBuf = [Float](repeating: 0, count: 512)
    private var magBuf = [Float](repeating: 0, count: 512)
    private var barsBuf = [Float](repeating: 0, count: 32)
    private var smoothedSpectrum = [Float](repeating: 0, count: 32)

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


private final class SPSCAudioRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private let mask: Int
    private let storage: UnsafeMutablePointer<Float>
    private let writePos = Atomic<Int>(0)
    private let readPos = Atomic<Int>(0)
    private let sampleRateBits = Atomic<UInt64>(Double(48_000).bitPattern)
    private let enabledFlag = Atomic<Bool>(false)

    init(capacity: Int = 16_384) {
        let safeCap = max(2_048, capacity)
        self.capacity = safeCap
        self.mask = safeCap - 1
        self.storage = .allocate(capacity: safeCap)
        self.storage.initialize(repeating: 0, count: safeCap)
    }

    deinit {
        storage.deinitialize(count: capacity)
        storage.deallocate()
    }

    var isEnabled: Bool {
        enabledFlag.load(ordering: .relaxed)
    }

    func setEnabled(_ enabled: Bool) {
        enabledFlag.store(enabled, ordering: .relaxed)
    }

    func reset() {
        let w = writePos.load(ordering: .acquiring)
        readPos.store(w, ordering: .releasing)
    }

    func push(samples: UnsafePointer<Float>, count: Int, sampleRate: Double) {
        guard count > 0, enabledFlag.load(ordering: .relaxed) else { return }
        if sampleRate >= 8_000 {
            sampleRateBits.store(sampleRate.bitPattern, ordering: .relaxed)
        }
        let w = writePos.load(ordering: .relaxed)
        let r = readPos.load(ordering: .acquiring)
        let used = w &- r
        let free = capacity - used
        guard free > 0 else { return }
        let toWrite = min(count, free)
        let tail = w & mask
        let firstPart = min(toWrite, capacity - tail)
        storage.advanced(by: tail).update(from: samples, count: firstPart)
        let secondPart = toWrite - firstPart
        if secondPart > 0 {
            storage.update(from: samples.advanced(by: firstPart), count: secondPart)
        }
        writePos.store(w &+ toWrite, ordering: .releasing)
    }

    func popWindow(into dest: UnsafeMutablePointer<Float>, count: Int) -> (read: Int, sampleRate: Double) {
        guard count > 0 else { return (0, 0) }
        let r = readPos.load(ordering: .relaxed)
        let w = writePos.load(ordering: .acquiring)
        let avail = w &- r
        guard avail >= count else { return (0, 0) }
        let start = avail > 4_096 ? (w &- max(count, 2_048)) : r
        let tail = start & mask
        let firstPart = min(count, capacity - tail)
        dest.update(from: storage.advanced(by: tail), count: firstPart)
        let secondPart = count - firstPart
        if secondPart > 0 {
            dest.advanced(by: firstPart).update(from: storage, count: secondPart)
        }
        readPos.store(start &+ count, ordering: .releasing)
        let sr = Double(bitPattern: sampleRateBits.load(ordering: .relaxed))
        return (count, sr >= 8_000 ? sr : 48_000)
    }
}

private final class HapticDrainWorker: @unchecked Sendable {
    private let ringBuffer: SPSCAudioRingBuffer
    private let analyzer: HapticFFTAnalyzer
    private let runtimeLock: OSAllocatedUnfairLock<MusicHapticsEngine.SharedRuntimeState>
    private let queue: DispatchQueue
    private let emit: @Sendable ([Float]?, Float, Bool, HapticFFTAnalyzer.PulseKind, Float, Bool) -> Void
    private var scratch = [Float](repeating: 0, count: 1024)
    private var timer: DispatchSourceTimer?

    init(
        ringBuffer: SPSCAudioRingBuffer,
        analyzer: HapticFFTAnalyzer,
        runtimeLock: OSAllocatedUnfairLock<MusicHapticsEngine.SharedRuntimeState>,
        queue: DispatchQueue,
        emit: @escaping @Sendable ([Float]?, Float, Bool, HapticFFTAnalyzer.PulseKind, Float, Bool) -> Void
    ) {
        self.ringBuffer = ringBuffer
        self.analyzer = analyzer
        self.runtimeLock = runtimeLock
        self.queue = queue
        self.emit = emit
    }

    func setActive(_ active: Bool) {
        ringBuffer.setEnabled(active)
        queue.async { [weak self] in
            guard let self else { return }
            if active {
                if self.timer == nil {
                    self.ringBuffer.reset()
                    let t = DispatchSource.makeTimerSource(queue: self.queue)
                    t.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20), leeway: .milliseconds(4))
                    t.setEventHandler { [weak self] in
                        self?.drainOnce()
                    }
                    self.timer = t
                    t.resume()
                }
            } else if let existing = self.timer {
                existing.cancel()
                self.timer = nil
                self.ringBuffer.reset()
            }
        }
    }

    private func drainOnce() {
        var sampleRate: Double = 48_000
        var iterations = 0
        while iterations < 3 {
            iterations += 1
            let popped: (read: Int, sampleRate: Double) = scratch.withUnsafeMutableBufferPointer { buf in
                guard let base = buf.baseAddress else { return (0, 0) }
                return ringBuffer.popWindow(into: base, count: 1024)
            }
            guard popped.read == 1024 else { break }
            sampleRate = popped.sampleRate
            let snapshot = runtimeLock.withLock { $0 }
            let result = scratch.withUnsafeBufferPointer { buf -> HapticFFTAnalyzer.Result? in
                guard let base = buf.baseAddress else { return nil }
                return analyzer.analyze(
                    samples: base,
                    frameCount: popped.read,
                    sampleRate: sampleRate,
                    config: snapshot.config,
                    highRefreshSpectrum: snapshot.highRefreshSpectrum
                )
            }
            guard let result else { continue }
            let blockedByBluetooth = snapshot.config.disableOnBluetoothHeadphones && snapshot.isBluetoothHeadphonesConnected
            let shouldPulse = snapshot.isPlaying
                && snapshot.config.enabled
                && !blockedByBluetooth
                && result.kind != .none
                && !(snapshot.config.pauseInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled)
            if result.spectrum32 != nil || shouldPulse {
                let scaled = min(1.0, result.drive * MusicHapticsEngine.effectiveAmplitudeScale(for: snapshot.config.preset))
                emit(result.spectrum32, result.bassEnergy, shouldPulse, result.kind, scaled, result.isSharp)
            }
        }
    }
}

@MainActor
public final class MusicHapticsEngine: MusicHapticsEngineProtocol {
    public static let shared = MusicHapticsEngine()

    public let state = MusicHapticsState()
    public private(set) var activeBackendLabel: String = "CoreHaptics (Auto)"
    public var onTapRequirementChanged: (@MainActor @Sendable (Bool) -> Void)?

    public var needsAudioTap: Bool {
        let snapshot = runtimeLock.withLock { $0 }
        return Self.computeNeedsTap(snapshot)
    }

    fileprivate struct SharedRuntimeState: Sendable {
        var config = MusicHapticsConfig()
        var isPlaying = false
        var highRefreshSpectrum = false
        var coreHapticsFailed = false
        var isBluetoothHeadphonesConnected = false
        var recentStops: [TimeInterval] = []
    }

    public final class HapticsTapBridge: Sendable {
        private let ringBuffer: SPSCAudioRingBuffer

        fileprivate init(ringBuffer: SPSCAudioRingBuffer) {
            self.ringBuffer = ringBuffer
        }

        public var isEnabled: Bool {
            ringBuffer.isEnabled
        }

        public func processPCM(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double) {
            ringBuffer.push(samples: samples, count: frameCount, sampleRate: sampleRate)
        }
    }

    private let analyzer = HapticFFTAnalyzer()
    private let ringBuffer = SPSCAudioRingBuffer()
    private let runtimeLock = OSAllocatedUnfairLock(initialState: SharedRuntimeState())
    private let workQueue = DispatchQueue(label: "com.lastwave.ios.haptics", qos: .userInteractive)
    private var drainWorker: HapticDrainWorker?
    private var lastPublishedNeedsTap = false
    private var engine: CHHapticEngine?
    private var engineStarted = false
    private var onSpectrumUpdate: (@MainActor @Sendable ([Float]) -> Void)?
    private var powerObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?

    private nonisolated static func computeNeedsTap(_ snapshot: SharedRuntimeState) -> Bool {
        let blockedByBluetooth = snapshot.config.disableOnBluetoothHeadphones && snapshot.isBluetoothHeadphonesConnected
        let pausedByPower = snapshot.config.pauseInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled
        return snapshot.isPlaying
            && snapshot.config.enabled
            && !blockedByBluetooth
            && !pausedByPower
            && snapshot.config.engineMode != .iosMusicHaptics
    }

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
        #if canImport(UIKit)
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resetTransientFailureAndReconcile()
            }
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resetTransientFailureAndReconcile()
            }
        }
        #endif
    }

    private func resetTransientFailureAndReconcile() {
        runtimeLock.withLock {
            $0.coreHapticsFailed = false
            $0.recentStops.removeAll()
        }
        refreshBackendLabel()
        reconcileEngine()
    }

    public func setSpectrumHandler(_ handler: (@MainActor @Sendable ([Float]) -> Void)?) {
        self.onSpectrumUpdate = handler
    }

    public func setHighRefreshEnabled(_ enabled: Bool) {
        runtimeLock.withLock { $0.highRefreshSpectrum = enabled }
    }

    public func setBluetoothHeadphonesConnected(_ connected: Bool) {
        let changed = runtimeLock.withLock { state -> Bool in
            guard state.isBluetoothHeadphonesConnected != connected else { return false }
            state.isBluetoothHeadphonesConnected = connected
            return true
        }
        if changed {
            reconcileEngine()
        }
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
        drainWorker?.setActive(false)
        engineStarted = false
        state.isActive = false
        state.currentBassEnergy = 0
        engine?.stop(completionHandler: nil)
        publishTapRequirement(false)
    }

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

        let blockedByBluetooth = snapshot.config.disableOnBluetoothHeadphones && snapshot.isBluetoothHeadphonesConnected
        let shouldPulse = snapshot.isPlaying
            && snapshot.config.enabled
            && !blockedByBluetooth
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

    public func makeTapBridge() -> HapticsTapBridge {
        if drainWorker == nil {
            drainWorker = Self.makeDrainWorker(
                ringBuffer: ringBuffer,
                analyzer: analyzer,
                runtimeLock: runtimeLock,
                queue: workQueue,
                owner: self
            )
            drainWorker?.setActive(needsAudioTap)
        }
        return HapticsTapBridge(ringBuffer: ringBuffer)
    }

    private nonisolated static func makeDrainWorker(
        ringBuffer: SPSCAudioRingBuffer,
        analyzer: HapticFFTAnalyzer,
        runtimeLock: OSAllocatedUnfairLock<SharedRuntimeState>,
        queue: DispatchQueue,
        owner: MusicHapticsEngine
    ) -> HapticDrainWorker {
        HapticDrainWorker(
            ringBuffer: ringBuffer,
            analyzer: analyzer,
            runtimeLock: runtimeLock,
            queue: queue
        ) { [weak owner] spectrum, bass, shouldPulse, kind, strength, isSharp in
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

    private func publishTapRequirement(_ needed: Bool) {
        guard lastPublishedNeedsTap != needed else { return }
        lastPublishedNeedsTap = needed
        onTapRequirementChanged?(needed)
    }

    fileprivate nonisolated static func effectiveAmplitudeScale(for preset: MusicHapticsPreset) -> Float {
        switch preset {
        case .subtle: return 0.62
        case .balanced: return 0.88
        case .bassBoost: return 1.00
        }
    }

    private func dispatchPulse(kind: HapticFFTAnalyzer.PulseKind, strength: Float, isSharp: Bool) {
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
            guard s.isPlaying else { return false }
            s.recentStops.removeAll { now - $0 > 4.0 }
            s.recentStops.append(now)
            if s.config.engineMode == .auto && s.recentStops.count >= 3 {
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
        let needsTap = Self.computeNeedsTap(snapshot)
        drainWorker?.setActive(needsTap)
        publishTapRequirement(needsTap)

        let blockedByBluetooth = snapshot.config.disableOnBluetoothHeadphones && snapshot.isBluetoothHeadphonesConnected
        let shouldRun = snapshot.isPlaying && snapshot.config.enabled && !blockedByBluetooth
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
                created.playsHapticsOnly = true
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
