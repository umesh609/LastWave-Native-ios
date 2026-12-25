import CryptoKit
import Foundation
import Security

// MARK: - Wire Models (LastWave Desktop LAN companion v1)

/// Endpoint of a LastWave Desktop companion server on the local network.
struct CompanionEndpoint: Codable, Sendable, Equatable {
    let host: String
    let port: Int
    /// Base64url (no padding) SHA-256 digest of the desktop's self-signed DER certificate.
    let fingerprint: String

    var displayAddress: String { "\(host):\(port)" }

    var pinDigest: Data? {
        var base64 = fingerprint
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }
}

/// Persisted pairing: endpoint + 43-character bearer token.
struct CompanionCredentials: Codable, Sendable, Equatable {
    let endpoint: CompanionEndpoint
    let token: String
}

/// Parsed `LW1|<ip>:<port>|<certificate pin>|<one-time ticket>` QR payload.
struct CompanionInvite: Sendable, Equatable {
    let endpoint: CompanionEndpoint
    let ticket: String

    static func parse(_ raw: String) -> CompanionInvite? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed
            .split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false)
            .map(String.init)
        guard parts.count == 4, parts[0] == "LW1" else { return nil }
        let address = parts[1]
            .split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            .map(String.init)
        guard address.count == 2,
              let port = Int(address[1]), (1...65535).contains(port),
              isPrivateIPv4(address[0]),
              isSecret(parts[2]),
              isSecret(parts[3]) else {
            return nil
        }
        return CompanionInvite(
            endpoint: CompanionEndpoint(host: address[0], port: port, fingerprint: parts[2]),
            ticket: parts[3]
        )
    }

    static func isSecret(_ value: String) -> Bool {
        guard value.count == 43 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || v == 45 || v == 95
        }
    }

    static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4 else { return false }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard let value = Int(part), (0...255).contains(value), String(value) == part else { return false }
            octets.append(value)
        }
        return octets[0] == 10
            || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
}

/// A desktop queue / now-playing track. `artworkUrl` is empty unless the desktop has an https image.
struct CompanionTrack: Codable, Sendable, Equatable {
    let title: String
    let artist: String
    let album: String
    let artworkUrl: String
    let durationMs: Int64

    var artworkURL: URL? {
        guard artworkUrl.hasPrefix("https://") else { return nil }
        return URL(string: artworkUrl)
    }
}

/// An entry from `GET /v1/search` (track fields flattened next to a short-lived `id`).
struct CompanionSearchTrack: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let artworkUrl: String
    let durationMs: Int64

    var artworkURL: URL? {
        guard artworkUrl.hasPrefix("https://") else { return nil }
        return URL(string: artworkUrl)
    }

    var asTrack: CompanionTrack {
        CompanionTrack(title: title, artist: artist, album: album, artworkUrl: artworkUrl, durationMs: durationMs)
    }
}

/// Entry from `GET /v1/suggestions`.
struct CompanionSuggestion: Codable, Sendable, Equatable, Identifiable {
    let text: String
    let subtitle: String
    let artist: String

    var id: String { "\(text)|\(artist)|\(subtitle)" }

    var query: String {
        [text, artist]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: " ")
    }
}

/// Response from `GET /v1/state`. `queue` is only sent again when it changed (kept from the previous snapshot).
struct CompanionSnapshot: Codable, Sendable, Equatable {
    let session: String
    let current: CompanionTrack?
    var queue: [CompanionTrack]?
    let librarySyncEnabled: Bool
    let queueVersion: UInt64
    let currentIndex: Int
    let isPlaying: Bool
    let isBuffering: Bool
    let positionMs: Int64
    let durationMs: Int64
    let volume: Double
}

// MARK: - Library Sync Wire Models

struct CompanionLibraryTrack: Codable, Sendable, Equatable {
    let videoId: String
    let name: String
    let artist: String
    let album: String
    let durationSeconds: Int64
}

struct CompanionLibraryPlaylist: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    var tracks: [CompanionLibraryTrack]
}

struct CompanionLibraryListen: Codable, Sendable, Equatable {
    let title: String
    let artist: String
    let album: String
    let durationMs: Int64
    let playedAtMillis: Int64
}

struct CompanionLibrarySnapshot: Codable, Sendable, Equatable {
    var playlists: [CompanionLibraryPlaylist]
    var likes: [CompanionLibraryTrack]
    var history: [CompanionLibraryListen]
    var nextCursor: String?

