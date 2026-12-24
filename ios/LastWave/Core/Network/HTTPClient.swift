import CryptoKit
import Foundation

public struct HTTPResponse: Sendable {
    public let data: Data
    public let statusCode: Int
    public let headers: [String: String]

    public var isSuccess: Bool { (200...299).contains(statusCode) }
}

public actor HTTPClient {
    public static let shared = HTTPClient()

    /// Bounded googlevideo range size (<= 512 KB) to prevent mid-stream HTTP 403 disconnects.
    public static let youtubeRangeChunkBytes = 512 * 1024

    private let session: URLSession

    public init(timeoutInterval: TimeInterval = 12) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = max(timeoutInterval * 2.5, 30)
        config.httpMaximumConnectionsPerHost = 8
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    public func send(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if let timeout { request.timeoutInterval = timeout }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        do {
            let (data, rawResponse) = try await session.data(for: request)
            guard let http = rawResponse as? HTTPURLResponse else {
                throw LastWaveError.networkFailure("Non-HTTP response for \(url.host ?? url.absoluteString)")
            }
            var lowerHeaders: [String: String] = [:]
            for (k, v) in http.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    lowerHeaders[ks.lowercased()] = vs
                }
            }
            return HTTPResponse(data: data, statusCode: http.statusCode, headers: lowerHeaders)
        } catch is CancellationError {
            throw LastWaveError.cancelled
        } catch let error as LastWaveError {
            throw error
        } catch {
            throw LastWaveError.networkFailure(error.localizedDescription)
        }
    }

    public func getJSON<T: Decodable>(
        url: URL,
        headers: [String: String] = [:],
        decoder: JSONDecoder = JSONDecoder(),
        timeout: TimeInterval? = nil
    ) async throws -> T {
        let response = try await send(url: url, headers: headers, timeout: timeout)
        guard response.isSuccess else {
            let message = String(data: response.data.prefix(240), encoding: .utf8) ?? ""
            throw LastWaveError.httpError(statusCode: response.statusCode, message: message)
        }
        do {
            return try decoder.decode(T.self, from: response.data)
        } catch {
            throw LastWaveError.decodingFailure(error.localizedDescription)
        }
    }

    public func postJSON<Body: Encodable, Response: Decodable>(
        url: URL,
        body: Body,
        headers: [String: String] = [:],
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> Response {
        var allHeaders = headers
        if allHeaders["Content-Type"] == nil {
            allHeaders["Content-Type"] = "application/json"
        }
        let encoded = try JSONEncoder().encode(body)
        let response = try await send(url: url, method: "POST", headers: allHeaders, body: encoded)
        guard response.isSuccess else {
            let message = String(data: response.data.prefix(240), encoding: .utf8) ?? ""
            throw LastWaveError.httpError(statusCode: response.statusCode, message: message)
        }
        do {
            return try decoder.decode(Response.self, from: response.data)
        } catch {
            throw LastWaveError.decodingFailure(error.localizedDescription)
        }
    }

    /// Downloads a remote media file in bounded byte ranges (<= 512 KB) to satisfy YouTube CDN rules.
    public func downloadChunked(
        url: URL,
        to destinationURL: URL,
        headers: [String: String] = [:],
        chunkBytes: Int = HTTPClient.youtubeRangeChunkBytes
    ) async throws -> URL {
        let safeChunk = max(65_536, min(chunkBytes, Self.youtubeRangeChunkBytes))
        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        fm.createFile(atPath: destinationURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        var offset: Int64 = 0
        var totalLength: Int64?

        while true {
            try Task.checkCancellation()
            let end = offset + Int64(safeChunk) - 1
            var rangeHeaders = headers
            rangeHeaders["Range"] = "bytes=\(offset)-\(end)"
            let response = try await send(url: url, headers: rangeHeaders, timeout: 20)
            guard (200...299).contains(response.statusCode) || response.statusCode == 206 else {
                throw LastWaveError.httpError(statusCode: response.statusCode, message: "Chunked download failed")
            }
            if response.data.isEmpty { break }
            try handle.write(contentsOf: response.data)
            offset += Int64(response.data.count)

            if response.statusCode == 200 {
                break
            }
            if let contentRange = response.headers["content-range"],
               let slashIndex = contentRange.lastIndex(of: "/"),
               let parsedTotal = Int64(contentRange[contentRange.index(after: slashIndex)...]) {
                totalLength = parsedTotal
            }
            if let totalLength, offset >= totalLength {
                break
            }
            if response.data.count < safeChunk && totalLength == nil {
                break
            }
        }
        return destinationURL
    }
}

public enum CryptoHelpers {
    public static func sha1Hex(_ input: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func md5Hex(_ input: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Base64URL(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return Data(digest)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func generateCodeVerifier(byteCount: Int = 64) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func sapisidHashHeader(sapisid: String, origin: String = "https://music.youtube.com") -> String {
        let timestamp = Int64(Date().timeIntervalSince1970)
        let hash = sha1Hex("\(timestamp) \(sapisid) \(origin)")
        return "SAPISIDHASH \(timestamp)_\(hash)"
    }
}
