import Foundation
import SwiftData

@Model
public final class CachedTrackEntity {
    @Attribute(.unique) public var trackId: String
    public var title: String
    public var artist: String
    public var album: String?
    public var artworkUrl: String?
    public var videoId: String?
    public var internalTrackId: String?
    public var playbackUrl: String?
    public var playbackMimeType: String?
    public var durationMs: Int64?
    public var mediaTypeRaw: String
    public var showId: String?
    public var trackNumber: Int?
    public var isExplicit: Bool
    public var isFavorite: Bool
    public var localFilePath: String?
    public var qualityTierRaw: Int
    public var lastPlayedAt: Date?
    public var playCount: Int
    public var cachedAt: Date

    public init(
        trackId: String,
        title: String,
        artist: String,
        album: String? = nil,
        artworkUrl: String? = nil,
        videoId: String? = nil,
        internalTrackId: String? = nil,
        playbackUrl: String? = nil,
        playbackMimeType: String? = nil,
        durationMs: Int64? = nil,
        mediaTypeRaw: String = MediaType.song.rawValue,
        showId: String? = nil,
        trackNumber: Int? = nil,
        isExplicit: Bool = false,
        isFavorite: Bool = false,
        localFilePath: String? = nil,
        qualityTierRaw: Int = AudioQualityTier.youtube.rawValue,
        lastPlayedAt: Date? = nil,
        playCount: Int = 0,
        cachedAt: Date = Date()
    ) {
        self.trackId = trackId
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.videoId = videoId
        self.internalTrackId = internalTrackId
        self.playbackUrl = playbackUrl
        self.playbackMimeType = playbackMimeType
        self.durationMs = durationMs
        self.mediaTypeRaw = mediaTypeRaw
        self.showId = showId
        self.trackNumber = trackNumber
        self.isExplicit = isExplicit
        self.isFavorite = isFavorite
        self.localFilePath = localFilePath
        self.qualityTierRaw = qualityTierRaw
        self.lastPlayedAt = lastPlayedAt
        self.playCount = playCount
        self.cachedAt = cachedAt
    }

    public func toPlayableTrack() -> PlayableTrack {
        PlayableTrack(
            title: title,
            artist: artist,
            album: album,
            artworkUrl: artworkUrl,
            videoId: videoId,
            internalTrackId: internalTrackId,
            playbackUrl: localFilePath.map { URL(fileURLWithPath: $0).absoluteString } ?? playbackUrl,
            playbackMimeType: playbackMimeType,
            durationMs: durationMs,
            mediaType: MediaType(rawValue: mediaTypeRaw) ?? .song,
            showId: showId,
            trackNumber: trackNumber,
            isExplicit: isExplicit
        )
    }
}

@Model
public final class CachedPlaylistEntity {
    @Attribute(.unique) public var playlistId: String
    public var providerRaw: String
    public var title: String
    public var playlistDescription: String?
    public var artworkUrl: String?
    public var trackIdsJSON: Data
    public var updatedAt: Date

    public init(
        playlistId: String,
        providerRaw: String,
        title: String,
        playlistDescription: String? = nil,
        artworkUrl: String? = nil,
        trackIdsJSON: Data = Data("[]".utf8),
        updatedAt: Date = Date()
    ) {
        self.playlistId = playlistId
        self.providerRaw = providerRaw
        self.title = title
        self.playlistDescription = playlistDescription
        self.artworkUrl = artworkUrl
        self.trackIdsJSON = trackIdsJSON
        self.updatedAt = updatedAt
    }
}

@Model
public final class CachedLyricsEntity {
    @Attribute(.unique) public var trackKey: String
    public var payloadJSON: Data
    public var cachedAt: Date

    public init(trackKey: String, payloadJSON: Data, cachedAt: Date = Date()) {
        self.trackKey = trackKey
        self.payloadJSON = payloadJSON
        self.cachedAt = cachedAt
    }
}

