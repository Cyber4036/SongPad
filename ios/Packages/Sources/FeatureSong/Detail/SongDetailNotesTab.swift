import PhotosUI
import SongPadModel
import SongPadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

internal struct SongDetailNotesTab: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: SongDetailStore
    let state: NotesState
    let sections: [Section]
    let takes: [Take]
    let nowPlaying: NowPlaying?
    let scrollTarget: String?
    let onScrolled: () -> Void
    let onNavigateToRef: (SongDetailTab, String) -> Void

    @State private var selectedPhotoItem: PhotosPickerItem?

    private var draftText: String {
        switch state {
        case .composing(_, let text, _),
             .invalidEmpty(_, let text),
             .mediaAttached(_, let text, _),
             .voiceRecording(_, let text):
            return text
        case .empty, .saved:
            return ""
        }
    }

    private var editingNoteId: String? {
        if case .composing(_, _, let editingId) = state {
            return editingId
        }
        return nil
    }

    private var activeMentionQuery: String? {
        guard let range = draftText.range(of: #"@([\w\s]*)$"#, options: .regularExpression) else {
            return nil
        }
        let matched = String(draftText[range].dropFirst())
        if matched.last?.isWhitespace == true {
            return nil
        }
        return matched.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                if state.notes.isEmpty {
                    VStack {
                        Text("No notes yet. Jot a thought below — type @ to tag a section or take.")
                            .font(SongPadFonts.bodyMedium)
                            .foregroundStyle(colors.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Spacing.screen)
                            .padding(.vertical, 24)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(state.notes) { note in
                                    NoteBubbleRow(
                                        note: note,
                                        imageURL: store.resolveNoteImageURL(for: note),
                                        voiceTake: note.voiceTakeId.flatMap { vid in takes.first(where: { $0.id == vid }) },
                                        isPlayingVoice: note.voiceTakeId != nil && nowPlaying?.take.id == note.voiceTakeId && nowPlaying?.isPlaying == true,
                                        sections: sections,
                                        takes: takes,
                                        onToggleVoicePlay: { take in store.togglePlayPause(take) },
                                        onOpenOptions: { store.showDialog(.noteOptions(note)) },
                                        onEdit: { store.composeNote(note.bodyText, editingNoteId: note.id) },
                                        onDelete: { store.showDialog(.confirmDeleteNote(noteId: note.id)) },
                                        onNavigateToRef: onNavigateToRef
                                    )
                                    .id(note.id)
                                }
                                Spacer().frame(height: 16)
                            }
                            .padding(.horizontal, Spacing.screen)
                            .padding(.vertical, 8)
                        }
                        .onAppear {
                            if let scrollTarget, state.notes.contains(where: { $0.id == scrollTarget }) {
                                proxy.scrollTo(scrollTarget, anchor: .center)
                                onScrolled()
                            }
                        }
                        .onChange(of: scrollTarget) { _, target in
                            if let target, state.notes.contains(where: { $0.id == target }) {
                                withAnimation {
                                    proxy.scrollTo(target, anchor: .center)
                                }
                                onScrolled()
                            }
                        }
                    }
                }

                if let mentionQuery = activeMentionQuery, (!sections.isEmpty || !takes.isEmpty) {
                    MentionAutocompleteOverlay(
                        query: mentionQuery,
                        sections: sections,
                        takes: takes
                    ) { replacement in
                        let updated = replaceTrailingMention(in: draftText, with: "@\(replacement) ")
                        store.updateDraftText(updated)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(colors.divider)
                .frame(height: 1)

            NoteComposerBar(
                store: store,
                state: state,
                draftText: draftText,
                editingNoteId: editingNoteId,
                selectedPhotoItem: $selectedPhotoItem
            )
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    store.attachMediaData(data)
                }
                selectedPhotoItem = nil
            }
        }
        .alert(
            "Microphone access needed",
            isPresented: $store.isMicrophonePermissionAlertPresented
        ) {
            Button("Open Settings") {
                store.openMicrophoneSettings()
            }
            Button("Cancel", role: .cancel) {
                store.dismissVoiceNotePermissionAlert()
            }
        } message: {
            Text("Allow microphone access in Settings to record voice notes. Audio stays on your device.")
        }
    }

    private func replaceTrailingMention(in text: String, with replacement: String) -> String {
        guard let range = text.range(of: #"@([\w\s]*)$"#, options: .regularExpression) else {
            return text + replacement
        }
        return text.replacingCharacters(in: range, with: replacement)
    }
}

private struct MentionAutocompleteOverlay: View {
    @Environment(\.semanticColors) private var colors

    let query: String
    let sections: [Section]
    let takes: [Take]
    let onSelect: (String) -> Void

    private var matchingSections: [Section] {
        let filtered = query.isEmpty
            ? sections
            : sections.filter { $0.displayLabel.localizedCaseInsensitiveContains(query) }
        return Array(filtered.prefix(4))
    }

    private var matchingTakes: [Take] {
        let filtered = query.isEmpty
            ? takes
            : takes.filter { $0.name.localizedCaseInsensitiveContains(query) }
        return Array(filtered.prefix(3))
    }

