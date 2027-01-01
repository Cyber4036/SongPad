import Foundation

public enum PianoNoteRole: String, Sendable, Equatable, Hashable {
    case melody = "MELODY"
    case harmony = "HARMONY"
}

public struct PlayedPianoNote: Sendable, Equatable, Hashable {
    public let note: Int
    public let label: String
    public let startMs: Int64
    public let endMs: Int64
    public let velocity: Int
    public let role: PianoNoteRole

    public init(
        note: Int,
        label: String,
        startMs: Int64,
        endMs: Int64,
        velocity: Int,
        role: PianoNoteRole = .melody
    ) {
        self.note = note
        self.label = label
        self.startMs = startMs
        self.endMs = endMs
        self.velocity = velocity
        self.role = role
    }

    public var durationMs: Int64 { max(1, endMs - startMs) }
}

public struct PianoNoteCluster: Sendable, Equatable, Hashable {
    public let startMs: Int64
    public let endMs: Int64
    public let notes: [PlayedPianoNote]
    public let chordName: String?
    public let notesSummary: String
    public let displayTitle: String

    public init(
        startMs: Int64,
        endMs: Int64,
        notes: [PlayedPianoNote],
        chordName: String?
    ) {
        self.startMs = startMs
        self.endMs = endMs
        self.notes = notes
        self.chordName = chordName
        var seen = Set<String>()
        var distinctLabels: [String] = []
        for note in notes where seen.insert(note.label).inserted {
            distinctLabels.append(note.label)
        }
        let summary = distinctLabels.joined(separator: " · ")
        self.notesSummary = summary
        if let chordName {
            self.displayTitle = "\(chordName) · \(summary)"
        } else {
            self.displayTitle = summary
        }
    }

    public var isChord: Bool { chordName != nil || notes.count >= 2 }
}

public struct PianoSequencePhrase: Sendable, Equatable, Hashable {
    public let startMs: Int64
    public let endMs: Int64
    public let chordName: String?
    public let harmonyNotes: [String]
    public let melodyNotes: [String]

    public init(
        startMs: Int64,
        endMs: Int64,
        chordName: String?,
        harmonyNotes: [String],
        melodyNotes: [String]
    ) {
        self.startMs = startMs
        self.endMs = endMs
        self.chordName = chordName
        self.harmonyNotes = harmonyNotes
        self.melodyNotes = melodyNotes
    }

    public var melodySummary: String { melodyNotes.joined(separator: " · ") }
    public var harmonySummary: String { harmonyNotes.joined(separator: " ") }
}

public struct ActivePianoReadout: Sendable, Equatable, Hashable {
    public let chordLabel: String?
    public let melodyNotes: [String]
    public let harmonyNotes: [String]

    public init(chordLabel: String?, melodyNotes: [String], harmonyNotes: [String]) {
        self.chordLabel = chordLabel
        self.melodyNotes = melodyNotes
        self.harmonyNotes = harmonyNotes
    }

    public var hasActiveNotes: Bool { !melodyNotes.isEmpty || !harmonyNotes.isEmpty }
}

public struct PianoNoteTimeline: Sendable, Equatable, Hashable {
    public let notes: [PlayedPianoNote]
    public let clusters: [PianoNoteCluster]
    public let minKeyboardNote: Int
    public let maxKeyboardNote: Int
    public let phrases: [PianoSequencePhrase]

    public static let empty = PianoNoteTimeline(
        notes: [],
        clusters: [],
        minKeyboardNote: 48,
        maxKeyboardNote: 71,
        phrases: []
    )

    public init(
        notes: [PlayedPianoNote],
        clusters: [PianoNoteCluster],
        minKeyboardNote: Int,
        maxKeyboardNote: Int,
        phrases: [PianoSequencePhrase] = []
    ) {
        self.notes = notes
        self.clusters = clusters
        self.minKeyboardNote = minKeyboardNote
        self.maxKeyboardNote = maxKeyboardNote
        self.phrases = phrases
    }

    public var isEmpty: Bool { notes.isEmpty }
    public var isNotEmpty: Bool { !notes.isEmpty }

