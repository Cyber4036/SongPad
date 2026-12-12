package com.songpad.core.model.midi

import com.songpad.core.model.take.AudioFormat
import java.io.File
import java.nio.ByteBuffer

/**
 * Musical role inferred for a played piano note so the playback keyboard can visually separate
 * left-hand chord voicings (Harmony) from single-note / upper-voice leads (Melody).
 */
enum class PianoNoteRole {
    MELODY,
    HARMONY,
}

/**
 * A single sustained piano note decoded from a take's `performance.mid` (SMF Type 0) or `events.log`.
 */
data class PlayedPianoNote(
    val note: Int,
    val label: String,
    val startMs: Long,
    val endMs: Long,
    val velocity: Int,
    val role: PianoNoteRole = PianoNoteRole.MELODY,
) {
    val durationMs: Long get() = (endMs - startMs).coerceAtLeast(1L)
}

/**
 * A chronological note or chord cluster (notes struck simultaneously within [PianoNoteAnalyzer.CHORD_WINDOW_MS]).
 * When 2+ notes form a recognizable harmonic shape, [chordName] carries the chord symbol (e.g., "C maj", "Dm9", "G5")
 * while [notesSummary] always lists the individual notes played (e.g., "C4 · E4 · G4").
 */
data class PianoNoteCluster(
    val startMs: Long,
    val endMs: Long,
    val notes: List<PlayedPianoNote>,
    val chordName: String?,
) {
    val isChord: Boolean get() = chordName != null || notes.size >= 2
    val notesSummary: String = notes.map { it.label }.distinct().joinToString(" · ")
    val displayTitle: String = if (chordName != null) "$chordName · $notesSummary" else notesSummary
}

/**
 * A harmonic phrase for the Sequence tab and "+ Save to Notes" export:
 * pairs a chord voicing (harmony notes) with any melody lead notes played during that chord span.
 */
data class PianoSequencePhrase(
    val startMs: Long,
    val endMs: Long,
    val chordName: String?,
    val harmonyNotes: List<String>,
    val melodyNotes: List<String>,
) {
    val melodySummary: String get() = melodyNotes.joinToString(" · ")
    val harmonySummary: String get() = harmonyNotes.joinToString(" ")
}

/**
 * Live top-left readout snapshot for a specific playback position.
 */
data class ActivePianoReadout(
    val chordLabel: String?,
    val melodyNotes: List<String>,
    val harmonyNotes: List<String>,
) {
    val hasActiveNotes: Boolean get() = melodyNotes.isNotEmpty() || harmonyNotes.isNotEmpty()
}

/**
 * Full timeline of piano notes, harmonic clusters, and sequence phrases for a take, used by the
 * synchronized Piano Playback Dock (Live Keys keyboard + Sequence list + Save to Notes).
 */
