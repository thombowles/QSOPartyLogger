import Foundation

enum ContestFamily: String, Codable, CaseIterable, Sendable {
    case stateQSOParty, dx, domestic, fieldDay, sprint, qrp, vhf
    /// An always-on operating program rather than a scheduled contest — POTA.
    case program
    /// A log for operating a special event callsign — no sponsor, no score.
    /// Its own family, not `program`: the dashboard reads `program` as POTA.
    case specialEvent
}

/// The entry-row fields a contest asks for beyond its exchange — advisory
/// fields the operator fills per contact that are not sent or scored. POTA
/// has had all three since its first build, switched on by `potaProgram`;
/// declared here, any contest file can ask for them (spec 2026-12-03).
struct EntryRowTraits: Codable, Equatable, Sendable {
    /// A State field after the reports, offered from the log and the callbook.
    let state: Bool
    /// A free-text Notes field, reached by Tab.
    let notes: Bool
    /// Space walks the report fields rather than skipping the pre-filled 59.
    let reportsInSpaceCycle: Bool

    static let none = EntryRowTraits(state: false, notes: false, reportsInSpaceCycle: false)

    init(state: Bool = false, notes: Bool = false, reportsInSpaceCycle: Bool = false) {
        self.state = state
        self.notes = notes
        self.reportsInSpaceCycle = reportsInSpaceCycle
    }

    private enum CodingKeys: String, CodingKey { case state, notes, reportsInSpaceCycle }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            state: try c.decodeIfPresent(Bool.self, forKey: .state) ?? false,
            notes: try c.decodeIfPresent(Bool.self, forKey: .notes) ?? false,
            reportsInSpaceCycle: try c.decodeIfPresent(Bool.self, forKey: .reportsInSpaceCycle) ?? false
        )
    }
}

/// What a sponsor counts as one mode, where it is not one of `ModeClass`'s
/// three: Louisiana's "CW/Digital" is two of them together, and Mississippi's
/// "20m RTTY, 20m FT4/8" is one of them apart. The raw modes are matched
/// first, so a named mode can stand outside a class that is grouped too.
struct ModeGroup: Codable, Equatable, Sendable {
    /// The mode as dupe keys and multiplier scopes spell it.
    let id: String
    /// Column-width name for the sidebar's slots.
    let label: String
    let modeClasses: [ModeClass]
    let rawModes: [String]

    init(id: String, label: String, modeClasses: [ModeClass] = [], rawModes: [String] = []) {
        self.id = id
        self.label = label
        self.modeClasses = modeClasses
        self.rawModes = rawModes.map { $0.uppercased() }
    }

    private enum CodingKeys: String, CodingKey { case id, label, modeClasses, rawModes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), label: try c.decode(String.self, forKey: .label),
                  modeClasses: try c.decodeIfPresent([ModeClass].self, forKey: .modeClasses) ?? [],
                  rawModes: try c.decodeIfPresent([String].self, forKey: .rawModes) ?? [])
    }
}

extension [ModeGroup] {
    /// The one mode a contact counts in: the group that names its raw mode,
    /// else the group that holds its class, else the class itself — which is
    /// every contest that declares no groups.
    func modeID(_ modeClass: ModeClass, rawMode: String = "") -> String {
        if isEmpty { return modeClass.rawValue }
        let raw = rawMode.uppercased()
        return (first { $0.rawModes.contains(raw) } ?? first { $0.modeClasses.contains(modeClass) })?.id ?? modeClass.rawValue
    }

    /// Every mode a contest running `classes` counts, once each, as the
    /// sidebar's columns name them.
    func modes(in classes: [ModeClass]) -> [(id: String, label: String)] {
        var out: [(id: String, label: String)] = []
        for cls in classes {
            let named = filter { g in !g.rawModes.isEmpty && g.rawModes.contains { ModeClass.classify(rawMode: $0) == cls } }
            let own = first { $0.modeClasses.contains(cls) }.map { (id: $0.id, label: $0.label) } ?? (id: cls.rawValue, label: cls.shortLabel)
            for mode in named.map({ (id: $0.id, label: $0.label) }) + [own] where !out.contains(where: { $0.id == mode.id }) { out.append(mode) }
        }
        return out
    }
}

