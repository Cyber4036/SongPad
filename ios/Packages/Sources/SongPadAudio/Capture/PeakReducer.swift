import Foundation
import SongPadModel

/// Computes 10 Hz live amplitudes `min(1.0, max(peak, 1.8 * rms) / 32768.0)` and accumulates
/// 100 peaks/sec for `peaks.wave` (`"SPKS"`, uint16 BE `peaksPerSecond`, float32 BE peaks).
public final class PeakReducer: @unchecked Sendable {
    private static let magic: [UInt8] = [0x53, 0x50, 0x4B, 0x53] // "SPKS"

    private let lock = NSLock()
    private let sampleRate: Int
    private let publishHz: Int
    private let peaksPerSecond: Int
    private let samplesPerPublish: Int
    private let samplesPerPeak: Int
    private let onAmplitude: @Sendable (Float) -> Void

    private var pubPeak: Int = 0
    private var pubSumSq: Double = 0.0
    private var pubCount: Int = 0
    private var peakAcc: Int = 0
    private var peakCount: Int = 0
    private var peaks: [Float] = []

    public init(
        sampleRate: Int = AudioFormat.sampleRate,
        publishHz: Int = 10,
        peaksPerSecond: Int = 100,
        onAmplitude: @escaping @Sendable (Float) -> Void
    ) {
        self.sampleRate = max(1, sampleRate)
        self.publishHz = max(1, publishHz)
        self.peaksPerSecond = max(1, peaksPerSecond)
        self.samplesPerPublish = max(1, self.sampleRate / self.publishHz)
        self.samplesPerPeak = max(1, self.sampleRate / self.peaksPerSecond)
        self.onAmplitude = onAmplitude
        self.peaks.reserveCapacity(self.peaksPerSecond * 60)
    }

    public func consume(_ samples: UnsafePointer<Int16>, count: Int) {
        guard count > 0 else { return }
        var emitted: [Float] = []

        lock.lock()
        for i in 0..<count {
            let s = Int(samples[i])
            let a = abs(s)
            if a > pubPeak { pubPeak = a }
            pubSumSq += Double(s) * Double(s)
            pubCount += 1

            if a > peakAcc { peakAcc = a }
            peakCount += 1
            if peakCount >= samplesPerPeak {
                peaks.append(Float(peakAcc) / 32768.0)
                peakAcc = 0
                peakCount = 0
            }

            if pubCount >= samplesPerPublish {
                emitted.append(computeAndResetAmplitudeLocked())
            }
        }
        lock.unlock()

        for amplitude in emitted {
            onAmplitude(amplitude)
        }
    }

    public func consume(_ samples: [Int16], count: Int? = nil) {
        let n = min(count ?? samples.count, samples.count)
        guard n > 0 else { return }
        samples.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            consume(base, count: n)
        }
    }

    public func flush() {
        var amplitude: Float?
        lock.lock()
        if pubCount > 0 {
            amplitude = computeAndResetAmplitudeLocked()
        }
        lock.unlock()
        if let amplitude {
            onAmplitude(amplitude)
        }
    }

    public func peaksSnapshot() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return peaks
    }

    public func writePeaksFile(to url: URL) throws {
        let snapshot: [Float]
        let rate: UInt16
        lock.lock()
        snapshot = peaks
        rate = UInt16(clamping: peaksPerSecond)
        lock.unlock()

        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        var data = Data()
        data.reserveCapacity(6 + snapshot.count * 4)
        data.append(contentsOf: Self.magic)

        var beRate = rate.bigEndian
        withUnsafeBytes(of: &beRate) { data.append(contentsOf: $0) }

        for peak in snapshot {
            var bits = peak.bitPattern.bigEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }

        try data.write(to: url, options: .atomic)
    }

    public func reset() {
        lock.lock()
        pubPeak = 0
        pubSumSq = 0.0
        pubCount = 0
        peakAcc = 0
        peakCount = 0
        peaks.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    public static func readPeaksFile(at url: URL) -> [Float] {
        guard let data = try? Data(contentsOf: url), data.count >= 6 else {
            return []
        }
        guard data[0] == magic[0], data[1] == magic[1], data[2] == magic[2], data[3] == magic[3] else {
            return []
        }
        let count = (data.count - 6) / 4
        guard count > 0 else { return [] }
        var result = [Float]()
        result.reserveCapacity(count)
        for i in 0..<count {
            let offset = 6 + i * 4
            let b0 = UInt32(data[offset]) << 24
            let b1 = UInt32(data[offset + 1]) << 16
            let b2 = UInt32(data[offset + 2]) << 8
            let b3 = UInt32(data[offset + 3])
            result.append(Float(bitPattern: b0 | b1 | b2 | b3))
        }
        return result
    }

    private func computeAndResetAmplitudeLocked() -> Float {
        let rms = sqrt(pubSumSq / Double(max(1, pubCount)))
        let v = max(Double(pubPeak), 1.8 * rms) / 32768.0
        pubPeak = 0
        pubSumSq = 0.0
        pubCount = 0
        return Float(min(max(v, 0.0), 1.0))
    }
}
