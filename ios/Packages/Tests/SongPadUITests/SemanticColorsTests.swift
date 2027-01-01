import SwiftUI
import XCTest
@testable import SongPadUI

final class SemanticColorsTests: XCTestCase {
    private struct ContractRow {
        let variant: ThemeVariant
        let bg: String
        let surface: String
        let text: String
        let accent: String
        let accent2: String
        let record: String
        let dividerAlpha: Double
    }

    private let contractTable: [ContractRow] = [
        ContractRow(
            variant: .songPadLight,
            bg: "#F5EAD8",
            surface: "#EBDDC5",
            text: "#201E1D",
            accent: "#C67139",
            accent2: "#7A8A5E",
            record: "#C67139",
            dividerAlpha: 0.16
        ),
        ContractRow(
            variant: .songPadDark,
            bg: "#1B1815",
            surface: "#38322B",
            text: "#F4EBDD",
            accent: "#E08A4C",
            accent2: "#2B3122",
            record: "#E08A4C",
            dividerAlpha: 0.16
        ),
        ContractRow(
            variant: .melodyLight,
            bg: "#E9E0FA",
            surface: "#FDFAFF",
            text: "#1C1233",
            accent: "#7B2FF7",
            accent2: "#00B3C8",
            record: "#FF3355",
            dividerAlpha: 0.20
        ),
        ContractRow(
            variant: .melodyDark,
            bg: "#0D0718",
            surface: "#2A1D47",
            text: "#F3EBFF",
            accent: "#B46BFF",
            accent2: "#2EE6F5",
            record: "#FF5A7A",
            dividerAlpha: 0.22
        ),
    ]

    func testSemanticRolesMatchSpecContractTableForAllFourVariants() {
        for row in contractTable {
            let colors = SemanticColors.forVariant(row.variant)
            XCTAssertEqual(colors.raw.bg.hexString, row.bg, "bg mismatch for \(row.variant)")
            XCTAssertEqual(colors.raw.surface.hexString, row.surface, "surface mismatch for \(row.variant)")
            XCTAssertEqual(colors.raw.text.hexString, row.text, "text mismatch for \(row.variant)")
            XCTAssertEqual(colors.raw.accent.hexString, row.accent, "accent mismatch for \(row.variant)")
            XCTAssertEqual(colors.raw.accent2.hexString, row.accent2, "accent2 mismatch for \(row.variant)")
            XCTAssertEqual(colors.raw.record.hexString, row.record, "record mismatch for \(row.variant)")
            XCTAssertEqual(colors.raw.divider.a, row.dividerAlpha, accuracy: 0.005, "divider alpha mismatch for \(row.variant)")
            XCTAssertEqual(colors.isDark, row.variant.isDark)
        }
    }

    func testOklchRoundTripsWithinOneEightBitStep() {
        let hexSamples: [UInt32] = [0xC67139, 0x7B2FF7, 0x0D0718, 0xF5EAD8, 0x2EE6F5, 0x3E8E5A, 0xD69A2B, 0xD64545]
        let tolerance = 1.5 / 255.0
        for hex in hexSamples {
            let original = RGBA(hex: hex)
            let roundTripped = Oklch.fromRGBA(original).toRGBA()
            XCTAssertLessThan(abs(roundTripped.r - original.r), tolerance)
            XCTAssertLessThan(abs(roundTripped.g - original.g), tolerance)
            XCTAssertLessThan(abs(roundTripped.b - original.b), tolerance)
            XCTAssertEqual(roundTripped.a, original.a, accuracy: 1e-9)
        }
    }

    func testToneDerivationsBehavePerceptually() {
        let base = RGBA(hex: 0xC67139)
        let baseOklch = Oklch.fromRGBA(base)

        let soft = Tone.soft(base, alpha: 0.18)
        XCTAssertEqual(soft.a, 0.18, accuracy: 1e-6)

        let pressedLight = Oklch.fromRGBA(Tone.pressed(base, isDark: false))
        let pressedDark = Oklch.fromRGBA(Tone.pressed(base, isDark: true))
        XCTAssertLessThan(pressedLight.l, baseOklch.l)
        XCTAssertGreaterThan(pressedDark.l, baseOklch.l)

        let mutedLight = Oklch.fromRGBA(Tone.muted(RGBA(hex: 0x3E8E5A), isDark: false))
        let baseStatus = Oklch.fromRGBA(RGBA(hex: 0x3E8E5A))
        XCTAssertLessThan(mutedLight.c, baseStatus.c)
        XCTAssertGreaterThan(mutedLight.l, baseStatus.l)

        let mutedDark = Oklch.fromRGBA(Tone.muted(RGBA(hex: 0x3E8E5A), isDark: true))
        XCTAssertLessThan(mutedDark.c, baseStatus.c)
        XCTAssertLessThan(mutedDark.l, baseStatus.l)
    }

    func testOnAccentAndEnvironmentDefaults() {
        XCTAssertEqual(SemanticColors.melodyLight.raw.onAccent.hexString, "#FFFFFF")
        XCTAssertTrue(SemanticColors.songPadDark.isDark)

        let env = EnvironmentValues()
        XCTAssertEqual(env.semanticColors, SemanticColors.songPadLight)
        XCTAssertEqual(env.themeVariant, .songPadLight)
    }
}