    init(
        playlists: [CompanionLibraryPlaylist] = [],
        likes: [CompanionLibraryTrack] = [],
        history: [CompanionLibraryListen] = [],
        nextCursor: String? = nil
    ) {
        self.playlists = playlists
        self.likes = likes
        self.history = history
        self.nextCursor = nextCursor
    }

    private enum CodingKeys: String, CodingKey {
        case playlists, likes, history, nextCursor
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        playlists = try container.decodeIfPresent([CompanionLibraryPlaylist].self, forKey: .playlists) ?? []
        likes = try container.decodeIfPresent([CompanionLibraryTrack].self, forKey: .likes) ?? []
        history = try container.decodeIfPresent([CompanionLibraryListen].self, forKey: .history) ?? []
        nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

// MARK: - Errors

enum CompanionClientError: Error, LocalizedError, Equatable, Sendable {
    case invalidInvite
    case certificateMismatch
    case invalidResponse
    case decodingFailed
    case httpStatus(Int)
    case bodyTooLarge
    case libraryTooLarge
    case invalidCursor

    var errorDescription: String? {
        switch self {
        case .invalidInvite:
            return "That pairing code isn't valid. Scan a fresh QR code from LastWave Desktop."
        case .certificateMismatch:
            return "The desktop's security certificate didn't match the pairing code. Generate a new code in LastWave Desktop."
        case .invalidResponse, .decodingFailed:
            return "LastWave Desktop sent an unexpected response. Make sure Desktop is up to date."
        case .httpStatus(401):
            return "LastWave Desktop didn't accept this pairing."
        case .httpStatus(403):
            return "LastWave Desktop refused the request. Check that LAN remote control is enabled on the desktop."
        case .httpStatus(let code):
            return "LastWave Desktop returned an error (\(code)). Try again."
        case .bodyTooLarge, .libraryTooLarge:
            return "That request was too large for the LAN companion."
        case .invalidCursor:
            return "The library download couldn't be continued safely. Try syncing again."
        }
    }
}

// MARK: - Pinned TLS Transport

private final class CompanionPinTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var failed = false

    func recordFailure() {
        lock.lock()
        failed = true
        lock.unlock()
    }

    func consume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let value = failed
        failed = false
        return value
    }
}