    var body: some View {
        if !matchingSections.isEmpty || !matchingTakes.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("REFERENCE A SECTION OR TAKE")
                    .font(SongPadFonts.body(size: 10, weight: .bold, relativeTo: .caption2))
                    .tracking(0.8)
                    .foregroundStyle(colors.textTertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)

                ForEach(matchingSections) { sec in
                    Button {
                        onSelect(sec.displayLabel)
                    } label: {
                        Text("@\(sec.displayLabel)")
                            .font(SongPadFonts.body(size: 13, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(colors.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }

                ForEach(matchingTakes) { take in
                    Button {
                        onSelect(take.name)
                    } label: {
                        Text("@\(take.name)")
                            .font(SongPadFonts.body(size: 13, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(colors.accent2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(colors.divider, lineWidth: 1)
            }
            .shadow(color: colors.text.opacity(colors.isDark ? 0.30 : 0.12), radius: 8, x: 0, y: 4)
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, 6)
        }
    }
}

private struct NoteComposerBar: View {
    @Environment(\.semanticColors) private var colors

    @Bindable var store: SongDetailStore
    let state: NotesState
    let draftText: String
    let editingNoteId: String?
    @Binding var selectedPhotoItem: PhotosPickerItem?

    private var canAttach: Bool {
        editingNoteId == nil
    }

    private var isInvalid: Bool {
        if case .invalidEmpty = state { return true }
        return false
    }

    private var canSend: Bool {
        if !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        if case .mediaAttached = state {
            return true
        }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if editingNoteId != nil {
                HStack {
                    Text("Editing note")
                        .font(SongPadFonts.labelSmall)
                        .foregroundStyle(colors.accent)
                    Spacer()
                    Button("Cancel") {
                        store.cancelNote()
                    }
                    .font(SongPadFonts.body(size: 11.5, weight: .semibold, relativeTo: .caption2))
                    .foregroundStyle(colors.textSecondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)
            }

            if case .mediaAttached(_, _, let mediaUri) = state {
                ZStack(alignment: .topTrailing) {
                    NotePhotoThumbnail(url: store.resolveStagedImageURL(for: mediaUri))
                    Button {
                        store.removeMedia()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(colors.text)
                            .frame(width: 24, height: 24)
                            .background(colors.surface, in: Circle())
                            .overlay {
                                Circle().strokeBorder(colors.divider, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .offset(x: 6, y: -6)
                    .accessibilityLabel("Remove photo")
                }
                .padding(.leading, 4)
            }

            if case .voiceRecording = state {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(colors.record)
                        Text("Recording voice note…")
                            .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                            .foregroundStyle(colors.record)
                    }
                    Spacer()
                    SecondaryButton("Cancel", compact: true) {
                        Task { await store.cancelVoiceNote() }
                    }
                    IconAction(
                        systemImage: "checkmark",
                        accessibilityLabel: "Save voice note",
                        style: .accentFilled
                    ) {
                        Task { await store.stopVoiceNote() }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 8) {
                    if canAttach {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(colors.textSecondary)
                                .frame(width: 38, height: 38)
                                .background(colors.surface, in: Circle())
                                .overlay {
                                    Circle().strokeBorder(colors.divider, lineWidth: 1)
                                }
                        }
                        .accessibilityLabel("Attach photo")

                        Button {
                            Task { await store.beginVoiceNote() }
                        } label: {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(colors.textSecondary)
                                .frame(width: 38, height: 38)
                                .background(colors.surface, in: Circle())
                                .overlay {
                                    Circle().strokeBorder(colors.divider, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Record voice note")
                    }

                    TextField(
                        "Jot a note… (@section to link)",
                        text: $store.noteDraftText,
                        axis: .vertical
                    )
                    .font(SongPadFonts.bodyMedium)
                    .foregroundStyle(colors.text)
                    .tint(colors.accent)
                    .lineLimit(1...4)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(colors.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(isInvalid ? colors.destructive : colors.divider, lineWidth: 1)
                    }

                    Button {
                        Task { await store.saveNote() }
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(canSend ? colors.onAccent : colors.textTertiary)
                            .frame(width: 38, height: 38)
                            .background(canSend ? colors.accent : colors.surface, in: Circle())
                            .overlay {
                                if !canSend {
                                    Circle().strokeBorder(colors.divider, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("Save note")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(colors.bg.opacity(0.96))
    }
}

private struct NoteBubbleRow: View {
    @Environment(\.semanticColors) private var colors

    let note: Note
    let imageURL: URL?
    let voiceTake: Take?
    let isPlayingVoice: Bool
    let sections: [Section]
    let takes: [Take]
    let onToggleVoicePlay: (Take) -> Void
    let onOpenOptions: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onNavigateToRef: (SongDetailTab, String) -> Void

    private var isVoice: Bool {
        note.voiceTakeId != nil
    }

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 22,
            bottomLeadingRadius: 22,
            bottomTrailingRadius: 6,
            topTrailingRadius: 22,
            style: .continuous
        )
    }

    var body: some View {
        let bubbleBg = isVoice ? colors.accent2_100 : colors.accent100
        let bubbleFg = isVoice ? colors.accent2_800 : colors.accent800
        let bubbleBorder = isVoice ? colors.accent2.opacity(0.35) : colors.accent200

        VStack(alignment: .trailing, spacing: 3) {
            VStack(alignment: .leading, spacing: 6) {
                if note.mediaUri != nil || imageURL != nil {
                    NotePhotoThumbnail(url: imageURL)
                }

                if isVoice {
                    Button {
                        if let voiceTake {
                            onToggleVoicePlay(voiceTake)
                        } else {
                            onOpenOptions()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isPlayingVoice ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(colors.onAccent)
                                .frame(width: 24, height: 24)
                                .background(colors.accent2, in: Circle())

                            Text(voiceTake.map { "Voice note · \(DurationFormat.mmss($0.durationMs))" } ?? "Voice note")
                                .font(SongPadFonts.body(size: 14, weight: .semibold, relativeTo: .subheadline))
                                .foregroundStyle(bubbleFg)
                        }
                    }
                    .buttonStyle(.plain)
                }

                if !note.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    NoteMentionText(
                        text: note.bodyText,
                        sections: sections,
                        takes: takes,
                        textColor: bubbleFg,
                        mentionColor: colors.accent,
                        onNavigateToRef: onNavigateToRef
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 310, alignment: .leading)
            .background(bubbleBg, in: bubbleShape)
            .overlay {
                bubbleShape.strokeBorder(bubbleBorder, lineWidth: 1)
            }
            .contextMenu {
                Button("Options", systemImage: "ellipsis.circle", action: onOpenOptions)
            }

            HStack(spacing: 8) {
                Text(SongFormatters.relativeTimeLabel(for: note.meta.updatedAt))
                    .font(SongPadFonts.labelSmall)
                    .foregroundStyle(colors.textTertiary)

                if !isVoice {
                    Button("Edit", action: onEdit)
                        .font(SongPadFonts.body(size: 11, weight: .medium, relativeTo: .caption2))
                        .foregroundStyle(colors.textTertiary)
                        .buttonStyle(.plain)
                }

                Button("Delete", action: onDelete)
                    .font(SongPadFonts.body(size: 11, weight: .medium, relativeTo: .caption2))
                    .foregroundStyle(colors.textTertiary)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct NoteMentionText: View {
    let text: String
    let sections: [Section]
    let takes: [Take]
    let textColor: Color
    let mentionColor: Color
    let onNavigateToRef: (SongDetailTab, String) -> Void

    private var attributedBody: AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex
        let matches = NoteValidation.mentionMatches(in: text)

        for match in matches {
            if match.range.lowerBound > cursor {
                result.append(AttributedString(String(text[cursor..<match.range.lowerBound])))
            }

            let rawToken = String(text[match.range])
            var segment = AttributedString(rawToken)
            if let ref = resolveRef(for: match.target) {
                segment.foregroundColor = mentionColor
                segment.font = SongPadFonts.body(size: 14, weight: .bold, relativeTo: .callout)
                if let url = URL(string: "songpad-mention://\(ref.tab.rawValue)/\(ref.id)") {
                    segment.link = url
                }
            }
            result.append(segment)
            cursor = match.range.upperBound
        }

        if cursor < text.endIndex {
            result.append(AttributedString(String(text[cursor...])))
        }
        return result
    }

    private func resolveRef(for token: String) -> (tab: SongDetailTab, id: String)? {
        if let section = sections.first(where: { $0.displayLabel.caseInsensitiveCompare(token) == .orderedSame }) {
            return (.lyrics, section.id)
        }
        if let take = takes.first(where: { $0.name.caseInsensitiveCompare(token) == .orderedSame }) {
            return (.takes, take.id)
        }
        return nil
    }

    var body: some View {
        Text(attributedBody)
            .font(SongPadFonts.bodyMedium)
            .foregroundStyle(textColor)
            .tint(mentionColor)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "songpad-mention",
                      let host = url.host,
                      let tab = SongDetailTab(rawValue: host) else {
                    return .systemAction
                }
                let targetId = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !targetId.isEmpty {
                    onNavigateToRef(tab, targetId)
                    return .handled
                }
                return .discarded
            })
    }
}

private struct NotePhotoThumbnail: View {
    @Environment(\.semanticColors) private var colors

    let url: URL?
    @State private var loadedImage: Image?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radii.sm, style: .continuous)
                .fill(colors.surfaceVariant)
            if let loadedImage {
                loadedImage
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(colors.textTertiary)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: Radii.sm, style: .continuous))
        .task(id: url) {
            guard let url else {
                loadedImage = nil
                return
            }
            #if canImport(UIKit)
            let data: Data? = await Task.detached(priority: .utility) {
                try? Data(contentsOf: url)
            }.value
            if !Task.isCancelled, let data, let uiImage = UIImage(data: data) {
                loadedImage = Image(uiImage: uiImage)
            } else if !Task.isCancelled {
                loadedImage = nil
            }
            #endif
        }
    }
}
