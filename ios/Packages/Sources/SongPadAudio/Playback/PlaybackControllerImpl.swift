@preconcurrency import AVFoundation
import Foundation
import SongPadModel

/// Single app-wide `PlaybackController` built on `AVAudioEngine` + `AVAudioPlayerNode`.
/// Supports `.m4a`, `.flac`, `.wav`, committed `.pcm`, and in-flight `.pcm.tmp` scrubbing.
public final class PlaybackControllerImpl: PlaybackController, @unchecked Sendable {
    private static let pcmBufferFrames: AVAudioFrameCount = 8192
    private static let maxInFlightPcmBuffers = 4

    private let files: any TakeFileStore
    private let sessionGuard: AudioSessionGuard
    private let stateChannel = CurrentValueChannel<PlaybackState>(.idle)
    private let queue = DispatchQueue(label: "com.songpad.playback", qos: .userInitiated)
    private let queueKey = DispatchSpecificKey<Bool>()

    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var connectedFormat: AVAudioFormat?

    private var currentSource: PlaybackSource?
    private var activeMode: ActiveMode?
    private var durationMs: Int64 = 0
    private var sampleRate: Double = Double(AudioFormat.sampleRate)
    private var totalFrames: Int64 = 0
    private var baseFrame: Int64 = 0
    private var lastPositionMs: Int64 = 0
    private var isPlayingFlag = false
    private var generation: UInt64 = 0

    // Raw PCM streaming state (queue-confined)
    private var pcmHandle: FileHandle?
    private var pcmTotalBytes: Int64 = 0
    private var pcmCursorByte: Int64 = 0
    private var pcmInFlightBuffers: Int = 0
    private var pcmReachedEOF: Bool = false

    private var tickerTimer: DispatchSourceTimer?
    private var interruptionObserver: (any NSObjectProtocol)?
    private var routeObserver: (any NSObjectProtocol)?

    private enum ActiveMode {
        case audioFile(AVAudioFile)
        case rawPcm(URL)
    }

    public var stateStream: AsyncStream<PlaybackState> { stateChannel.stream() }
    public var currentState: PlaybackState { stateChannel.value }

    public init(
        files: any TakeFileStore,
        sessionGuard: AudioSessionGuard = AudioSessionGuard()
    ) {
        self.files = files
        self.sessionGuard = sessionGuard
        queue.setSpecific(key: queueKey, value: true)
        registerSystemObservers()
    }

    deinit {
        if let inter = interruptionObserver { NotificationCenter.default.removeObserver(inter) }
        if let route = routeObserver { NotificationCenter.default.removeObserver(route) }
        tickerTimer?.cancel()
        tickerTimer = nil
        try? pcmHandle?.close()
        pcmHandle = nil
        playerNode?.stop()
        audioEngine?.stop()
        sessionGuard.deactivate(owner: .playback)
    }

    public func play(source: PlaybackSource) {
        queue.async { [weak self] in
            self?.playLocked(source: source)
        }
    }

    public func pause() {
        queue.async { [weak self] in
            self?.pauseLocked()
        }
    }

