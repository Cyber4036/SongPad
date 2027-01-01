@preconcurrency import AVFoundation
import CSongPadAudio
import Foundation
import SongPadModel

/// `AudioRecorderEngine` implementation using `AVAudioEngine` input tap -> `CSongPadAudio` lock-free
/// `RingBuffer` -> dedicated `.userInteractive` `CaptureWriterThread` -> `PcmWriter` + `PeakReducer`.
/// Never auto-resumes after interruptions.
public final class AudioRecorderEngineImpl: AudioRecorderEngine, @unchecked Sendable {
    private let files: any TakeFileStore
    private let sessionGuard: AudioSessionGuard
    private let storageProbe: any StorageProbe

    private let amplitudesChannel = PassthroughChannel<Float>(bufferingPolicy: .bufferingNewest(32))
    private let stateChannel = CurrentValueChannel<RecordingState>(.idle)
    private let framesWrittenChannel = CurrentValueChannel<Int64>(0)

    public let clockMapping = ClockMapping()

    private let opMutex = AsyncOperationMutex()
    private let lock = NSLock()

    private var _onSyncCadence: @Sendable () -> Void = {}
    public var onSyncCadence: @Sendable () -> Void {
        get { lock.lock(); defer { lock.unlock() }; return _onSyncCadence }
        set { lock.lock(); _onSyncCadence = newValue; lock.unlock() }
    }

    private var audioEngine: AVAudioEngine?
    private var tapContext: CaptureTapContext?
    private var installedTapFormat: AVAudioFormat?
    private var needsTapRebuild = false
    private var engineConfigObserver: (any NSObjectProtocol)?
    private var ringBuffer: OpaquePointer?
    private var writer: PcmWriter?
    private var reducer: PeakReducer?
    private var writerThread: CaptureWriterThread?
    private var activeConfig: CaptureConfig?
    private var tickerTimer: DispatchSourceTimer?
    private let tickerQueue = DispatchQueue(label: "com.songpad.capture.ticker", qos: .utility)

    public var amplitudesStream: AsyncStream<Float> { amplitudesChannel.stream() }
    public var stateStream: AsyncStream<RecordingState> { stateChannel.stream() }
    public var currentState: RecordingState { stateChannel.value }
    public var framesWrittenStream: AsyncStream<Int64> { framesWrittenChannel.stream() }
    public var currentFramesWritten: Int64 { framesWrittenChannel.value }

    public init(
        files: any TakeFileStore,
        sessionGuard: AudioSessionGuard = AudioSessionGuard(),
        storageProbe: (any StorageProbe)? = nil
    ) {
        self.files = files
        self.sessionGuard = sessionGuard
        self.storageProbe = storageProbe ?? AppleStorageProbe(rootURL: files.rootURL)
    }

    deinit {
        teardownSync(deleteFile: false)
    }

    public func frameIndexFor(eventTimeNanos: Int64) -> Int64 {
        clockMapping.frameIndexFor(eventTimeNanos: eventTimeNanos)
    }

    public func start(config: CaptureConfig) async -> Result<Void, DomainException> {
        await opMutex.withLock {
            startImpl(config: config)
        }
    }

    public func pause() async -> Result<Void, DomainException> {
        await opMutex.withLock {
            pauseImpl()
        }
    }

    public func resume() async -> Result<Void, DomainException> {
        await opMutex.withLock {
            resumeImpl()
        }
    }

    public func stopAndCommit(takeId: String) async -> Result<CapturedAudio, DomainException> {
        await opMutex.withLock {
            stopAndCommitImpl(takeId: takeId)
        }
    }

    public func discard() async -> Result<Void, DomainException> {
        await opMutex.withLock {
            teardownSync(deleteFile: true)
            return .success(())
        }
    }

    // MARK: - Serialized Implementations

