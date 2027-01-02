import Accelerate
import AudioToolbox
import AVFoundation
import CoreMedia
import Foundation
import MediaPlayer
import MediaToolbox
import Observation
import Synchronization
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

public enum AutoEQParser {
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

private final class ChunkedStreamingLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let customScheme = "lastwave-chunked"
    private static let chunkBytes = HTTPClient.youtubeRangeChunkBytes
    private static let initialChunkBytes = min(128 * 1024, chunkBytes)

    private final class RequestBox: @unchecked Sendable {
        let value: AVAssetResourceLoadingRequest
        init(_ value: AVAssetResourceLoadingRequest) { self.value = value }
    }

    private let originalURL: URL
    private let baseHeaders: [String: String]
    private let mimeType: String
    private let queue = DispatchQueue(label: "com.lastwave.ios.chunked-loader")

    private var cachedTotalLength: Int64?
    private var activeTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var isCancelled = false

    init(originalURL: URL, headers: [String: String], mimeType: String) {
        self.originalURL = originalURL
        self.baseHeaders = headers
        self.mimeType = mimeType
    }

    var assetURL: URL {
        guard var comps = URLComponents(url: originalURL, resolvingAgainstBaseURL: false) else {
            return originalURL
        }
        comps.scheme = Self.customScheme
        return comps.url ?? originalURL
    }

    func attach(to asset: AVURLAsset) {
        asset.resourceLoader.setDelegate(self, queue: queue)
    }

    func cancelAll() {
        queue.async { [self] in
            isCancelled = true
            for task in activeTasks.values { task.cancel() }
            activeTasks.removeAll()
        }
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard !isCancelled else { return false }
        let key = ObjectIdentifier(loadingRequest)
        let box = RequestBox(loadingRequest)
        let knownTotal = cachedTotalLength
        let url = originalURL
        let headers = baseHeaders
        let contentType = Self.resolveUTI(for: mimeType)

        let task = Task { [weak self] in
            guard let self else { return }
            await self.serve(
                box: box,
                key: key,
                url: url,
                baseHeaders: headers,
                contentType: contentType,
                knownTotal: knownTotal
            )
        }
        activeTasks[key] = task
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let key = ObjectIdentifier(loadingRequest)
        activeTasks.removeValue(forKey: key)?.cancel()
    }

    private func serve(
        box: RequestBox,
        key: ObjectIdentifier,
        url: URL,
        baseHeaders: [String: String],
        contentType: String,
        knownTotal: Int64?
    ) async {
        defer {
            queue.async { [weak self] in
                self?.activeTasks.removeValue(forKey: key)
            }
        }

        let plan: (wantsInfo: Bool, startOffset: Int64, endOffset: Int64?, hasData: Bool, alreadyCancelled: Bool) =
            await withCheckedContinuation { cont in
                queue.async { [weak self] in
                    let req = box.value
                    if self?.isCancelled == true || req.isCancelled {
                        cont.resume(returning: (false, 0, nil, false, true))
                        return
                    }
                    let wantsInfo = req.contentInformationRequest != nil
                    guard let dataReq = req.dataRequest else {
                        cont.resume(returning: (wantsInfo, 0, nil, false, false))
                        return
                    }
                    let start = dataReq.currentOffset > 0 ? dataReq.currentOffset : dataReq.requestedOffset
                    let end: Int64?
                    if dataReq.requestsAllDataToEndOfResource {
                        end = nil
                    } else if dataReq.requestedLength > 0 {
                        end = max(start, dataReq.requestedOffset + Int64(dataReq.requestedLength) - 1)
                    } else {
                        end = nil
                    }
                    cont.resume(returning: (wantsInfo, max(0, start), end, true, false))
                }
            }

        if plan.alreadyCancelled || Task.isCancelled { return }

        var totalLength = knownTotal
        var offset = plan.startOffset
        var filledInfo = false

        if !plan.hasData {
            if plan.wantsInfo {
                do {
                    var reqHeaders = baseHeaders
                    reqHeaders["Range"] = "bytes=0-1"
                    let resp = try await HTTPClient.shared.send(url: url, headers: reqHeaders, timeout: 8)
                    guard resp.statusCode == 206 || resp.isSuccess else {
                        throw LastWaveError.httpError(statusCode: resp.statusCode, message: "Audio probe failed (HTTP \(resp.statusCode))")
                    }
                    if let parsed = Self.parseTotalLength(from: resp) {
                        totalLength = parsed
                    }
                    finishInfoAndComplete(box: box, contentType: contentType, totalLength: totalLength)
                } catch {
                    finishWithError(box: box, error: error)
                }
            } else {
                queue.async { [weak self] in
                    guard self?.isCancelled != true, !box.value.isCancelled else { return }
                    box.value.finishLoading()
                }
            }
            return
        }

        while !Task.isCancelled {
            let maxChunk = Int64(offset == 0 ? Self.initialChunkBytes : Self.chunkBytes)
            let chunkEnd: Int64
            if let requestedEnd = plan.endOffset {
                if offset > requestedEnd { break }
                chunkEnd = min(requestedEnd, offset + maxChunk - 1)
            } else if let totalLength {
                if offset >= totalLength { break }
                chunkEnd = min(totalLength - 1, offset + maxChunk - 1)
            } else {
                chunkEnd = offset + maxChunk - 1
            }

            var reqHeaders = baseHeaders
            reqHeaders["Range"] = "bytes=\(offset)-\(chunkEnd)"
            let resp: HTTPResponse
            do {
                resp = try await HTTPClient.shared.send(url: url, headers: reqHeaders, timeout: 10)
                guard resp.statusCode == 206 || resp.isSuccess || (resp.statusCode == 416 && offset > 0) else {
                    throw LastWaveError.httpError(statusCode: resp.statusCode, message: "Stream chunk HTTP \(resp.statusCode)")
                }
            } catch {
                if Task.isCancelled { return }
                finishWithError(box: box, error: error)
                return
            }

            if Task.isCancelled { return }
            if resp.statusCode == 416 { break }

            if totalLength == nil, let parsed = Self.parseTotalLength(from: resp) {
                totalLength = parsed
            }
            let payload = resp.data
            let captureTotal = totalLength
            let needsInfo = plan.wantsInfo && !filledInfo
            filledInfo = filledInfo || needsInfo

            let shouldStop: Bool = await withCheckedContinuation { cont in
                queue.async { [weak self] in
                    if let captureTotal {
                        self?.cachedTotalLength = captureTotal
                    }
                    let req = box.value
                    if self?.isCancelled == true || req.isCancelled {
                        cont.resume(returning: true)
                        return
                    }
                    if needsInfo, let info = req.contentInformationRequest {
                        info.contentType = contentType
                        info.isByteRangeAccessSupported = true
                        if let captureTotal { info.contentLength = captureTotal }
                    }
                    if !payload.isEmpty {
                        req.dataRequest?.respond(with: payload)
                    }
                    cont.resume(returning: false)
                }
            }

            if shouldStop { return }
            if payload.isEmpty { break }
            offset += Int64(payload.count)

            if resp.statusCode == 200 {
                if offset > Int64(payload.count) {
                    finishWithError(box: box, error: LastWaveError.httpError(statusCode: 200, message: "Stream server ignored byte range."))
                    return
                }
                break
            }
            if let totalLength, offset >= totalLength { break }
            if let requestedEnd = plan.endOffset, offset > requestedEnd { break }
            let expected = Int(chunkEnd - (offset - Int64(payload.count)) + 1)
            if totalLength == nil && payload.count < expected { break }
        }

        queue.async { [weak self] in
            guard self?.isCancelled != true, !box.value.isCancelled else { return }
            box.value.finishLoading()
        }
    }