/// When a second contact with the same station is a dupe.
struct DupeRule: Codable, Equatable, Sendable {
    enum Scope: String, Codable, Sendable { case contest, band, bandMode }
    let scope: Scope
    /// A station worked from (or in) a different location is a new contact —
    /// a mobile changing county. Every party; no DX contest.
    let locationSensitive: Bool
    /// The UTC day joins the key: a station worked yesterday is new today.
    /// POTA (spec 2026-08-25 decision 9); no party sets it.
    let utcDay: Bool
    /// The own-park set joins the key: a rove to a new park resets dupes,
    /// POTA's per-activation scoring. No party sets it.
    let perMyPark: Bool
    /// The worked station's park set joins the key: a rover met again from
    /// another park is a new contact ("once per band per mode per park").
    let perTheirPark: Bool
    /// Each digital mode is its own contact ("Each mode (FT8, FT4, RTTY,
    /// etc.) counts as a separate contact"): the raw mode joins the key on a
    /// digital row. Phone and CW rows are keyed by class, as everywhere.
    let digitalByMode: Bool
    /// What the sponsor counts as one mode, where it is not the three
    /// classes. Read by the dupe key and by every per-mode multiplier alike
    /// (`ContestDefinition.modeGroups`). Empty = the classes.
    let modeGroups: [ModeGroup]

    init(scope: Scope, locationSensitive: Bool = false,
         utcDay: Bool = false, perMyPark: Bool = false,
         perTheirPark: Bool = false, digitalByMode: Bool = false, modeGroups: [ModeGroup] = []) {
        self.scope = scope
        self.locationSensitive = locationSensitive
        self.utcDay = utcDay
        self.perMyPark = perMyPark
        self.perTheirPark = perTheirPark
        self.digitalByMode = digitalByMode
        self.modeGroups = modeGroups
    }

    private enum CodingKeys: String, CodingKey {
        case scope, locationSensitive, utcDay, perMyPark, perTheirPark, digitalByMode, modeGroups
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(scope: try c.decode(Scope.self, forKey: .scope),
                  locationSensitive: try c.decodeIfPresent(Bool.self, forKey: .locationSensitive) ?? false,
                  utcDay: try c.decodeIfPresent(Bool.self, forKey: .utcDay) ?? false,
                  perMyPark: try c.decodeIfPresent(Bool.self, forKey: .perMyPark) ?? false,
                  perTheirPark: try c.decodeIfPresent(Bool.self, forKey: .perTheirPark) ?? false,
                  digitalByMode: try c.decodeIfPresent(Bool.self, forKey: .digitalByMode) ?? false,
                  modeGroups: try c.decodeIfPresent([ModeGroup].self, forKey: .modeGroups) ?? [])
    }

    /// Today's `DupeChecker` key: band × mode class + both locations.
    static let partyDefault = DupeRule(scope: .bandMode, locationSensitive: true)
}

/// A maximum-operating-time rule (SS 24 of 30 h; WPX single-op 36 of 48 h).
struct OperatingTimeRule: Codable, Equatable, Sendable {
    let maxMinutes: Int
    let minOffMinutes: Int
    /// Category axis → value the rule applies to; nil = every entrant.
    let appliesTo: [String: String]?
    /// How many breaks are credited as off time: the longest this many, the
    /// earlier of two equal ones first; every other break is time on the
    /// air. The ARRL RTTY Roundup: "The log checking software will count the
    /// 2 longest breaks in your log and use those as the 2 off-times.
    /// Additional breaks, and breaks shorter than 30 minutes are ignored."
    /// Nil = every break of `minOffMinutes` or more is off time, as before.
    let maxOffPeriods: Int?

    init(maxMinutes: Int, minOffMinutes: Int, appliesTo: [String: String]? = nil, maxOffPeriods: Int? = nil) {
        self.maxMinutes = maxMinutes
        self.minOffMinutes = minOffMinutes
        self.appliesTo = appliesTo
        self.maxOffPeriods = maxOffPeriods
    }

