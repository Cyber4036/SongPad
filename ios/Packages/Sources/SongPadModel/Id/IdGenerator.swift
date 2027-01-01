import Foundation

/// Primary-key generator for every user-data row. Production uses `UuidV7`.
public protocol IdGenerator: Sendable {
    func newId() -> String
}