    private func finishInfoAndComplete(box: RequestBox, contentType: String, totalLength: Int64?) {
        queue.async { [weak self] in
            if let totalLength {
                self?.cachedTotalLength = totalLength
            }
            let req = box.value
            guard self?.isCancelled != true, !req.isCancelled else { return }
            if let info = req.contentInformationRequest {
                info.contentType = contentType
                info.isByteRangeAccessSupported = true
                if let totalLength { info.contentLength = totalLength }
            }
            req.finishLoading()
        }
    }

    private func finishWithError(box: RequestBox, error: Error) {
        queue.async { [weak self] in
            let req = box.value
            guard self?.isCancelled != true, !req.isCancelled else { return }
            req.finishLoading(with: error)
        }
    }

    private static func parseTotalLength(from resp: HTTPResponse) -> Int64? {
        if let contentRange = resp.headers["content-range"],
           let slash = contentRange.lastIndex(of: "/"),
           let total = Int64(contentRange[contentRange.index(after: slash)...]),
           total > 0 {
            return total
        }
        if resp.statusCode == 200,
           let lenStr = resp.headers["content-length"],
           let len = Int64(lenStr),
           len > 0 {
            return len
        }
        return nil
    }

    private static func resolveUTI(for mimeType: String) -> String {
        let bare = mimeType.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? mimeType.lowercased()
        if let ut = UTType(mimeType: bare)?.identifier {
            return ut
        }
        if bare.contains("flac") { return "org.xiph.flac" }
        if bare.contains("mpeg") || bare.contains("mp3") { return AVFileType.mp3.rawValue }
        if bare.contains("mp4") || bare.contains("m4a") || bare.contains("aac") { return AVFileType.m4a.rawValue }
        return "public.audio"
    }
}

private final class AtomicFlagBox: @unchecked Sendable {
    private let flag: Atomic<Bool>

    init(_ initial: Bool = false) {
        self.flag = Atomic<Bool>(initial)
    }

    func set(_ value: Bool) {
        flag.store(value, ordering: .relaxed)
    }

    func get() -> Bool {
        flag.load(ordering: .relaxed)
    }
}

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

    func isEnabled() -> Bool {
        guard lock.try() else { return false }
        let enabled = bridge?.isEnabled ?? false
        lock.unlock()
        return enabled
    }

    func process(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double) {
        guard lock.try() else { return }
        let current = bridge
        lock.unlock()
        current?.processPCM(samples: samples, frameCount: frameCount, sampleRate: sampleRate)
    }
}

private final class RemoteTapContext: @unchecked Sendable {
    let bridgeBox: HapticsTapBridgeBox
    var sampleRate: Double = 48_000
    var formatFlags: AudioFormatFlags = 0
    var bitsPerChannel: UInt32 = 32
    var channelsPerFrame: UInt32 = 2
    var isNonInterleaved: Bool = true
    var monoScratch: [Float] = []

    init(bridgeBox: HapticsTapBridgeBox) {
        self.bridgeBox = bridgeBox
    }
}

private func lwTapInit(
    _ tap: MTAudioProcessingTap,
    _ clientInfo: UnsafeMutableRawPointer?,
    _ tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    guard let clientInfo else { return }
    let ctx = Unmanaged<RemoteTapContext>.fromOpaque(clientInfo).retain()
    tapStorageOut.pointee = ctx.toOpaque()
}

private func lwTapFinalize(_ tap: MTAudioProcessingTap) {
    let storage = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<RemoteTapContext>.fromOpaque(storage).release()
}

private func lwTapPrepare(
    _ tap: MTAudioProcessingTap,
    _ maxFrames: CMItemCount,
    _ processingFormat: UnsafePointer<AudioStreamBasicDescription>
) {
    let ctx = Unmanaged<RemoteTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let asbd = processingFormat.pointee
    ctx.sampleRate = asbd.mSampleRate >= 8_000 ? asbd.mSampleRate : 48_000
    ctx.formatFlags = asbd.mFormatFlags
    ctx.bitsPerChannel = asbd.mBitsPerChannel
    ctx.channelsPerFrame = max(1, asbd.mChannelsPerFrame)
    ctx.isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
    let capacity = max(1024, Int(maxFrames))
    if ctx.monoScratch.count < capacity {
        ctx.monoScratch = [Float](repeating: 0, count: capacity)
    }
}

private func lwTapUnprepare(_ tap: MTAudioProcessingTap) {
    let ctx = Unmanaged<RemoteTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    ctx.monoScratch.removeAll(keepingCapacity: false)
}