    func applies(to category: [String: String]) -> Bool {
        (appliesTo ?? [:]).allSatisfy { category[$0.key] == $0.value }
    }
}

/// Which bands earn credit, where a contest says more than a list. Such a
/// contact stays in the log and in the Cabrillo file, and scores nothing.
struct BandCredit: Codable, Equatable, Sendable {
    /// A contact on a band outside the contest's list earns nothing (Field
    /// Day: "No Field Day activity is permitted on the 60-, 30-, 17- or
    /// 12-Meter HF Bands").
    let contestBandsOnly: Bool
    /// A single-band entry (`CATEGORY-BAND`) scores that band alone (ARRL DX:
    /// "Only contacts from the band of entry are counted towards the final
    /// score").
    let entryBandOnly: Bool
    /// Band → the raw modes that earn credit on it; a band not named is open
    /// to every mode the contest runs.
    let rawModes: [String: [String]]

    static let all = BandCredit()

    init(contestBandsOnly: Bool = false, entryBandOnly: Bool = false, rawModes: [String: [String]] = [:]) {
        self.contestBandsOnly = contestBandsOnly
        self.entryBandOnly = entryBandOnly
        self.rawModes = rawModes.mapValues { $0.map { $0.uppercased() } }
    }

    private enum CodingKeys: String, CodingKey { case contestBandsOnly, entryBandOnly, rawModes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(contestBandsOnly: try c.decodeIfPresent(Bool.self, forKey: .contestBandsOnly) ?? false,
                  entryBandOnly: try c.decodeIfPresent(Bool.self, forKey: .entryBandOnly) ?? false,
                  rawModes: try c.decodeIfPresent([String: [String]].self, forKey: .rawModes) ?? [:])
    }

    func credits(_ band: Band, rawMode: String, bands: [Band], entryBand: String?) -> Bool {
        if let open = rawModes[band.rawValue], !open.contains(rawMode.uppercased()) { return false }
        if contestBandsOnly, !bands.contains(band) { return false }
        guard entryBandOnly, let entry = entryBand?.trimmingCharacters(in: .whitespaces).uppercased(),
              !entry.isEmpty, entry != "ALL" else { return true }
        return band.rawValue.uppercased() == entry
    }
}

/// The Cabrillo category values a contest admits per axis; nil = the full enum.
struct Categories: Codable, Equatable, Sendable {
    let `operator`: [String]?
    let assisted: [String]?
    let power: [String]?
    let band: [String]?
    let mode: [String]?
    let transmitter: [String]?
    let station: [String]?
    let overlay: [String]?
    let time: [String]?

    init(operator: [String]? = nil, assisted: [String]? = nil, power: [String]? = nil, band: [String]? = nil,
         mode: [String]? = nil, transmitter: [String]? = nil, station: [String]? = nil,
         overlay: [String]? = nil, time: [String]? = nil) {
        self.operator = `operator`
        self.assisted = assisted
        self.power = power
        self.band = band
        self.mode = mode
        self.transmitter = transmitter
        self.station = station
        self.overlay = overlay
        self.time = time
    }

    static let all = Categories()

    var allowedOperators: [String] { `operator` ?? StationProfile.CategoryOperator.allCases.map(\.rawValue) }
    var allowedAssisted: [String] { assisted ?? StationProfile.CategoryAssisted.allCases.map(\.rawValue) }
    var allowedPowers: [String] { power ?? StationProfile.CategoryPower.allCases.map(\.rawValue) }
    var allowedStations: [String] { station ?? StationProfile.CategoryStation.allCases.map(\.rawValue) }
    var allowedTransmitters: [String] { transmitter ?? StationProfile.CategoryTransmitter.allCases.map(\.rawValue) }
    /// Every band the WWROF header spec lists is not useful here; a contest
    /// that admits single-band entries lists them, others get `ALL`.
    var allowedBands: [String] { band ?? ["ALL"] }
    var allowedOverlays: [String] { overlay ?? [] }
    var allowedTimes: [String] { time ?? [] }
}