    private func startImpl(config: CaptureConfig) -> Result<Void, DomainException> {
        guard case .idle = stateChannel.value else {
            return domainFailure(CaptureError.alreadyRecording)
        }

        do {
            try sessionGuard.configureForCapture(owner: .capture)
        } catch {
            return domainFailure(CaptureError.audioFocusNotGranted)
        }

        guard let ring = songpad_ring_create(UInt32(AudioFormat.sampleRate * 2)) else {
            sessionGuard.deactivate(owner: .capture)
            return domainFailure(CaptureError.streamOpenFailed(detail: "RingBuffer allocation failed"))
        }

        let pcmTmpURL = files.fileURL(for: TakePaths.pcmTmp(config.takeId))
        let pcmWriter = PcmWriter(fileURL: pcmTmpURL)
        do {
            try pcmWriter.open(append: false)
        } catch {
            songpad_ring_destroy(ring)
            sessionGuard.deactivate(owner: .capture)
            return domainFailure(CaptureError.io(detail: error.localizedDescription))
        }

        let peakReducer = PeakReducer { [amplitudesChannel] amplitude in
            amplitudesChannel.send(amplitude)
        }

        clockMapping.reset()
        clockMapping.addAnchor(framePosition: 0, presentationTimeNanos: MonotonicClock.nowNanos())

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.channelCount > 0, hwFormat.sampleRate > 0 else {
            try? pcmWriter.close()
            _ = files.deleteTakeFiles(takeId: config.takeId)
            songpad_ring_destroy(ring)
            sessionGuard.deactivate(owner: .capture)
            return domainFailure(CaptureError.streamOpenFailed(detail: "No audio input channel available"))
        }

        let tapCtx: CaptureTapContext
        do {
            tapCtx = try CaptureTapContext(ringBuffer: ring, inputFormat: hwFormat)
        } catch {
            try? pcmWriter.close()
            _ = files.deleteTakeFiles(takeId: config.takeId)
            songpad_ring_destroy(ring)
            sessionGuard.deactivate(owner: .capture)
            return domainFailure(CaptureError.streamOpenFailed(detail: error.localizedDescription))
        }

        let configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            self?.handleEngineConfigurationChange()
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { buffer, _ in
            tapCtx.process(buffer: buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            NotificationCenter.default.removeObserver(configObserver)
            inputNode.removeTap(onBus: 0)
            try? pcmWriter.close()
            _ = files.deleteTakeFiles(takeId: config.takeId)
            songpad_ring_destroy(ring)
            sessionGuard.deactivate(owner: .capture)
            return domainFailure(CaptureError.streamOpenFailed(detail: error.localizedDescription))
        }

        let thread = CaptureWriterThread(
            ringBuffer: ring,
            writer: pcmWriter,
            reducer: peakReducer,
            clockMapping: clockMapping,
            onSyncCadence: { [weak self] in
                self?.onSyncCadence()
            },
            onFramesWritten: { [framesWrittenChannel] frames in
                framesWrittenChannel.value = frames
            },
            onError: { [weak self] error in
                self?.handleWriterError(error)
            }
        )

        lock.lock()
        audioEngine = engine
        tapContext = tapCtx
        installedTapFormat = hwFormat
        needsTapRebuild = false
        engineConfigObserver = configObserver
        ringBuffer = ring
        writer = pcmWriter
        reducer = peakReducer
        writerThread = thread
        activeConfig = config
        lock.unlock()

        CaptureSessionFlag.set(true)
        sessionGuard.registerObservers { [weak self] reason in
            self?.handleInterruption(reason: reason)
        }

        thread.start()
        stateChannel.value = .recording(elapsedMs: 0)
        startTicker()

        return .success(())
    }

    private func pauseImpl() -> Result<Void, DomainException> {
        guard case .recording(let elapsedMs) = stateChannel.value else {
            return domainFailure(CaptureError.notRecording)
        }
        lock.lock()
        let engine = audioEngine
        let thread = writerThread
        lock.unlock()

        engine?.pause()
        thread?.setPaused(true)
        stateChannel.value = .paused(elapsedMs: elapsedMs)
        return .success(())
    }

    private func resumeImpl() -> Result<Void, DomainException> {
        switch stateChannel.value {
        case .paused, .interrupted:
            break
        default:
            return domainFailure(CaptureError.notRecording)
        }

        do {
            try sessionGuard.configureForCapture(owner: .capture)
        } catch {
            return domainFailure(CaptureError.audioFocusNotGranted)
        }

        lock.lock()
        let engine = audioEngine
        let ring = ringBuffer
        let thread = writerThread
        let previousFormat = installedTapFormat
        let configChanged = needsTapRebuild
        lock.unlock()

        guard let engine, let ring else {
            return domainFailure(CaptureError.notRecording)
        }

        let inputNode = engine.inputNode
        let currentFormat = inputNode.outputFormat(forBus: 0)
        let formatChanged = previousFormat.map { !Self.formatsMatch($0, currentFormat) } ?? true

        if configChanged || formatChanged {
            guard currentFormat.channelCount > 0, currentFormat.sampleRate > 0 else {
                return domainFailure(CaptureError.streamOpenFailed(detail: "No audio input channel available"))
            }

            let newTapCtx: CaptureTapContext
            do {
                newTapCtx = try CaptureTapContext(ringBuffer: ring, inputFormat: currentFormat)
            } catch {
                return domainFailure(CaptureError.streamOpenFailed(detail: error.localizedDescription))
            }

            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: currentFormat) { buffer, _ in
                newTapCtx.process(buffer: buffer)
            }

            lock.lock()
            tapContext = newTapCtx
            installedTapFormat = currentFormat
            needsTapRebuild = false
            lock.unlock()

            engine.prepare()
        }

        thread?.setPaused(false)
        do {
            try engine.start()
        } catch {
            thread?.setPaused(true)
            return domainFailure(CaptureError.streamOpenFailed(detail: error.localizedDescription))
        }

        stateChannel.value = .recording(elapsedMs: elapsedMs())
        return .success(())
    }

