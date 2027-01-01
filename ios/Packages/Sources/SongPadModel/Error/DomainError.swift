import Foundation

/// Every `Result` failure in the domain contracts carries a `DomainError` — never a raw exception.
public protocol DomainError: Error, Sendable {
    var message: String { get }
}

public enum CaptureError: DomainError, Equatable, Hashable, Sendable {
    case permissionDenied
    case audioFocusNotGranted
    case streamOpenFailed(detail: String)
    case lowStorage(freeBytes: Int64)
    case alreadyRecording
    case notRecording
    case nothingCaptured
    case io(detail: String)

    public var message: String {
        switch self {
        case .permissionDenied:
            return "Microphone permission was not granted."
        case .audioFocusNotGranted:
            return "Another app holds audio focus."
        case .streamOpenFailed(let detail):
            return "Could not open the microphone: \(detail)"
        case .lowStorage:
            return "Not enough free storage to record safely."
        case .alreadyRecording:
            return "A recording is already in progress."
        case .notRecording:
            return "No recording is in progress."
        case .nothingCaptured:
            return "The recording was too short to keep."
        case .io(let detail):
            return "Could not write the recording: \(detail)"
        }
    }
}

public enum PlaybackError: DomainError, Equatable, Hashable, Sendable {
    case sourceUnavailable(detail: String)
    case decoder(detail: String)

    public var message: String {
        switch self {
        case .sourceUnavailable(let detail):
            return "This take can't be played: \(detail)"
        case .decoder(let detail):
            return "Playback failed: \(detail)"
        }
    }
}

public enum DataError: DomainError, Equatable, Hashable, Sendable {
    case notFound(entity: String, id: String)
    case invalidInput(reason: String)
    case conflict(reason: String)
    case io(detail: String)
    case unexpected(detail: String)

    public static func unexpected(_ cause: any Error) -> DataError {
        let desc = cause.localizedDescription
        return .unexpected(detail: desc.isEmpty ? String(describing: type(of: cause)) : desc)
    }

    public var message: String {
        switch self {
        case .notFound(let entity, let id):
            return "\(entity) \(id) was not found."
        case .invalidInput(let reason):
            return reason
        case .conflict(let reason):
            return reason
        case .io(let detail):
            return "Storage error: \(detail)"
        case .unexpected(let detail):
            return detail
        }
    }
}

public enum MidiError: DomainError, Equatable, Hashable, Sendable {
    case io(detail: String)

    public var message: String {
        switch self {
        case .io(let detail):
            return "Could not write MIDI: \(detail)"
        }
    }
}

public enum ExportError: DomainError, Equatable, Hashable, Sendable {
    case nothingToExport
    case encoderUnavailable(format: String)
    case io(detail: String)
    case cancelled

    public var message: String {
        switch self {
        case .nothingToExport:
            return "There is nothing to export yet."
        case .encoderUnavailable(let format):
            return "\(format) export isn't available on this device."
        case .io(let detail):
            return "Export failed: \(detail)"
        case .cancelled:
            return "Export cancelled."
        }
    }
}

public enum PianoError: DomainError, Equatable, Hashable, Sendable {
    case streamOpenFailed(detail: String)

    public var message: String {
        switch self {
        case .streamOpenFailed(let detail):
            return "Could not start the piano sound: \(detail)"
        }
    }
}

public enum NudgeError: DomainError, Equatable, Hashable, Sendable {
    case notificationsDisabled
    case io(detail: String)

    public var message: String {
        switch self {
        case .notificationsDisabled:
            return "Notifications are turned off."
        case .io(let detail):
            return detail
        }
    }
}

/// Carrier so a `DomainError` can travel inside Swift `Result<T, DomainException>`.
public struct DomainException: Error, LocalizedError, Sendable {
    public let error: any DomainError

    public init(_ error: any DomainError) {
        self.error = error
    }

    public var errorDescription: String? {
        error.message
    }
}

public typealias DomainResult<T> = Result<T, DomainException>

public func domainFailure<T>(_ error: any DomainError) -> Result<T, DomainException> {
    .failure(DomainException(error))
}

public extension Error {
    var domainError: any DomainError {
        if let domainException = self as? DomainException {
            return domainException.error
        }
        if let domainErr = self as? any DomainError {
            return domainErr
        }
        return DataError.unexpected(self)
    }
}

public extension Result {
    var domainErrorOrNull: (any DomainError)? {
        switch self {
        case .success:
            return nil
        case .failure(let error):
            return error.domainError
        }
    }

    @discardableResult
    func onDomainFailure(_ block: (any DomainError) -> Void) -> Result<Success, Failure> {
        if case .failure(let error) = self {
            block(error.domainError)
        }
        return self
    }
}

public func runDomain<T>(
    _ mapper: (any Error) -> any DomainError,
    _ block: () throws -> T
) -> Result<T, DomainException> {
    do {
        return .success(try block())
    } catch let error as DomainException {
        return .failure(error)
    } catch let error as any DomainError {
        return .failure(DomainException(error))
    } catch {
        return domainFailure(mapper(error))
    }
}

public func runDomainAsync<T>(
    _ mapper: (any Error) -> any DomainError,
    _ block: () async throws -> T
) async throws -> Result<T, DomainException> {
    do {
        return .success(try await block())
    } catch is CancellationError {
        throw CancellationError()
    } catch let error as DomainException {
        return .failure(error)
    } catch let error as any DomainError {
        return .failure(DomainException(error))
    } catch {
        return domainFailure(mapper(error))
    }
}
