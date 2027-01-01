import SwiftUI
import XCTest
@testable import FeatureSearch

final class SnippetHighlightTests: XCTestCase {
    func testSnippetMarkersBecomeHighlightRunsAndNothingElseIsParsed() {
        XCTAssertEqual(
            SnippetHighlight.runs("rain on the <b>window</b> tonight"),
            [
                SnippetHighlight.HighlightRun(text: "rain on the ", isHighlighted: false),
                SnippetHighlight.HighlightRun(text: "window", isHighlighted: true),
                SnippetHighlight.HighlightRun(text: " tonight", isHighlighted: false),
            ]
        )

        XCTAssertEqual(
            SnippetHighlight.runs("<b>neon</b> <b>rain</b>"),
            [
                SnippetHighlight.HighlightRun(text: "neon", isHighlighted: true),
                SnippetHighlight.HighlightRun(text: " ", isHighlighted: false),
                SnippetHighlight.HighlightRun(text: "rain", isHighlighted: true),
            ]
        )

        XCTAssertEqual(
            SnippetHighlight.runs("a <i>literal</i> <b>unterminated"),
            [
                SnippetHighlight.HighlightRun(text: "a <i>literal</i> ", isHighlighted: false),
                SnippetHighlight.HighlightRun(text: "unterminated", isHighlighted: true),
            ]
        )

        XCTAssertEqual(SnippetHighlight.runs(""), [])
    }

    func testAnnotateAppliesHighlightColorOnlyToMarkedRuns() {
        let accent = Color.orange
        let attributed = SnippetHighlight.annotate("hello <b>world</b>!", highlight: accent)
        let runs = Array(attributed.runs)
        XCTAssertEqual(runs.count, 3)
        XCTAssertEqual(String(attributed[runs[0].range].characters), "hello ")
        XCTAssertNil(runs[0].foregroundColor)
        XCTAssertEqual(String(attributed[runs[1].range].characters), "world")
        XCTAssertEqual(runs[1].foregroundColor, accent)
        XCTAssertEqual(String(attributed[runs[2].range].characters), "!")
        XCTAssertNil(runs[2].foregroundColor)
    }
}
