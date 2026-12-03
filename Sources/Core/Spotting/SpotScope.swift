import Foundation

/// What a spot needs to know about the log it leaves from.
///
/// Every log has a contest, and so a tag for a cluster spot's remarks. Only
/// a QSO party has the rest: a page on the QSO Party Hub, counties, a county
/// row in the sheet. The spot path used to take a `PartyDefinition` outright,
/// which is why ⇧⌘S did nothing in a POTA log; it takes this instead, and a
/// log with no party simply has no hub (spec 2026-12-03, "Outgoing spots").
struct SpotScope {
    /// The first word of a cluster spot's remarks — the party's Cabrillo
    /// contest name, `POTA`, a special event's name. `nil` writes none.
    let clusterTag: String?
    /// Present only for a QSO party.
    let party: PartyDefinition?

    /// A QSO party's scope: exactly what the spot path read off the party.
    init(party: PartyDefinition) {
        self.clusterTag = party.cabrilloContest
        self.party = party
    }

    /// A log with no party — a POTA log, a special event log.
    init(clusterTag: String?) {
        let trimmed = clusterTag?.trimmingCharacters(in: .whitespaces)
        self.clusterTag = (trimmed?.isEmpty ?? true) ? nil : trimmed
        self.party = nil
    }
}
