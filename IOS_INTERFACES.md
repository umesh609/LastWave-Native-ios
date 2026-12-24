# IOS_INTERFACES.md — LastWave iOS 18+ Pure Swift 6 Contract

Shared contract between **Core/Audio** (`ios/LastWave/Core/`, `ios/LastWave/Audio/`) and **UI/Widgets** (`ios/LastWave/UI/`, `ios/LastWaveWidgets/`). Target: iOS 18.0+, Swift 6.0, `SWIFT_STRICT_CONCURRENCY: complete`, App Group `group.com.lastwave.ios`.

## 1. Core Models (`Sendable`, `Codable`, `Equatable`)

```swift
public enum MediaType: String, Codable, Sendable { case song, podcastEpisode }
public enum RepeatMode: String, Codable, Sendable, CaseIterable { case off, all, one }
public enum AudioQualityTier: Int, Codable, Sendable, CaseIterable {
    case youtube = -1, dataSaver = 4, mp3_320 = 5, cdLossless = 6, hiRes96 = 7, maxHiRes192 = 27, dolbyAtmos = 28
}
public struct PlayableTrack: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String { internalTrackId ?? videoId ?? playbackUrl ?? "\(title)|\(artist)" }
    public let title: String; public let artist: String; public let album: String?
    public let artworkUrl: String?; public let videoId: String?; public let internalTrackId: String?
    public let playbackUrl: String?; public let playbackMimeType: String?; public let durationMs: Int64?
    public let mediaType: MediaType; public let showId: String?; public let trackNumber: Int?; public let isExplicit: Bool
}
public struct ResolvedAudioStream: Codable, Sendable, Equatable {
    public let url: URL; public let mimeType: String; public let codec: String?
    public let bitrateKbps: Int?; public let bitDepth: Int?; public let sampleRateHz: Double?
    public let qualityTier: AudioQualityTier; public let headers: [String: String]; public let sourceName: String
    public let isLossless: Bool; public let isDolbyAtmos: Bool; public let loudnessDb: Double?
    public let expiresAt: Date?; public let isChunkedRangeRequired: Bool
}
public struct TrackAudioSpecs: Codable, Sendable, Equatable {
    public let codec: String?; public let bitrateKbps: Int?; public let bitDepth: Int?
    public let sampleRateHz: Double?; public let outputSampleRateHz: Double
    public let isLossless: Bool; public let isHiRes: Bool; public let isDolbyAtmos: Bool
    public let signalPath: String; public let sourceName: String
}
```

## 2. Playback & Queue (`@MainActor @Observable`)

```swift
public struct AutomixTelemetry: Sendable, Equatable {
    public let isBlending: Bool; public let progress: Double
    public let outgoingBpm: Double?; public let incomingBpm: Double?
    public let outgoingKey: String?; public let incomingKey: String?; public let phaseLabel: String
}
public struct QueueState: Sendable, Equatable {
    public var items: [PlayableTrack]; public var currentIndex: Int; public var shuffleOrder: [Int]
    public var shuffleEnabled: Bool; public var repeatMode: RepeatMode; public var sourceLabel: String; public var isEndlessRadio: Bool
    public var currentTrack: PlayableTrack?
}
@MainActor @Observable public final class PlaybackState {
    public var currentTrack: PlayableTrack?; public var isPlaying: Bool; public var isBuffering: Bool
    public var positionMs: Int64; public var bufferedPositionMs: Int64; public var durationMs: Int64
    public var playbackRate: Float; public var pitchSemitones: Float; public var volume: Float
    public var queue: QueueState; public var audioSpecs: TrackAudioSpecs?
    public var playingQualityTier: AudioQualityTier?; public var isQualityUpgradePending: Bool
    public var sleepTimerRemainingSeconds: Int?; public var isCrossfading: Bool
    public var automixTelemetry: AutomixTelemetry; public var errorMessage: String?
    public var isFavorite: Bool; public var isJamActive: Bool; public var outputRouteName: String
}
@MainActor public protocol PlaybackControllerProtocol: AnyObject {
    var state: PlaybackState { get }
    func play(tracks: [PlayableTrack], startIndex: Int, sourceLabel: String) async
    func enqueueNext(_ track: PlayableTrack); func enqueueEnd(_ track: PlayableTrack)
    func removeFromQueue(at index: Int); func moveQueueItem(from source: Int, to destination: Int)
    func togglePlayPause() async; func seek(toMs positionMs: Int64) async
    func skipNext() async; func skipPrevious() async; func toggleShuffle(); func cycleRepeatMode()
    func toggleFavoriteCurrent() async; func setSleepTimer(seconds: Int?); func clearError()
}
```
Concrete coordinator: `PlaybackController` (exposes `state`, `lyricsState`, `canvasState`, `addonsState`, `authState`, `audioEngine`, `hapticsEngine`).

