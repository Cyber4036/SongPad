import Foundation

/// Process-level "a capture is active" flag (§9.3 rule 4).
public enum CaptureSessionFlag: Sendable {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var active = false

        var isActive: Bool {
            lock.lock()
            defer { lock.unlock() }
            return active
        }

        func set(_ value: Bool) {
            lock.lock()
            active = value
            lock.unlock()
        }
    }

    private static let box = Box()

    public static var isActive: Bool { box.isActive }
    public static func set(_ value: Bool) { box.set(value) }
}
