import Foundation
import SongPadModel

/// Shared in-memory tables behind the fake repositories, so one test can wire several fakes to the same data.
public final class InMemoryStore: Sendable {
    public let clock: FakeClock
    public let ids: SequentialIdGenerator

    public let songs = CurrentValueChannel<[String: Song]>([:])
    public let takes = CurrentValueChannel<[String: Take]>([:])
    public let documents = CurrentValueChannel<[String: LyricsDocument]>([:]) // keyed by songId or docId
    public let sectionDrafts = CurrentValueChannel<[String: SectionDraft]>([:]) // keyed by sectionId
    public let notes = CurrentValueChannel<[String: Note]>([:])
    public let nudges = CurrentValueChannel<[String: Nudge]>([:])

    public init(
        clock: FakeClock = FakeClock(),
        ids: SequentialIdGenerator = SequentialIdGenerator()
    ) {
        self.clock = clock
        self.ids = ids
    }

    public func sectionsOf(songId: String) -> [Section] {
        documents.value[songId]?.withDrafts(sectionDrafts.value).sections ?? []
    }
}
