import Foundation
import Observation


public enum LastWaveError: LocalizedError, Sendable {
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case networkFailure(String)
    case decodingFailure(String)
    case unauthorized(String)
    case notFound(String)
    case unsupportedFormat(String)
    case audioEngineFailure(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url): return "Invalid URL: \(url)"
        case .httpError(let code, let message): return "HTTP \(code): \(message)"
        case .networkFailure(let message): return "Network error: \(message)"
        case .decodingFailure(let message): return "Decoding error: \(message)"
        case .unauthorized(let message): return "Authentication required: \(message)"
        case .notFound(let message): return "Not found: \(message)"
        case .unsupportedFormat(let message): return "Unsupported format: \(message)"
        case .audioEngineFailure(let message): return "Audio engine error: \(message)"
        case .cancelled: return "Operation cancelled"
        }
    }
}


public enum MediaType: String, Codable, Sendable, Equatable {
    case song
    case podcastEpisode
}

public enum RepeatMode: String, Codable, Sendable, CaseIterable, Equatable {
    case off
    case all
    case one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

public enum AudioQualityTier: Int, Codable, Sendable, CaseIterable, Equatable, Comparable {
    case youtube = -1
    case dataSaver = 4
    case mp3_320 = 5
    case cdLossless = 6
    case hiRes96 = 7
    case maxHiRes192 = 27
    case dolbyAtmos = 28

    public static func < (lhs: AudioQualityTier, rhs: AudioQualityTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var displayName: String {
        switch self {
        case .youtube: return "Standard (YouTube)"
        case .dataSaver: return "Data Saver (96 kbps)"
        case .mp3_320: return "High (320 kbps)"
        case .cdLossless: return "CD Lossless (16-bit/44.1 kHz)"
        case .hiRes96: return "Hi-Res (24-bit/96 kHz)"
        case .maxHiRes192: return "Max Hi-Res (24-bit/192 kHz)"
        case .dolbyAtmos: return "Dolby Atmos"
        }
    }

    public var addonQueryParameter: String {
        switch self {
        case .dolbyAtmos, .cdLossless: return "lossless"
        case .maxHiRes192, .hiRes96: return "hi_res"
        case .mp3_320: return "high"
        case .dataSaver: return "low"
        case .youtube: return "standard"
        }
    }

    public var attemptOrder: [AudioQualityTier] {
        switch self {
        case .youtube:
            return []
        case .dolbyAtmos:
            return [.dolbyAtmos, .maxHiRes192, .hiRes96, .cdLossless, .mp3_320]
        case .maxHiRes192:
            return [.maxHiRes192, .hiRes96, .cdLossless, .mp3_320]
        case .hiRes96:
            return [.hiRes96, .cdLossless, .mp3_320]
        case .mp3_320:
            return [.mp3_320, .dataSaver]
        case .dataSaver:
            return [.dataSaver]
        case .cdLossless:
            return [.cdLossless, .hiRes96, .maxHiRes192, .mp3_320]
        }
    }
}

public struct PlayableTrack: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String {
        internalTrackId ?? videoId ?? playbackUrl ?? "\(title)|\(artist)"
    }

    public let title: String
    public let artist: String
    public let album: String?
    public let artworkUrl: String?
    public let videoId: String?
    public let internalTrackId: String?
    public let playbackUrl: String?
    public let playbackMimeType: String?
    public let durationMs: Int64?
    public let mediaType: MediaType
    public let showId: String?
    public let trackNumber: Int?
    public let isExplicit: Bool
    public let artistBrowseId: String?

    public init(
        title: String,
        artist: String,
        album: String? = nil,
        artworkUrl: String? = nil,
        videoId: String? = nil,
        internalTrackId: String? = nil,
        playbackUrl: String? = nil,
        playbackMimeType: String? = nil,
        durationMs: Int64? = nil,
        mediaType: MediaType = .song,
        showId: String? = nil,
        trackNumber: Int? = nil,
        isExplicit: Bool = false,
        artistBrowseId: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.videoId = videoId
        self.internalTrackId = internalTrackId
        self.playbackUrl = playbackUrl
        self.playbackMimeType = playbackMimeType
        self.durationMs = durationMs
        self.mediaType = mediaType
        self.showId = showId
        self.trackNumber = trackNumber
        self.isExplicit = isExplicit
        self.artistBrowseId = artistBrowseId
    }
}

public struct ArtistSummary: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let subtitle: String?
    public let artworkUrl: String?

    public init(id: String, name: String, subtitle: String? = nil, artworkUrl: String? = nil) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.artworkUrl = artworkUrl
    }
}

