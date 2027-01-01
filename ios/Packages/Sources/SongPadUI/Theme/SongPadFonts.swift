import CoreText
import Foundation
import SwiftUI

/// Bundled prototype typography (`caprasimo_regular.ttf` for Display/Headline and `figtree_variable.ttf`
/// for Title/Body/Label) scaled via SwiftUI Dynamic Type (`Font.custom(_:size:relativeTo:)`).
public enum SongPadFonts: Sendable {
    public static let caprasimoFileName = "caprasimo_regular"
    public static let figtreeFileName = "figtree_variable"

    public static let caprasimoPostScriptName = "Caprasimo-Regular"
    public static let figtreeRegularPostScriptName = "Figtree-Regular"
    public static let figtreeMediumPostScriptName = "Figtree-Medium"
    public static let figtreeSemiBoldPostScriptName = "Figtree-SemiBold"
    public static let figtreeBoldPostScriptName = "Figtree-Bold"

    public struct RegistrationReport: Sendable, Equatable {
        public let registeredURLs: [URL]
        public let alreadyAvailableCount: Int
        public let errors: [String]

        public init(registeredURLs: [URL], alreadyAvailableCount: Int, errors: [String]) {
            self.registeredURLs = registeredURLs
            self.alreadyAvailableCount = alreadyAvailableCount
            self.errors = errors
        }
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var registeredPaths: Set<String> = []

    /// Registers `caprasimo_regular.ttf` and `figtree_variable.ttf` with CoreText for the current process
    /// (used in unit tests and SwiftUI previews; app launch uses `Info.plist` `UIAppFonts`).
    @discardableResult
    public static func registerIfNeeded(
        bundle: Bundle = .main,
        additionalSearchDirectories: [URL] = []
    ) -> RegistrationReport {
        lock.lock()
        defer { lock.unlock() }

        let fontFileNames = [caprasimoFileName, figtreeFileName]
        var candidateURLs: [URL] = []

        for name in fontFileNames {
            if let url = bundle.url(forResource: name, withExtension: "ttf") {
                candidateURLs.append(url)
            } else {
                for dir in additionalSearchDirectories {
                    let url = dir.appendingPathComponent("\(name).ttf")
                    if FileManager.default.fileExists(atPath: url.path) {
                        candidateURLs.append(url)
                        break
                    }
                }
            }
        }

        var registered: [URL] = []
        var alreadyAvailable = 0
        var errors: [String] = []

        for url in candidateURLs {
            if registeredPaths.contains(url.path) {
                alreadyAvailable += 1
                continue
            }

            var cfError: Unmanaged<CFError>?
            let ok = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &cfError)
            if ok {
                registeredPaths.insert(url.path)
                registered.append(url)
            } else if let err = cfError?.takeRetainedValue() {
                let code = CFErrorGetCode(err)
                // kCTFontManagerErrorAlreadyRegistered (105) or duplicated font name is non-fatal.
                if code == CTFontManagerError.alreadyRegistered.rawValue {
                    registeredPaths.insert(url.path)
                    alreadyAvailable += 1
                } else {
                    errors.append(CFErrorCopyDescription(err) as String? ?? "Font registration failed for \(url.lastPathComponent)")
                }
            }
        }

        return RegistrationReport(
            registeredURLs: registered,
            alreadyAvailableCount: alreadyAvailable,
            errors: errors
        )
    }

    public static func isPostScriptFontAvailable(_ postScriptName: String) -> Bool {
        let ctFont = CTFontCreateWithName(postScriptName as CFString, 16, nil)
        let resolvedName = CTFontCopyPostScriptName(ctFont) as String
        return resolvedName == postScriptName
    }

    // MARK: - Dynamic Type Scale (matching Typography.kt)

    public static let displayLarge: Font = .custom(caprasimoPostScriptName, size: 40, relativeTo: .largeTitle)
    public static let displayMedium: Font = .custom(caprasimoPostScriptName, size: 32, relativeTo: .largeTitle)
    public static let headlineLarge: Font = .custom(caprasimoPostScriptName, size: 28, relativeTo: .title)
    public static let headlineMedium: Font = .custom(caprasimoPostScriptName, size: 24, relativeTo: .title2)
    public static let headlineSmall: Font = .custom(caprasimoPostScriptName, size: 20, relativeTo: .title3)

    public static let titleLarge: Font = .custom(figtreeSemiBoldPostScriptName, size: 20, relativeTo: .title3)
    public static let titleMedium: Font = .custom(figtreeSemiBoldPostScriptName, size: 16, relativeTo: .headline)
    public static let titleSmall: Font = .custom(figtreeMediumPostScriptName, size: 14, relativeTo: .subheadline)

    public static let bodyLarge: Font = .custom(figtreeRegularPostScriptName, size: 16, relativeTo: .body)
    public static let bodyMedium: Font = .custom(figtreeRegularPostScriptName, size: 14, relativeTo: .callout)
    public static let bodySmall: Font = .custom(figtreeRegularPostScriptName, size: 12, relativeTo: .caption)

    public static let labelLarge: Font = .custom(figtreeSemiBoldPostScriptName, size: 14, relativeTo: .subheadline)
    public static let labelMedium: Font = .custom(figtreeMediumPostScriptName, size: 12, relativeTo: .caption)
    public static let labelSmall: Font = .custom(figtreeMediumPostScriptName, size: 11, relativeTo: .caption2)

    public static func heading(size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font {
        .custom(caprasimoPostScriptName, size: size, relativeTo: style)
    }

    public static func body(
        size: CGFloat,
        weight: Font.Weight = .regular,
        relativeTo style: Font.TextStyle = .body
    ) -> Font {
        .custom(figtreePostScriptName(for: weight), size: size, relativeTo: style)
    }

    public static func tabularLabel(
        size: CGFloat = 12,
        weight: Font.Weight = .medium,
        relativeTo style: Font.TextStyle = .caption
    ) -> Font {
        .custom(figtreePostScriptName(for: weight), size: size, relativeTo: style)
            .monospacedDigit()
    }

    public static func figtreePostScriptName(for weight: Font.Weight) -> String {
        switch weight {
        case .bold, .heavy, .black:
            return figtreeBoldPostScriptName
        case .semibold:
            return figtreeSemiBoldPostScriptName
        case .medium:
            return figtreeMediumPostScriptName
        default:
            return figtreeRegularPostScriptName
        }
    }
}