    private func stopAndCommitImpl(takeId: String) -> Result<CapturedAudio, DomainException> {
        if case .idle = stateChannel.value {
            return domainFailure(CaptureError.nothingCaptured)
        }

        lock.lock()
        let engine = audioEngine
        let thread = writerThread
        let pcmWriter = writer
        let peakReducer = reducer
        let cfg = activeConfig
        lock.unlock()

        guard let cfg, let pcmWriter else {
            return domainFailure(CaptureError.notRecording)
        }

        engine?.pause()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()

        thread?.shutdown()
        thread?.waitUntilFinished(timeoutSeconds: 5.0)

        let frames: Int64
        do {
            try pcmWriter.close()
            frames = pcmWriter.samplesWritten / Int64(AudioFormat.channels)
            try peakReducer?.writePeaksFile(to: files.fileURL(for: TakePaths.peaks(cfg.takeId)))
            guard files.commitPcm(takeId: cfg.takeId) else {
                teardownSync(deleteFile: false)
                return domainFailure(CaptureError.io(detail: "rename .pcm.tmp -> .pcm failed"))
            }
        } catch {
            teardownSync(deleteFile: false)
            return domainFailure(CaptureError.io(detail: error.localizedDescription))
        }

        teardownSync(deleteFile: false)

        return .success(
            CapturedAudio(
                takeId: takeId,
                relativePath: TakePaths.pcm(cfg.takeId),
                frames: frames,
                byteSize: AudioFormat.bytesForFrames(frames),
                peaksPath: TakePaths.peaks(cfg.takeId)
            )
        )
    }

    private func teardownSync(deleteFile: Bool) {
        stopTicker()

        lock.lock()
        let engine = audioEngine
        let configObserver = engineConfigObserver
        let thread = writerThread
        let pcmWriter = writer
        let ring = ringBuffer
        let cfg = activeConfig
        audioEngine = nil
        tapContext = nil
        installedTapFormat = nil
        needsTapRebuild = false
        engineConfigObserver = nil
        ringBuffer = nil
        writer = nil
        reducer = nil
        writerThread = nil
        activeConfig = nil
        lock.unlock()

        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }

        thread?.shutdown()
        thread?.waitUntilFinished(timeoutSeconds: 2.0)
        try? pcmWriter?.close()

        engine?.pause()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()

