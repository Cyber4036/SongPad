import Foundation

/// Linear least-squares mapping from monotonic host nanoseconds to audio hardware frame index.
public final class ClockMapping: @unchecked Sendable {
    private let lock = NSLock()
    private let nominalFramesPerNano: Double
    private let maxAnchors: Int
    private var _outputLatencyFrames: Int64
    private var anchorFrames: [Int64] = []
    private var anchorNanos: [Int64] = []
    private var slope: Double
    private var refFrame: Int64 = 0
    private var refNanos: Int64 = 0
    private var hasAnchor = false

    public init(
        nominalFramesPerNano: Double = Double(AudioFormat.sampleRate) / 1e9,
        maxAnchors: Int = 16,
        outputLatencyFrames: Int64 = 0
    ) {
        self.nominalFramesPerNano = nominalFramesPerNano
        self.maxAnchors = maxAnchors
        self._outputLatencyFrames = outputLatencyFrames
        self.slope = nominalFramesPerNano
    }

    public var outputLatencyFrames: Int64 {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _outputLatencyFrames
        }
        set {
            lock.lock()
            _outputLatencyFrames = newValue
            lock.unlock()
        }
    }

    public var anchorCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return anchorFrames.count
    }

    public var framesPerNano: Double {
        lock.lock()
        defer { lock.unlock() }
        return slope
    }

    public func addAnchor(framePosition: Int64, presentationTimeNanos: Int64) {
        lock.lock()
        defer { lock.unlock() }
        if hasAnchor, let lastFrame = anchorFrames.last, let lastNanos = anchorNanos.last {
            if framePosition <= lastFrame || presentationTimeNanos <= lastNanos {
                return
            }
        }
        anchorFrames.append(framePosition)
        anchorNanos.append(presentationTimeNanos)
        while anchorFrames.count > maxAnchors {
            anchorFrames.removeFirst()
            anchorNanos.removeFirst()
        }
        hasAnchor = true
        refit()
    }

    public func frameIndexFor(eventTimeNanos: Int64) -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        guard hasAnchor else { return 0 }
        let raw = Int64((slope * Double(eventTimeNanos - refNanos) + Double(refFrame)).rounded())
        return max(0, raw - _outputLatencyFrames)
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        anchorFrames.removeAll(keepingCapacity: true)
        anchorNanos.removeAll(keepingCapacity: true)
        slope = nominalFramesPerNano
        refFrame = 0
        refNanos = 0
        hasAnchor = false
    }

    private func refit() {
        let n = anchorFrames.count
        guard let lastFrame = anchorFrames.last, let lastNanos = anchorNanos.last else { return }
        refFrame = lastFrame
        refNanos = lastNanos
        guard n >= 2, let firstFrame = anchorFrames.first, let firstNanos = anchorNanos.first else {
            slope = nominalFramesPerNano
            return
        }
        let spanNanos = refNanos - firstNanos
        if spanNanos < 200_000_000 {
            slope = nominalFramesPerNano
            return
        }
        var sx = 0.0
        var sy = 0.0
        var sxx = 0.0
        var sxy = 0.0
        for i in 0..<n {
            let x = Double(anchorNanos[i] - firstNanos)
            let y = Double(anchorFrames[i] - firstFrame)
            sx += x
            sy += y
            sxx += x * x
            sxy += x * y
        }
        let countD = Double(n)
        let denom = countD * sxx - sx * sx
        let fitted = denom == 0.0 ? nominalFramesPerNano : (countD * sxy - sx * sy) / denom
        let lo = nominalFramesPerNano * (1.0 - 500e-6)
        let hi = nominalFramesPerNano * (1.0 + 500e-6)
        slope = min(max(fitted, lo), hi)
    }
}
