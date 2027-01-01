import Foundation
import SongPadModel

/// Hand-written SMF Type 0 serializer: 480 PPQ, 120 BPM (500,000 µs/quarter), 1 tick = 50 frames.
public enum SmfWriter: Sendable {
    private static let mthd: [UInt8] = [0x4D, 0x54, 0x68, 0x64]
    private static let mtrk: [UInt8] = [0x4D, 0x54, 0x72, 0x6B]

    /// Serializes `events` sorted by `(frameIndex ASC, note-off before note-on)`.
    public static func write(
        _ events: [MidiEvent],
        ppq: Int = MidiTiming.ppq,
        microsPerQuarter: Int = MidiTiming.microsPerQuarter
    ) -> Data {
        let sorted = events.sorted { lhs, rhs in
            if lhs.frameIndex != rhs.frameIndex {
                return lhs.frameIndex < rhs.frameIndex
            }
            return !lhs.isNoteOn && rhs.isNoteOn
        }

        var track = Data()
        // Tempo meta event at delta 0.
        track.append(contentsOf: [
            0x00, 0xFF, 0x51, 0x03,
            UInt8((microsPerQuarter >> 16) & 0xFF),
            UInt8((microsPerQuarter >> 8) & 0xFF),
            UInt8(microsPerQuarter & 0xFF),
        ])

        var lastTick: Int64 = 0
        for e in sorted {
            let tick = MidiTiming.frameToTick(max(0, e.frameIndex))
            let delta = min(max(tick - lastTick, 0), 0x0FFF_FFFF)
            Vlq.encode(delta, into: &track)
            lastTick = max(lastTick, tick)
            let noteByte = UInt8(min(max(e.note, 0), 127))
            if e.isNoteOn {
                let velByte = UInt8(min(max(e.velocity, 1), 127))
                track.append(contentsOf: [0x90, noteByte, velByte])
            } else {
                track.append(contentsOf: [0x80, noteByte, 0x00])
            }
        }
        // End of track
        track.append(contentsOf: [0x00, 0xFF, 0x2F, 0x00])

        var out = Data(capacity: 14 + 8 + track.count)
        out.append(contentsOf: mthd)
        appendInt32BE(6, to: &out)
        appendInt16BE(0, to: &out)
        appendInt16BE(1, to: &out)
        appendInt16BE(Int16(ppq), to: &out)
        out.append(contentsOf: mtrk)
        appendInt32BE(Int32(track.count), to: &out)
        out.append(track)
        return out
    }

    private static func appendInt16BE(_ value: Int16, to data: inout Data) {
        let raw = UInt16(bitPattern: value)
        data.append(UInt8((raw >> 8) & 0xFF))
        data.append(UInt8(raw & 0xFF))
    }

    private static func appendInt32BE(_ value: Int32, to data: inout Data) {
        let raw = UInt32(bitPattern: value)
        data.append(UInt8((raw >> 24) & 0xFF))
        data.append(UInt8((raw >> 16) & 0xFF))
        data.append(UInt8((raw >> 8) & 0xFF))
        data.append(UInt8(raw & 0xFF))
    }
}