        if let ring {
            songpad_ring_destroy(ring)
        }

        sessionGuard.unregisterObservers()
        CaptureSessionFlag.set(false)
        sessionGuard.deactivate(owner: .capture)

        if deleteFile, let cfg {
            _ = files.deleteTakeFiles(takeId: cfg.takeId)
        }

        framesWrittenChannel.value = 0
        stateChannel.value = .idle
    }

    private func handleEngineConfigurationChange() {
        lock.lock()
        needsTapRebuild = true
        lock.unlock()
    }

    private static func formatsMatch(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.sampleRate == rhs.sampleRate &&
            lhs.channelCount == rhs.channelCount &&
            lhs.commonFormat == rhs.commonFormat &&
            lhs.isInterleaved == rhs.isInterleaved
    }

    private func startTicker() {
        stopTicker()
        let timer = DispatchSource.makeTimerSource(queue: tickerQueue)
        timer.schedule(deadline: .now() + .milliseconds(100), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            self?.onTick()
        }
        lock.lock()
        tickerTimer = timer
        lock.unlock()
        timer.resume()
    }

    private func stopTicker() {
        lock.lock()
        let timer = tickerTimer
        tickerTimer = nil
        lock.unlock()
        timer?.cancel()
    }

    private func onTick() {
        lock.lock()
        let thread = writerThread
        lock.unlock()
        guard let thread else { return }
        let frames = thread.framesWritten
        framesWrittenChannel.value = frames
        if case .recording = stateChannel.value {
            stateChannel.value = .recording(elapsedMs: AudioFormat.framesToMs(frames))
        }
    }

    private func elapsedMs() -> Int64 {
        lock.lock()
        let frames = writerThread?.framesWritten ?? 0
        lock.unlock()
        return AudioFormat.framesToMs(frames)
    }

    private func handleInterruption(reason: InterruptionReason) {
        guard case .recording = stateChannel.value else { return }
        lock.lock()
        let engine = audioEngine
        let thread = writerThread
        lock.unlock()

        engine?.pause()
        thread?.setPaused(true)
        stateChannel.value = .interrupted(reason: reason)
    }

    private func handleWriterError(_ error: any Error) {
        lock.lock()
        let engine = audioEngine
        lock.unlock()
        engine?.pause()

        let free = storageProbe.freeBytes()
        if free < AudioFormat.criticalStorageBytes {
            stateChannel.value = .interrupted(reason: .lowStorage)
        } else {
            stateChannel.value = .failed(error: .io(detail: error.localizedDescription))
        }
    }
}

// MARK: - Real-Time Tap Context (Zero Allocations / Zero Locks)

final class CaptureTapContext: @unchecked Sendable {
    private static let scratchCapacity = 8192

    private let ringBuffer: OpaquePointer
    private let converter: AVAudioConverter?
    private let convertedBuffer: AVAudioPCMBuffer?
    private let micScratch: UnsafeMutablePointer<Int16>
    private let mixScratch: UnsafeMutablePointer<Int16>
    private var didProvideInput = false
    private var currentInputBuffer: AVAudioPCMBuffer?
    private var inputBlock: AVAudioConverterInputBlock!

    var usesConverter: Bool { converter != nil }

    init(ringBuffer: OpaquePointer, inputFormat: AVAudioFormat) throws {
        self.ringBuffer = ringBuffer
        self.micScratch = UnsafeMutablePointer<Int16>.allocate(capacity: Self.scratchCapacity)
        self.mixScratch = UnsafeMutablePointer<Int16>.allocate(capacity: Self.scratchCapacity)

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(AudioFormat.sampleRate),
            channels: AVAudioChannelCount(AudioFormat.channels),
            interleaved: false
        ) else {
            self.micScratch.deallocate()
            self.mixScratch.deallocate()
            throw DomainException(CaptureError.streamOpenFailed(detail: "Unable to create 48kHz target format"))
        }

        let needsConversion = inputFormat.sampleRate != targetFormat.sampleRate ||
            inputFormat.commonFormat != .pcmFormatFloat32 ||
            inputFormat.isInterleaved