data class PianoNoteTimeline(
    val notes: List<PlayedPianoNote>,
    val clusters: List<PianoNoteCluster>,
    val minKeyboardNote: Int,
    val maxKeyboardNote: Int,
    val phrases: List<PianoSequencePhrase> = emptyList(),
) {
    val isEmpty: Boolean get() = notes.isEmpty()
    val isNotEmpty: Boolean get() = notes.isNotEmpty()

    /**
     * Returns the set of MIDI notes visually active at [positionMs].
     * Uses a 140 ms minimum visual hold window so quick staccato key taps still clearly light up on the keyboard.
     */
    fun activeNotesAt(positionMs: Long, minVisualHoldMs: Long = 140L): Set<Int> {
        if (notes.isEmpty()) return emptySet()
        val result = HashSet<Int>(8)
        for (n in notes) {
            val visualEnd = maxOf(n.endMs, n.startMs + minVisualHoldMs)
            if (positionMs in n.startMs..visualEnd) {
                result += n.note
            }
        }
        return result
    }

    /**
     * Returns active MIDI notes mapped to their [PianoNoteRole] (Melody vs Harmony) at [positionMs].
     * If both a harmony and melody note share a pitch simultaneously, [PianoNoteRole.MELODY] wins.
     */
    fun activeNoteRolesAt(positionMs: Long, minVisualHoldMs: Long = 140L): Map<Int, PianoNoteRole> {
        if (notes.isEmpty()) return emptyMap()
        val result = HashMap<Int, PianoNoteRole>(8)
        for (n in notes) {
            val visualEnd = maxOf(n.endMs, n.startMs + minVisualHoldMs)
            if (positionMs in n.startMs..visualEnd) {
                val existing = result[n.note]
                if (existing == null || n.role == PianoNoteRole.MELODY) {
                    result[n.note] = n.role
                }
            }
        }
        return result
    }

    /**
     * Returns the live top-left readout (active chord badge + melody notes + harmony voicing notes) at [positionMs].
     */
    fun activeReadoutAt(positionMs: Long, minVisualHoldMs: Long = 140L): ActivePianoReadout {
        if (notes.isEmpty()) return ActivePianoReadout(null, emptyList(), emptyList())
        val active = ArrayList<PlayedPianoNote>(8)
        for (n in notes) {
            val visualEnd = maxOf(n.endMs, n.startMs + minVisualHoldMs)
            if (positionMs in n.startMs..visualEnd) {
                active += n
            }
        }

        val melody = active.filter { it.role == PianoNoteRole.MELODY }.sortedBy { it.note }.map { it.label }.distinct()
        val harmony = active.filter { it.role == PianoNoteRole.HARMONY }.sortedBy { it.note }.map { it.label }.distinct()

        // Prefer chord recognized from all currently sounding notes (e.g. Dm7 + E4 -> Dm9),
        // then harmony notes alone, then the active phrase's chord label.
        val phraseIdx = activePhraseIndexAt(positionMs)
        val phraseChord = if (phraseIdx >= 0) phrases.getOrNull(phraseIdx)?.chordName else null
        val liveChord = when {
            active.size >= 3 -> PianoNoteAnalyzer.detectChordName(active.map { it.note })
                ?: PianoNoteAnalyzer.detectChordName(active.filter { it.role == PianoNoteRole.HARMONY }.map { it.note })
                ?: phraseChord
            active.size == 2 -> PianoNoteAnalyzer.detectChordName(active.map { it.note }) ?: phraseChord
            else -> phraseChord
        }

        return ActivePianoReadout(
            chordLabel = liveChord,
            melodyNotes = melody,
            harmonyNotes = harmony,
        )
    }

    /**
     * Returns the index of the currently active (or most recently struck) [PianoNoteCluster] at [positionMs], or -1.
     */
    fun activeClusterIndexAt(positionMs: Long, minVisualHoldMs: Long = 180L): Int {
        if (clusters.isEmpty()) return -1
        for (i in clusters.indices.reversed()) {
            val c = clusters[i]
            val visualEnd = maxOf(c.endMs, c.startMs + minVisualHoldMs)
            if (positionMs in c.startMs..visualEnd) return i
        }
        return clusters.indexOfLast { it.startMs <= positionMs && positionMs - it.startMs <= 600L }
    }

    /**
     * Returns the index of the currently active [PianoSequencePhrase] at [positionMs], or -1.
     */
    fun activePhraseIndexAt(positionMs: Long): Int {
        if (phrases.isEmpty()) return -1
        for (i in phrases.indices.reversed()) {
            val p = phrases[i]
            if (positionMs in p.startMs..p.endMs) return i
        }
        val latestStarted = phrases.indexOfLast { it.startMs <= positionMs }
        return if (latestStarted >= 0) latestStarted else 0
    }

    /**
     * Formats the take's decoded chords & notes as a compact human-readable string for Song Notes.
     */
    fun formatForSongNote(takeName: String): String {
        if (isEmpty) return ""
        val sourcePhrases = phrases.ifEmpty {
            clusters.map { c ->
                PianoSequencePhrase(
                    startMs = c.startMs,
                    endMs = c.endMs,
                    chordName = c.chordName,
                    harmonyNotes = if (c.isChord) c.notes.map { it.label }.distinct() else emptyList(),
                    melodyNotes = if (!c.isChord) c.notes.map { it.label }.distinct() else emptyList(),
                )
            }
        }
        val body = sourcePhrases.take(16).joinToString(" → ") { p ->
            when {
                p.chordName != null && p.melodyNotes.isNotEmpty() ->
                    "${p.chordName} (${p.melodySummary})"
                p.chordName != null && p.harmonyNotes.isNotEmpty() ->
                    "${p.chordName} (${p.harmonySummary})"
                p.chordName != null -> p.chordName
                p.melodyNotes.isNotEmpty() -> p.melodySummary
                else -> p.harmonySummary
            }
        }
        return "$takeName: $body"
    }

    companion object {
        val EMPTY = PianoNoteTimeline(
            notes = emptyList(),
            clusters = emptyList(),
            minKeyboardNote = 48, // C3
            maxKeyboardNote = 71, // B4
            phrases = emptyList(),
        )
    }
}

