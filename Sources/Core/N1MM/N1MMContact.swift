import Foundation

/// A contact as N1MM stations send it to each other: 43 fields in a fixed
/// order. Kept as the text that arrived, so that a contact edited here goes
/// back with everything this app does not use unchanged.
struct N1MMContact: Equatable, Sendable {
    enum Field: Int, CaseIterable, Sendable {
        case timestamp, call, freq, txFreq, mode, contest, sent, received, countryPrefix, stationPrefix
        case qth, name, comment, number, section, precedence, check, zone, sentNumber, points
        case isMultiplier1, isMultiplier2, power, band, wpxPrefix, exchange1, radio, operatorCall, grid, contestNumber
        case isMultiplier3, miscText, continent, contactType, run, roverLocation, radioInterfaced, networkedNumber
        case station, isOriginal, isRunContact, id, isClaimed
    }

    private(set) var values: [String]

    init() { values = Array(repeating: "", count: Field.allCases.count) }

    init?(fields: some Collection<String>) {
        guard fields.count >= Field.allCases.count else { return nil }
        values = Array(fields.prefix(Field.allCases.count))
    }

    subscript(_ field: Field) -> String {
        get { values[field.rawValue] }
        set { values[field.rawValue] = newValue }
    }

    /// N1MM's id for the contact, which is this app's id for its row.
    var id: UUID? {
        get { N1MMContact.uuid(self[.id]) }
        set { self[.id] = newValue.map(N1MMContactBroadcast.id) ?? "" }
    }

    var time: Date? { N1MMTime.date(self[.timestamp]) }

    static func uuid(_ text: String) -> UUID? {
        let hex = Array(text.filter(\.isHexDigit))
        guard hex.count == 32 else { return nil }
        return UUID(uuidString: [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(hex[$0]) }
            .joined(separator: "-"))
    }
}

/// N1MM's times on the wire: `2026-12-31 04:06:25`, UTC.
enum N1MMTime {
    /// What N1MM sends where there is no earlier time to name.
    static let none = "1900-01-01 00:00:00"

    static func text(_ date: Date) -> String { N1MMContactBroadcast.timestamp(date) }

    static func date(_ text: String) -> Date? {
        guard let parts = text.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)/) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(
            year: Int(parts.1), month: Int(parts.2), day: Int(parts.3),
            hour: Int(parts.4), minute: Int(parts.5), second: Int(parts.6)))
    }
}

/// What N1MM compares two copies of a stretch of log by: a CRC-32, written as
/// a signed number, of the contacts as its database holds them. The recipe
/// reproduces all four values recorded (`docs/research/n1mm-station-network.md`).
enum N1MMChecksum {
    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    /// Worked out at each station for itself, so left out.
    private static let own: Set<N1MMContact.Field> = [
        .countryPrefix, .points, .isMultiplier1, .isMultiplier2, .isMultiplier3, .wpxPrefix, .continent,
        .isOriginal, .contestNumber,
    ]
    /// Stored as a space when empty.
    private static let padded: Set<N1MMContact.Field> = [.grid, .miscText, .contactType, .roverLocation]

    static func text(of contacts: [N1MMContact]) -> String {
        let ordered = contacts.sorted { ($0[.timestamp], $0[.call]) < ($1[.timestamp], $1[.call]) }
        return text(of: ordered.flatMap { contact in
            N1MMContact.Field.allCases.filter { !own.contains($0) }.map { field in
                let value = contact[field]
                switch field {
                case .freq, .txFreq, .band: return Double(value).map(plain) ?? value
                case _ where padded.contains(field) && value.isEmpty: return " "
                default: return value
                }
            }.joined().utf8
        })
    }

    /// 14030.00 as 14030, 7034.12 as itself.
    private static func plain(_ number: Double) -> String {
        let text = String(number)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    static func text(of bytes: some Sequence<UInt8>) -> String {
        var crc = UInt32.max
        for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return String(Int32(bitPattern: ~crc))
    }
}
