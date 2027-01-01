import Foundation

/// MIDI variable-length quantity: 7 data bits per byte, bit 7 set on all but the terminal byte, big-endian.
public enum Vlq: Sendable {
    public static func encode(_ value: Int64) -> [UInt8] {
        precondition(value >= 0 && value <= 0x0FFF_FFFF, "VLQ out of range: \(value)")
        var v = UInt64(value)
        var reversed: [UInt8] = []
        reversed.reserveCapacity(4)
        reversed.append(UInt8(v & 0x7F))
        v >>= 7
        while v > 0 {
            reversed.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        return reversed.reversed()
    }

    public static func encode(_ value: Int64, into data: inout Data) {
        data.append(contentsOf: encode(value))
    }

    /// Decodes one VLQ starting at `offset`; returns `(value, bytesConsumed)`.
    public static func decode(_ bytes: [UInt8], offset: Int) -> (value: Int64, bytesRead: Int) {
        var value: Int64 = 0
        var i = offset
        while i < bytes.count {
            let b = bytes[i]
            value = (value << 7) | Int64(b & 0x7F)
            i += 1
            if (b & 0x80) == 0 {
                break
            }
        }
        return (value, i - offset)
    }

    public static func decode(_ data: Data, offset: Int) -> (value: Int64, bytesRead: Int) {
        decode([UInt8](data), offset: offset)
    }
}