/**
 * Pure-Kotlin SMF Type 0 (`performance.mid`) and `events.log` reader + harmonic chord analyzer.
 */
object PianoNoteAnalyzer {
    const val CHORD_WINDOW_MS = 65L
    private const val ROLLED_CHORD_MAX_SPAN_MS = 180L
    private val PITCH_NAMES = arrayOf("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")

    fun noteLabel(midiNote: Int): String {
        val clamped = midiNote.coerceIn(0, 127)
        val pitch = PITCH_NAMES[clamped % 12]
        val octave = (clamped / 12) - 1
        return "$pitch$octave"
    }

    fun noteName(midiNote: Int): String = noteLabel(midiNote)

    fun pitchClassName(midiNote: Int): String = PITCH_NAMES[midiNote.coerceIn(0, 127) % 12]

    fun frameToMs(frameIndex: Long): Long =
        (frameIndex.coerceAtLeast(0L) * 1000L) / AudioFormat.SAMPLE_RATE

    /**
     * Loads and analyzes a [PianoNoteTimeline] from a take's `performance.mid` file, falling back to `events.log`
     * if the take is still finalizing or was recovered before SMF serialization.
     */
    fun loadFromFiles(midiFile: File?, eventsLogFile: File?): PianoNoteTimeline {
        val events: List<MidiEvent> = when {
            midiFile != null && midiFile.exists() && midiFile.length() > 14L -> {
                runCatching { readSmfBytes(midiFile.readBytes()) }.getOrDefault(emptyList())
            }
            eventsLogFile != null && eventsLogFile.exists() && eventsLogFile.length() >= 12L -> {
                runCatching { readEventsLogBytes(eventsLogFile.readBytes()) }.getOrDefault(emptyList())
            }
            else -> emptyList()
        }
        return analyzeEvents(events)
    }

