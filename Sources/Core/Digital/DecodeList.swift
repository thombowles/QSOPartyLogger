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
    /// What a needed caller is needed for (`DigitalContact.Verdict.need`).
    var need: String?
    /// The band WSJT-X was on when it decoded this; nil when it had not said.
    var band: Band? = nil

    /// The WSJT-X that decoded it: the id every message of its carries.
    var source: String { decode.id }
}

struct DecodeList: Equatable, Sendable {
    /// For each WSJT-X heard, so a busy band never pushes a quiet one out.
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

    static func isCall(_ token: String) -> Bool {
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

    static func isGrid(_ token: String) -> Bool {
        let u = Array(token.unicodeScalars.map(\.value))
        guard u.count == 4, token != "RR73" else { return false }
        return (0x41...0x52).contains(u[0]) && (0x41...0x52).contains(u[1])
            && (0x30...0x39).contains(u[2]) && (0x30...0x39).contains(u[3])
    }

    /// Adds a CQ/QRZ decode; anything else is ignored. A call already listed is
    /// replaced by its newer decode from the same WSJT-X; heard by two, on two
    /// bands, it is two rows, because each can only be answered where it was heard.
    mutating func add(_ decode: WSJTXDecode, status: SpotStatus, need: String? = nil, band: Band? = nil) {
        guard let who = Self.caller(in: decode.message) else { return }
        var inheritsSelection = false
        if let old = entries.firstIndex(where: { $0.call == who.call && $0.source == decode.id }) {
            // An older decode of a listed call does not displace the newer one.
            if Self.isLate(decode.timeMs, relativeTo: entries[old].decode.timeMs) { return }
            inheritsSelection = entries[old].id == selectedID
            entries.remove(at: old)
        }
        let entry = DecodeEntry(id: UUID(), decode: decode, call: who.call,
                                grid: who.grid, status: status, need: need, band: band)
        entries.insert(entry, at: insertionIndex(for: decode.timeMs))
        if inheritsSelection { selectedID = entry.id }
        if entries.count(where: { $0.source == decode.id }) > Self.maxEntries,
           let oldest = entries.lastIndex(where: { $0.source == decode.id }) {
            entries.remove(at: oldest)
            dropLostSelection()
        }
    }

    private mutating func dropLostSelection() {
        if let selectedID, !entries.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }

    /// A decode this far behind the newest listed period (or less) is a late
    /// arrival for an older period; WSJT-X reports a period's decodes within a
    /// few seconds, so two minutes is generous and keeps every other decode live.
    static let lateWindowMs: Int64 = 120_000

    /// How far `time` is behind `reference`, around the 24-hour clock.
    private static func behind(_ reference: UInt32, _ time: UInt32) -> Int64 {
        ((Int64(reference) - Int64(time)) % dayMs + dayMs) % dayMs
    }

    /// Whether `time` is a late arrival (strictly older, within the window)
    /// relative to `reference`.
    private static func isLate(_ time: UInt32, relativeTo reference: UInt32) -> Bool {
        (1...lateWindowMs).contains(behind(reference, time))
    }

    /// A late decode sits among the listed periods, after its own period's
    /// entries. Anything else is the newest: the same period as the top joins
    /// the top group in arrival order, a different period goes on top.
    private func insertionIndex(for timeMs: UInt32) -> Int {
        guard let top = entries.first else { return 0 }
        let reference = top.decode.timeMs
        let mine = Self.behind(reference, timeMs)
        guard mine <= Self.lateWindowMs else { return 0 }
        var index = 0
        while index < entries.count,
              Self.behind(reference, entries[index].decode.timeMs) <= mine { index += 1 }
        return index
    }

    mutating func clear() {
        entries = []
        selectedID = nil
    }

    /// Only what one WSJT-X decoded: it cleared its own window, or closed.
    mutating func clear(source: String) {
        entries.removeAll { $0.source == source }
        dropLostSelection()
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

    mutating func rejudge(_ verdict: (DecodeEntry) -> DigitalContact.Verdict) {
        for i in entries.indices {
            let v = verdict(entries[i])
            entries[i].status = v.status
            entries[i].need = v.need
        }
    }

    /// True for entries whose period parity (timeMs / periodMs) is odd — the shading.
    func isAlternatePeriod(_ entry: DecodeEntry, periodMs: UInt32) -> Bool {
        guard periodMs > 0 else { return false }
        return (entry.decode.timeMs / periodMs) % 2 == 1
    }
}
