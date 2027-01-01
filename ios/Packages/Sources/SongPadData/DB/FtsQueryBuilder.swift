import Foundation

/// Escapes and tokenizes raw search input before it reaches FTS5 `MATCH`.
public enum FtsQueryBuilder: Sendable {
    private static let maxTokens = 16
    private static let separatorPattern = "[\\s\"*():^\\-+|,;.!?/\\\\\\[\\]{}<>=~`'“”‘’]+"
    private static let separatorRegex: NSRegularExpression? = try? NSRegularExpression(pattern: separatorPattern)

    /// Returns `nil` when input has no searchable token.
    public static func build(_ rawInput: String) -> String? {
        let tokens = tokenize(rawInput)
        guard !tokens.isEmpty else { return nil }
        let lastIndex = tokens.count - 1
        return tokens.enumerated().map { index, token in
            let escaped = token.replacingOccurrences(of: "\"", with: "\"\"")
            let quoted = "\"\(escaped)\""
            return index == lastIndex ? "\(quoted)*" : quoted
        }.joined(separator: " ")
    }

    public static func tokenize(_ rawInput: String) -> [String] {
        guard !rawInput.isEmpty else { return [] }
        guard let regex = separatorRegex else {
            return rawInput
                .components(separatedBy: .whitespacesAndNewlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(maxTokens)
                .map { $0 }
        }

        let nsRange = NSRange(rawInput.startIndex..<rawInput.endIndex, in: rawInput)
        let matches = regex.matches(in: rawInput, range: nsRange)
        var tokens: [String] = []
        var cursor = rawInput.startIndex

        for match in matches {
            guard let range = Range(match.range, in: rawInput) else { continue }
            let slice = rawInput[cursor..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty {
                tokens.append(slice)
                if tokens.count >= maxTokens { return tokens }
            }
            cursor = range.upperBound
        }

        let tail = rawInput[cursor..<rawInput.endIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty && tokens.count < maxTokens {
            tokens.append(tail)
        }
        return tokens
    }
}
