import Foundation
import SongPadModel
import SwiftUI
import XCTest
@testable import SongPadUI

final class SongPadFontsAndComponentsTests: XCTestCase {
    func testFontPostScriptNamesAndWeightMapping() {
        XCTAssertEqual(SongPadFonts.caprasimoPostScriptName, "Caprasimo-Regular")
        XCTAssertEqual(SongPadFonts.figtreePostScriptName(for: .regular), "Figtree-Regular")
        XCTAssertEqual(SongPadFonts.figtreePostScriptName(for: .medium), "Figtree-Medium")
        XCTAssertEqual(SongPadFonts.figtreePostScriptName(for: .semibold), "Figtree-SemiBold")
        XCTAssertEqual(SongPadFonts.figtreePostScriptName(for: .bold), "Figtree-Bold")
        XCTAssertEqual(SongPadFonts.figtreePostScriptName(for: .heavy), "Figtree-Bold")
    }

    func testRegisterIfNeededHandlesMissingAndRepoFontsSafely() {
        // Safe no-op when bundle has no font resources.
        let emptyReport = SongPadFonts.registerIfNeeded(bundle: .main, additionalSearchDirectories: [])
        XCTAssertTrue(emptyReport.errors.isEmpty)

        // When repo root is mounted relative to #filePath, verify real TTF registration succeeds and is idempotent.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // SongPadUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // SongPad
        let fontDir = repoRoot.appendingPathComponent("core/ui/src/main/res/font", isDirectory: true)
        if FileManager.default.fileExists(atPath: fontDir.appendingPathComponent("caprasimo_regular.ttf").path) {
            let first = SongPadFonts.registerIfNeeded(bundle: .main, additionalSearchDirectories: [fontDir])
            XCTAssertTrue(first.errors.isEmpty)
            XCTAssertEqual(first.registeredURLs.count + first.alreadyAvailableCount, 2)
            XCTAssertTrue(SongPadFonts.isPostScriptFontAvailable(SongPadFonts.caprasimoPostScriptName))
            XCTAssertTrue(SongPadFonts.isPostScriptFontAvailable(SongPadFonts.figtreeRegularPostScriptName))

            let second = SongPadFonts.registerIfNeeded(bundle: .main, additionalSearchDirectories: [fontDir])
            XCTAssertTrue(second.errors.isEmpty)
            XCTAssertEqual(second.alreadyAvailableCount, 2)
        }
    }

    func testReducePeaksBucketsToRequestedBarCount() {
        XCTAssertEqual(reducePeaks([], barCount: 8), Array(repeating: Float(0), count: 8))
        XCTAssertEqual(reducePeaks([0.1, 0.9, 0.2, 0.4], barCount: 2), [0.9, 0.4])
        XCTAssertEqual(reducePeaks([0.5], barCount: 0), [])

        let idle = WaveformGeometry.idleWave(barCount: 64)
        XCTAssertEqual(idle.count, 64)
        XCTAssertTrue(idle.allSatisfy { $0 >= 0.08 && $0 <= 1.0 })
    }

    func testReminderPresetsAndSheetItemBridge() {
        XCTAssertEqual(
            ReminderPresetOption.defaults.map(\.label),
            ["Later today", "Tomorrow", "In 3 days"]
        )
        XCTAssertEqual(
            ReminderPresetOption.defaults.map(\.rawValue),
            ["LATER_TODAY", "TOMORROW", "IN_3_DAYS"]
        )

        let item = ReminderItem(
            id: "r1",
            targetSongId: "s1",
            targetTakeId: "t1",
            title: "Bridge idea",
            body: "Check chorus transition",
            dueAtMillis: 1_000,
            preset: .tomorrow,
            isDue: true,
            isRead: false,
            meta: SyncMeta(createdAt: 500, updatedAt: 500)
        )
        let row = ReminderSheetItem(from: item, songTitle: "Blue Skies", takeTitle: "Take 2", dueLabel: "Due now")
        XCTAssertEqual(row.id, "r1")
        XCTAssertEqual(row.songId, "s1")
        XCTAssertEqual(row.takeId, "t1")
        XCTAssertEqual(row.presetLabel, "Tomorrow")
        XCTAssertTrue(row.isDue)
        XCTAssertFalse(row.isRead)
    }

    func testDesignTokenConstantsMatchSpec() {
        XCTAssertEqual(Radii.sm, 8)
        XCTAssertEqual(Radii.tag, 12)
        XCTAssertEqual(Radii.md, 16)
        XCTAssertEqual(Radii.card, 24)
        XCTAssertEqual(Radii.lg, 28)
        XCTAssertEqual(Radii.sheet, 32)
        XCTAssertEqual(Radii.pill, 999)
        XCTAssertEqual(Dimens.minTouchTarget, 48)
        XCTAssertEqual(Dimens.waveformHeight, 78)
    }
}
