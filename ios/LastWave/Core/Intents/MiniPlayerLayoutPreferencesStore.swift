import Foundation
import Observation

public enum MiniPlayerPlacement: String, Codable, Sendable, CaseIterable, Equatable, Hashable, Identifiable {
    case bottom
    case leadingEdge
    case trailingEdge
    case floatingCircle

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bottom: return "Bottom Bar"
        case .leadingEdge: return "Left Side"
        case .trailingEdge: return "Right Side"
        case .floatingCircle: return "Floating Circle"
        }
    }

    public var detail: String {
        switch self {
        case .bottom: return "Classic floating player bar above the tab dock."
        case .leadingEdge: return "Compact vertical pill docked along the left edge."
        case .trailingEdge: return "Compact vertical pill docked along the right edge."
        case .floatingCircle: return "Draggable mini artwork circle with progress ring."
        }
    }

    public var systemImage: String {
        switch self {
        case .bottom: return "dock.rectangle"
        case .leadingEdge: return "sidebar.left"
        case .trailingEdge: return "sidebar.right"
        case .floatingCircle: return "circle.circle"
        }
    }
}

public enum MiniPlayerEdge: String, Codable, Sendable, CaseIterable, Equatable, Hashable {
    case leading
    case trailing
}

public struct MiniPlayerLayoutConfig: Codable, Sendable, Equatable, Hashable {
    public var placement: MiniPlayerPlacement
    public var circleEdge: MiniPlayerEdge
    public var circleVerticalFraction: Double
    public var showProgressRing: Bool
    public var showSideControls: Bool
    public var autoCollapseOnScroll: Bool

    public static let `default` = MiniPlayerLayoutConfig(
        placement: .bottom,
        circleEdge: .trailing,
        circleVerticalFraction: 0.78,
        showProgressRing: true,
        showSideControls: true,
        autoCollapseOnScroll: false
    )

    public init(
        placement: MiniPlayerPlacement = .bottom,
        circleEdge: MiniPlayerEdge = .trailing,
        circleVerticalFraction: Double = 0.78,
        showProgressRing: Bool = true,
        showSideControls: Bool = true,
        autoCollapseOnScroll: Bool = false
    ) {
        self.placement = placement
        self.circleEdge = circleEdge
        self.circleVerticalFraction = min(max(circleVerticalFraction, 0.16), 0.84)
        self.showProgressRing = showProgressRing
        self.showSideControls = showSideControls
        self.autoCollapseOnScroll = autoCollapseOnScroll
    }
}

@MainActor
@Observable
public final class MiniPlayerLayoutPreferencesStore {
    public static let shared = MiniPlayerLayoutPreferencesStore()
    public static let storageKey = "lastwave.mini_player_layout.v1"

    public var config: MiniPlayerLayoutConfig {
        didSet {
            let clamped = min(max(config.circleVerticalFraction, 0.16), 0.84)
            if config.circleVerticalFraction != clamped {
                config.circleVerticalFraction = clamped
                return
            }
            guard config != oldValue else { return }
            persist()
        }
    }

    public init() {
        if let data = AppGroupSync.shared.defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(MiniPlayerLayoutConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = .default
        }
    }

    public func setPlacement(_ placement: MiniPlayerPlacement) {
        config.placement = placement
    }

    public func updateCirclePosition(edge: MiniPlayerEdge, verticalFraction: Double) {
        var next = config
        next.circleEdge = edge
        next.circleVerticalFraction = min(max(verticalFraction, 0.16), 0.84)
        config = next
    }

    public func reset() {
        config = .default
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        AppGroupSync.shared.defaults.set(data, forKey: Self.storageKey)
    }
}