    public func activeNotesAt(positionMs: Int64, minVisualHoldMs: Int64 = 140) -> Set<Int> {
        guard !notes.isEmpty else { return [] }
        var result = Set<Int>()
        for n in notes {
            let visualEnd = max(n.endMs, n.startMs + minVisualHoldMs)
            if positionMs >= n.startMs && positionMs <= visualEnd {
                result.insert(n.note)
            }
        }
        return result
    }

    public func activeNoteRolesAt(positionMs: Int64, minVisualHoldMs: Int64 = 140) -> [Int: PianoNoteRole] {
        guard !notes.isEmpty else { return [:] }
        var result: [Int: PianoNoteRole] = [:]
        for n in notes {
            let visualEnd = max(n.endMs, n.startMs + minVisualHoldMs)
            if positionMs >= n.startMs && positionMs <= visualEnd {
                let existing = result[n.note]
                if existing == nil || n.role == .melody {
                    result[n.note] = n.role
                }
            }
        }
        return result
    }

    public func activeReadoutAt(positionMs: Int64, minVisualHoldMs: Int64 = 140) -> ActivePianoReadout {
        guard !notes.isEmpty else {
            return ActivePianoReadout(chordLabel: nil, melodyNotes: [], harmonyNotes: [])
        }
        var active: [PlayedPianoNote] = []
        for n in notes {
            let visualEnd = max(n.endMs, n.startMs + minVisualHoldMs)
            if positionMs >= n.startMs && positionMs <= visualEnd {
                active.append(n)
            }
        }

        let melody = distinctInOrder(
            active.filter { $0.role == .melody }.sorted { $0.note < $1.note }.map(\.label)
        )
        let harmony = distinctInOrder(
            active.filter { $0.role == .harmony }.sorted { $0.note < $1.note }.map(\.label)
        )

        let phraseIdx = activePhraseIndexAt(positionMs: positionMs)
        let phraseChord = (phraseIdx >= 0 && phraseIdx < phrases.count) ? phrases[phraseIdx].chordName : nil
        let liveChord: String?
        if active.count >= 3 {
            liveChord = PianoNoteAnalyzer.detectChordName(active.map(\.note))
                ?? PianoNoteAnalyzer.detectChordName(active.filter { $0.role == .harmony }.map(\.note))
                ?? phraseChord
        } else if active.count == 2 {
            liveChord = PianoNoteAnalyzer.detectChordName(active.map(\.note)) ?? phraseChord
        } else {
            liveChord = phraseChord
        }

        return ActivePianoReadout(chordLabel: liveChord, melodyNotes: melody, harmonyNotes: harmony)
    }

    public func activeClusterIndexAt(positionMs: Int64, minVisualHoldMs: Int64 = 180) -> Int {
        guard !clusters.isEmpty else { return -1 }
        for i in stride(from: clusters.count - 1, through: 0, by: -1) {
            let c = clusters[i]
            let visualEnd = max(c.endMs, c.startMs + minVisualHoldMs)
            if positionMs >= c.startMs && positionMs <= visualEnd {
                return i
            }
        }
        return clusters.lastIndex { $0.startMs <= positionMs && (positionMs - $0.startMs) <= 600 } ?? -1
    }

    public func activePhraseIndexAt(positionMs: Int64) -> Int {
        guard !phrases.isEmpty else { return -1 }
        for i in stride(from: phrases.count - 1, through: 0, by: -1) {
            let p = phrases[i]
            if positionMs >= p.startMs && positionMs <= p.endMs {
                return i
            }
        }
        if let latest = phrases.lastIndex(where: { $0.startMs <= positionMs }) {
            return latest
        }
        return 0
    }

