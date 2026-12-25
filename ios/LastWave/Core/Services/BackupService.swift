import Foundation

public struct LastWaveBackupPayload: Codable, Sendable {
    public let schemaVersion: Int
    public let exportedAt: Date
    public let audioEffects: AudioEffectsSettings
    public let musicHaptics: MusicHapticsConfig
    public let deviceLayout: DeviceLayoutProfile
    public let addons: [InstalledAddon]
    public let favorites: [PlayableTrack]
    public let playlists: [SyncedPlaylist]

    public init(
        schemaVersion: Int = 1,
        exportedAt: Date = Date(),
        audioEffects: AudioEffectsSettings,
        musicHaptics: MusicHapticsConfig,
        deviceLayout: DeviceLayoutProfile,
        addons: [InstalledAddon],
        favorites: [PlayableTrack],
        playlists: [SyncedPlaylist]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.audioEffects = audioEffects
        self.musicHaptics = musicHaptics
        self.deviceLayout = deviceLayout
        self.addons = addons
        self.favorites = favorites
        self.playlists = playlists
    }
}

public enum BackupService {
    public static func exportJSON(
        audioEffects: AudioEffectsSettings,
        musicHaptics: MusicHapticsConfig,
        deviceLayout: DeviceLayoutProfile,
        addons: [InstalledAddon],
        favorites: [PlayableTrack],
        playlists: [SyncedPlaylist]
    ) throws -> Data {
        let payload = LastWaveBackupPayload(
            audioEffects: audioEffects,
            musicHaptics: musicHaptics,
            deviceLayout: deviceLayout,
            addons: addons,
            favorites: favorites,
            playlists: playlists
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    public static func decodeBackup(from data: Data) throws -> LastWaveBackupPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LastWaveBackupPayload.self, from: data)
    }
}