private func lwTapProcess(
    _ tap: MTAudioProcessingTap,
    _ numberFrames: CMItemCount,
    _ flags: MTAudioProcessingTapFlags,
    _ bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
    _ numberFramesOut: UnsafeMutablePointer<CMItemCount>,
    _ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
    guard status == noErr else {
        numberFramesOut.pointee = 0
        return
    }
    let frames = Int(numberFramesOut.pointee)
    guard frames > 0 else { return }
    let ctx = Unmanaged<RemoteTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    guard ctx.bridgeBox.isEnabled() else { return }
    let abl = UnsafeMutableAudioBufferListPointer(bufferListInOut)
    guard let first = abl.first, let mData = first.mData else { return }
    let isFloat = (ctx.formatFlags & kAudioFormatFlagIsFloat) != 0
    let isSignedInt = (ctx.formatFlags & kAudioFormatFlagIsSignedInteger) != 0
    let ch = max(1, Int(ctx.channelsPerFrame))
    let count = min(frames, ctx.monoScratch.count)
    guard count > 0 else { return }

    if isFloat && ctx.bitsPerChannel == 32 {
        let ptr = mData.assumingMemoryBound(to: Float.self)
        if ctx.isNonInterleaved {
            if abl.count > 1, let rightData = abl[1].mData {
                let rPtr = rightData.assumingMemoryBound(to: Float.self)
                for i in 0..<count { ctx.monoScratch[i] = 0.5 * (ptr[i] + rPtr[i]) }
            } else {
                for i in 0..<count { ctx.monoScratch[i] = ptr[i] }
            }
        } else {
            for i in 0..<count {
                var sum: Float = 0
                let base = i * ch
                for c in 0..<ch { sum += ptr[base + c] }
                ctx.monoScratch[i] = sum / Float(ch)
            }
        }
        ctx.monoScratch.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                ctx.bridgeBox.process(samples: base, frameCount: count, sampleRate: ctx.sampleRate)
            }
        }
    } else if isSignedInt && ctx.bitsPerChannel == 16 {
        let ptr = mData.assumingMemoryBound(to: Int16.self)
        let inv: Float = 1.0 / 32768.0
        if ctx.isNonInterleaved {
            if abl.count > 1, let rightData = abl[1].mData {
                let rPtr = rightData.assumingMemoryBound(to: Int16.self)
                for i in 0..<count { ctx.monoScratch[i] = 0.5 * (Float(ptr[i]) + Float(rPtr[i])) * inv }
            } else {
                for i in 0..<count { ctx.monoScratch[i] = Float(ptr[i]) * inv }
            }
        } else {
            for i in 0..<count {
                var sum: Float = 0
                let base = i * ch
                for c in 0..<ch { sum += Float(ptr[base + c]) * inv }
                ctx.monoScratch[i] = sum / Float(ch)
            }
        }
        ctx.monoScratch.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                ctx.bridgeBox.process(samples: base, frameCount: count, sampleRate: ctx.sampleRate)
            }
        }
    } else if isSignedInt && ctx.bitsPerChannel == 32 {
        let ptr = mData.assumingMemoryBound(to: Int32.self)
        let inv: Float = 1.0 / 2147483648.0
        if ctx.isNonInterleaved {
            if abl.count > 1, let rightData = abl[1].mData {
                let rPtr = rightData.assumingMemoryBound(to: Int32.self)
                for i in 0..<count { ctx.monoScratch[i] = 0.5 * (Float(ptr[i]) + Float(rPtr[i])) * inv }
            } else {
                for i in 0..<count { ctx.monoScratch[i] = Float(ptr[i]) * inv }
            }
        } else {
            for i in 0..<count {
                var sum: Float = 0
                let base = i * ch
                for c in 0..<ch { sum += Float(ptr[base + c]) * inv }
                ctx.monoScratch[i] = sum / Float(ch)
            }
        }
        ctx.monoScratch.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                ctx.bridgeBox.process(samples: base, frameCount: count, sampleRate: ctx.sampleRate)
            }
        }
    }
}

private enum RemoteAudioTapBuilder {
    static func buildAudioMix(for track: AVAssetTrack, bridgeBox: HapticsTapBridgeBox) -> (AVMutableAudioMix, MTAudioProcessingTap)? {
        let context = RemoteTapContext(bridgeBox: bridgeBox)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(context).toOpaque(),
            init: lwTapInit,
            finalize: lwTapFinalize,
            prepare: lwTapPrepare,
            unprepare: lwTapUnprepare,
            process: lwTapProcess
        )
        var tapOut: MTAudioProcessingTap?
        let status = withExtendedLifetime(context) {
            MTAudioProcessingTapCreate(
                kCFAllocatorDefault,
                &callbacks,
                kMTAudioProcessingTapCreationFlag_PreEffects,
                &tapOut
            )
        }
        guard status == noErr, let tap = tapOut else { return nil }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return (mix, tap)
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
    public private(set) var playbackErrorMessage: String?
    public private(set) var isSystemNowPlayingSuppressed: Bool = UserDefaults.standard.bool(forKey: AppGroupKeys.preferCustomDynamicIsland)

    public func setSystemNowPlayingSuppressed(_ suppressed: Bool) {
        guard isSystemNowPlayingSuppressed != suppressed else {
            if suppressed {
                let center = MPNowPlayingInfoCenter.default()
                if center.nowPlayingInfo != nil {
                    center.nowPlayingInfo = nil
                    center.playbackState = .stopped
                }
            }
            return
        }
        isSystemNowPlayingSuppressed = suppressed
        let center = MPNowPlayingInfoCenter.default()
        if suppressed {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
        } else if let track = currentTrack, let stream = activeStream {
            updateNowPlaying(track: track, stream: stream)
        }
    }

    public var onTrackEnded: (@MainActor @Sendable () async -> Void)?
    public var onRemoteCommand: (@MainActor @Sendable (PendingIntentCommand) async -> Void)?
    public var onSeekCommand: (@MainActor @Sendable (Int64) async -> Void)?
    public var onPlaybackError: (@MainActor @Sendable (String) async -> Void)?
    public var onPlaybackStateChanged: (@MainActor @Sendable () -> Void)?
    public var onRouteChanged: (@MainActor @Sendable (AudioOutputRoute) -> Void)?

    public var hasActiveMedia: Bool {
        if isUsingStreamingPlayer {
            return streamingPlayer != nil && !remotePlaybackFailed
        }
        return activeFile != nil && activeDeckScheduled
    }


    private let audioEngine = AVAudioEngine()
    private let deckA = AVAudioPlayerNode()
    private let deckB = AVAudioPlayerNode()
    private let deckAMixer = AVAudioMixerNode()
    private let deckBMixer = AVAudioMixerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eq = AVAudioUnitEQ(numberOfBands: 15)
    private let limiter = AVAudioUnitEffect(
        audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
    )
    private let masterMixer = AVAudioMixerNode()

    private var canonicalFormat: AVAudioFormat?
    private var deckFormatA: AVAudioFormat?
    private var deckFormatB: AVAudioFormat?
    private var analysisTapInstalled = false


    private var activeDeckIsA = true
    private var activeFile: AVAudioFile?
    private var standbyFile: AVAudioFile?
    private var activeStartFrame: AVAudioFramePosition = 0
    private var activeStream: ResolvedAudioStream?
    private var currentTrack: PlayableTrack?
    private var userVolume: Float = 1.0
    private var replayGainLinear: Float = 1.0
    private var activeDeckScheduled = false
    private var activeToken = UUID()
    private var standbyToken: UUID?

    private var streamingPlayer: AVPlayer?
    private var standbyPlayer: AVPlayer?
    private var standbyItem: AVPlayerItem?
    private var activeResourceLoader: ChunkedStreamingLoader?
    private var standbyResourceLoader: ChunkedStreamingLoader?
    private var activeRemoteTap: MTAudioProcessingTap?
    private var remoteTapTask: Task<Void, Never>?
    private var remotePlayerToken = UUID()
    private var isUsingStreamingPlayer = false
    private var remotePlaybackFailed = false
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSObjectProtocol?
    private var stallObserver: NSObjectProtocol?
    private var remoteEndedToken: UUID?
    private var remoteStartOrSeekAt: Date = Date()
    private var lastRemoteProgressMs: Int64 = 0
    private var lastRemoteProgressAt: Date = Date()
    private var routeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var configurationObserver: NSObjectProtocol?

