import Foundation

/// Where a contest's exchange sits in N1MM's contact, and what N1MM calls the
/// contest. A contest is listed only once its own traffic between two N1MM
/// stations has been recorded and read (`docs/research/n1mm-station-network.md`):
/// N1MM's fields are used differently in each, and a guess would put a county
/// where a section belongs in everybody's log.
struct N1MMLayout: Sendable {
    /// As N1MM sends it, with the subtype beside it: every QSO party has one
    /// name and its own subtype.
    let contest: String
    var subtype = ""
    /// Received exchange element id → the field that carries it.
    let received: [String: N1MMContact.Field]
    /// How N1MM treats a location in *Exchange1*, where it has one.
    var places: Places?
    /// N1MM puts the received exchange in *Exchange1* as well as in its own
    /// field: one of these, whichever came.
    var repeated: [String] = []
    /// Which contacts count N1MM's second multiplier, not its first.
    var secondMultiplier: Second?

    /// A bee or skeeter number and a power, one received element here, are two
    /// fields there.
    var member: (number: N1MMContact.Field, power: N1MMContact.Field)?
    /// A ship's ITU region, which is `R2` in *Exchange1* there and `2` here.
    var region: String?
    /// The other station's name, where this app has it from the callbook
    /// rather than the exchange.
    var callbookName: N1MMContact.Field?
    /// *MiscText* repeats the other station's callsign.
    var isCallRepeated = false
    /// Where the other station's park is, `US3051` for US-3051.
    var park: Park?
    /// *Exchange1* has the exchange as N1MM's one box took it, `101A 71 EMA`.
    /// Correcting the exchange leaves it.
    var isExchangeWhole = false
    /// N1MM's log setup asks for the transmitter category. Where it does not,
    /// what a station says of it cannot be put right there, and settles nothing.
    var asksTransmitters = true

    enum Park: Sendable {
        /// *Exchange1* and *Sect*, or its state there where it is in none.
        case insteadOfState
        /// *MiscText*, several with nothing between them. *Exchange1* and
        /// *Sect* have the state.
        case besideState
    }

    enum Second: Sendable {
        /// Those with this element.
        case having(String)
        /// Those without it.
        case lacking(String)
        /// Those where it has a digit in it: a DX station's number, a ship's
        /// ITU region.
        case numbered(String)
        /// Those where it is a token of one of these sets.
        case listed(String, [String])
    }

    /// A location is in *Exchange1* as N1MM spells it, and *Sect* has the
    /// place it counts for: a county's state, or a state, province or section
    /// itself. N1MM fills *Sect* in once: correcting the exchange leaves it.
    /// Some contests have the location in *Sect* alone.
    struct Places: Sendable {
        /// Ours → N1MM's, for a place N1MM refuses or spells its own way.
        var spelling: [String: String] = [:]
        /// How N1MM keeps Newfoundland and Labrador. All three: as it comes.
        var newfoundland: Set<String> = ["NL", "NF", "LB"]
        var section = Section.countedFor

        enum Foreign: Sendable { case token, prefix }

        enum Section: Sendable {
            /// The place it counts for: a county's state.
            case countedFor
            /// The same as *Exchange1*, whatever that is.
            case same
            case empty
        }

        /// *Sect* for a station that sends `DX`. N1MM leaves it empty in some.
        var dx = ""
        /// What N1MM's operator can log for a DX station, where this app's can
        /// log the other: `DX`, or the country's prefix.
        var foreign: Foreign?
        /// A county's *Sect* where that is not its state.
        var countySections: [String: String] = [:]
        /// What was typed is kept in *MiscText*.
        var isTypedKept = false
        /// A number in the location's place is in *NR* as well, and not in
        /// *Sect*. A ship's ITU region is a place there, `R2`, and `2` here.
        var takesNumbers = false

        /// A place as N1MM has it.
        func theirs(_ place: String, call: String) -> String {
            if takesNumbers, call.hasSuffix("/MM"), ["1", "2", "3"].contains(place) { return "R" + place }
            return spelling[place] ?? Self.newfoundland(place, call: call, spelt: newfoundland)
        }

