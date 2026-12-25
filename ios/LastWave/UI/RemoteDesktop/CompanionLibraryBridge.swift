import Foundation

/// Converts between the phone's library model (`LastWaveAppModel`) and the compact portable
/// snapshot exchanged with LastWave Desktop's `/v1/library` endpoint.
@MainActor
enum CompanionLibraryBridge {
    private static let desktopPlaylistPrefix = "desktop:"
    private static let playlistIDDefaultsPrefix = "remoteDesktop.playlistId."
    private static let artworkPrefix = "https://i.ytimg.com/vi/"
    private static let artworkSuffix = "/hqdefault.jpg"

    // MARK: Export (phone → desktop)

    /// Favorites become `likes`; synced playlists become desktop playlists with stable UUIDs.
    /// Listening history is not exported (the phone cache has no original play timestamp).
    static func exportSnapshot(from appModel: LastWaveAppModel) -> CompanionLibrarySnapshot {
        let defaults = UserDefaults.standard
        var usedPlaylistIDs = Set<String>()

        var likes: [CompanionLibraryTrack] = []
        var seenLikeVideoIDs = Set<String>()
        for track in appModel.favorites {
            guard let wire = wireTrack(from: track), seenLikeVideoIDs.insert(wire.videoId).inserted else { continue }
            likes.append(wire)
        }

        var playlists: [CompanionLibraryPlaylist] = []
        for playlist in appModel.syncedPlaylists {
            let title = playlist.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.utf8.count <= 4096 else { continue }
            guard let portableID = portablePlaylistID(
                for: playlist.id,
                defaults: defaults,
                used: &usedPlaylistIDs
            ) else { continue }

            var tracks: [CompanionLibraryTrack] = []
            var seenVideoIDs = Set<String>()
            for track in playlist.tracks {
                guard let wire = wireTrack(from: track), seenVideoIDs.insert(wire.videoId).inserted else { continue }
                tracks.append(wire)
            }
            playlists.append(CompanionLibraryPlaylist(id: portableID, title: title, tracks: tracks))
        }

        return CompanionLibrarySnapshot(playlists: playlists, likes: likes, history: [])
    }

    // MARK: Merge (desktop → phone)

    /// Merges the desktop's likes into the SwiftData cache as favorites and adds/replaces the
    /// desktop's playlists in `syncedPlaylists` under `desktop:<uuid>` identifiers.
    static func merge(_ remote: CompanionLibrarySnapshot, into appModel: LastWaveAppModel) async {
        let likedTracks = deduplicatedPlayableTracks(remote.likes)

        if let cache = appModel.cache {
            for track in likedTracks {
                try? await cache.upsertTrack(track, isFavorite: true)
            }
            await appModel.refreshLibrary()
        } else {
            for track in likedTracks {
                if let index = appModel.favorites.firstIndex(where: { $0.id == track.id }) {
                    appModel.favorites[index] = track
                } else {
                    appModel.favorites.append(track)
                }
            }
        }

        for remotePlaylist in remote.playlists {
            guard let canonicalID = canonicalUUID(remotePlaylist.id) else { continue }
            let title = remotePlaylist.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            let tracks = deduplicatedPlayableTracks(remotePlaylist.tracks)
            let playlist = SyncedPlaylist(
                id: desktopPlaylistPrefix + canonicalID,
                provider: .lastFm,
                title: title,
                description: "Synced from LastWave Desktop",
                artworkUrl: tracks.first.flatMap { $0.artworkUrl }.flatMap { URL(string: $0) },
                trackCount: tracks.count,
                tracks: tracks
            )
            if let cache = appModel.cache {
                try? await cache.savePlaylist(playlist)
            }
            if let index = appModel.syncedPlaylists.firstIndex(where: { $0.id == playlist.id }) {
                appModel.syncedPlaylists[index] = playlist
            } else {
                appModel.syncedPlaylists.append(playlist)
            }
        }
    }

    // MARK: Helpers

    private static func wireTrack(from track: PlayableTrack) -> CompanionLibraryTrack? {
        guard let videoID = track.videoId, isValidVideoID(videoID) else { return nil }
        let name = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let seconds = max(0, track.durationMs ?? 0) / 1000
        return CompanionLibraryTrack(
            videoId: videoID,
            name: name,
            artist: track.artist,
            album: track.album ?? "",
            durationSeconds: seconds
        )
    }

    private static func deduplicatedPlayableTracks(_ wireTracks: [CompanionLibraryTrack]) -> [PlayableTrack] {
        var seen = Set<String>()
        var tracks: [PlayableTrack] = []
        for wire in wireTracks {
            guard isValidVideoID(wire.videoId) else { continue }
            let title = wire.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, seen.insert(wire.videoId).inserted else { continue }
            let album = wire.album.isEmpty ? nil : wire.album
            let artworkUrl = artworkPrefix + wire.videoId + artworkSuffix
            let durationMs = min(max(wire.durationSeconds, 0), Int64.max / 1000) * 1000
            tracks.append(
                PlayableTrack(
                    title: title,
                    artist: wire.artist,
                    album: album,
                    artworkUrl: artworkUrl,
                    videoId: wire.videoId,
                    durationMs: durationMs
                )
            )
        }
        return tracks
    }

    /// Deterministic desktop playlist UUID for a local playlist id, persisted in UserDefaults.
    /// Playlists that already came from the desktop keep their embedded UUID.
    private static func portablePlaylistID(
        for localID: String,
        defaults: UserDefaults,
        used: inout Set<String>
    ) -> String? {
        if localID.hasPrefix(desktopPlaylistPrefix) {
            let embedded = String(localID.dropFirst(desktopPlaylistPrefix.count))
            guard let canonical = canonicalUUID(embedded), used.insert(canonical).inserted else { return nil }
            return canonical
        }

        let key = playlistIDDefaultsPrefix + localID
        if let stored = defaults.string(forKey: key),
           let canonical = canonicalUUID(stored),
           used.insert(canonical).inserted {
            return canonical
        }

        var candidate = UUID().uuidString.lowercased()
        while used.contains(candidate) {
            candidate = UUID().uuidString.lowercased()
        }
        used.insert(candidate)
        defaults.set(candidate, forKey: key)
        return candidate
    }

    private static func canonicalUUID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 36,
              let uuid = UUID(uuidString: trimmed),
              uuid.uuidString.lowercased() == trimmed.lowercased() else {
            return nil
        }
        return uuid.uuidString.lowercased()
    }

    private static func isValidVideoID(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard bytes.count == 11 else { return false }
        return bytes.allSatisfy { byte in
            (byte >= 48 && byte <= 57)
                || (byte >= 65 && byte <= 90)
                || (byte >= 97 && byte <= 122)
                || byte == 45
                || byte == 95
        }
    }
}