    public func formatForSongNote(takeName: String) -> String {
        guard isNotEmpty else { return "" }
        let sourcePhrases: [PianoSequencePhrase]
        if !phrases.isEmpty {
            sourcePhrases = phrases
        } else {
            sourcePhrases = clusters.map { c in
                let distinctLabels = distinctInOrder(c.notes.map(\.label))
                return PianoSequencePhrase(
                    startMs: c.startMs,
                    endMs: c.endMs,
                    chordName: c.chordName,
                    harmonyNotes: c.isChord ? distinctLabels : [],
                    melodyNotes: c.isChord ? [] : distinctLabels
                )
            }
        }
        let body = sourcePhrases.prefix(16).map { p -> String in
            if let chordName = p.chordName, !p.melodyNotes.isEmpty {
                return "\(chordName) (\(p.melodySummary))"
            } else if let chordName = p.chordName, !p.harmonyNotes.isEmpty {
                return "\(chordName) (\(p.harmonySummary))"
            } else if let chordName = p.chordName {
                return chordName
            } else if !p.melodyNotes.isEmpty {
                return p.melodySummary
            } else {
                return p.harmonySummary
            }
        }.joined(separator: " → ")
        return "\(takeName): \(body)"
    }
}

private func distinctInOrder(_ items: [String]) -> [String] {
    var seen = Set<String>()
    var out: [String] = []
    out.reserveCapacity(items.count)
    for item in items where seen.insert(item).inserted {
        out.append(item)
    }
    return out
}

public enum PianoNoteAnalyzer: Sendable {
    public static let chordWindowMs: Int64 = 65
    private static let rolledChordMaxSpanMs: Int64 = 180
    private static let pitchNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    public static func noteLabel(_ midiNote: Int) -> String {
        let clamped = min(max(midiNote, 0), 127)
        let pitch = pitchNames[clamped % 12]
        let octave = (clamped / 12) - 1
        return "\(pitch)\(octave)"
    }

    public static func noteName(_ midiNote: Int) -> String {
        noteLabel(midiNote)
    }

    public static func pitchClassName(_ midiNote: Int) -> String {
        pitchNames[min(max(midiNote, 0), 127) % 12]
    }

    public static func frameToMs(_ frameIndex: Int64) -> Int64 {
        (max(0, frameIndex) * 1_000) / Int64(AudioFormat.sampleRate)
    }

    public static func loadFromFiles(midiURL: URL?, eventsLogURL: URL?) -> PianoNoteTimeline {
        let events: [MidiEvent]
        if let midiURL,
           let attrs = try? FileManager.default.attributesOfItem(atPath: midiURL.path),
           let size = attrs[.size] as? NSNumber,
           size.int64Value > 14,
           let data = try? Data(contentsOf: midiURL) {
            events = readSmfBytes(data)
        } else if let eventsLogURL,
                  let attrs = try? FileManager.default.attributesOfItem(atPath: eventsLogURL.path),
                  let size = attrs[.size] as? NSNumber,
                  size.int64Value >= 12,
                  let data = try? Data(contentsOf: eventsLogURL) {
            events = readEventsLogBytes(data)
        } else {
            events = []
        }
        return analyzeEvents(events)
    }

    public static func readSmfBytes(_ data: Data) -> [MidiEvent] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { return [] }
        guard bytes[0] == 0x4D, bytes[1] == 0x54, bytes[2] == 0x68, bytes[3] == 0x64 else {
            return []
        }
        let headerLen = Int(readInt32BE(bytes, offset: 4))
        let division = Int(readUInt16BE(bytes, offset: 12))
        let ppq = division > 0 ? division : MidiTiming.ppq

        var pos = 8 + headerLen
        var microsPerQuarter = MidiTiming.microsPerQuarter
        var events: [MidiEvent] = []

