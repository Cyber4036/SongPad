import Foundation
import SongPadModel

#if canImport(AVFAudio)
import AVFAudio
#endif

public enum AudioSessionOwner: String, Hashable, Sendable {
    case capture
    case piano
    case playback
}

public enum AudioSessionCategoryKind: String, Equatable, Sendable {
    case playAndRecord
    case playback
}

protocol AudioSessionDriver: Sendable {
    func configurePlayAndRecord(
        sampleRate: Double,
        ioBufferDuration: TimeInterval,
        configureHardwarePreferences: Bool
    ) throws
    func configurePlayback() throws
    func setActive(_ active: Bool, notifyOthersOnDeactivation: Bool) throws
    func isHeadphonesOrExternalOutput() -> Bool
}

private struct SystemAudioSessionDriver: AudioSessionDriver {
    func configurePlayAndRecord(
        sampleRate: Double,
        ioBufferDuration: TimeInterval,
        configureHardwarePreferences: Bool
    ) throws {
        #if os(iOS) || os(tvOS) || os(watchOS)
        let session = AVAudioSession.sharedInstance()
        #if compiler(>=6.2)
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP]
        #else
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
        #endif
        if session.category != .playAndRecord || session.mode != .default || session.categoryOptions != options {
            try session.setCategory(.playAndRecord, mode: .default, options: options)
        }
        if configureHardwarePreferences {
            try? session.setPreferredSampleRate(sampleRate)
            try? session.setPreferredIOBufferDuration(ioBufferDuration)
        }
        #endif
    }

    func configurePlayback() throws {
        #if os(iOS) || os(tvOS) || os(watchOS)
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback || session.mode != .default || !session.categoryOptions.isEmpty {
            try session.setCategory(.playback, mode: .default, options: [])
        }
        #endif
    }

    func setActive(_ active: Bool, notifyOthersOnDeactivation: Bool) throws {
        #if os(iOS) || os(tvOS) || os(watchOS)
        let session = AVAudioSession.sharedInstance()
        if active {
            try session.setActive(true)
        } else if notifyOthersOnDeactivation {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } else {
            try session.setActive(false)
        }
        #endif
    }

    func isHeadphonesOrExternalOutput() -> Bool {
        #if os(iOS) || os(tvOS) || os(watchOS)
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return outputs.contains { output in
            switch output.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio, .lineOut:
                return true
            default:
                return false
            }
        }
        #else
        return false
        #endif
    }
}

/// Manages `AVAudioSession` configuration, owner reference counting, interruption notifications,
/// and route-change notifications. Never auto-resumes after an interruption: the user must
/// explicitly Resume, Save, or Discard.
public final class AudioSessionGuard: @unchecked Sendable {
    private let lock = NSLock()
    private let driver: any AudioSessionDriver
    private var _activeOwners: Set<AudioSessionOwner> = []
    private var _lastConfiguredCategory: AudioSessionCategoryKind?
    private var interruptionObserver: (any NSObjectProtocol)?
    private var routeObserver: (any NSObjectProtocol)?

    public var activeOwners: Set<AudioSessionOwner> {
        lock.lock()
        defer { lock.unlock() }
        return _activeOwners
    }

    public var lastConfiguredCategory: AudioSessionCategoryKind? {
        lock.lock()
        defer { lock.unlock() }
        return _lastConfiguredCategory
    }

    public convenience init() {
        self.init(driver: SystemAudioSessionDriver())
    }

    init(driver: any AudioSessionDriver) {
        self.driver = driver
    }

    deinit {
        unregisterObservers()
    }

    public func configureForCapture(owner: AudioSessionOwner = .capture) throws {
        lock.lock()
        let wasPresent = _activeOwners.contains(owner)
        _activeOwners.insert(owner)
        lock.unlock()

        do {
            try driver.configurePlayAndRecord(
                sampleRate: Double(AudioFormat.sampleRate),
                ioBufferDuration: 0.010,
                configureHardwarePreferences: true
            )
            try driver.setActive(true, notifyOthersOnDeactivation: false)
            lock.lock()
            _lastConfiguredCategory = .playAndRecord
            lock.unlock()
        } catch {
            if !wasPresent {
                lock.lock()
                _activeOwners.remove(owner)
                lock.unlock()
            }
            throw error
        }
    }

    public func configureForPlayback() throws {
        lock.lock()
        let wasPresent = _activeOwners.contains(.playback)
        _activeOwners.insert(.playback)
        let preservePlayAndRecord = _activeOwners.contains(.capture) ||
            _activeOwners.contains(.piano) ||
            CaptureSessionFlag.isActive
        lock.unlock()

        do {
            if preservePlayAndRecord {
                try driver.configurePlayAndRecord(
                    sampleRate: Double(AudioFormat.sampleRate),
                    ioBufferDuration: 0.010,
                    configureHardwarePreferences: false
                )
            } else {
                try driver.configurePlayback()
            }
            try driver.setActive(true, notifyOthersOnDeactivation: false)
            lock.lock()
            _lastConfiguredCategory = preservePlayAndRecord ? .playAndRecord : .playback
            lock.unlock()
        } catch {
            if !wasPresent {
                lock.lock()
                _activeOwners.remove(.playback)
                lock.unlock()
            }
            throw error
        }
    }

    public func deactivate(owner: AudioSessionOwner = .capture) {
        lock.lock()
        _activeOwners.remove(owner)
        let shouldDeactivate = _activeOwners.isEmpty && !CaptureSessionFlag.isActive
        lock.unlock()

        if shouldDeactivate {
            try? driver.setActive(false, notifyOthersOnDeactivation: true)
        }
    }

    public func isHeadphonesOrExternalOutput() -> Bool {
        driver.isHeadphonesOrExternalOutput()
    }

    public func registerObservers(onInterrupted: @escaping @Sendable (InterruptionReason) -> Void) {
        unregisterObservers()

        #if os(iOS) || os(tvOS) || os(watchOS)
        let center = NotificationCenter.default

        let interToken = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { notification in
            guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
                return
            }
            switch type {
            case .began:
                onInterrupted(.focusLossTransient)
            case .ended:
                // Never auto-resume after an interruption.
                break
            @unknown default:
                break
            }
        }

        let routeToken = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { notification in
            guard let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
                  reason == .oldDeviceUnavailable else {
                return
            }
            let prevRoute = notification.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            let prevOutputs = prevRoute?.outputs ?? []
            let wasBluetooth = prevOutputs.contains {
                $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE
            }
            if wasBluetooth {
                onInterrupted(.bluetoothDisconnected)
            } else {
                let wasWired = prevOutputs.contains {
                    $0.portType == .headphones || $0.portType == .lineOut || $0.portType == .usbAudio
                }
                if wasWired {
                    onInterrupted(.headphonesUnplugged)
                }
            }
        }

        lock.lock()
        interruptionObserver = interToken
        routeObserver = routeToken
        lock.unlock()
        #endif
    }

    public func unregisterObservers() {
        lock.lock()
        let interToken = interruptionObserver
        let routeToken = routeObserver
        interruptionObserver = nil
        routeObserver = nil
        lock.unlock()

        let center = NotificationCenter.default
        if let interToken { center.removeObserver(interToken) }
        if let routeToken { center.removeObserver(routeToken) }
    }
}
