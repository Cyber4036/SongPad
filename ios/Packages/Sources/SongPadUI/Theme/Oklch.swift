import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Pure sRGB RGBA representation in `0.0...1.0` for deterministic color math and unit verification.
public struct RGBA: Sendable, Equatable, Hashable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = min(max(r, 0.0), 1.0)
        self.g = min(max(g, 0.0), 1.0)
        self.b = min(max(b, 0.0), 1.0)
        self.a = min(max(a, 0.0), 1.0)
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(r: red, g: green, b: blue, a: alpha)
    }

    public var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    public func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r: r, g: g, b: b, a: alpha)
    }

    public var hexString: String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

/// Layer 1 of the token architecture: primitives expressed in OKLCH so tonal steps
/// (soft/pressed/muted variants) are derived perceptually via Björn Ottosson's OKLab pipeline.
public struct Oklch: Sendable, Equatable, Hashable {
    public let l: Double
    public let c: Double
    public let h: Double
    public let alpha: Double

    public init(l: Double, c: Double, h: Double, alpha: Double = 1.0) {
        self.l = l
        self.c = c
        self.h = h
        self.alpha = alpha
    }

    public func lighten(_ delta: Double) -> Oklch {
        Oklch(l: min(max(l + delta, 0.0), 1.0), c: c, h: h, alpha: alpha)
    }

    public func withChroma(_ chroma: Double) -> Oklch {
        Oklch(l: l, c: max(chroma, 0.0), h: h, alpha: alpha)
    }

    public func withAlpha(_ a: Double) -> Oklch {
        Oklch(l: l, c: c, h: h, alpha: min(max(a, 0.0), 1.0))
    }

    public func toRGBA() -> RGBA {
        let hr = h * Double.pi / 180.0
        let a = c * cos(hr)
        let b = c * sin(hr)
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b
        let l3 = l_ * l_ * l_
        let m3 = m_ * m_ * m_
        let s3 = s_ * s_ * s_
        let rl = +4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
        let gl = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
        let bl = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
        return RGBA(r: Self.gamma(rl), g: Self.gamma(gl), b: Self.gamma(bl), a: alpha)
    }

    public func toColor() -> Color {
        toRGBA().color
    }

    public static func fromRGBA(_ rgba: RGBA) -> Oklch {
        let r = linear(rgba.r)
        let g = linear(rgba.g)
        let b = linear(rgba.b)
        let l_ = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m_ = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s_ = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lVal = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
        let aVal = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
        let bVal = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
        let chroma = sqrt(aVal * aVal + bVal * bVal)
        var hue = atan2(bVal, aVal) * 180.0 / Double.pi
        if hue < 0 { hue += 360.0 }
        return Oklch(l: lVal, c: chroma, h: chroma < 1e-6 ? 0.0 : hue, alpha: rgba.a)
    }

    public static func fromHex(_ hex: UInt32, alpha: Double = 1.0) -> Oklch {
        fromRGBA(RGBA(hex: hex, alpha: alpha))
    }

    public static func fromColor(_ color: Color) -> Oklch {
        #if canImport(UIKit)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) {
            return fromRGBA(RGBA(r: Double(r), g: Double(g), b: Double(b), a: Double(a)))
        }
        #endif
        if let cgColor = color.cgColor,
           let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
           let components = converted.components,
           components.count >= 3 {
            let alpha = components.count >= 4 ? Double(components[3]) : Double(converted.alpha)
            return fromRGBA(RGBA(r: Double(components[0]), g: Double(components[1]), b: Double(components[2]), a: alpha))
        }
        return Oklch(l: 0, c: 0, h: 0, alpha: 1)
    }

    private static func linear(_ v: Double) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    private static func gamma(_ v: Double) -> Double {
        let x = min(max(v, 0.0), 1.0)
        return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1.0 / 2.4) - 0.055
    }
}

/// Perceptual tonal derivations used by the semantic layer.
public enum Tone: Sendable {
    public static func soft(_ base: RGBA, alpha: Double = 0.18) -> RGBA {
        Oklch.fromRGBA(base).withAlpha(alpha).toRGBA()
    }

    public static func pressed(_ base: RGBA, isDark: Bool) -> RGBA {
        Oklch.fromRGBA(base).lighten(isDark ? 0.06 : -0.06).toRGBA()
    }

    public static func muted(_ base: RGBA, isDark: Bool) -> RGBA {
        let oklch = Oklch.fromRGBA(base)
        return oklch.withChroma(oklch.c * 0.6).lighten(isDark ? -0.02 : 0.02).toRGBA()
    }

    public static func soft(_ base: Color, alpha: Double = 0.18) -> Color {
        Oklch.fromColor(base).withAlpha(alpha).toColor()
    }

    public static func pressed(_ base: Color, isDark: Bool) -> Color {
        Oklch.fromColor(base).lighten(isDark ? 0.06 : -0.06).toColor()
    }

    public static func muted(_ base: Color, isDark: Bool) -> Color {
        let oklch = Oklch.fromColor(base)
        return oklch.withChroma(oklch.c * 0.6).lighten(isDark ? -0.02 : 0.02).toColor()
    }
}