public struct ArtistRelease: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let year: String?
    public let artworkUrl: String?
    public let isSingle: Bool

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        year: String? = nil,
        artworkUrl: String? = nil,
        isSingle: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.year = year
        self.artworkUrl = artworkUrl
        self.isSingle = isSingle
    }
}

public struct ArtistDetail: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let description: String?
    public let subscriberText: String?
    public let artworkUrl: String?
    public let bannerUrl: String?
    public let topTracks: [PlayableTrack]
    public let albums: [ArtistRelease]
    public let singles: [ArtistRelease]
    public let relatedArtists: [ArtistSummary]

    public init(
        id: String,
        name: String,
        description: String? = nil,
        subscriberText: String? = nil,
        artworkUrl: String? = nil,
        bannerUrl: String? = nil,
        topTracks: [PlayableTrack] = [],
        albums: [ArtistRelease] = [],
        singles: [ArtistRelease] = [],
        relatedArtists: [ArtistSummary] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.subscriberText = subscriberText
        self.artworkUrl = artworkUrl
        self.bannerUrl = bannerUrl
        self.topTracks = topTracks
        self.albums = albums
        self.singles = singles
        self.relatedArtists = relatedArtists
    }
}

public struct ResolvedAudioStream: Codable, Sendable, Equatable {
    public let url: URL
    public let mimeType: String
    public let codec: String?
    public let bitrateKbps: Int?
    public let bitDepth: Int?
    public let sampleRateHz: Double?
    public let qualityTier: AudioQualityTier
    public let headers: [String: String]
    public let sourceName: String
    public let isLossless: Bool
    public let isDolbyAtmos: Bool
    public let loudnessDb: Double?
    public let expiresAt: Date?
    public let isChunkedRangeRequired: Bool
    public let durationMs: Int64?

    public init(
        url: URL,
        mimeType: String,
        codec: String? = nil,
        bitrateKbps: Int? = nil,
        bitDepth: Int? = nil,
        sampleRateHz: Double? = nil,
        qualityTier: AudioQualityTier,
        headers: [String: String] = [:],
        sourceName: String,
        isLossless: Bool = false,
        isDolbyAtmos: Bool = false,
        loudnessDb: Double? = nil,
        expiresAt: Date? = nil,
        isChunkedRangeRequired: Bool = false,
        durationMs: Int64? = nil
    ) {
        self.url = url
        self.mimeType = mimeType
        self.codec = codec
        self.bitrateKbps = bitrateKbps
        self.bitDepth = bitDepth
        self.sampleRateHz = sampleRateHz
        self.qualityTier = qualityTier
        self.headers = headers
        self.sourceName = sourceName
        self.isLossless = isLossless
        self.isDolbyAtmos = isDolbyAtmos
        self.loudnessDb = loudnessDb
        self.expiresAt = expiresAt
        self.isChunkedRangeRequired = isChunkedRangeRequired
        self.durationMs = durationMs
    }

    public var isExpired: Bool {
        guard let expiresAt else { return false }
        return Date().addingTimeInterval(30) >= expiresAt
    }

    public var qualityBadge: String? {
        if isDolbyAtmos { return "Dolby Atmos" }
        if let depth = bitDepth, let rate = sampleRateHz, isLossless {
            let kHz = rate >= 1000 ? rate / 1000.0 : rate
            let rateText = kHz.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(kHz))" : String(format: "%.1f", kHz)
            return "\(depth)-bit / \(rateText) kHz"
        }
        if isLossless { return "FLAC" }
        if let bitrateKbps { return "\(bitrateKbps) kbps" }
        return codec?.uppercased()
    }
}

public struct TrackAudioSpecs: Codable, Sendable, Equatable {
    public let codec: String?
    public let bitrateKbps: Int?
    public let bitDepth: Int?
    public let sampleRateHz: Double?
    public let outputSampleRateHz: Double
    public let isLossless: Bool
    public let isHiRes: Bool
    public let isDolbyAtmos: Bool
    public let signalPath: String
    public let sourceName: String

    public init(
        codec: String?,
        bitrateKbps: Int?,
        bitDepth: Int?,
        sampleRateHz: Double?,
        outputSampleRateHz: Double,
        isLossless: Bool,
        isHiRes: Bool,
        isDolbyAtmos: Bool,
        signalPath: String,
        sourceName: String
    ) {
        self.codec = codec
        self.bitrateKbps = bitrateKbps
        self.bitDepth = bitDepth
        self.sampleRateHz = sampleRateHz
        self.outputSampleRateHz = outputSampleRateHz
        self.isLossless = isLossless
        self.isHiRes = isHiRes
        self.isDolbyAtmos = isDolbyAtmos
        self.signalPath = signalPath
        self.sourceName = sourceName
    }
}


