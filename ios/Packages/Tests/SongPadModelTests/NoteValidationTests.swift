import XCTest
@testable import SongPadModel

final class NoteValidationTests: XCTestCase {
    func testEmptyNoteIsRejectedAnyContentIsAccepted() {
        XCTAssertNotNil(NoteValidation.validate(NoteDraft(songId: "s")))
        XCTAssertNotNil(NoteValidation.validate(NoteDraft(songId: "s", bodyText: "   ")))
        XCTAssertNil(NoteValidation.validate(NoteDraft(songId: "s", bodyText: "idea")))
        XCTAssertNil(NoteValidation.validate(NoteDraft(songId: "s", voiceTakeId: "t")))
        XCTAssertNil(NoteValidation.validate(NoteDraft(songId: "s", mediaUri: "notes/n/image.jpg")))
    }

    func testMentionsAreParsedFromComposerText() {
        XCTAssertEqual(
            NoteValidation.mentions(in: "try @Chorus louder, ref @Verse 2 and @Take 3"),
            ["Chorus", "Verse 2", "Take 3"]
        )
        XCTAssertTrue(NoteValidation.mentions(in: "no mentions here").isEmpty)
    }

    func testMentionMatchesRangesLineUpWithSameTokens() {
        let text = "try @Chorus louder, ref @Verse 2"
        let matches = NoteValidation.mentionMatches(in: text)
        XCTAssertEqual(matches.map(\.target), ["Chorus", "Verse 2"])
        XCTAssertEqual(matches.map { String(text[$0.range]) }, ["@Chorus", "@Verse 2"])
    }
}
