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
