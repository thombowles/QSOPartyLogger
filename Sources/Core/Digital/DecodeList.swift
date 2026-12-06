import Foundation

// The list of stations WSJT-X has decoded calling CQ, which the decode panel
// shows. A pure model: no UI, no socket. The messages come from the radio, so
// anything can be in them; nothing here may trap.

struct DecodeEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let decode: WSJTXDecode
    let call: String
    let grid: String?
    var status: SpotStatus
}

struct DecodeList: Equatable, Sendable {
    static let maxEntries = 60

    /// Newest period first; within a period, arrival order.
    private(set) var entries: [DecodeEntry] = []
    private(set) var selectedID: UUID?

    var selected: DecodeEntry? {
        guard let selectedID else { return nil }
        return entries.first { $0.id == selectedID }
    }

    private static let dayMs: Int64 = 86_400_000

    /// "CQ K1ABC FN42" → ("K1ABC", "FN42"). nil unless the message is a CQ or QRZ.
    /// The call is the first token holding a letter and a digit (so "DX", "POTA"
    /// and "290" are skipped); the grid is the last later token shaped like one,
    /// and never "RR73". Both come back upper-cased.
    static func caller(in message: String) -> (call: String, grid: String?)? {
        let tokens = message.uppercased()
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(16)
            .map { token in String(token.filter { $0 != "<" && $0 != ">" }) }
        guard let first = tokens.first, first == "CQ" || first == "QRZ" else { return nil }
        let rest = tokens.dropFirst()
        guard let callIndex = rest.firstIndex(where: isCall) else { return nil }
        let grid = rest[rest.index(after: callIndex)...].last(where: isGrid)
        return (rest[callIndex], grid)
    }

    private static func isCall(_ token: String) -> Bool {
        guard token.count <= 13 else { return false }
        var letter = false, digit = false
        for scalar in token.unicodeScalars {
            switch scalar.value {
            case 0x41...0x5A: letter = true
            case 0x30...0x39: digit = true
            case 0x2F: break
            default: return false
            }
        }
        return letter && digit
    }

    private static func isGrid(_ token: String) -> Bool {
        let u = Array(token.unicodeScalars.map(\.value))
        guard u.count == 4, token != "RR73" else { return false }
        return (0x41...0x52).contains(u[0]) && (0x41...0x52).contains(u[1])
            && (0x30...0x39).contains(u[2]) && (0x30...0x39).contains(u[3])
    }

    /// Adds a CQ/QRZ decode; anything else is ignored. A call already listed is
    /// replaced by its newer decode.
    mutating func add(_ decode: WSJTXDecode, status: SpotStatus) {
        guard let who = Self.caller(in: decode.message) else { return }
        var inheritsSelection = false
        if let old = entries.firstIndex(where: { $0.call == who.call }) {
            inheritsSelection = entries[old].id == selectedID
            entries.remove(at: old)
        }
        let entry = DecodeEntry(id: UUID(), decode: decode, call: who.call,
                                grid: who.grid, status: status)
        entries.insert(entry, at: insertionIndex(for: decode.timeMs))
        if inheritsSelection { selectedID = entry.id }
        if entries.count > Self.maxEntries {
            entries.removeLast(entries.count - Self.maxEntries)
            if let selectedID, !entries.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
        }
    }

    /// Periods are ordered by their time relative to the newest listed one,
    /// measured around the clock, so 00:00:00 arriving after 23:59:45 is newer
    /// and a decode a period or two late sits below the top.
    private func insertionIndex(for timeMs: UInt32) -> Int {
        guard let top = entries.first else { return 0 }
        let reference = Int64(top.decode.timeMs)
        func ahead(_ t: UInt32) -> Int64 {
            var d = (Int64(t) - reference) % Self.dayMs
            if d > Self.dayMs / 2 { d -= Self.dayMs }
            if d <= -Self.dayMs / 2 { d += Self.dayMs }
            return d
        }
        let mine = ahead(timeMs)
        var index = 0
        while index < entries.count, ahead(entries[index].decode.timeMs) >= mine { index += 1 }
        return index
    }

    mutating func clear() {
        entries = []
        selectedID = nil
    }

    /// Clamps; selects the first entry when nothing is selected.
    mutating func moveSelection(by delta: Int) {
        guard !entries.isEmpty else { selectedID = nil; return }
        guard let current = entries.firstIndex(where: { $0.id == selectedID }) else {
            selectedID = entries[0].id
            return
        }
        let (sum, overflow) = current.addingReportingOverflow(delta)
        let target = overflow ? (delta < 0 ? 0 : entries.count - 1) : sum
        selectedID = entries[min(max(target, 0), entries.count - 1)].id
    }

    mutating func restatus(_ status: (DecodeEntry) -> SpotStatus) {
        for i in entries.indices { entries[i].status = status(entries[i]) }
    }

    /// True for entries whose period parity (timeMs / periodMs) is odd — the shading.
    func isAlternatePeriod(_ entry: DecodeEntry, periodMs: UInt32) -> Bool {
        guard periodMs > 0 else { return false }
        return (entry.decode.timeMs / periodMs) % 2 == 1
    }
}
