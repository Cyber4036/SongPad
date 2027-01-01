import Foundation

/// Layer 1 primitives: the two personalities' ramps matching `Palette.kt`.
/// Components outside `Theme` consume `SemanticColors` only.
enum Palette {
    struct Ramp: Sendable {
        let base: RGBA
        let c100: RGBA
        let c200: RGBA
        let c400: RGBA
        let c600: RGBA
        let c700: RGBA
        let c800: RGBA
        let c900: RGBA

        init(
            base: UInt32,
            c100: UInt32,
            c200: UInt32,
            c400: UInt32,
            c600: UInt32,
            c700: UInt32,
            c800: UInt32,
            c900: UInt32
        ) {
            self.base = RGBA(hex: base)
            self.c100 = RGBA(hex: c100)
            self.c200 = RGBA(hex: c200)
            self.c400 = RGBA(hex: c400)
            self.c600 = RGBA(hex: c600)
            self.c700 = RGBA(hex: c700)
            self.c800 = RGBA(hex: c800)
            self.c900 = RGBA(hex: c900)
        }
    }

    struct Spec: Sendable {
        let bg: RGBA
        let surface: RGBA
        let text: RGBA
        let neutral: Ramp
        let accent: Ramp
        let accent2: Ramp
        let record: RGBA
        let dividerBase: RGBA
        let dividerAlpha: Double
    }

    static let songPadLight = Spec(
        bg: RGBA(hex: 0xF5EAD8),
        surface: RGBA(hex: 0xEBDDC5),
        text: RGBA(hex: 0x201E1D),
        neutral: Ramp(
            base: 0x2E2B25,
            c100: 0xF9F4ED,
            c200: 0xEEE7DB,
            c400: 0xC0B6A5,
            c600: 0x82796A,
            c700: 0x645C50,
            c800: 0x474238,
            c900: 0x2E2B25
        ),
        accent: Ramp(
            base: 0xC67139,
            c100: 0xFFF2EB,
            c200: 0xFFE1D0,
            c400: 0xF6A06B,
            c600: 0xB2622D,
            c700: 0x8C491A,
            c800: 0x643312,
            c900: 0x402310
        ),
        accent2: Ramp(
            base: 0x7A8A5E,
            c100: 0xF0FAE1,
            c200: 0xE1EECC,
            c400: 0xAEBF92,
            c600: 0x728157,
            c700: 0x56633F,
            c800: 0x3D472B,
            c900: 0x272E1B
        ),
        record: RGBA(hex: 0xC67139),
        dividerBase: RGBA(hex: 0x201E1D),
        dividerAlpha: 0.16
    )

    static let songPadDark = Spec(
        bg: RGBA(hex: 0x1B1815),
        surface: RGBA(hex: 0x38322B),
        text: RGBA(hex: 0xF4EBDD),
        neutral: Ramp(
            base: 0xE6DCCD,
            c100: 0x332E28,
            c200: 0x3D372F,
            c400: 0x5D5449,
            c600: 0xA79B8A,
            c700: 0xC7BBA8,
            c800: 0xE6DCCD,
            c900: 0xF4EBDD
        ),
        accent: Ramp(
            base: 0xE08A4C,
            c100: 0x3A2517,
            c200: 0x4A2E1B,
            c400: 0xF0A468,
            c600: 0xF0A468,
            c700: 0xF6BD8D,
            c800: 0xF7CBA4,
            c900: 0xFBE0C8
        ),
        accent2: Ramp(
            base: 0x2B3122,
            c100: 0x2B3122,
            c200: 0x3D472B,
            c400: 0x8FA073,
            c600: 0xAEBF92,
            c700: 0xCCDBB2,
            c800: 0xD3DFBA,
            c900: 0xE1EECC
        ),
        record: RGBA(hex: 0xE08A4C),
        dividerBase: RGBA(hex: 0xF4EBDD),
        dividerAlpha: 0.16
    )

    static let melodyLight = Spec(
        bg: RGBA(hex: 0xE9E0FA),
        surface: RGBA(hex: 0xFDFAFF),
        text: RGBA(hex: 0x1C1233),
        neutral: Ramp(
            base: 0x2E1D4F,
            c100: 0xF1EAFD,
            c200: 0xE0D4F8,
            c400: 0xAB98D9,
            c600: 0x6B5E8E,
            c700: 0x4E3480,
            c800: 0x332552,
            c900: 0x241640
        ),
        accent: Ramp(
            base: 0x7B2FF7,
            c100: 0xE2D2FF,
            c200: 0xCFB4FF,
            c400: 0x8F45E0,
            c600: 0x6620DD,
            c700: 0x54159F,
            c800: 0x3D0E78,
            c900: 0x2A0A55
        ),
        accent2: Ramp(
            base: 0x00B3C8,
            c100: 0xD8F6FA,
            c200: 0xB6F4FB,
            c400: 0x2EE6F5,
            c600: 0x00B3C8,
            c700: 0x0B8FA0,
            c800: 0x075D6B,
            c900: 0x0B3B45
        ),
        record: RGBA(hex: 0xFF3355),
        dividerBase: RGBA(hex: 0x4A2A8A),
        dividerAlpha: 0.20
    )

    static let melodyDark = Spec(
        bg: RGBA(hex: 0x0D0718),
        surface: RGBA(hex: 0x2A1D47),
        text: RGBA(hex: 0xF3EBFF),
        neutral: Ramp(
            base: 0xE6D9FF,
            c100: 0x241640,
            c200: 0x2E1D4F,
            c400: 0x4E3480,
            c600: 0xA992D6,
            c700: 0xCDBCF0,
            c800: 0xE6D9FF,
            c900: 0xF3EBFF
        ),
        accent: Ramp(
            base: 0xB46BFF,
            c100: 0x2A1550,
            c200: 0x3A1D6E,
            c400: 0xA06BFA,
            c600: 0xC98CFF,
            c700: 0xDCB0FF,
            c800: 0xEAD0FF,
            c900: 0xF5E8FF
        ),
        accent2: Ramp(
            base: 0x2EE6F5,
            c100: 0x0B3B45,
            c200: 0x075D6B,
            c400: 0x00B3C8,
            c600: 0x2EE6F5,
            c700: 0x8AF0F8,
            c800: 0xB6F4FB,
            c900: 0xD8F6FA
        ),
        record: RGBA(hex: 0xFF5A7A),
        dividerBase: RGBA(hex: 0xC9A6FF),
        dividerAlpha: 0.22
    )

    /// Status colors shared by all four themes; chroma adjusted per personality/darkness via `Tone.muted`.
    static let success = RGBA(hex: 0x3E8E5A)
    static let warning = RGBA(hex: 0xD69A2B)
    static let destructive = RGBA(hex: 0xD64545)
}