    public func seekTo(positionMs: Int64) {
        queue.async { [weak self] in
            self?.seekLocked(positionMs: positionMs)
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    /// Stops playback and releases file handles for `takeId` before deletion.
    public func releaseIfPlaying(takeId: String) {
        let block = {
            if self.currentSource?.takeId == takeId {
                self.stopLocked()
            }
        }
        if DispatchQueue.getSpecific(key: queueKey) == true {
            block()
        } else {
            queue.sync(execute: block)
        }
    }

    // MARK: - Queue-Confined Playback Logic

    private func playLocked(source: PlaybackSource) {
        if let current = currentSource, current == source {
            switch stateChannel.value {
            case .paused(_, let posMs, let durMs):
                resumeFromPositionLocked(posMs: posMs, durMs: durMs)
                return
            case .ended(_, _):
                seekAndPlayLocked(positionMs: 0)
                return
            case .playing:
                return
            default:
                break
            }
        }

        generation &+= 1
        stopTickerLocked()
        playerNode?.stop()
        closePcmHandleLocked()

        currentSource = source
        stateChannel.value = .loading(source: source)

        guard let resolved = resolvePlayableMode(for: source) else {
            currentSource = source
            sessionGuard.deactivate(owner: .playback)
            stateChannel.value = .error(source: source, error: .sourceUnavailable(detail: "Audio file missing"))
            return
        }

        do {
            try sessionGuard.configureForPlayback()
        } catch {
            // Fall through and try engine start anyway on simulator/restricted hosts; report error if engine fails.
        }

        do {
            try prepareEngine(for: resolved.format)
        } catch {
            sessionGuard.deactivate(owner: .playback)
            stateChannel.value = .error(source: source, error: .decoder(detail: error.localizedDescription))
            return
        }

        activeMode = resolved.mode
        sampleRate = resolved.format.sampleRate
        totalFrames = resolved.totalFrames
        durationMs = resolved.durationMs
        baseFrame = 0
        lastPositionMs = 0
        isPlayingFlag = true

        scheduleFromFrameLocked(startFrame: 0)
        playerNode?.play()
        stateChannel.value = .playing(source: source, positionMs: 0, durationMs: durationMs)
        startTickerLocked()
    }

    private func resumeFromPositionLocked(posMs: Int64, durMs: Int64) {
        guard let source = currentSource else { return }
        do {
            try sessionGuard.configureForPlayback()
            if audioEngine?.isRunning != true {
                try audioEngine?.start()
            }
        } catch {
            sessionGuard.deactivate(owner: .playback)
            stateChannel.value = .error(source: source, error: .decoder(detail: error.localizedDescription))
            return
        }
        isPlayingFlag = true
        playerNode?.play()
        stateChannel.value = .playing(source: source, positionMs: posMs, durationMs: durMs)
        startTickerLocked()
    }

    private func pauseLocked() {
        guard let source = currentSource, isPlayingFlag else { return }
        let posMs = computePositionMsLocked()
        lastPositionMs = posMs
        isPlayingFlag = false
        stopTickerLocked()
        playerNode?.pause()
        stateChannel.value = .paused(source: source, positionMs: posMs, durationMs: durationMs)
    }

    private func seekLocked(positionMs: Int64) {
        guard let source = currentSource, activeMode != nil else { return }
        let clampedMs = min(max(positionMs, 0), durationMs)
        let shouldPlay = isPlayingFlag

        generation &+= 1
        stopTickerLocked()
        playerNode?.stop()
        closePcmHandleLocked()

        let startFrame = min(totalFrames, Int64((Double(clampedMs) / 1000.0) * sampleRate))
        baseFrame = startFrame
        lastPositionMs = clampedMs

        if startFrame >= totalFrames && totalFrames > 0 {
            isPlayingFlag = false
            sessionGuard.deactivate(owner: .playback)
            stateChannel.value = .ended(source: source, durationMs: durationMs)
            return
        }

        if shouldPlay {
            try? sessionGuard.configureForPlayback()
            if audioEngine?.isRunning != true {
                try? audioEngine?.start()
            }
        }

        scheduleFromFrameLocked(startFrame: startFrame)
        if shouldPlay {
            isPlayingFlag = true
            playerNode?.play()
            stateChannel.value = .playing(source: source, positionMs: clampedMs, durationMs: durationMs)
            startTickerLocked()
        } else {
            isPlayingFlag = false
            stateChannel.value = .paused(source: source, positionMs: clampedMs, durationMs: durationMs)
        }
    }

    private func seekAndPlayLocked(positionMs: Int64) {
        isPlayingFlag = true
        seekLocked(positionMs: positionMs)
    }

    private func stopLocked() {
        generation &+= 1
        stopTickerLocked()
        isPlayingFlag = false
        playerNode?.stop()
        closePcmHandleLocked()
        activeMode = nil
        currentSource = nil
        baseFrame = 0
        lastPositionMs = 0
        durationMs = 0
        totalFrames = 0
        sessionGuard.deactivate(owner: .playback)
        stateChannel.value = .idle
    }

    // MARK: - Source Resolution

    private struct ResolvedPlayable {
        let mode: ActiveMode
        let format: AVAudioFormat
        let totalFrames: Int64
        let durationMs: Int64
    }

    private func resolvePlayableMode(for source: PlaybackSource) -> ResolvedPlayable? {
        let primaryURL = files.fileURL(for: source.relativePath)

        switch source {
        case .inFlightPcm(_, _, let byteLength):
            return resolveRawPcm(url: primaryURL, overrideByteLength: byteLength)
        case .rawPcm:
            return resolveRawPcm(url: primaryURL, overrideByteLength: nil)
        case .committedTake(let takeId, _, let mimeType):
            let ext = primaryURL.pathExtension.lowercased()
            if mimeType == AudioFormat.mimeRawPcm || ext == "pcm" || primaryURL.lastPathComponent.hasSuffix(".pcm.tmp") {
                if let raw = resolveRawPcm(url: primaryURL, overrideByteLength: nil) {
                    return raw
                }
            } else if FileManager.default.fileExists(atPath: primaryURL.path),
                      let audioFile = try? AVAudioFile(forReading: primaryURL),
                      audioFile.length > 0 {
                let sr = audioFile.processingFormat.sampleRate
                let frames = audioFile.length
                let durMs = sr > 0 ? Int64((Double(frames) / sr) * 1000.0) : 0
                return ResolvedPlayable(
                    mode: .audioFile(audioFile),
                    format: audioFile.processingFormat,
                    totalFrames: frames,
                    durationMs: durMs
                )
            }

            if let fallbackRel = findFallbackPcmRelativePath(takeId: takeId) {
                return resolveRawPcm(url: files.fileURL(for: fallbackRel), overrideByteLength: nil)
            }
            return nil
        }
    }

    private func resolveRawPcm(url: URL, overrideByteLength: Int64?) -> ResolvedPlayable? {
        guard FileManager.default.fileExists(atPath: url.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let actualSize = (attrs[.size] as? NSNumber)?.int64Value,
              actualSize >= Int64(AudioFormat.bytesPerFrame) else {
            return nil
        }

        let effectiveBytes: Int64
        if let overrideByteLength, overrideByteLength > 0 {
            effectiveBytes = min(actualSize, overrideByteLength)
        } else {
            effectiveBytes = actualSize
        }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(AudioFormat.sampleRate),
            channels: AVAudioChannelCount(AudioFormat.channels),
            interleaved: false
        ) else {
            return nil
        }

        let frames = AudioFormat.framesForBytes(effectiveBytes)
        let durMs = AudioFormat.framesToMs(frames)
        return ResolvedPlayable(
            mode: .rawPcm(url),
            format: format,
            totalFrames: frames,
            durationMs: durMs
        )
    }

    private func findFallbackPcmRelativePath(takeId: String) -> String? {
        let pcmRel = TakePaths.pcm(takeId)
        if files.exists(pcmRel) && files.size(pcmRel) > 0 {
            return pcmRel
        }
        let tmpRel = TakePaths.pcmTmp(takeId)
        if files.exists(tmpRel) && files.size(tmpRel) > 0 {
            return tmpRel
        }
        return nil
    }

    // MARK: - Engine & Scheduling

    private func prepareEngine(for format: AVAudioFormat) throws {
        if audioEngine == nil {
            let engine = AVAudioEngine()
            let node = AVAudioPlayerNode()
            engine.attach(node)
            audioEngine = engine
            playerNode = node
        }

        guard let engine = audioEngine, let node = playerNode else { return }

        if connectedFormat == nil ||
            connectedFormat?.sampleRate != format.sampleRate ||
            connectedFormat?.channelCount != format.channelCount ||
            connectedFormat?.commonFormat != format.commonFormat {
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            connectedFormat = format
        }

        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    private func scheduleFromFrameLocked(startFrame: Int64) {
        guard let mode = activeMode, let node = playerNode else { return }
        let gen = generation

        switch mode {
        case .audioFile(let file):
            let remaining = max(0, file.length - startFrame)
            guard remaining > 0 else {
                handlePlaybackCompletedLocked(gen: gen)
                return
            }
            let frameCount = AVAudioFrameCount(min(remaining, Int64(UInt32.max)))
            node.scheduleSegment(
                file,
                startingFrame: AVAudioFramePosition(startFrame),
                frameCount: frameCount,
                at: nil
            ) { [weak self] in
                self?.queue.async { [weak self] in
                    self?.handlePlaybackCompletedLocked(gen: gen)
                }
            }

        case .rawPcm(let url):
            do {
                let handle = try FileHandle(forReadingFrom: url)
                let startByte = max(0, startFrame) * Int64(AudioFormat.bytesPerFrame)
                let maxBytes = totalFrames * Int64(AudioFormat.bytesPerFrame)
                try handle.seek(toOffset: UInt64(min(startByte, maxBytes)))
                pcmHandle = handle
                pcmTotalBytes = maxBytes
                pcmCursorByte = min(startByte, maxBytes)
                pcmInFlightBuffers = 0
                pcmReachedEOF = pcmCursorByte >= pcmTotalBytes
                pumpRawPcmBuffersLocked(gen: gen)
            } catch {
                if let src = currentSource {
                    isPlayingFlag = false
                    stopTickerLocked()
                    stateChannel.value = .error(source: src, error: .sourceUnavailable(detail: error.localizedDescription))
                }
            }
        }
    }

    private func pumpRawPcmBuffersLocked(gen: UInt64) {
        guard gen == generation,
              let node = playerNode,
              let handle = pcmHandle,
              let format = connectedFormat else {
            return
        }

        while pcmInFlightBuffers < Self.maxInFlightPcmBuffers && !pcmReachedEOF {
            let remainingBytes = pcmTotalBytes - pcmCursorByte
            if remainingBytes < Int64(AudioFormat.bytesPerFrame) {
                pcmReachedEOF = true
                break
            }

            let maxBytesToRead = min(remainingBytes, Int64(Self.pcmBufferFrames) * Int64(AudioFormat.bytesPerFrame))
            let alignedBytes = Int(maxBytesToRead) & ~1
            guard alignedBytes >= 2 else {
                pcmReachedEOF = true
                break
            }

            guard let data = try? handle.read(upToCount: alignedBytes), data.count >= 2 else {
                pcmReachedEOF = true
                break
            }

            let sampleCount = data.count / 2
            guard let pcmBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)),
                  let outPtr = pcmBuf.floatChannelData?[0] else {
                pcmReachedEOF = true
                break
            }

            pcmBuf.frameLength = AVAudioFrameCount(sampleCount)
            data.withUnsafeBytes { raw in
                for i in 0..<sampleCount {
                    let lo = UInt16(raw[i * 2])
                    let hi = UInt16(raw[i * 2 + 1]) << 8
                    let sample = Int16(bitPattern: lo | hi)
                    outPtr[i] = Float(sample) / 32768.0
                }
            }

            pcmCursorByte += Int64(sampleCount * 2)
            if pcmCursorByte >= pcmTotalBytes {
                pcmReachedEOF = true
            }
            pcmInFlightBuffers += 1

            node.scheduleBuffer(pcmBuf) { [weak self] in
                self?.queue.async { [weak self] in
                    self?.onRawPcmBufferCompletedLocked(gen: gen)
                }
            }
        }

        if pcmReachedEOF && pcmInFlightBuffers == 0 {
            handlePlaybackCompletedLocked(gen: gen)
        }
    }

    private func onRawPcmBufferCompletedLocked(gen: UInt64) {
        guard gen == generation else { return }
        pcmInFlightBuffers = max(0, pcmInFlightBuffers - 1)
        pumpRawPcmBuffersLocked(gen: gen)
    }

    private func handlePlaybackCompletedLocked(gen: UInt64) {
        guard gen == generation, let source = currentSource else { return }
        isPlayingFlag = false
        stopTickerLocked()
        closePcmHandleLocked()
        lastPositionMs = durationMs
        sessionGuard.deactivate(owner: .playback)
        stateChannel.value = .ended(source: source, durationMs: durationMs)
    }

    private func closePcmHandleLocked() {
        try? pcmHandle?.close()
        pcmHandle = nil
        pcmInFlightBuffers = 0
        pcmReachedEOF = false
    }

    // MARK: - Position Ticker & System Observers

    private func startTickerLocked() {
        stopTickerLocked()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(100), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            self?.onTickLocked()
        }
        tickerTimer = timer
        timer.resume()
    }