        /// A place N1MM sent, as a log that accepts `accepted` has it.
        func ours(_ place: String, call: String, accepted: Set<String>) -> String {
            if accepted.contains(place) { return place }
            if takesNumbers, ["R1", "R2", "R3"].contains(place) { return String(place.suffix(1)) }
            let own = spelling.filter { $0.value == place && accepted.contains($0.key) }.keys.sorted()
            return own.first ?? Self.newfoundland(place, call: call, spelt: accepted)
        }

        /// One province, three abbreviations. Labrador's calls are VO2.
        private static func newfoundland(_ place: String, call: String, spelt: Set<String>) -> String {
            guard ["NL", "NF", "LB"].contains(place), !spelt.contains(place) else { return place }
            if spelt.contains("NL") { return "NL" }
            return call.hasPrefix("VO2") && spelt.contains("LB") ? "LB" : spelt.contains("NF") ? "NF" : place
        }
    }
}

extension N1MMLayout {
    /// *Comment* is free for a note, where the exchange has not taken it.
    var takesNotes: Bool { member == nil }

    private static let location = ExchangeElementID.location

    /// N1MM has every QSO party under one name. In all of those recorded the
    /// location is in *Exchange1*, a number in *NR* and a name in *Name*; the
    /// rest differs from party to party.
    private static func qsoParty(_ subtype: String, _ spelling: [String: String] = [:], newfoundland: Set<String> = ["NL"], dx: String = "",
                                 foreign: Places.Foreign? = nil, counties: [String: String] = [:],
                                 keepsTyped: Bool = false, with extra: [String: N1MMContact.Field] = [:]) -> N1MMLayout {
        N1MMLayout(contest: "QSOPARTY", subtype: subtype, received: extra.merging([location: .exchange1]) { a, _ in a },
                   places: Places(spelling: spelling, newfoundland: newfoundland, dx: dx, foreign: foreign, countySections: counties, isTypedKept: keepsTyped))
    }

    /// Where N1MM refuses `DC` and its operator logs it as Maryland.
    private static let noDC = ["DC": "MD"]

    /// The ARRL section N1MM puts a Pennsylvania county in, as recorded.
    private static let pennsylvania: [String: String] = {
        let east = "ADA BER BRA BUX CAR CHE COL CUM DAU DCO JUN LAC LAN LEB LEH LUZ LYC MGY MOE MTR NHA NUM PER PHI PIK SCH SNY "
            + "SUL SUS TIO UNI WAY WYO YOR"
        let west = "ALL ARM BEA BED BLA BUT CEN CLA CLE CLI CMB CRA CRN ELK ERI FAY FOR FRA FUL GRE HUN INN JEF LAW MCK MER MIF "
            + "POT SOM VEN WAR WAS WES"
        return Dictionary(uniqueKeysWithValues: east.split(separator: " ").map { (String($0), "EPA") }
            + west.split(separator: " ").map { (String($0), "WPA") })
    }()

    /// The three weekends differ in the mode alone.
    private static func northAmerican(_ contest: String) -> N1MMLayout {
        N1MMLayout(contest: contest, received: [ExchangeElementID.name: .name, location: .section],
                   places: Places(spelling: ["4U1": "4U1U", "HK0": "HK0/A"], newfoundland: ["NL"]),
                   secondMultiplier: .listed(location, ["counties"]))
    }

    /// The same two weekends, by mode.
    private static func sweepstakes(_ contest: String) -> N1MMLayout {
        N1MMLayout(contest: contest, received: [ExchangeElementID.serial: .number, "precedence": .precedence, "check": .check,
                                                "section": .section], isExchangeWhole: true)
    }

    private static func arrlDX(_ contest: String) -> N1MMLayout {
        N1MMLayout(contest: contest, received: [location: .section, "power": .power], places: Places())
    }