        while pos + 8 <= bytes.count {
            let isMTrk = bytes[pos] == 0x4D && bytes[pos + 1] == 0x54 && bytes[pos + 2] == 0x72 && bytes[pos + 3] == 0x6B
            let chunkLen = Int(readInt32BE(bytes, offset: pos + 4))
            let trackEnd = min(pos + 8 + max(0, chunkLen), bytes.count)
            if !isMTrk || chunkLen < 0 {
                pos = max(pos + 8, trackEnd)
                continue
            }

            var i = pos + 8
            var currentTick: Int64 = 0
            var runningStatus = 0

            while i < trackEnd {
                let (delta, vlqBytes) = decodeVlq(bytes, offset: i, limit: trackEnd)
                guard vlqBytes > 0 else { break }
                i += vlqBytes
                currentTick += delta
                guard i < trackEnd else { break }

                let b0 = Int(bytes[i])
                let status: Int
                if (b0 & 0x80) != 0 {
                    status = b0
                    i += 1
                    if status < 0xF0 { runningStatus = status }
                } else {
                    status = runningStatus
                }

                if status == 0xFF {
                    guard i < trackEnd else { break }
                    let metaType = Int(bytes[i])
                    i += 1
                    let (len, lenBytes) = decodeVlq(bytes, offset: i, limit: trackEnd)
                    guard lenBytes > 0 else { break }
                    i += lenBytes
                    let mLen = max(0, Int(len))
                    if metaType == 0x51 && mLen == 3 && i + 3 <= trackEnd {
                        microsPerQuarter = (Int(bytes[i]) << 16) | (Int(bytes[i + 1]) << 8) | Int(bytes[i + 2])
                    }
                    i += mLen
                } else if status == 0xF0 || status == 0xF7 {
                    let (len, lenBytes) = decodeVlq(bytes, offset: i, limit: trackEnd)
                    guard lenBytes > 0 else { break }
                    i += lenBytes + max(0, Int(len))
                } else if (status & 0xF0) == 0x90 {
                    guard i + 2 <= trackEnd else { break }
                    let note = Int(bytes[i] & 0x7F)
                    let vel = Int(bytes[i + 1] & 0x7F)
                    i += 2
                    let frame = tickToFrame(currentTick, ppq: ppq, microsPerQuarter: microsPerQuarter)
                    events.append(MidiEvent(frameIndex: frame, note: note, velocity: vel, isNoteOn: vel > 0))
                } else if (status & 0xF0) == 0x80 {
                    guard i + 2 <= trackEnd else { break }
                    let note = Int(bytes[i] & 0x7F)
                    i += 2
                    let frame = tickToFrame(currentTick, ppq: ppq, microsPerQuarter: microsPerQuarter)
                    events.append(MidiEvent(frameIndex: frame, note: note, velocity: 0, isNoteOn: false))
                } else if [0xA0, 0xB0, 0xE0].contains(status & 0xF0) {
                    i += 2
                } else if [0xC0, 0xD0].contains(status & 0xF0) {
                    i += 1
                } else {
                    break
                }
            }
            pos = trackEnd
        }
        return events
    }

    public static func readEventsLogBytes(_ data: Data) -> [MidiEvent] {
        let recordBytes = 12
        let bytes = [UInt8](data)
        let n = bytes.count / recordBytes
        guard n > 0 else { return [] }
        var events: [MidiEvent] = []
        events.reserveCapacity(n)
        for idx in 0..<n {
            let off = idx * recordBytes
            let frame = readInt64BE(bytes, offset: off)
            let note = Int(bytes[off + 8])
            let vel = Int(bytes[off + 9])
            let on = bytes[off + 10] != 0
            if frame >= 0 && (0...127).contains(note) && (0...127).contains(vel) {
                events.append(MidiEvent(frameIndex: frame, note: note, velocity: vel, isNoteOn: on && vel > 0))
            }
        }
        return events
    }

    public static func analyzeEvents(_ events: [MidiEvent]) -> PianoNoteTimeline {
        guard !events.isEmpty else { return .empty }
        let sorted = events.sorted { lhs, rhs in
            if lhs.frameIndex != rhs.frameIndex { return lhs.frameIndex < rhs.frameIndex }
            return (!lhs.isNoteOn && rhs.isNoteOn)
        }

        var activeOnsets: [Int: (startMs: Int64, velocity: Int)] = [:]
        var rawNotes: [PlayedPianoNote] = []

        for e in sorted {
            let timeMs = frameToMs(e.frameIndex)
            if e.isNoteOn && e.velocity > 0 {
                if let prev = activeOnsets.removeValue(forKey: e.note) {
                    rawNotes.append(PlayedPianoNote(
                        note: e.note,
                        label: noteLabel(e.note),
                        startMs: prev.startMs,
                        endMs: max(timeMs, prev.startMs + 40),
                        velocity: prev.velocity
                    ))
                }
                activeOnsets[e.note] = (timeMs, e.velocity)
            } else {
                if let prev = activeOnsets.removeValue(forKey: e.note) {
                    rawNotes.append(PlayedPianoNote(
                        note: e.note,
                        label: noteLabel(e.note),
                        startMs: prev.startMs,
                        endMs: max(timeMs, prev.startMs + 40),
                        velocity: prev.velocity
                    ))
                }
            }
        }

        let lastMs = sorted.map { frameToMs($0.frameIndex) }.max() ?? 0
        for (note, pair) in activeOnsets {
            rawNotes.append(PlayedPianoNote(
                note: note,
                label: noteLabel(note),
                startMs: pair.startMs,
                endMs: max(lastMs, pair.startMs + 150),
                velocity: pair.velocity
            ))
        }

        guard !rawNotes.isEmpty else { return .empty }

        let sortedRaw = rawNotes.sorted { lhs, rhs in
            if lhs.startMs != rhs.startMs { return lhs.startMs < rhs.startMs }
            return lhs.note < rhs.note
        }
        let clusters = buildClustersWithRoles(sortedRaw)
        let taggedNotes = clusters.flatMap(\.notes).sorted { lhs, rhs in
            if lhs.startMs != rhs.startMs { return lhs.startMs < rhs.startMs }
            return lhs.note < rhs.note
        }
        let phrases = buildSequencePhrases(clusters)

        let rawMin = taggedNotes.map(\.note).min() ?? 48
        let rawMax = taggedNotes.map(\.note).max() ?? 71
        let minOctaveStart = min(48, (rawMin / 12) * 12)
        let maxOctaveEnd = max(71, ((rawMax / 12) + 1) * 12 - 1)
        let clampedMin = min(max(minOctaveStart, 24), 96)
        let clampedMax = min(max(maxOctaveEnd, clampedMin + 11), 107)

        return PianoNoteTimeline(
            notes: taggedNotes,
            clusters: clusters,
            minKeyboardNote: clampedMin,
            maxKeyboardNote: clampedMax,
            phrases: phrases
        )
    }

    private static func buildClustersWithRoles(_ sortedNotes: [PlayedPianoNote]) -> [PianoNoteCluster] {
        guard !sortedNotes.isEmpty else { return [] }
        var result: [PianoNoteCluster] = []
        var currentBatch: [PlayedPianoNote] = []
        var batchAnchorStart = sortedNotes[0].startMs
        var prevStart = batchAnchorStart

        for note in sortedNotes {
            let withinStep = (note.startMs - prevStart) <= chordWindowMs
            let withinRolledSpan = (note.startMs - batchAnchorStart) <= rolledChordMaxSpanMs
            if currentBatch.isEmpty || (withinStep && withinRolledSpan) {
                if currentBatch.isEmpty { batchAnchorStart = note.startMs }
                currentBatch.append(note)
                prevStart = note.startMs
            } else {
                result.append(finalizeCluster(currentBatch))
                currentBatch = [note]
                batchAnchorStart = note.startMs
                prevStart = note.startMs
            }
        }
        if !currentBatch.isEmpty {
            result.append(finalizeCluster(currentBatch))
        }
        return result
    }

    private static func finalizeCluster(_ batch: [PlayedPianoNote]) -> PianoNoteCluster {
        let byPitch = batch.sorted { $0.note < $1.note }
        let tagged: [PlayedPianoNote]
        if byPitch.count < 2 {
            tagged = byPitch.map {
                PlayedPianoNote(note: $0.note, label: $0.label, startMs: $0.startMs, endMs: $0.endMs, velocity: $0.velocity, role: .melody)
            }
        } else {
            let topIdx = byPitch.count - 1
            let hasDistinctTopMelody = byPitch.count >= 4 &&
                (byPitch[topIdx].note - byPitch[0].note) >= 12 &&
                (byPitch[topIdx].note - byPitch[topIdx - 1].note) >= 5
            tagged = byPitch.enumerated().map { idx, n in
                let role: PianoNoteRole = (hasDistinctTopMelody && idx == topIdx) ? .melody : .harmony
                return PlayedPianoNote(note: n.note, label: n.label, startMs: n.startMs, endMs: n.endMs, velocity: n.velocity, role: role)
            }
        }
        let startMs = tagged.map(\.startMs).min() ?? 0
        let endMs = tagged.map(\.endMs).max() ?? 0
        let chordName = detectChordName(tagged.map(\.note))
        return PianoNoteCluster(startMs: startMs, endMs: endMs, notes: tagged, chordName: chordName)
    }

    private static func buildSequencePhrases(_ clusters: [PianoNoteCluster]) -> [PianoSequencePhrase] {
        guard !clusters.isEmpty else { return [] }
        var phrases: [PianoSequencePhrase] = []
        let hasAnyChord = clusters.contains(where: \.isChord)

        if !hasAnyChord {
            var buf: [PlayedPianoNote] = []
            for c in clusters {
                guard let n = c.notes.first else { continue }
                let gapTooBig = !buf.isEmpty && (n.startMs - buf[buf.count - 1].endMs) > 900
                if buf.count >= 4 || gapTooBig {
                    phrases.append(PianoSequencePhrase(
                        startMs: buf[0].startMs,
                        endMs: buf.map(\.endMs).max() ?? buf[0].endMs,
                        chordName: nil,
                        harmonyNotes: [],
                        melodyNotes: buf.map(\.label)
                    ))
                    buf = []
                }
                buf.append(n)
            }
            if !buf.isEmpty {
                phrases.append(PianoSequencePhrase(
                    startMs: buf[0].startMs,
                    endMs: buf.map(\.endMs).max() ?? buf[0].endMs,
                    chordName: nil,
                    harmonyNotes: [],
                    melodyNotes: buf.map(\.label)
                ))
            }
            return phrases
        }

        var currentChordStart: Int64 = 0
        var currentChordEnd: Int64 = 0
        var currentChordName: String?
        var currentHarmony: [String] = []
        var currentMelody: [String] = []
        var hasOpenPhrase = false

        func flush() {
            guard hasOpenPhrase else { return }
            phrases.append(PianoSequencePhrase(
                startMs: currentChordStart,
                endMs: currentChordEnd,
                chordName: currentChordName,
                harmonyNotes: distinctInOrder(currentHarmony),
                melodyNotes: currentMelody
            ))
            currentHarmony.removeAll()
            currentMelody.removeAll()
            currentChordName = nil
            hasOpenPhrase = false
        }

        for c in clusters {
            if c.isChord {
                flush()
                hasOpenPhrase = true
                currentChordStart = c.startMs
                currentChordEnd = c.endMs
                currentChordName = c.chordName
                for n in c.notes {
                    if n.role == .melody {
                        currentMelody.append(n.label)
                    } else {
                        currentHarmony.append(n.label)
                    }
                }
            } else {
                if !hasOpenPhrase {
                    hasOpenPhrase = true
                    currentChordStart = c.startMs
                    currentChordEnd = c.endMs
                } else {
                    currentChordEnd = max(currentChordEnd, c.endMs)
                }
                for n in c.notes {
                    currentMelody.append(n.label)
                }
            }
        }
        flush()
        return phrases
    }

    public static func detectChordName(_ midiNotes: [Int]) -> String? {
        let sortedUnique = Array(Set(midiNotes)).sorted()
        guard sortedUnique.count >= 2 else { return nil }
        let bassPitchClass = ((sortedUnique[0] % 12) + 12) % 12
        var pitchClasses: [Int] = []
        var seenPc = Set<Int>()
        for n in sortedUnique {
            let pc = ((n % 12) + 12) % 12
            if seenPc.insert(pc).inserted {
                pitchClasses.append(pc)
            }
        }
        if pitchClasses.count < 2 {
            return "\(pitchNames[bassPitchClass]) oct"
        }

        if pitchClasses.count == 2 {
            let interval = (pitchClasses[1] - pitchClasses[0] + 12) % 12
            let invInterval = (pitchClasses[0] - pitchClasses[1] + 12) % 12
            if interval == 7 { return "\(pitchNames[pitchClasses[0]])5" }
            if invInterval == 7 { return "\(pitchNames[pitchClasses[1]])5" }
            if interval == 4 { return "\(pitchNames[pitchClasses[0]]) maj (dyad)" }
            if interval == 3 { return "\(pitchNames[pitchClasses[0]]) min (dyad)" }
            return nil
        }

        let templates: [(suffix: String, intervals: Set<Int>, priority: Int)] = [
            ("maj", [0, 4, 7], 10),
            ("min", [0, 3, 7], 10),
            ("7", [0, 4, 7, 10], 9),
            ("maj7", [0, 4, 7, 11], 9),
            ("min7", [0, 3, 7, 10], 9),
            ("maj9", [0, 2, 4, 7, 11], 9),
            ("min9", [0, 2, 3, 7, 10], 9),
            ("9", [0, 2, 4, 7, 10], 9),
            ("13", [0, 2, 4, 9, 10], 8),
            ("13", [0, 2, 4, 7, 9, 10], 8),
            ("sus4", [0, 5, 7], 8),
            ("sus2", [0, 2, 7], 8),
            ("dim", [0, 3, 6], 8),
            ("aug", [0, 4, 8], 8),
            ("6", [0, 4, 7, 9], 7),
            ("m6", [0, 3, 7, 9], 7),
            ("add9", [0, 2, 4, 7], 7),
            ("m(add9)", [0, 2, 3, 7], 7),
            ("dim7", [0, 3, 6, 9], 7),
            ("m7b5", [0, 3, 6, 10], 7),
        ]

        var bestMatch: String?
        var bestScore = -1

        for root in pitchClasses {
            let relIntervals = Set(pitchClasses.map { ($0 - root + 12) % 12 })
            for tpl in templates where relIntervals == tpl.intervals {
                let isBassRoot = (root == bassPitchClass)
                let score = tpl.priority * 10 + (isBassRoot ? 5 : 0)
                if score > bestScore {
                    bestScore = score
                    let rootName = pitchNames[root]
                    let slash = isBassRoot ? "" : "/\(pitchNames[bassPitchClass])"
                    bestMatch = "\(rootName) \(tpl.suffix)\(slash)"
                }
            }
        }
        return bestMatch
    }

    private static func tickToFrame(_ tick: Int64, ppq: Int, microsPerQuarter: Int) -> Int64 {
        if ppq == MidiTiming.ppq && microsPerQuarter == MidiTiming.microsPerQuarter {
            return MidiTiming.tickToFrame(tick)
        }
        let micros = (Double(tick) * Double(microsPerQuarter)) / Double(ppq)
        return max(0, Int64((micros * Double(AudioFormat.sampleRate)) / 1_000_000.0))
    }

    private static func decodeVlq(_ bytes: [UInt8], offset: Int, limit: Int) -> (Int64, Int) {
        var value: Int64 = 0
        var i = offset
        var count = 0
        while i < limit && count < 4 {
            let b = Int(bytes[i])
            value = (value << 7) | Int64(b & 0x7F)
            i += 1
            count += 1
            if (b & 0x80) == 0 { return (value, count) }
        }
        return (0, 0)
    }

    private static func readUInt16BE(_ bytes: [UInt8], offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private static func readInt32BE(_ bytes: [UInt8], offset: Int) -> Int32 {
        let raw = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        return Int32(bitPattern: raw)
    }

    private static func readInt64BE(_ bytes: [UInt8], offset: Int) -> Int64 {
        var raw: UInt64 = 0
        for idx in 0..<8 {
            raw = (raw << 8) | UInt64(bytes[offset + idx])
        }
        return Int64(bitPattern: raw)
    }
}