    /**
     * Parses a Standard MIDI File (SMF Type 0/1) byte array written by `SmfWriter` into [MidiEvent]s.
     */
    fun readSmfBytes(bytes: ByteArray): List<MidiEvent> {
        if (bytes.size < 22) return emptyList()
        if (bytes[0] != 0x4D.toByte() || bytes[1] != 0x54.toByte() || bytes[2] != 0x68.toByte() || bytes[3] != 0x64.toByte()) {
            return emptyList()
        }
        val buf = ByteBuffer.wrap(bytes)
        val headerLen = buf.getInt(4)
        val division = buf.getShort(12).toInt() and 0xFFFF
        val ppq = if (division > 0) division else MidiTiming.PPQ

        var pos = 8 + headerLen
        var microsPerQuarter = MidiTiming.MICROS_PER_QUARTER
        val events = ArrayList<MidiEvent>()

        while (pos + 8 <= bytes.size) {
            val isMTrk = bytes[pos] == 0x4D.toByte() &&
                bytes[pos + 1] == 0x54.toByte() &&
                bytes[pos + 2] == 0x72.toByte() &&
                bytes[pos + 3] == 0x6B.toByte()
            val chunkLen = ByteBuffer.wrap(bytes, pos + 4, 4).int
            val trackEnd = (pos + 8 + chunkLen).coerceAtMost(bytes.size)
            if (!isMTrk || chunkLen < 0) {
                pos = trackEnd
                continue
            }

            var i = pos + 8
            var currentTick = 0L
            var runningStatus = 0

            while (i < trackEnd) {
                val (delta, vlqBytes) = decodeVlq(bytes, i, trackEnd)
                if (vlqBytes <= 0) break
                i += vlqBytes
                currentTick += delta
                if (i >= trackEnd) break

                val b0 = bytes[i].toInt() and 0xFF
                val status: Int
                if (b0 and 0x80 != 0) {
                    status = b0
                    i++
                    if (status < 0xF0) runningStatus = status
                } else {
                    status = runningStatus
                }

                when {
                    status == 0xFF -> {
                        if (i >= trackEnd) break
                        val metaType = bytes[i].toInt() and 0xFF
                        i++
                        val (len, lenBytes) = decodeVlq(bytes, i, trackEnd)
                        if (lenBytes <= 0) break
                        i += lenBytes
                        val mLen = len.toInt().coerceAtLeast(0)
                        if (metaType == 0x51 && mLen == 3 && i + 3 <= trackEnd) {
                            microsPerQuarter = ((bytes[i].toInt() and 0xFF) shl 16) or
                                ((bytes[i + 1].toInt() and 0xFF) shl 8) or
                                (bytes[i + 2].toInt() and 0xFF)
                        }
                        i += mLen
                    }
                    status == 0xF0 || status == 0xF7 -> {
                        val (len, lenBytes) = decodeVlq(bytes, i, trackEnd)
                        if (lenBytes <= 0) break
                        i += lenBytes + len.toInt().coerceAtLeast(0)
                    }
                    (status and 0xF0) == 0x90 -> {
                        if (i + 2 > trackEnd) break
                        val note = bytes[i].toInt() and 0x7F
                        val vel = bytes[i + 1].toInt() and 0x7F
                        i += 2
                        val frame = tickToFrame(currentTick, ppq, microsPerQuarter)
                        events += MidiEvent(frame, note, vel, isNoteOn = vel > 0)
                    }
                    (status and 0xF0) == 0x80 -> {
                        if (i + 2 > trackEnd) break
                        val note = bytes[i].toInt() and 0x7F
                        i += 2
                        val frame = tickToFrame(currentTick, ppq, microsPerQuarter)
                        events += MidiEvent(frame, note, 0, isNoteOn = false)
                    }
                    (status and 0xF0) in listOf(0xA0, 0xB0, 0xE0) -> {
                        i += 2
                    }
                    (status and 0xF0) in listOf(0xC0, 0xD0) -> {
                        i += 1
                    }
                    else -> break
                }
            }
            pos = trackEnd
        }
        return events
    }

    /**
     * Reads the 12-byte big-endian `events.log` format (`frameIndex:int64 · note:uint8 · velocity:uint8 · on:uint8 · pad:uint8`).
     */
    fun readEventsLogBytes(bytes: ByteArray): List<MidiEvent> {
        val recordBytes = 12
        val n = bytes.size / recordBytes
        if (n <= 0) return emptyList()
        val buf = ByteBuffer.wrap(bytes)
        val events = ArrayList<MidiEvent>(n)
        repeat(n) {
            if (buf.remaining() < recordBytes) return@repeat
            val frame = buf.long
            val note = buf.get().toInt() and 0xFF
            val vel = buf.get().toInt() and 0xFF
            val on = buf.get().toInt() != 0
            buf.get()
            if (frame >= 0 && note in 0..127 && vel in 0..127) {
                events += MidiEvent(frame, note, vel, on && vel > 0)
            }
        }
        return events
    }

