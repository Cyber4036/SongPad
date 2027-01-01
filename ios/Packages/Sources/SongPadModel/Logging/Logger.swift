import Foundation

/// Tiny logging seam so core modules remain platform-independent.
public protocol Logger: Sendable {
    func d(_ tag: String, _ message: String)
    func i(_ tag: String, _ message: String)
    func w(_ tag: String, _ message: String, error: (any Error)?)
    func e(_ tag: String, _ message: String, error: (any Error)?)
}

public extension Logger {
    func w(_ tag: String, _ message: String) {
        w(tag, message, error: nil)
    }

    func e(_ tag: String, _ message: String) {
        e(tag, message, error: nil)
    }

    func error(_ tag: String, _ error: any DomainError) {
        e(tag, "\(type(of: error)): \(error.message)", error: error)
    }
}

public struct NoopLogger: Logger, Sendable {
    public static let shared = NoopLogger()

    public init() {}

    public func d(_ tag: String, _ message: String) {}
    public func i(_ tag: String, _ message: String) {}
    public func w(_ tag: String, _ message: String, error: (any Error)?) {}
    public func e(_ tag: String, _ message: String, error: (any Error)?) {}
}
