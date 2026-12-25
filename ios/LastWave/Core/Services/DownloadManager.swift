import Foundation
import Observation

public enum DownloadStatus: Sendable, Equatable {
    case queued
    case downloading(progress: Double)
    case tagging
    case completed(localURL: URL)
    case failed(message: String)
}

@MainActor
@Observable
public final class DownloadManager {
    public static let shared = DownloadManager()

    public private(set) var statusByTrackId: [String: DownloadStatus] = [:]

    private let http: HTTPClient
    private let addonRegistry: AddonRegistry
    private let innerTube: InnerTubeService
    private let tagEditor = AudioTagEditor()
    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var taskTokens: [String: UUID] = [:]

    public init(
        http: HTTPClient = .shared,
        addonRegistry: AddonRegistry = .shared,
        innerTube: InnerTubeService = .shared
    ) {
        self.http = http
        self.addonRegistry = addonRegistry
        self.innerTube = innerTube
    }

    public func enqueue(
        track: PlayableTrack,
        preferredQuality: AudioQualityTier = .maxHiRes192,
        cacheStore: OfflineCacheStore
    ) {
        let trackId = track.id
        if activeTasks[trackId] != nil { return }
        let token = UUID()
        taskTokens[trackId] = token
        statusByTrackId[trackId] = .queued

        activeTasks[trackId] = Task { [weak self] in
            guard let self else { return }
            await self.performDownload(
                track: track,
                preferredQuality: preferredQuality,
                cacheStore: cacheStore,
                token: token
            )
            guard !Task.isCancelled else { return }
            if self.taskTokens[trackId] == token {
                self.taskTokens[trackId] = nil
                self.activeTasks[trackId] = nil
            }
        }
    }

    public func cancel(trackId: String) {
        activeTasks[trackId]?.cancel()
        activeTasks[trackId] = nil
        taskTokens[trackId] = nil
        statusByTrackId[trackId] = nil
    }

    /// Clears any queued/finished status for a track (e.g. after its download is deleted).
    public func clearStatus(trackId: String) {
        activeTasks[trackId]?.cancel()
        activeTasks[trackId] = nil
        taskTokens[trackId] = nil
        statusByTrackId[trackId] = nil
    }

    private func performDownload(
        track: PlayableTrack,
        preferredQuality: AudioQualityTier,
        cacheStore: OfflineCacheStore,
        token: UUID
    ) async {
        let trackId = track.id
        guard isCurrent(token, trackId: trackId) else { return }
        statusByTrackId[trackId] = .downloading(progress: 0.05)

        var writtenFile: URL?
        do {
            let stream: ResolvedAudioStream
            if let lossless = await addonRegistry.resolveLosslessStream(for: track, preferredQuality: preferredQuality) {
                stream = lossless
            } else if let vid = track.videoId, !vid.isEmpty {
                stream = try await innerTube.resolveStream(videoId: vid)
            } else {
                let hits = try await innerTube.search(query: "\(track.title) \(track.artist)")
                guard let vid = hits.first?.videoId else {
                    throw LastWaveError.notFound("No downloadable stream found for \(track.title).")
                }
                stream = try await innerTube.resolveStream(videoId: vid)
            }

            guard isCurrent(token, trackId: trackId) else { return }

            let ext = stream.isLossless ? "flac" : (stream.mimeType.contains("mpeg") ? "mp3" : "m4a")
            let sanitized = trackId.replacingOccurrences(of: #"[^A-Za-z0-9._-]"#, with: "_", options: .regularExpression)
            let shortHash = String(CryptoHelpers.sha1Hex(trackId).prefix(10))
            let safeName = "\(sanitized.prefix(48))-\(shortHash)"
            let dir = await cacheStore.downloadDirectoryURL()
            let destination = dir.appendingPathComponent("\(safeName).\(ext)")
            // Preserve the media extension on the staging file so `AudioTagEditor` detects MP3/FLAC cleanly.
            let stagingURL = dir.appendingPathComponent("\(safeName).part.\(ext)")

            guard isCurrent(token, trackId: trackId) else { return }

            writtenFile = stagingURL
            if stream.isChunkedRangeRequired {
                _ = try await http.downloadChunked(url: stream.url, to: stagingURL, headers: stream.headers)
            } else {
                let resp = try await http.send(url: stream.url, headers: stream.headers, timeout: 60)
                guard resp.isSuccess else {
                    throw LastWaveError.httpError(statusCode: resp.statusCode, message: "Audio download failed")
                }
                try resp.data.write(to: stagingURL, options: .atomic)
            }

            guard isCurrent(token, trackId: trackId) else {
                try? FileManager.default.removeItem(at: stagingURL)
                return
            }

            statusByTrackId[trackId] = .tagging
            if ext == "flac" || ext == "mp3" {
                var coverData: Data?
                if let artStr = track.artworkUrl, let artURL = URL(string: artStr),
                   let artResp = try? await http.send(url: artURL, timeout: 10), artResp.isSuccess {
                    coverData = artResp.data
                }
                guard isCurrent(token, trackId: trackId) else {
                    try? FileManager.default.removeItem(at: stagingURL)
                    return
                }
                let tag = LocalAudioTag(
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    trackNumber: track.trackNumber,
                    coverArtData: coverData,
                    coverArtMimeType: "image/jpeg",
                    bitDepth: stream.bitDepth,
                    sampleRateHz: stream.sampleRateHz
                )
                try? tagEditor.writeTags(tag, to: stagingURL)
            }

            guard isCurrent(token, trackId: trackId) else {
                try? FileManager.default.removeItem(at: stagingURL)
                return
            }
            let fm = FileManager.default
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: stagingURL, to: destination)
            writtenFile = destination
            try await cacheStore.setLocalDownload(track: track, fileURL: destination, qualityTier: stream.qualityTier)
            writtenFile = nil
            guard isCurrent(token, trackId: trackId) else { return }
            statusByTrackId[trackId] = .completed(localURL: destination)
            DiagnosticsLog.shared.record(category: "download", level: "info", message: "Saved \(track.title) (\(ext))")
        } catch {
            if let writtenFile {
                try? FileManager.default.removeItem(at: writtenFile)
            }
            if error is CancellationError { return }
            if case LastWaveError.cancelled = error { return }
            guard isCurrent(token, trackId: trackId) else { return }
            statusByTrackId[trackId] = .failed(message: error.localizedDescription)
            DiagnosticsLog.shared.record(category: "download", level: "error", message: "\(track.title): \(error.localizedDescription)")
        }
    }

    private func isCurrent(_ token: UUID, trackId: String) -> Bool {
        !Task.isCancelled && taskTokens[trackId] == token
    }
}