## 3. Audio Engine, EQ & Music Haptics (`Audio/`)

```swift
public struct EQBand: Identifiable, Codable, Sendable, Equatable {
    public let id: Int; public let frequencyHz: Float; public var gainDb: Float
    public var bandwidthOctaves: Float; public var isBypassed: Bool
}
public struct AutoEQProfile: Identifiable, Codable, Sendable, Equatable {
    public let id: String; public let name: String; public let source: String; public let preampDb: Float; public let bands: [EQBand]
}
public struct AudioEffectsSettings: Codable, Sendable, Equatable {
    public var eqEnabled: Bool; public var preampDb: Float; public var eqBands: [EQBand] // 15 ISO bands
    public var activeAutoEQName: String?; public var rate: Float; public var pitchCents: Float
    public var gaplessEnabled: Bool; public var crossfadeSeconds: Double; public var automixEnabled: Bool
    public var skipSilenceEnabled: Bool; public var skipSilenceThresholdDb: Float
    public var replayGainEnabled: Bool; public var targetLufs: Double; public var hiResDacEnabled: Bool
}
public struct AudioOutputRoute: Identifiable, Sendable, Equatable {
    public let id: String; public let name: String; public let portType: String
    public let maxSampleRateHz: Double; public let isExternalDac: Bool
}
@MainActor public protocol AudioEngineProtocol: AnyObject {
    var effects: AudioEffectsSettings { get set }
    var activeRoute: AudioOutputRoute? { get }
    var spectrumLevels: [Float] { get } // 32 normalized FFT bars
    func loadAndPlay(stream: ResolvedAudioStream, track: PlayableTrack, startPositionMs: Int64) async throws
    func prepareStandby(stream: ResolvedAudioStream, track: PlayableTrack) async throws
    func pause(); func resume(); func seek(toMs positionMs: Int64)
    func setVolume(_ volume: Float); func setRateAndPitch(rate: Float, pitchCents: Float)
    func applyEQBands(_ bands: [EQBand], preampDb: Float, enabled: Bool)
    func importAutoEQ(parametricText: String, name: String) throws -> AutoEQProfile
    func triggerCrossfade(durationSeconds: Double) async; func stop()
}
public enum MusicHapticsMode: String, Codable, Sendable, CaseIterable { case wholeSong, bassAndBeats, vocalsOnly }
public enum MusicHapticsPreset: String, Codable, Sendable, CaseIterable { case subtle, balanced, bassBoost }
public enum MusicHapticsEngineMode: String, Codable, Sendable, CaseIterable { case auto, coreHapticsDsp, iosMusicHaptics }
public struct MusicHapticsConfig: Codable, Sendable, Equatable {
    public var enabled: Bool; public var mode: MusicHapticsMode; public var preset: MusicHapticsPreset
    public var engineMode: MusicHapticsEngineMode; public var pauseInLowPowerMode: Bool
}
@MainActor @Observable public final class MusicHapticsState {
    public var config: MusicHapticsConfig; public var isHardwareSupported: Bool
    public var isActive: Bool; public var currentBassEnergy: Float; public var lastBeatTimestamp: Date?
}
@MainActor public protocol MusicHapticsEngineProtocol: AnyObject {
    var state: MusicHapticsState { get }
    func updateConfig(_ config: MusicHapticsConfig); func setEnabled(_ enabled: Bool); func toggle()
    func start(); func stop(); func processPCMBuffer(samples: UnsafePointer<Float>, frameCount: Int, sampleRate: Double)
}
```
`MusicHapticsEngine` (rebuilt from `umesh609/LastWave-Native-ios@feat/ios-port`) also provides `triggerPreviewPulse()`, `setHighRefreshEnabled(_:)`, and `activeBackendLabel` with automatic LiveContainer-safe Taptic fallback.

