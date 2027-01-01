import Foundation

public enum PermissionState: Sendable, Equatable, Hashable {
    case granted
    case denied
    case needsRationale
    case permanentlyDenied
    case unknown
}

/// Cross-feature contract for querying and requesting microphone recording permission.
public protocol MicrophonePermissionServicing: Sendable {
    func currentStatus() -> PermissionState
    func requestPermission() async -> PermissionState
    @MainActor func openAppSettings()
}

public extension MicrophonePermissionServicing {
    @MainActor func openAppSettings() {}
}

public enum StorageState: Sendable, Equatable, Hashable {
    case normal(freeBytes: Int64)
    case low(freeBytes: Int64)
    case critical(freeBytes: Int64)

    public var freeBytes: Int64 {
        switch self {
        case .normal(let bytes), .low(let bytes), .critical(let bytes):
            return bytes
        }
    }

    public static func of(
        freeBytes: Int64,
        lowThreshold: Int64,
        criticalThreshold: Int64
    ) -> StorageState {
        if freeBytes < criticalThreshold {
            return .critical(freeBytes: freeBytes)
        } else if freeBytes < lowThreshold {
            return .low(freeBytes: freeBytes)
        } else {
            return .normal(freeBytes: freeBytes)
        }
    }
}

public enum QualityDisclosureState: Sendable, Equatable, Hashable {
    case hidden
    case firstSaveDisclosure(currentModeLabel: String)
}
