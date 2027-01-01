import CSongPadAudio
import Foundation
import SongPadAudio
import SongPadModel
import XCTest

final class CaptureWriterThreadTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SongPadWriterThreadTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testDrainsRingBufferToPcmAndPeaksOnDedicatedThread() throws {
        guard let ring = songpad_ring_create(UInt32(AudioFormat.sampleRate * 2)) else {
            XCTFail("Failed to create ring buffer")
            return
        }
        defer { songpad_ring_destroy(ring) }

        let pcmURL = tempDir.appendingPathComponent("audio.pcm.tmp")
        let peaksURL = tempDir.appendingPathComponent("peaks.wave")
        let writer = PcmWriter(fileURL: pcmURL, syncEverySamples: 48_000)
        try writer.open(append: false)

        let ampsBox = LockedBox<[Float]>([])
        let syncCallbacksBox = LockedBox<Int>(0)

        let reducer = PeakReducer { amp in
            ampsBox.withLock { $0.append(amp) }
        }
        let clockMapping = ClockMapping()
        let thread = CaptureWriterThread(
            ringBuffer: ring,
            writer: writer,
            reducer: reducer,
            clockMapping: clockMapping,
            onSyncCadence: {
                syncCallbacksBox.withLock { $0 += 1 }
            },
            onError: { err in
                XCTFail("Unexpected writer error: \(err)")
            }
        )

        thread.start()

        // Write 1.2 seconds of audio in 960-sample bursts
        let burst = [Int16](repeating: 4000, count: 960)
        for _ in 0..<60 {
            burst.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                let written = songpad_ring_write(ring, base, 960)
                XCTAssertEqual(written, 960)
            }
        }

        // Wait briefly for writer thread to drain, then shut down cleanly
        let deadline = Date().addingTimeInterval(2.0)
        while thread.framesWritten < 60 * 960 && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }

        thread.shutdown()
        thread.waitUntilFinished(timeoutSeconds: 2.0)
        try writer.close()
        try reducer.writePeaksFile(to: peaksURL)

        XCTAssertEqual(writer.samplesWritten, 60 * 960)
        XCTAssertGreaterThanOrEqual(syncCallbacksBox.value, 1)
        XCTAssertGreaterThanOrEqual(ampsBox.value.count, 10)
        XCTAssertEqual(PeakReducer.readPeaksFile(at: peaksURL).count, 120)
    }

    func testImmediateShutdownAfterStartExitsPromptly() throws {
        guard let ring = songpad_ring_create(1024) else {
            XCTFail("Failed to create ring buffer")
            return
        }
        defer { songpad_ring_destroy(ring) }

        let pcmURL = tempDir.appendingPathComponent("immediate.pcm.tmp")
        let writer = PcmWriter(fileURL: pcmURL)
        try writer.open(append: false)

        let reducer = PeakReducer { _ in }
        let thread = CaptureWriterThread(
            ringBuffer: ring,
            writer: writer,
            reducer: reducer,
            clockMapping: ClockMapping(),
            onSyncCadence: {},
            onError: { err in
                XCTFail("Unexpected writer error: \(err)")
            }
        )

        thread.start()
        thread.shutdown()
        thread.waitUntilFinished(timeoutSeconds: 1.0)
        try writer.close()
        XCTAssertEqual(writer.samplesWritten, 0)
    }
}
