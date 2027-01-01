import XCTest
@testable import SongPadModel

final class SectionOrderingTests: XCTestCase {
    private func section(
        _ id: String,
        _ tag: SectionTag,
        _ order: Int,
        custom: String? = nil,
        body: String = ""
    ) -> Section {
        Section(
            id: id,
            documentId: "doc",
            tag: tag,
            customLabel: custom,
            number: nil,
            bodyText: body,
            sortOrder: order,
            meta: .create(now: 0)
        )
    }

    func testInsertRenumbersContiguousSortOrders() {
        let list = [section("a", .verse, 0), section("b", .chorus, 1)]
        let out = SectionOrdering.insert(list, section: section("c", .bridge, 99), at: 1)
        XCTAssertEqual(out.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(out.map(\.sortOrder), [0, 1, 2])
    }

    func testMoveClampsAndKeepsOrdersContiguous() {
        let list = [section("a", .verse, 0), section("b", .chorus, 1), section("c", .verse, 2)]
        let out = SectionOrdering.move(list, sectionId: "c", toIndex: 0)
        XCTAssertEqual(out.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(SectionOrdering.move(list, sectionId: "a", toIndex: 50).map(\.id), ["b", "c", "a"])
    }

    func testRenumberGivesVerse1AndVerse2ButLoneChorusStaysUnnumberedAndCustomNeverNumbered() {
        let list = [
            section("a", .verse, 0),
            section("b", .chorus, 1),
            section("c", .verse, 2),
            section("d", .custom, 3, custom: "Drop"),
            section("e", .custom, 4, custom: "Outro Tag"),
        ]
        let out = SectionOrdering.renumber(list)
        XCTAssertEqual(out.map(\.displayLabel), ["Verse 1", "Chorus", "Verse 2", "Drop", "Outro Tag"])
        XCTAssertNil(out[3].number)
        XCTAssertNil(out[4].number)
    }

    func testPlainTextRenderListsSectionsInOrderWithLabels() {
        let doc = LyricsDocument(
            id: "doc",
            songId: "song",
            sections: SectionOrdering.renumber([
                section("a", .verse, 1, body: "second"),
                section("b", .intro, 0, body: "first"),
            ]),
            meta: .create(now: 0)
        )
        XCTAssertEqual(doc.plainText, "[Intro]\nfirst\n\n[Verse]\nsecond")
    }
}