    /**
     * Pairs [MidiEvent]s into [PlayedPianoNote]s, classifies Harmony vs Melody roles,
     * groups simultaneous notes into [PianoNoteCluster]s, and builds [PianoSequencePhrase]s.
     */
    fun analyzeEvents(events: List<MidiEvent>): PianoNoteTimeline {
        if (events.isEmpty()) return PianoNoteTimeline.EMPTY
        val sorted = events.sortedWith(compareBy<MidiEvent> { it.frameIndex }.thenBy { if (it.isNoteOn) 1 else 0 })
        val activeOnsets = HashMap<Int, Pair<Long, Int>>() // note -> (startMs, velocity)
        val rawNotes = ArrayList<PlayedPianoNote>()

        for (e in sorted) {
            val timeMs = frameToMs(e.frameIndex)
            if (e.isNoteOn && e.velocity > 0) {
                activeOnsets.remove(e.note)?.let { (prevStart, prevVel) ->
                    rawNotes += PlayedPianoNote(
                        note = e.note,
                        label = noteLabel(e.note),
                        startMs = prevStart,
                        endMs = maxOf(timeMs, prevStart + 40L),
                        velocity = prevVel,
                    )
                }
                activeOnsets[e.note] = timeMs to e.velocity
            } else {
                activeOnsets.remove(e.note)?.let { (startMs, vel) ->
                    rawNotes += PlayedPianoNote(
                        note = e.note,
                        label = noteLabel(e.note),
                        startMs = startMs,
                        endMs = maxOf(timeMs, startMs + 40L),
                        velocity = vel,
                    )
                }
            }
        }

        val lastMs = sorted.maxOfOrNull { frameToMs(it.frameIndex) } ?: 0L
        for ((note, pair) in activeOnsets) {
            val (startMs, vel) = pair
            rawNotes += PlayedPianoNote(
                note = note,
                label = noteLabel(note),
                startMs = startMs,
                endMs = maxOf(lastMs, startMs + 150L),
                velocity = vel,
            )
        }

        if (rawNotes.isEmpty()) return PianoNoteTimeline.EMPTY

        val sortedRaw = rawNotes.sortedWith(compareBy<PlayedPianoNote> { it.startMs }.thenBy { it.note })
        val clusters = buildClustersWithRoles(sortedRaw)
        val taggedNotes = clusters.flatMap { it.notes }
            .sortedWith(compareBy<PlayedPianoNote> { it.startMs }.thenBy { it.note })
        val phrases = buildSequencePhrases(clusters)

        val rawMin = taggedNotes.minOf { it.note }
        val rawMax = taggedNotes.maxOf { it.note }
        // Align keyboard range to full C..B octaves, defaulting to C3 (48)..B4 (71) (2 octaves)
        val minOctaveStart = minOf(48, (rawMin / 12) * 12)
        val maxOctaveEnd = maxOf(71, ((rawMax / 12) + 1) * 12 - 1)

        return PianoNoteTimeline(
            notes = taggedNotes,
            clusters = clusters,
            minKeyboardNote = minOctaveStart.coerceIn(24, 96),
            maxKeyboardNote = maxOctaveEnd.coerceIn(minOctaveStart + 11, 107),
            phrases = phrases,
        )
    }

    private fun buildClustersWithRoles(sortedNotes: List<PlayedPianoNote>): List<PianoNoteCluster> {
        if (sortedNotes.isEmpty()) return emptyList()
        val result = ArrayList<PianoNoteCluster>()
        var currentBatch = ArrayList<PlayedPianoNote>()
        var batchAnchorStart = sortedNotes.first().startMs
        var prevStart = batchAnchorStart

        for (note in sortedNotes) {
            val withinStep = (note.startMs - prevStart) <= CHORD_WINDOW_MS
            val withinRolledSpan = (note.startMs - batchAnchorStart) <= ROLLED_CHORD_MAX_SPAN_MS
            if (currentBatch.isEmpty() || (withinStep && withinRolledSpan)) {
                if (currentBatch.isEmpty()) batchAnchorStart = note.startMs
                currentBatch += note
                prevStart = note.startMs
            } else {
                result += finalizeCluster(currentBatch)
                currentBatch = ArrayList()
                currentBatch += note
                batchAnchorStart = note.startMs
                prevStart = note.startMs
            }
        }
        if (currentBatch.isNotEmpty()) {
            result += finalizeCluster(currentBatch)
        }
        return result
    }