    /// All recorded 2026-12-31 from N1MM 1.0.11545.
    static let known: [String: N1MMLayout] = [
        "wfd": N1MMLayout(contest: "WFD", received: ["class": .exchange1, "section": .section]),
        // Stations in the W/VE entry.
        "arrlrtty": N1MMLayout(contest: "ARRLRTTY", received: [location: .section, ExchangeElementID.serial: .number],
                               repeated: [location, ExchangeElementID.serial],
                               secondMultiplier: .having(ExchangeElementID.serial)),
        "arrl10m": N1MMLayout(contest: "ARRL10M", received: [location: .exchange1], places: Places(section: .same, takesNumbers: true),
                              secondMultiplier: .numbered(location)),
        "arrl160": N1MMLayout(contest: "ARRL160", received: ["section": .section], repeated: ["section"],
                              secondMultiplier: .lacking("section"), region: "region"),
        // From Texas and from Germany.
        "arrldxcw": arrlDX("ARRLDXCW"),
        "arrldxssb": arrlDX("ARRLDXSSB"),
        "arrlsscw": sweepstakes("SSCW"),
        "arrlssssb": sweepstakes("SSSSB"),
        "arrlfd": N1MMLayout(contest: "FD", received: ["class": .exchange1, "section": .section]),
        "cqwpxrtty": N1MMLayout(contest: "CQWPXRTTY", received: [ExchangeElementID.serial: .number]),
        "naqpcw": northAmerican("NAQPCW"),
        "naqpssb": northAmerican("NAQPSSB"),
        "naqprtty": northAmerican("NAQPRTTY"),
        "sst": N1MMLayout(contest: "K1USNSST", received: [ExchangeElementID.name: .name, location: .exchange1],
                          places: Places(section: .same), secondMultiplier: .listed(location, ["dxToken", "dxStates"])),
        "cwt": N1MMLayout(contest: "CWOPS", received: [ExchangeElementID.name: .name, location: .exchange1],
                          places: Places(section: .empty)),
        "mst": N1MMLayout(contest: "ICWC-MST", received: [ExchangeElementID.name: .name, ExchangeElementID.serial: .number],
                          isCallRepeated: true),
        "wrt": N1MMLayout(contest: "WRT", received: [ExchangeElementID.name: .name, location: .exchange1],
                          places: Places(section: .same), isCallRepeated: true),
        "fobb": N1MMLayout(contest: "FLTOTBBS", received: [location: .exchange1], places: Places(section: .same),
                           member: (number: .comment, power: .miscText)),
        "skeeter": N1MMLayout(contest: "SKEETER", received: [location: .exchange1], places: Places(section: .same),
                              member: (number: .miscText, power: .comment)),
        "tspota": N1MMLayout(contest: "TX-PARKS", received: [:], park: .insteadOfState, asksTransmitters: false),
        "pota": N1MMLayout(contest: "POTA", received: [:], callbookName: .name, park: .besideState),
        // Its general log.
        "specialevent": N1MMLayout(contest: "DX", received: [:], callbookName: .name),

        // From inside each state or province, but for Kansas, recorded from
        // outside as well, and the May weekend, from Texas: inside its states
        // N1MM opens the operator's own party.
        "alqp": qsoParty("AL", noDC),
        "arqp": qsoParty("AR", noDC, dx: "DX"),
        "azqp": qsoParty("AZ", noDC),
        "bcqp": qsoParty("BC", noDC, dx: "DX"),
        "coqp": qsoParty("CO", noDC, dx: "DX"),
        "cqp": qsoParty("CA", noDC, dx: "DX", with: [ExchangeElementID.serial: .number]),
        "deqp": qsoParty("DE", noDC, keepsTyped: true),
        "fqp": qsoParty("FL"),
        "gaqp": qsoParty("GA", dx: "DX"),
        "hqp": qsoParty("HI", ["LNI": "LAN"], dx: "DX"),
        "iaqp": qsoParty("IA", noDC, dx: "DX"),
        "idqp": qsoParty("ID", noDC, newfoundland: ["NF", "LB"]),
        "ilqp": qsoParty("IL"),
        "in7qpne": qsoParty("IN7QPNE", noDC, keepsTyped: true),
        "inqp": qsoParty("IN", noDC, dx: "DX", keepsTyped: true),
        "ksqp": qsoParty("KS", dx: "DX"),
        "kyqp": qsoParty("KY", dx: "DX"),
        "laqp": qsoParty("LA", noDC),
        "mdc": qsoParty("MD", noDC),
        "meqp": qsoParty("ME", noDC, newfoundland: ["NF", "LB"]),
        "miqp": qsoParty("MI", dx: "DX"),
        "mnqp": qsoParty("MN", dx: "DX", with: [ExchangeElementID.name: .name]),
        "moqp": qsoParty("MO", noDC, dx: "DX"),
        "msqp": qsoParty("MS", noDC),
        "ncqp": qsoParty("NC", dx: "DX"),
        "ndqp": qsoParty("ND", dx: "DX", foreign: .token),
        "neqp": qsoParty("NE", noDC),
        "newenglandqp": qsoParty("NEWE", noDC, newfoundland: ["NF", "LB"], keepsTyped: true),
        "nhqp": qsoParty("NH", noDC),
        "njqp": qsoParty("NJ", dx: "DX"),
        "nmqp": qsoParty("NM", noDC, foreign: .prefix),
        "nyqp": qsoParty("NY", noDC, dx: "DX"),
        "ohqp": qsoParty("OH", ["NT": "NWT"], dx: "DX"),
        "okqp": qsoParty("OK", noDC),
        "oqp": qsoParty("ON", ["NT": "NWT"], newfoundland: ["NF", "LB"], foreign: .prefix),
        "paqp": qsoParty("PA", dx: "DX", counties: pennsylvania, with: [ExchangeElementID.serial: .number]),
        "qcqp": qsoParty("QC", ["NT": "NWT"], newfoundland: ["NF", "LB"], dx: "DX"),
        "scqp": qsoParty("SC", dx: "DX"),
        "sdqp": qsoParty("SD", noDC),
        "sevenqp": qsoParty("7QP", noDC, keepsTyped: true),
        "tnqp": qsoParty("TN", noDC),
        "tqp": qsoParty("TX", noDC, foreign: .prefix),
        "vaqp": qsoParty("VA", with: [ExchangeElementID.serial: .number]),
        "vtqp": qsoParty("VT", noDC),
        "warun": qsoParty("WA", noDC),
        "wiqp": qsoParty("WI", noDC, dx: "DX"),
    ]
}

