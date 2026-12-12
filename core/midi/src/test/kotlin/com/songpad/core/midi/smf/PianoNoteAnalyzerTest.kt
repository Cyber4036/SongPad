package com.songpad.core.midi.smf

import com.google.common.truth.Truth.assertThat
import com.songpad.core.model.midi.MidiEvent
import com.songpad.core.model.midi.PianoNoteAnalyzer
import com.songpad.core.model.midi.PianoNoteRole
import org.junit.Test

class PianoNoteAnalyzerTest {

    @Test
    fun `round-trips SmfWriter output into time-stamped played notes and chord clusters`() {
        // C major triad at t = 1,000 ms (48,000 frames) held until t = 1,500 ms (72,000 frames),
        // followed by a single D4 at t = 2,000 ms (96,000 frames) held until t = 2,400 ms (115,200 frames).
        val events = listOf(
            MidiEvent(frameIndex = 48_000L, note = 60, velocity = 100, isNoteOn = true),  // C4
            MidiEvent(frameIndex = 48_500L, note = 64, velocity = 96, isNoteOn = true),   // E4 (~10 ms later)
            MidiEvent(frameIndex = 49_000L, note = 67, velocity = 92, isNoteOn = true),   // G4 (~20 ms later)
            MidiEvent(frameIndex = 72_000L, note = 60, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 72_000L, note = 64, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 72_000L, note = 67, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 96_000L, note = 62, velocity = 105, isNoteOn = true),  // D4
            MidiEvent(frameIndex = 115_200L, note = 62, velocity = 0, isNoteOn = false),
        )

        val smfBytes = SmfWriter.write(events)
        val parsedEvents = PianoNoteAnalyzer.readSmfBytes(smfBytes)
        val timeline = PianoNoteAnalyzer.analyzeEvents(parsedEvents)

        assertThat(timeline.isNotEmpty).isTrue()
        assertThat(timeline.notes).hasSize(4)
        assertThat(timeline.clusters).hasSize(2)

        val chordCluster = timeline.clusters[0]
        assertThat(chordCluster.startMs).isEqualTo(1_000L)
        assertThat(chordCluster.chordName).isEqualTo("C maj")
        assertThat(chordCluster.notesSummary).isEqualTo("C4 · E4 · G4")
        assertThat(chordCluster.displayTitle).isEqualTo("C maj · C4 · E4 · G4")

        val singleCluster = timeline.clusters[1]
        assertThat(singleCluster.startMs).isEqualTo(2_000L)
        assertThat(singleCluster.chordName).isNull()
        assertThat(singleCluster.notesSummary).isEqualTo("D4")
        assertThat(singleCluster.displayTitle).isEqualTo("D4")

        // Synchronized lookup at 1,200 ms returns all three notes of the C major chord as Harmony
        assertThat(timeline.activeNotesAt(1_200L)).containsExactly(60, 64, 67)
        assertThat(timeline.activeNoteRolesAt(1_200L)).containsExactly(
            60, PianoNoteRole.HARMONY,
            64, PianoNoteRole.HARMONY,
            67, PianoNoteRole.HARMONY,
        )
        assertThat(timeline.activeClusterIndexAt(1_200L)).isEqualTo(0)

        // Synchronized lookup at 2,100 ms returns D4 as Melody
        assertThat(timeline.activeNotesAt(2_100L)).containsExactly(62)
        assertThat(timeline.activeNoteRolesAt(2_100L)).containsExactly(62, PianoNoteRole.MELODY)
        assertThat(timeline.activeClusterIndexAt(2_100L)).isEqualTo(1)

        // Sequence phrase groups the C maj chord with the following D4 lead note
        assertThat(timeline.phrases).hasSize(1)
        assertThat(timeline.phrases[0].chordName).isEqualTo("C maj")
        assertThat(timeline.phrases[0].harmonyNotes).containsExactly("C4", "E4", "G4").inOrder()
        assertThat(timeline.phrases[0].melodyNotes).containsExactly("D4")
        assertThat(timeline.formatForSongNote("Piano sketch")).isEqualTo("Piano sketch: C maj (D4)")
    }

    @Test
    fun `detects minor, seventh, and extended ninth chords and separates live harmony from melody`() {
        assertThat(PianoNoteAnalyzer.noteName(60)).isEqualTo("C4")
        assertThat(PianoNoteAnalyzer.noteName(61)).isEqualTo("C#4")
        assertThat(PianoNoteAnalyzer.noteName(69)).isEqualTo("A4")

        assertThat(PianoNoteAnalyzer.detectChordName(listOf(57, 60, 64))).isEqualTo("A min")
        assertThat(PianoNoteAnalyzer.detectChordName(listOf(60, 64, 67, 71))).isEqualTo("C maj7")
        assertThat(PianoNoteAnalyzer.detectChordName(listOf(62, 65, 69, 72))).isEqualTo("D min7")
        assertThat(PianoNoteAnalyzer.detectChordName(listOf(50, 53, 57, 60, 64))).isEqualTo("D min9")

        // Sustained Dm7 harmony (D3 F3 A3 C4) with E4 melody played on top at t = 800 ms
        val events = listOf(
            MidiEvent(frameIndex = 0L, note = 50, velocity = 90, isNoteOn = true),
            MidiEvent(frameIndex = 2_400L, note = 53, velocity = 90, isNoteOn = true),
            MidiEvent(frameIndex = 4_800L, note = 57, velocity = 90, isNoteOn = true),
            MidiEvent(frameIndex = 7_200L, note = 60, velocity = 90, isNoteOn = true),
            MidiEvent(frameIndex = 38_400L, note = 64, velocity = 100, isNoteOn = true),
            MidiEvent(frameIndex = 96_000L, note = 64, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 144_000L, note = 50, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 144_000L, note = 53, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 144_000L, note = 57, velocity = 0, isNoteOn = false),
            MidiEvent(frameIndex = 144_000L, note = 60, velocity = 0, isNoteOn = false),
        )
        val timeline = PianoNoteAnalyzer.analyzeEvents(events)
        val readout = timeline.activeReadoutAt(1_000L)
        assertThat(readout.chordLabel).isEqualTo("D min9")
        assertThat(readout.melodyNotes).containsExactly("E4")
        assertThat(readout.harmonyNotes).containsExactly("D3", "F3", "A3", "C4").inOrder()
    }
}
