import Foundation

/// What the app already knows a station sends, and where it learned it.
///
/// The rule the archive fallback rests on: a county abbreviation means nothing
/// outside the party that defines it. Kansas counties are Kansas QSO Party
/// vocabulary — offering one in an Alabama log would be a wrong exchange with a
/// confident face on it. A state, province or DX is stable across sponsors, so
/// it carries over.
enum StationMemory {

    /// Where a candidate came from, for the operator to judge it by.
    enum Source: Equatable, Sendable {
        case thisLog
        case archive(partyID: String, year: Int)
        /// The party's call history file — a curated community roster of what
        /// a station usually sends; third-party, and last season's.
        case callHistory
    }

    struct Candidate: Equatable, Sendable {
        let text: String
        let source: Source
    }

    /// One archived contact, flattened for lookup by call.
    struct ArchiveEntry: Equatable, Sendable {
        let call: String
        let theirLoc: String
        let partyID: String
        let year: Int
        let timestampUTC: Date
        /// Whether `theirLoc` was a county of the party that recorded it.
        let isCountyOfItsParty: Bool
        /// Everything that contact received, by exchange element id — what a
        /// contest that is its own exchange spec remembers a station by (a
        /// Sweepstakes check and section, a Field Day class). Read only by
        /// `ContestPrefill`; a party's memory is still `theirLoc` alone.
        var rcvd: [String: String] = [:]

        /// What that contact copied, for a line of provenance on screen: the
        /// location, or — for a contest whose exchange has no single place
        /// (a check and a section, a class and a section) — the received
        /// pieces other than the report and the number, in element-id order.
        var copied: String {
            guard theirLoc.isEmpty else { return theirLoc }
            return rcvd.filter { $0.key != ExchangeElementID.rst && $0.key != ExchangeElementID.serial }
                .sorted { $0.key < $1.key }.map(\.value).joined(separator: " ")
        }

        /// "KSQP 2025 — JOH": where and when the station was last copied,
        /// and what was copied — the contest and year alone where the
        /// contact carried nothing but a report (a DX station on 160 m).
        var provenanceLine: String {
            let what = copied
            let head = "\(partyID.uppercased()) \(year)"
            return what.isEmpty ? head : "\(head) — \(what)"
        }
    }

    /// Calls → their archived contacts, newest first. Built once, off the main
    /// actor; a value, so handing it across an actor boundary copies nothing
    /// that can change underneath.
    struct Index: Equatable, Sendable {
        var byCall: [String: [ArchiveEntry]] = [:]

        static let empty = Index()

        init(byCall: [String: [ArchiveEntry]] = [:]) {
            self.byCall = byCall
        }

        func entries(for call: String) -> [ArchiveEntry] {
            byCall[call.trimmingCharacters(in: .whitespaces).uppercased()] ?? []
        }

        /// `countiesByParty` maps a party id to its county abbreviations. Passed
        /// in rather than looked up so this stays a pure function — and so the
        /// bundle is read once per party instead of once per QSO.
        static func build(
            _ archive: ContestArchive,
            countiesByParty: [String: Set<String>]
        ) -> Index {
            var byCall: [String: [ArchiveEntry]] = [:]
            for record in archive.records {
                let counties = countiesByParty[record.partyID] ?? []
                for qso in record.qsos {
                    let call = qso.call.uppercased()
                    byCall[call, default: []].append(
                        ArchiveEntry(
                            call: call,
                            theirLoc: qso.theirLoc,
                            partyID: record.partyID,
                            year: record.year,
                            timestampUTC: qso.timestampUTC,
                            isCountyOfItsParty: counties.contains(qso.theirLoc.uppercased()),
                            rcvd: qso.rcvd
                        )
                    )
                }
            }
            for (call, entries) in byCall {
                byCall[call] = entries.sorted { $0.timestampUTC > $1.timestampUTC }
            }
            return Index(byCall: byCall)
        }
    }

    /// The best exchange to offer for `call`, or nil when nothing is known that
    /// the current party can accept.
    ///
    /// Order: this log, then the archive under the same sponsor, then the
    /// archive under any sponsor where the value was not a county. Every
    /// candidate must survive the current party's own parser — belt and braces
    /// against an abbreviation that collides across two counties lists.
    static func candidate(
        call: String,
        log: [QSO],
        index: Index,
        party: PartyDefinition,
        role: ExchangeParser.Role
    ) -> Candidate? {
        let wanted = call.trimmingCharacters(in: .whitespaces).uppercased()
        guard !wanted.isEmpty else { return nil }

        // The most recent contact that carries a location: one logged as
        // received (a WSJT-X contact has no county) says nothing about where
        // he is, so it must not hide an earlier one that does.
        if let recent = DupeChecker.workedContacts(call: wanted, log: log)
            .first(where: { !$0.theirLoc.trimmingCharacters(in: .whitespaces).isEmpty }),
           parses(recent.theirLoc, party: party, role: role) {
            return Candidate(text: recent.theirLoc, source: .thisLog)
        }

        let archived = index.entries(for: wanted)
        for entry in archived
        where entry.partyID == party.id && parses(entry.theirLoc, party: party, role: role) {
            return Candidate(
                text: entry.theirLoc,
                source: .archive(partyID: entry.partyID, year: entry.year)
            )
        }
        for entry in archived
        where entry.partyID != party.id
            && !entry.isCountyOfItsParty
            && parses(entry.theirLoc, party: party, role: role) {
            return Candidate(
                text: entry.theirLoc,
                source: .archive(partyID: entry.partyID, year: entry.year)
            )
        }
        return nil
    }

    /// The best location the app can offer for `call` from everything it has:
    /// this log and the archive (`candidate`), then the party's call history
    /// file. The exchange pre-fill and the band map's colours both read this,
    /// so a red spot is exactly one whose county the entry row would offer.
    /// Nil when nothing usable is known — the map then says "location unknown"
    /// rather than guessing.
    static func knownLocation(
        call: String,
        log: [QSO],
        index: Index,
        callHistory: CallHistoryFile.Parsed?,
        party: PartyDefinition,
        role: ExchangeParser.Role
    ) -> Candidate? {
        if let remembered = candidate(call: call, log: log, index: index, party: party, role: role) {
            return remembered
        }
        guard let callHistory,
              let history = CallHistoryFile.candidate(for: call, in: callHistory, party: party, role: role),
              let exchange = history.exchange
        else { return nil }
        return Candidate(text: exchange, source: .callHistory)
    }

    private static func parses(
        _ text: String, party: PartyDefinition, role: ExchangeParser.Role
    ) -> Bool {
        if case .success = ExchangeParser.parse(text, party: party, role: role) {
            return true
        }
        return false
    }
}
