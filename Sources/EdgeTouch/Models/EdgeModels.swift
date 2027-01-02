import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Edge Zone

public enum EdgeZone: String, CaseIterable, Identifiable, Codable, Sendable {
    case right
    case left
    case top
    case bottom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .right: return L10n.string("edge.right.title")
        case .left: return L10n.string("edge.left.title")
        case .top: return L10n.string("edge.top.title")
        case .bottom: return L10n.string("edge.bottom.title")
        }
    }

    public var shortEdgeLabel: String {
        switch self {
        case .right: return L10n.string("edge.right.label")
        case .left: return L10n.string("edge.left.label")
        case .top: return L10n.string("edge.top.label")
        case .bottom: return L10n.string("edge.bottom.label")
        }
    }

    public var menuTitle: String {
        L10n.format("edge.menu_format", shortEdgeLabel, title)
    }

    public var isVertical: Bool {
        switch self {
        case .left, .right: return true
        case .top, .bottom: return false
        }
    }

    public var defaultSymbolName: String {
        switch self {
        case .right: return "speaker.wave.3.fill"
        case .left: return "sun.max.fill"
        case .top: return "light.max"
        case .bottom: return "forward.fill"
        }
    }

    public var accentColor: Color {
        switch self {
        case .right: return Color(red: 0.204, green: 0.780, blue: 0.349)  // #34C759
        case .left: return Color(red: 0.039, green: 0.518, blue: 1.000)   // #0A84FF
        case .top: return Color(red: 1.000, green: 0.722, blue: 0.000)    // #FFB800
        case .bottom: return Color(red: 0.749, green: 0.353, blue: 0.949) // #BF5AF2
        }
    }
}

// MARK: - HUD Position

public enum HUDPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case matchingEdge
    case bottomCenter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .matchingEdge: return L10n.string("hud.position.matching_edge")
        case .bottomCenter: return L10n.string("hud.position.bottom_center")
        }
    }
}

// MARK: - Thread-safe Gesture Config Snapshot

public struct GestureConfiguration: Sendable, Equatable {
    public var isEnabled: Bool
    public var isSleepMode: Bool
    public var rightEdgeEnabled: Bool
    public var leftEdgeEnabled: Bool
    public var topEdgeEnabled: Bool
    public var bottomEdgeEnabled: Bool
    public var edgeThickness: Float
    public var sensitivity: Float
    public var invertDirection: Bool
    public var suppressCursor: Bool

    public init(
        isEnabled: Bool = true,
        isSleepMode: Bool = false,
        rightEdgeEnabled: Bool = true,
        leftEdgeEnabled: Bool = true,
        topEdgeEnabled: Bool = true,
        bottomEdgeEnabled: Bool = true,
        edgeThickness: Float = 0.12,
        sensitivity: Float = 1.0,
        invertDirection: Bool = false,
        suppressCursor: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.isSleepMode = isSleepMode
        self.rightEdgeEnabled = rightEdgeEnabled
        self.leftEdgeEnabled = leftEdgeEnabled
        self.topEdgeEnabled = topEdgeEnabled
        self.bottomEdgeEnabled = bottomEdgeEnabled
        self.edgeThickness = min(max(edgeThickness, 0.08), 0.18)
        self.sensitivity = min(max(sensitivity, 0.5), 2.5)
        self.invertDirection = invertDirection
        self.suppressCursor = suppressCursor
    }

    public func isZoneEnabled(_ zone: EdgeZone) -> Bool {
        switch zone {
        case .right: return rightEdgeEnabled
        case .left: return leftEdgeEnabled
        case .top: return topEdgeEnabled
        case .bottom: return bottomEdgeEnabled
        }
    }
}

// MARK: - HUD Display State

public struct HUDDisplayState: Equatable, Sendable {
    public var zone: EdgeZone
    public var value: Float
    public var displayText: String
    public var subtitle: String?
    public var symbolName: String
    public var isScrubbingForward: Bool
    public var isUnavailable: Bool

    public init(
        zone: EdgeZone,
        value: Float,
        displayText: String,
        subtitle: String? = nil,
        symbolName: String,
        isScrubbingForward: Bool = true,
        isUnavailable: Bool = false
    ) {
        self.zone = zone
        self.value = min(max(value, 0.0), 1.0)
        self.displayText = displayText
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.isScrubbingForward = isScrubbingForward
        self.isUnavailable = isUnavailable
    }
}

