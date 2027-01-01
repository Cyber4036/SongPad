import Foundation

public enum SectionTag: String, Sendable, Codable, CaseIterable, Hashable {
    case intro = "INTRO"
    case verse = "VERSE"
    case preChorus = "PRE_CHORUS"
    case chorus = "CHORUS"
    case postChorus = "POST_CHORUS"
    case bridge = "BRIDGE"
    case outro = "OUTRO"
    case custom = "CUSTOM"

    public var label: String {
        switch self {
        case .intro: return "Intro"
        case .verse: return "Verse"
        case .preChorus: return "Pre-Chorus"
        case .chorus: return "Chorus"
        case .postChorus: return "Post-Chorus"
        case .bridge: return "Bridge"
        case .outro: return "Outro"
        case .custom: return "Custom"
        }
    }

    public static func fromStored(_ value: String) -> SectionTag {
        SectionTag(rawValue: value) ?? .custom
    }
}

public struct Section: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public let documentId: String
    public var tag: SectionTag
    public var customLabel: String?
    public var number: Int?
    public var bodyText: String
    public var sortOrder: Int
    public var meta: SyncMeta

    public init(
        id: String,
        documentId: String,
        tag: SectionTag,
        customLabel: String?,
        number: Int?,
        bodyText: String,
        sortOrder: Int,
        meta: SyncMeta
    ) {
        self.id = id
        self.documentId = documentId
        self.tag = tag
        self.customLabel = customLabel
        self.number = number
        self.bodyText = bodyText
        self.sortOrder = sortOrder
        self.meta = meta
    }

    /// "Verse 2", "Chorus", or the custom label.
    public var displayLabel: String {
        if tag == .custom {
            if let custom = customLabel, !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return custom
            }
            return "Custom"
        }
        if let number {
            return "\(tag.label) \(number)"
        }
        return tag.label
    }
}

public struct LyricsDocument: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public var songId: String?
    public var sections: [Section]
    public var meta: SyncMeta
    public var name: String

    public init(
        id: String,
        songId: String?,
        sections: [Section],
        meta: SyncMeta,
        name: String = "Lyrics"
    ) {
        self.id = id
        self.songId = songId
        self.sections = sections
        self.meta = meta
        self.name = name
    }

    public var isUnassigned: Bool { songId == nil }

    public var hasNonEmptyText: Bool {
        sections.contains { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var nonEmptySectionCount: Int {
        sections.filter { !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    public var previewSnippet: String {
        for section in sections.sorted(by: { $0.sortOrder < $1.sortOrder }) {
            let trimmedSection = section.bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSection.isEmpty else { continue }
            for line in section.bodyText.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return ""
    }

    public var plainText: String {
        sections
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { "[\($0.displayLabel)]\n\($0.bodyText)" }
            .joined(separator: "\n\n")
    }
}

public enum SectionOrdering: Sendable {
    public static func normalize(_ sections: [Section]) -> [Section] {
        sections
            .sorted { $0.sortOrder < $1.sortOrder }
            .enumerated()
            .map { idx, section in
                if section.sortOrder == idx { return section }
                var copy = section
                copy.sortOrder = idx
                return copy
            }
    }

    public static func insert(_ sections: [Section], section: Section, at index: Int) -> [Section] {
        var ordered = sections.sorted { $0.sortOrder < $1.sortOrder }
        let clampedIndex = min(max(index, 0), ordered.count)
        ordered.insert(section, at: clampedIndex)
        return ordered.enumerated().map { idx, item in
            var copy = item
            copy.sortOrder = idx
            return copy
        }
    }

    public static func move(_ sections: [Section], sectionId: String, toIndex: Int) -> [Section] {
        var ordered = sections.sorted { $0.sortOrder < $1.sortOrder }
        guard let from = ordered.firstIndex(where: { $0.id == sectionId }) else {
            return ordered
        }
        let item = ordered.remove(at: from)
        let clampedIndex = min(max(toIndex, 0), ordered.count)
        ordered.insert(item, at: clampedIndex)
        return ordered.enumerated().map { idx, section in
            var copy = section
            copy.sortOrder = idx
            return copy
        }
    }

    public static func nextNumber(in sections: [Section], tag: SectionTag) -> Int? {
        guard tag != .custom else { return nil }
        let same = sections.filter { $0.tag == tag }.count
        return same == 0 ? nil : same + 1
    }

    public static func renumber(_ sections: [Section]) -> [Section] {
        var counts: [SectionTag: Int] = [:]
        for section in sections {
            counts[section.tag, default: 0] += 1
        }
        var seen: [SectionTag: Int] = [:]
        return sections
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { section in
                if section.tag == .custom {
                    var copy = section
                    copy.number = nil
                    return copy
                }
                let n = (seen[section.tag] ?? 0) + 1
                seen[section.tag] = n
                let number: Int? = (counts[section.tag] ?? 0) > 1 ? n : nil
                if section.number == number { return section }
                var copy = section
                copy.number = number
                return copy
            }
    }
}
