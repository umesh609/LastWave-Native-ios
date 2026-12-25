import Foundation

/// Pure-Swift importer for CSV (e.g. Exportify / Spotify exports) and M3U / M3U8 playlist files.
public enum PlaylistFileImporter {
    public static func importPlaylist(from fileURL: URL) throws -> SyncedPlaylist {
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let title = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension.lowercased()

        let tracks: [PlayableTrack]
        if ext == "m3u" || ext == "m3u8" {
            tracks = parseM3U(content)
        } else {
            tracks = parseCSV(content)
        }

        return SyncedPlaylist(
            id: "file:\(UUID().uuidString)",
            provider: .spotify,
            title: title.isEmpty ? "Imported Playlist" : title,
            description: "Imported from \(fileURL.lastPathComponent)",
            artworkUrl: nil,
            trackCount: tracks.count,
            tracks: tracks
        )
    }

    public static func parseM3U(_ text: String) -> [PlayableTrack] {
        var tracks: [PlayableTrack] = []
        var pendingTitle: String?
        var pendingDurationMs: Int64?

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#EXTM3U") { continue }
            if line.hasPrefix("#EXTINF:") {
                let payload = String(line.dropFirst("#EXTINF:".count))
                let parts = payload.split(separator: ",", maxSplits: 1)
                if let sec = Double(parts.first ?? ""), sec > 0 {
                    pendingDurationMs = Int64(sec * 1000)
                }
                pendingTitle = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : nil
                continue
            }
            if line.hasPrefix("#") { continue }

            let display = pendingTitle ?? URL(fileURLWithPath: line).deletingPathExtension().lastPathComponent
            let pair = splitArtistTitle(display)
            let isRemote = line.hasPrefix("http://") || line.hasPrefix("https://")
            tracks.append(PlayableTrack(
                title: pair.title,
                artist: pair.artist,
                playbackUrl: isRemote ? line : URL(fileURLWithPath: line).absoluteString,
                durationMs: pendingDurationMs
            ))
            pendingTitle = nil
            pendingDurationMs = nil
        }
        return tracks
    }

    public static func parseCSV(_ text: String) -> [PlayableTrack] {
        let rows = splitCSVRows(text)
        guard rows.count > 1 else { return [] }
        let header = rows[0].map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

        func columnIndex(_ names: [String]) -> Int? {
            header.firstIndex { col in names.contains { col.contains($0) } }
        }

        let titleIdx = columnIndex(["track name", "title", "song"]) ?? 0
        let artistIdx = columnIndex(["artist name", "artist"]) ?? 1
        let albumIdx = columnIndex(["album name", "album"])
        let durationIdx = columnIndex(["duration (ms)", "duration_ms", "duration"])

        return rows.dropFirst().compactMap { cols in
            guard cols.indices.contains(titleIdx) else { return nil }
            let title = cols[titleIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let artist = cols.indices.contains(artistIdx)
                ? cols[artistIdx].replacingOccurrences(of: ";", with: ", ").trimmingCharacters(in: .whitespacesAndNewlines)
                : "Unknown Artist"
            let album = albumIdx.flatMap { cols.indices.contains($0) ? cols[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil }
            let durationMs = durationIdx.flatMap { idx -> Int64? in
                guard cols.indices.contains(idx), let raw = Double(cols[idx]) else { return nil }
                return raw > 1000 ? Int64(raw) : Int64(raw * 1000)
            }
            return PlayableTrack(title: title, artist: artist, album: album?.isEmpty == true ? nil : album, durationMs: durationMs)
        }
    }

    private static func splitArtistTitle(_ raw: String) -> (artist: String, title: String) {
        if let range = raw.range(of: " - ") {
            let artist = String(raw[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let title = String(raw[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty && !title.isEmpty {
                return (artist, title)
            }
        }
        return ("Unknown Artist", raw)
    }

    private static func splitCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if inQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    field.append("\"")
                    i += 1
                } else {
                    inQuotes.toggle()
                }
            } else if ch == "," && !inQuotes {
                row.append(field)
                field = ""
            } else if (ch == "\n" || ch == "\r") && !inQuotes {
                if ch == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" {
                    i += 1
                }
                row.append(field)
                if row.contains(where: { !$0.isEmpty }) {
                    rows.append(row)
                }
                row = []
                field = ""
            } else {
                field.append(ch)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
