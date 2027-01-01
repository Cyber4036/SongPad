import Foundation
import SongPadModel
import UIKit
import UniformTypeIdentifiers

private enum ShareExtensionConstants {
    static let appGroupIdentifier = "group.com.songpad.app"
    static let stagedImportsDirectoryName = "staged_imports"
    static let manifestFileName = "manifest.json"
    static let importDeepLink = URL(string: "songpad://import")!
}

private struct ShareManifest: Codable, Sendable {
    struct Entry: Codable, Sendable {
        let fileName: String
        let displayName: String
        let mimeType: String?
    }

    let batchId: String
    let createdAtMillis: Int64
    let items: [Entry]
}

@MainActor
public final class ShareViewController: UIViewController {
    private var didStartStaging = false

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStartStaging else { return }
        didStartStaging = true
        Task {
            await processSharedItems()
        }
    }

    private func processSharedItems() async {
        guard let context = extensionContext else {
            return
        }

        let providers: [NSItemProvider] = (context.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }

        guard !providers.isEmpty,
              let containerURL = FileManager.default.containerURL(
                  forSecurityApplicationGroupIdentifier: ShareExtensionConstants.appGroupIdentifier
              ) else {
            context.completeRequest(returningItems: nil)
            return
        }

        let batchId = UuidV7.shared.newId()
        let batchDir = containerURL
            .appendingPathComponent(ShareExtensionConstants.stagedImportsDirectoryName, isDirectory: true)
            .appendingPathComponent(batchId, isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: batchDir, withIntermediateDirectories: true)
        } catch {
            context.completeRequest(returningItems: nil)
            return
        }

        var entries: [ShareManifest.Entry] = []
        for (index, provider) in providers.enumerated() {
            if let entry = await stageProvider(provider, index: index, into: batchDir) {
                entries.append(entry)
            }
        }

        if entries.isEmpty {
            try? FileManager.default.removeItem(at: batchDir)
            context.completeRequest(returningItems: nil)
            return
        }

        let manifest = ShareManifest(
            batchId: batchId,
            createdAtMillis: Int64(Date().timeIntervalSince1970 * 1000.0),
            items: entries
        )
        let manifestURL = batchDir.appendingPathComponent(ShareExtensionConstants.manifestFileName, isDirectory: false)
        if let manifestData = try? JSONEncoder().encode(manifest) {
            try? manifestData.write(to: manifestURL, options: .atomic)
        }

        _ = await openHostImportRoute(context: context)
        context.completeRequest(returningItems: nil)
    }

    private func openHostImportRoute(context: NSExtensionContext) async -> Bool {
        await withCheckedContinuation { continuation in
            context.open(ShareExtensionConstants.importDeepLink) { opened in
                continuation.resume(returning: opened)
            }
        }
    }

    private func stageProvider(_ provider: NSItemProvider, index: Int, into batchDir: URL) async -> ShareManifest.Entry? {
        let preferredTypes: [(identifier: String, fallbackExt: String, mime: String?)] = [
            ("com.songpad.project", "songpad", AudioFormat.mimeSongpadProject),
            (UTType.zip.identifier, "zip", "application/zip"),
            (UTType.midi.identifier, "mid", AudioFormat.mimeMidi),
            (UTType.audio.identifier, "m4a", nil),
            (UTType.fileURL.identifier, "bin", nil),
            (UTType.data.identifier, "bin", nil),
            (UTType.plainText.identifier, "txt", "text/plain"),
        ]

        for candidate in preferredTypes where provider.hasItemConformingToTypeIdentifier(candidate.identifier) {
            if candidate.identifier == UTType.plainText.identifier {
                if let text = await loadPlainText(from: provider) {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    let suggested = provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let baseName = (suggested?.isEmpty == false ? suggested! : "Shared Lyrics")
                    let displayName = baseName.lowercased().hasSuffix(".txt") ? baseName : "\(baseName).txt"
                    let stagedFileName = "\(index)-\(sanitizeFileName(displayName))"
                    let destURL = batchDir.appendingPathComponent(stagedFileName, isDirectory: false)
                    do {
                        try Data(text.utf8).write(to: destURL, options: .atomic)
                        return ShareManifest.Entry(fileName: stagedFileName, displayName: displayName, mimeType: "text/plain")
                    } catch {
                        continue
                    }
                }
            } else if let staged = await loadFileOrData(
                from: provider,
                typeIdentifier: candidate.identifier,
                fallbackExt: candidate.fallbackExt,
                fallbackMime: candidate.mime,
                index: index,
                into: batchDir
            ) {
                return staged
            }
        }
        return nil
    }

    private func loadPlainText(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let string = item as? String {
                    continuation.resume(returning: string)
                } else if let data = item as? Data {
                    continuation.resume(returning: String(data: data, encoding: .utf8))
                } else if let url = item as? URL {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    continuation.resume(returning: try? String(contentsOf: url, encoding: .utf8))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadFileOrData(
        from provider: NSItemProvider,
        typeIdentifier: String,
        fallbackExt: String,
        fallbackMime: String?,
        index: Int,
        into batchDir: URL
    ) async -> ShareManifest.Entry? {
        let suggestedName = provider.suggestedName
        if let entry = await loadFile(
            from: provider,
            typeIdentifier: typeIdentifier,
            fallbackExt: fallbackExt,
            fallbackMime: fallbackMime,
            suggestedName: suggestedName,
            index: index,
            into: batchDir
        ) {
            return entry
        }
        return await loadData(
            from: provider,
            typeIdentifier: typeIdentifier,
            fallbackExt: fallbackExt,
            fallbackMime: fallbackMime,
            suggestedName: suggestedName,
            index: index,
            into: batchDir
        )
    }

    private func loadFile(
        from provider: NSItemProvider,
        typeIdentifier: String,
        fallbackExt: String,
        fallbackMime: String?,
        suggestedName: String?,
        index: Int,
        into batchDir: URL
    ) async -> ShareManifest.Entry? {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let rawName = url.lastPathComponent.isEmpty
                    ? ((suggestedName ?? "shared_item") + ".\(fallbackExt)")
                    : url.lastPathComponent
                let displayName = Self.cleanFileName(rawName)
                let stagedFileName = "\(index)-\(Self.sanitizeFileName(displayName))"
                let destURL = batchDir.appendingPathComponent(stagedFileName, isDirectory: false)
                do {
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.copyItem(at: url, to: destURL)
                    continuation.resume(returning: ShareManifest.Entry(
                        fileName: stagedFileName,
                        displayName: displayName,
                        mimeType: fallbackMime
                    ))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadData(
        from provider: NSItemProvider,
        typeIdentifier: String,
        fallbackExt: String,
        fallbackMime: String?,
        suggestedName: String?,
        index: Int,
        into batchDir: URL
    ) async -> ShareManifest.Entry? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                guard let data, !data.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                let base = suggestedName?.isEmpty == false ? suggestedName! : "shared_item"
                let displayName = base.contains(".") ? base : "\(base).\(fallbackExt)"
                let stagedFileName = "\(index)-\(Self.sanitizeFileName(displayName))"
                let destURL = batchDir.appendingPathComponent(stagedFileName, isDirectory: false)
                do {
                    try data.write(to: destURL, options: .atomic)
                    continuation.resume(returning: ShareManifest.Entry(
                        fileName: stagedFileName,
                        displayName: displayName,
                        mimeType: fallbackMime
                    ))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private nonisolated static func cleanFileName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "shared_item" : trimmed
    }

    private nonisolated static func sanitizeFileName(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let s = String(mapped).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "item" : s
    }
}