    private fun finalizeCluster(batch: List<PlayedPianoNote>): PianoNoteCluster {
        val byPitch = batch.sortedBy { it.note }
        val isMultiNote = byPitch.size >= 2
        val tagged = if (!isMultiNote) {
            byPitch.map { it.copy(role = PianoNoteRole.MELODY) }
        } else {
            // Multi-note simultaneous strike: chord voicing is Harmony;
            // if 4+ notes span > an octave and the top note stands cleanly above the voicing (>= 5 semitones), treat top note as Melody.
            val topIdx = byPitch.lastIndex
            val hasDistinctTopMelody = byPitch.size >= 4 &&
                (byPitch[topIdx].note - byPitch[0].note) >= 12 &&
                (byPitch[topIdx].note - byPitch[topIdx - 1].note) >= 5
            byPitch.mapIndexed { idx, n ->
                val role = if (hasDistinctTopMelody && idx == topIdx) PianoNoteRole.MELODY else PianoNoteRole.HARMONY
                n.copy(role = role)
            }
        }
        val startMs = tagged.minOf { it.startMs }
        val endMs = tagged.maxOf { it.endMs }
        val chordName = detectChordName(tagged.map { it.note })
        return PianoNoteCluster(
            startMs = startMs,
            endMs = endMs,
            notes = tagged,
            chordName = chordName,
        )
    }

    /**
     * Groups chronological [PianoNoteCluster]s into compact musical phrases for the Sequence tab:
     * each chord cluster collects any single-note melody hits played after it until the next chord arrives.
     */
    private fun buildSequencePhrases(clusters: List<PianoNoteCluster>): List<PianoSequencePhrase> {
        if (clusters.isEmpty()) return emptyList()
        val phrases = ArrayList<PianoSequencePhrase>()
        val hasAnyChord = clusters.any { it.isChord }

        if (!hasAnyChord) {
            // Pure single-note melody take: chunk into readable 4-note phrases (or split on >900ms rests)
            var buf = ArrayList<PlayedPianoNote>()
            for (c in clusters) {
                val n = c.notes.first()
                val gapTooBig = buf.isNotEmpty() && (n.startMs - buf.last().endMs) > 900L
                if (buf.size >= 4 || gapTooBig) {
                    phrases += PianoSequencePhrase(
                        startMs = buf.first().startMs,
                        endMs = buf.maxOf { it.endMs },
                        chordName = null,
                        harmonyNotes = emptyList(),
                        melodyNotes = buf.map { it.label },
                    )
                    buf = ArrayList()
                }
                buf += n
            }
            if (buf.isNotEmpty()) {
                phrases += PianoSequencePhrase(
                    startMs = buf.first().startMs,
                    endMs = buf.maxOf { it.endMs },
                    chordName = null,
                    harmonyNotes = emptyList(),
                    melodyNotes = buf.map { it.label },
                )
            }
            return phrases
        }

        var currentChordStart = 0L
        var currentChordEnd = 0L
        var currentChordName: String? = null
        var currentHarmony = ArrayList<String>()
        var currentMelody = ArrayList<String>()
        var hasOpenPhrase = false

        fun flush() {
            if (!hasOpenPhrase) return
            phrases += PianoSequencePhrase(
                startMs = currentChordStart,
                endMs = currentChordEnd,
                chordName = currentChordName,
                harmonyNotes = currentHarmony.distinct(),
                melodyNotes = currentMelody.toList(),
            )
            currentHarmony = ArrayList()
            currentMelody = ArrayList()
            currentChordName = null
            hasOpenPhrase = false
        }

        for (c in clusters) {
            if (c.isChord) {
                flush()
                hasOpenPhrase = true
                currentChordStart = c.startMs
                currentChordEnd = c.endMs
                currentChordName = c.chordName
                c.notes.forEach { n ->
                    if (n.role == PianoNoteRole.MELODY) currentMelody += n.label else currentHarmony += n.label
                }
            } else {
                if (!hasOpenPhrase) {
                    hasOpenPhrase = true
                    currentChordStart = c.startMs
                    currentChordEnd = c.endMs
                } else {
                    currentChordEnd = maxOf(currentChordEnd, c.endMs)
                }
                c.notes.forEach { n -> currentMelody += n.label }
            }
        }
        flush()
        return phrases
    }

