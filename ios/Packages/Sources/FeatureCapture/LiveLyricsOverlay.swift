import SongPadModel
import SongPadUI
import SwiftUI

/// Optional collapsible live lyrics panel displayed on `RecordScreen` while recording or preparing
/// (including when launched with `openLyrics == true`).
public struct LiveLyricsOverlay: View {
    private enum LyricsSheet: Identifiable {
        case addSection
        case retagSection(Section)

        var id: String {
            switch self {
            case .addSection: return "add-section"
            case .retagSection(let section): return "retag-\(section.id)"
            }
        }
    }

    @Environment(\.semanticColors) private var colors

    private let document: LyricsDocument?
    @Binding private var isCollapsed: Bool
    private let onEditSection: (String, String) -> Void
    private let onInsertSection: (SectionTag, String?) -> Void
    private let onRetagSection: (String, SectionTag, String?) -> Void
    private let onDeleteSection: (String) -> Void

    @State private var focusedSectionId: String?
    @State private var activeSheet: LyricsSheet?
    @State private var knownSectionIds: Set<String>?
    @State private var autoFocusSectionId: String?

    public init(
        document: LyricsDocument?,
        isCollapsed: Binding<Bool> = .constant(false),
        onEditSection: @escaping (String, String) -> Void,
        onInsertSection: @escaping (SectionTag, String?) -> Void,
        onRetagSection: @escaping (String, SectionTag, String?) -> Void,
        onDeleteSection: @escaping (String) -> Void
    ) {
        self.document = document
        self._isCollapsed = isCollapsed
        self.onEditSection = onEditSection
        self.onInsertSection = onInsertSection
        self.onRetagSection = onRetagSection
        self.onDeleteSection = onDeleteSection
    }

    private var sortedSections: [Section] {
        (document?.sections ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    public var body: some View {
        let sections = sortedSections

        VStack(alignment: .leading, spacing: 8) {
            LiveLyricsHeaderBar(
                documentName: document?.name ?? "Lyrics",
                sectionCount: sections.count,
                isCollapsed: isCollapsed,
                onToggleCollapse: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        isCollapsed.toggle()
                    }
                },
                onAddSection: {
                    focusedSectionId = nil
                    activeSheet = .addSection
                }
            )

            if !isCollapsed {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if sections.isEmpty {
                                Text("Tap + Section to start writing lyrics while you play.")
                                    .font(SongPadFonts.bodyMedium)
                                    .foregroundStyle(colors.textSecondary)
                                    .padding(.vertical, 12)
                            } else {
                                ForEach(sections, id: \.id) { section in
                                    LiveLyricSectionCard(
                                        section: section,
                                        isActive: focusedSectionId == section.id,
                                        isDimmed: focusedSectionId != nil && focusedSectionId != section.id,
                                        shouldAutoFocus: autoFocusSectionId == section.id,
                                        onDidAutoFocus: {
                                            if autoFocusSectionId == section.id {
                                                autoFocusSectionId = nil
                                            }
                                        },
                                        onFocusChanged: { focused in
                                            if focused {
                                                focusedSectionId = section.id
                                            } else if focusedSectionId == section.id {
                                                focusedSectionId = nil
                                            }
                                        },
                                        onEdit: { text in
                                            onEditSection(section.id, text)
                                        },
                                        onRetag: {
                                            activeSheet = .retagSection(section)
                                        },
                                        onDelete: {
                                            if focusedSectionId == section.id {
                                                focusedSectionId = nil
                                            }
                                            onDeleteSection(section.id)
                                        }
                                    )
                                    .id(section.id)
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.screen)
                        .padding(.bottom, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: sections.map(\.id)) { _, newIDs in
                        let currentSet = Set(newIDs)
                        if let previousIDs = knownSectionIds,
                           currentSet.count > previousIDs.count,
                           let added = newIDs.last(where: { !previousIDs.contains($0) }) {
                            focusedSectionId = added
                            autoFocusSectionId = added
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo(added, anchor: .top)
                            }
                        }
                        knownSectionIds = currentSet
                    }
                    .onAppear {
                        knownSectionIds = Set(sections.map(\.id))
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isCollapsed)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .retagSection(let section):
                SectionTagPickerSheet(
                    title: "Section tag",
                    activeTag: section.tag,
                    onSelect: { tag, customLabel in
                        onRetagSection(section.id, tag, customLabel)
                        activeSheet = nil
                    }
                )
                .presentationDetents([.medium, .large])
            case .addSection:
                SectionTagPickerSheet(
                    title: "Add section",
                    activeTag: nil,
                    onSelect: { tag, customLabel in
                        onInsertSection(tag, customLabel)
                        activeSheet = nil
                    }
                )
                .presentationDetents([.medium, .large])
            }
        }
    }
}

private struct LiveLyricsHeaderBar: View {
    @Environment(\.semanticColors) private var colors

