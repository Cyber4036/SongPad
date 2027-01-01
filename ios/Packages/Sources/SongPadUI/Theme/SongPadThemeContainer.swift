import SwiftUI

/// Root theme container applying `SemanticColors`, `ThemeVariant`, `.preferredColorScheme`, and `.tint`.
public struct SongPadThemeContainer<Content: View>: View {
    @Environment(\.colorScheme) private var systemColorScheme

    private let preference: ThemePreference
    private let explicitVariant: ThemeVariant?
    @ViewBuilder private let content: Content

    public init(
        preference: ThemePreference = ThemePreference(),
        @ViewBuilder content: () -> Content
    ) {
        self.preference = preference
        self.explicitVariant = nil
        self.content = content()
    }

    public init(
        variant: ThemeVariant,
        @ViewBuilder content: () -> Content
    ) {
        self.preference = ThemePreference(
            personality: variant.personality,
            mode: variant.isDark ? .dark : .light
        )
        self.explicitVariant = variant
        self.content = content()
    }

    private var resolvedVariant: ThemeVariant {
        if let explicitVariant {
            return explicitVariant
        }
        return preference.resolve(systemDark: systemColorScheme == .dark)
    }

    private var preferredScheme: ColorScheme? {
        if let explicitVariant {
            return explicitVariant.isDark ? .dark : .light
        }
        switch preference.mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var body: some View {
        let variant = resolvedVariant
        let colors = SemanticColors.forVariant(variant)
        content
            .environment(\.semanticColors, colors)
            .environment(\.themeVariant, variant)
            .preferredColorScheme(preferredScheme)
            .tint(colors.accent)
    }
}
