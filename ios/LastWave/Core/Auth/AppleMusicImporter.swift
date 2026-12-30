import Foundation
#if canImport(MusicKit)
import MusicKit
#endif

public actor AppleMusicImporter: AppleMusicImportProtocol {
    public init() {}

    public func requestAuthorization() async -> Bool {
        #if canImport(MusicKit)
        let status = await MusicAuthorization.request()
        return status == .authorized
        #else
        return false
        #endif
    }

    public func fetchUserPlaylists() async throws -> [SyncedPlaylist] {
        #if canImport(MusicKit)
        let status = await MusicAuthorization.request()
        guard status == .authorized else {
            throw LastWaveError.unauthorized("Apple Music access was not granted.")
        }

        var allPlaylists: [Playlist] = []
        var offset = 0
        let pageSize = 100
        while offset < 500 {
            var request = MusicLibraryRequest<Playlist>()
            request.limit = pageSize
            request.offset = offset
            let response = try await request.response()
            if response.items.isEmpty { break }
            allPlaylists.append(contentsOf: response.items)
            if response.items.count < pageSize { break }
            offset += response.items.count
        }
        var results: [SyncedPlaylist] = []

        for playlist in allPlaylists {
            let detailed = try? await playlist.with([.tracks])
            var entries: [Playlist.Entry] = []
            if var batch = detailed?.tracks {
                entries.append(contentsOf: batch)
                var guardPages = 0
                while batch.hasNextBatch, guardPages < 100 {
                    guardPages += 1
                    guard let next = try? await batch.nextBatch() else { break }
                    entries.append(contentsOf: next)
                    batch = next
                }
            }
            let tracks: [PlayableTrack] = entries.compactMap { entry in
                switch entry {
                case .song(let song):
                    let artwork = song.artwork?.url(width: 600, height: 600)?.absoluteString
                    let durationMs = song.duration.map { Int64($0 * 1000) }
                    return PlayableTrack(
                        title: song.title,
                        artist: song.artistName,
                        album: song.albumTitle,
                        artworkUrl: artwork,
                        internalTrackId: "am:\(song.id.rawValue)",
                        durationMs: durationMs,
                        mediaType: .song,
                        trackNumber: song.trackNumber,
                        isExplicit: song.contentRating == .explicit
                    )
                default:
                    return nil
                }
            }

            results.append(SyncedPlaylist(
                id: "am:\(playlist.id.rawValue)",
                provider: .appleMusic,
                title: playlist.name,
                description: playlist.standardDescription,
                artworkUrl: playlist.artwork?.url(width: 600, height: 600),
                trackCount: tracks.count,
                tracks: tracks
            ))
        }

        return results
        #else
        throw LastWaveError.unsupportedFormat("MusicKit is unavailable on this platform.")
        #endif
    }
}
