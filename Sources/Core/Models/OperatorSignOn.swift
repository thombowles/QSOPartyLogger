import Foundation

/// Who is at the key, as against the call on the air.
///
/// `station.callsign` is the station's: what is sent, what the entry is
/// submitted under, what a dupe is judged by. The operator is a person, may
/// change ten times in a weekend, and is written on each contact as it is
/// logged (`QSO.operatorCall`). N1MM keeps the same two apart — the station
/// in its station data, the operator by Ctrl+O or `OPON` in the call field,
/// one per computer — and so do the exports: ADIF's `STATION_CALLSIGN` and
/// `OPERATOR`, Cabrillo's `CALLSIGN:` and `OPERATORS:`.
///
/// Nobody signed on is every log as it always was: the contacts name no
/// operator, and the exports fall back to the event's operator or the
/// station's call.
struct OperatorOnDuty: Codable, Equatable, Sendable {
    var call: String
    /// The Mac signed on at (`AppSettings.teamStationID`). A log copied to
    /// another Mac must not credit that Mac's contacts to this one's operator.
    var station: String
}

/// Where one operator's own recordings and messages are kept, beside the
/// station's: `Voice/By operator/W0BH/…`, `Messages/By operator/W0BH/…`. The
/// space keeps the folder from ever being read as a contest's
/// (`VoiceLibrary.isValidPartyID`), by this build or an older one.
enum OperatorFolders {
    static let name = "By operator"

    static func folder(for call: String, in parent: URL) -> URL {
        parent.appendingPathComponent(name, isDirectory: true)
            .appendingPathComponent(EventStation.fileNameSafe(call.uppercased()), isDirectory: true)
    }

    /// The operators with a folder in `parent`, as their folders are named.
    static func names(in parent: URL) -> [String] {
        let folder = parent.appendingPathComponent(name, isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { VoiceLibrary.isValidPartyID($0) }
            .sorted()
    }
}

enum OperatorSignOn {
    /// N1MM's word, typed in the call field.
    static let command = "OPON"

    /// A call as typed, made ready to keep: nil when it cannot be one.
    static func call(from typed: String) -> String? {
        let call = typed.trimmingCharacters(in: .whitespaces).uppercased()
        guard (3...14).contains(call.count),
              call.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "/") }),
              call.contains(where: \.isLetter), call.contains(where: \.isNumber) else { return nil }
        return call
    }

    /// Whose recordings and F-key messages the keys send: the operator's, or
    /// nil for the station's. Signing on with the station's own callsign is
    /// the station's, as in N1MM, so it is also how they are edited.
    static func messagesOwner(onDuty: String?, stationCall: String) -> String? {
        guard let call = onDuty.flatMap(call(from:)),
              call != stationCall.trimmingCharacters(in: .whitespaces).uppercased() else { return nil }
        return call
    }

    /// Who a contact logged with nobody signed on is credited to.
    static func unsigned(_ log: ContestLog, isEvent: Bool) -> String {
        isEvent ? EventStation.operatorCall(log.station)
            : log.station.callsign.trimmingCharacters(in: .whitespaces).uppercased()
    }

    struct Tally: Equatable, Sendable, Identifiable {
        var call: String
        /// Contacts, not rows: a county line is one.
        var contacts: Int
        var id: String { call }
    }

    /// The operators named in the log, in the order they first sat down.
    static func tallies(_ rows: [QSO]) -> [Tally] {
        var groups: [String: Set<UUID>] = [:]
        var first: [String: Date] = [:]
        for row in rows {
            guard let call = row.operatorCall, !call.isEmpty else { continue }
            groups[call, default: []].insert(row.groupID)
            first[call] = min(first[call] ?? row.timestampUTC, row.timestampUTC)
        }
        return groups.map { Tally(call: $0.key, contacts: $0.value.count) }
            .sorted { (first[$0.call]!, $0.call) < (first[$1.call]!, $1.call) }
    }

    /// The calls in an Operators field. `@K1TTT` is the host station, not a
    /// person (`EventStation`).
    static func listed(_ operators: String) -> [String] {
        operators.uppercased().split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" })
            .map { String($0.prefix { $0 != "@" }) }
            .filter { !$0.isEmpty }
    }

    /// Cabrillo's `OPERATORS:`. What Contest Setup says stands, and anyone
    /// whose contacts are in the log but whose call is not in that list is
    /// added after it. N1MM has a button for this; a forgotten press leaves
    /// an operator out of the entry.
    static func cabrillo(_ log: ContestLog) -> String {
        let typed = log.station.operators.uppercased()
        let known = Set(listed(typed))
        let added = tallies(log.qsos).map(\.call).filter { !known.contains($0) }
        if added.isEmpty { return log.station.operators.isEmpty ? log.station.callsign.uppercased() : typed }
        return (typed.trimmingCharacters(in: .whitespaces).isEmpty ? added : [typed] + added)
            .joined(separator: " ")
    }
}
