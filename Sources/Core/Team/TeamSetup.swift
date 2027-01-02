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

    // MARK: Two stations, one entry

    /// One thing Contest Setup asks that is the whole entry's, not a station's.
    struct Fact: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case sent, side, category, park, event }
        /// Unlike any other's. An element's own, so a category says it is one:
        /// ARRL DX sends a power and has a power category.
        let id: String
        let kind: Kind
        /// The field, as Contest Setup names it.
        let label: String
        /// As it goes out; empty where it has not been set.
        let value: String
    }

    /// The category axes N1MM stations tell each other, and so this Mac.
    static let n1mmAxes = ["Operator", "Transmitters"]

    /// "Multioperator entries are required to use only one name throughout the
    /// entire contest" (docs/research/naqp_rules_2027.txt, the three NAQPs) and
    /// "Multioperator stations shall use the same name on all" (Minnesota,
    /// docs/research/mnqp_rules_2027.txt). No other contest that sends a name says
    /// so, and there it is the name of whoever is at the key.
    private static let singleName: Set<String> = ["naqpcw", "naqpssb", "naqprtty", "mnqp"]

    /// What one entry has one of: what it sends, its side, its categories and
    /// class, and where it is. Two stations that differ in any of them are a slip
    /// in one Contest Setup (Tom, 2027-01-01).
    ///
    /// Not the operators, or a name that is the operator's own; not the
    /// bonuses and objectives claimed, which grow as the contest goes on; and
    /// of an event log, whose stations are in many places, only the event.
    func facts(in contest: ContestDefinition?) -> [Fact] {
        if contest?.eventStation == true {
            return [Fact(id: "event", kind: .event, label: "Event", value: Self.folded(eventName))]
        }
        let axes = [
            ("operator", "Operator", station.categoryOperator.rawValue),
            ("assisted", "Assisted", station.categoryAssisted.rawValue),
            ("power", "Power", station.categoryPower.rawValue),
            ("station", "Station", station.categoryStation.rawValue),
            ("transmitter", "Transmitters", station.categoryTransmitter.rawValue),
            ("band", "Band", ContestSetup.bandSelection(station.categoryBand)),
            ("overlay", "Overlay", ContestSetup.optionalSelection(station.categoryOverlay)),
            ("time", "Time", ContestSetup.optionalSelection(station.categoryTime)),
        ]
        let category = Dictionary(uniqueKeysWithValues: axes.map { ($0.0, $0.2) })
        let side = contest?.resolvedSideID(sideID) ?? sideID
        let elements = contest.map { ContestEntryForm.setupElements(contest: $0, side: side) } ?? []
        // And what is kept beside the exchange: a section for the Cabrillo header.
        let others = Set(sentExchange.keys).subtracting(elements.map(\.id)).sorted()
        var facts = (elements.map { ($0.id, $0.label) } + others.map { ($0, $0.capitalized) })
            .filter { $0.0 != ExchangeElementID.name || Self.singleName.contains(contestID) }
            .map { id, label in
                let derived = elements.first { $0.id == id }?.derived?.value(for: category) ?? ""
                let own = values(id)
                return Fact(id: id, kind: .sent, label: label, value: own.isEmpty ? derived : own.joined(separator: "/"))
            }
        facts.append(Fact(id: "side", kind: .side, label: "Side", value: side))
        facts += axes.map { Fact(id: "category " + $0.0, kind: .category, label: $0.1, value: $0.2) }
        if let classes = contest?.scoreFactors?.entryClasses, let first = classes.first {
            facts.append(Fact(id: "category class", kind: .category, label: "Entry class",
                              value: classes.first { $0.id == entryClassID }?.id ?? first.id))
        }
        facts.append(Fact(id: "park", kind: .park, label: "Park",
                          value: myPotaRefs.map(Self.folded).sorted().joined(separator: "/")))
        return facts
    }

    /// Everything in which another Mac's Contest Setup is not this one's, in the
    /// operator's words; nil when they agree. Until they do, no contact crosses
    /// (Tom, 2027-01-01: "I don't want the connection to be allowed if the
    /// validation doesn't pass"). A mobile crossing a line is apart for as long
    /// as one Mac has been changed and the other has not.
    static func difference(mine: TeamSetup, theirs: TeamSetup, in contest: ContestDefinition?) -> String? {
        guard mine.contestID == theirs.contestID else { return nil }
        let ours = mine.facts(in: contest), others = theirs.facts(in: contest)
        let isSameSide = ours.first { $0.kind == .side } == others.first { $0.kind == .side }
        var said: [String] = []
        for fact in ours + others.filter({ other in !ours.contains { $0.id == other.id } }) {
            let own = ours.first { $0.id == fact.id }?.value ?? ""
            let other = others.first { $0.id == fact.id }?.value ?? ""
            guard own != other else { continue }
            switch fact.kind {
            // Each side sends its own things, so there what one lacks says nothing.
            case .sent where !isSameSide && (own.isEmpty || other.isEmpty): continue
            case .sent where other.isEmpty: said.append("has no \(fact.label) set, where this Mac sends \(own)")
            case .sent where own.isEmpty: said.append("sends \(other), where this Mac has no \(fact.label) set")
            case .sent: said.append("sends \(other), not \(own)")
            case .side: said.append("is on the other side of the contest")
            case .category: said.append("has \(fact.label) \(other.isEmpty ? "None" : other), not \(own.isEmpty ? "None" : own)")
            case .park: said.append(other.isEmpty ? "is at no park, not \(own)" : "is at \(other), not \(own.isEmpty ? "no park" : own)")
            case .event: said.append("has Event \(other.isEmpty ? "not set" : other), not \(own.isEmpty ? "not set" : own)")
            }
        }
        return said.isEmpty ? nil : said.joined(separator: "; ") + " — make them the same in Contest Setup"
    }

    /// The same of an N1MM station. Its network says two of its categories; the
    /// rest is known once it broadcasts its setup here (`N1MMSetup`). A category
    /// this app has no such value for is N1MM's own and is left alone.
    func difference(n1mmOperator: String, transmitters: String, setup: N1MMSetup = .init(),
                    in contest: ContestDefinition?) -> String? {
        let meant = [Self.operators(n1mm: n1mmOperator)?.rawValue, self.transmitters(n1mm: transmitters)?.rawValue]
        var said = zip(Self.n1mmAxes, zip(meant, [n1mmOperator, transmitters])).compactMap { axis, theirs -> String? in
            guard let meant = theirs.0,
                  let own = facts(in: contest).first(where: { $0.kind == .category && $0.label == axis })?.value,
                  own != meant else { return nil }
            return "has \(axis) \(Self.folded(theirs.1)), not \(own)"
        }
        for (label, key) in Self.broadcastAxes {
            guard var theirs = setup.categories[key],
                  let own = facts(in: contest).first(where: { $0.kind == .category && $0.label == label })?.value else { continue }
            if theirs == "N/A" { theirs = "" }
            guard Self.isKnown(theirs, label), own != theirs else { continue }
            said.append("has \(label) \(theirs.isEmpty ? "None" : theirs), not \(own.isEmpty ? "None" : own)")
        }
        // A mobile's place moves on and the box does not, so the place first. The
        // box holds the whole exchange, and a serial number's place.
        let here = values(ExchangeElementID.location), places = N1MMLayout.known[contestID]?.places
        // Some places N1MM spells its own way, and a DX station's is the prefix
        // in some parties and `DX` in others.
        func isSaid(_ own: String, in words: [String]) -> Bool {
            own == MultClass.dxToken || words.contains(own)
                || places.map { words.contains($0.theirs(own, call: station.callsign.uppercased())) } == true
        }
        if let place = setup.place, !here.isEmpty, !here.contains(where: { isSaid($0, in: [place]) }) {
            said.insert("sends \(place), not \(here.joined(separator: "/"))", at: 0)
        } else if setup.place == nil, let sent = setup.sentExchange {
            let words = sent.split { $0.isWhitespace || $0 == "," || $0 == "/" }.map(String.init)
            let own = exchange(in: contest)
            // "3ANTX" is how somebody may have typed it.
            let isSame = own.allSatisfy { $0.split(separator: "/").allSatisfy { isSaid(String($0), in: words) } }
                || words.joined() == own.joined()
            if !words.isEmpty, !isSame {
                said.insert("sends \(sent), not \(own.joined(separator: " "))", at: 0)
            }
        }
        return said.isEmpty ? nil : said.joined(separator: "; ") + " — make them the same, here or in N1MM"
    }

    /// What an N1MM operator category means here, or nil where it settles nothing.
    /// Some contests offer no `MULTI-OP` but one for each number of transmitters.
    /// `SINGLE-OP-ASSISTED` is what Texas State Parks has until somebody picks
    /// another, so it is not taken for a choice (docs/research/n1mm-station-network.md).
    static func operators(n1mm text: String) -> StationProfile.CategoryOperator? {
        let text = folded(text)
        let several: Set = ["MULTI-ONE", "MULTI-TWO", "MULTI-MULTI", "MULTI-LIMITED", "MULTI-UNLIMITED"]
        return several.contains(text) ? .multiOp : .init(rawValue: text)
    }

    /// The same of its transmitter category, where N1MM asks for one.
    func transmitters(n1mm text: String) -> StationProfile.CategoryTransmitter? {
        N1MMLayout.known[contestID]?.asksTransmitters == false ? nil : .init(rawValue: Self.folded(text))
    }

    /// What goes out in a contact, without the section a header alone needs.
    func exchange(in contest: ContestDefinition?) -> [String] {
        guard let contest else { return [] }
        let asked = Set(ContestEntryForm.setupElements(contest: contest, side: sideID).map(\.id))
        return facts(in: contest).filter { $0.kind == .sent && asked.contains($0.id) && !$0.value.isEmpty }.map(\.value)
    }

    /// Contest Setup's label and N1MM's attribute for each category its Score
    /// message has beyond the two its network says.
    private static let broadcastAxes = [("Assisted", "assisted"), ("Power", "power"), ("Station", "station"),
                                        ("Band", "bands"), ("Overlay", "overlay")]

    private static func isKnown(_ value: String, _ label: String) -> Bool {
        switch label {
        case "Assisted": StationProfile.CategoryAssisted(rawValue: value) != nil
        case "Power": StationProfile.CategoryPower(rawValue: value) != nil
        case "Station": StationProfile.CategoryStation(rawValue: value) != nil
        case "Overlay": true
        default: value == ContestSetup.allBands || Band.allCases.contains { $0.rawValue.uppercased() == value }
        }
    }

    /// What an N1MM station has to be looked at for, because it does not say:
    /// "sends GOV; Assisted NON-ASSISTED; Power LOW; Station FIXED".
    func unsaidByN1MM(_ setup: N1MMSetup = .init(), n1mmOperator: String = "", in contest: ContestDefinition?) -> String {
        let entrant = Self.folded(n1mmOperator)
        let isOperatorOpen = !entrant.isEmpty && Self.operators(n1mm: entrant) == nil
            && !(entrant == "SINGLE-OP-ASSISTED" && station.categoryOperator == .singleOp)
        return facts(in: contest).compactMap { fact in
            switch fact.kind {
            case .category where fact.label == "Operator" && isOperatorOpen: "Operator \(fact.value), where N1MM has \(entrant)"
            case .sent where setup.saysExchange: nil
            case .park where !fact.value.isEmpty: "Park \(fact.value)"
            case .category where setup.isWhole: nil
            case .category where Self.broadcastAxes.contains { $0.0 == fact.label && setup.categories[$0.1] != nil }: nil
            case .sent where !fact.value.isEmpty: "sends \(fact.value)"
            case .category where !Self.n1mmAxes.contains(fact.label) && fact.label != "Entry class"
                && !["", ContestSetup.allBands].contains(fact.value): "\(fact.label) \(fact.value)"
            default: nil
            }
        }.joined(separator: "; ")
    }

    /// Several values — a county line — in one order, whichever was picked first.
    private func values(_ id: String) -> [String] {
        (sentExchange[id] ?? []).map(Self.folded).filter { !$0.isEmpty }.sorted()
    }

    private static func folded(_ text: String) -> String { text.trimmingCharacters(in: .whitespaces).uppercased() }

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
