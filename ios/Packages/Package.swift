// swift-tools-version: 6.0
import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let clameDir = packageDir.appendingPathComponent("Sources/CLame", isDirectory: true)
let lameRootDir = clameDir.appendingPathComponent("lame", isDirectory: true)
let lameLibDir = lameRootDir.appendingPathComponent("libmp3lame", isDirectory: true)
let hasVendoredLame = FileManager.default.fileExists(
    atPath: lameLibDir.appendingPathComponent("lame.c").path
)

let clameTopLevelSources: [String] = {
    let entries = (try? FileManager.default.contentsOfDirectory(atPath: clameDir.path)) ?? []
    let cFiles = entries.filter { $0.hasSuffix(".c") }.sorted()
    return cFiles.isEmpty ? ["_placeholder.c"] : cFiles
}()

let clameSources: [String] = {
    guard hasVendoredLame else {
        return clameTopLevelSources
    }
    let lameEntries = (try? FileManager.default.contentsOfDirectory(atPath: lameLibDir.path)) ?? []
    let lameCFiles = lameEntries
        .filter { $0.hasSuffix(".c") && $0 != "mpglib_interface.c" }
        .sorted()
        .map { "lame/libmp3lame/\($0)" }
    return clameTopLevelSources + lameCFiles
}()

let clameExcludes: [String] = {
    guard hasVendoredLame else {
        return FileManager.default.fileExists(atPath: lameRootDir.path) ? ["lame"] : []
    }
    var excludes = [
        "lame/libmp3lame/vector",
        "lame/libmp3lame/i386",
        "lame/libmp3lame/mpglib_interface.c",
        "lame/mpglib",
    ].filter {
        FileManager.default.fileExists(atPath: clameDir.appendingPathComponent($0).path)
    }
    // Exclude non-source/non-header build metadata files (e.g. Makefile.am, Makefile.in) inside lame/
    // so SwiftPM emits zero unhandled-file warnings when vendored.
    for subdir in ["lame", "lame/include", "lame/libmp3lame"] {
        let dirURL = clameDir.appendingPathComponent(subdir, isDirectory: true)
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: dirURL.path)) ?? []
        for entry in entries.sorted() {
            let rel = "\(subdir)/\(entry)"
            let full = clameDir.appendingPathComponent(rel)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: full.path, isDirectory: &isDir), !isDir.boolValue else {
                continue
            }
            if !entry.hasSuffix(".c") && !entry.hasSuffix(".h") && !excludes.contains(rel) {
                excludes.append(rel)
            }
        }
    }
    return excludes
}()

let clameCSettings: [CSetting] = hasVendoredLame ? [
    .headerSearchPath("lame"),
    .headerSearchPath("lame/include"),
    .headerSearchPath("lame/libmp3lame"),
    .headerSearchPath("lame/mpglib"),
    .define("STDC_HEADERS", to: "1"),
    .define("HAVE_CONFIG_H", to: "1"),
    .define("SONGPAD_HAS_LAME", to: "1"),
] : []

let package = Package(
    name: "SongPadPackages",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "SongPadModel", targets: ["SongPadModel"]),
        .library(name: "SongPadMIDI", targets: ["SongPadMIDI"]),
        .library(name: "SongPadDataTesting", targets: ["SongPadDataTesting"]),
        .library(name: "SongPadData", targets: ["SongPadData"]),
        .library(name: "CSongPadAudio", targets: ["CSongPadAudio"]),
        .library(name: "CLame", targets: ["CLame"]),
        .library(name: "SongPadAudio", targets: ["SongPadAudio"]),
        .library(name: "SongPadUI", targets: ["SongPadUI"]),
        .library(name: "FeatureCapture", targets: ["FeatureCapture"]),
        .library(name: "FeatureSong", targets: ["FeatureSong"]),
        .library(name: "FeatureSearch", targets: ["FeatureSearch"]),
        .library(name: "FeatureNudges", targets: ["FeatureNudges"]),
        .library(name: "FeatureExport", targets: ["FeatureExport"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
    ],
    targets: [
        // MARK: - Core Libraries
        .target(
            name: "SongPadModel",
            dependencies: []
        ),
        .target(
            name: "SongPadMIDI",
            dependencies: ["SongPadModel"]
        ),
        .target(
            name: "SongPadDataTesting",
            dependencies: ["SongPadModel", "SongPadMIDI"]
        ),
        .target(
            name: "SongPadData",
            dependencies: [
                "SongPadModel",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .target(
            name: "CSongPadAudio",
            dependencies: [],
            path: "Sources/CSongPadAudio",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("src"),
            ]
        ),
        .target(
            name: "CLame",
            dependencies: [],
            path: "Sources/CLame",
            exclude: clameExcludes,
            sources: clameSources,
            publicHeadersPath: "include",
            cSettings: clameCSettings
        ),
        .target(
            name: "SongPadAudio",
            dependencies: [
                "SongPadModel",
                "CSongPadAudio",
                "CLame",
            ]
        ),
        .target(
            name: "SongPadUI",
            dependencies: ["SongPadModel"]
        ),

        // MARK: - Feature Libraries (Zero Cross-Feature Dependencies)
        .target(
            name: "FeatureCapture",
            dependencies: ["SongPadModel", "SongPadMIDI", "SongPadUI"]
        ),
        .target(
            name: "FeatureSong",
            dependencies: ["SongPadModel", "SongPadUI"]
        ),
        .target(
            name: "FeatureSearch",
            dependencies: ["SongPadModel", "SongPadUI"]
        ),
        .target(
            name: "FeatureNudges",
            dependencies: ["SongPadModel", "SongPadUI"]
        ),
        .target(
            name: "FeatureExport",
            dependencies: [
                "SongPadModel",
                "SongPadMIDI",
                "SongPadAudio",
                "SongPadUI",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),

        // MARK: - Test Targets
        .testTarget(
            name: "SongPadModelTests",
            dependencies: ["SongPadModel", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "SongPadMIDITests",
            dependencies: ["SongPadMIDI", "SongPadModel", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "SongPadDataTests",
            dependencies: ["SongPadData", "SongPadModel", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "SongPadAudioTests",
            dependencies: ["SongPadAudio", "SongPadModel", "SongPadDataTesting", "CSongPadAudio", "CLame"]
        ),
        .testTarget(
            name: "SongPadUITests",
            dependencies: ["SongPadUI", "SongPadModel"]
        ),
        .testTarget(
            name: "FeatureCaptureTests",
            dependencies: ["FeatureCapture", "SongPadModel", "SongPadMIDI", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "FeatureSongTests",
            dependencies: ["FeatureSong", "SongPadModel", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "FeatureSearchTests",
            dependencies: ["FeatureSearch", "SongPadModel", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "FeatureNudgesTests",
            dependencies: ["FeatureNudges", "SongPadModel", "SongPadDataTesting"]
        ),
        .testTarget(
            name: "FeatureExportTests",
            dependencies: ["FeatureExport", "SongPadModel", "SongPadMIDI", "SongPadAudio", "SongPadDataTesting"]
        ),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx17
)