public struct AutomixTelemetry: Sendable, Equatable {
    public let isBlending: Bool
    public let progress: Double
    public let outgoingBpm: Double?
    public let incomingBpm: Double?
    public let outgoingKey: String?
    public let incomingKey: String?
    public let phaseLabel: String

    public static let idle = AutomixTelemetry(
        isBlending: false,
        progress: 0,
        outgoingBpm: nil,
        incomingBpm: nil,
        outgoingKey: nil,
        incomingKey: nil,
        phaseLabel: "Idle"
    )

    public init(
        isBlending: Bool,
        progress: Double,
        outgoingBpm: Double? = nil,
        incomingBpm: Double? = nil,
        outgoingKey: String? = nil,
        incomingKey: String? = nil,
        phaseLabel: String = "Idle"
    ) {
        self.isBlending = isBlending
        self.progress = progress
        self.outgoingBpm = outgoingBpm
        self.incomingBpm = incomingBpm
        self.outgoingKey = outgoingKey
        self.incomingKey = incomingKey
        self.phaseLabel = phaseLabel
    }
}

public struct QueueState: Sendable, Equatable {
    public var items: [PlayableTrack]
    public var currentIndex: Int
    public var shuffleOrder: [Int]
    public var shuffleEnabled: Bool
    public var repeatMode: RepeatMode
    public var sourceLabel: String
    public var isEndlessRadio: Bool

    public var currentTrack: PlayableTrack? {
        items.indices.contains(currentIndex) ? items[currentIndex] : nil
    }

    public init(
        items: [PlayableTrack] = [],
        currentIndex: Int = -1,
        shuffleOrder: [Int] = [],
        shuffleEnabled: Bool = false,
        repeatMode: RepeatMode = .off,
        sourceLabel: String = "LastWave",
        isEndlessRadio: Bool = false
    ) {
        self.items = items
        self.currentIndex = currentIndex
        self.shuffleOrder = shuffleOrder
        self.shuffleEnabled = shuffleEnabled
        self.repeatMode = repeatMode
        self.sourceLabel = sourceLabel
        self.isEndlessRadio = isEndlessRadio
    }
}

@MainActor
@Observable
public final class PlaybackState {
    public var currentTrack: PlayableTrack?
    public var isPlaying: Bool = false
    public var isBuffering: Bool = false
    public var positionMs: Int64 = 0
    public var bufferedPositionMs: Int64 = 0
    public var durationMs: Int64 = 0
    public var playbackRate: Float = 1.0
    public var pitchSemitones: Float = 0.0
    public var volume: Float = 1.0
    public var queue: QueueState = QueueState()
    public var audioSpecs: TrackAudioSpecs?
    public var playingQualityTier: AudioQualityTier?
    public var isQualityUpgradePending: Bool = false
    public var sleepTimerRemainingSeconds: Int?
    public var sleepTimerTotalSeconds: Int?
    public var sleepTimerEndOfTrack: Bool = false
    public var isCrossfading: Bool = false
    public var automixTelemetry: AutomixTelemetry = .idle
    public var errorMessage: String?
    public var isFavorite: Bool = false
    public var isJamActive: Bool = false
    public var outputRouteName: String = "Speaker"
    public var activeSponsorSegments: [SponsorBlockSegment] = []

    public init() {}
}

@MainActor
public protocol PlaybackControllerProtocol: AnyObject {
    var state: PlaybackState { get }
    func play(tracks: [PlayableTrack], startIndex: Int, sourceLabel: String) async
    func enqueueNext(_ track: PlayableTrack)
    func enqueueEnd(_ track: PlayableTrack)
    func removeFromQueue(at index: Int)
    func moveQueueItem(from source: Int, to destination: Int)
    func togglePlayPause() async
    func seek(toMs positionMs: Int64) async
    func skipNext() async
    func skipPrevious() async
    func toggleShuffle()
    func cycleRepeatMode()
    func toggleFavoriteCurrent() async
    func setSleepTimer(seconds: Int?)
    func clearError()
}


public struct EQBand: Identifiable, Codable, Sendable, Equatable {
    public let id: Int
    public let frequencyHz: Float
    public var gainDb: Float
    public var bandwidthOctaves: Float
    public var isBypassed: Bool

    public init(
        id: Int,
        frequencyHz: Float,
        gainDb: Float = 0.0,
        bandwidthOctaves: Float = 1.0,
        isBypassed: Bool = false
    ) {
        self.id = id
        self.frequencyHz = frequencyHz
        self.gainDb = gainDb
        self.bandwidthOctaves = bandwidthOctaves
        self.isBypassed = isBypassed
    }
}

