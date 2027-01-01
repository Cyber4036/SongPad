import Foundation

/// Four themes from two personalities. One theme architecture, not four designs.
public enum ThemeVariant: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
    case songPadLight = "SONGPAD_LIGHT"
    case songPadDark = "SONGPAD_DARK"
    case melodyLight = "MELODY_LIGHT"
    case melodyDark = "MELODY_DARK"

    public enum Personality: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
        case songPad = "SONGPAD"
        case melodyStudio = "MELODY_STUDIO"

        public var displayName: String {
            switch self {
            case .songPad: return "SongPad"
            case .melodyStudio: return "MelodyStudio"
            }
        }
    }

    public var personality: Personality {
        switch self {
        case .songPadLight, .songPadDark: return .songPad
        case .melodyLight, .melodyDark: return .melodyStudio
        }
    }

    public var isDark: Bool {
        switch self {
        case .songPadDark, .melodyDark: return true
        case .songPadLight, .melodyLight: return false
        }
    }

    public var displayName: String {
        switch self {
        case .songPadLight: return "SongPad Light"
        case .songPadDark: return "SongPad Dark"
        case .melodyLight: return "MelodyStudio Light"
        case .melodyDark: return "MelodyStudio Dark"
        }
    }

    public static func of(personality: Personality, dark: Bool) -> ThemeVariant {
        switch (personality, dark) {
        case (.songPad, false): return .songPadLight
        case (.songPad, true): return .songPadDark
        case (.melodyStudio, false): return .melodyLight
        case (.melodyStudio, true): return .melodyDark
        }
    }

    public static func fromName(_ name: String?) -> ThemeVariant? {
        guard let name else { return nil }
        return ThemeVariant(rawValue: name)
    }
}

public enum ThemeMode: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// Independent persisted pair of `ThemeVariant.Personality` (Style) and `ThemeMode` (Theme).
/// Encoded backward-compatibly in the `theme_variant` string preference so changing Theme never
/// resets Style and changing Style never resets Theme.
public struct ThemePreference: Sendable, Equatable, Hashable, Codable {
    public var personality: ThemeVariant.Personality
    public var mode: ThemeMode

    public init(
        personality: ThemeVariant.Personality = .songPad,
        mode: ThemeMode = .system
    ) {
        self.personality = personality
        self.mode = mode
    }

    public func resolve(systemDark: Bool) -> ThemeVariant {
        switch mode {
        case .system: return ThemeVariant.of(personality: personality, dark: systemDark)
        case .light: return ThemeVariant.of(personality: personality, dark: false)
        case .dark: return ThemeVariant.of(personality: personality, dark: true)
        }
    }

    public func toStorageValue() -> String {
        switch mode {
        case .system:
            return personality == .melodyStudio ? "MELODY_SYSTEM" : "SONGPAD_SYSTEM"
        case .light:
            return ThemeVariant.of(personality: personality, dark: false).rawValue
        case .dark:
            return ThemeVariant.of(personality: personality, dark: true).rawValue
        }
    }

    public static func fromStorageValue(_ value: String?) -> ThemePreference {
        switch value {
        case "SONGPAD_LIGHT":
            return ThemePreference(personality: .songPad, mode: .light)
        case "SONGPAD_DARK":
            return ThemePreference(personality: .songPad, mode: .dark)
        case "SONGPAD_SYSTEM":
            return ThemePreference(personality: .songPad, mode: .system)
        case "MELODY_LIGHT":
            return ThemePreference(personality: .melodyStudio, mode: .light)
        case "MELODY_DARK":
            return ThemePreference(personality: .melodyStudio, mode: .dark)
        case "MELODY_SYSTEM":
            return ThemePreference(personality: .melodyStudio, mode: .system)
        default:
            return ThemePreference(personality: .songPad, mode: .system)
        }
    }
}