/// The Cabrillo header and QSO-line shape: the `CONTEST:` name, where the
/// `LOCATION:` token comes from, whether the QSO line carries a transmitter
/// column, how serials run, and a pinned `CATEGORY-MODE:`.
struct CabrilloSpec: Codable, Equatable, Sendable {
    enum Location: String, Codable, Sendable { case state, section, entrantToken }
    enum SerialSequence: String, Codable, Sendable { case contest, perBand }

    let contest: String
    let location: Location
    let transmitterColumn: Bool
    let serialSequence: SerialSequence
    /// Pins `CATEGORY-MODE:` (Field Day: MIXED); nil = derived from the rows.
    let categoryMode: String?
    /// The `LOCATION:` token for an entrant on the first-listed side, where a
    /// contest names one for everybody inside (a party's primary state —
    /// `MyLocation.entrantToken` today). Nil: use the entrant's own sent
    /// location, resolved to its group/state.
    let homeLocation: String?
    /// Write a report column in the QSO line even where the exchange declares
    /// no `rst`, `serial` or `name` element — the generic Cabrillo template's
    /// slot, filled with the row's report or the mode's default (599 / 59).
    /// `PartyLowering` sets it for the four parties whose exchange has none of
    /// the three (MDC, IDQP, NCQP, WIQP), which is what their logs have always
    /// carried; Field Day (class + section) leaves it false. Default false.
    let reportColumn: Bool
    /// Whether the app offers a Cabrillo file for this contest at all. POTA
    /// has no Cabrillo submission; `contest` stays non-empty because the
    /// validator (and ADIF's `contest_id`) still want a name. Default true.
    let submittable: Bool
    /// `.state` only: an entrant on the first-listed side writes the
    /// location token they sent — on their first contact, else in their
    /// location setting — where `homeLocation` would go. NYQP's county:
    /// "For fixed stations in New York, use your NYQP-approved three-letter
    /// county abbreviation." ADIF's `my_state` still reads `homeLocation`,
    /// which is why this is a switch beside `.state` rather than
    /// `.entrantToken`. Default false.
    let homeSideWritesSentToken: Bool
    /// Leave out of the QSO lines every row in a raw mode the contest bars by
    /// name (`ContestDefinition.barredRawModes`, matched as the engine matches
    /// it), and derive an unpinned `CATEGORY-MODE:` from the rows that remain.
    /// For a sponsor who wants such contacts out of the log, not merely
    /// unscored: "DO NOT INCLUDE FT-8/4 QSOS in the regular Cabrillo log"
    /// (NCQP). ADIF keeps every row: it is the station's record, not the
    /// submission. Default false: every row is written.
    let omitsExcludedRawModes: Bool
    /// Whether a `callEcho` element writes a column of its own in the QSO
    /// line. Sweepstakes says the call inside the exchange on the air — "Your
    /// call sign must be included in the exchange transmitted to the other
    /// station" — but its log line carries each call once, in the call column
    /// every QSO line already has: `W1AW 1 M 38 CT K8MM 1 Q 92 MI`. False
    /// keeps the element for the entry row and the messages and leaves it out
    /// of the file. Default true: the element is written, as before.
    let callEchoColumn: Bool
    /// The id of a sent exchange element to write as an `X-EXCHANGE:` header
    /// line, after `NAME:` — Winter Field Day's "The main body must follow
    /// this format or we will reject your log", whose example carries
    /// `X-EXCHANGE: 3O`, the entrant's class. The line is left out while the
    /// log has no value for the element. Default nil: no line.
    let exchangeHeader: String?
    /// End the file `END-OF-LOG: ` — with a space — where the sponsor asks
    /// for one: Winter Field Day's "END-OF-LOG: (add a space after the
    /// colon)". Default false: `END-OF-LOG:`.
    let endOfLogSpace: Bool