        if needsConversion {
            guard let conv = AVAudioConverter(from: inputFormat, to: targetFormat),
                  let buf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: AVAudioFrameCount(Self.scratchCapacity)) else {
                self.micScratch.deallocate()
                self.mixScratch.deallocate()
                throw DomainException(CaptureError.streamOpenFailed(detail: "Unable to initialize AVAudioConverter"))
            }
            self.converter = conv
            self.convertedBuffer = buf
        } else {
            self.converter = nil
            self.convertedBuffer = nil
        }

        self.inputBlock = { [unowned self] _, outStatus in
            if self.didProvideInput {
                outStatus.pointee = .noDataNow
                return nil
            }
            self.didProvideInput = true
            outStatus.pointee = .haveData
            return self.currentInputBuffer
        }
    }

    deinit {
        micScratch.deallocate()
        mixScratch.deallocate()
    }

    func process(buffer: AVAudioPCMBuffer) {
        if let converter, let outBuffer = convertedBuffer {
            outBuffer.frameLength = 0
            didProvideInput = false
            currentInputBuffer = buffer
            var error: NSError?
            let status = converter.convert(to: outBuffer, error: &error, withInputFrom: inputBlock)
            currentInputBuffer = nil
            if status == .error || error != nil {
                return
            }
            emitFloatBuffer(outBuffer)
        } else {
            emitFloatBuffer(buffer)
        }
    }

    private func emitFloatBuffer(_ buffer: AVAudioPCMBuffer) {
        let totalFrames = Int(buffer.frameLength)
        guard totalFrames > 0, let channelData = buffer.floatChannelData else { return }
        let channelCount = Int(buffer.format.channelCount)
        guard channelCount > 0 else { return }

        var offset = 0
        while offset < totalFrames {
            let chunk = min(totalFrames - offset, Self.scratchCapacity)
            if channelCount == 1 {
                let ptr = channelData[0]
                for i in 0..<chunk {
                    let scaled = ptr[offset + i] * 32767.0
                    let clamped = min(max(scaled, -32768.0), 32767.0)
                    micScratch[i] = Int16(clamped)
                }
            } else {
                let invChannels = 1.0 / Float(channelCount)
                for i in 0..<chunk {
                    var sum: Float = 0.0
                    for ch in 0..<channelCount {
                        sum += channelData[ch][offset + i]
                    }
                    let scaled = (sum * invChannels) * 32767.0
                    let clamped = min(max(scaled, -32768.0), 32767.0)
                    micScratch[i] = Int16(clamped)
                }
            }
            songpad_sampler_tap_copy_and_mix(micScratch, mixScratch, UInt32(chunk))
            _ = songpad_ring_write(ringBuffer, mixScratch, UInt32(chunk))
            offset += chunk
        }
    }
}

// MARK: - Non-Reentrant Async Mutex

final class AsyncOperationMutex: @unchecked Sendable {
    private let lock = NSLock()
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withLock<T>(_ operation: () throws -> T) async rethrows -> T {
        await acquire()
        defer { release() }
        return try operation()
    }

    func withLockAsync<T>(_ operation: () async throws -> T) async rethrows -> T {
        await acquire()
        defer { release() }
        return try await operation()
    }

    private func acquire() async {
        if tryAcquireImmediately() {
            return
        }
        await withCheckedContinuation { continuation in
            enqueueOrResume(continuation)
        }
    }

    private func tryAcquireImmediately() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if !isLocked {
            isLocked = true
            return true
        }
        return false
    }

    private func enqueueOrResume(_ continuation: CheckedContinuation<Void, Never>) {
        var shouldResume = false
        lock.lock()
        if !isLocked {
            isLocked = true
            shouldResume = true
        } else {
            waiters.append(continuation)
        }
        lock.unlock()
        if shouldResume {
            continuation.resume()
        }
    }

    private func release() {
        var next: CheckedContinuation<Void, Never>?
        lock.lock()
        if waiters.isEmpty {
            isLocked = false
        } else {
            next = waiters.removeFirst()
        }
        lock.unlock()
        next?.resume()
    }
}