## 4. Addons, Auth, Sync, Lyrics, Canvas & Services

- **Addons (`Core/Addons/AddonRegistry.swift`):** `AddonKind` (`losslessAudio`, `lyrics`, `sponsorBlock`, `metadata`, `coverArt`), `AddonHealth`, `InstalledAddon`, `AddonManifest`, `SponsorBlockCategory`, `SponsorBlockSegment`, `AddonMetadataMatch`, `@Observable AddonRegistryState`, `AddonRegistryProtocol` (`installAddon`, `removeAddon`, `setAddonEnabled`, `checkHealth`, `resolveLosslessStream`, `fetchSponsorBlockSegments`, `fetchMetadataAndCoverArt`).
- **Auth (`Core/Auth/`):** `AuthProvider` (`spotify`, `youtubeMusic`, `appleMusic`, `lastFm`), `AuthAccount`, `SyncedPlaylist`, `JamParticipant`, `@Observable AuthSyncState`:
  - `SpotifyAuthProtocol` (`SpotifyAuthService`): `signInWithPKCE()`, `importBearerOrSpDcCookie(_:)` (incl. live `sp_dc` TOTP exchange + `webClientToken()`), `fetchLikedSongs()`, `fetchPlaylists()`, `signOut()`.
  - `YouTubeMusicSyncProtocol` (`YouTubeMusicSyncService`): `storeSessionCookie(_:authUser:)`, `syncLibraryAndHistory()` (`VLLM`/`FEmusic_history`/`FEmusic_liked_playlists`), `setTrackLiked(videoId:liked:)`, `pushPlaylistTracks(playlistId:tracks:)`, `signOut()`.
  - `AppleMusicImportProtocol` (`AppleMusicImporter`): `requestAuthorization()`, `fetchUserPlaylists()`.
  - `LastFMScrobblerProtocol` (`LastFMScrobbler`): `authenticate(username:password:)`, `updateNowPlaying(_:)`, `scrobble(_:startedAt:)`.
  - `DiscordPresenceProtocol` (`DiscordPresenceService`): `connect(token:)`, `disconnect()`, `updatePresence(track:isPlaying:positionMs:)`.
  - `JamSessionProtocol` (`JamSessionService`): `createRoom(displayName:)`, `joinRoom(code:displayName:)`, `leaveRoom()`, `broadcastState(track:positionMs:isPlaying:)`.
