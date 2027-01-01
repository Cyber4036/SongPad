import Foundation
import SongPadUI
import SwiftUI

/// FTS5 `snippet()` marks hits with `<b>…</b>`. Only that one marker pair is honored; anything else
/// in the text — including user-typed angle brackets — is rendered literally.
public enum SnippetHighlight: Sendable {
    private static let openTag = "<b>"
    private static let closeTag = "</b>"

    public struct HighlightRun: Sendable, Equatable, Hashable {
        public let text: String
        public let isHighlighted: Bool

        public init(text: String, isHighlighted: Bool) {
            self.text = text
            self.isHighlighted = isHighlighted
        }
    }

    /// Pure split for tests: alternating `(text, isHighlighted)` runs with empty segments omitted.
    public static func runs(_ snippet: String) -> [HighlightRun] {
        guard !snippet.isEmpty else { return [] }
        var out: [HighlightRun] = []
        var cursor = snippet.startIndex

        while cursor < snippet.endIndex {
            guard let openRange = snippet.range(of: openTag, range: cursor..<snippet.endIndex) else {
                let tail = String(snippet[cursor...])
                if !tail.isEmpty {
                    out.append(HighlightRun(text: tail, isHighlighted: false))
                }
                break
            }

            if openRange.lowerBound > cursor {
                let plain = String(snippet[cursor..<openRange.lowerBound])
                if !plain.isEmpty {
                    out.append(HighlightRun(text: plain, isHighlighted: false))
                }
            }

            let contentStart = openRange.upperBound
            guard let closeRange = snippet.range(of: closeTag, range: contentStart..<snippet.endIndex) else {
                let tail = String(snippet[contentStart...])
                if !tail.isEmpty {
                    out.append(HighlightRun(text: tail, isHighlighted: true))
                }
                break
            }

            let highlighted = String(snippet[contentStart..<closeRange.lowerBound])
            if !highlighted.isEmpty {
                out.append(HighlightRun(text: highlighted, isHighlighted: true))
            }
            cursor = closeRange.upperBound
        }

        return out
    }

    public static func annotate(
        _ snippet: String,
        highlight: Color,
        highlightFont: Font = SongPadFonts.body(size: 13.5, weight: .bold, relativeTo: .callout)
    ) -> AttributedString {
        var result = AttributedString()
        for run in runs(snippet) {
            var segment = AttributedString(run.text)
            if run.isHighlighted {
                segment.foregroundColor = highlight
                segment.font = highlightFont
            }
            result.append(segment)
        }
        return result
    }
}