/// URLSession pinned to the exact self-signed certificate whose SHA-256 digest was inside the pairing code.
private final class CompanionTransport: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let pinnedDigest: Data
    private let pinTracker: CompanionPinTracker
    private var session: URLSession!

    init(pinnedDigest: Data) {
        self.pinnedDigest = pinnedDigest
        self.pinTracker = CompanionPinTracker()
        super.init()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 150
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    deinit {
        session?.invalidateAndCancel()
    }

    func invalidate() {
        session?.invalidateAndCancel()
    }

    func perform(_ request: URLRequest, maxResponseBytes: Int) async throws -> Data {
        _ = pinTracker.consume()
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CompanionClientError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                if http.statusCode == 413 { throw CompanionClientError.bodyTooLarge }
                throw CompanionClientError.httpStatus(http.statusCode)
            }
            if data.count > maxResponseBytes { throw CompanionClientError.bodyTooLarge }
            return data
        } catch let error as CompanionClientError {
            throw error
        } catch {
            if pinTracker.consume() { throw CompanionClientError.certificateMismatch }
            throw error
        }
    }

    // MARK: URLSessionDelegate / URLSessionTaskDelegate

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handle(challenge, completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handle(challenge, completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // Never follow redirects: the companion server does not use them and the pin only covers this endpoint.
        completionHandler(nil)
    }

    private func handle(
        _ challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            pinTracker.recordFailure()
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let der = SecCertificateCopyData(leaf) as Data
        let digest = Data(SHA256.hash(data: der))
        guard Self.constantTimeEquals(digest, pinnedDigest) else {
            pinTracker.recordFailure()
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        // The desktop certificate is self-signed for `lastwave-companion.local`, while the socket
        // connects to a private LAN IP. The SHA-256 pin of the exact DER certificate replaces both
        // chain evaluation and hostname matching (the same trust decision as the Android client).
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    private static func constantTimeEquals(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            difference |= a ^ b
        }
        return difference == 0
    }
}

// MARK: - Companion Client

/// HTTPS client for the LastWave Desktop LAN companion (fixed desktop port 47457), pinned to the
/// certificate fingerprint delivered inside the desktop's pairing QR code.
final class CompanionClient: Sendable {
    static let defaultResponseLimit = 4 * 1024 * 1024
    static let libraryBodyLimit = 16 * 1024 * 1024
    static let libraryPageLimit = 4 * 1024 * 1024
    static let libraryDownloadLimit = 32 * 1024 * 1024
    static let libraryMaxPages = 256
    static let libraryCursorLimit = 1024
    static let libraryTimeout: TimeInterval = 120

    let endpoint: CompanionEndpoint
    private let token: String?
    private let transport: CompanionTransport

    init(endpoint: CompanionEndpoint, token: String? = nil) throws {
        guard let pin = endpoint.pinDigest, pin.count == 32 else {
            throw CompanionClientError.invalidInvite
        }
        self.endpoint = endpoint
        self.token = token
        self.transport = CompanionTransport(pinnedDigest: pin)
    }

    deinit {
        transport.invalidate()
    }

    func invalidate() {
        transport.invalidate()
    }

    private struct PairReply: Decodable {
        let token: String
    }

    // MARK: Endpoints

    func pair(ticket: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["ticket": ticket])
        let data = try await send(method: "POST", route: "pair", body: body, authorized: false)
        let reply = try decode(PairReply.self, from: data)
        guard !reply.token.isEmpty else { throw CompanionClientError.decodingFailed }
        return reply.token
    }

    func snapshot(previous: CompanionSnapshot?) async throws -> CompanionSnapshot {
        var query: [URLQueryItem] = []
        if let previous {
            query.append(URLQueryItem(name: "session", value: previous.session))
            query.append(URLQueryItem(name: "queueVersion", value: String(previous.queueVersion)))
        }
        let data = try await send(method: "GET", route: "state", query: query)
        var next = try decode(CompanionSnapshot.self, from: data)
        if next.queue == nil {
            next.queue = previous?.queue ?? []
        }
        return next
    }

    func suggestions(query: String) async throws -> [CompanionSuggestion] {
        let data = try await send(
            method: "GET",
            route: "suggestions",
            query: [URLQueryItem(name: "q", value: query)]
        )
        return try decode([CompanionSuggestion].self, from: data)
    }

    func search(query: String) async throws -> [CompanionSearchTrack] {
        let data = try await send(
            method: "GET",
            route: "search",
            query: [URLQueryItem(name: "q", value: query)]
        )
        return try decode([CompanionSearchTrack].self, from: data)
    }

    /// `POST /v1/command`; the desktop answers `204 No Content`.
    func sendCommand(body: Data) async throws {
        _ = try await send(method: "POST", route: "command", body: body)
    }

    // MARK: Request Plumbing

    private func send(
        method: String,
        route: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        authorized: Bool = true,
        maxResponseBytes: Int = CompanionClient.defaultResponseLimit,
        timeout: TimeInterval = 12
    ) async throws -> Data {
        guard let url = buildURL(route: route, query: query) else {
            throw CompanionClientError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authorized, let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return try await transport.perform(request, maxResponseBytes: maxResponseBytes)
    }

    private func buildURL(route: String, query: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = endpoint.host
        components.port = endpoint.port
        components.path = "/v1/\(route)"
        if !query.isEmpty {
            components.queryItems = query
        }
        return components.url
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CompanionClientError.decodingFailed
        }
    }
}

// MARK: - Library Sync

extension CompanionClient {
    /// Uploads the phone's library snapshot (split into ≤16 MB batches when needed) and downloads every
    /// page of the desktop's merged snapshot (`POST/GET /v1/library`, opaque cursor paging).
    func syncLibrary(_ local: CompanionLibrarySnapshot) async throws -> CompanionLibrarySnapshot {
        let batches = try Self.uploadBatches(local)
        var firstPage: CompanionLibrarySnapshot?
        var firstPageBytes = 0

        for (index, batch) in batches.enumerated() {
            let isFinalExport = index == batches.count - 1
            let body = try JSONEncoder().encode(batch)
            guard body.count <= Self.libraryBodyLimit else { throw CompanionClientError.libraryTooLarge }
            let query: [URLQueryItem] = isFinalExport
                ? []
                : [URLQueryItem(name: "export", value: "false")]
            let data = try await send(
                method: "POST",
                route: "library",
                query: query,
                body: body,
                maxResponseBytes: Self.libraryBodyLimit,
                timeout: Self.libraryTimeout
            )
            if isFinalExport {
                firstPage = try decode(CompanionLibrarySnapshot.self, from: data)
                firstPageBytes = data.count
            }
        }

        guard let firstPage else { throw CompanionClientError.invalidResponse }
        if firstPage.nextCursor == nil {
            return firstPage
        }
        return try await collectLibraryPages(startingWith: firstPage, firstPageBytes: firstPageBytes)
    }