    let documentName: String
    let sectionCount: Int
    let isCollapsed: Bool
    let onToggleCollapse: () -> Void
    let onAddSection: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggleCollapse) {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(colors.textSecondary)
                    Text(documentName)
                        .font(SongPadFonts.labelLarge)
                        .foregroundStyle(colors.text)
                        .lineLimit(1)
                    if sectionCount > 0 {
                        Text("(\(sectionCount))")
                            .font(SongPadFonts.bodySmall)
                            .foregroundStyle(colors.textSecondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCollapsed ? "Expand \(documentName)" : "Collapse \(documentName)")

            Spacer()

            if !isCollapsed {
                Button(action: onAddSection) {
                    Text("+ Section")
                        .font(SongPadFonts.body(size: 12, weight: .semibold, relativeTo: .caption))
                        .foregroundStyle(colors.accent800)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(colors.accent100, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add lyric section")
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, 4)
    }
}

private struct LiveLyricSectionCard: View {
    @Environment(\.semanticColors) private var colors

    let section: Section
    let isActive: Bool
    let isDimmed: Bool
    let shouldAutoFocus: Bool
    let onDidAutoFocus: () -> Void
    let onFocusChanged: (Bool) -> Void
    let onEdit: (String) -> Void
    let onRetag: () -> Void
    let onDelete: () -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(
        section: Section,
        isActive: Bool,
        isDimmed: Bool,
        shouldAutoFocus: Bool,
        onDidAutoFocus: @escaping () -> Void,
        onFocusChanged: @escaping (Bool) -> Void,
        onEdit: @escaping (String) -> Void,
        onRetag: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.section = section
        self.isActive = isActive
        self.isDimmed = isDimmed
        self.shouldAutoFocus = shouldAutoFocus
        self.onDidAutoFocus = onDidAutoFocus
        self.onFocusChanged = onFocusChanged
        self.onEdit = onEdit
        self.onRetag = onRetag
        self.onDelete = onDelete
        self.text = section.bodyText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TagChip(section.displayLabel, tone: .accent, action: onRetag)

                if isActive {
                    Text("ACTIVE")
                        .font(SongPadFonts.body(size: 10, weight: .bold, relativeTo: .caption2))
                        .tracking(0.8)
                        .foregroundStyle(colors.accent)
                }

                Spacer()

                if isActive {
                    Button {
                        isFocused = false
                        onFocusChanged(false)
                    } label: {
                        Text("Done")
                            .font(SongPadFonts.body(size: 11, weight: .semibold, relativeTo: .caption2))
                            .foregroundStyle(colors.onAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(colors.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(colors.textTertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(section.displayLabel)")
            }

            TextField(
                "Write while you play…",
                text: $text,
                axis: .vertical
            )
            .font(SongPadFonts.body(size: 14, relativeTo: .body))
            .foregroundStyle(colors.text)
            .tint(colors.accent)
            .lineLimit(isActive ? 3...8 : 2...10)
            .focused($isFocused)
            .onChange(of: text) { _, newValue in
                if newValue != section.bodyText {
                    onEdit(newValue)
                }
            }
            .onChange(of: section.bodyText) { _, externalValue in
                if !isFocused && text != externalValue {
                    text = externalValue
                }
            }
            .onChange(of: isFocused) { _, focused in
                onFocusChanged(focused)
            }
            .onChange(of: shouldAutoFocus) { _, auto in
                if auto {
                    isFocused = true
                    onDidAutoFocus()
                }
            }
            .onAppear {
                if shouldAutoFocus {
                    isFocused = true
                    onDidAutoFocus()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isActive ? colors.accent : colors.divider, lineWidth: isActive ? 1.5 : 1)
        }
        .opacity(isDimmed ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.16), value: isActive)
    }
}

private struct SectionTagPickerSheet: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.dismiss) private var dismiss

    let title: String
    let activeTag: SectionTag?
    let onSelect: (SectionTag, String?) -> Void

    @State private var customLabel = ""

    private let standardTags = SectionTag.allCases.filter { $0 != .custom }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SheetOptionGroup {
                        let firstTag = standardTags.first?.rawValue
                        ForEach(standardTags, id: \.rawValue) { tag in
                            SheetOptionRow(
                                label: tag.label,
                                leadingSystemImage: "tag",
                                meta: activeTag == tag ? "Active" : nil,
                                accent: activeTag == tag,
                                grouped: true,
                                showTopDivider: tag.rawValue != firstTag
                            ) {
                                onSelect(tag, nil)
                                dismiss()
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("Custom label", text: $customLabel)
                            .font(SongPadFonts.bodyMedium)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                                    .strokeBorder(colors.divider, lineWidth: 1)
                            }

                        SecondaryButton(
                            "Add",
                            compact: true,
                            enabled: !customLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            let trimmed = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            onSelect(.custom, trimmed)
                            dismiss()
                        }
                    }
                }
                .padding(Spacing.screen)
            }
            .background(colors.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
