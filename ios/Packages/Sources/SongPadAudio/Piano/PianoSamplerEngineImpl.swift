@preconcurrency import AVFoundation
import CSongPadAudio
import Foundation
import SongPadModel

/// Polyphonic 32-voice piano sampler driven by `CSongPadAudio`'s `PianoEngine` + `AVAudioSourceNode`.
/// Starts loading the 26 `.pcm` regions asynchronously on screen entry (`loadAsync()`), and feeds
/// `SamplerTap` when armed in `PIANO` or `VOICE_PIANO` mode.
public final class PianoSamplerEngineImpl: PianoSamplerEngine, @unchecked Sendable {
    private let loader: PianoRegionLoader
    private let sessionGuard: AudioSessionGuard
    private let loadedChannel = CurrentValueChannel<Bool>(false)
    private let lock = NSLock()

    private let enginePtr: OpaquePointer
    private let configQueue = DispatchQueue(label: "com.songpad.piano.config", qos: .userInitiated)
    private var loadStarted = false
    private var isArmed = false
    private var engineGeneration: UInt64 = 0
    private var armedMode: TakeType = .piano
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var renderContext: PianoRenderContext?
    private var configObserver: (any NSObjectProtocol)?

    public var loadedStream: AsyncStream<Bool> { loadedChannel.stream() }
    public var isLoaded: Bool { loadedChannel.value }

    public init(
        regionsDirectoryURL: URL? = nil,
        sessionGuard: AudioSessionGuard = AudioSessionGuard()
    ) {
        self.loader = PianoRegionLoader(directoryURL: regionsDirectoryURL)
        self.sessionGuard = sessionGuard
        guard let ptr = songpad_piano_create(Int32(AudioFormat.sampleRate)) else {
            fatalError("Failed to allocate songpad_piano_engine")
        }
        self.enginePtr = ptr
    }

    deinit {
        disarm()
        songpad_piano_destroy(enginePtr)
    }