    private func collectLibraryPages(
        startingWith firstPage: CompanionLibrarySnapshot,
        firstPageBytes: Int
    ) async throws -> CompanionLibrarySnapshot {
        guard firstPageBytes <= Self.libraryDownloadLimit else { throw CompanionClientError.bodyTooLarge }
        var remaining = Self.libraryDownloadLimit - firstPageBytes
        var playlists: [CompanionLibraryPlaylist] = []
        var playlistIndexByID: [String: Int] = [:]
        var likes: [CompanionLibraryTrack] = []
        var history: [CompanionLibraryListen] = []
        var seenCursors = Set<String>()

        func absorb(_ page: CompanionLibrarySnapshot) {
            for playlist in page.playlists {
                if let index = playlistIndexByID[playlist.id] {
                    playlists[index].tracks.append(contentsOf: playlist.tracks)
                } else {
                    playlistIndexByID[playlist.id] = playlists.count
                    playlists.append(playlist)
                }
            }
            likes.append(contentsOf: page.likes)
            history.append(contentsOf: page.history)
        }

        var page = firstPage
        absorb(page)
        var pageCount = 1

        while let cursor = page.nextCursor {
            guard pageCount < Self.libraryMaxPages else { throw CompanionClientError.bodyTooLarge }
            guard !cursor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  cursor.count <= Self.libraryCursorLimit,
                  seenCursors.insert(cursor).inserted else {
                throw CompanionClientError.invalidCursor
            }
            guard remaining > 0 else { throw CompanionClientError.bodyTooLarge }
            let limit = min(Self.libraryPageLimit, remaining)
            let data = try await send(
                method: "GET",
                route: "library",
                query: [URLQueryItem(name: "cursor", value: cursor)],
                maxResponseBytes: limit,
                timeout: Self.libraryTimeout
            )
            remaining -= data.count
            let next = try decode(CompanionLibrarySnapshot.self, from: data)
            absorb(next)
            page = next
            pageCount += 1
        }

        return CompanionLibrarySnapshot(playlists: playlists, likes: likes, history: history)
    }

    /// Splits a snapshot until every batch serializes to ≤ 16 MB, mirroring the desktop/Android upload strategy:
    /// halve the entry list first, and as a last resort split one playlist's tracks across batches.
    private static func uploadBatches(_ snapshot: CompanionLibrarySnapshot) throws -> [CompanionLibrarySnapshot] {
        if let encoded = try? JSONEncoder().encode(snapshot), encoded.count <= libraryBodyLimit {
            return [snapshot]
        }
        let entries = snapshot.playlists.count + snapshot.likes.count + snapshot.history.count
        if entries > 1 {
            let midpoint = entries / 2
            let playlistCut = min(midpoint, snapshot.playlists.count)
            let likeCut = min(midpoint - playlistCut, snapshot.likes.count)
            let historyCut = midpoint - playlistCut - likeCut
            let first = CompanionLibrarySnapshot(
                playlists: Array(snapshot.playlists.prefix(playlistCut)),
                likes: Array(snapshot.likes.prefix(likeCut)),
                history: Array(snapshot.history.prefix(historyCut))
            )
            let second = CompanionLibrarySnapshot(
                playlists: Array(snapshot.playlists.dropFirst(playlistCut)),
                likes: Array(snapshot.likes.dropFirst(likeCut)),
                history: Array(snapshot.history.dropFirst(historyCut))
            )
            return try uploadBatches(first) + uploadBatches(second)
        }
        if let playlist = snapshot.playlists.first, playlist.tracks.count > 1 {
            let midpoint = playlist.tracks.count / 2
            let first = CompanionLibrarySnapshot(playlists: [
                CompanionLibraryPlaylist(
                    id: playlist.id,
                    title: playlist.title,
                    tracks: Array(playlist.tracks.prefix(midpoint))
                )
            ])
            let second = CompanionLibrarySnapshot(playlists: [
                CompanionLibraryPlaylist(
                    id: playlist.id,
                    title: playlist.title,
                    tracks: Array(playlist.tracks.dropFirst(midpoint))
                )
            ])
            return try uploadBatches(first) + uploadBatches(second)
        }
        throw CompanionClientError.libraryTooLarge
    }
}