/// A contact between this log and N1MM's form of it.
enum N1MMTranslation {
    /// What the log a contact goes to or comes from contributes.
    struct Context {
        let layout: N1MMLayout
        let log: ContestLog
        /// The Mac's name among N1MM stations, and in the log's own rows.
        let stationName: String
    }

    // MARK: From N1MM

    enum Unreadable: Error, Equatable {
        case id, time, call, band, mode
    }

    /// The row a contact from an N1MM station becomes. `previous` is the row
    /// already here under its id: what N1MM has no field for stays. `held` is
    /// how N1MM stations had it.
    static func row(_ contact: N1MMContact, previous: QSO?, held: N1MMContact? = nil,
                    in context: Context) throws(Unreadable) -> QSO {
        guard let id = contact.id else { throw .id }
        guard var time = contact.time else { throw .time }
        // A row of a county line is given a second of its own on the wire.
        if let previous, let held, held[.timestamp] == contact[.timestamp] { time = previous.timestampUTC }
        let call = contact[.call].trimmingCharacters(in: .whitespaces).uppercased()
        guard !call.isEmpty else { throw .call }
        let kHz = number(contact[.txFreq]).flatMap { $0 > 0 ? $0 : nil } ?? number(contact[.freq]) ?? 0
        guard let band = Band.wholeKHz(kHz).flatMap(Band.from(freqKHz:)) ?? band(token: contact[.band]) else { throw .band }
        let mode = contact[.mode].trimmingCharacters(in: .whitespaces).uppercased()
        guard !mode.isEmpty else { throw .mode }
        let raw = ["USB", "LSB", "PH"].contains(mode) ? "SSB" : mode

        var sent = previous?.sent ?? context.log.sentExchange.compactMapValues(\.first)
        // Where the station says it was. Not over a correction made here.
        if previous == nil || held.map({ $0[.roverLocation] != contact[.roverLocation] }) == true,
           let place = ownPlace(of: contact, in: context.log) {
            sent[ExchangeElementID.location] = place
        }
        sent[ExchangeElementID.rst] = contact[.sent]
        if let serial = Int(contact[.sentNumber]), serial > 0, sendsSerial(context) {
            sent[ExchangeElementID.serial] = String(serial)
        }
        var rcvd = previous?.rcvd ?? [:]
        rcvd[ExchangeElementID.rst] = contact[.received]
        for (element, field) in context.layout.received {
            let value = contact[field].trimmingCharacters(in: .whitespaces).uppercased()
            // As it was written here, if that is the same thing to N1MM.
            if let own = previous?.rcvd[element], theirs(own, element, field, call: call, in: context) == value { continue }
            // N1MM writes 0 for a number it has not got.
            // A check of 00 is one.
            rcvd[element] = field == .check ? String(repeating: "0", count: max(0, 2 - value.count)) + value
                : value == "0" ? "" : ours(value, element, call: call, in: context)
        }
        func text(_ field: N1MMContact.Field) -> String { contact[field].trimmingCharacters(in: .whitespaces) }
        if let region = context.layout.region {
            let ship = text(.exchange1).uppercased().wholeMatch(of: /R([1-3])/)
            if ship != nil || previous?.rcvd[region] != nil { rcvd[region] = ship.map { String($0.1) } }
        }
        if let member = context.layout.member {
            let number = text(member.number), power = text(member.power).uppercased()
            if theirs(member: previous?.rcvd[ExchangeElementID.member] ?? "") != (number.uppercased(), power) {
                rcvd[ExchangeElementID.member] = (number.isEmpty ? power : number).uppercased()
            }
        }
        var parks = previous?.theirPotaRefs, callbook = previous?.callbook
        if let kind = context.layout.park {
            let was = previous.map { theirs(park: $0, kind) } ?? (place: "", beside: "")
            let place = text(.exchange1).uppercased(), beside = text(.miscText).uppercased()
            let listed = Self.parks(kind == .besideState ? beside : place)
            if (kind == .besideState ? was.beside != beside : was.place != place) { parks = listed }
            if was.place != place, kind == .besideState || listed == nil { rcvd[ExchangeElementID.state] = place }
        }
        if let field = context.layout.callbookName, callbook?.name?.uppercased() ?? "" != text(field).uppercased() {
            callbook = callbook ?? .init(source: "N1MM")
            callbook?.name = text(field).isEmpty ? nil : text(field)
        }
        // N1MM does not say which park it is at, so a new contact is from this
        // log's, like the rest of what it sends. Not over what is here already.
        let myParks = previous == nil ? context.log.myPotaRefs : previous?.myPotaRefs
        var row = QSO(
            id: id, groupID: previous?.groupID ?? id, timestampUTC: time, call: call, band: band,
            modeClass: ModeClass.classify(rawMode: raw), rawMode: raw,
            freqKHz: Band.wholeKHz(kHz).flatMap { $0 > 0 ? $0 : nil }, sent: sent, rcvd: rcvd,
            myPotaRefs: myParks, theirPotaRefs: parks,
            posture: isTrue(contact[.isRunContact]) ? .run : .searchPounce,
            callbook: callbook, notes: previous?.notes)
        let comment = contact[.comment].trimmingCharacters(in: .whitespaces)
        if !comment.isEmpty, line(of: contact) == nil, context.layout.takesNotes { row.notes = comment }
        let who = contact[.operatorCall].trimmingCharacters(in: .whitespaces).uppercased()
        row.operatorCall = who.isEmpty ? nil : who
        row.loggedBy = previous?.loggedBy ?? contact[.station]
        row.transmitter = previous?.transmitter
        return row
    }