public struct AutoEQProfile: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let source: String
    public let preampDb: Float
    public let bands: [EQBand]

    public init(id: String, name: String, source: String, preampDb: Float, bands: [EQBand]) {
        self.id = id
        self.name = name
        self.source = source
        self.preampDb = preampDb
        self.bands = bands
    }
}

public struct AudioEffectsSettings: Codable, Sendable, Equatable {
    public var eqEnabled: Bool
    public var preampDb: Float
    public var eqBands: [EQBand]
    public var activeAutoEQName: String?
    public var rate: Float
    public var pitchCents: Float
    public var gaplessEnabled: Bool
    public var crossfadeSeconds: Double
    public var automixEnabled: Bool
    public var skipSilenceEnabled: Bool
    public var skipSilenceThresholdDb: Float
    public var replayGainEnabled: Bool
    public var targetLufs: Double
    public var hiResDacEnabled: Bool

    public static let iso15Frequencies: [Float] = [
        25, 40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000
    ]

    public static var default15Bands: [EQBand] {
        iso15Frequencies.enumerated().map { index, freq in
            EQBand(id: index, frequencyHz: freq, gainDb: 0, bandwidthOctaves: 0.75, isBypassed: false)
        }
    }

    public static let `default` = AudioEffectsSettings(
        eqEnabled: false,
        preampDb: 0.0,
        eqBands: default15Bands,
        activeAutoEQName: nil,
        rate: 1.0,
        pitchCents: 0.0,
        gaplessEnabled: true,
        crossfadeSeconds: 0.0,
        automixEnabled: false,
        skipSilenceEnabled: false,
        skipSilenceThresholdDb: -48.0,
        replayGainEnabled: true,
        targetLufs: -14.0,
        hiResDacEnabled: true
    )

    public init(
        eqEnabled: Bool,
        preampDb: Float,
        eqBands: [EQBand],
        activeAutoEQName: String? = nil,
        rate: Float = 1.0,
        pitchCents: Float = 0.0,
        gaplessEnabled: Bool = true,
        crossfadeSeconds: Double = 0.0,
        automixEnabled: Bool = false,
        skipSilenceEnabled: Bool = false,
        skipSilenceThresholdDb: Float = -48.0,
        replayGainEnabled: Bool = true,
        targetLufs: Double = -14.0,
        hiResDacEnabled: Bool = true
    ) {
        self.eqEnabled = eqEnabled
        self.preampDb = preampDb
        self.eqBands = eqBands
        self.activeAutoEQName = activeAutoEQName
        self.rate = rate
        self.pitchCents = pitchCents
        self.gaplessEnabled = gaplessEnabled
        self.crossfadeSeconds = crossfadeSeconds
        self.automixEnabled = automixEnabled
        self.skipSilenceEnabled = skipSilenceEnabled
        self.skipSilenceThresholdDb = skipSilenceThresholdDb
        self.replayGainEnabled = replayGainEnabled
        self.targetLufs = targetLufs
        self.hiResDacEnabled = hiResDacEnabled
    }
}

public struct AudioOutputRoute: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let portType: String
    public let maxSampleRateHz: Double
    public let isExternalDac: Bool

    public init(id: String, name: String, portType: String, maxSampleRateHz: Double, isExternalDac: Bool) {
        self.id = id
        self.name = name
        self.portType = portType
        self.maxSampleRateHz = maxSampleRateHz
        self.isExternalDac = isExternalDac
    }
}

@MainActor
public protocol AudioEngineProtocol: AnyObject {
    var effects: AudioEffectsSettings { get set }
    var activeRoute: AudioOutputRoute? { get }
    var spectrumLevels: [Float] { get }
    func loadAndPlay(stream: ResolvedAudioStream, track: PlayableTrack, startPositionMs: Int64) async throws
    func prepareStandby(stream: ResolvedAudioStream, track: PlayableTrack) async throws
    func pause()
    func resume()
    func seek(toMs positionMs: Int64)
    func setVolume(_ volume: Float)
    func setRateAndPitch(rate: Float, pitchCents: Float)
    func applyEQBands(_ bands: [EQBand], preampDb: Float, enabled: Bool)
    func importAutoEQ(parametricText: String, name: String) throws -> AutoEQProfile
    func triggerCrossfade(durationSeconds: Double) async
    func stop()
}


public enum MusicHapticsMode: String, Codable, Sendable, CaseIterable, Equatable {
    case wholeSong
    case bassAndBeats
    case vocalsOnly

    public var label: String {
        switch self {
        case .wholeSong: return "Whole Song"
        case .bassAndBeats: return "Bass & Beats"
        case .vocalsOnly: return "Vocals Only"
        }
    }
}

public enum MusicHapticsPreset: String, Codable, Sendable, CaseIterable, Equatable {
    case subtle
    case balanced
    case bassBoost

