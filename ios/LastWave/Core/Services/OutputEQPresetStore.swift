import Foundation
import Observation

public struct SavedEQProfile: Codable, Sendable, Equatable, Identifiable {
    public var id: String { routeKey }
    public let routeKey: String
    public let displayName: String
    public let bands: [EQBand]
    public let preampDb: Float
    public let enabled: Bool
    public let updatedAt: Date

    public init(
        routeKey: String,
        displayName: String,
        bands: [EQBand],
        preampDb: Float,
        enabled: Bool,
        updatedAt: Date = Date()
    ) {
        self.routeKey = routeKey
        self.displayName = displayName
        self.bands = bands
        self.preampDb = preampDb
        self.enabled = enabled
        self.updatedAt = updatedAt
    }
}

@MainActor
@Observable
public final class OutputEQPresetStore {
    public static let shared = OutputEQPresetStore()

    private static let profilesKey = "audio.output_eq_profiles.v1"
    private static let autoApplyKey = "audio.output_eq_auto_apply.v1"

    public var autoApplyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoApplyEnabled, forKey: Self.autoApplyKey)
        }
    }

    public private(set) var profilesByKey: [String: SavedEQProfile] = [:]

    public var allProfiles: [SavedEQProfile] {
        profilesByKey.values.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    public init() {
        if UserDefaults.standard.object(forKey: Self.autoApplyKey) != nil {
            self.autoApplyEnabled = UserDefaults.standard.bool(forKey: Self.autoApplyKey)
        } else {
            self.autoApplyEnabled = true
        }
        if let data = UserDefaults.standard.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([String: SavedEQProfile].self, from: data) {
            self.profilesByKey = decoded
        }
    }

    public static func routeKey(for route: AudioOutputRoute) -> String {
        "\(route.portType.lowercased())::\(route.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    public func profile(for route: AudioOutputRoute) -> SavedEQProfile? {
        profilesByKey[Self.routeKey(for: route)]
    }

    public func saveProfile(
        for route: AudioOutputRoute,
        bands: [EQBand],
        preampDb: Float,
        enabled: Bool
    ) {
        let key = Self.routeKey(for: route)
        profilesByKey[key] = SavedEQProfile(
            routeKey: key,
            displayName: route.name,
            bands: bands,
            preampDb: preampDb,
            enabled: enabled
        )
        persist()
    }

    public func removeProfile(routeKey: String) {
        profilesByKey.removeValue(forKey: routeKey)
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(profilesByKey) else { return }
        UserDefaults.standard.set(data, forKey: Self.profilesKey)
    }
}