import Foundation

/// What a log's contest offers the window's pickers and filters: its bands,
/// its mode classes, its raw modes. One answer for the radio bar, the band
/// map, the edit sheets and the band plan, so they cannot disagree.
///
/// A party answers for itself, exactly as it always has. A log with no party
/// used to be offered everything the app knows — right for POTA and a special
/// event, whose files list every band and all three classes, and wrong for a
/// contest that is its own rules: the ARRL 160-Meter Contest is one band, the
/// 10-Meter Contest another, ARRL DX CW one mode. Such a contest (`standalone`
/// — `EntryFlow.standaloneContest`, nil whenever a party exists) now answers
/// from its own file. With neither, everything is offered.
enum ContestOffer {

    /// The bands a Band picker lists.
    static func bands(party: PartyDefinition?, standalone: ContestDefinition?) -> [Band] {
        party?.validBands ?? standalone?.bands ?? Band.allCases
    }

    /// The mode classes the contest runs, or nil with no contest at all —
    /// which the band plan reads as "everything is allowed".
    static func modeClasses(party: PartyDefinition?, standalone: ContestDefinition?) -> [ModeClass]? {
        party?.allowedModeClasses ?? standalone?.modeClasses
    }

    /// The raw modes the sponsor bars by name.
    static func excludedRawModes(party: PartyDefinition?, standalone: ContestDefinition?) -> [String] {
        party?.excludedRawModes ?? standalone?.excludedRawModes ?? []
    }

    /// The modes a Mode picker lists.
    static func modes(party: PartyDefinition?, standalone: ContestDefinition?) -> [String] {
        guard party == nil, let standalone else { return ModeCatalog.offered(for: party) }
        return modes(standalone)
    }

    /// A contest's own mode rules as a picker list: its classes, less what
    /// its sponsor bars, kept to its allow-list where it has one.
    /// `ModeCatalog.offered(for:)` is party-shaped and reads neither of a
    /// contest's raw-mode lists.
    static func modes(_ contest: ContestDefinition) -> [String] {
        let offered = ModeCatalog.offered(classes: contest.modeClasses, excluding: contest.excludedRawModes)
        guard let allowed = contest.allowedRawModes else { return offered }
        let names = Set(allowed.map { $0.uppercased() })
        let kept = offered.filter(names.contains)
        // An allow-list of modes the app does not offer by name still names
        // what counts; show it rather than an empty picker.
        return kept.isEmpty ? allowed.map { $0.uppercased() } : kept
    }

    /// The name of the contest `band` is not valid for — the radio bar's
    /// "70cm not valid for …" note — or nil where the band is one of the
    /// contest's, or there is no contest to ask.
    static func contestRefusing(_ band: Band, party: PartyDefinition?, standalone: ContestDefinition?) -> String? {
        if let party { return party.validBands.contains(band) ? nil : party.name }
        guard let standalone, !standalone.bands.contains(band) else { return nil }
        return standalone.name
    }
}