    init(contest: String, location: Location, transmitterColumn: Bool = false,
         serialSequence: SerialSequence = .contest, categoryMode: String? = nil,
         homeLocation: String? = nil, reportColumn: Bool = false,
         submittable: Bool = true, homeSideWritesSentToken: Bool = false,
         omitsExcludedRawModes: Bool = false, callEchoColumn: Bool = true,
         exchangeHeader: String? = nil, endOfLogSpace: Bool = false) {
        self.contest = contest
        self.location = location
        self.transmitterColumn = transmitterColumn
        self.serialSequence = serialSequence
        self.categoryMode = categoryMode
        self.homeLocation = homeLocation
        self.reportColumn = reportColumn
        self.submittable = submittable
        self.homeSideWritesSentToken = homeSideWritesSentToken
        self.omitsExcludedRawModes = omitsExcludedRawModes
        self.callEchoColumn = callEchoColumn
        self.exchangeHeader = exchangeHeader
        self.endOfLogSpace = endOfLogSpace
    }

    private enum CodingKeys: String, CodingKey {
        case contest, location, transmitterColumn, serialSequence, categoryMode, homeLocation, reportColumn
        case submittable, homeSideWritesSentToken, omitsExcludedRawModes, callEchoColumn
        case exchangeHeader, endOfLogSpace
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(contest: try c.decode(String.self, forKey: .contest),
                  location: try c.decode(Location.self, forKey: .location),
                  transmitterColumn: try c.decodeIfPresent(Bool.self, forKey: .transmitterColumn) ?? false,
                  serialSequence: try c.decodeIfPresent(SerialSequence.self, forKey: .serialSequence) ?? .contest,
                  categoryMode: try c.decodeIfPresent(String.self, forKey: .categoryMode),
                  homeLocation: try c.decodeIfPresent(String.self, forKey: .homeLocation),
                  reportColumn: try c.decodeIfPresent(Bool.self, forKey: .reportColumn) ?? false,
                  submittable: try c.decodeIfPresent(Bool.self, forKey: .submittable) ?? true,
                  homeSideWritesSentToken: try c.decodeIfPresent(Bool.self, forKey: .homeSideWritesSentToken) ?? false,
                  omitsExcludedRawModes: try c.decodeIfPresent(Bool.self, forKey: .omitsExcludedRawModes) ?? false,
                  callEchoColumn: try c.decodeIfPresent(Bool.self, forKey: .callEchoColumn) ?? true,
                  exchangeHeader: try c.decodeIfPresent(String.self, forKey: .exchangeHeader),
                  endOfLogSpace: try c.decodeIfPresent(Bool.self, forKey: .endOfLogSpace) ?? false)
    }
}

/// Final-score factors and self-declared items: `factor(points × mults) + bonuses`.
struct ScoreFactors: Codable, Equatable, Sendable {
    struct Objective: Codable, Equatable, Sendable {
        let id: String
        let label: String
        /// Winter Field Day: the factor is 1 + the sum of the selected `om`s.
        let om: Int
    }
    struct DeclaredBonus: Codable, Equatable, Sendable {
        struct PerCount: Codable, Equatable, Sendable {
            let label: String
            let max: Int
            /// Entry class letter → a lower most for that class (Field Day:
            /// a Class B station has two operators at most).
            let maxByClass: [String: Int]?
            /// No more than the transmitters the class states: 3A claims
            /// emergency power for three.
            let heldToTransmitters: Bool?

            init(label: String, max: Int, maxByClass: [String: Int]? = nil, heldToTransmitters: Bool? = nil) {
                self.label = label
                self.max = max
                self.maxByClass = maxByClass
                self.heldToTransmitters = heldToTransmitters
            }
        }
        let id: String
        let label: String
        let points: Int
        /// Field Day's "100 per transmitter, up to 20": points × count ≤ max.
        let perCount: PerCount?
        /// QSO points each is worth as well, counted before the multipliers:
        /// contacts that earn points and cannot be in this log as what they
        /// are (Field Day's GOTA station, on its own callsign). Default 0.
        let qsoPoints: Int
        /// Entry class letters that may claim it; nil = every class.
        let classes: [String]?

        init(id: String, label: String, points: Int, perCount: PerCount? = nil, qsoPoints: Int = 0, classes: [String]? = nil) {
            self.id = id
            self.label = label
            self.points = points
            self.perCount = perCount
            self.qsoPoints = qsoPoints
            self.classes = classes
        }

