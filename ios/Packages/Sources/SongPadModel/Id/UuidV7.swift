import Foundation

/// Deterministic SplitMix64 PRNG for seeded `UuidV7` unit testing.
private struct SeededRandomGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        Int(nextUInt64() % UInt64(upperBound))
    }
}

/// RFC 9562 UUID version 7: 48-bit Unix epoch milliseconds, 4-bit version, 12 bits of
/// sub-millisecond monotonic counter, 2-bit variant, 62 random bits.
public final class UuidV7: IdGenerator, @unchecked Sendable {
    public static let shared = UuidV7()

    private let lock = NSLock()
    private let clock: @Sendable () -> Int64
    private var seededRng: SeededRandomGenerator?
    private var systemRng = SystemRandomNumberGenerator()
    private var lastMillis: Int64 = -1
    private var counter: Int = 0

    public init(
        clock: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000.0) },
        seed: UInt64? = nil
    ) {
        self.clock = clock
        self.seededRng = seed.map { SeededRandomGenerator(seed: $0) }
    }

    public func newId() -> String {
        next()
    }

    public func next() -> String {
        lock.lock()
        defer { lock.unlock() }

        var now = clock()
        if now <= lastMillis {
            now = lastMillis
            counter += 1
            if counter > 0xFFF {
                now = lastMillis + 1
                counter = 0
            }
        } else {
            counter = nextRandomInt(upperBound: 0x800)
        }
        lastMillis = now

        let hi = (UInt64(bitPattern: now) << 16) | (0x7 << 12) | UInt64(counter)
        let lo = (nextRandomUInt64() & 0x3FFF_FFFF_FFFF_FFFF) | (0x2 << 62)
        return Self.format(hi: hi, lo: lo)
    }

    private func nextRandomUInt64() -> UInt64 {
        if seededRng != nil {
            return seededRng!.nextUInt64()
        }
        return systemRng.next()
    }

    private func nextRandomInt(upperBound: Int) -> Int {
        if seededRng != nil {
            return seededRng!.nextInt(upperBound: upperBound)
        }
        return Int.random(in: 0..<upperBound, using: &systemRng)
    }

    private static let hexDigits: [Character] = Array("0123456789abcdef")

    public static func format(hi: UInt64, lo: UInt64) -> String {
        var result = String()
        result.reserveCapacity(36)
        appendHex(&result, value: hi >> 32, digits: 8)
        result.append("-")
        appendHex(&result, value: (hi >> 16) & 0xFFFF, digits: 4)
        result.append("-")
        appendHex(&result, value: hi & 0xFFFF, digits: 4)
        result.append("-")
        appendHex(&result, value: (lo >> 48) & 0xFFFF, digits: 4)
        result.append("-")
        appendHex(&result, value: lo & 0xFFFF_FFFF_FFFF, digits: 12)
        return result
    }

    private static func appendHex(_ out: inout String, value: UInt64, digits: Int) {
        for i in stride(from: digits - 1, through: 0, by: -1) {
            let nibble = Int((value >> (i * 4)) & 0xF)
            out.append(hexDigits[nibble])
        }
    }

    /// Extracts the embedded epoch-millisecond timestamp.
    public static func timestampOf(_ id: String) -> Int64 {
        guard id.count >= 13 else { return 0 }
        let idx8 = id.index(id.startIndex, offsetBy: 8)
        let idx9 = id.index(id.startIndex, offsetBy: 9)
        let idx13 = id.index(id.startIndex, offsetBy: 13)
        let hiPart = UInt64(id[..<idx8], radix: 16) ?? 0
        let midPart = UInt64(id[idx9..<idx13], radix: 16) ?? 0
        return Int64((hiPart << 16) | midPart)
    }

    /// Validates RFC 9562 lowercase UUIDv7 (`^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`).
    public static func isValid(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        guard bytes.count == 36 else { return false }
        for (index, byte) in bytes.enumerated() {
            switch index {
            case 8, 13, 18, 23:
                if byte != 0x2D { return false } // '-'
            case 14:
                if byte != 0x37 { return false } // '7'
            case 19:
                if byte != 0x38 && byte != 0x39 && byte != 0x61 && byte != 0x62 { return false } // '8','9','a','b'
            default:
                let isDigit = (byte >= 0x30 && byte <= 0x39)
                let isLowerHex = (byte >= 0x61 && byte <= 0x66)
                if !isDigit && !isLowerHex { return false }
            }
        }
        return true
    }
}
