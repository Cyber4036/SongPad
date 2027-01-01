import Foundation
import SongPadAudio
import XCTest

final class PianoRegionLoaderTests: XCTestCase {
    private static func repoPianoAssetsURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // SongPadAudioTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("core/audio/src/main/assets/piano", isDirectory: true)
    }

    func testLoadsAll26VendoredPianoRegionsAndManifest() throws {
        let pianoDir = Self.repoPianoAssetsURL()
        let loader = PianoRegionLoader(directoryURL: pianoDir)

        let manifest = try loader.loadManifest()
        XCTAssertEqual(manifest.regions.count, 26)

        let regions = try loader.loadRegions()
        XCTAssertEqual(regions.count, 26)

        for region in regions {
            XCTAssertEqual(region.metadata.sampleRate, 48_000)
            XCTAssertEqual(Int64(region.pcm.count), region.metadata.totalFrames)
            XCTAssertGreaterThan(region.pcm.count, 0)
            if region.metadata.looped {
                XCTAssertGreaterThan(region.metadata.loopEndFrame, region.metadata.loopStartFrame)
                XCTAssertLessThanOrEqual(region.metadata.loopEndFrame, region.metadata.totalFrames)
            }
        }
    }
}
