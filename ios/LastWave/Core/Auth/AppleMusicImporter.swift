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

        var request = MusicLibraryRequest<Playlist>()
        request.limit = 100
        let response = try await request.response()
        var results: [SyncedPlaylist] = []

        for playlist in response.items {
            let detailed = try? await playlist.with([.tracks])
            let tracks: [PlayableTrack] = (detailed?.tracks ?? []).compactMap { entry in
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
