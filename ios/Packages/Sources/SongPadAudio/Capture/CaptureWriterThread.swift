import CSongPadAudio
import Foundation
import SongPadModel

/// Dedicated `.userInteractive` `Foundation.Thread` draining `RingBuffer` to `PcmWriter` and `PeakReducer`.
/// Disk I/O never runs on the real-time audio callback or Swift cooperative thread pool.
public final class CaptureWriterThread: Thread, @unchecked Sendable {
    private static let drainSamples = 960 // 20 ms at 48 kHz mono
    private static let pollInterval: TimeInterval = 0.005
    private static let anchorIntervalNanos: Int64 = 1_000_000_000

    private let ringBuffer: OpaquePointer
    private let writer: PcmWriter
    private let reducer: PeakReducer
    private let clockMapping: ClockMapping
    private let onSyncCadence: @Sendable () -> Void
    private let onFramesWritten: @Sendable (Int64) -> Void
    private let onError: @Sendable (any Error) -> Void

    private let stateLock = NSLock()
    private var _shutdownRequested = false
    private var _paused = false
    private var _needsPauseSync = false
    private var _framesWritten: Int64 = 0
    private let finishedSemaphore = DispatchSemaphore(value: 0)
    private let drainBuffer: UnsafeMutablePointer<Int16>
    private var lastAnchorNanos: Int64 = 0

    public var framesWritten: Int64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _framesWritten
    }

    public init(
        ringBuffer: OpaquePointer,
        writer: PcmWriter,
        reducer: PeakReducer,
        clockMapping: ClockMapping,
        onSyncCadence: @escaping @Sendable () -> Void,
        onFramesWritten: @escaping @Sendable (Int64) -> Void = { _ in },
        onError: @escaping @Sendable (any Error) -> Void
    ) {
        self.ringBuffer = ringBuffer
        self.writer = writer
        self.reducer = reducer
        self.clockMapping = clockMapping
        self.onSyncCadence = onSyncCadence
        self.onFramesWritten = onFramesWritten
        self.onError = onError
        self.drainBuffer = UnsafeMutablePointer<Int16>.allocate(capacity: Self.drainSamples)
        super.init()
        self.name = "songpad-capture-writer"
        self.qualityOfService = .userInteractive
    }

    deinit {
        drainBuffer.deallocate()
    }

    public func setPaused(_ value: Bool) {
        stateLock.lock()
        if value && !_paused {
            _needsPauseSync = true
        } else if !value {
            _needsPauseSync = false
        }
        _paused = value
        stateLock.unlock()
    }

    public func shutdown() {
        stateLock.lock()
        _shutdownRequested = true
        stateLock.unlock()
    }

    public func waitUntilFinished(timeoutSeconds: TimeInterval = 5.0) {
        _ = finishedSemaphore.wait(timeout: .now() + timeoutSeconds)
    }

    public override func main() {
        defer {
            finishedSemaphore.signal()
        }

        do {
            while !isShutdownRequested() {
                let n = Int(songpad_ring_read(ringBuffer, drainBuffer, UInt32(Self.drainSamples)))
                if n > 0 {
                    let synced = try writer.write(drainBuffer, count: n)
                    reducer.consume(drainBuffer, count: n)
                    let frames = writer.samplesWritten / Int64(AudioFormat.channels)
                    updateFramesWritten(frames)
                    if synced {
                        onSyncCadence()
                    }
                    maybeAnchor(frames: frames)
                } else {
                    if consumePauseSyncNeeded() {
                        try writer.sync()
                    }
                    Thread.sleep(forTimeInterval: Self.pollInterval)
                }
            }

            // Final drain so a clean stop loses nothing that reached the ring.
            while true {
                let n = Int(songpad_ring_read(ringBuffer, drainBuffer, UInt32(Self.drainSamples)))
                if n <= 0 { break }
                _ = try writer.write(drainBuffer, count: n)
                reducer.consume(drainBuffer, count: n)
            }
            let finalFrames = writer.samplesWritten / Int64(AudioFormat.channels)
            updateFramesWritten(finalFrames)
            reducer.flush()
        } catch {
            onError(error)
        }
    }

    private func isShutdownRequested() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _shutdownRequested
    }

    private func consumePauseSyncNeeded() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard _paused, _needsPauseSync else { return false }
        _needsPauseSync = false
        return true
    }

    private func updateFramesWritten(_ frames: Int64) {
        stateLock.lock()
        _framesWritten = frames
        stateLock.unlock()
        onFramesWritten(frames)
    }

    private func maybeAnchor(frames: Int64) {
        let now = MonotonicClock.nowNanos()
        if now - lastAnchorNanos < Self.anchorIntervalNanos {
            return
        }
        lastAnchorNanos = now
        clockMapping.addAnchor(framePosition: frames, presentationTimeNanos: now)
    }
}