        private enum CodingKeys: String, CodingKey { case id, label, points, perCount, qsoPoints, classes }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(id: try c.decode(String.self, forKey: .id), label: try c.decode(String.self, forKey: .label),
                      points: try c.decode(Int.self, forKey: .points),
                      perCount: try c.decodeIfPresent(PerCount.self, forKey: .perCount),
                      qsoPoints: try c.decodeIfPresent(Int.self, forKey: .qsoPoints) ?? 0,
                      classes: try c.decodeIfPresent([String].self, forKey: .classes))
        }

        /// The most an entry of `entryClass` ("3A") may claim; 0 where its
        /// class may not claim it at all. Nothing is held back while no
        /// class has been given.
        func most(entryClass: String) -> Int {
            let most = perCount?.max ?? 1
            guard let letter = entryClass.last.map({ String($0).uppercased() }) else { return most }
            if let classes, !classes.contains(letter) { return 0 }
            let transmitters = perCount?.heldToTransmitters == true ? Int(entryClass.prefix { $0.isNumber }) : nil
            return min(most, perCount?.maxByClass?[letter] ?? most, transmitters ?? most)
        }
    }

    let power: [String: ScoreFactor]?
    /// Power as a multiplier that is **added to** the multiplier count rather
    /// than scaling the score: "total QSO points X (power multiplier + …
    /// parks worked multiplier + …)". Power category → what it adds.
    let powerAddend: [String: Int]?
    let station: [String: ScoreFactor]?
    let entryClasses: [PartyDefinition.EntryClass]
    let objectives: [Objective]
    let declaredBonuses: [DeclaredBonus]

    init(power: [String: ScoreFactor]? = nil, station: [String: ScoreFactor]? = nil,
         entryClasses: [PartyDefinition.EntryClass] = [], objectives: [Objective] = [],
         declaredBonuses: [DeclaredBonus] = [], powerAddend: [String: Int]? = nil) {
        self.power = power
        self.powerAddend = powerAddend
        self.station = station
        self.entryClasses = entryClasses
        self.objectives = objectives
        self.declaredBonuses = declaredBonuses
    }

    private enum CodingKeys: String, CodingKey { case power, powerAddend, station, entryClasses, objectives, declaredBonuses }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(power: try c.decodeIfPresent([String: ScoreFactor].self, forKey: .power),
                  station: try c.decodeIfPresent([String: ScoreFactor].self, forKey: .station),
                  entryClasses: try c.decodeIfPresent([PartyDefinition.EntryClass].self, forKey: .entryClasses) ?? [],
                  objectives: try c.decodeIfPresent([Objective].self, forKey: .objectives) ?? [],
                  declaredBonuses: try c.decodeIfPresent([DeclaredBonus].self, forKey: .declaredBonuses) ?? [],
                  powerAddend: try c.decodeIfPresent([String: Int].self, forKey: .powerAddend))
    }
}

/// Parks as a contest's currency: which parks count, what working one and
/// activating one are worth, and what must be true of a contact for it to
/// count at all. Parks live in `QSO.myPotaRefs` / `theirPotaRefs`, not in the
/// exchange, and a row may name several of each — so they are read here and
/// not through a `Resolver`.
///
/// A contact counts only when a listed park is at one end of it: an activator
/// in one may work anybody, everybody else works the activators.
struct ParkRules: Codable, Equatable, Sendable {
    struct Bonus: Codable, Equatable, Sendable, Identifiable {
        enum Kind: String, Codable, Sendable {
            /// `count` or more listed parks activated.
            case parksActivated
            /// One station worked from `count` or more different listed parks.
            case sameCallParks
        }
        let id: String
        let label: String
        let kind: Kind
        let count: Int
        /// Paid once, however far past `count` the log goes.
        let points: Int
    }

    /// The token set that lists the parks, by reference (`US-3051`).
    let set: String
    /// The multiplier class a listed park worked is credited to.
    let workedClass: String
    /// The class a listed park activated is credited to; nil where activating
    /// one is worth no multiplier.
    let activatedClass: String?
    /// Counting contacts from one park within one UTC day that make it activated.
    let activationMinQSOs: Int
    let bonuses: [Bonus]

