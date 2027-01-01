import XCTest
@testable import SongPadModel

final class LyricsDraftStoreTests: XCTestCase {
    func testFileLyricsDraftStorePersistsImmediatelyToDiskAndRecoversAfterRestart() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("songpad-drafts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store1 = FileLyricsDraftStore(rootDir: dir)
        store1.putDraft(sectionId: "sec-1", bodyText: "First line typed", updatedAtMillis: 1_000)
        store1.putDraft(sectionId: "sec-1", bodyText: "First line typed\nSecond line in flight", updatedAtMillis: 1_050)
        store1.putDraft(sectionId: "sec-2", bodyText: "Chorus hook draft", updatedAtMillis: 1_100)

        let recoveredStore = FileLyricsDraftStore(rootDir: dir)
        XCTAssertEqual(recoveredStore.getDraft(sectionId: "sec-1")?.bodyText, "First line typed\nSecond line in flight")
        XCTAssertEqual(recoveredStore.getDraft(sectionId: "sec-1")?.updatedAtMillis, 1_050)
        XCTAssertEqual(recoveredStore.getDraft(sectionId: "sec-2")?.bodyText, "Chorus hook draft")

        recoveredStore.removeDraft(sectionId: "sec-1")
        let afterRemoveStore = FileLyricsDraftStore(rootDir: dir)
        XCTAssertNil(afterRemoveStore.getDraft(sectionId: "sec-1"))
        XCTAssertEqual(afterRemoveStore.getDraft(sectionId: "sec-2")?.bodyText, "Chorus hook draft")

        afterRemoveStore.clear()
        let afterClearStore = FileLyricsDraftStore(rootDir: dir)
        XCTAssertTrue(afterClearStore.currentDrafts.isEmpty)
    }

    func testLyricsDocumentWithDraftsOverlaysUncommittedLocalDraftsOntoSections() {
        let baseMeta = SyncMeta.create(now: 500)
        let doc = LyricsDocument(
            id: "doc-1",
            songId: "song-1",
            sections: [
                Section(id: "sec-1", documentId: "doc-1", tag: .verse, customLabel: nil, number: 1, bodyText: "Old saved text", sortOrder: 0, meta: baseMeta),
                Section(id: "sec-2", documentId: "doc-1", tag: .chorus, customLabel: nil, number: nil, bodyText: "Saved chorus", sortOrder: 1, meta: baseMeta),
            ],
            meta: baseMeta,
            name: "Song"
        )
        let drafts = [
            "sec-1": SectionDraft(sectionId: "sec-1", bodyText: "New unsaved draft text", updatedAtMillis: 900)
        ]
        let merged = doc.withDrafts(drafts)
        XCTAssertEqual(merged.sections[0].bodyText, "New unsaved draft text")
        XCTAssertEqual(merged.sections[0].meta.updatedAt, 900)
        XCTAssertEqual(merged.sections[1].bodyText, "Saved chorus")
        XCTAssertEqual(merged.meta.updatedAt, 900)
    }
}
