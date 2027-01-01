import SwiftUI

public struct PrimaryButton: View {
    @Environment(\.semanticColors) private var colors

    private let title: String
    private let systemImage: String?
    private let compact: Bool
    private let isEnabled: Bool
    private let fullWidth: Bool
    private let action: () -> Void

    public init(
        _ title: String,
        systemImage: String? = nil,
        compact: Bool = false,
        enabled: Bool = true,
        fullWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.compact = compact
        self.isEnabled = enabled
        self.fullWidth = fullWidth
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 13 : 15, weight: .medium))
                }
                Text(title)
                    .font(SongPadFonts.heading(size: compact ? 12.5 : 14, relativeTo: .callout))
            }
            .foregroundStyle(isEnabled ? colors.bg : colors.textTertiary)
            .padding(.horizontal, compact ? 14 : 18)
            .padding(.vertical, compact ? 7 : 10)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minHeight: compact ? 36 : Dimens.minTouchTarget)
            .background(isEnabled ? colors.accent : colors.accentSoft, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

public struct SecondaryButton: View {
    @Environment(\.semanticColors) private var colors

    private let title: String
    private let systemImage: String?
    private let destructive: Bool
    private let compact: Bool
    private let isEnabled: Bool
    private let action: () -> Void

    public init(
        _ title: String,
        systemImage: String? = nil,
        destructive: Bool = false,
        compact: Bool = false,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.destructive = destructive
        self.compact = compact
        self.isEnabled = enabled
        self.action = action
    }

    public var body: some View {
        let fg: Color = !isEnabled ? colors.textTertiary : (destructive ? colors.destructive : colors.text)
        let border: Color = destructive ? colors.destructive.opacity(0.5) : colors.divider

        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 13 : 14, weight: .medium))
                }
                Text(title)
                    .font(SongPadFonts.heading(size: compact ? 12.5 : 14, relativeTo: .callout))
            }
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 13 : 16)
            .padding(.vertical, compact ? 6 : 9)
            .frame(minHeight: compact ? 34 : Dimens.minTouchTarget)
            .overlay {
                Capsule().strokeBorder(border, lineWidth: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

public enum IconActionStyle: Sendable, Equatable {
    case plain
    case filled
    case outlined
    case accentFilled
}

/// Circular icon action enforcing the 48pt minimum touch target.
public struct IconAction: View {
    @Environment(\.semanticColors) private var colors

    private let systemImage: String
    private let accessibilityLabelText: String
    private let style: IconActionStyle
    private let tint: Color?
    private let isEnabled: Bool
    private let action: () -> Void

    public init(
        systemImage: String,
        accessibilityLabel: String,
        style: IconActionStyle = .plain,
        tint: Color? = nil,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.accessibilityLabelText = accessibilityLabel
        self.style = style
        self.tint = tint
        self.isEnabled = enabled
        self.action = action
    }

    public var body: some View {
        let iconTint: Color = {
            if !isEnabled { return colors.textTertiary }
            if style == .accentFilled { return colors.bg }
            return tint ?? colors.text
        }()

        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(iconTint)
                .frame(width: 36, height: 36)
                .background(backgroundColor, in: Circle())
                .overlay {
                    if style == .filled || style == .outlined {
                        Circle().strokeBorder(colors.divider, lineWidth: 1)
                    }
                }
                .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var backgroundColor: Color {
        switch style {
        case .accentFilled: return colors.accent
        case .filled: return colors.surface
        case .outlined, .plain: return .clear
        }
    }
}

/// Centered protruding Record button reading `record` from `SemanticColors`.
public struct RecordButton: View {
    @Environment(\.semanticColors) private var colors

    private let isRecording: Bool
    private let size: CGFloat
    private let isEnabled: Bool
    private let pulseWhenIdle: Bool
    private let haloWidth: CGFloat
    private let action: () -> Void

    public init(
        isRecording: Bool,
        size: CGFloat = Dimens.recordFab,
        enabled: Bool = true,
        pulseWhenIdle: Bool = false,
        haloWidth: CGFloat = 5,
        action: @escaping () -> Void
    ) {
        self.isRecording = isRecording
        self.size = size
        self.isEnabled = enabled
        self.pulseWhenIdle = pulseWhenIdle
        self.haloWidth = haloWidth
        self.action = action
    }

    public var body: some View {
        let showPulse = isRecording || pulseWhenIdle
        let fill = isEnabled ? colors.record : colors.textTertiary

        ZStack {
            if showPulse {
                RecordPulseHalo(size: size, color: colors.recordSoft, isActive: showPulse)
            }
            Button(action: action) {
                Image(systemName: isRecording ? "pause.fill" : "mic.fill")
                    .font(.system(size: size * (isRecording ? 0.34 : 0.38), weight: .semibold))
                    .foregroundStyle(colors.bg)
                    .frame(width: size, height: size)
                    .background(fill, in: Circle())
                    .overlay {
                        if haloWidth > 0 {
                            Circle().strokeBorder(colors.bg, lineWidth: haloWidth)
                        }
                    }
                    .shadow(color: colors.text.opacity(colors.isDark ? 0.35 : 0.16), radius: 10, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(isRecording ? "Stop recording" : "Record")
        }
        .frame(width: size + 16, height: size + 16)
        .animation(.easeInOut(duration: 0.2), value: isEnabled)
    }
}

private struct RecordPulseHalo: View {
    let size: CGFloat
    let color: Color
    let isActive: Bool

    @State private var expanded = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(expanded ? 1.22 : 1.0)
            .animation(
                .easeInOut(duration: 1.1).repeatForever(autoreverses: true),
                value: expanded
            )
            .onAppear {
                expanded = isActive
            }
            .onChange(of: isActive) { _, newValue in
                expanded = newValue
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Floating quick-launch circular action button for Piano and Lyrics capture shortcuts.
public struct QuickLaunchFab: View {
    @Environment(\.semanticColors) private var colors

    private let systemImage: String
    private let accessibilityLabelText: String
    private let size: CGFloat
    private let action: () -> Void

    public init(
        systemImage: String,
        accessibilityLabel: String,
        size: CGFloat = 46,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.accessibilityLabelText = accessibilityLabel
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(colors.accent)
                .frame(width: size, height: size)
                .background(colors.surface, in: Circle())
                .overlay {
                    Circle().strokeBorder(colors.divider, lineWidth: 1)
                }
                .shadow(color: colors.text.opacity(colors.isDark ? 0.30 : 0.12), radius: 8, x: 0, y: 3)
                .frame(minWidth: Dimens.minTouchTarget, minHeight: Dimens.minTouchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabelText)
    }
}

/// Vertical stack of Lyrics and Piano quick-launch buttons.
public struct CaptureQuickActions: View {
    private let onLaunchLyrics: () -> Void
    private let onLaunchPiano: () -> Void

    public init(
        onLaunchLyrics: @escaping () -> Void,
        onLaunchPiano: @escaping () -> Void
    ) {
        self.onLaunchLyrics = onLaunchLyrics
        self.onLaunchPiano = onLaunchPiano
    }

    public var body: some View {
        VStack(spacing: 10) {
            QuickLaunchFab(
                systemImage: "text.alignleft",
                accessibilityLabel: "Record with Lyrics",
                action: onLaunchLyrics
            )
            QuickLaunchFab(
                systemImage: "pianokeys",
                accessibilityLabel: "Record with Piano",
                action: onLaunchPiano
            )
        }
    }
}

/// Library/Takes/Tabs filter pill matching `.tag` / pill buttons.
public struct FilterPill: View {
    @Environment(\.semanticColors) private var colors

    private let text: String
    private let selected: Bool
    private let systemImage: String?
    private let isEnabled: Bool
    private let action: () -> Void

    public init(
        _ text: String,
        selected: Bool,
        systemImage: String? = nil,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.text = text
        self.selected = selected
        self.systemImage = systemImage
        self.isEnabled = enabled
        self.action = action
    }

    public var body: some View {
        let bg: Color = selected ? colors.accent : .clear
        let fg: Color = selected ? colors.bg : (isEnabled ? colors.text.opacity(0.72) : colors.textTertiary)
        let border: Color = selected ? colors.accent : colors.divider

        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                }
                Text(text)
                    .font(SongPadFonts.body(
                        size: 12.5,
                        weight: selected ? .semibold : .regular,
                        relativeTo: .caption
                    ))
                    .lineLimit(1)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .frame(minHeight: 34)
            .background(bg, in: Capsule())
            .overlay {
                Capsule().strokeBorder(border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .animation(.easeInOut(duration: 0.16), value: selected)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Record screen layer toggle pill with status dot (Voice · Piano · Lyrics).
public struct LayerTogglePill: View {
    @Environment(\.semanticColors) private var colors

    private let label: String
    private let active: Bool
    private let action: () -> Void

    public init(
        _ label: String,
        active: Bool,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.active = active
        self.action = action
    }

    public var body: some View {
        let bg: Color = active ? colors.accent : .clear
        let fg: Color = active ? colors.bg : colors.text.opacity(0.72)
        let border: Color = active ? colors.accent : colors.divider
        let dot: Color = active ? colors.bg : colors.text.opacity(0.30)

        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dot)
                    .frame(width: 6, height: 6)
                Text(label)
                    .font(SongPadFonts.body(size: 12.5, weight: .medium, relativeTo: .caption))
                    .lineLimit(1)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(bg, in: Capsule())
            .overlay {
                Capsule().strokeBorder(border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.16), value: active)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

public enum TagTone: Sendable, Equatable, Hashable {
    case accent2
    case accent
    case record
    case neutral
    case outline
    case warning
}

/// Type tag / status badge matching `.tag`.
public struct TagChip: View {
    @Environment(\.semanticColors) private var colors

    private let text: String
    private let tone: TagTone
    private let action: (() -> Void)?

    public init(
        _ text: String,
        tone: TagTone = .accent2,
        action: (() -> Void)? = nil
    ) {
        self.text = text
        self.tone = tone
        self.action = action
    }

    private var palette: (bg: Color, fg: Color, border: Color?) {
        switch tone {
        case .accent2: return (colors.accent2_100, colors.accent2_800, nil)
        case .accent: return (colors.accent100, colors.accent800, nil)
        case .record: return (colors.recordSoft, colors.text, nil)
        case .neutral: return (colors.neutral100, colors.neutral800, nil)
        case .outline: return (.clear, colors.accent, colors.accent)
        case .warning: return (colors.warning.opacity(0.20), colors.text, nil)
        }
    }

    public var body: some View {
        let style = palette
        if let action {
            Button(action: action) {
                chipLabel(bg: style.bg, fg: style.fg, border: style.border)
            }
            .buttonStyle(.plain)
        } else {
            chipLabel(bg: style.bg, fg: style.fg, border: style.border)
        }
    }

    private func chipLabel(bg: Color, fg: Color, border: Color?) -> some View {
        Text(text)
            .font(SongPadFonts.labelSmall)
            .foregroundStyle(fg)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(bg, in: RoundedRectangle(cornerRadius: Radii.tag, style: .continuous))
            .overlay {
                if let border {
                    RoundedRectangle(cornerRadius: Radii.tag, style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                }
            }
    }
}
