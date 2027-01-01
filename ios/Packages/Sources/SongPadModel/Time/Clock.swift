import Foundation

/// Wall-clock source. Injected so every timestamp in the domain is testable.
public protocol Clock: Sendable {
    func nowMillis() -> Int64
}

public struct SystemClock: Clock, Sendable {
    public static let shared = SystemClock()

    public init() {}

    public func nowMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }
}
