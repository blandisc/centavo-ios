import Foundation

/// An id worked out from a text, the same on every device and launch (`Hasher` changes on each one).
public enum StableID {
    public static func uuid(of text: String) -> UUID {
        // FNV-1a, twice from different starts, and mixed so that texts alike give ids far apart.
        func half(_ start: UInt64) -> UInt64 {
            var hash = start
            for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
            hash = (hash ^ (hash >> 33)) &* 0xFF51_AFD7_ED55_8CCD
            return hash ^ (hash >> 33)
        }
        let bytes = [half(0xCBF2_9CE4_8422_2325), half(0x9E37_79B9_7F4A_7C15)].flatMap { value in (0..<8).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        return NSUUID(uuidBytes: bytes) as UUID
    }
}
