import Foundation

/// The slice of Qt's `QDataStream` wire format the WSJT-X protocol uses.
///
/// Big-endian throughout. Layouts are banked in
/// `docs/research/wsjtx/qt-datastream-format.md` (Qt 5.4 stream version, which
/// WSJT-X's schema 3 names). Pure: bytes in, values out, no socket.
struct QtDataStreamReader {
    /// The data ended before a field did.
    struct Underrun: Error, Equatable {}

    private let bytes: [UInt8]
    private(set) var position = 0

    init(_ data: Data) { bytes = [UInt8](data) }

    var remaining: Int { bytes.count - position }
    var atEnd: Bool { remaining == 0 }

    private mutating func take(_ n: Int) throws -> ArraySlice<UInt8> {
        guard n >= 0, n <= remaining else { throw Underrun() }
        defer { position += n }
        return bytes[position..<position + n]
    }

    private mutating func unsigned(_ n: Int) throws -> UInt64 {
        try take(n).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }

    mutating func uint8() throws -> UInt8 { UInt8(try unsigned(1)) }
    mutating func uint32() throws -> UInt32 { UInt32(try unsigned(4)) }
    mutating func uint64() throws -> UInt64 { try unsigned(8) }
    mutating func int32() throws -> Int32 { Int32(bitPattern: try uint32()) }
    mutating func int64() throws -> Int64 { Int64(bitPattern: try uint64()) }

    /// A `bool` is one byte; any non-zero byte is true.
    mutating func bool() throws -> Bool { try uint8() != 0 }

    /// A 64-bit IEEE double, which is what WSJT-X sends for its `float` fields.
    mutating func double() throws -> Double { Double(bitPattern: try uint64()) }

    /// A `QByteArray` read as UTF-8: quint32 length then bytes. A null array
    /// (length `0xFFFFFFFF`) reads as the empty string.
    mutating func utf8() throws -> String {
        let length = try uint32()
        if length == 0xFFFF_FFFF { return "" }
        guard Int(length) <= remaining else { throw Underrun() }
        return String(decoding: try take(Int(length)), as: UTF8.self)
    }

    /// A `QTime`: milliseconds since midnight as a quint32.
    mutating func timeMs() throws -> UInt32 { try uint32() }

    /// A `QDateTime` (Qt 5.2 and later): Julian day (qint64), milliseconds
    /// since midnight (quint32), a timespec byte, and for spec 2 an offset in
    /// seconds (qint32).
    ///
    /// WSJT-X sends UTC. Spec 0 (local) and 1 (UTC) are both read as UTC,
    /// because a local stamp from WSJT-X is its own clock set to UTC, and this
    /// app has no way to learn another zone. Spec 3 (a named time zone) is
    /// refused: the header says WSJT-X avoids it.
    mutating func dateTime() throws -> Date {
        let julianDay = try int64()
        let ms = try uint32()
        let spec = try uint8()
        var offsetSeconds: Int32 = 0
        switch spec {
        case 0, 1: break
        case 2: offsetSeconds = try int32()
        default: throw Underrun()
        }
        // A datagram is untrusted input: bound the day to years 1 through 9999
        // (Julian days 1721426...5373484) before any arithmetic, so no
        // subtraction, multiplication or Date conversion below can overflow or
        // trap. The offset is at most ±2^31 s, ms of day under 2^32.
        guard (1_721_426...5_373_484).contains(julianDay) else { throw Underrun() }
        let days = julianDay - 2_440_588     // Julian day 2440588 is 1970-01-01
        let seconds = Double(days) * 86_400 + Double(ms) / 1000 - Double(offsetSeconds)
        return Date(timeIntervalSince1970: seconds)
    }
}

struct QtDataStreamWriter {
    private(set) var data = Data()

    mutating func uint8(_ v: UInt8) { data.append(v) }
    mutating func uint32(_ v: UInt32) { for s in stride(from: 24, through: 0, by: -8) { data.append(UInt8((v >> UInt32(s)) & 0xFF)) } }
    mutating func uint64(_ v: UInt64) { for s in stride(from: 56, through: 0, by: -8) { data.append(UInt8((v >> UInt64(s)) & 0xFF)) } }
    mutating func int32(_ v: Int32) { uint32(UInt32(bitPattern: v)) }
    mutating func bool(_ v: Bool) { uint8(v ? 1 : 0) }
    mutating func double(_ v: Double) { uint64(v.bitPattern) }
    mutating func timeMs(_ v: UInt32) { uint32(v) }

    /// quint32 length then the UTF-8 bytes; the empty string is length 0.
    mutating func utf8(_ s: String) {
        let bytes = Array(s.utf8)
        uint32(UInt32(bytes.count))
        data.append(contentsOf: bytes)
    }
}
