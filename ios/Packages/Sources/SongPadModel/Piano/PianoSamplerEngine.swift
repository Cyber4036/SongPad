import Foundation

/// Polyphonic piano sampler engine contract.
public protocol PianoSamplerEngine: Sendable {
    var loadedStream: AsyncStream<Bool> { get }
    var isLoaded: Bool { get }

    func loadAsync()
    func arm(mode: TakeType) -> Result<Void, DomainException>
    func disarm()
    func noteOn(note: Int, velocity: Int)
    func noteOff(note: Int)
    func release()
}

public extension PianoSamplerEngine {
    func arm() -> Result<Void, DomainException> {
        arm(mode: .piano)
    }
}
