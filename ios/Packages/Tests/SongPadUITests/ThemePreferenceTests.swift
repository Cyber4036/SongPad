import XCTest
@testable import SongPadUI

final class ThemePreferenceTests: XCTestCase {
    func testAllSixStorageStringsRoundTrip() {
        let cases: [(String, ThemeVariant.Personality, ThemeMode)] = [
            ("SONGPAD_SYSTEM", .songPad, .system),
            ("MELODY_SYSTEM", .melodyStudio, .system),
            ("SONGPAD_LIGHT", .songPad, .light),
            ("SONGPAD_DARK", .songPad, .dark),
            ("MELODY_LIGHT", .melodyStudio, .light),
            ("MELODY_DARK", .melodyStudio, .dark),
        ]

        for (raw, personality, mode) in cases {
            let decoded = ThemePreference.fromStorageValue(raw)
            XCTAssertEqual(decoded.personality, personality)
            XCTAssertEqual(decoded.mode, mode)
            XCTAssertEqual(decoded.toStorageValue(), raw)
        }
    }

    func testChangingThemeModeKeepsStyleUnchanged() {
        let melodySystem = ThemePreference(personality: .melodyStudio, mode: .system)

        let melodyDark = ThemePreference.fromStorageValue(
            ThemePreference(personality: melodySystem.personality, mode: .dark).toStorageValue()
        )
        XCTAssertEqual(melodyDark.personality, .melodyStudio)
        XCTAssertEqual(melodyDark.mode, .dark)

        let melodyLight = ThemePreference.fromStorageValue(
            ThemePreference(personality: melodyDark.personality, mode: .light).toStorageValue()
        )
        XCTAssertEqual(melodyLight.personality, .melodyStudio)
        XCTAssertEqual(melodyLight.mode, .light)

        let backToSystem = ThemePreference.fromStorageValue(
            ThemePreference(personality: melodyLight.personality, mode: .system).toStorageValue()
        )
        XCTAssertEqual(backToSystem.personality, .melodyStudio)
        XCTAssertEqual(backToSystem.mode, .system)
    }

    func testChangingStyleKeepsThemeModeUnchanged() {
        let songPadSystem = ThemePreference(personality: .songPad, mode: .system)
        let melodySystem = ThemePreference.fromStorageValue(
            ThemePreference(personality: .melodyStudio, mode: songPadSystem.mode).toStorageValue()
        )
        XCTAssertEqual(melodySystem.personality, .melodyStudio)
        XCTAssertEqual(melodySystem.mode, .system)

        let songPadDark = ThemePreference(personality: .songPad, mode: .dark)
        let melodyDark = ThemePreference.fromStorageValue(
            ThemePreference(personality: .melodyStudio, mode: songPadDark.mode).toStorageValue()
        )
        XCTAssertEqual(melodyDark.personality, .melodyStudio)
        XCTAssertEqual(melodyDark.mode, .dark)
    }

    func testNilOrUnknownStorageValueFallsBackToSongPadSystem() {
        for input in [nil, "", "UNKNOWN_THEME"] as [String?] {
            let pref = ThemePreference.fromStorageValue(input)
            XCTAssertEqual(pref.personality, .songPad)
            XCTAssertEqual(pref.mode, .system)
            XCTAssertEqual(pref.resolve(systemDark: true), .songPadDark)
            XCTAssertEqual(pref.resolve(systemDark: false), .songPadLight)
        }
    }

    func testMelodySystemResolvesWithSystemDarkMode() {
        let pref = ThemePreference.fromStorageValue("MELODY_SYSTEM")
        XCTAssertEqual(pref.resolve(systemDark: true), .melodyDark)
        XCTAssertEqual(pref.resolve(systemDark: false), .melodyLight)
    }
}