    public var label: String {
        switch self {
        case .subtle: return "Subtle"
        case .balanced: return "Balanced"
        case .bassBoost: return "Bass Boost"
        }
    }

    public var amplitudeScale: Float {
        switch self {
        case .subtle: return 0.40
        case .balanced: return 0.70
        case .bassBoost: return 1.00
        }
    }

    public var bassBoostMultiplier: Float {
        switch self {
        case .subtle: return 0.85
        case .balanced: return 1.15
        case .bassBoost: return 1.60
        }
    }

    public var sharpnessBias: Float {
        switch self {
        case .subtle: return 0.45
        case .balanced: return 0.35
        case .bassBoost: return 0.18
        }
    }
}

public enum MusicHapticsEngineMode: String, Codable, Sendable, CaseIterable, Equatable {
    case auto
    case coreHapticsDsp
    case iosMusicHaptics
}

public struct MusicHapticsConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var mode: MusicHapticsMode
    public var preset: MusicHapticsPreset
    public var engineMode: MusicHapticsEngineMode
    public var pauseInLowPowerMode: Bool
    public var disableOnBluetoothHeadphones: Bool

    public init(
        enabled: Bool = false,
        mode: MusicHapticsMode = .wholeSong,
        preset: MusicHapticsPreset = .balanced,
        engineMode: MusicHapticsEngineMode = .auto,
        pauseInLowPowerMode: Bool = true,
        disableOnBluetoothHeadphones: Bool = false
    ) {
        self.enabled = enabled
        self.mode = mode
        self.preset = preset
        self.engineMode = engineMode
        self.pauseInLowPowerMode = pauseInLowPowerMode
        self.disableOnBluetoothHeadphones = disableOnBluetoothHeadphones
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case mode
        case preset
        case engineMode
        case pauseInLowPowerMode
        case disableOnBluetoothHeadphones
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        self.mode = try c.decodeIfPresent(MusicHapticsMode.self, forKey: .mode) ?? .wholeSong
        self.preset = try c.decodeIfPresent(MusicHapticsPreset.self, forKey: .preset) ?? .balanced
        self.engineMode = try c.decodeIfPresent(MusicHapticsEngineMode.self, forKey: .engineMode) ?? .auto
        self.pauseInLowPowerMode = try c.decodeIfPresent(Bool.self, forKey: .pauseInLowPowerMode) ?? true
        self.disableOnBluetoothHeadphones = try c.decodeIfPresent(Bool.self, forKey: .disableOnBluetoothHeadphones) ?? false
    }
}

@MainActor
@Observable
public final class MusicHapticsState {
    public var config: MusicHapticsConfig = MusicHapticsConfig()
    public var isHardwareSupported: Bool = false
    public var isActive: Bool = false
    public var currentBassEnergy: Float = 0.0
    public var lastBeatTimestamp: Date?

    public init() {}
}

@MainActor
public protocol MusicHapticsEngineProtocol: AnyObject {
    var state: MusicHapticsState { get }
    func updateConfig(_ config: MusicHapticsConfig)
    func setEnabled(_ enabled: Bool)
    func toggle()
    func start()
    func stop()
    func processPCMBuffer(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double)
}


public enum AddonKind: String, Codable, Sendable, CaseIterable, Equatable {
    case losslessAudio
    case lyrics
    case sponsorBlock
    case metadata
    case coverArt
}

public enum AddonHealth: Sendable, Equatable {
    case ok(info: String?)
    case unreachable(reason: String)
    case rejected(reason: String)
}

public struct InstalledAddon: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    public var baseURL: URL
    public var version: String
    public var kinds: [AddonKind]
    public var isEnabled: Bool
    public var priority: Int
    public var maxBitDepth: Int
    public var maxSampleRateHz: Double
    public var settings: [String: String]

    public init(
        id: String,
        name: String,
        baseURL: URL,
        version: String = "1.0.0",
        kinds: [AddonKind] = [.losslessAudio],
        isEnabled: Bool = true,
        priority: Int = 0,
        maxBitDepth: Int = 24,
        maxSampleRateHz: Double = 192_000,
        settings: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.version = version
        self.kinds = kinds
        self.isEnabled = isEnabled
        self.priority = priority
        self.maxBitDepth = maxBitDepth
        self.maxSampleRateHz = maxSampleRateHz
        self.settings = settings
    }
}

