import FeatureSong
import Foundation
import SongPadModel

/// Type-safe NavigationStack destinations carrying IDs only (never mutable domain objects)
/// so stale paths degrade gracefully rather than crashing.
public enum AppRoute: Hashable, Codable, Sendable {
    case record(songId: String? = nil, initialType: TakeType = .voice, autoStart: Bool = false, openLyrics: Bool = false)
    case songDetail(songId: String, tab: SongDetailTab = .home, targetId: String? = nil)
    case search(songId: String? = nil)
    case export(songId: String, takeId: String? = nil)
    case settings

    private enum CodingKeys: String, CodingKey {
        case kind
        case songId
        case initialType
        case autoStart
        case openLyrics
        case tab
        case targetId
        case takeId
    }

    private enum Kind: String, Codable {
        case record
        case songDetail
        case search
        case export
        case settings
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .record:
            let songId = try container.decodeIfPresent(String.self, forKey: .songId)
            let initialType = try container.decodeIfPresent(TakeType.self, forKey: .initialType) ?? .voice
            let autoStart = try container.decodeIfPresent(Bool.self, forKey: .autoStart) ?? false
            let openLyrics = try container.decodeIfPresent(Bool.self, forKey: .openLyrics) ?? false
            self = .record(songId: songId, initialType: initialType, autoStart: autoStart, openLyrics: openLyrics)

        case .songDetail:
            let songId = try container.decode(String.self, forKey: .songId)
            let rawTab = try container.decodeIfPresent(String.self, forKey: .tab)
            let tab = rawTab.flatMap(SongDetailTab.init(rawValue:)) ?? .home
            let targetId = try container.decodeIfPresent(String.self, forKey: .targetId)
            self = .songDetail(songId: songId, tab: tab, targetId: targetId)

        case .search:
            let songId = try container.decodeIfPresent(String.self, forKey: .songId)
            self = .search(songId: songId)

        case .export:
            let songId = try container.decode(String.self, forKey: .songId)
            let takeId = try container.decodeIfPresent(String.self, forKey: .takeId)
            self = .export(songId: songId, takeId: takeId)

        case .settings:
            self = .settings
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .record(let songId, let initialType, let autoStart, let openLyrics):
            try container.encode(Kind.record, forKey: .kind)
            try container.encodeIfPresent(songId, forKey: .songId)
            try container.encode(initialType, forKey: .initialType)
            try container.encode(autoStart, forKey: .autoStart)
            try container.encode(openLyrics, forKey: .openLyrics)

        case .songDetail(let songId, let tab, let targetId):
            try container.encode(Kind.songDetail, forKey: .kind)
            try container.encode(songId, forKey: .songId)
            try container.encode(tab.rawValue, forKey: .tab)
            try container.encodeIfPresent(targetId, forKey: .targetId)

        case .search(let songId):
            try container.encode(Kind.search, forKey: .kind)
            try container.encodeIfPresent(songId, forKey: .songId)

        case .export(let songId, let takeId):
            try container.encode(Kind.export, forKey: .kind)
            try container.encode(songId, forKey: .songId)
            try container.encodeIfPresent(takeId, forKey: .takeId)

        case .settings:
            try container.encode(Kind.settings, forKey: .kind)
        }
    }
}

/// Root modal sheets presented via `.sheet(item:)`.
public enum AppSheet: Identifiable, Equatable, Sendable {
    case reminders
    case unifiedImport
    case quickExport
    case setSongReminder(Song)

    public var id: String {
        switch self {
        case .reminders: return "reminders"
        case .unifiedImport: return "unifiedImport"
        case .quickExport: return "quickExport"
        case .setSongReminder(let song): return "setSongReminder:\(song.id)"
        }
    }
}
