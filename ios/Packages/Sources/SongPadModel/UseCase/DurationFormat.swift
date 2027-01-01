import Foundation

public enum DurationFormat: Sendable {
    public static func mmss(_ durationMs: Int64) -> String {
        let totalSeconds = (max(0, durationMs) + 500) / 1000
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        let s = totalSeconds % 60
        if h > 0 {
            return "\(h):\(twoDigits(m)):\(twoDigits(s))"
        } else {
            return "\(m):\(twoDigits(s))"
        }
    }

    private static func twoDigits(_ value: Int64) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