public struct AddonManifest: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let version: String
    public let resources: [String]
    public let root: String?
    public let maxBitDepth: Int?
    public let maxSampleRateHz: Double?

    public init(
        id: String = "",
        name: String = "",
        version: String = "1.0.0",
        resources: [String] = [],
        root: String? = nil,
        maxBitDepth: Int? = nil,
        maxSampleRateHz: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.resources = resources
        self.root = root
        self.maxBitDepth = maxBitDepth
        self.maxSampleRateHz = maxSampleRateHz
    }

    public func declares(_ resource: String) -> Bool {
        resources.contains { $0.caseInsensitiveCompare(resource) == .orderedSame }
    }
}

public enum SponsorBlockCategory: String, Codable, Sendable, CaseIterable, Equatable {
    case musicOfftopic = "music_offtopic"
    case sponsor
    case intro
    case outro
    case selfpromo
    case interaction
    case preview
}

public struct SponsorBlockSegment: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let category: SponsorBlockCategory
    public let startTimeSeconds: Double
    public let endTimeSeconds: Double
    public var startMs: Int64 { Int64(max(0, startTimeSeconds * 1000.0)) }
    public var endMs: Int64 { Int64(max(0, endTimeSeconds * 1000.0)) }

    public init(id: String, category: SponsorBlockCategory, startTimeSeconds: Double, endTimeSeconds: Double) {
        self.id = id
        self.category = category
        self.startTimeSeconds = startTimeSeconds
        self.endTimeSeconds = endTimeSeconds
    }
}

public struct AddonMetadataMatch: Codable, Sendable, Equatable {
    public let title: String
    public let artist: String
    public let album: String?
    public let artworkUrl: URL?
    public let year: Int?
    public let isrc: String?
    public let sourceName: String
    public let confidence: Double

    public init(
        title: String,
        artist: String,
        album: String? = nil,
        artworkUrl: URL? = nil,
        year: Int? = nil,
        isrc: String? = nil,
        sourceName: String,
        confidence: Double
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.year = year
        self.isrc = isrc
        self.sourceName = sourceName
        self.confidence = confidence
    }
}

@MainActor
@Observable
public final class AddonRegistryState {
    public var addons: [InstalledAddon] = []
    public var healthById: [String: AddonHealth] = [:]
    public var raceModeEnabled: Bool = true
    public var sponsorBlockEnabled: Bool = true
    public var enabledSponsorCategories: Set<SponsorBlockCategory> = [
        .musicOfftopic, .sponsor, .intro, .outro, .selfpromo
    ]

    public init() {}
}

public protocol AddonRegistryProtocol: Sendable {
    func installAddon(from url: URL) async throws -> InstalledAddon
    func removeAddon(id: String) async
    func setAddonEnabled(id: String, enabled: Bool) async
    func checkHealth(id: String) async -> AddonHealth
    func resolveLosslessStream(for track: PlayableTrack, preferredQuality: AudioQualityTier) async -> ResolvedAudioStream?
    func fetchSponsorBlockSegments(videoId: String) async -> [SponsorBlockSegment]
    func fetchMetadataAndCoverArt(title: String, artist: String, album: String?) async -> [AddonMetadataMatch]
}


public enum AuthProvider: String, Codable, Sendable, Equatable {
    case spotify
    case youtubeMusic
    case appleMusic
    case lastFm
}

public struct AuthAccount: Codable, Sendable, Equatable {
    public let provider: AuthProvider
    public let userId: String
    public let displayName: String
    public let avatarUrl: URL?
    public let isPremium: Bool
    public let connectedAt: Date

    public init(
        provider: AuthProvider,
        userId: String,
        displayName: String,
        avatarUrl: URL? = nil,
        isPremium: Bool = false,
        connectedAt: Date = Date()
    ) {
        self.provider = provider
        self.userId = userId
        self.displayName = displayName
        self.avatarUrl = avatarUrl
        self.isPremium = isPremium
        self.connectedAt = connectedAt
    }
}

public struct SyncedPlaylist: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let provider: AuthProvider
    public let title: String
    public let description: String?
    public let artworkUrl: URL?
    public let trackCount: Int
    public let tracks: [PlayableTrack]

    public init(
        id: String,
        provider: AuthProvider,
        title: String,
        description: String? = nil,
        artworkUrl: URL? = nil,
        trackCount: Int,
        tracks: [PlayableTrack] = []
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.description = description
        self.artworkUrl = artworkUrl
        self.trackCount = trackCount
        self.tracks = tracks
    }
}

public struct JamParticipant: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let isHost: Bool
    public let avatarUrl: URL?

    public init(id: String, displayName: String, isHost: Bool, avatarUrl: URL? = nil) {
        self.id = id
        self.displayName = displayName
        self.isHost = isHost
        self.avatarUrl = avatarUrl
    }
}

