import Foundation
import SongPadModel
import XCTest
@testable import SongPadAudio

final class AudioSessionGuardTests: XCTestCase {
    override func setUp() {
        super.setUp()
        CaptureSessionFlag.set(false)
    }

    override func tearDown() {
        CaptureSessionFlag.set(false)
        super.tearDown()
    }

    func testConfigureForPlaybackPreservesPlayAndRecordWhileCaptureActive() throws {
        let driver = MockAudioSessionDriver()
        let sessionGuard = AudioSessionGuard(driver: driver)

        try sessionGuard.configureForCapture(owner: .capture)
        try sessionGuard.configureForPlayback()

        XCTAssertEqual(sessionGuard.lastConfiguredCategory, .playAndRecord)
        XCTAssertEqual(sessionGuard.activeOwners, [.capture, .playback])
        XCTAssertEqual(driver.configuredCategories, [.playAndRecord, .playAndRecord])

        sessionGuard.deactivate(owner: .playback)
        XCTAssertEqual(driver.deactivationCount, 0)
        XCTAssertEqual(sessionGuard.activeOwners, [.capture])

        sessionGuard.deactivate(owner: .capture)
        XCTAssertEqual(driver.deactivationCount, 1)
        XCTAssertTrue(sessionGuard.activeOwners.isEmpty)
    }

    func testConfigureForPlaybackPreservesPlayAndRecordWhilePianoActive() throws {
        let driver = MockAudioSessionDriver()
        let sessionGuard = AudioSessionGuard(driver: driver)

        try sessionGuard.configureForCapture(owner: .piano)
        try sessionGuard.configureForPlayback()

        XCTAssertEqual(sessionGuard.lastConfiguredCategory, .playAndRecord)
        XCTAssertEqual(driver.configuredCategories, [.playAndRecord, .playAndRecord])
    }

    func testConfigureForPlaybackPreservesPlayAndRecordWhenCaptureSessionFlagIsActive() throws {
        let driver = MockAudioSessionDriver()
        let sessionGuard = AudioSessionGuard(driver: driver)

        CaptureSessionFlag.set(true)
        try sessionGuard.configureForPlayback()

        XCTAssertEqual(sessionGuard.lastConfiguredCategory, .playAndRecord)
        XCTAssertEqual(driver.configuredCategories, [.playAndRecord])
    }

    func testConfigureForPlaybackUsesPlaybackWhenIdle() throws {
        let driver = MockAudioSessionDriver()
        let sessionGuard = AudioSessionGuard(driver: driver)

        try sessionGuard.configureForPlayback()

        XCTAssertEqual(sessionGuard.lastConfiguredCategory, .playback)
        XCTAssertEqual(driver.configuredCategories, [.playback])

        sessionGuard.deactivate(owner: .playback)
        XCTAssertEqual(driver.deactivationCount, 1)
    }

    func testDeactivateCaptureDoesNotDeactivateSessionWhilePianoIsArmed() throws {
        let driver = MockAudioSessionDriver()
        let sessionGuard = AudioSessionGuard(driver: driver)

        try sessionGuard.configureForCapture(owner: .capture)
        try sessionGuard.configureForCapture(owner: .piano)

        sessionGuard.deactivate(owner: .capture)
        XCTAssertEqual(driver.deactivationCount, 0)
        XCTAssertEqual(sessionGuard.activeOwners, [.piano])

        sessionGuard.deactivate(owner: .piano)
        XCTAssertEqual(driver.deactivationCount, 1)
        XCTAssertTrue(sessionGuard.activeOwners.isEmpty)
    }

    func testBackwardCompatibleNoArgDeactivateOnlyRemovesCaptureOwner() throws {
        let driver = MockAudioSessionDriver()
        let sessionGuard = AudioSessionGuard(driver: driver)

        try sessionGuard.configureForCapture()
        try sessionGuard.configureForCapture(owner: .piano)

        sessionGuard.deactivate()
        XCTAssertEqual(driver.deactivationCount, 0)
        XCTAssertEqual(sessionGuard.activeOwners, [.piano])

        sessionGuard.deactivate(owner: .piano)
        XCTAssertEqual(driver.deactivationCount, 1)
        XCTAssertTrue(sessionGuard.activeOwners.isEmpty)
    }
}

private final class MockAudioSessionDriver: AudioSessionDriver, @unchecked Sendable {
    private let lock = NSLock()
    private var _configuredCategories: [AudioSessionCategoryKind] = []
    private var _deactivationCount = 0

    var configuredCategories: [AudioSessionCategoryKind] {
        lock.lock()
        defer { lock.unlock() }
        return _configuredCategories
    }

    var deactivationCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _deactivationCount
    }

    func configurePlayAndRecord(
        sampleRate: Double,
        ioBufferDuration: TimeInterval,
        configureHardwarePreferences: Bool
    ) throws {
        lock.lock()
        _configuredCategories.append(.playAndRecord)
        lock.unlock()
    }

    func configurePlayback() throws {
        lock.lock()
        _configuredCategories.append(.playback)
        lock.unlock()
    }

    func setActive(_ active: Bool, notifyOthersOnDeactivation: Bool) throws {
        if !active {
            lock.lock()
            _deactivationCount += 1
            lock.unlock()
        }
    }

    func isHeadphonesOrExternalOutput() -> Bool {
        false
    }
}