    /// Set for one row of a county-line contact, and the same for all of them:
    /// N1MM logs each county two seconds after the last, with the whole line
    /// ("JOH/WYA") as the comment.
    static func line(of contact: N1MMContact) -> String? {
        let comment = contact[.comment].trimmingCharacters(in: .whitespaces).uppercased()
        let parts = comment.split(separator: "/").map(String.init)
        return parts.count > 1 && parts.contains(contact[.exchange1].trimmingCharacters(in: .whitespaces).uppercased())
            ? comment : nil
    }

    /// The county or state the station sent: N1MM's rover location, which it
    /// fills in only for a rover, a mobile or an expedition (`docs/research/n1mm-station-network.md`). Nil where it
    /// is empty, or is not something an entrant in this contest sends.
    static func ownPlace(of contact: N1MMContact, in log: ContestLog) -> String? {
        let text = contact[.roverLocation].trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let contest = ContestCatalog.contest(id: log.partyID),
              let element = contest.exchange.first(where: { $0.id == ExchangeElementID.location }) else { return nil }
        let own = N1MMLayout.known[log.partyID]?.places?.ours(
            text.uppercased(), call: log.station.callsign.uppercased(), accepted: accepted(ExchangeElementID.location, in: contest)) ?? text
        for side in contest.sides where element.sentBy[side.id] != nil {
            if case .success(let place) = ContestEntryForm.validateSent(own, element: element, contest: contest, side: side.id) {
                return place
            }
        }
        return nil
    }

