import Foundation

/// What the app can offer for a station in a contest that is its own exchange
/// spec — one offer per field of the row, each from the best place it is
/// known, each only where the element says it may be offered
/// (`ExchangeElement.prefill`) and only as a value the element's own
/// validator takes.
///
/// The order is the party row's (`StationMemory.knownLocation`): what was
/// copied in this log, then what was copied in earlier logs, then the
/// contest's call history file — the community's roster ranks below anything
/// we copied ourselves. **Every offer is a hint, never a rule** (constitution
/// Article 1): nothing here reaches `ScoreEngine`, the row marks an offered
/// value as provisional, and what the operator types always wins.
enum ContestPrefill {

    struct Offer: Equatable, Sendable {
        /// The value as the validator returned it.
        let value: String
        let source: StationMemory.Source
    }

    /// Offers by element id for the station signing `call`, for the fields
    /// that station's side sends this entrant. Empty for an empty call.
    ///
    /// - `log`: this log's contacts. A station worked on another band or
    ///   mode sends the same class, section, state or power again.
    /// - `index`: the archive of earlier logs. Under the **same contest**
    ///   every remembered element carries over (last year's Sweepstakes
    ///   check and section). Under **another** contest only a place does —
    ///   a state, province or section, never a county — and only into a
    ///   token element that accepts it: `CT` is Connecticut in a QSO party
    ///   and in Field Day, where a Kansas county means nothing outside
    ///   Kansas.
    /// - `callHistory`: the contest's own file, read through the column map
    ///   its source declares (`CallHistorySource.fields`).
    ///
    /// A token is offered only where the worked station's own side sends it
    /// — a state for a W/VE call, never for a DX one — and a bare number
    /// never is.
    static func offers(
        call: String,
        form: ContestEntryForm,
        log: [QSO],
        index: StationMemory.Index,
        callHistory: CallHistoryFile.Parsed?,
        bundle: Bundle = .main
    ) -> [String: Offer] {
        let wanted = call.trimmingCharacters(in: .whitespaces).uppercased()
        guard !wanted.isEmpty else { return [:] }

        let contest = form.contest
        let worked = form.workedSide(call: wanted, values: [:])
        let contacts = log.filter { $0.call.uppercased() == wanted }
            .sorted { $0.timestampUTC > $1.timestampUTC }
        let archived = index.entries(for: wanted)
        let source = contest.sources.callHistory
        let listed = source == nil ? nil : callHistory?.entry(for: wanted)

        var offers: [String: Offer] = [:]
        for field in form.fields {
            guard form.applies(field, workedSide: worked),
                  let element = contest.exchange.first(where: { $0.id == field.id })
            else { continue }

            // What the worked station's own side sends in a token field —
            // every workable side's sets while the side is unknown. The row
            // reads a token against all of them, because the side is a guess
            // from a callsign; an offer is held to the guess.
            let sideSets: ExchangeValidator.ResolvedSets? = element.kind != .token ? nil : {
                let ids = element.setsSent(by: worked.map { [$0] } ?? contest.workableSides(for: form.side))
                let entries = ids.map { (id: $0, set: contest.tokenSet(id: $0, bundle: bundle)) }
                return ExchangeValidator.ResolvedSets(
                    entries: entries,
                    accepted: entries.reduce(into: Set<String>()) { $0.formUnion($1.set?.acceptedTokens ?? []) })
            }()

            // The value as this entrant's row would read it, or nil. A token
            // must also be one the worked side sends, and never a bare
            // number: in a place field that is a QSO number (the 10-Meter
            // Contest's DX side), which no station sends twice.
            func accepted(_ raw: String?) -> String? {
                guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty,
                      let value = form.read(call: wanted, values: [field.id: raw], bundle: bundle).rcvd[field.id]
                else { return nil }
                if let sideSets {
                    guard let owner = ExchangeValidator.owningSet(of: value, in: sideSets),
                          owner != ExchangeValidator.memberNumberSet else { return nil }
                }
                return value
            }

            if element.prefill.contains(.stationMemory) {
                if let value = contacts.lazy.compactMap({ accepted($0.rcvd[field.id]) }).first {
                    offers[field.id] = Offer(value: value, source: .thisLog)
                    continue
                }
                if let hit = archived.lazy
                    .filter({ $0.partyID == contest.id })
                    .compactMap({ entry in accepted(entry.rcvd[field.id]).map { (value: $0, entry: entry) } })
                    .first {
                    offers[field.id] = Offer(value: hit.value,
                                             source: .archive(partyID: hit.entry.partyID, year: hit.entry.year))
                    continue
                }
                if element.kind == .token,
                   let hit = archived.lazy
                    .filter({ $0.partyID != contest.id && !$0.isCountyOfItsParty })
                    .compactMap({ entry in
                        Self.places(of: entry).lazy.compactMap { accepted($0) }.first.map { (value: $0, entry: entry) }
                    })
                    .first {
                    offers[field.id] = Offer(value: hit.value,
                                             source: .archive(partyID: hit.entry.partyID, year: hit.entry.year))
                    continue
                }
            }

            if element.prefill.contains(.callHistory), let source, let listed,
               let value = source.values(for: field.id, in: listed).lazy.compactMap({ accepted($0) }).first {
                offers[field.id] = Offer(value: value, source: .callHistory)
            }
        }
        return offers
    }

    /// The places an archived contact under another contest recorded: its
    /// location, and its section where the exchange had one. The only
    /// values that mean the same thing under two sponsors.
    private static func places(of entry: StationMemory.ArchiveEntry) -> [String] {
        [entry.theirLoc, entry.rcvd[sectionID] ?? ""].filter { !$0.isEmpty }
    }
}

private extension ContestPrefill {
    /// The id every bundled contest gives its ARRL/RAC section element, and
    /// the key Contest Setup stores a header section under.
    static let sectionID = "section"
}
