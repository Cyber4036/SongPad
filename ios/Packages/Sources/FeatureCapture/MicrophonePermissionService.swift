#if canImport(AVFAudio)
import AVFAudio
#endif
import Foundation
import SongPadModel
#if canImport(UIKit)
import UIKit
#endif

/// Microphone permission implementation using `AVAudioApplication.requestRecordPermission()`
/// and Settings deep-link when permanently denied, conforming to `SongPadModel.MicrophonePermissionServicing`.
public final class MicrophonePermissionService: MicrophonePermissionServicing, @unchecked Sendable {
    private let settingsOpener: @MainActor @Sendable () -> Void

    public init(settingsOpener: (@MainActor @Sendable () -> Void)? = nil) {
        self.settingsOpener = settingsOpener ?? {
            #if canImport(UIKit) && !os(watchOS)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
            #endif
        }
    }

    public func currentStatus() -> PermissionState {
        #if canImport(AVFAudio)
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return .granted
        case .denied:
            return .permanentlyDenied
        case .undetermined:
            return .unknown
        @unknown default:
            return .unknown
        }
        #else
        return .unknown
        #endif
    }

    public func requestPermission() async -> PermissionState {
        #if canImport(AVFAudio)
        let current = currentStatus()
        if current == .granted {
            return .granted
        }
        let granted = await AVAudioApplication.requestRecordPermission()
        if granted {
            return .granted
        }
        // On iOS, once denied, the system prompt will not be shown again; user must enable it in Settings.
        return .permanentlyDenied
        #else
        return .denied
        #endif
    }

    @MainActor
    public func openAppSettings() {
        settingsOpener()
    }
}