@MainActor
@Observable
public final class AuthSyncState {
    public var spotifyAccount: AuthAccount?
    public var youtubeAccount: AuthAccount?
    public var lastFmUsername: String?
    public var discordEnabled: Bool = false
    public var isDiscordConnected: Bool = false
    public var jamRoomCode: String?
    public var jamParticipants: [JamParticipant] = []
    public var isSyncing: Bool = false
    public var lastSyncError: String?

    public init() {}
}

public protocol SpotifyAuthProtocol: Sendable {
    func signInWithPKCE() async throws -> AuthAccount
    func importBearerOrSpDcCookie(_ rawValue: String) async throws -> AuthAccount
    func fetchLikedSongs() async throws -> [PlayableTrack]
    func fetchPlaylists() async throws -> [SyncedPlaylist]
    func signOut() async
}

public protocol YouTubeMusicSyncProtocol: Sendable {
    func storeSessionCookie(_ cookie: String, authUser: String) async throws -> AuthAccount
    func syncLibraryAndHistory() async throws -> (liked: [PlayableTrack], playlists: [SyncedPlaylist], history: [PlayableTrack])
    func setTrackLiked(videoId: String, liked: Bool) async throws
    func pushPlaylistTracks(playlistId: String, tracks: [PlayableTrack]) async throws
    func signOut() async
}

public protocol AppleMusicImportProtocol: Sendable {
    func requestAuthorization() async -> Bool
    func fetchUserPlaylists() async throws -> [SyncedPlaylist]
}

public protocol LastFMScrobblerProtocol: Sendable {
    func authenticate(username: String, password: String) async throws -> String
    func updateNowPlaying(_ track: PlayableTrack) async
    func scrobble(_ track: PlayableTrack, startedAt: Date) async
}

public protocol DiscordPresenceProtocol: Sendable {
    func connect(token: String) async throws
    func disconnect() async
    func updatePresence(track: PlayableTrack?, isPlaying: Bool, positionMs: Int64) async
}

public protocol JamSessionProtocol: Sendable {
    func createRoom(displayName: String) async throws -> String
    func joinRoom(code: String, displayName: String) async throws
    func leaveRoom() async
    func broadcastState(track: PlayableTrack?, positionMs: Int64, isPlaying: Bool) async
}


public enum LyricsSyncType: String, Codable, Sendable, Equatable {
    case wordSynced
    case lineSynced
    case plain
}

public struct LyricSyllable: Codable, Sendable, Equatable {
    public let text: String
    public let startMs: Int64
    public let endMs: Int64
    public let isBackground: Bool
    public let appendToPrevious: Bool

    public init(
        text: String,
        startMs: Int64,
        endMs: Int64,
        isBackground: Bool = false,
        appendToPrevious: Bool = false
    ) {
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.isBackground = isBackground
        self.appendToPrevious = appendToPrevious
    }
}

public struct LyricLine: Identifiable, Codable, Sendable, Equatable {
    public var id: Int64 { startMs }
    public let startMs: Int64
    public let endMs: Int64?
    public let text: String
    public let romanizedText: String?
    public let translatedText: String?
    public let syllables: [LyricSyllable]

    public init(
        startMs: Int64,
        endMs: Int64? = nil,
        text: String,
        romanizedText: String? = nil,
        translatedText: String? = nil,
        syllables: [LyricSyllable] = []
    ) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.romanizedText = romanizedText
        self.translatedText = translatedText
        self.syllables = syllables
    }
}

public struct LyricsResult: Codable, Sendable, Equatable {
    public let trackKey: String
    public let providerName: String
    public let syncType: LyricsSyncType
    public let lines: [LyricLine]
    public let rawLrc: String?
    public let languageCode: String?

    public init(
        trackKey: String,
        providerName: String,
        syncType: LyricsSyncType,
        lines: [LyricLine],
        rawLrc: String? = nil,
        languageCode: String? = nil
    ) {
        self.trackKey = trackKey
        self.providerName = providerName
        self.syncType = syncType
        self.lines = lines
        self.rawLrc = rawLrc
        self.languageCode = languageCode
    }
}

@MainActor
@Observable
public final class LyricsState {
    public var current: LyricsResult?
    public var activeLineIndex: Int?
    public var isLoading: Bool = false
    public var showRomanization: Bool = false
    public var translationLanguage: String?

    public init() {}
}

public protocol LyricsServiceProtocol: Sendable {
    func fetchLyrics(for track: PlayableTrack, preferredLanguage: String?) async -> LyricsResult?
    func parseLRC(_ lrc: String, trackKey: String, providerName: String) -> LyricsResult
    func romanize(_ lines: [LyricLine]) -> [LyricLine]
    func translate(_ lines: [LyricLine], to languageCode: String) async -> [LyricLine]
}


public enum CanvasSource: String, Codable, Sendable, Equatable {
    case spotify
    case appleMusic
}