    private var wasPlayingBeforeInterruption = false
    private var skipSilenceFrameCounter = 0
    private var positionTimer: Task<Void, Never>?
    private var hapticsEngine: MusicHapticsEngine?
    private let tapBridgeBox: HapticsTapBridgeBox = HapticsTapBridgeBox(nil)
    private let skipSilenceFlag = AtomicFlagBox(false)
    private var isConfigured = false
    private static let effectsDefaultsKey = "audio.effects.v1"

    private var nowPlayingArtworkKey: String?
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var canvasKeyframePath: String?
    private var canvasTrackId: String?
    private var canvasArtwork: MPMediaItemArtwork?
    private var canvasAnimatedGeneration: Int = 0
    private var canvasAnimatedTrackId: String?
    private var canvasAnimated1x1: Any?
    private var canvasAnimated3x4: Any?
    private var nowPlayingTrackId: String?
    private var nowPlayingElapsedCounter = 0

    public init() {
        if let data = AppGroupSync.shared.defaults.data(forKey: Self.effectsDefaultsKey),
           let saved = try? JSONDecoder().decode(AudioEffectsSettings.self, from: data) {
            self.effects = saved
        }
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
        haptics.onTapRequirementChanged = { [weak self] needed in
            self?.syncRemoteAudioTap(enabled: needed)
        }
        haptics.setBluetoothHeadphonesConnected(Self.isBluetoothOutputActive())
    }

    private static func isBluetoothOutputActive() -> Bool {
        let outputType = AVAudioSession.sharedInstance().currentRoute.outputs.first?.portType
        return outputType == .bluetoothA2DP || outputType == .bluetoothLE || outputType == .bluetoothHFP
    }