- **Lyrics (`Core/Services/LRCLIBService.swift`, `LyricsProviders.swift`):** `LyricsSyncType`, `LyricSyllable`, `LyricLine`, `LyricsResult`, `@Observable LyricsState`, `LyricsServiceProtocol` (`fetchLyrics`, `parseLRC`, `romanize`, `translate`) with waterfall across SwiftData cache, Lyric Addons, BetterLyrics (TTML/word-sync), LRCLIB, Kugou (KRC XOR+zlib), NetEase (YRC/LRC), and Genius (plain).
- **Canvas (`Audio/CanvasMediaManager.swift`):** `CanvasSource` (`spotify`, `appleMusic`), `CanvasArtwork`, `@Observable CanvasState`, `CanvasMediaManagerProtocol` (`resolveCanvas`, `cacheKeyframe`, `clearCache`), 7-day disk cache, Pathfinder v2 fallback.
- **InnerTube / Tags / Cache / Utilities (`Core/Services/`):** `BrowseSection`, `LocalAudioTag`, `InnerTubeServiceProtocol` (`VISIONOS`/`VISIONOS_1_02`/`ANDROID_VR`/`ANDROID_MUSIC`/`TVHTML5_SIMPLY_EMBEDDED_PLAYER`), `AudioTagEditorProtocol`, `@ModelActor OfflineCacheStore` (`SwiftData`), `DownloadManager` (chunked `<= 512 KB` + tag embedding), `PlaylistFileImporter` (CSV/M3U/M3U8), `BackupService`, `DiagnosticsLog`.

## 5. Device Preferences, Widget AppGroup & App Intents (`Core/Intents/`)

- `AppGroupKeys`: `suiteName = "group.com.lastwave.ios"`, `widgetSnapshot`, `canvasKeyframeFile`, `deviceLayoutProfile`, `pendingIntentCommand`.
- `AspectRatioBucket` (`compact`, `standard`, `tall`, `ultraTall`, `tablet`), `DeviceLayoutProfile`, `@Observable DevicePreferencesStore`.
- `WidgetSnapshot` (`trackId`, `title`, `artist`, `artworkUrl`, `keyframeRelativePath`, `isPlaying`, `isFavorite`, `isHapticsEnabled`, `positionMs`, `durationMs`, `qualityBadge`, `updatedAt`), `AppGroupSync`, `PendingIntentCommand`.
- **App Intents:** `PlayPauseIntent`, `NextTrackIntent`, `PreviousTrackIntent`, `ToggleFavoriteIntent`, `ToggleMusicHapticsIntent` + `PlaybackIntentBridge` & `LastWaveShortcutsProvider`.

## 6. LAN Companion Client — Remote Desktop (`UI/RemoteDesktop/`, UI layer only, no Core changes)

Ported from `Clash-Projects/LastWave-Desktop` (`src-tauri/src/companion.rs`, `companion_library.rs`) and its Android client. Compiles in the main `LastWave` target only (uses `CryptoKit`, `Security`, `AVFoundation`, `KeychainStore`).

