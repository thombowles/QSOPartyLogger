import Foundation

/// Contest Setup as a team shares it, so a Mac with an empty log joins in one
/// press instead of typing the entry out again and getting one field wrong.
///
/// The entrant's name, email and street address stay on the Mac they were
/// typed on: they are for the sponsor, and only the Mac that submits needs
/// them. Messages stay too — each station's F-keys are its own.
struct TeamSetup: Codable, Equatable, Sendable {
    var contestID: String
    var sideID: String
    var sentExchange: [String: [String]]
    var station: StationProfile
    var entryClassID: String
    var selectedObjectives: [String]
    var declaredBonuses: [String: Int]
    /// Nil from a Mac whose list is the contest's own, or that has none yet.
    var bonusStations: [BonusStation]?
    var myPotaRefs: [String]
    var eventName: String

    init(_ log: ContestLog) {
        contestID = log.partyID
        sideID = log.sideID
        sentExchange = log.sentExchange
        station = log.station
        station.name = ""
        station.email = ""
        station.address = ""
        station.city = ""
        station.postalCode = ""
        // Remembered from other contests, not part of this entry.
        station.exchangeDefaults = [:]
        entryClassID = log.entryClassID
        selectedObjectives = log.selectedObjectives
        declaredBonuses = log.declaredBonuses
        bonusStations = log.bonusStations
        myPotaRefs = log.myPotaRefs
        eventName = log.eventName
    }

    /// The one entry these are all for, or nil when there is none or a choice
    /// to make.
    static func agreed(_ offers: [TeamSetup]) -> TeamSetup? {
        guard let first = offers.first, offers.allSatisfy({
            $0.contestID == first.contestID && $0.station.callsign == first.station.callsign
        }) else { return nil }
        return first
    }

    /// What the two send that ought to be the same, in the operator's words;
    /// nil when it is. One entry is on the air from one place, so two counties
    /// are a slip in one Contest Setup, and each Mac's contacts keep the one it
    /// sent (Tom, 2027-01-01). Not a reason to keep the logs apart: a mobile
    /// crossing a line changes one Mac before the other.
    ///
    /// The name is the operator's own. An event log's stations are in many
    /// places (`isEvent`).
    static func difference(mine: TeamSetup, theirs: TeamSetup, isEvent: Bool = false) -> String? {
        guard !isEvent, mine.contestID == theirs.contestID else { return nil }
        for id in mine.placeIDs {
            let ours = mine.values(id), other = theirs.values(id)
            guard !ours.isEmpty, !other.isEmpty, Set(ours) != Set(other) else { continue }
            return "sends \(other.joined(separator: "/")), not \(ours.joined(separator: "/")) — "
                + "make them the same in Contest Setup"
        }
        return mine.sideID == theirs.sideID ? nil
            : "is set up for the other side of the contest — make them the same in Contest Setup"
    }

    /// What this entry sends that is fixed in Contest Setup: "GOV", "2O NTX".
    var sentText: String { placeIDs.map { values($0).joined(separator: "/") }.joined(separator: " ") }

    /// The place first.
    private var placeIDs: [String] {
        sentExchange.keys.filter { $0 != ExchangeElementID.name && !values($0).isEmpty }
            .sorted { ($0 == ExchangeElementID.location ? 0 : 1, $0) < ($1 == ExchangeElementID.location ? 0 : 1, $1) }
    }

    private func values(_ id: String) -> [String] {
        (sentExchange[id] ?? []).map { $0.trimmingCharacters(in: .whitespaces).uppercased() }.filter { !$0.isEmpty }
    }

    /// This entry's station over what the joining Mac already knows of its
    /// own owner.
    func station(keeping mine: StationProfile) -> StationProfile {
        var joined = station
        joined.name = mine.name
        joined.email = mine.email
        joined.address = mine.address
        joined.city = mine.city
        joined.postalCode = mine.postalCode
        joined.exchangeDefaults = mine.exchangeDefaults
        return joined
    }
}
