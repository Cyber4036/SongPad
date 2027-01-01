import Foundation

public struct Note: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: String
    public let songId: String
    public var bodyText: String
    public var voiceTakeId: String?
    public var mediaUri: String?
    public var sectionRefId: String?
    public var takeRefId: String?
    public var meta: SyncMeta

    public init(
        id: String,
        songId: String,
        bodyText: String,
        voiceTakeId: String?,
        mediaUri: String?,
        sectionRefId: String?,
        takeRefId: String?,
        meta: SyncMeta
    ) {
        self.id = id
        self.songId = songId
        self.bodyText = bodyText
        self.voiceTakeId = voiceTakeId
        self.mediaUri = mediaUri
        self.sectionRefId = sectionRefId
        self.takeRefId = takeRefId
        self.meta = meta
    }

    public var hasContent: Bool {
        NoteValidation.hasContent(bodyText: bodyText, voiceTakeId: voiceTakeId, mediaUri: mediaUri)
    }
}

public struct NoteDraft: Sendable, Equatable, Hashable {
    public var id: String?
    public let songId: String
    public var bodyText: String
    public var voiceTakeId: String?
    public var mediaUri: String?
    public var sectionRefId: String?
    public var takeRefId: String?

    public init(
        id: String? = nil,
        songId: String,
        bodyText: String = "",
        voiceTakeId: String? = nil,
        mediaUri: String? = nil,
        sectionRefId: String? = nil,
        takeRefId: String? = nil
    ) {
        self.id = id
        self.songId = songId
        self.bodyText = bodyText
        self.voiceTakeId = voiceTakeId
        self.mediaUri = mediaUri
        self.sectionRefId = sectionRefId
        self.takeRefId = takeRefId
    }
}

public struct MentionMatch: Sendable, Equatable {
    public let target: String
    public let range: Range<String.Index>

    public init(target: String, range: Range<String.Index>) {
        self.target = target
        self.range = range
    }
}

public enum NoteValidation: Sendable {
    private static let mentionPattern = "@([\\p{L}\\p{N}_-]+(?: \\d+)?)"

    public static func hasContent(bodyText: String, voiceTakeId: String?, mediaUri: String?) -> Bool {
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || voiceTakeId != nil || mediaUri != nil
    }

    public static func validate(_ draft: NoteDraft) -> (any DomainError)? {
        if hasContent(bodyText: draft.bodyText, voiceTakeId: draft.voiceTakeId, mediaUri: draft.mediaUri) {
            return nil
        }
        return DataError.invalidInput(reason: "A note needs text, a voice note, or an attachment.")
    }

    public static func mentions(in text: String) -> [String] {
        mentionMatches(in: text).map(\.target).filter { !$0.isEmpty }
    }

    public static func mentionMatches(in text: String) -> [MentionMatch] {
        guard let regex = try? NSRegularExpression(pattern: mentionPattern) else {
            return []
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: nsRange).compactMap { match in
            guard let fullRange = Range(match.range(at: 0), in: text),
                  let captureRange = Range(match.range(at: 1), in: text) else {
                return nil
            }
            let target = text[captureRange].trimmingCharacters(in: .whitespacesAndNewlines)
            return MentionMatch(target: target, range: fullRange)
        }
    }
}
