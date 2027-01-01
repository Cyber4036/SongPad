import Foundation
import SongPadModel

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Writes headerless 48 kHz · 16-bit signed little-endian · mono PCM to `audio.pcm.tmp`,
/// flushing and calling `fsync()` roughly once per second of audio rather than every buffer.
public final class PcmWriter: @unchecked Sendable {
    /// ~1 second of audio at 48 kHz mono.
    public static let syncEverySamplesDefault = 48_000
    private static let bufferCapacityBytes = 64 * 1024

    private let fileURL: URL
    private let syncEverySamples: Int
    private let lock = NSLock()

    private var fd: Int32 = -1
    private var buffer: [UInt8]
    private var bufferCount: Int = 0
    private var sinceSync: Int = 0

    private var _samplesWritten: Int64 = 0
    private var _samplesSynced: Int64 = 0
    private var _syncCount: Int = 0

    public var samplesWritten: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return _samplesWritten
    }

    public var samplesSynced: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return _samplesSynced
    }

    public var syncCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _syncCount
    }

    public init(fileURL: URL, syncEverySamples: Int = syncEverySamplesDefault) {
        self.fileURL = fileURL
        self.syncEverySamples = max(1, syncEverySamples)
        self.buffer = [UInt8](repeating: 0, count: Self.bufferCapacityBytes)
    }

    deinit {
        if fd >= 0 {
            _ = DarwinOrGlibc.closeFd(fd)
            fd = -1
        }
    }

    public func open(append: Bool = true) throws {
        lock.lock()
        defer { lock.unlock() }

        let parent = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        if fd >= 0 {
            _ = DarwinOrGlibc.closeFd(fd)
            fd = -1
        }

        let flags: Int32 = O_WRONLY | O_CREAT | (append ? O_APPEND : O_TRUNC)
        let openedFd = DarwinOrGlibc.openFile(path: fileURL.path, flags: flags, mode: 0o644)
        guard openedFd >= 0 else {
            throw DomainException(CaptureError.io(detail: "open failed: \(DarwinOrGlibc.lastErrorString())"))
        }

        fd = openedFd
        bufferCount = 0
        sinceSync = 0

        if append, let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value {
            _samplesWritten = size / Int64(AudioFormat.bytesPerSample)
        } else {
            _samplesWritten = 0
        }
        _samplesSynced = _samplesWritten
        _syncCount = 0
    }

    /// Writes `count` little-endian 16-bit samples. Returns `true` if the sync cadence fired.
    @discardableResult
    public func write(_ samples: UnsafePointer<Int16>, count: Int) throws -> Bool {
        guard count > 0 else { return false }
        lock.lock()
        defer { lock.unlock() }

        guard fd >= 0 else {
            throw DomainException(CaptureError.io(detail: "PcmWriter not open"))
        }

        for i in 0..<count {
            let le = samples[i].littleEndian
            let b0 = UInt8(truncatingIfNeeded: le)
            let b1 = UInt8(truncatingIfNeeded: le >> 8)
            if bufferCount + 2 > buffer.count {
                try flushBufferLocked()
            }
            buffer[bufferCount] = b0
            buffer[bufferCount + 1] = b1
            bufferCount += 2
        }

        _samplesWritten += Int64(count)
        sinceSync += count

        if sinceSync >= syncEverySamples {
            try syncLocked()
            return true
        }
        return false
    }

    @discardableResult
    public func write(_ samples: [Int16], count: Int? = nil) throws -> Bool {
        let n = min(count ?? samples.count, samples.count)
        guard n > 0 else { return false }
        return try samples.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return false }
            return try write(base, count: n)
        }
    }

    /// Flushes buffered bytes and calls `fsync()`.
    public func sync() throws {
        lock.lock()
        defer { lock.unlock() }
        try syncLocked()
    }

    public func close() throws {
        lock.lock()
        defer { lock.unlock() }
        guard fd >= 0 else { return }
        var syncError: (any Error)?
        do {
            try syncLocked()
        } catch {
            syncError = error
        }
        _ = DarwinOrGlibc.closeFd(fd)
        fd = -1
        if let syncError {
            throw syncError
        }
    }

    private func syncLocked() throws {
        guard fd >= 0 else { return }
        try flushBufferLocked()
        if DarwinOrGlibc.fsyncFd(fd) != 0 {
            throw DomainException(CaptureError.io(detail: "fsync failed: \(DarwinOrGlibc.lastErrorString())"))
        }
        _samplesSynced = _samplesWritten
        sinceSync = 0
        _syncCount += 1
    }

    private func flushBufferLocked() throws {
        guard bufferCount > 0, fd >= 0 else { return }
        let bytesToWrite = bufferCount
        try buffer.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var offset = 0
            while offset < bytesToWrite {
                let written = DarwinOrGlibc.writeFd(fd, base.advanced(by: offset), bytesToWrite - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw DomainException(CaptureError.io(detail: "write failed: \(DarwinOrGlibc.lastErrorString())"))
                }
                if written == 0 {
                    throw DomainException(CaptureError.io(detail: "write returned 0 bytes"))
                }
                offset += written
            }
        }
        bufferCount = 0
    }
}

private enum DarwinOrGlibc {
    static func openFile(path: String, flags: Int32, mode: mode_t) -> Int32 {
        #if canImport(Darwin)
        return Darwin.open(path, flags, mode)
        #else
        return Glibc.open(path, flags, mode)
        #endif
    }

    static func writeFd(_ fd: Int32, _ buf: UnsafeRawPointer, _ count: Int) -> Int {
        #if canImport(Darwin)
        return Darwin.write(fd, buf, count)
        #else
        return Glibc.write(fd, buf, count)
        #endif
    }

    static func fsyncFd(_ fd: Int32) -> Int32 {
        #if canImport(Darwin)
        return Darwin.fsync(fd)
        #else
        return Glibc.fsync(fd)
        #endif
    }

    static func closeFd(_ fd: Int32) -> Int32 {
        #if canImport(Darwin)
        return Darwin.close(fd)
        #else
        return Glibc.close(fd)
        #endif
    }

    static func lastErrorString() -> String {
        String(cString: strerror(errno))
    }
}
