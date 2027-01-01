import Foundation

public enum AutoIncrementNaming: Sendable {
    public static let lyricPrefix = "Lyric"

    public static func takePrefix(_ type: TakeType) -> String {
        switch type {
        case .voice: return "Voice take"
        case .piano: return "Piano take"
        case .voicePiano: return "Voice + Piano take"
        }
    }

    public static func nextName(prefix: String, existingNames: any Sequence<String>) -> String {
        let trimmedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let escaped = NSRegularExpression.escapedPattern(for: trimmedPrefix)
        let pattern = "^\(escaped)(?:\\s+(\\d+))?$"
        let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        var maxNumber = 0
        for raw in existingNames {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let regex else { continue }
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            guard let match = regex.firstMatch(in: trimmed, range: nsRange) else { continue }
            let num: Int
            if match.numberOfRanges > 1,
               match.range(at: 1).location != NSNotFound,
               let captureRange = Range(match.range(at: 1), in: trimmed),
               let parsed = Int(trimmed[captureRange]) {
                num = parsed
            } else {
                num = 1
            }
            if num > maxNumber {
                maxNumber = num
            }
        }
        return "\(trimmedPrefix) \(maxNumber + 1)"
    }
}
