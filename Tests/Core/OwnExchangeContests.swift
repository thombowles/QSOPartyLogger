import Foundation
@testable import QSOPartyLogger

/// Contests that are their own exchange spec, built in the test — the shapes
/// the log table, the edit sheet, the score sidebar and the exporters must
/// serve. They follow the ARRL contests' outlines (a two-sided DX contest, a
/// one-band contest whose sides send different things, a section contest, a
/// Sweepstakes exchange, a Field Day exchange with score factors), but no
/// bundled contest is read and none of these is a sponsor's rule: names,
/// points and bonuses are invented, so nothing here pins a rule.
enum OwnExchangeContests {

    /// North America by continent, everyone else after it — sides the CTY
    /// table decides from a callsign (`ContestEntryFormTests`).
    static let twoSides = [
        Side(id: "na", label: "W/VE", predicate: .init(kind: .continentIn, continents: ["NA"]),
             workedPredicate: .init(kind: .continentIn, continents: ["NA"])),
        Side(id: "dx", label: "DX", predicate: .always, workedPredicate: .always),
    ]
    static let oneSide = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]

    /// The DX shape: W/VE send a report and a state or province and work only
    /// DX; DX sends a report and its power and works only W/VE. W/VE count
    /// DXCC entities per band; DX counts states and provinces per band.
    static func dx() throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-dx", name: "Test DX Contest", family: .dx, bands: [.m40, .m20, .m15], modeClasses: [.cw],
            sides: twoSides,
            exchange: [
                ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
                ExchangeElement(id: "qth", kind: .token, label: "State/Prov", shortLabel: "QTH",
                                sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
                ExchangeElement(id: "power", kind: .power, sentBy: ["dx": .init()], fixed: true),
            ],
            multipliers: [
                MultiplierClass(id: "country", term: "DXCC entity", termPlural: "DXCC entities",
                                resolvers: [Resolver(kind: .dxccEntity, from: .callsign, list: .arrl)],
                                counting: ["na": .perBand]),
                MultiplierClass(id: "state", term: "state",
                                resolvers: [Resolver(kind: .receivedToken, element: "qth", set: "usStates")],
                                counting: ["dx": .perBand], roster: "usStates"),
                MultiplierClass(id: "province", term: "province",
                                resolvers: [Resolver(kind: .receivedToken, element: "qth", set: "provinces")],
                                counting: ["dx": .perBand], roster: "provinces"),
            ],
            points: [PointRule(points: 3)], dupe: DupeRule(scope: .band),
            pairing: ["na": ["dx"], "dx": ["na"]],
            cabrillo: CabrilloSpec(contest: "TEST-DX-CW", location: .section))
        try c.validate()
        return c
    }

    /// The 10-Meter shape: one band, everyone works everyone; North America
    /// sends a report and a state or province, the rest a report and a
    /// number; states count once per mode.
    static func tenMeter() throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-10m", name: "Test 10-Meter Contest", family: .dx, bands: [.m10], modeClasses: [.cw, .phone],
            sides: twoSides,
            exchange: [
                ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
                ExchangeElement(id: "serial", kind: .serial, sentBy: ["dx": .init()]),
                ExchangeElement(id: "qth", kind: .token, label: "State/Prov", shortLabel: "QTH",
                                sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
            ],
            multipliers: [
                MultiplierClass(id: "state", term: "state",
                                resolvers: [Resolver(kind: .receivedToken, element: "qth", set: "usStates")],
                                counting: ["na": .perMode, "dx": .perMode], roster: "usStates"),
            ],
            points: [PointRule(points: 2)], dupe: DupeRule(scope: .bandMode),
            cabrillo: CabrilloSpec(contest: "TEST-10", location: .state))
        try c.validate()
        return c
    }

    /// The 160-Meter shape: one band; W/VE send a report and their section,
    /// DX a report alone; sections count once.
    static func oneSixty() throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-160", name: "Test 160-Meter Contest", family: .dx, bands: [.m160], modeClasses: [.cw],
            sides: twoSides,
            exchange: [
                ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
                ExchangeElement(id: "sect", kind: .token, label: "Section", shortLabel: "Sec",
                                sentBy: ["na": .init(sets: ["sections"])], fixed: true, cabrilloWidth: 3),
            ],
            multipliers: [
                MultiplierClass(id: "section", term: "section",
                                resolvers: [Resolver(kind: .receivedToken, element: "sect", set: "sections")],
                                counting: ["na": .once, "dx": .once], roster: "sections"),
            ],
            points: [PointRule(points: 2)], dupe: DupeRule(scope: .contest),
            cabrillo: CabrilloSpec(contest: "TEST-160", location: .section))
        try c.validate()
        return c
    }

    /// The Sweepstakes shape: number, precedence, the call echoed, check,
    /// section — no report. Sections count once.
    static func sweepstakes() throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-ss", name: "Test Sweepstakes", family: .domestic, bands: [.m80, .m40, .m20], modeClasses: [.cw],
            sides: oneSide,
            exchange: [
                ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()], cabrilloWidth: 4),
                ExchangeElement(id: "prec", kind: .precedence, sentBy: ["all": .init()], fixed: true,
                                derived: .init(kind: "categoryTable", table: [
                                    .init(when: ["power": "QRP"], value: "Q"),
                                    .init(when: ["power": "LOW"], value: "A"),
                                    .init(when: [:], value: "B"),
                                ]),
                                letters: ["Q", "A", "B", "U", "M", "S"]),
                ExchangeElement(id: "call", kind: .callEcho, sentBy: ["all": .init()]),
                ExchangeElement(id: "check", kind: .check, sentBy: ["all": .init()], fixed: true),
                ExchangeElement(id: "section", kind: .token, label: "Section", shortLabel: "Sec",
                                sentBy: ["all": .init(sets: ["sections"])], fixed: true, cabrilloWidth: 3),
            ],
            multipliers: [
                MultiplierClass(id: "section", term: "section",
                                resolvers: [Resolver(kind: .receivedToken, element: "section", set: "sections")],
                                counting: ["all": .once], roster: "sections"),
            ],
            points: [PointRule(points: 2)], dupe: DupeRule(scope: .contest),
            cabrillo: CabrilloSpec(contest: "TEST-SS-CW", location: .section))
        try c.validate()
        return c
    }

    /// The Field Day shape: a class and a section, no report, no multiplier
    /// class — a power factor, objectives and declared bonuses instead.
    static func fieldDay() throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-fd", name: "Test Field Day", family: .fieldDay, bands: [.m40, .m20], modeClasses: [.cw, .phone],
            sides: oneSide,
            exchange: [
                ExchangeElement(id: "class", kind: .classToken, sentBy: ["all": .init()], fixed: true,
                                cabrilloWidth: 3, letters: ["A", "B", "C", "D", "E", "F", "H", "I", "O", "M"], minNumber: 1),
                ExchangeElement(id: "section", kind: .token, label: "Section", shortLabel: "Sec",
                                sentBy: ["all": .init(sets: ["sections"])], fixed: true, cabrilloWidth: 3),
            ],
            multipliers: [],
            points: [PointRule(when: [PointCondition(modeClass: [.cw])], points: 2), PointRule(points: 1)],
            dupe: DupeRule(scope: .bandMode),
            // No multiplier class: the floor keeps the product from being zero.
            sideRules: ["all": SideRules(multiplierFloor: 1)],
            scoreFactors: ScoreFactors(
                power: ["QRP": 5, "LOW": 2, "HIGH": 1],
                objectives: [.init(id: "away", label: "Away from home", om: 1),
                             .init(id: "antennas", label: "Multiple antennas", om: 1)],
                declaredBonuses: [
                    .init(id: "emergency", label: "Emergency power", points: 100,
                          perCount: .init(label: "transmitter", max: 20)),
                    .init(id: "media", label: "Media publicity", points: 100, perCount: nil),
                ]),
            cabrillo: CabrilloSpec(contest: "TEST-FD", location: .section, categoryMode: "MIXED"))
        try c.validate()
        return c
    }

    /// A report-only contest — POTA's and a special event's shape.
    static func reportOnly() throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-report", name: "Test Report Only", family: .program, bands: Band.allCases,
            modeClasses: ModeClass.allCases, sides: oneSide,
            exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])],
            multipliers: [], points: [PointRule(points: 0)], dupe: DupeRule(scope: .bandMode),
            cabrillo: CabrilloSpec(contest: "TEST-REPORT", location: .state, submittable: false))
        try c.validate()
        return c
    }

    // MARK: Logs and rows

    static let start = Date(timeIntervalSince1970: 1_795_824_120)   // 2026-11-28 00:02:00Z

    static func log(_ contest: ContestDefinition, call: String = "KE5CW", side: String,
                    sent: [String: [String]] = [:], power: StationProfile.CategoryPower = .high,
                    rows: [QSO] = []) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = call
        log.station.name = "Tom Bowles"
        log.station.categoryPower = power
        log.sideID = side
        log.sentExchange = sent
        log.qsos = rows
        return log
    }

    /// A row `minute` minutes into the contest.
    static func row(_ call: String, minute: Int = 0, band: Band = .m20, mode: String = "CW", kHz: Int? = 14042,
                    sent: [String: String], rcvd: [String: String]) -> QSO {
        QSO(timestampUTC: start.addingTimeInterval(TimeInterval(minute) * 60), call: call, band: band,
            modeClass: ModeClass.classify(rawMode: mode), rawMode: mode, freqKHz: kHz, sent: sent, rcvd: rcvd)
    }
}
