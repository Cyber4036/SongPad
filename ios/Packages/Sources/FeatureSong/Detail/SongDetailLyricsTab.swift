import SongPadModel
import SongPadUI
import SwiftUI

internal struct SongDetailLyricsTab: View {
    @Environment(\.semanticColors) private var colors
    @Environment(\.scenePhase) private var scenePhase

    @Bindable var store: SongDetailStore
    let state: LyricsState
    let scrollTarget: String?
    let onScrolled: () -> Void

    @State private var focusedSectionId: String?
    @State private var knownSectionIds: Set<String>?
    @State private var autoFocusSectionId: String?
    @State private var isInsertingSheetPresented = false

    private var statusMessage: String {
        if case .editing(_, let dirtyId) = state, dirtyId != nil {
            return "Draft saved locally…"
        }
        if focusedSectionId != nil {
            return "All changes saved · tap Done to return"
        }
        return "All changes saved"
    }

    var body: some View {
        let doc = state.documentOrNull
        VStack(spacing: 0) {
            HStack {
                Text(statusMessage)
                    .font(SongPadFonts.body(size: 11, relativeTo: .caption2))
                    .foregroundStyle(focusedSectionId != nil ? colors.accent : colors.textTertiary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    focusedSectionId = nil
                    store.beginInsertSection(atIndex: nil)
                } label: {
                    Text("+ Section")
                        .font(SongPadFonts.body(size: 12, weight: .semibold, relativeTo: .caption))
                        .foregroundStyle(colors.accent800)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(colors.accent100, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, 10)

            if let doc, !doc.sections.isEmpty {
                let sorted = doc.sections.sorted { $0.sortOrder < $1.sortOrder }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(sorted) { section in
                                let idx = sorted.firstIndex(where: { $0.id == section.id }) ?? 0
                                let isActive = focusedSectionId == section.id
                                let isDimmed = focusedSectionId != nil && !isActive

                                SectionEditorCard(
                                    section: section,
                                    isActive: isActive,
                                    isDimmed: isDimmed,
                                    shouldAutoFocus: autoFocusSectionId == section.id,
                                    canMoveUp: focusedSectionId == nil && idx > 0,
                                    canMoveDown: focusedSectionId == nil && idx < sorted.count - 1,
                                    onAutoFocused: {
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
                                    onEditText: { newText in
                                        store.editSection(sectionId: section.id, text: newText)
                                    },
                                    onFlushText: { text in
                                        Task { await store.flushSectionEdit(sectionId: section.id, text: text) }
                                    },
                                    onRetag: { store.showDialog(.retagSection(section)) },
                                    onMoveUp: { Task { await store.moveSection(sectionId: section.id, toIndex: idx - 1) } },
                                    onMoveDown: { Task { await store.moveSection(sectionId: section.id, toIndex: idx + 1) } },
                                    onDelete: {
                                        store.showDialog(.confirmDeleteSection(sectionId: section.id, label: section.displayLabel))
                                    }
                                )
                                .id(section.id)
                            }

                            Spacer().frame(height: 96)
                        }
                        .padding(.horizontal, Spacing.screen)
                    }
                    .onChange(of: sorted.map(\.id)) { _, currentList in
                        let currentSet = Set(currentList)
                        if let prev = knownSectionIds, currentSet.count > prev.count,
                           let added = sorted.last(where: { !prev.contains($0.id) }) {
                            focusedSectionId = added.id
                            autoFocusSectionId = added.id
                            withAnimation {
                                proxy.scrollTo(added.id, anchor: .top)
                            }
                        }
                        knownSectionIds = currentSet
                    }
                    .onChange(of: scrollTarget) { _, target in
                        guard let target, sorted.contains(where: { $0.id == target }) else { return }
                        withAnimation {
                            proxy.scrollTo(target, anchor: .center)
                        }
                        onScrolled()
                    }
                    .onAppear {
                        knownSectionIds = Set(sorted.map(\.id))
                        if let scrollTarget, sorted.contains(where: { $0.id == scrollTarget }) {
                            proxy.scrollTo(scrollTarget, anchor: .center)
                            onScrolled()
                        }
                    }
                }
            } else {
                EmptyState(
                    systemImage: "text.alignleft",
                    title: "No lyrics yet",
                    body: "Add a section — Verse, Chorus, Bridge — and write inside it. Sections can stay empty.",
                    actionLabel: "Add section",
                    onAction: { store.beginInsertSection(atIndex: nil) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: isInserting) { _, inserting in
            isInsertingSheetPresented = inserting
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                store.flushPendingLyricsEdits()
            }
        }
        .onDisappear {
            store.flushPendingLyricsEdits()
        }
        .sheet(isPresented: $isInsertingSheetPresented, onDismiss: {
            if isInserting {
                store.cancelInsertSection()
            }
        }) {
            SectionTagPickerSheet(
                title: "Add section",
                activeTag: nil,
                onSelectTag: { tag, custom in
                    Task { await store.insertSection(tag: tag, customLabel: custom) }
                },
                onDismiss: { store.cancelInsertSection() }
            )
        }
    }

    private var isInserting: Bool {
        if case .sectionInserting = state { return true }
        return false
    }
}

private struct SectionEditorCard: View {
    @Environment(\.semanticColors) private var colors

    let section: Section
    let isActive: Bool
    let isDimmed: Bool
    let shouldAutoFocus: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onAutoFocused: () -> Void
    let onFocusChanged: (Bool) -> Void
    let onEditText: (String) -> Void
    let onFlushText: (String) -> Void
    let onRetag: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    @State private var draftText: String
    @FocusState private var isFieldFocused: Bool

    init(
        section: Section,
        isActive: Bool,
        isDimmed: Bool,
        shouldAutoFocus: Bool,
        canMoveUp: Bool,
        canMoveDown: Bool,
        onAutoFocused: @escaping () -> Void,
        onFocusChanged: @escaping (Bool) -> Void,
        onEditText: @escaping (String) -> Void,
        onFlushText: @escaping (String) -> Void,
        onRetag: @escaping () -> Void,
        onMoveUp: @escaping () -> Void,
        onMoveDown: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.section = section
        self.isActive = isActive
        self.isDimmed = isDimmed
        self.shouldAutoFocus = shouldAutoFocus
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        self.onAutoFocused = onAutoFocused
        self.onFocusChanged = onFocusChanged
        self.onEditText = onEditText
        self.onFlushText = onFlushText
        self.onRetag = onRetag
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.onDelete = onDelete
        self._draftText = State(initialValue: section.bodyText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 8) {
                    TagChip(section.displayLabel, tone: .accent, action: onRetag)

                    if isActive {
                        Text("ACTIVE")
                            .font(SongPadFonts.body(size: 10, weight: .bold, relativeTo: .caption2))
                            .tracking(0.8)
                            .foregroundStyle(colors.accent)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    if isActive {
                        Button {
                            isFieldFocused = false
                            onFlushText(draftText)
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

                    if canMoveUp {
                        Button(action: onMoveUp) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(colors.textTertiary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Move \(section.displayLabel) up")
                    }

                    if canMoveDown {
                        Button(action: onMoveDown) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(colors.textTertiary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Move \(section.displayLabel) down")
                    }

                    Button(action: onDelete) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(colors.textTertiary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete \(section.displayLabel)")
                }
            }

            TextField("Type what you hear…", text: $draftText, axis: .vertical)
                .font(SongPadFonts.bodyLarge)
                .foregroundStyle(colors.text)
                .tint(colors.accent)
                .lineLimit(2...16)
                .focused($isFieldFocused)
                .onChange(of: draftText) { _, newValue in
                    if newValue != section.bodyText {
                        onEditText(newValue)
                    }
                }
                .onChange(of: isFieldFocused) { _, focused in
                    onFocusChanged(focused)
                    if !focused {
                        onFlushText(draftText)
                    }
                }
                .onChange(of: section.bodyText) { _, external in
                    if !isFieldFocused && draftText != external {
                        draftText = external
                    }
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: Radii.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radii.card, style: .continuous)
                .strokeBorder(isActive ? colors.accent : colors.divider, lineWidth: isActive ? 1.5 : 1)
        }
        .opacity(isDimmed ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.16), value: isActive)
        .onChange(of: shouldAutoFocus) { _, shouldFocus in
            if shouldFocus {
                isFieldFocused = true
                onAutoFocused()
            }
        }
    }
}

internal struct SectionTagPickerSheet: View {
    @Environment(\.semanticColors) private var colors

    let title: String
    let activeTag: SectionTag?
    let onSelectTag: (SectionTag, String?) -> Void
    let onDismiss: () -> Void

    @State private var customLabel = ""

    private let standardTags: [SectionTag] = [.intro, .verse, .preChorus, .chorus, .postChorus, .bridge, .outro]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title)
                        .font(SongPadFonts.heading(size: 19, relativeTo: .title3))
                        .foregroundStyle(colors.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(colors.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(colors.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                SheetOptionGroup {
                    ForEach(standardTags, id: \.self) { tag in
                        SheetOptionRow(
                            label: tag.label,
                            leadingSystemImage: "tag",
                            meta: activeTag == tag ? "Active" : nil,
                            accent: activeTag == tag,
                            grouped: true,
                            showTopDivider: tag != standardTags.first
                        ) {
                            onSelectTag(tag, nil)
                        }
                    }
                }

                SheetOptionGroup {
                    HStack(spacing: 8) {
                        TextField("Custom label", text: $customLabel)
                            .font(SongPadFonts.bodyMedium)
                            .foregroundStyle(colors.text)
                            .tint(colors.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(colors.bg, in: RoundedRectangle(cornerRadius: Radii.md, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Radii.md, style: .continuous)
                                    .strokeBorder(colors.divider, lineWidth: 1)
                            }

                        let trimmed = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                        SecondaryButton("Add", compact: true, enabled: !trimmed.isEmpty) {
                            onSelectTag(.custom, trimmed)
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .background(colors.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radii.sheet)
    }
}