    private func stopTickerLocked() {
        tickerTimer?.cancel()
        tickerTimer = nil
    }

    private func onTickLocked() {
        guard isPlayingFlag, let source = currentSource else { return }
        let posMs = computePositionMsLocked()
        lastPositionMs = posMs
        stateChannel.value = .playing(source: source, positionMs: posMs, durationMs: durationMs)
    }

    private func computePositionMsLocked() -> Int64 {
        guard let node = playerNode,
              let nodeTime = node.lastRenderTime,
              nodeTime.isSampleTimeValid,
              let playerTime = node.playerTime(forNodeTime: nodeTime),
              sampleRate > 0 else {
            return lastPositionMs
        }
        let currentFrame = baseFrame + max(0, playerTime.sampleTime)
        let ms = Int64((Double(currentFrame) / sampleRate) * 1000.0)
        return min(max(ms, 0), durationMs)
    }

    private func registerSystemObservers() {
        #if os(iOS) || os(tvOS) || os(watchOS)
        let center = NotificationCenter.default
        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] notification in
            guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType),
                  type == .began else {
                return
            }
            self?.pause()
        }

        routeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] notification in
            guard let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
                  reason == .oldDeviceUnavailable else {
                return
            }
            self?.pause()
        }
        #endif
    }
}