public struct CanvasArtwork: Codable, Sendable, Equatable {
    public let videoURL: URL
    public let fallbackURL: URL?
    public let keyframeURL: URL?
    public let tallURL: URL?
    public let wideURL: URL?
    public let source: CanvasSource
    public let localSquareVideoURL: URL?
    public let localTallVideoURL: URL?
    public let previewImageURL: URL?

    public init(
        videoURL: URL,
        fallbackURL: URL? = nil,
        keyframeURL: URL? = nil,
        tallURL: URL? = nil,
        wideURL: URL? = nil,
        source: CanvasSource,
        localSquareVideoURL: URL? = nil,
        localTallVideoURL: URL? = nil,
        previewImageURL: URL? = nil
    ) {
        self.videoURL = videoURL
        self.fallbackURL = fallbackURL
        self.keyframeURL = keyframeURL
        self.tallURL = tallURL
        self.wideURL = wideURL
        self.source = source
        self.localSquareVideoURL = localSquareVideoURL
        self.localTallVideoURL = localTallVideoURL
        self.previewImageURL = previewImageURL
    }
}

public struct CanvasMediaBundle: Sendable, Equatable {
    public let squareVideoURL: URL?
    public let tallVideoURL: URL?
    public let squarePreviewURL: URL?
    public let tallPreviewURL: URL?

    public init(
        squareVideoURL: URL? = nil,
        tallVideoURL: URL? = nil,
        squarePreviewURL: URL? = nil,
        tallPreviewURL: URL? = nil
    ) {
        self.squareVideoURL = squareVideoURL
        self.tallVideoURL = tallVideoURL
        self.squarePreviewURL = squarePreviewURL
        self.tallPreviewURL = tallPreviewURL
    }

    public var isEmpty: Bool {
        squareVideoURL == nil && tallVideoURL == nil
    }
}

@MainActor
@Observable
public final class CanvasState {
    public var current: CanvasArtwork?
    public var localKeyframePath: String?
    public var isEnabled: Bool = true {
        didSet { AppGroupSync.shared.defaults.set(isEnabled, forKey: "canvas.enabled.v1") }
    }
    public var isMutedLoopReady: Bool = false

    public init() {
        if let saved = AppGroupSync.shared.defaults.object(forKey: "canvas.enabled.v1") as? Bool {
            isEnabled = saved
        }
    }
}

public protocol CanvasMediaManagerProtocol: Sendable {
    func resolveCanvas(for track: PlayableTrack) async -> CanvasArtwork?
    func cacheKeyframe(from canvas: CanvasArtwork, for trackId: String) async -> URL?
    func clearCache() async
}


public struct BrowseSection: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let items: [PlayableTrack]

    public init(id: String, title: String, items: [PlayableTrack]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct LocalAudioTag: Codable, Sendable, Equatable {
    public var title: String
    public var artist: String
    public var album: String?
    public var albumArtist: String?
    public var genre: String?
    public var year: Int?
    public var trackNumber: Int?
    public var lyrics: String?
    public var coverArtData: Data?
    public var coverArtMimeType: String?
    public var bitDepth: Int?
    public var sampleRateHz: Double?

    public init(
        title: String = "",
        artist: String = "",
        album: String? = nil,
        albumArtist: String? = nil,
        genre: String? = nil,
        year: Int? = nil,
        trackNumber: Int? = nil,
        lyrics: String? = nil,
        coverArtData: Data? = nil,
        coverArtMimeType: String? = nil,
        bitDepth: Int? = nil,
        sampleRateHz: Double? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.year = year
        self.trackNumber = trackNumber
        self.lyrics = lyrics
        self.coverArtData = coverArtData
        self.coverArtMimeType = coverArtMimeType
        self.bitDepth = bitDepth
        self.sampleRateHz = sampleRateHz
    }
}

public protocol InnerTubeServiceProtocol: Sendable {
    func search(query: String) async throws -> [PlayableTrack]
    func searchArtists(query: String) async throws -> [ArtistSummary]
    func fetchArtistDetail(browseId: String) async throws -> ArtistDetail
    func fetchArtistDetail(name: String) async throws -> ArtistDetail
    func fetchReleaseTracks(browseId: String) async throws -> [PlayableTrack]
    func fetchQuickPicks() async throws -> [BrowseSection]
    func fetchMoodRadios() async throws -> [BrowseSection]
    func resolveStream(videoId: String) async throws -> ResolvedAudioStream
}

public protocol AudioTagEditorProtocol: Sendable {
    func readTags(from fileURL: URL) throws -> LocalAudioTag
    func writeTags(_ tags: LocalAudioTag, to fileURL: URL) throws
}