@Model
public final class CachedPlaybackSessionEntity {
    @Attribute(.unique) public var key: String
    public var queueJSON: Data
    public var currentIndex: Int
    public var positionMs: Int64
    public var shuffleEnabled: Bool
    public var repeatModeRaw: String
    public var sourceLabel: String
    public var updatedAt: Date

    public init(
        key: String = "active",
        queueJSON: Data = Data("[]".utf8),
        currentIndex: Int = -1,
        positionMs: Int64 = 0,
        shuffleEnabled: Bool = false,
        repeatModeRaw: String = RepeatMode.off.rawValue,
        sourceLabel: String = "LastWave",
        updatedAt: Date = Date()
    ) {
        self.key = key
        self.queueJSON = queueJSON
        self.currentIndex = currentIndex
        self.positionMs = positionMs
        self.shuffleEnabled = shuffleEnabled
        self.repeatModeRaw = repeatModeRaw
        self.sourceLabel = sourceLabel
        self.updatedAt = updatedAt
    }
}

public struct PersistedSessionSnapshot: Sendable {
    public let queue: [PlayableTrack]
    public let currentIndex: Int
    public let positionMs: Int64
    public let shuffleEnabled: Bool
    public let repeatMode: RepeatMode
    public let sourceLabel: String
}

@ModelActor
public actor OfflineCacheStore {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            CachedTrackEntity.self,
            CachedPlaylistEntity.self,
            CachedLyricsEntity.self,
            CachedPlaybackSessionEntity.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [config])
    }

    public func upsertTrack(_ track: PlayableTrack, isFavorite: Bool? = nil, markPlayed: Bool = false) throws {
        let trackId = track.id
        var descriptor = FetchDescriptor<CachedTrackEntity>(predicate: #Predicate { $0.trackId == trackId })
        descriptor.fetchLimit = 1

        if let existing = try modelContext.fetch(descriptor).first {
            existing.title = track.title
            existing.artist = track.artist
            existing.album = track.album ?? existing.album
            existing.artworkUrl = track.artworkUrl ?? existing.artworkUrl
            existing.videoId = track.videoId ?? existing.videoId
            existing.durationMs = track.durationMs ?? existing.durationMs
            existing.isExplicit = track.isExplicit
            if let isFavorite { existing.isFavorite = isFavorite }
            if markPlayed {
                existing.lastPlayedAt = Date()
                existing.playCount += 1
            }
            existing.cachedAt = Date()
        } else {
            let entity = CachedTrackEntity(
                trackId: trackId,
                title: track.title,
                artist: track.artist,
                album: track.album,
                artworkUrl: track.artworkUrl,
                videoId: track.videoId,
                internalTrackId: track.internalTrackId,
                playbackUrl: track.playbackUrl,
                playbackMimeType: track.playbackMimeType,
                durationMs: track.durationMs,
                mediaTypeRaw: track.mediaType.rawValue,
                showId: track.showId,
                trackNumber: track.trackNumber,
                isExplicit: track.isExplicit,
                isFavorite: isFavorite ?? false,
                lastPlayedAt: markPlayed ? Date() : nil,
                playCount: markPlayed ? 1 : 0
            )
            modelContext.insert(entity)
        }
        try modelContext.save()
    }

    public func setLocalDownload(track: PlayableTrack, fileURL: URL, qualityTier: AudioQualityTier) throws {
        let trackId = track.id
        var descriptor = FetchDescriptor<CachedTrackEntity>(predicate: #Predicate { $0.trackId == trackId })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            existing.localFilePath = fileURL.path
            existing.qualityTierRaw = qualityTier.rawValue
        } else {
            let entity = CachedTrackEntity(
                trackId: trackId,
                title: track.title,
                artist: track.artist,
                album: track.album,
                artworkUrl: track.artworkUrl,
                videoId: track.videoId,
                internalTrackId: track.internalTrackId,
                playbackUrl: track.playbackUrl,
                playbackMimeType: track.playbackMimeType,
                durationMs: track.durationMs,
                mediaTypeRaw: track.mediaType.rawValue,
                showId: track.showId,
                trackNumber: track.trackNumber,
                isExplicit: track.isExplicit,
                localFilePath: fileURL.path,
                qualityTierRaw: qualityTier.rawValue
            )
            modelContext.insert(entity)
        }
        try modelContext.save()
    }

    public func localFileURL(for trackId: String) throws -> URL? {
        var descriptor = FetchDescriptor<CachedTrackEntity>(predicate: #Predicate { $0.trackId == trackId })
        descriptor.fetchLimit = 1
        guard let path = try modelContext.fetch(descriptor).first?.localFilePath,
              FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        return URL(fileURLWithPath: path)
    }

    public func isFavorite(trackId: String) throws -> Bool {
        var descriptor = FetchDescriptor<CachedTrackEntity>(predicate: #Predicate { $0.trackId == trackId })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first?.isFavorite ?? false
    }

    public func fetchFavorites() throws -> [PlayableTrack] {
        let descriptor = FetchDescriptor<CachedTrackEntity>(
            predicate: #Predicate { $0.isFavorite == true },
            sortBy: [SortDescriptor(\.cachedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor).map { $0.toPlayableTrack() }
    }

    public func fetchDownloads() throws -> [PlayableTrack] {
        let descriptor = FetchDescriptor<CachedTrackEntity>(
            predicate: #Predicate { $0.localFilePath != nil },
            sortBy: [SortDescriptor(\.cachedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor).compactMap { entity in
            guard let path = entity.localFilePath, FileManager.default.fileExists(atPath: path) else {
                return nil
            }
            return entity.toPlayableTrack()
        }
    }

    public func fetchHistory(limit: Int = 100) throws -> [PlayableTrack] {
        var descriptor = FetchDescriptor<CachedTrackEntity>(
            predicate: #Predicate { $0.lastPlayedAt != nil },
            sortBy: [SortDescriptor(\.lastPlayedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).map { $0.toPlayableTrack() }
    }

    public func clearHistory() throws {
        let descriptor = FetchDescriptor<CachedTrackEntity>(
            predicate: #Predicate { $0.lastPlayedAt != nil }
        )
        let tracks = try modelContext.fetch(descriptor)
        for track in tracks {
            track.lastPlayedAt = nil
        }
        try modelContext.save()
    }

    public func removeHistoryEntry(trackId: String) throws {
        var descriptor = FetchDescriptor<CachedTrackEntity>(predicate: #Predicate { $0.trackId == trackId })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            existing.lastPlayedAt = nil
            try modelContext.save()
        }
    }

    public func removeLocalDownload(trackId: String) throws {
        var descriptor = FetchDescriptor<CachedTrackEntity>(predicate: #Predicate { $0.trackId == trackId })
        descriptor.fetchLimit = 1
        guard let existing = try modelContext.fetch(descriptor).first else { return }
        if let path = existing.localFilePath {
            try? FileManager.default.removeItem(atPath: path)
        }
        existing.localFilePath = nil
        try modelContext.save()
    }

    public func downloadStorageBytes() -> Int64 {
        let dir = downloadDirectoryURL()
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    public func evictOldestCachedTracks(maxBytes: Int64) throws -> Int64 {
        let cap = max(0, maxBytes)
        var used = downloadStorageBytes()
        guard used > cap else { return used }
        let descriptor = FetchDescriptor<CachedTrackEntity>(
            predicate: #Predicate { $0.localFilePath != nil && $0.isFavorite == false }
        )
        let candidates = try modelContext.fetch(descriptor).sorted { lhs, rhs in
            let lDate = lhs.lastPlayedAt ?? lhs.cachedAt
            let rDate = rhs.lastPlayedAt ?? rhs.cachedAt
            return lDate < rDate
        }
        let fm = FileManager.default
        var changed = false
        for entity in candidates {
            guard used > cap else { break }
            if let path = entity.localFilePath {
                if let attrs = try? fm.attributesOfItem(atPath: path),
                   let size = attrs[.size] as? NSNumber {
                    used = max(0, used - size.int64Value)
                }
                try? fm.removeItem(atPath: path)
                entity.localFilePath = nil
                changed = true
            }
        }
        if changed {
            try modelContext.save()
        }
        return downloadStorageBytes()
    }

    public func upsertTracks(_ tracks: [PlayableTrack], isFavorite: Bool? = nil) throws {
        guard !tracks.isEmpty else { return }
        let existingEntities = try modelContext.fetch(FetchDescriptor<CachedTrackEntity>())
        var lookup: [String: CachedTrackEntity] = [:]
        lookup.reserveCapacity(existingEntities.count + tracks.count)
        for entity in existingEntities {
            lookup[entity.trackId] = entity
        }
        let now = Date()
        for track in tracks {
            let trackId = track.id
            if let existing = lookup[trackId] {
                existing.title = track.title
                existing.artist = track.artist
                existing.album = track.album ?? existing.album
                existing.artworkUrl = track.artworkUrl ?? existing.artworkUrl
                existing.videoId = track.videoId ?? existing.videoId
                existing.internalTrackId = track.internalTrackId ?? existing.internalTrackId
                existing.durationMs = track.durationMs ?? existing.durationMs
                existing.playbackUrl = track.playbackUrl ?? existing.playbackUrl
                existing.playbackMimeType = track.playbackMimeType ?? existing.playbackMimeType
                existing.isExplicit = track.isExplicit
                if let isFavorite { existing.isFavorite = isFavorite }
                existing.cachedAt = now
            } else {
                let entity = CachedTrackEntity(
                    trackId: trackId,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    artworkUrl: track.artworkUrl,
                    videoId: track.videoId,
                    internalTrackId: track.internalTrackId,
                    playbackUrl: track.playbackUrl,
                    playbackMimeType: track.playbackMimeType,
                    durationMs: track.durationMs,
                    mediaTypeRaw: track.mediaType.rawValue,
                    showId: track.showId,
                    trackNumber: track.trackNumber,
                    isExplicit: track.isExplicit,
                    isFavorite: isFavorite ?? false,
                    lastPlayedAt: nil,
                    playCount: 0
                )
                modelContext.insert(entity)
                lookup[trackId] = entity
            }
        }
        try modelContext.save()
    }

    public func savePlaylist(_ playlist: SyncedPlaylist) throws {
        try upsertTracks(playlist.tracks)
        let idsJSON = try JSONEncoder().encode(playlist.tracks.map(\.id))
        let pid = playlist.id
        var descriptor = FetchDescriptor<CachedPlaylistEntity>(predicate: #Predicate { $0.playlistId == pid })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            existing.title = playlist.title
            existing.playlistDescription = playlist.description
            existing.artworkUrl = playlist.artworkUrl?.absoluteString
            existing.trackIdsJSON = idsJSON
            existing.updatedAt = Date()
        } else {
            let entity = CachedPlaylistEntity(
                playlistId: pid,
                providerRaw: playlist.provider.rawValue,
                title: playlist.title,
                playlistDescription: playlist.description,
                artworkUrl: playlist.artworkUrl?.absoluteString,
                trackIdsJSON: idsJSON
            )
            modelContext.insert(entity)
        }
        try modelContext.save()
    }

    public func fetchPlaylists() throws -> [SyncedPlaylist] {
        let playlistEntities = try modelContext.fetch(
            FetchDescriptor<CachedPlaylistEntity>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        )
        guard !playlistEntities.isEmpty else { return [] }
        let trackEntities = try modelContext.fetch(FetchDescriptor<CachedTrackEntity>())
        var trackLookup: [String: PlayableTrack] = [:]
        trackLookup.reserveCapacity(trackEntities.count)
        for entity in trackEntities {
            trackLookup[entity.trackId] = entity.toPlayableTrack()
        }
        return playlistEntities.map { entity in
            let ids = (try? JSONDecoder().decode([String].self, from: entity.trackIdsJSON)) ?? []
            let tracks = ids.compactMap { trackLookup[$0] }
            return SyncedPlaylist(
                id: entity.playlistId,
                provider: AuthProvider(rawValue: entity.providerRaw) ?? .spotify,
                title: entity.title,
                description: entity.playlistDescription,
                artworkUrl: entity.artworkUrl.flatMap { URL(string: $0) },
                trackCount: tracks.count,
                tracks: tracks
            )
        }
    }

    public func deletePlaylist(id: String) throws {
        try deletePlaylists(ids: [id])
    }

    public func deletePlaylists(ids: [String]) throws {
        guard !ids.isEmpty else { return }
        for id in ids {
            let pid = id
            let descriptor = FetchDescriptor<CachedPlaylistEntity>(predicate: #Predicate { $0.playlistId == pid })
            if let existing = try modelContext.fetch(descriptor).first {
                modelContext.delete(existing)
            }
        }
        try modelContext.save()
    }

    public func cacheLyrics(_ lyrics: LyricsResult) throws {
        let data = try JSONEncoder().encode(lyrics)
        let key = lyrics.trackKey
        var descriptor = FetchDescriptor<CachedLyricsEntity>(predicate: #Predicate { $0.trackKey == key })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            existing.payloadJSON = data
            existing.cachedAt = Date()
        } else {
            modelContext.insert(CachedLyricsEntity(trackKey: key, payloadJSON: data))
        }
        try modelContext.save()
    }

    public func loadLyrics(trackKey: String) throws -> LyricsResult? {
        var descriptor = FetchDescriptor<CachedLyricsEntity>(predicate: #Predicate { $0.trackKey == trackKey })
        descriptor.fetchLimit = 1
        guard let data = try modelContext.fetch(descriptor).first?.payloadJSON else { return nil }
        return try JSONDecoder().decode(LyricsResult.self, from: data)
    }

    public func saveSession(_ snapshot: PersistedSessionSnapshot) throws {
        let trimmedQueue = Array(snapshot.queue.prefix(200))
        let queueData = try JSONEncoder().encode(trimmedQueue)
        let key = "active"
        var descriptor = FetchDescriptor<CachedPlaybackSessionEntity>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            existing.queueJSON = queueData
            existing.currentIndex = snapshot.currentIndex
            existing.positionMs = snapshot.positionMs
            existing.shuffleEnabled = snapshot.shuffleEnabled
            existing.repeatModeRaw = snapshot.repeatMode.rawValue
            existing.sourceLabel = snapshot.sourceLabel
            existing.updatedAt = Date()
        } else {
            modelContext.insert(CachedPlaybackSessionEntity(
                key: key,
                queueJSON: queueData,
                currentIndex: snapshot.currentIndex,
                positionMs: snapshot.positionMs,
                shuffleEnabled: snapshot.shuffleEnabled,
                repeatModeRaw: snapshot.repeatMode.rawValue,
                sourceLabel: snapshot.sourceLabel
            ))
        }
        try modelContext.save()
    }

    public func clearSession() throws {
        let key = "active"
        var descriptor = FetchDescriptor<CachedPlaybackSessionEntity>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            modelContext.delete(existing)
            try modelContext.save()
        }
    }

    public func loadSession() throws -> PersistedSessionSnapshot? {
        let key = "active"
        var descriptor = FetchDescriptor<CachedPlaybackSessionEntity>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        guard let entity = try modelContext.fetch(descriptor).first else { return nil }
        let queue = (try? JSONDecoder().decode([PlayableTrack].self, from: entity.queueJSON)) ?? []
        return PersistedSessionSnapshot(
            queue: queue,
            currentIndex: entity.currentIndex,
            positionMs: entity.positionMs,
            shuffleEnabled: entity.shuffleEnabled,
            repeatMode: RepeatMode(rawValue: entity.repeatModeRaw) ?? .off,
            sourceLabel: entity.sourceLabel
        )
    }

    public func downloadDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("LastWaveDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