// MARK: - Launch at Login First-Launch Helper

public enum LaunchAtLoginManager {
    public static let initializedDefaultsKey = "hasInitializedLaunchAtLoginDefaults"

    @discardableResult
    public static func initializeDefaultIfNeeded(
        defaults: UserDefaults = .standard,
        register: () throws -> Void = { try SMAppService.mainApp.register() }
    ) -> Bool {
        if defaults.bool(forKey: initializedDefaultsKey) {
            return false
        }
        defaults.set(true, forKey: initializedDefaultsKey)
        try? register()
        return true
    }

    public static func markUserConfigured(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: initializedDefaultsKey)
    }
}

// MARK: - App Settings Store

@MainActor
public final class AppSettings: ObservableObject {
    public static let builtInUpdateFeedURL = "https://raw.githubusercontent.com/gozutokalperen/EdgeTouch/main/appcast.xml"
    private static let legacyUpdateFeedURL = "https://github.com/gozutokalperen/EdgeTouch/releases/latest/download/appcast.json"

    public static var defaultUpdateFeedURL: String {
        if let raw = Bundle.main.infoDictionary?["SUFeedURL"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return builtInUpdateFeedURL
    }

    private enum Keys {
        static let isEnabled = "EdgeTouch.isEnabled"
        static let rightEdgeEnabled = "EdgeTouch.rightEdgeEnabled"
        static let leftEdgeEnabled = "EdgeTouch.leftEdgeEnabled"
        static let topEdgeEnabled = "EdgeTouch.topEdgeEnabled"
        static let bottomEdgeEnabled = "EdgeTouch.bottomEdgeEnabled"
        static let edgeThickness = "EdgeTouch.edgeThickness"
        static let sensitivity = "EdgeTouch.sensitivity"
        static let invertDirection = "EdgeTouch.invertDirection"
        static let suppressCursor = "EdgeTouch.suppressCursor"
        static let hudPosition = "EdgeTouch.hudPosition"
        static let autoCheckForUpdates = "EdgeTouch.autoCheckForUpdates"
        static let autoInstallUpdates = "EdgeTouch.autoInstallUpdates"
        static let updateFeedURL = "EdgeTouch.updateFeedURL"
    }

    private let defaults: UserDefaults
    public var onChange: ((GestureConfiguration) -> Void)?
    public var onSleepModeChange: ((Bool) -> Void)?
    public var onUpdateSettingsChange: (() -> Void)?

    @Published public var isEnabled: Bool {
        didSet { persistAndNotify(Keys.isEnabled, isEnabled) }
    }
    @Published public var isSleepMode: Bool = false {
        didSet {
            guard oldValue != isSleepMode else { return }
            onChange?(snapshot())
            onSleepModeChange?(isSleepMode)
        }
    }
    @Published public var rightEdgeEnabled: Bool {
        didSet { persistAndNotify(Keys.rightEdgeEnabled, rightEdgeEnabled) }
    }
    @Published public var leftEdgeEnabled: Bool {
        didSet { persistAndNotify(Keys.leftEdgeEnabled, leftEdgeEnabled) }
    }
    @Published public var topEdgeEnabled: Bool {
        didSet { persistAndNotify(Keys.topEdgeEnabled, topEdgeEnabled) }
    }
    @Published public var bottomEdgeEnabled: Bool {
        didSet { persistAndNotify(Keys.bottomEdgeEnabled, bottomEdgeEnabled) }
    }
    @Published public var edgeThickness: Double {
        didSet {
            let clamped = min(max(edgeThickness, 0.08), 0.18)
            if clamped != edgeThickness {
                edgeThickness = clamped
                return
            }
            persistAndNotify(Keys.edgeThickness, clamped)
        }
    }
    @Published public var sensitivity: Double {
        didSet {
            let clamped = min(max(sensitivity, 0.5), 2.5)
            if clamped != sensitivity {
                sensitivity = clamped
                return
            }
            persistAndNotify(Keys.sensitivity, clamped)
        }
    }
    @Published public var invertDirection: Bool {
        didSet { persistAndNotify(Keys.invertDirection, invertDirection) }
    }
    @Published public var suppressCursor: Bool {
        didSet { persistAndNotify(Keys.suppressCursor, suppressCursor) }
    }
    @Published public var hudPosition: HUDPosition {
        didSet { persistAndNotify(Keys.hudPosition, hudPosition.rawValue) }
    }
    @Published public var autoCheckForUpdates: Bool {
        didSet { persistUpdateSetting(Keys.autoCheckForUpdates, autoCheckForUpdates) }
    }
    @Published public var autoInstallUpdates: Bool {
        didSet { persistUpdateSetting(Keys.autoInstallUpdates, autoInstallUpdates) }
    }
    @Published public var updateFeedURL: String {
        didSet { persistUpdateSetting(Keys.updateFeedURL, updateFeedURL) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.rightEdgeEnabled = defaults.object(forKey: Keys.rightEdgeEnabled) as? Bool ?? true
        self.leftEdgeEnabled = defaults.object(forKey: Keys.leftEdgeEnabled) as? Bool ?? true
        self.topEdgeEnabled = defaults.object(forKey: Keys.topEdgeEnabled) as? Bool ?? true
        self.bottomEdgeEnabled = defaults.object(forKey: Keys.bottomEdgeEnabled) as? Bool ?? true

        let storedThickness = defaults.object(forKey: Keys.edgeThickness) as? Double ?? 0.12
        self.edgeThickness = min(max(storedThickness, 0.08), 0.18)

        let storedSensitivity = defaults.object(forKey: Keys.sensitivity) as? Double ?? 1.0
        self.sensitivity = min(max(storedSensitivity, 0.5), 2.5)

        self.invertDirection = defaults.object(forKey: Keys.invertDirection) as? Bool ?? false
        self.suppressCursor = defaults.object(forKey: Keys.suppressCursor) as? Bool ?? true

        if let rawHUD = defaults.string(forKey: Keys.hudPosition),
           let parsedHUD = HUDPosition(rawValue: rawHUD) {
            self.hudPosition = parsedHUD
        } else {
            self.hudPosition = .matchingEdge
        }

        self.autoCheckForUpdates = defaults.object(forKey: Keys.autoCheckForUpdates) as? Bool ?? true
        self.autoInstallUpdates = defaults.object(forKey: Keys.autoInstallUpdates) as? Bool ?? true

        let resolvedDefaultFeed = Self.defaultUpdateFeedURL
        if let storedFeed = defaults.string(forKey: Keys.updateFeedURL)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !storedFeed.isEmpty,
           storedFeed != Self.legacyUpdateFeedURL {
            self.updateFeedURL = storedFeed
        } else {
            self.updateFeedURL = resolvedDefaultFeed
            defaults.set(resolvedDefaultFeed, forKey: Keys.updateFeedURL)
        }
    }

    public func resetUpdateFeedURLToDefault() {
        updateFeedURL = Self.defaultUpdateFeedURL
    }

    public func isZoneEnabled(_ zone: EdgeZone) -> Bool {
        switch zone {
        case .right: return rightEdgeEnabled
        case .left: return leftEdgeEnabled
        case .top: return topEdgeEnabled
        case .bottom: return bottomEdgeEnabled
        }
    }

    public func toggleZone(_ zone: EdgeZone) {
        switch zone {
        case .right: rightEdgeEnabled.toggle()
        case .left: leftEdgeEnabled.toggle()
        case .top: topEdgeEnabled.toggle()
        case .bottom: bottomEdgeEnabled.toggle()
        }
    }

    public func snapshot() -> GestureConfiguration {
        GestureConfiguration(
            isEnabled: isEnabled,
            isSleepMode: isSleepMode,
            rightEdgeEnabled: rightEdgeEnabled,
            leftEdgeEnabled: leftEdgeEnabled,
            topEdgeEnabled: topEdgeEnabled,
            bottomEdgeEnabled: bottomEdgeEnabled,
            edgeThickness: Float(edgeThickness),
            sensitivity: Float(sensitivity),
            invertDirection: invertDirection,
            suppressCursor: suppressCursor
        )
    }

    private func persistAndNotify(_ key: String, _ value: Any) {
        defaults.set(value, forKey: key)
        onChange?(snapshot())
    }

    private func persistUpdateSetting(_ key: String, _ value: Any) {
        defaults.set(value, forKey: key)
        onUpdateSettingsChange?()
    }
}
