import Foundation

/// Relative paths derived from take/note UUIDv7 identifiers. Absolute paths are never stored in DB.
public enum TakePaths: Sendable {
    public static let takesDir = "takes"
    public static let notesDir = "notes"
    public static let tmpDir = "tmp"

    public static let audioPcmTmp = "audio.pcm.tmp"
    public static let audioPcm = "audio.pcm"
    public static let audioM4a = "audio.m4a"
    public static let audioFlac = "audio.flac"
    public static let audioWav = "audio.wav"
    public static let audioMp3 = "audio.mp3"
    public static let peaks = "peaks.wave"
    public static let eventsLog = "events.log"
    public static let performanceMid = "performance.mid"
    public static let noteImage = "image.jpg"

    public static func takeDir(_ takeId: String) -> String { "\(takesDir)/\(takeId)" }
    public static func pcmTmp(_ takeId: String) -> String { "\(takeDir(takeId))/\(audioPcmTmp)" }
    public static func pcm(_ takeId: String) -> String { "\(takeDir(takeId))/\(audioPcm)" }
    public static func m4a(_ takeId: String) -> String { "\(takeDir(takeId))/\(audioM4a)" }
    public static func flac(_ takeId: String) -> String { "\(takeDir(takeId))/\(audioFlac)" }
    public static func wav(_ takeId: String) -> String { "\(takeDir(takeId))/\(audioWav)" }
    public static func mp3(_ takeId: String) -> String { "\(takeDir(takeId))/\(audioMp3)" }
    public static func stored(_ takeId: String, mode: QualityMode) -> String { "\(takeDir(takeId))/\(mode.fileName)" }
    public static func peaks(_ takeId: String) -> String { "\(takeDir(takeId))/\(peaks)" }
    public static func eventsLog(_ takeId: String) -> String { "\(takeDir(takeId))/\(eventsLog)" }
    public static func midi(_ takeId: String) -> String { "\(takeDir(takeId))/\(performanceMid)" }
    public static func noteDir(_ noteId: String) -> String { "\(notesDir)/\(noteId)" }
    public static func noteImage(_ noteId: String) -> String { "\(noteDir(noteId))/\(noteImage)" }

    /// Inverse of `takeDir`: the take id a relative path belongs to, or nil.
    public static func takeIdOf(_ relativePath: String) -> String? {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts[0] == Substring(takesDir), !parts[1].isEmpty else {
            return nil
        }
        return String(parts[1])
    }
}