    /**
     * Recognizes standard triads, 7ths, 9ths, 13ths, sus, dim, aug, and power chords
     * when 2 or more distinct pitch classes are played together.
     */
    fun detectChordName(midiNotes: List<Int>): String? {
        val sortedUnique = midiNotes.distinct().sorted()
        if (sortedUnique.size < 2) return null
        val bassPitchClass = sortedUnique.first() % 12
        val pitchClasses = sortedUnique.map { it % 12 }.distinct()
        if (pitchClasses.size < 2) {
            return "${PITCH_NAMES[bassPitchClass]} oct"
        }

        if (pitchClasses.size == 2) {
            val interval = (pitchClasses[1] - pitchClasses[0] + 12) % 12
            val invInterval = (pitchClasses[0] - pitchClasses[1] + 12) % 12
            return when {
                interval == 7 -> "${PITCH_NAMES[pitchClasses[0]]}5"
                invInterval == 7 -> "${PITCH_NAMES[pitchClasses[1]]}5"
                interval == 4 -> "${PITCH_NAMES[pitchClasses[0]]} maj (dyad)"
                interval == 3 -> "${PITCH_NAMES[pitchClasses[0]]} min (dyad)"
                else -> null
            }
        }

        data class Template(val suffix: String, val intervals: Set<Int>, val priority: Int)

        val templates = listOf(
            Template("maj", setOf(0, 4, 7), 10),
            Template("min", setOf(0, 3, 7), 10),
            Template("7", setOf(0, 4, 7, 10), 9),
            Template("maj7", setOf(0, 4, 7, 11), 9),
            Template("min7", setOf(0, 3, 7, 10), 9),
            Template("maj9", setOf(0, 2, 4, 7, 11), 9),
            Template("min9", setOf(0, 2, 3, 7, 10), 9),
            Template("9", setOf(0, 2, 4, 7, 10), 9),
            Template("13", setOf(0, 2, 4, 9, 10), 8),
            Template("13", setOf(0, 2, 4, 7, 9, 10), 8),
            Template("sus4", setOf(0, 5, 7), 8),
            Template("sus2", setOf(0, 2, 7), 8),
            Template("dim", setOf(0, 3, 6), 8),
            Template("aug", setOf(0, 4, 8), 8),
            Template("6", setOf(0, 4, 7, 9), 7),
            Template("m6", setOf(0, 3, 7, 9), 7),
            Template("add9", setOf(0, 2, 4, 7), 7),
            Template("m(add9)", setOf(0, 2, 3, 7), 7),
            Template("dim7", setOf(0, 3, 6, 9), 7),
            Template("m7b5", setOf(0, 3, 6, 10), 7),
        )

        var bestMatch: String? = null
        var bestScore = -1

        for (root in pitchClasses) {
            val relIntervals = pitchClasses.map { (it - root + 12) % 12 }.toSet()
            for (tpl in templates) {
                if (relIntervals == tpl.intervals) {
                    val isBassRoot = (root == bassPitchClass)
                    val score = tpl.priority * 10 + (if (isBassRoot) 5 else 0)
                    if (score > bestScore) {
                        bestScore = score
                        val rootName = PITCH_NAMES[root]
                        val slash = if (!isBassRoot) "/${PITCH_NAMES[bassPitchClass]}" else ""
                        bestMatch = "$rootName ${tpl.suffix}$slash"
                    }
                }
            }
        }
        return bestMatch
    }

    private fun tickToFrame(tick: Long, ppq: Int, microsPerQuarter: Int): Long {
        if (ppq == MidiTiming.PPQ && microsPerQuarter == MidiTiming.MICROS_PER_QUARTER) {
            return MidiTiming.tickToFrame(tick)
        }
        val micros = (tick.toDouble() * microsPerQuarter.toDouble()) / ppq.toDouble()
        return ((micros * AudioFormat.SAMPLE_RATE.toDouble()) / 1_000_000.0).toLong().coerceAtLeast(0L)
    }

    private fun decodeVlq(bytes: ByteArray, offset: Int, limit: Int): Pair<Long, Int> {
        var value = 0L
        var i = offset
        var count = 0
        while (i < limit && count < 4) {
            val b = bytes[i].toInt() and 0xFF
            value = (value shl 7) or (b and 0x7F).toLong()
            i++
            count++
            if ((b and 0x80) == 0) return value to count
        }
        return 0L to 0
    }
}