    public func loadAsync() {
        lock.lock()
        if loadStarted {
            lock.unlock()
            return
        }
        loadStarted = true
        lock.unlock()

        let loader = self.loader
        let loadedChannel = self.loadedChannel

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let regions = try loader.loadRegions()
                for region in regions {
                    guard let self else { return }
                    let meta = region.metadata
                    region.pcm.withUnsafeBufferPointer { buf in
                        guard let base = buf.baseAddress else { return }
                        songpad_piano_load_region(
                            self.enginePtr,
                            meta.lokey,
                            meta.hikey,
                            meta.rootNote,
                            meta.looped,
                            meta.loopStartFrame,
                            meta.loopEndFrame,
                            base,
                            Int32(buf.count)
                        )
                    }
                }
                guard self != nil else { return }
                loadedChannel.value = !regions.isEmpty
            } catch {
                // Leave `isLoaded` false; noteOn/noteOff stay harmless no-ops.
            }
        }
    }

    public func arm(mode: TakeType) -> Result<Void, DomainException> {
        lock.lock()
        armedMode = mode
        switch mode {
        case .piano:
            songpad_sampler_tap_set_enabled(true, true)
        case .voicePiano:
            songpad_sampler_tap_set_enabled(true, false)
        case .voice:
            songpad_sampler_tap_set_enabled(false, false)
        }
        isArmed = true

        if let existing = audioEngine, existing.isRunning {
            lock.unlock()
            return .success(())
        }

        let oldEngine = audioEngine
        let oldObserver = configObserver
        audioEngine = nil
        sourceNode = nil
        renderContext = nil
        configObserver = nil
        engineGeneration &+= 1
        let gen = engineGeneration
        lock.unlock()

        if let oldObserver {
            NotificationCenter.default.removeObserver(oldObserver)
        }
        oldEngine?.stop()

        let result = startNewEngine(expectedGeneration: gen)
        if case .failure = result {
            lock.lock()
            if engineGeneration == gen {
                isArmed = false
            }
            lock.unlock()
            songpad_sampler_tap_set_enabled(false, false)
            sessionGuard.deactivate(owner: .piano)
        }
        return result
    }

    public func disarm() {
        songpad_sampler_tap_set_enabled(false, false)
        songpad_piano_all_notes_off(enginePtr)

        lock.lock()
        isArmed = false
        engineGeneration &+= 1
        let engine = audioEngine
        let observer = configObserver
        audioEngine = nil
        sourceNode = nil
        renderContext = nil
        configObserver = nil
        lock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        engine?.stop()
        sessionGuard.deactivate(owner: .piano)
    }

    private func enqueueConfigurationChange(expectedGeneration: UInt64) {
        configQueue.async { [weak self] in
            self?.rebuildEngineIfArmed(expectedGeneration: expectedGeneration)
        }
    }

    private func rebuildEngineIfArmed(expectedGeneration: UInt64) {
        lock.lock()
        guard isArmed, engineGeneration == expectedGeneration else {
            lock.unlock()
            return
        }
        if let existing = audioEngine, existing.isRunning {
            lock.unlock()
            return
        }
        let oldEngine = audioEngine
        let oldObserver = configObserver
        audioEngine = nil
        sourceNode = nil
        renderContext = nil
        configObserver = nil
        engineGeneration &+= 1
        let nextGen = engineGeneration
        lock.unlock()

        if let oldObserver {
            NotificationCenter.default.removeObserver(oldObserver)
        }
        oldEngine?.stop()

        _ = startNewEngine(expectedGeneration: nextGen)
    }

    private func startNewEngine(expectedGeneration: UInt64) -> Result<Void, DomainException> {
        do {
            try sessionGuard.configureForCapture(owner: .piano)
        } catch {
            return domainFailure(PianoError.streamOpenFailed(detail: error.localizedDescription))
        }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(AudioFormat.sampleRate),
            channels: AVAudioChannelCount(AudioFormat.channels),
            interleaved: false
        ) else {
            return domainFailure(PianoError.streamOpenFailed(detail: "Failed to build 48kHz audio format"))
        }

        let context = PianoRenderContext(enginePtr: enginePtr)
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            context.render(frameCount: frameCount, audioBufferList: audioBufferList)
        }

        let engine = AVAudioEngine()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            self?.enqueueConfigurationChange(expectedGeneration: expectedGeneration)
        }

        engine.prepare()

        do {
            try engine.start()
        } catch {
            NotificationCenter.default.removeObserver(observer)
            engine.stop()
            return domainFailure(PianoError.streamOpenFailed(detail: error.localizedDescription))
        }

        lock.lock()
        guard isArmed, engineGeneration == expectedGeneration else {
            lock.unlock()
            NotificationCenter.default.removeObserver(observer)
            engine.stop()
            return .success(())
        }
        audioEngine = engine
        sourceNode = node
        renderContext = context
        configObserver = observer
        lock.unlock()

        return .success(())
    }

    public func noteOn(note: Int, velocity: Int) {
        guard (0...127).contains(note) else { return }
        let clampedVelocity = min(max(velocity, 0), 127)
        songpad_piano_note_on(enginePtr, Int32(note), Int32(clampedVelocity))
    }

    public func noteOff(note: Int) {
        guard (0...127).contains(note) else { return }
        songpad_piano_note_off(enginePtr, Int32(note))
    }

    public func release() {
        disarm()
    }
}

// MARK: - Real-Time Render Context (Zero Allocations / Zero Locks)

private final class PianoRenderContext: @unchecked Sendable {
    private static let scratchCapacity = 8192

    private let enginePtr: OpaquePointer
    private let scratch: UnsafeMutablePointer<Int16>

    init(enginePtr: OpaquePointer) {
        self.enginePtr = enginePtr
        self.scratch = UnsafeMutablePointer<Int16>.allocate(capacity: Self.scratchCapacity)
    }

    deinit {
        scratch.deallocate()
    }

    func render(frameCount: AVAudioFrameCount, audioBufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let totalFrames = Int(frameCount)
        let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
        guard totalFrames > 0, !abl.isEmpty else {
            return noErr
        }

        var frameOffset = 0
        while frameOffset < totalFrames {
            let chunk = min(totalFrames - frameOffset, Self.scratchCapacity)
            songpad_piano_render(enginePtr, scratch, Int32(chunk))
            songpad_sampler_tap_write(scratch, UInt32(chunk))

            for bufIndex in 0..<abl.count {
                guard let rawPtr = abl[bufIndex].mData else { continue }
                let outPtr = rawPtr.assumingMemoryBound(to: Float.self)
                let chCount = max(1, Int(abl[bufIndex].mNumberChannels))
                if chCount == 1 {
                    for i in 0..<chunk {
                        outPtr[frameOffset + i] = Float(scratch[i]) / 32768.0
                    }
                } else {
                    for i in 0..<chunk {
                        let sample = Float(scratch[i]) / 32768.0
                        let base = (frameOffset + i) * chCount
                        for ch in 0..<chCount {
                            outPtr[base + ch] = sample
                        }
                    }
                }
            }

            frameOffset += chunk
        }
        return noErr
    }
}