    static func isTrue(_ text: String) -> Bool { ["1", "-1", "TRUE"].contains(text.uppercased()) }

    private static func sendsSerial(_ context: Context) -> Bool {
        // N1MM numbers contacts whatever is sent: the number belongs in the
        // row only where this log's side sends one.
        guard let contest = ContestCatalog.contest(id: context.log.partyID) else {
            return context.layout.received[ExchangeElementID.serial] != nil
        }
        return contest.sentElements(for: context.log.sideID).contains { $0.kind == .serial }
    }

    static func number(_ text: String) -> Double? { Double(text.trimmingCharacters(in: .whitespaces)) }

    private static func band(token: String) -> Band? {
        number(token).flatMap { mhz in
            Band.allCases.first { number(N1MMContactBroadcast.bandToken($0)) == mhz }
        }
    }

    // MARK: To N1MM

    /// This row as N1MM stations are to hold it. `held` is what they hold
    /// now: its fields this app has no use for go back as they came.
    ///
    /// N1MM tells contacts apart by time, station and call, so the rows of one
    /// county-line contact cannot have one time: `offset` seconds are added.
    static func contact(_ row: QSO, held: N1MMContact?, offset: Int = 0,
                        scoring: N1MMContactBroadcast.RowScoring, in context: Context) -> N1MMContact {
        var out = held ?? fresh(row, in: context)
        // N1MM stores the points it is sent. This Mac says them of its own
        // contacts, and of another station's only once an edit changes what
        // they rest on.
        var isScoredHere = held.map { $0[.station] == context.stationName } ?? true
        let call = row.call.uppercased()
        let kHz = Double(row.freqKHz ?? row.band.defaultFreqKHz)
        out.id = row.id
        out[.timestamp] = N1MMTime.text(row.timestampUTC.addingTimeInterval(Double(offset)))
        if out[.call] != call || held == nil {
            let country = CTYTable.shared?.match(callsign: call)
            isScoredHere = true
            out[.call] = call
            out[.countryPrefix] = country?.entity.primaryPrefix ?? ""
            out[.continent] = country?.continent ?? ""
            out[.wpxPrefix] = WPXPrefix.of(call) ?? ""
            // N1MM fills in the zone whether or not it is exchanged, and
            // takes a contact from another station as it comes.
            if !context.layout.received.values.contains(.zone) { out[.zone] = String(country?.cqZone ?? 0) }
        }
        // The frequency to the kilohertz is all a row keeps: one that has not
        // moved stays as N1MM had it.
        if number(out[.freq]).flatMap(Band.wholeKHz) != Int(kHz) || held == nil {
            if held.map({ band(token: $0[.band]) != row.band }) ?? true { isScoredHere = true }
            out[.freq] = String(format: "%.2f", kHz)
            out[.txFreq] = out[.freq]
            out[.band] = number(N1MMContactBroadcast.bandToken(row.band)).map { String(format: "%.2f", $0) } ?? ""
        }
        let mode = N1MMContactBroadcast.mode(row)
        if ModeClass.classify(rawMode: out[.mode]) != row.modeClass || held == nil {
            isScoredHere = true
            out[.mode] = mode
        }
        out[.sent] = row.rstSent
        out[.received] = row.rstRcvd
        for (element, field) in context.layout.received {
            out[field] = theirs(row.rcvd[element] ?? "", element, field, call: call, in: context)
        }
        if let received = context.layout.repeated.lazy.compactMap({ row.rcvd[$0] }).first(where: { !$0.isEmpty }) {
            out[.exchange1] = received
        }
        if let region = context.layout.region.flatMap({ row.rcvd[$0] }), !region.isEmpty { out[.exchange1] = "R" + region }
        // N1MM numbers contacts where no number is exchanged too: that stays.
        if let serial = row.serialSent { out[.sentNumber] = String(serial) }
        if context.layout.takesNotes { out[.comment] = row.notes ?? held.flatMap(line(of:)) ?? "" }
        if let member = context.layout.member {
            (out[member.number], out[member.power]) = theirs(member: row.rcvd[ExchangeElementID.member] ?? "")
        }
        if let field = context.layout.callbookName { out[field] = row.callbook?.name?.uppercased() ?? "" }
        if context.layout.isCallRepeated { out[.miscText] = call }
        if let kind = context.layout.park {
            let (place, beside) = theirs(park: row, kind)
            out[.exchange1] = place
            out[.section] = place
            if kind == .besideState { out[.miscText] = beside }
        }
        if context.layout.isExchangeWhole, held == nil {
            let part = { (id: String) in row.rcvd[id]?.uppercased() ?? "" }
            out[.exchange1] = "\(part(ExchangeElementID.serial))\(part("precedence")) \(part("check")) \(part("section"))"
        }
        if let places = context.layout.places, context.layout.received[ExchangeElementID.location] == .exchange1 {
            let own = row.theirLoc.uppercased(), place = out[.exchange1]
            let isNumber = places.takesNumbers && Int(place) != nil
            if places.takesNumbers { out[.number] = isNumber ? place : "0" }
            switch places.section {
            case .same: out[.section] = isNumber ? "" : place
            case .empty: out[.section] = ""
            case .countedFor where held == nil: out[.section] = section(of: own, as: place, call: call, places, in: context)
            case .countedFor: break
            }
            if held == nil, places.isTypedKept { out[.miscText] = own }
        }
        if let who = row.operatorCall { out[.operatorCall] = who }
        if isScoredHere {
            out[.points] = String(scoring.points)
            let isSecond = switch context.layout.secondMultiplier {
            case .having(let element): row.rcvd[element]?.isEmpty == false
            case .lacking(let element): row.rcvd[element]?.isEmpty ?? true
            case .numbered(let element): row.rcvd[element]?.contains(where: \.isNumber) ?? false
            case .listed(let element, let sets):
                // `HI` is Hawaii or, from its own calls, the Dominican Republic.
                isCountry(row.rcvd[element]?.uppercased() ?? "", of: call) || sets.contains { set in
                    ContestCatalog.contest(id: context.log.partyID)?.tokenSet(id: set)?.acceptedTokens
                        .contains(row.rcvd[element]?.uppercased() ?? "") ?? false
                }
            case nil: false
            }
            out[.isMultiplier1] = scoring.isNewMultiplier && !isSecond ? "1" : "0"
            out[.isMultiplier2] = scoring.isNewMultiplier && isSecond ? "1" : "0"
        }
        return out
    }

