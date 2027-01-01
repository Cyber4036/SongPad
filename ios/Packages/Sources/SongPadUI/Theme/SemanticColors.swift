import SwiftUI

/// Layer 2: semantic roles. This is the ONLY color vocabulary components may use.
/// Contract roles — `bg`, `surface`, `text`, `accent`, `accent2`, `record`, `divider` — match
/// `SPEC.md` §2.5 / `AGENTS.md` §7 verbatim.
public struct SemanticColors: Sendable, Equatable {
    /// Deterministic sRGB token values backing `SemanticColors` for unit assertions without UIKit pixel reads.
    public struct RawTokens: Sendable, Equatable, Hashable {
        public let bg: RGBA
        public let surface: RGBA
        public let surfaceVariant: RGBA
        public let text: RGBA
        public let textSecondary: RGBA
        public let textTertiary: RGBA
        public let accent: RGBA
        public let onAccent: RGBA
        public let accentSoft: RGBA
        public let accent2: RGBA
        public let accent2Soft: RGBA
        public let record: RGBA
        public let recordSoft: RGBA
        public let divider: RGBA
        public let success: RGBA
        public let warning: RGBA
        public let destructive: RGBA
        public let glassFill: RGBA
        public let glassStroke: RGBA
        public let isDark: Bool
        public let accent100: RGBA
        public let accent200: RGBA
        public let accent700: RGBA
        public let accent800: RGBA
        public let accent2_100: RGBA
        public let accent2_800: RGBA
        public let neutral100: RGBA
        public let neutral800: RGBA
        public let neutral900: RGBA
    }

    public let raw: RawTokens

    public var bg: Color { raw.bg.color }
    public var surface: Color { raw.surface.color }
    public var surfaceVariant: Color { raw.surfaceVariant.color }
    public var text: Color { raw.text.color }
    public var textSecondary: Color { raw.textSecondary.color }
    public var textTertiary: Color { raw.textTertiary.color }
    public var accent: Color { raw.accent.color }
    public var onAccent: Color { raw.onAccent.color }
    public var accentSoft: Color { raw.accentSoft.color }
    public var accent2: Color { raw.accent2.color }
    public var accent2Soft: Color { raw.accent2Soft.color }
    public var record: Color { raw.record.color }
    public var recordSoft: Color { raw.recordSoft.color }
    public var divider: Color { raw.divider.color }
    public var success: Color { raw.success.color }
    public var warning: Color { raw.warning.color }
    public var destructive: Color { raw.destructive.color }
    public var glassFill: Color { raw.glassFill.color }
    public var glassStroke: Color { raw.glassStroke.color }
    public var isDark: Bool { raw.isDark }
    public var accent100: Color { raw.accent100.color }
    public var accent200: Color { raw.accent200.color }
    public var accent700: Color { raw.accent700.color }
    public var accent800: Color { raw.accent800.color }
    public var accent2_100: Color { raw.accent2_100.color }
    public var accent2_800: Color { raw.accent2_800.color }
    public var neutral100: Color { raw.neutral100.color }
    public var neutral800: Color { raw.neutral800.color }
    public var neutral900: Color { raw.neutral900.color }

    public static let songPadLight = SemanticColors.forVariant(.songPadLight)
    public static let songPadDark = SemanticColors.forVariant(.songPadDark)
    public static let melodyLight = SemanticColors.forVariant(.melodyLight)
    public static let melodyDark = SemanticColors.forVariant(.melodyDark)

    public static func forVariant(_ variant: ThemeVariant) -> SemanticColors {
        switch variant {
        case .songPadLight: return build(Palette.songPadLight, isDark: false)
        case .songPadDark: return build(Palette.songPadDark, isDark: true)
        case .melodyLight: return build(Palette.melodyLight, isDark: false)
        case .melodyDark: return build(Palette.melodyDark, isDark: true)
        }
    }

    private static func build(_ spec: Palette.Spec, isDark: Bool) -> SemanticColors {
        let accent = spec.accent.base
        let accent2 = spec.accent2.base
        let onAccent = Oklch.fromRGBA(accent).l > 0.68
            ? RGBA(hex: 0x1A1410)
            : RGBA(hex: 0xFFFFFF)

        let raw = RawTokens(
            bg: spec.bg,
            surface: spec.surface,
            surfaceVariant: spec.neutral.c200,
            text: spec.text,
            textSecondary: spec.neutral.c600,
            textTertiary: spec.neutral.c400,
            accent: accent,
            onAccent: onAccent,
            accentSoft: Tone.soft(accent, alpha: 0.18),
            accent2: accent2,
            accent2Soft: Tone.soft(accent2, alpha: 0.22),
            record: spec.record,
            recordSoft: Tone.soft(spec.record, alpha: isDark ? 0.34 : 0.26),
            divider: spec.dividerBase.withAlpha(spec.dividerAlpha),
            success: Tone.muted(Palette.success, isDark: isDark),
            warning: Tone.muted(Palette.warning, isDark: isDark),
            destructive: Tone.muted(Palette.destructive, isDark: isDark),
            glassFill: spec.surface.withAlpha(isDark ? 0.76 : 0.82),
            glassStroke: spec.dividerBase.withAlpha(spec.dividerAlpha),
            isDark: isDark,
            accent100: spec.accent.c100,
            accent200: spec.accent.c200,
            accent700: spec.accent.c700,
            accent800: spec.accent.c800,
            accent2_100: spec.accent2.c100,
            accent2_800: spec.accent2.c800,
            neutral100: spec.neutral.c100,
            neutral800: spec.neutral.c800,
            neutral900: isDark ? RGBA(hex: 0x1E1B18) : spec.neutral.c900
        )
        return SemanticColors(raw: raw)
    }
}

extension EnvironmentValues {
    @Entry public var semanticColors: SemanticColors = SemanticColors.songPadLight
    @Entry public var themeVariant: ThemeVariant = .songPadLight
}
