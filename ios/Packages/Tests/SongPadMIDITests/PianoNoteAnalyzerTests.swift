import XCTest
@testable import SongPadMIDI
import SongPadModel

final class PianoNoteAnalyzerTests: XCTestCase {
    func testRoundTripsSmfWriterOutputIntoTimeStampedPlayedNotesAndChordClusters() {
        let events = [
            MidiEvent(frameIndex: 48_000, note: 60, velocity: 100, isNoteOn: true),
            MidiEvent(frameIndex: 48_500, note: 64, velocity: 96, isNoteOn: true),
            MidiEvent(frameIndex: 49_000, note: 67, velocity: 92, isNoteOn: true),
            MidiEvent(frameIndex: 72_000, note: 60, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 72_000, note: 64, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 72_000, note: 67, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 96_000, note: 62, velocity: 105, isNoteOn: true),
            MidiEvent(frameIndex: 115_200, note: 62, velocity: 0, isNoteOn: false),
        ]

        let smfBytes = SmfWriter.write(events)
        let parsedEvents = PianoNoteAnalyzer.readSmfBytes(smfBytes)
        let timeline = PianoNoteAnalyzer.analyzeEvents(parsedEvents)

        XCTAssertTrue(timeline.isNotEmpty)
        XCTAssertEqual(timeline.notes.count, 4)
        XCTAssertEqual(timeline.clusters.count, 2)

        let chordCluster = timeline.clusters[0]
        XCTAssertEqual(chordCluster.startMs, 1_000)
        XCTAssertEqual(chordCluster.chordName, "C maj")
        XCTAssertEqual(chordCluster.notesSummary, "C4 · E4 · G4")
        XCTAssertEqual(chordCluster.displayTitle, "C maj · C4 · E4 · G4")

        let singleCluster = timeline.clusters[1]
        XCTAssertEqual(singleCluster.startMs, 2_000)
        XCTAssertNil(singleCluster.chordName)
        XCTAssertEqual(singleCluster.notesSummary, "D4")
        XCTAssertEqual(singleCluster.displayTitle, "D4")

        XCTAssertEqual(timeline.activeNotesAt(positionMs: 1_200), [60, 64, 67])
        XCTAssertEqual(timeline.activeNoteRolesAt(positionMs: 1_200), [60: .harmony, 64: .harmony, 67: .harmony])
        XCTAssertEqual(timeline.activeClusterIndexAt(positionMs: 1_200), 0)

        XCTAssertEqual(timeline.activeNotesAt(positionMs: 2_100), [62])
        XCTAssertEqual(timeline.activeNoteRolesAt(positionMs: 2_100), [62: .melody])
        XCTAssertEqual(timeline.activeClusterIndexAt(positionMs: 2_100), 1)

        XCTAssertEqual(timeline.phrases.count, 1)
        XCTAssertEqual(timeline.phrases[0].chordName, "C maj")
        XCTAssertEqual(timeline.phrases[0].harmonyNotes, ["C4", "E4", "G4"])
        XCTAssertEqual(timeline.phrases[0].melodyNotes, ["D4"])
        XCTAssertEqual(timeline.formatForSongNote(takeName: "Piano sketch"), "Piano sketch: C maj (D4)")
    }

    func testDetectsMinorSeventhAndExtendedNinthChordsAndSeparatesLiveHarmonyFromMelody() {
        XCTAssertEqual(PianoNoteAnalyzer.noteName(60), "C4")
        XCTAssertEqual(PianoNoteAnalyzer.noteName(61), "C#4")
        XCTAssertEqual(PianoNoteAnalyzer.noteName(69), "A4")

        XCTAssertEqual(PianoNoteAnalyzer.detectChordName([57, 60, 64]), "A min")
        XCTAssertEqual(PianoNoteAnalyzer.detectChordName([60, 64, 67, 71]), "C maj7")
        XCTAssertEqual(PianoNoteAnalyzer.detectChordName([62, 65, 69, 72]), "D min7")
        XCTAssertEqual(PianoNoteAnalyzer.detectChordName([50, 53, 57, 60, 64]), "D min9")

        let events = [
            MidiEvent(frameIndex: 0, note: 50, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 2_400, note: 53, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 4_800, note: 57, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 7_200, note: 60, velocity: 90, isNoteOn: true),
            MidiEvent(frameIndex: 38_400, note: 64, velocity: 100, isNoteOn: true),
            MidiEvent(frameIndex: 96_000, note: 64, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 144_000, note: 50, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 144_000, note: 53, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 144_000, note: 57, velocity: 0, isNoteOn: false),
            MidiEvent(frameIndex: 144_000, note: 60, velocity: 0, isNoteOn: false),
        ]
        let timeline = PianoNoteAnalyzer.analyzeEvents(events)
        let readout = timeline.activeReadoutAt(positionMs: 1_000)
        XCTAssertEqual(readout.chordLabel, "D min9")
        XCTAssertEqual(readout.melodyNotes, ["E4"])
        XCTAssertEqual(readout.harmonyNotes, ["D3", "F3", "A3", "C4"])
    }
}
