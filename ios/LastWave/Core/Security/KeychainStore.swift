import Foundation
import Security

public actor KeychainStore {
    public static let shared = KeychainStore(service: "com.lastwave.ios.credentials")

    private let service: String

    public init(service: String) {
        self.service = service
    }

    public func setString(_ value: String, forKey key: String) throws {
        let data = Data(value.utf8)
        try setData(data, forKey: key)
    }

    public func string(forKey key: String) -> String? {
        guard let data = data(forKey: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setData(_ value: Data, forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = value
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw LastWaveError.unauthorized("Keychain save failed (OSStatus \(status))")
        }
    }

    public func data(forKey key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    public func removeValue(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public enum CredentialKeys {
    public static let spotifyAccessToken = "spotify.access_token"
    public static let spotifyRefreshToken = "spotify.refresh_token"
    public static let spotifyTokenExpiry = "spotify.token_expiry"
    public static let spotifySpDcCookie = "spotify.sp_dc"
    public static let youtubeCookie = "ytm.cookie"
    public static let youtubeAuthUser = "ytm.auth_user"
    public static let youtubeSapisid = "ytm.sapisid"
    public static let lastFmSessionKey = "lastfm.session_key"
    public static let lastFmUsername = "lastfm.username"
    public static let discordToken = "discord.token"
}
