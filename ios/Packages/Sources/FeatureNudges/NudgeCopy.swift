import Foundation
import SongPadModel

/// Gentle, non-guilt-inducing copy for nudges and user-scheduled reminders.
public enum NudgeCopy: Sendable {
    public struct Text: Sendable, Equatable, Hashable {
        public let title: String
        public let body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    public static func forCandidate(_ candidate: NudgeCandidate) -> Text {
        switch candidate.kind {
        case .emptySection:
            return Text(
                title: candidate.songName.map { "A blank space in \"\($0)\"" } ?? "A section is waiting for words",
                body: "There's a section with no lyrics yet. Even one line is a start."
            )
        case .unassignedTake:
            return Text(
                title: "A loose idea is waiting",
                body: "A take from a couple of days ago isn't in a song yet. Give it a home when you have a minute."
            )
        case .staleInvestedSong:
            return Text(
                title: candidate.songName.map { "\"\($0)\" might like a listen" } ?? "A song might like a listen",
                body: "It has lyrics and takes. Fresh ears sometimes find the next line."
            )
        case .userReminder:
            return Text(
                title: "Reminder",
                body: "You asked to come back to this."
            )
        }
    }

    public static func forReminder(targetName: String?, isTake: Bool, preset: ReminderPreset) -> Text {
        let trimmed = targetName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = (trimmed?.isEmpty == false) ? trimmed : nil
        let title: String
        if let label {
            title = "Reminder: \"\(label)\""
        } else if isTake {
            title = "Take reminder"
        } else {
            title = "Song reminder"
        }

        let body: String
        switch preset {
        case .laterToday:
            body = "You asked to come back to this later today."
        case .tomorrow:
            body = "You asked to revisit this tomorrow."
        case .in3Days:
            body = "You asked to revisit this in a few days."
        }
        return Text(title: title, body: body)
    }
}