```swift
struct CompanionEndpoint: Codable, Sendable, Equatable { let host: String; let port: Int; let fingerprint: String }
struct CompanionCredentials: Codable, Sendable, Equatable { let endpoint: CompanionEndpoint; let token: String }
struct CompanionInvite: Sendable, Equatable { let endpoint: CompanionEndpoint; let ticket: String
    static func parse(_ raw: String) -> CompanionInvite?   // LW1|<private-ipv4>:<port>|<pin>|<ticket>
}
struct CompanionTrack: Codable, Sendable, Equatable { let title, artist, album, artworkUrl: String; let durationMs: Int64 }
struct CompanionSearchTrack: Codable, Sendable, Equatable, Identifiable { let id, title, artist, album, artworkUrl: String; let durationMs: Int64 }
struct CompanionSuggestion: Codable, Sendable, Equatable, Identifiable { let text, subtitle, artist: String }
struct CompanionSnapshot: Codable, Sendable, Equatable { let session: String; let current: CompanionTrack?
    var queue: [CompanionTrack]?; let librarySyncEnabled: Bool; let queueVersion: UInt64; let currentIndex: Int
    let isPlaying, isBuffering: Bool; let positionMs, durationMs: Int64; let volume: Double }
struct CompanionLibraryTrack: Codable, Sendable, Equatable { let videoId, name, artist, album: String; let durationSeconds: Int64 }
struct CompanionLibraryPlaylist: Codable, Sendable, Equatable, Identifiable { let id, title: String; var tracks: [CompanionLibraryTrack] }
struct CompanionLibraryListen: Codable, Sendable, Equatable { let title, artist, album: String; let durationMs, playedAtMillis: Int64 }
struct CompanionLibrarySnapshot: Codable, Sendable, Equatable { var playlists, likes, history; var nextCursor: String? }
enum CompanionClientError: Error, LocalizedError, Equatable, Sendable { invalidInvite, certificateMismatch, invalidResponse, decodingFailed, httpStatus(Int), bodyTooLarge, libraryTooLarge, invalidCursor }

final class CompanionClient: Sendable {
    init(endpoint: CompanionEndpoint, token: String? = nil) throws   // 32-byte pin required
    func pair(ticket: String) async throws -> String
    func snapshot(previous: CompanionSnapshot?) async throws -> CompanionSnapshot
    func suggestions(query: String) async throws -> [CompanionSuggestion]
    func search(query: String) async throws -> [CompanionSearchTrack]
    func sendCommand(body: Data) async throws
    func syncLibrary(_ local: CompanionLibrarySnapshot) async throws -> CompanionLibrarySnapshot
    func invalidate()
}
@MainActor @Observable final class RemoteDesktopManager {
    static let shared; var actionError, connectionError: String?
    private(set) var isReady, isPairing, isOnline, isCommanding, isSearching, hasSearched, isSyncingLibrary, librarySyncComplete: Bool
    private(set) var address: String?; private(set) var snapshot: CompanionSnapshot?; private(set) var searchResults: [CompanionSearchTrack]
    var isPaired: Bool; var canControl: Bool
    func prepare() async; func monitor() async; func refreshNow() async; func pair(code: String) async; func forget()
    func togglePlayPause(); func previous(); func next(); func seek(toMs: Int64); func setVolume(_: Double)
    func selectQueueItem(at: Int); func addSearchResult(_: CompanionSearchTrack)
    func search(query: String) async; func suggestions(for: String) async -> [CompanionSuggestion]
    func syncLibrary(with: LastWaveAppModel) async
}
@MainActor enum CompanionLibraryBridge { static func exportSnapshot(from: LastWaveAppModel) -> CompanionLibrarySnapshot
    static func merge(_: CompanionLibrarySnapshot, into: LastWaveAppModel) async }
struct CompanionQRScannerView: UIViewControllerRepresentable { init(onCode: @escaping @MainActor (String) -> Void, onFailure: @escaping @MainActor (String) -> Void) }
struct RemoteDesktopView: View   // presented from SettingsView inside NavigationStack
```

Wire protocol: HTTPS port `47457`, self-signed cert CN `lastwave-companion.local`, TLS pinned to SHA-256 of leaf DER = base64url-nopad `pin` in QR (43 chars); `ticket` = base64url-nopad 32 bytes (43 chars, single use, 120 s). `POST /v1/pair {"ticket"}` → `{"token"}`; `GET /v1/state?session=&queueVersion=`; `GET /v1/suggestions?q=`; `GET /v1/search?q=`; `POST /v1/command` (204; actions `play|pause|next|previous|seek{positionMs}|volume{volume}|select{index,queueVersion,session}|add{id}`); library: `POST /v1/library?export=false` non-final batches (≤16 MB upload), final `POST /v1/library` returns first export page, then `GET /v1/library?cursor=` (≤4 MB/page, ≤32 MB total, ≤256 pages, ≤1024-char non-repeating cursor). `401` = pairing revoked; `403` = library sync disabled on desktop; `409` = stale queue/session or expired search id; `413` = too large. Credentials live in `KeychainStore(service: "com.lastwave.ios.desktop-companion")`; playlist UUID mapping in `UserDefaults` key `remoteDesktop.playlistId.<id>`; desktop-imported playlists use id `desktop:<uuid>`, `provider: .lastFm`. Info.plist keys `NSCameraUsageDescription`, `NSLocalNetworkUsageDescription`, `NSAppTransportSecurity.NSAllowsLocalNetworking` are set in `project.yml`.