    init(set: String, workedClass: String, activatedClass: String? = nil,
         activationMinQSOs: Int = 1, bonuses: [Bonus] = []) {
        self.set = set
        self.workedClass = workedClass
        self.activatedClass = activatedClass
        self.activationMinQSOs = activationMinQSOs
        self.bonuses = bonuses
    }

    private enum CodingKeys: String, CodingKey { case set, workedClass, activatedClass, activationMinQSOs, bonuses }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(set: try c.decode(String.self, forKey: .set),
                  workedClass: try c.decode(String.self, forKey: .workedClass),
                  activatedClass: try c.decodeIfPresent(String.self, forKey: .activatedClass),
                  activationMinQSOs: try c.decodeIfPresent(Int.self, forKey: .activationMinQSOs) ?? 1,
                  bonuses: try c.decodeIfPresent([Bonus].self, forKey: .bonuses) ?? [])
    }

    /// A reference without its `@subdivision`: `US-4239@US-MI` is the park US-4239.
    static func park(_ ref: String) -> String {
        String(ref.split(separator: "@", maxSplits: 1).first ?? "").trimmingCharacters(in: .whitespaces).uppercased()
    }

    /// The listed parks among `refs`.
    static func listed(_ refs: [String]?, in roster: Set<String>) -> Set<String> {
        Set((refs ?? []).map(park)).intersection(roster)
    }
}

/// A multiplier a side earns by operating from a token of `classID`'s roster
/// — today's `ActivatedCountyMultiplier`, generalised to any class.
struct ActivatedRule: Codable, Equatable, Sendable {
    let classID: String
    let minCount: Int
    let countUnit: PartyDefinition.ActivatedCountyMultiplier.CountUnit
    let countScope: CountScope
    let categories: [StationProfile.CategoryStation]
    let notOtherwiseWorked: Bool
}

/// Per-side multiplier arithmetic beyond the classes themselves.
struct SideRules: Codable, Equatable, Sendable {
    struct Granted: Codable, Equatable, Sendable {
        let classID: String
        let value: String
    }
    let maxScoredMultipliers: Int?
    let multiplierFloor: Int
    let granted: [Granted]
    let activated: ActivatedRule?

    init(maxScoredMultipliers: Int? = nil, multiplierFloor: Int = 0, granted: [Granted] = [], activated: ActivatedRule? = nil) {
        self.maxScoredMultipliers = maxScoredMultipliers
        self.multiplierFloor = multiplierFloor
        self.granted = granted
        self.activated = activated
    }

    private enum CodingKeys: String, CodingKey { case maxScoredMultipliers, multiplierFloor, granted, activated }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(maxScoredMultipliers: try c.decodeIfPresent(Int.self, forKey: .maxScoredMultipliers),
                  multiplierFloor: try c.decodeIfPresent(Int.self, forKey: .multiplierFloor) ?? 0,
                  granted: try c.decodeIfPresent([Granted].self, forKey: .granted) ?? [],
                  activated: try c.decodeIfPresent(ActivatedRule.self, forKey: .activated))
    }

    static let none = SideRules()
}

/// Feeds and features that ride with a contest.
struct ContestSources: Codable, Equatable, Sendable {
    let hubSpots: HubSpotSource?
    let callHistory: CallHistorySource?
    let oneByOne: PartyDefinition.OneByOneConfig?
    let combines: [String]

    init(hubSpots: HubSpotSource? = nil, callHistory: CallHistorySource? = nil,
         oneByOne: PartyDefinition.OneByOneConfig? = nil, combines: [String] = []) {
        self.hubSpots = hubSpots
        self.callHistory = callHistory
        self.oneByOne = oneByOne
        self.combines = combines
    }

    private enum CodingKeys: String, CodingKey { case hubSpots, callHistory, oneByOne, combines }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(hubSpots: try c.decodeIfPresent(HubSpotSource.self, forKey: .hubSpots),
                  callHistory: try c.decodeIfPresent(CallHistorySource.self, forKey: .callHistory),
                  oneByOne: try c.decodeIfPresent(PartyDefinition.OneByOneConfig.self, forKey: .oneByOne),
                  combines: try c.decodeIfPresent([String].self, forKey: .combines) ?? [])
    }

    static let none = ContestSources()
}
