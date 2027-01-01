import Foundation
import SongPadMIDI

/// Seam allowing `FeatureCapture` to open `events.log` for a `takeId` right before the first
/// MIDI key event without tightly coupling `CaptureStore` to a concrete `MidiCaptureEngine` type.
public protocol MidiTakeBinder: Sendable {
    func beginTake(_ takeId: String)
}

public struct NoopMidiTakeBinder: MidiTakeBinder {
    public init() {}
    public func beginTake(_ takeId: String) {}
}

public struct ClosureMidiTakeBinder: MidiTakeBinder {
    private let handler: @Sendable (String) -> Void

    public init(_ handler: @escaping @Sendable (String) -> Void) {
        self.handler = handler
    }

    public func beginTake(_ takeId: String) {
        handler(takeId)
    }
}

public final class MidiCaptureEngineBinder: MidiTakeBinder {
    private let engine: MidiCaptureEngineImpl

    public init(engine: MidiCaptureEngineImpl) {
        self.engine = engine
    }

    public func beginTake(_ takeId: String) {
        engine.beginTake(takeId)
    }
}
