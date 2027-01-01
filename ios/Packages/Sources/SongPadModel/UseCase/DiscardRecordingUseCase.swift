import Foundation

public final class DiscardRecordingUseCase: Sendable {
    private let engine: any AudioRecorderEngine
    private let midi: any MidiCaptureEngine

    public init(engine: any AudioRecorderEngine, midi: any MidiCaptureEngine) {
        self.engine = engine
        self.midi = midi
    }

    public func invoke() async -> Result<Void, DomainException> {
        midi.reset()
        return await engine.discard()
    }
}
