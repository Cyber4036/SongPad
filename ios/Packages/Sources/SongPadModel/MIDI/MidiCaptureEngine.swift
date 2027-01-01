import Foundation

public struct MidiEvent: Sendable, Equatable, Hashable {
    public let frameIndex: Int64
    public let note: Int
    public let velocity: Int
    public let isNoteOn: Bool

    public init(frameIndex: Int64, note: Int, velocity: Int, isNoteOn: Bool) {
        precondition((0...127).contains(note), "note out of range: \(note)")
        precondition((0...127).contains(velocity), "velocity out of range: \(velocity)")
        self.frameIndex = frameIndex
        self.note = note
        self.velocity = velocity
        self.isNoteOn = isNoteOn
    }
}

public protocol MidiCaptureEngine: Sendable {
    func onKeyDown(note: Int, velocity: Int, eventTimeNanos: Int64)
    func onKeyUp(note: Int, eventTimeNanos: Int64)
    func commit(takeId: String) async -> Result<MidiAsset?, DomainException>
    func reset()
}
