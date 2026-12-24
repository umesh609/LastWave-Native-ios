import Foundation

/// Additional pure-Swift lyric providers wired into `LRCLIBService`:
/// - BetterLyrics (TTML & karaoke word-sync, with 401 suppression cache)
/// - Kugou (XOR + zlib KRC encrypted word-sync)
/// - NetEase Cloud Music (YRC word-sync & LRC fallback)
/// - Genius (balanced `<div>` plain lyrics fallback)
/// - External Lyric Addons registered in `AddonRegistry`
public actor ExtraLyricsProviders {
    public static let shared = ExtraLyricsProviders()

    private let http: HTTPClient
    private let addonRegistry: AddonRegistry
    private var betterLyricsUncached: Set<String> = []

    private static let krcKey: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69
    ]

    public init(http: HTTPClient = .shared, addonRegistry: AddonRegistry = .shared) {
        self.http = http
        self.addonRegistry = addonRegistry
    }

    // MARK: - Registered Lyric Addons

    public func fetchFromAddons(track: PlayableTrack, lrcParser: @Sendable (String, String, String) -> LyricsResult) async -> LyricsResult? {
        let urls = await addonRegistry.enabledLyricAddonURLs()
        guard !urls.isEmpty else { return nil }
        for base in urls {
            guard var comps = URLComponents(string: "\(base.absoluteString)/lyrics") else { continue }
            var items = [
                URLQueryItem(name: "title", value: track.title),
                URLQueryItem(name: "artist", value: track.artist)
            ]
            if let album = track.album, !album.isEmpty {
                items.append(URLQueryItem(name: "album", value: album))
            }
            if let dur = track.durationMs, dur > 0 {
                items.append(URLQueryItem(name: "duration", value: "\(Int(dur / 1000))"))
            }
            comps.queryItems = items
            guard let url = comps.url,
                  let resp = try? await http.send(url: url, timeout: 6),
                  resp.isSuccess,
                  let json = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] else { continue }

            let name = base.host ?? "Lyric Addon"
            if let lrc = json["syncedLyrics"] as? String ?? json["lrc"] as? String, !lrc.isEmpty {
                return lrcParser(lrc, track.id, name)
            }
            if let plain = json["plainLyrics"] as? String ?? json["lyrics"] as? String, !plain.isEmpty {
                let lines = plain.components(separatedBy: .newlines).enumerated().map {
                    LyricLine(startMs: Int64($0.offset * 1000), text: $0.element)
                }
                return LyricsResult(trackKey: track.id, providerName: name, syncType: .plain, lines: lines, rawLrc: plain)
            }
        }
        return nil
    }

    // MARK: - BetterLyrics (TTML / Karaoke word-sync)

    public func fetchBetterLyrics(track: PlayableTrack) async -> LyricsResult? {
        let key = "\(track.title.lowercased())\u{0}\(track.artist.lowercased())"
        if betterLyricsUncached.contains(key) { return nil }

        let endpoints = [
            "https://lyrics-api.boidu.dev/getLyrics",
            "https://lyrics-api.boidu.dev/ttml/getLyrics",
            "https://lyrics-api.boidu.dev/qq/getLyrics"
        ]
        for base in endpoints {
            guard var comps = URLComponents(string: base) else { continue }
            var items = [
                URLQueryItem(name: "s", value: track.title),
                URLQueryItem(name: "a", value: track.artist)
            ]
            if let dur = track.durationMs, dur > 0 {
                items.append(URLQueryItem(name: "d", value: "\(Int(dur / 1000))"))
            }
            if let album = track.album, !album.isEmpty {
                items.append(URLQueryItem(name: "al", value: album))
            }
            comps.queryItems = items
            guard let url = comps.url,
                  let resp = try? await http.send(
                    url: url,
                    headers: ["User-Agent": "LastWave-iOS/1.0", "Accept": "application/json"],
                    timeout: 6
                  ) else { continue }

            if resp.statusCode == 401 {
                if betterLyricsUncached.count >= 256 { betterLyricsUncached.removeAll() }
                betterLyricsUncached.insert(key)
                return nil
            }
            guard resp.isSuccess, let text = String(data: resp.data, encoding: .utf8) else { continue }
            let unwrapped = Self.unwrapJSONText(text) ?? text
            let lines = Self.parseTTML(unwrapped)
            if !lines.isEmpty {
                let hasWords = lines.contains { !$0.syllables.isEmpty }
                return LyricsResult(
                    trackKey: track.id,
                    providerName: "BetterLyrics",
                    syncType: hasWords ? .wordSynced : .lineSynced,
                    lines: lines,
                    rawLrc: unwrapped
                )
            }
        }
        return nil
    }

    // MARK: - Kugou (XOR + zlib KRC word-sync)

    public func fetchKugouLyrics(track: PlayableTrack) async -> LyricsResult? {
        guard var searchComps = URLComponents(string: "https://lyrics.kugou.com/search") else { return nil }
        let durMs = track.durationMs ?? 0
        searchComps.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "keyword", value: "\(track.artist) - \(track.title)"),
            URLQueryItem(name: "duration", value: durMs > 0 ? "\(durMs)" : ""),
            URLQueryItem(name: "hash", value: "")
        ]
        guard let searchURL = searchComps.url,
              let searchResp = try? await http.send(url: searchURL, timeout: 6),
              searchResp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: searchResp.data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let pick = candidates.first(where: { cand in
                  let cd = (cand["duration"] as? NSNumber)?.int64Value ?? 0
                  return durMs <= 0 || cd <= 0 || abs(cd - durMs) <= 10_000
              }) ?? candidates.first,
              let id = pick["id"] as? String,
              let accesskey = pick["accesskey"] as? String,
              var dlComps = URLComponents(string: "https://lyrics.kugou.com/download") else { return nil }

        dlComps.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "accesskey", value: accesskey),
            URLQueryItem(name: "fmt", value: "krc"),
            URLQueryItem(name: "charset", value: "utf8")
        ]
        guard let dlURL = dlComps.url,
              let dlResp = try? await http.send(url: dlURL, timeout: 6),
              dlResp.isSuccess,
              let dlJSON = try? JSONSerialization.jsonObject(with: dlResp.data) as? [String: Any],
              let b64 = dlJSON["content"] as? String,
              let decrypted = Self.decryptKRC(base64Content: b64) else { return nil }

        let lines = Self.parseKRC(decrypted)
        guard !lines.isEmpty else { return nil }
        return LyricsResult(
            trackKey: track.id,
            providerName: "Kugou",
            syncType: lines.contains { !$0.syllables.isEmpty } ? .wordSynced : .lineSynced,
            lines: lines,
            rawLrc: decrypted
        )
    }

    // MARK: - NetEase Cloud Music (YRC / LRC)

    public func fetchNetEaseLyrics(track: PlayableTrack, lrcParser: @Sendable (String, String, String) -> LyricsResult) async -> LyricsResult? {
        guard var searchComps = URLComponents(string: "https://music.163.com/api/search/get") else { return nil }
        searchComps.queryItems = [
            URLQueryItem(name: "s", value: "\(track.title) \(track.artist)"),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let searchURL = searchComps.url,
              let sResp = try? await http.send(url: searchURL, headers: ["User-Agent": "LastWave-iOS/1.0"], timeout: 6),
              sResp.isSuccess,
              let sJSON = try? JSONSerialization.jsonObject(with: sResp.data) as? [String: Any],
              let result = sJSON["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]],
              let songId = (songs.first?["id"] as? NSNumber)?.int64Value,
              var lyricComps = URLComponents(string: "https://music.163.com/api/song/lyric") else { return nil }

        lyricComps.queryItems = [
            URLQueryItem(name: "id", value: "\(songId)"),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "yv", value: "1")
        ]
        guard let lyricURL = lyricComps.url,
              let lResp = try? await http.send(url: lyricURL, headers: ["User-Agent": "LastWave-iOS/1.0"], timeout: 6),
              lResp.isSuccess,
              let lJSON = try? JSONSerialization.jsonObject(with: lResp.data) as? [String: Any] else { return nil }

        if let yrc = (lJSON["yrc"] as? [String: Any])?["lyric"] as? String, !yrc.isEmpty {
            let lines = Self.parseYRC(yrc)
            if !lines.isEmpty {
                return LyricsResult(
                    trackKey: track.id,
                    providerName: "NetEase",
                    syncType: lines.contains { !$0.syllables.isEmpty } ? .wordSynced : .lineSynced,
                    lines: lines,
                    rawLrc: yrc
                )
            }
        }
        if let lrc = (lJSON["lrc"] as? [String: Any])?["lyric"] as? String, !lrc.isEmpty {
            let parsed = lrcParser(lrc, track.id, "NetEase")
            if !parsed.lines.isEmpty { return parsed }
        }
        return nil
    }

    // MARK: - Genius Plain Lyrics Fallback

    public func fetchGeniusPlainLyrics(track: PlayableTrack) async -> LyricsResult? {
        guard var comps = URLComponents(string: "https://genius.com/api/search/multi") else { return nil }
        comps.queryItems = [URLQueryItem(name: "q", value: "\(track.artist) \(track.title)")]
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: ["User-Agent": "LastWave"], timeout: 6),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let sections = (root["response"] as? [String: Any])?["sections"] as? [[String: Any]],
              let songSection = sections.first(where: { ($0["type"] as? String) == "song" }),
              let hits = songSection["hits"] as? [[String: Any]],
              let firstURLStr = (hits.first?["result"] as? [String: Any])?["url"] as? String,
              let pageURL = URL(string: firstURLStr),
              let pageResp = try? await http.send(url: pageURL, headers: ["User-Agent": "LastWave"], timeout: 8),
              pageResp.isSuccess,
              let html = String(data: pageResp.data, encoding: .utf8),
              let plain = Self.extractGeniusText(from: html) else { return nil }

        let lines = plain.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { LyricLine(startMs: Int64($0.offset * 1000), text: $0.element) }
        guard !lines.isEmpty else { return nil }
        return LyricsResult(trackKey: track.id, providerName: "Genius", syncType: .plain, lines: lines, rawLrc: plain)
    }

    // MARK: - Parsers & Decryptors

    private static func decryptKRC(base64Content: String) -> String? {
        guard let enc = Data(base64Encoded: base64Content, options: .ignoreUnknownCharacters), enc.count > 4 else { return nil }
        var xorBytes = [UInt8](repeating: 0, count: enc.count - 4)
        enc.withUnsafeBytes { rawBuf in
            let ptr = rawBuf.bindMemory(to: UInt8.self)
            for i in 4..<enc.count {
                xorBytes[i - 4] = ptr[i] ^ krcKey[(i - 4) % krcKey.count]
            }
        }
        let payload = Data(xorBytes)
        var candidates: [Data] = []
        if payload.count > 6 && payload[0] == 0x78 {
            candidates.append(Data(payload[2..<(payload.count - 4)]))
            candidates.append(Data(payload[2...]))
        }
        candidates.append(payload)
        for cand in candidates {
            if let decompressed = try? (cand as NSData).decompressed(using: .zlib) as Data,
               let text = String(data: decompressed, encoding: .utf8), !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func parseKRC(_ krc: String) -> [LyricLine] {
        guard let lineRx = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#),
              let sylRx = try? NSRegularExpression(pattern: #"<(\d+),(\d+),\d+>([^<]*)"#) else { return [] }
        var lines: [LyricLine] = []
        for raw in krc.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            guard let m = lineRx.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                  let start = Int64(ns.substring(with: m.range(at: 1))) else { continue }
            let dur = Int64(ns.substring(with: m.range(at: 2))) ?? 0
            let body = ns.substring(with: m.range(at: 3))
            let bns = body as NSString
            var syllables: [LyricSyllable] = []
            var full = ""
            for sm in sylRx.matches(in: body, range: NSRange(location: 0, length: bns.length)) {
                let sOff = Int64(bns.substring(with: sm.range(at: 1))) ?? 0
                let sDur = Int64(bns.substring(with: sm.range(at: 2))) ?? 0
                let txt = bns.substring(with: sm.range(at: 3))
                full += txt
                if !txt.trimmingCharacters(in: .whitespaces).isEmpty {
                    syllables.append(LyricSyllable(text: txt, startMs: start + sOff, endMs: start + sOff + max(0, sDur)))
                }
            }
            let text = full.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                lines.append(LyricLine(startMs: start, endMs: start + dur, text: text, syllables: syllables))
            }
        }
        return lines.sorted { $0.startMs < $1.startMs }
    }

    private static func parseYRC(_ yrc: String) -> [LyricLine] {
        guard let lineRx = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#),
              let wordRx = try? NSRegularExpression(pattern: #"\((\d+),(\d+),-?\d+\)(.*?)(?=\(\d+,\d+,-?\d+\)|$)"#) else { return [] }
        var lines: [LyricLine] = []
        for raw in yrc.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            guard let m = lineRx.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                  let start = Int64(ns.substring(with: m.range(at: 1))) else { continue }
            let dur = Int64(ns.substring(with: m.range(at: 2))) ?? 0
            let body = ns.substring(with: m.range(at: 3))
            let bns = body as NSString
            var syllables: [LyricSyllable] = []
            var full = ""
            for wm in wordRx.matches(in: body, range: NSRange(location: 0, length: bns.length)) {
                let ws = Int64(bns.substring(with: wm.range(at: 1))) ?? start
                let wd = Int64(bns.substring(with: wm.range(at: 2))) ?? 0
                let wt = bns.substring(with: wm.range(at: 3))
                full += wt
                if !wt.trimmingCharacters(in: .whitespaces).isEmpty {
                    syllables.append(LyricSyllable(text: wt, startMs: ws, endMs: ws + max(0, wd)))
                }
            }
            let text = full.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                lines.append(LyricLine(startMs: start, endMs: start + dur, text: text, syllables: syllables))
            }
        }
        return lines.sorted { $0.startMs < $1.startMs }
    }

    private static func parseTTML(_ raw: String) -> [LyricLine] {
        guard let pRx = try? NSRegularExpression(pattern: #"<p\b[^>]*>(.*?)</p>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let spanRx = try? NSRegularExpression(pattern: #"<span\b[^>]*>(.*?)</span>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let attrRx = try? NSRegularExpression(pattern: #"\b(begin|end|dur)\s*=\s*"([^"]+)""#, options: [.caseInsensitive]),
              let stripRx = try? NSRegularExpression(pattern: #"<[^>]+>"#) else { return [] }

        func parseAttrs(_ tag: String) -> [String: String] {
            let ns = tag as NSString
            var dict: [String: String] = [:]
            for m in attrRx.matches(in: tag, range: NSRange(location: 0, length: ns.length)) {
                dict[ns.substring(with: m.range(at: 1)).lowercased()] = ns.substring(with: m.range(at: 2))
            }
            return dict
        }

        func parseTime(_ s: String) -> Int64? {
            let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ":")
            guard !parts.isEmpty else { return nil }
            var ms = 0.0
            for (i, part) in parts.enumerated() {
                guard let n = Double(part) else { return nil }
                ms += n * pow(60.0, Double(parts.count - 1 - i)) * 1000.0
            }
            return Int64(ms)
        }

        let ns = raw as NSString
        var out: [LyricLine] = []
        for pm in pRx.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let full = ns.substring(with: pm.range)
            guard let gt = full.firstIndex(of: ">") else { continue }
            let attrs = parseAttrs(String(full[..<gt]))
            guard let startMs = attrs["begin"].flatMap(parseTime) else { continue }
            let endMs = attrs["end"].flatMap(parseTime) ?? attrs["dur"].flatMap(parseTime).map { startMs + $0 } ?? (startMs + 1500)
            let inner = ns.substring(with: pm.range(at: 1))
            let ins = inner as NSString

            var syllables: [LyricSyllable] = []
            for sm in spanRx.matches(in: inner, range: NSRange(location: 0, length: ins.length)) {
                let sFull = ins.substring(with: sm.range)
                guard let sgt = sFull.firstIndex(of: ">") else { continue }
                let sAttrs = parseAttrs(String(sFull[..<sgt]))
                guard let ws = sAttrs["begin"].flatMap(parseTime) else { continue }
                let we = sAttrs["end"].flatMap(parseTime) ?? ws
                let wordRaw = ins.substring(with: sm.range(at: 1))
                let word = decodeXML(stripRx.stringByReplacingMatches(in: wordRaw, range: NSRange(location: 0, length: (wordRaw as NSString).length), withTemplate: "")).trimmingCharacters(in: .whitespaces)
                if !word.isEmpty {
                    syllables.append(LyricSyllable(text: word, startMs: ws, endMs: max(ws, we)))
                }
            }
            let plain = decodeXML(stripRx.stringByReplacingMatches(in: inner, range: NSRange(location: 0, length: ins.length), withTemplate: ""))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty {
                out.append(LyricLine(startMs: startMs, endMs: endMs, text: plain, syllables: syllables))
            }
        }
        return out.sorted { $0.startMs < $1.startMs }
    }

    private static func extractGeniusText(from html: String) -> String? {
        let lower = html.lowercased()
        let marker = "data-lyrics-container=\"true\""
        var start = html.startIndex
        var chunks: [String] = []
        while let mr = lower.range(of: marker, range: start..<lower.endIndex),
              let openEnd = lower.range(of: ">", range: mr.upperBound..<lower.endIndex)?.upperBound {
            var depth = 1
            var cursor = openEnd
            while depth > 0 && cursor < lower.endIndex {
                let nextOpen = lower.range(of: "<div", range: cursor..<lower.endIndex)
                let nextClose = lower.range(of: "</div", range: cursor..<lower.endIndex)
                if let c = nextClose, nextOpen == nil || c.lowerBound < nextOpen!.lowerBound {
                    depth -= 1
                    if depth == 0 {
                        let raw = String(html[openEnd..<c.lowerBound])
                            .replacingOccurrences(of: #"<br\b[^>]*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
                            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                        let clean = decodeXML(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty { chunks.append(clean) }
                        start = c.upperBound
                    } else {
                        cursor = c.upperBound
                    }
                } else if let o = nextOpen {
                    depth += 1
                    cursor = o.upperBound
                } else {
                    break
                }
            }
            if depth > 0 { start = mr.upperBound }
        }
        let joined = chunks.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    private static func unwrapJSONText(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        for key in ["ttml", "ttmlContent", "lyrics", "lrc", "content", "syncedLyrics"] {
            if let value = dict[key] as? String, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private static func decodeXML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}