    /// A bee or skeeter number has its field and a power another.
    private static func theirs(member: String) -> (String, String) {
        if case .member? = MemberExchange.parse(member) { (member.uppercased(), "") } else { ("", member.uppercased()) }
    }

    /// *Exchange1*, and *MiscText* where the park is there.
    private static func theirs(park row: QSO, _ kind: N1MMLayout.Park) -> (place: String, beside: String) {
        let state = row.rcvd[ExchangeElementID.state]?.uppercased() ?? ""
        let parks = (row.theirPotaRefs ?? []).map {
            // Without the subdivision a park may carry, `@US-TX`.
            $0.uppercased().prefix { $0 != "@" }.filter { $0 != "-" }
        }
        return kind == .besideState ? (state, parks.joined()) : (parks.first ?? state, "")
    }

    /// `US3051` → US-3051, and `CA0001CA0002` → two; nil for a state.
    private static func parks(_ text: String) -> [String]? {
        let one = #"([A-Z]{2})-?(\d{4,5})"#
        guard text.range(of: "^(\(one)[ ,]*)+$", options: .regularExpression) != nil else {
            // A program with another prefix, `9A` or `3DA`, alone in the box.
            return PotaRef.normalize(text.replacingOccurrences(of: #"^([A-Z0-9]{1,3}?)-?(\d{4,5})$"#, with: "$1-$2", options: .regularExpression))
                .map { [$0] }
        }
        return text.matches(of: /([A-Z]{2})-?([0-9]{4,5})/).map { "\($0.1)-\($0.2)" }
    }

    /// *Sect* for a place in *Exchange1*.
    private static func section(of own: String, as theirs: String, call: String, _ places: N1MMLayout.Places, in context: Context) -> String {
        if let section = places.countySections[own] { return section }
        if own == MultClass.dxToken || theirs == MultClass.dxToken { return places.dx }
        // A DXCC prefix: N1MM leaves it out.
        if isCountry(own, of: call) { return "" }
        let contest = ContestCatalog.contest(id: context.log.partyID)
        if let county = contest?.tokenSet(id: "counties")?.tokens.first(where: { $0.abbr == own }) { return county.group ?? "" }
        return accepted(ExchangeElementID.location, in: contest).union(MultClass.acceptedStateTokens).union(MultClass.canadianProvinces).contains(own) ? theirs : ""
    }

    /// Every token this log's contest lists for an element, whoever sends it.
    private static func accepted(_ element: String, in contest: ContestDefinition?) -> Set<String> {
        guard let contest, let element = contest.exchange.first(where: { $0.id == element }) else { return [] }
        return Set(element.sentBy.values.flatMap { $0.sets ?? [] })
            .reduce(into: []) { $0.formUnion(contest.tokenSet(id: $1)?.acceptedTokens ?? []) }
    }

    /// A received value as N1MM has it in `field`.
    private static func theirs(_ value: String, _ element: String, _ field: N1MMContact.Field, call: String, in context: Context) -> String {
        let value = value.trimmingCharacters(in: .whitespaces).uppercased()
        if [.number, .check, .zone].contains(field) { return Int(value).map(String.init) ?? (value.isEmpty ? "0" : value) }
        guard element == ExchangeElementID.location, let places = context.layout.places else { return value }
        switch places.foreign {
        case .prefix where value == MultClass.dxToken:
            return CTYTable.shared?.match(callsign: call)?.entity.primaryPrefix ?? value
        case .token where isCountry(value, of: call): return MultClass.dxToken
        default: return places.theirs(value, call: call)
        }
    }

    private static func ours(_ value: String, _ element: String, call: String, in context: Context) -> String {
        guard element == ExchangeElementID.location, let places = context.layout.places else { return value }
        let contest = ContestCatalog.contest(id: context.log.partyID)
        if places.foreign == .prefix, isCountry(value, of: call),
           contest?.exchange.first(where: { $0.id == element })?.sentBy.values.contains(where: { $0.sets?.contains("dxccPrefix") == true }) == false {
            return MultClass.dxToken
        }
        return places.ours(value, call: call, accepted: accepted(element, in: contest))
    }

    /// Whether a location is the DXCC prefix of the station that sent it: `PA`
    /// from the Netherlands, not from Pennsylvania.
    private static func isCountry(_ value: String, of call: String) -> Bool {
        CTYTable.shared?.match(callsign: call)?.entity.primaryPrefix == value
    }

    private static func fresh(_ row: QSO, in context: Context) -> N1MMContact {
        var out = N1MMContact()
        out[.contest] = context.layout.contest
        out[.stationPrefix] = context.log.station.callsign.uppercased()
        out[.sentNumber] = "0"
        out[.number] = "0"
        out[.check] = "0"
        out[.zone] = "0"
        out[.isMultiplier2] = "0"
        out[.isMultiplier3] = "0"
        out[.radio] = "1"
        out[.contestNumber] = "1"
        out[.run] = "1"
        out[.networkedNumber] = "0"
        out[.station] = context.stationName
        out[.radioInterfaced] = "0"
        out[.isRunContact] = row.posture == .run ? "1" : "0"
        out[.isClaimed] = "1"
        out[.operatorCall] = context.log.station.callsign.uppercased()
        return out
    }
}