    private func setupAudioSession(preferredSampleRate: Double?) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [.allowAirPlay])
        } catch {
            do {
                try session.setCategory(.playback, mode: .default, options: [.allowAirPlay])
            } catch {
                try? session.setCategory(.playback)
            }
        }
        let outputPort = session.currentRoute.outputs.first?.portType
        let supportsHiResRate = (outputPort == .usbAudio || outputPort == .lineOut)
        let targetRate: Double
        if let rate = preferredSampleRate, effects.hiResDacEnabled, supportsHiResRate {
            targetRate = min(max(rate, 44_100), 192_000)
        } else {
            targetRate = 0
        }
        if abs(session.preferredSampleRate - targetRate) > 1 {
            try? session.setPreferredSampleRate(targetRate)
        }
        try? session.setActive(true)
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
        audioEngine.attach(limiter)
        audioEngine.attach(masterMixer)

        limiter.bypass = !effects.eqEnabled
        if let tree = limiter.auAudioUnit.parameterTree {
            tree.parameter(withAddress: AUParameterAddress(kLimiterParam_AttackTime))?.value = 0.012
            tree.parameter(withAddress: AUParameterAddress(kLimiterParam_DecayTime))?.value = 0.080
            tree.parameter(withAddress: AUParameterAddress(kLimiterParam_PreGain))?.value = 0.0
        }

        audioEngine.connect(deckAMixer, to: masterMixer, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(deckBMixer, to: masterMixer, fromBus: 0, toBus: 1, format: format)
        audioEngine.connect(masterMixer, to: timePitch, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(timePitch, to: eq, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(eq, to: limiter, fromBus: 0, toBus: 0, format: format)
        audioEngine.connect(limiter, to: audioEngine.mainMixerNode, fromBus: 0, toBus: 0, format: format)

        let rate = clampedRate(effects.rate)
        timePitch.bypass = (abs(rate - 1.0) < 0.001 && abs(effects.pitchCents) < 1.0)
        applyEQBands(effects.eqBands, preampDb: effects.preampDb, enabled: effects.eqEnabled)
        installAnalysisTap()
        audioEngine.prepare()
        isConfigured = true
    }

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
        guard let format = canonicalFormat, format.sampleRate > 0, format.channelCount > 0 else { return }
        skipSilenceFlag.set(effects.skipSilenceEnabled)
        let block = Self.makeRealtimeTapBlock(
            sampleRate: format.sampleRate,
            bridgeBox: tapBridgeBox,
            skipSilenceFlag: skipSilenceFlag,
            owner: self
        )
        masterMixer.removeTap(onBus: 0)
        masterMixer.installTap(onBus: 0, bufferSize: 1024, format: format, block: block)
        analysisTapInstalled = true
    }

    private nonisolated static func makeRealtimeTapBlock(
        sampleRate: Double,
        bridgeBox: HapticsTapBridgeBox,
        skipSilenceFlag: AtomicFlagBox,
        owner: LastWaveAudioEngine
    ) -> AVAudioNodeTapBlock {
        { [weak owner] buffer, _ in
            guard buffer.format.channelCount > 0,
                  let channelData = buffer.floatChannelData?[0] else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }

            if bridgeBox.isEnabled() {
                bridgeBox.process(samples: channelData, frameCount: frameCount, sampleRate: sampleRate)
            }

            if skipSilenceFlag.get() {
                var rms: Float = 0
                vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))
                let db = 20.0 * log10(max(rms, 0.000_01))
                Task { @MainActor [weak owner] in
                    owner?.evaluateSkipSilence(rmsDb: db)
                }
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
            if isUsingStreamingPlayer {
                syncRemoteAudioTap(enabled: hapticsEngine?.needsAudioTap == true)
            }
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
            let existingFormat = standbyIsA ? deckFormatA : deckFormatB
            if audioEngine.isRunning, let existingFormat, !existingFormat.isEqual(file.processingFormat) {
                return
            }
            if audioEngine.isRunning, existingFormat == nil {
                return
            }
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
            let completion = Self.makeStandbyCompletionBlock(token: token, owner: self)
            standbyDeck.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack, completionHandler: completion)
        } else {
            standbyResourceLoader?.cancelAll()
            let (asset, loader) = makeRemoteAsset(for: stream)
            let item = AVPlayerItem(asset: asset)
            item.audioTimePitchAlgorithm = .spectral
            item.preferredForwardBufferDuration = 3.0
            let player = AVPlayer(playerItem: item)
            player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            player.volume = 0
            standbyResourceLoader = loader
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
        let completion = Self.makeActiveSegmentCompletionBlock(deckIsA: deckIsA, token: token, owner: self)
        deck.scheduleSegment(
            file,
            startingFrame: clampedStart,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack,
            completionHandler: completion
        )
        return true
    }

    private nonisolated static func makeStandbyCompletionBlock(
        token: UUID,
        owner: LastWaveAudioEngine
    ) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { [weak owner] _ in
            Task { @MainActor [weak owner] in
                guard let owner, owner.activeToken == token, owner.isPlaying, !owner.isUsingStreamingPlayer else { return }
                owner.activeDeckScheduled = false
                owner.isPlaying = false
                if owner.durationMs > 0 { owner.currentPositionMs = owner.durationMs }
                await owner.onTrackEnded?()
            }
        }
    }

    private nonisolated static func makeActiveSegmentCompletionBlock(
        deckIsA: Bool,
        token: UUID,
        owner: LastWaveAudioEngine
    ) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { [weak owner] _ in
            Task { @MainActor [weak owner] in
                guard let owner,
                      owner.activeToken == token,
                      owner.activeDeckIsA == deckIsA,
                      owner.isPlaying,
                      !owner.isUsingStreamingPlayer,
                      owner.activeDeckScheduled else { return }
                owner.activeDeckScheduled = false
                owner.isPlaying = false
                if owner.durationMs > 0 { owner.currentPositionMs = owner.durationMs }
                await owner.onTrackEnded?()
            }
        }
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
        mixer.outputVolume = max(0, min(1.0, userVolume * min(1.0, replayGainLinear)))
        applyEffectsSettings()

        guard startFrame < file.length else {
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
        if audioEngine.isRunning {
            audioEngine.pause()
        }

        let (asset, loader) = makeRemoteAsset(for: stream)
        activeResourceLoader = loader
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        item.preferredForwardBufferDuration = 3.0
        let player = AVPlayer(playerItem: item)
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player.volume = max(0, min(1.0, userVolume * min(1.0, replayGainLinear)))
        player.automaticallyWaitsToMinimizeStalling = true
        let rate = clampedRate(effects.rate)
        player.defaultRate = rate
        durationMs = stream.durationMs ?? currentTrack?.durationMs ?? 0
        let startMs = max(0, startPositionMs)
        currentPositionMs = startMs
        self.streamingPlayer = player
        let token = UUID()
        remotePlayerToken = token
        observeRemoteItem(item, token: token)
        if startMs > 0 {
            let target = CMTime(seconds: Double(startMs) / 1000.0, preferredTimescale: 1000)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        isPlaying = true
        player.play()
        if abs(rate - 1.0) >= 0.001 {
            player.rate = rate
        }
    }

    private func makeRemoteAsset(for stream: ResolvedAudioStream) -> (AVURLAsset, ChunkedStreamingLoader?) {
        if stream.isChunkedRangeRequired, !stream.url.isFileURL {
            let loader = ChunkedStreamingLoader(
                originalURL: stream.url,
                headers: stream.headers,
                mimeType: stream.mimeType
            )
            let asset = AVURLAsset(url: loader.assetURL)
            loader.attach(to: asset)
            return (asset, loader)
        }
        let asset = AVURLAsset(
            url: stream.url,
            options: stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        )
        return (asset, nil)
    }

    private func syncRemoteAudioTap(enabled: Bool) {
        guard isUsingStreamingPlayer, let item = streamingPlayer?.currentItem else { return }
        if !enabled {
            remoteTapTask?.cancel()
            remoteTapTask = nil
            activeRemoteTap = nil
            if item.audioMix != nil {
                item.audioMix = nil
            }
            return
        }
        guard activeRemoteTap == nil, remoteTapTask == nil, let asset = item.asset as? AVURLAsset else { return }
        attachRemoteAudioTap(to: item, asset: asset, token: remotePlayerToken)
    }

    private func attachRemoteAudioTap(to item: AVPlayerItem, asset: AVURLAsset, token: UUID) {
        remoteTapTask?.cancel()
        activeRemoteTap = nil
        let bridgeBox = tapBridgeBox
        remoteTapTask = Task { @MainActor [weak self] in
            defer {
                if !Task.isCancelled, self?.remotePlayerToken == token {
                    self?.remoteTapTask = nil
                }
            }
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                  !Task.isCancelled,
                  let self,
                  self.remotePlayerToken == token,
                  self.isUsingStreamingPlayer,
                  self.hapticsEngine?.needsAudioTap == true,
                  self.streamingPlayer?.currentItem === item else { return }
            guard let (mix, tap) = RemoteAudioTapBuilder.buildAudioMix(for: track, bridgeBox: bridgeBox) else { return }
            self.activeRemoteTap = tap
            item.audioMix = mix
        }
    }

    private func observeRemoteItem(_ item: AVPlayerItem, token: UUID) {
        removeRemoteObservers()
        remoteEndedToken = nil
        remoteStartOrSeekAt = Date()
        lastRemoteProgressMs = currentPositionMs
        lastRemoteProgressAt = Date()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.finishRemoteTrackIfNeeded(token: token)
            }
        }
        stallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.remotePlayerToken == token,
                      self.isUsingStreamingPlayer,
                      self.isPlaying else { return }
                let effectiveDuration = self.effectiveRemoteDurationMs()
                if effectiveDuration > 1_000, self.currentPositionMs >= effectiveDuration - 800 {
                    await self.finishRemoteTrackIfNeeded(token: token)
                }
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

    private func effectiveRemoteDurationMs() -> Int64 {
        if durationMs > 0 { return durationMs }
        return activeStream?.durationMs ?? currentTrack?.durationMs ?? 0
    }

    private func finishRemoteTrackIfNeeded(token: UUID) async {
        guard remotePlayerToken == token,
              isUsingStreamingPlayer,
              remoteEndedToken != token,
              isPlaying else { return }
        remoteEndedToken = token
        isPlaying = false
        let effectiveDuration = effectiveRemoteDurationMs()
        if effectiveDuration > 0 {
            currentPositionMs = effectiveDuration
        }
        streamingPlayer?.pause()
        hapticsEngine?.stop()
        await onTrackEnded?()
    }

    private func removeRemoteObservers() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let stallObserver {
            NotificationCenter.default.removeObserver(stallObserver)
            self.stallObserver = nil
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
        activeResourceLoader?.cancelAll()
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
        onPlaybackStateChanged?()
    }

    public func resume() {
        guard let track = currentTrack, let stream = activeStream else { return }
        setupAudioSession(preferredSampleRate: nil)

        if isUsingStreamingPlayer {
            guard let player = streamingPlayer, !remotePlaybackFailed else { return }
            playbackErrorMessage = nil
            remoteStartOrSeekAt = Date()
            lastRemoteProgressMs = currentPositionMs
            lastRemoteProgressAt = Date()
            isPlaying = true
            let rate = clampedRate(effects.rate)
            player.play()
            if abs(rate - 1.0) >= 0.001 {
                player.rate = rate
            }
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
        onPlaybackStateChanged?()
    }

    public func seek(toMs positionMs: Int64) {
        let clamped = max(0, durationMs > 0 ? min(durationMs, positionMs) : positionMs)
        currentPositionMs = clamped

        if isUsingStreamingPlayer {
            remoteStartOrSeekAt = Date()
            lastRemoteProgressMs = clamped
            lastRemoteProgressAt = Date()
            if durationMs <= 0 || clamped < max(0, durationMs - 1_000) {
                remoteEndedToken = nil
            }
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
                isPlaying = false
                Task { @MainActor [weak self] in
                    await self?.onTrackEnded?()
                }
            }
        }
        if let currentTrack, let activeStream {
            updateNowPlaying(track: currentTrack, stream: activeStream)
        }
        onPlaybackStateChanged?()
    }

    public func setVolume(_ volume: Float) {
        let finite = volume.isFinite ? volume : 1.0
        userVolume = max(0, min(1, finite))
        let gain = max(0, min(1.0, userVolume * min(1.0, replayGainLinear)))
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
        var maxPositiveGain: Float = 0
        for (idx, band) in bands.prefix(eq.bands.count).enumerated() {
            let avBand = eq.bands[idx]
            avBand.filterType = .parametric
            avBand.frequency = max(20, min(20_000, band.frequencyHz))
            let clampedGain = max(-18, min(18, band.gainDb))
            avBand.gain = clampedGain
            avBand.bandwidth = max(0.1, min(5.0, band.bandwidthOctaves))
            avBand.bypass = band.isBypassed
            if !band.isBypassed && clampedGain > maxPositiveGain {
                maxPositiveGain = clampedGain
            }
        }
        let autoHeadroom = maxPositiveGain > 0 ? -maxPositiveGain : 0
        let safePreamp = min(preampDb, autoHeadroom)
        eq.globalGain = enabled ? max(-24, min(0, safePreamp)) : 0
        eq.bypass = !enabled
        limiter.bypass = !enabled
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
            let rate = clampedRate(effects.rate)
            incoming.play()
            if abs(rate - 1.0) >= 0.001 {
                incoming.rate = rate
            }
            for step in 1...steps {
                let progress = Float(step) / Float(steps)
                outgoing?.volume = cos(progress * .pi * 0.5) * userVolume * replayGainLinear
                incoming.volume = sin(progress * .pi * 0.5) * userVolume * replayGainLinear
                try? await Task.sleep(nanoseconds: sleepNs)
            }
            outgoing?.pause()
            activeResourceLoader?.cancelAll()
            activeResourceLoader = standbyResourceLoader
            standbyResourceLoader = nil
            streamingPlayer = incoming
            standbyPlayer = nil
            isUsingStreamingPlayer = true
            remotePlaybackFailed = false
            let token = UUID()
            remotePlayerToken = token
            if let item = standbyItem {
                observeRemoteItem(item, token: token)
                standbyItem = nil
                syncRemoteAudioTap(enabled: hapticsEngine?.needsAudioTap == true)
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
        canvasAnimatedGeneration += 1
        canvasAnimatedTrackId = nil
        canvasAnimated1x1 = nil
        canvasAnimated3x4 = nil
        nowPlayingTrackId = nil
        nowPlayingArtwork = nil
        nowPlayingArtworkKey = nil
        AppGroupSync.shared.removeWidgetArtwork()
        hapticsEngine?.stop()
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }

    public func buildSpecs(for stream: ResolvedAudioStream) -> TrackAudioSpecs {
        let rawRate = AVAudioSession.sharedInstance().sampleRate
        let outRate = (rawRate.isFinite && rawRate > 0) ? rawRate : 48_000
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


    private func clampedRate(_ rate: Float) -> Float {
        let finite = rate.isFinite ? rate : 1.0
        return max(0.25, min(3.0, finite))
    }

    private func persistEffects() {
        guard let data = try? JSONEncoder().encode(effects) else { return }
        AppGroupSync.shared.defaults.set(data, forKey: Self.effectsDefaultsKey)
    }

    private func applyEffectsSettings() {
        skipSilenceFlag.set(effects.skipSilenceEnabled)
        guard isConfigured else { return }
        let rate = clampedRate(effects.rate)
        let isUnitySpeedPitch = abs(rate - 1.0) < 0.001 && abs(effects.pitchCents) < 1.0
        timePitch.bypass = isUnitySpeedPitch
        timePitch.rate = rate
        timePitch.pitch = effects.pitchCents
        if let player = streamingPlayer {
            player.defaultRate = rate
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
        remoteTapTask?.cancel()
        remoteTapTask = nil
        activeRemoteTap = nil
        streamingPlayer?.pause()
        streamingPlayer = nil
        activeResourceLoader?.cancelAll()
        activeResourceLoader = nil
        standbyPlayer?.pause()
        standbyPlayer = nil
        standbyResourceLoader?.cancelAll()
        standbyResourceLoader = nil
        standbyItem = nil
        removeRemoteObservers()
        remoteEndedToken = nil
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
                            if let duration = player.currentItem?.duration {
                                let durationSeconds = CMTimeGetSeconds(duration)
                                if durationSeconds.isFinite && durationSeconds > 0 {
                                    var resolvedMs = Int64(durationSeconds * 1000)
                                    if let streamMs = self.activeStream?.durationMs,
                                       streamMs > 0,
                                       resolvedMs > streamMs + 10_000 {
                                        resolvedMs = streamMs
                                    }
                                    if abs(resolvedMs - self.durationMs) > 250 {
                                        self.durationMs = resolvedMs
                                    }
                                }
                            }
                            let effectiveDuration = self.effectiveRemoteDurationMs()
                            let seconds = CMTimeGetSeconds(player.currentTime())
                            if seconds.isFinite && seconds >= 0 {
                                let rawMs = Int64(seconds * 1000)
                                let now = Date()
                                if rawMs >= self.lastRemoteProgressMs + 40 || rawMs < self.lastRemoteProgressMs - 250 {
                                    self.lastRemoteProgressMs = rawMs
                                    self.lastRemoteProgressAt = now
                                }
                                let clampedMs = effectiveDuration > 0 ? min(effectiveDuration, rawMs) : rawMs
                                if clampedMs != self.currentPositionMs {
                                    self.currentPositionMs = clampedMs
                                }
                                if effectiveDuration > 1_000 {
                                    let sinceStartOrSeek = now.timeIntervalSince(self.remoteStartOrSeekAt)
                                    let stalledFor = now.timeIntervalSince(self.lastRemoteProgressAt)
                                    let passedEnd = rawMs >= effectiveDuration + 250
                                    let pausedAtEnd = rawMs >= effectiveDuration - 800
                                        && player.timeControlStatus == .paused
                                        && sinceStartOrSeek >= 0.6
                                    let hungAtEnd = rawMs >= effectiveDuration - 600
                                        && stalledFor >= 1.2
                                        && sinceStartOrSeek >= 1.2
                                    if passedEnd || pausedAtEnd || hungAtEnd {
                                        await self.finishRemoteTrackIfNeeded(token: self.remotePlayerToken)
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
                                let rawMs = Int64((Double(max(0, frame)) / sampleRate) * 1000.0)
                                let clampedMs = self.durationMs > 0 ? min(self.durationMs, rawMs) : rawMs
                                if clampedMs != self.currentPositionMs {
                                    self.currentPositionMs = clampedMs
                                }
                                let graceFrames = Int64(sampleRate * 0.35)
                                if frame >= file.length + graceFrames {
                                    self.activeDeckScheduled = false
                                    self.isPlaying = false
                                    if self.durationMs > 0 { self.currentPositionMs = self.durationMs }
                                    self.hapticsEngine?.stop()
                                    await self.onTrackEnded?()
                                }
                            }
                        }
                    }
                    if self.isPlaying {
                        self.nowPlayingElapsedCounter += 1
                        if self.nowPlayingElapsedCounter >= 10 {
                            self.nowPlayingElapsedCounter = 0
                            self.updateNowPlayingElapsed()
                        }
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
        let previousRoute = activeRoute
        let nextRoute = AudioOutputRoute(
            id: output?.uid ?? "default",
            name: output?.portName ?? "Speaker",
            portType: portType,
            maxSampleRateHz: AVAudioSession.sharedInstance().sampleRate,
            isExternalDac: isExternal
        )
        activeRoute = nextRoute
        let isBluetooth = output?.portType == .bluetoothA2DP || output?.portType == .bluetoothLE || output?.portType == .bluetoothHFP
        hapticsEngine?.setBluetoothHeadphonesConnected(isBluetooth)
        if previousRoute?.id != nextRoute.id || previousRoute?.name != nextRoute.name {
            onRouteChanged?(nextRoute)
        }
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
        let sessionRate = AVAudioSession.sharedInstance().sampleRate
        if !audioEngine.isRunning, sessionRate >= 8_000, abs((canonicalFormat?.sampleRate ?? 0) - sessionRate) > 1 {
            canonicalFormat = Self.makeCanonicalFormat()
        }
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
        #if canImport(UIKit)
        UIApplication.shared.beginReceivingRemoteControlEvents()
        #endif
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false

        Self.attachRemoteTargets(owner: self)
    }

    private nonisolated static func attachRemoteTargets(owner: LastWaveAudioEngine) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak owner] _ in
            Task { @MainActor [weak owner] in
                guard let owner else { return }
                if owner.hasActiveMedia {
                    owner.resume()
                } else if let callback = owner.onRemoteCommand {
                    await callback(.playPause)
                }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak owner] _ in
            Task { @MainActor [weak owner] in owner?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak owner] _ in
            Task { @MainActor [weak owner] in
                guard let owner else { return }
                if let cb = owner.onRemoteCommand { await cb(.playPause) }
                else { owner.isPlaying ? owner.pause() : owner.resume() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak owner] _ in
            Task { @MainActor [weak owner] in await owner?.onRemoteCommand?(.nextTrack) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak owner] _ in
            Task { @MainActor [weak owner] in await owner?.onRemoteCommand?(.previousTrack) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak owner] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let targetMs = Int64(posEvent.positionTime * 1000)
            Task { @MainActor [weak owner] in
                if let cb = owner?.onSeekCommand { await cb(targetMs) }
                else { owner?.seek(toMs: targetMs) }
            }
            return .success
        }
    }


    public func setCanvasKeyframe(_ url: URL?, trackId: String? = nil) {
        guard let url else {
            let hadCanvas = canvasKeyframePath != nil || canvasArtwork != nil || canvasAnimated1x1 != nil || canvasAnimated3x4 != nil
            canvasKeyframePath = nil
            canvasTrackId = nil
            canvasArtwork = nil
            canvasAnimatedGeneration += 1
            canvasAnimatedTrackId = nil
            canvasAnimated1x1 = nil
            canvasAnimated3x4 = nil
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
            self.canvasArtwork = Self.makeArtworkNonisolated(data: data, size: image.size)
            #else
            _ = data
            #endif
            self.refreshNowPlayingArtworkOverride()
        }
    }

    public func setCanvasMedia(_ bundle: CanvasMediaBundle?, trackId: String?) {
        canvasAnimatedGeneration += 1
        let generation = canvasAnimatedGeneration

        guard let bundle, !bundle.isEmpty, let trackId, !trackId.isEmpty else {
            let hadAnimated = canvasAnimated1x1 != nil || canvasAnimated3x4 != nil || canvasAnimatedTrackId != nil
            canvasAnimatedTrackId = nil
            canvasAnimated1x1 = nil
            canvasAnimated3x4 = nil
            if hadAnimated { refreshNowPlayingArtworkOverride() }
            return
        }

        let sqVideo = (bundle.squareVideoURL?.isFileURL == true) ? bundle.squareVideoURL : nil
        let tallVideo = (bundle.tallVideoURL?.isFileURL == true) ? bundle.tallVideoURL : nil
        let sqPreviewURL = bundle.squarePreviewURL
        let tallPreviewURL = bundle.tallPreviewURL
        let fallbackKeyframePath = (canvasTrackId == nil || canvasTrackId == trackId) ? canvasKeyframePath : nil

        guard sqVideo != nil || tallVideo != nil else {
            canvasAnimatedTrackId = nil
            canvasAnimated1x1 = nil
            canvasAnimated3x4 = nil
            refreshNowPlayingArtworkOverride()
            return
        }

        canvasAnimatedTrackId = trackId
        canvasAnimated1x1 = nil
        canvasAnimated3x4 = nil

        Task { @MainActor [weak self] in
            let loaded = await Task.detached(priority: .utility) { () -> (sqData: Data?, sqOK: Bool, sqStamp: Int, tallData: Data?, tallOK: Bool, tallStamp: Int) in
                let fm = FileManager.default
                func fileInfo(_ url: URL?) -> (Bool, Int) {
                    guard let url, url.isFileURL, fm.fileExists(atPath: url.path) else { return (false, 0) }
                    let attrs = try? fm.attributesOfItem(atPath: url.path)
                    let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                    guard size > 1_024 else { return (false, 0) }
                    let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                    return (true, Int(mtime))
                }
                let (sqOK, sqStamp) = fileInfo(sqVideo)
                let (tallOK, tallStamp) = fileInfo(tallVideo)
                let sqRaw = sqPreviewURL.flatMap { try? Data(contentsOf: $0) }
                let tallRaw = tallPreviewURL.flatMap { try? Data(contentsOf: $0) }
                let fallbackRaw = fallbackKeyframePath.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
                let sqData = sqRaw ?? fallbackRaw ?? tallRaw
                let tallData = tallRaw ?? fallbackRaw ?? sqRaw
                return (sqData, sqOK, sqStamp, tallData, tallOK, tallStamp)
            }.value

            guard let self,
                  !Task.isCancelled,
                  self.canvasAnimatedGeneration == generation,
                  self.canvasAnimatedTrackId == trackId else { return }

            #if canImport(UIKit)
            if #available(iOS 26, *) {
                let supported = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
                if loaded.sqOK,
                   let sqVideo,
                   let sqData = loaded.sqData,
                   supported.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork) {
                    self.canvasAnimated1x1 = Self.makeAnimatedArtworkNonisolated(
                        artworkID: "lastwave:\(trackId):1x1:\(loaded.sqStamp)",
                        previewData: sqData,
                        videoURL: sqVideo,
                        expectedAspect: 1.0
                    )
                }
                if loaded.tallOK,
                   let tallVideo,
                   let tallData = loaded.tallData,
                   supported.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) {
                    self.canvasAnimated3x4 = Self.makeAnimatedArtworkNonisolated(
                        artworkID: "lastwave:\(trackId):3x4:\(loaded.tallStamp)",
                        previewData: tallData,
                        videoURL: tallVideo,
                        expectedAspect: 3.0 / 4.0
                    )
                }
            }
            #endif
            self.refreshNowPlayingArtworkOverride()
        }
    }

    private func applyAnimatedArtwork(to info: inout [String: Any], forTrackId trackId: String?) {
        if #available(iOS 26, *) {
            let belongs = canvasAnimatedTrackId != nil && (trackId == nil || canvasAnimatedTrackId == trackId)
            let supported = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
            if belongs,
               let anim1x1 = canvasAnimated1x1 as? MPMediaItemAnimatedArtwork,
               supported.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork) {
                info[MPNowPlayingInfoProperty1x1AnimatedArtwork] = anim1x1
            } else {
                info.removeValue(forKey: MPNowPlayingInfoProperty1x1AnimatedArtwork)
            }
            if belongs,
               let anim3x4 = canvasAnimated3x4 as? MPMediaItemAnimatedArtwork,
               supported.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) {
                info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = anim3x4
            } else {
                info.removeValue(forKey: MPNowPlayingInfoProperty3x4AnimatedArtwork)
            }
        }
    }

    private func refreshNowPlayingArtworkOverride() {
        guard !isSystemNowPlayingSuppressed else { return }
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
        applyAnimatedArtwork(to: &info, forTrackId: nowPlayingTrackId)
        center.nowPlayingInfo = info
    }


    private func updateNowPlaying(track: PlayableTrack, stream: ResolvedAudioStream) {
        nowPlayingTrackId = track.id
        if isSystemNowPlayingSuppressed {
            let center = MPNowPlayingInfoCenter.default()
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            nowPlayingElapsedCounter = 0
            loadNowPlayingArtworkIfNeeded(track: track)
            _ = stream
            return
        }
        let totalMs = durationMs > 0 ? durationMs : (track.durationMs ?? 0)
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: Double(totalMs) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(currentPositionMs) / 1000.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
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
        applyAnimatedArtwork(to: &info, forTrackId: track.id)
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
            guard let resp = try? await HTTPClient.shared.send(url: artworkURL, timeout: 10),
                  resp.isSuccess,
                  !Task.isCancelled else { return }
            let data = resp.data
            guard let self,
                  self.nowPlayingArtworkKey == artworkString,
                  self.currentTrack?.id == trackID,
                  self.nowPlayingTrackId == trackID else { return }
            #if canImport(UIKit)
            guard let image = UIImage(data: data) else { return }
            let artwork = Self.makeArtworkNonisolated(data: data, size: image.size)
            self.nowPlayingArtwork = artwork
            Task.detached(priority: .utility) {
                if let thumbData = Self.makeWidgetThumbnailData(from: data, maxPixel: 300) {
                    AppGroupSync.shared.saveWidgetArtwork(thumbData)
                    AppGroupSync.shared.reloadWidgets()
                }
            }
            guard !self.isSystemNowPlayingSuppressed else { return }
            guard self.canvasArtwork == nil else { return }
            guard var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
            updated[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
            #endif
        }
    }

    #if canImport(UIKit)
    private nonisolated static func makeWidgetThumbnailData(from data: Data, maxPixel: CGFloat) -> Data? {
        guard let image = UIImage(data: data),
              image.size.width > 1,
              image.size.height > 1 else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxPixel ? (maxPixel / longest) : 1.0
        let targetSize = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.72)
    }
    #endif

    #if canImport(UIKit)
    private nonisolated static func makeArtworkNonisolated(data: Data, size: CGSize) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: size) { _ in
            UIImage(data: data) ?? UIImage()
        }
    }

    @available(iOS 26, *)
    private nonisolated static func makeAnimatedArtworkNonisolated(
        artworkID: String,
        previewData: Data,
        videoURL: URL,
        expectedAspect: CGFloat
    ) -> MPMediaItemAnimatedArtwork {
        MPMediaItemAnimatedArtwork(
            artworkID: artworkID,
            previewImageRequestHandler: { requestedSize, completion in
                completion(Self.scaledPreviewImage(
                    from: previewData,
                    targetSize: requestedSize,
                    expectedAspect: expectedAspect
                ))
            },
            videoAssetFileURLRequestHandler: { _, completion in
                guard videoURL.isFileURL,
                      FileManager.default.fileExists(atPath: videoURL.path) else {
                    completion(nil)
                    return
                }
                completion(videoURL)
            }
        )
    }

    private nonisolated static func scaledPreviewImage(
        from data: Data,
        targetSize: CGSize,
        expectedAspect: CGFloat
    ) -> UIImage? {
        guard let base = UIImage(data: data),
              base.size.width > 1,
              base.size.height > 1 else { return nil }
        let baseAspect = base.size.width / base.size.height
        let hasValidTarget = targetSize.width.isFinite
            && targetSize.height.isFinite
            && targetSize.width >= 16
            && targetSize.height >= 16
        let resolvedTarget: CGSize
        if hasValidTarget {
            let maxDim: CGFloat = 2048
            let longest = max(targetSize.width, targetSize.height)
            let clampScale = longest > maxDim ? (maxDim / longest) : 1.0
            resolvedTarget = CGSize(
                width: max(16, (targetSize.width * clampScale).rounded()),
                height: max(16, (targetSize.height * clampScale).rounded())
            )
        } else {
            if abs(baseAspect - expectedAspect) <= 0.03 {
                return base
            }
            if baseAspect > expectedAspect {
                resolvedTarget = CGSize(
                    width: max(16, (base.size.height * expectedAspect).rounded()),
                    height: base.size.height
                )
            } else {
                resolvedTarget = CGSize(
                    width: base.size.width,
                    height: max(16, (base.size.width / expectedAspect).rounded())
                )
            }
        }
        let targetAspect = resolvedTarget.width / resolvedTarget.height
        let aspectDiffers = abs(baseAspect - targetAspect) > 0.03
        let needsResize = resolvedTarget.width < base.size.width || resolvedTarget.height < base.size.height
        guard aspectDiffers || needsResize else {
            return base
        }
        let scale = max(resolvedTarget.width / base.size.width, resolvedTarget.height / base.size.height)
        let drawSize = CGSize(width: base.size.width * scale, height: base.size.height * scale)
        let origin = CGPoint(
            x: (resolvedTarget.width - drawSize.width) * 0.5,
            y: (resolvedTarget.height - drawSize.height) * 0.5
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: resolvedTarget, format: format)
        return renderer.image { _ in
            base.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }
    #endif

    private func updateNowPlayingElapsed() {
        guard !isSystemNowPlayingSuppressed else { return }
        let center = MPNowPlayingInfoCenter.default()
        guard var info = center.nowPlayingInfo else { return }
        if durationMs > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = Double(durationMs) / 1000.0
        }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(currentPositionMs) / 1000.0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(clampedRate(effects.rate)) : 0.0
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }
}
