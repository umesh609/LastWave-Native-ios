import Foundation

public actor LRCLIBService: LyricsServiceProtocol {
    public static let shared = LRCLIBService()

    private static let endpoints: [(name: String, baseURL: String)] = [
        ("ClashGram", "https://clashgram.org/api"),
        ("LRCLIB", "https://lrclib.net/api")
    ]
    private static let userAgent = "LastWave-iOS/1.0 (https://github.com/umesh609/LastWave-Native-ios)"
    private let http: HTTPClient
    private let cacheStore: OfflineCacheStore?

    public init(http: HTTPClient = .shared, cacheStore: OfflineCacheStore? = nil) {
        self.http = http
        self.cacheStore = cacheStore
    }

    public func fetchLyrics(for track: PlayableTrack, preferredLanguage: String? = nil) async -> LyricsResult? {
        let key = track.id
        if let cacheStore, let cached = try? await cacheStore.loadLyrics(trackKey: key) {
            return await applyLanguageOptions(cached, to: preferredLanguage)
        }

        if let addon = await ExtraLyricsProviders.shared.fetchFromAddons(track: track, lrcParser: { @Sendable lrc, key, provider in
            self.parseLRC(lrc, trackKey: key, providerName: provider)
        }) {
            let enriched = await applyLanguageOptions(addon, to: preferredLanguage)
            if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
            return enriched
        }

        if let better = await ExtraLyricsProviders.shared.fetchBetterLyrics(track: track) {
            let enriched = await applyLanguageOptions(better, to: preferredLanguage)
            if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
            return enriched
        }

        if let exact = await fetchExact(track: track), exact.syncType != .plain {
            let enriched = await applyLanguageOptions(exact, to: preferredLanguage)
            if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
            return enriched
        }

        var plainFallback: LyricsResult?
        if let searched = await fetchSearch(track: track) {
            if searched.syncType != .plain {
                let enriched = await applyLanguageOptions(searched, to: preferredLanguage)
                if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
                return enriched
            }
            plainFallback = searched
        }

        if let kugou = await ExtraLyricsProviders.shared.fetchKugouLyrics(track: track) {
            let enriched = await applyLanguageOptions(kugou, to: preferredLanguage)
            if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
            return enriched
        }

        if let netEase = await ExtraLyricsProviders.shared.fetchNetEaseLyrics(track: track, lrcParser: { @Sendable lrc, key, provider in
            self.parseLRC(lrc, trackKey: key, providerName: provider)
        }) {
            let enriched = await applyLanguageOptions(netEase, to: preferredLanguage)
            if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
            return enriched
        }

        var resolvedPlain = plainFallback
        if resolvedPlain == nil {
            resolvedPlain = await ExtraLyricsProviders.shared.fetchGeniusPlainLyrics(track: track)
        }
        if let plain = resolvedPlain {
            let enriched = await applyLanguageOptions(plain, to: preferredLanguage)
            if let cacheStore { try? await cacheStore.cacheLyrics(enriched) }
            return enriched
        }
        return nil
    }

    public nonisolated func parseLRC(_ lrc: String, trackKey: String, providerName: String) -> LyricsResult {
        let rawLines = lrc.components(separatedBy: .newlines)
        var parsed: [LyricLine] = []
        var hasWordSync = false

        guard let lineStampRegex = try? NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#),
              let wordStampRegex = try? NSRegularExpression(pattern: #"<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>([^<]*)"#),
              let offsetRegex = try? NSRegularExpression(pattern: #"\[offset:\s*([+-]?\d+)\s*\]"#, options: [.caseInsensitive]) else {
            return LyricsResult(trackKey: trackKey, providerName: providerName, syncType: .plain, lines: [], rawLrc: lrc)
        }

        var lrcOffsetMs: Int64 = 0
        for line in rawLines {
            let nsLine = line as NSString
            if let offsetMatch = offsetRegex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
                lrcOffsetMs = Int64(nsLine.substring(with: offsetMatch.range(at: 1))) ?? 0
                continue
            }
            let matches = lineStampRegex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard let lastMatch = matches.last else { continue }

            let lastEnd = lastMatch.range.location + lastMatch.range.length
            let body = nsLine.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)
            let wordMatches = wordStampRegex.matches(in: body, range: NSRange(location: 0, length: (body as NSString).length))

            var syllables: [LyricSyllable] = []
            var plainText = body
            if !wordMatches.isEmpty {
                hasWordSync = true
                let nsBody = body as NSString
                var joined = ""
                for idx in wordMatches.indices {
                    let wm = wordMatches[idx]
                    let start = max(0, parseTimestampMs(nsBody, match: wm) - lrcOffsetMs)
                    let token = nsBody.substring(with: wm.range(at: 4))
                    let nextStart: Int64
                    if idx + 1 < wordMatches.count {
                        nextStart = max(0, parseTimestampMs(nsBody, match: wordMatches[idx + 1]) - lrcOffsetMs)
                    } else {
                        nextStart = start + 500
                    }
                    syllables.append(LyricSyllable(
                        text: token,
                        startMs: start,
                        endMs: max(start + 40, nextStart),
                        isBackground: token.trimmingCharacters(in: .whitespaces).hasPrefix("("),
                        appendToPrevious: !token.hasPrefix(" ") && idx > 0
                    ))
                    joined += token
                }
                plainText = joined.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            for match in matches {
                let startMs = max(0, parseTimestampMs(nsLine, match: match) - lrcOffsetMs)
                parsed.append(LyricLine(
                    startMs: startMs,
                    endMs: nil,
                    text: plainText,
                    romanizedText: nil,
                    translatedText: nil,
                    syllables: syllables
                ))
            }
        }

        parsed.sort { $0.startMs < $1.startMs }
        for idx in parsed.indices {
            let nextStart = idx + 1 < parsed.count ? parsed[idx + 1].startMs : nil
            let item = parsed[idx]
            parsed[idx] = LyricLine(
                startMs: item.startMs,
                endMs: nextStart,
                text: item.text,
                romanizedText: item.romanizedText,
                translatedText: item.translatedText,
                syllables: item.syllables
            )
        }

        if parsed.isEmpty {
            let plainLines = rawLines
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .enumerated()
                .map { LyricLine(startMs: Int64($0.offset * 1000), text: $0.element) }
            return LyricsResult(
                trackKey: trackKey,
                providerName: providerName,
                syncType: .plain,
                lines: plainLines,
                rawLrc: lrc
            )
        }

        if parsed.count > 1 && parsed.allSatisfy({ $0.startMs == 0 }) {
            let untimedLines = parsed.enumerated().map { idx, item in
                LyricLine(
                    startMs: Int64(idx * 1000),
                    endMs: Int64((idx + 1) * 1000),
                    text: item.text,
                    romanizedText: item.romanizedText,
                    translatedText: item.translatedText,
                    syllables: []
                )
            }
            return LyricsResult(
                trackKey: trackKey,
                providerName: providerName,
                syncType: .plain,
                lines: untimedLines,
                rawLrc: lrc
            )
        }

        return LyricsResult(
            trackKey: trackKey,
            providerName: providerName,
            syncType: hasWordSync ? .wordSynced : .lineSynced,
            lines: parsed,
            rawLrc: lrc
        )
    }

    public nonisolated func estimateWordSyllables(for lines: [LyricLine]) -> [LyricLine] {
        lines.map { line in
            guard line.syllables.isEmpty else { return line }
            let words = line.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard !words.isEmpty else { return line }
            let lineEnd = max(line.startMs + Int64(words.count * 260), line.endMs ?? (line.startMs + Int64(words.count * 420)))
            let span = max(Int64(words.count * 60), lineEnd - line.startMs)
            let totalWeight = max(1, words.reduce(0) { $0 + max(1, $1.count) })
            var cursor = line.startMs
            var generated: [LyricSyllable] = []
            generated.reserveCapacity(words.count)
            for (idx, word) in words.enumerated() {
                let isLast = idx == words.count - 1
                let weight = max(1, word.count)
                let dur = isLast ? max(40, lineEnd - cursor) : max(40, (span * Int64(weight)) / Int64(totalWeight))
                let end = isLast ? max(cursor + 40, lineEnd) : min(lineEnd, cursor + dur)
                let token = idx == 0 ? word : " \(word)"
                generated.append(LyricSyllable(
                    text: token,
                    startMs: cursor,
                    endMs: max(cursor + 40, end),
                    isBackground: word.hasPrefix("("),
                    appendToPrevious: false
                ))
                cursor = min(lineEnd, end)
            }
            return LyricLine(
                startMs: line.startMs,
                endMs: line.endMs,
                text: line.text,
                romanizedText: line.romanizedText,
                translatedText: line.translatedText,
                syllables: generated
            )
        }
    }

    public nonisolated func romanize(_ lines: [LyricLine]) -> [LyricLine] {
        lines.map { line in
            let mutable = NSMutableString(string: line.text)
            CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
            CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
            let latin = String(mutable).trimmingCharacters(in: .whitespacesAndNewlines)
            let changed = !latin.isEmpty && latin.caseInsensitiveCompare(line.text) != .orderedSame
            return LyricLine(
                startMs: line.startMs,
                endMs: line.endMs,
                text: line.text,
                romanizedText: changed ? latin : line.romanizedText,
                translatedText: line.translatedText,
                syllables: line.syllables
            )
        }
    }

    public func translate(_ lines: [LyricLine], to languageCode: String) async -> [LyricLine] {
        guard !lines.isEmpty, !languageCode.isEmpty else { return lines }
        let separator = "\n[#0001#]\n"
        let joined = lines.map(\.text).joined(separator: separator)
        guard var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else { return lines }
        comps.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: languageCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: joined)
        ]
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: ["User-Agent": "LastWave/1.0", "Accept": "application/json"], timeout: 8),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [Any],
              let segments = root.first as? [[Any]] else {
            return lines
        }

        let translatedFull = segments.compactMap { $0.first as? String }.joined()
        let split = translatedFull.components(separatedBy: "[#0001#]")
        guard split.count == lines.count else { return lines }

        return zip(lines, split).map { line, tr in
            LyricLine(
                startMs: line.startMs,
                endMs: line.endMs,
                text: line.text,
                romanizedText: line.romanizedText,
                translatedText: tr.trimmingCharacters(in: .whitespaces),
                syllables: line.syllables
            )
        }
    }


    private func fetchExact(track: PlayableTrack) async -> LyricsResult? {
        var plainFallback: LyricsResult?
        for endpoint in Self.endpoints {
            guard var comps = URLComponents(string: "\(endpoint.baseURL)/get") else { continue }
            var items = [
                URLQueryItem(name: "track_name", value: track.title),
                URLQueryItem(name: "artist_name", value: track.artist)
            ]
            if let album = track.album, !album.isEmpty {
                items.append(URLQueryItem(name: "album_name", value: album))
            }
            if let dur = track.durationMs, dur > 0 {
                items.append(URLQueryItem(name: "duration", value: "\(Int(dur / 1000))"))
            }
            comps.queryItems = items
            guard let url = comps.url,
                  let resp = try? await http.send(url: url, headers: ["User-Agent": Self.userAgent], timeout: 6),
                  resp.isSuccess,
                  let obj = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let decoded = decodeLRCLIBItem(obj, trackKey: track.id, providerName: endpoint.name) else {
                continue
            }
            if decoded.syncType != .plain {
                return decoded
            }
            if plainFallback == nil {
                plainFallback = decoded
            }
        }
        return plainFallback
    }

    private func fetchSearch(track: PlayableTrack) async -> LyricsResult? {
        var plainFallback: LyricsResult?
        for endpoint in Self.endpoints {
            guard var comps = URLComponents(string: "\(endpoint.baseURL)/search") else { continue }
            comps.queryItems = [
                URLQueryItem(name: "q", value: "\(track.title) \(track.artist)")
            ]
            guard let url = comps.url,
                  let resp = try? await http.send(url: url, headers: ["User-Agent": Self.userAgent], timeout: 6),
                  resp.isSuccess,
                  let list = try? JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]] else {
                continue
            }
            if let synced = list.first(where: { ($0["syncedLyrics"] as? String)?.isEmpty == false }),
               let parsed = decodeLRCLIBItem(synced, trackKey: track.id, providerName: endpoint.name) {
                return parsed
            }
            if plainFallback == nil,
               let firstPlain = list.first.flatMap({ decodeLRCLIBItem($0, trackKey: track.id, providerName: endpoint.name) }) {
                plainFallback = firstPlain
            }
        }
        return plainFallback
    }

    private func decodeLRCLIBItem(_ obj: [String: Any], trackKey: String, providerName: String) -> LyricsResult? {
        if let synced = obj["syncedLyrics"] as? String, !synced.isEmpty {
            return parseLRC(synced, trackKey: trackKey, providerName: providerName)
        }
        if let plain = obj["plainLyrics"] as? String, !plain.isEmpty {
            let lines = plain.components(separatedBy: .newlines).enumerated().map {
                LyricLine(startMs: Int64($0.offset * 1000), text: $0.element)
            }
            return LyricsResult(trackKey: trackKey, providerName: providerName, syncType: .plain, lines: lines, rawLrc: plain)
        }
        return nil
    }

    private func applyLanguageOptions(_ result: LyricsResult, to languageCode: String?) async -> LyricsResult {
        var lines = romanize(result.lines)
        if let languageCode, !languageCode.isEmpty {
            lines = await translate(lines, to: languageCode)
        }
        return LyricsResult(
            trackKey: result.trackKey,
            providerName: result.providerName,
            syncType: result.syncType,
            lines: lines,
            rawLrc: result.rawLrc,
            languageCode: languageCode
        )
    }

    private nonisolated func parseTimestampMs(_ text: NSString, match: NSTextCheckingResult) -> Int64 {
        let min = Int64(text.substring(with: match.range(at: 1))) ?? 0
        let sec = Int64(text.substring(with: match.range(at: 2))) ?? 0
        var ms: Int64 = 0
        let fracRange = match.range(at: 3)
        if fracRange.location != NSNotFound {
            let raw = text.substring(with: fracRange)
            if raw.count == 1 { ms = (Int64(raw) ?? 0) * 100 }
            else if raw.count == 2 { ms = (Int64(raw) ?? 0) * 10 }
            else { ms = Int64(raw.prefix(3)) ?? 0 }
        }
        return min * 60_000 + sec * 1_000 + ms
    }
}
