import XCTest
@testable import QSOPartyLogger

/// North American QSO Party, RTTY — from NCJ's 2027 rules, read 2026-12-22.
/// See docs/research/naqprtty_rules.md.
///
/// One document governs all three NAQP modes, so this file pins what differs
/// for RTTY and asserts the rest is identical to the CW party.
@MainActor
final class NorthAmericanQSOPartyRTTYTests: XCTestCase {

    var naqp: PartyDefinition!

    override func setUpWithError() throws {
        naqp = try XCTUnwrap(PartyCatalog.party(id: "naqprtty"), "bundled NAQP RTTY should load")
    }

    private let start = ISO8601DateFormatter().date(from: "2027-02-27T18:00:00Z")!
    var seq = 0

    func qso(call: String = "N2CU", band: Band = .m20, rawMode: String = "RTTY",
             their: String = "NY", minute: Int? = nil) -> QSO {
        seq += 1
        return QSO(
            timestampUTC: start.addingTimeInterval(Double(minute ?? seq) * 60),
            call: call, band: band, modeClass: ModeClass.classify(rawMode: rawMode), rawMode: rawMode,
            rstSent: "", rstRcvd: "", nameSent: "TOM", nameRcvd: "BILL", myLoc: "TX", theirLoc: their
        )
    }

    func log(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "naqprtty")
        log.myLocation = .outOfState(location: "TX")
        log.station.callsign = "KE5CW"
        log.exchangeName = "TOM"
        log.qsos = qsos
        return log
    }

    func score(_ qsos: [QSO]) -> ScoreEngine.ScoreBreakdown { ScoreEngine.score(log: log(qsos), party: naqp) }

    // MARK: What differs from the CW party

    func testTheRTTYShape() {
        XCTAssertEqual(naqp.name, "North American QSO Party, RTTY")
        XCTAssertEqual(naqp.cabrilloContest, "NAQP-RTTY")
        XCTAssertTrue(naqp.isPartiallyVerified, "what happens past the tenth hour is a reading")
    }

    /// "no 160 meters for the RTTY contest."
    func testFiveBandsAndNo160() {
        XCTAssertEqual(naqp.validBands, [.m80, .m40, .m20, .m15, .m10])
        XCTAssertFalse(ContestOffer.bands(party: naqp, standalone: nil).contains(.m160), "no picker offers it")
    }

    /// As in every party here, the band list limits what is offered, not what
    /// is scored: a contact typed onto 160 m anyway still counts.
    func testKnownGapA160MetreContactStillScores() {
        XCTAssertEqual(score([qso(band: .m160), qso(band: .m80)]).qsoPoints, 2)
    }

    /// "RTTY only in RTTY parties."
    func testOnlyRTTYIsOfferedAndCounts() {
        XCTAssertEqual(naqp.allowedModeClasses, [.digital])
        XCTAssertEqual(Set(naqp.excludedRawModes), ["FT8", "FT4", "PSK31"])
        XCTAssertEqual(ModeCatalog.offered(for: naqp), ["RTTY"])
        let s = score([qso(), qso(call: "K1RV", rawMode: "FT8", their: "MA"), qso(call: "N1DC", rawMode: "CW", their: "CT")])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.invalidModeCount, 2)
        XCTAssertEqual(s.total, 1)
    }

    /// The last Saturday in February, and the third full weekend of July.
    func testScheduleIsBothTwelveHourRunnings() throws {
        let windows = try XCTUnwrap(naqp.schedule)
        let iso = ISO8601DateFormatter()
        XCTAssertEqual(windows.map { iso.string(from: $0.start) }, ["2027-02-27T18:00:00Z", "2027-07-17T18:00:00Z"])
        XCTAssertEqual(windows.map { iso.string(from: $0.end) }, ["2027-02-28T06:00:00Z", "2027-07-18T06:00:00Z"])
    }

    // MARK: Everything else is the CW party

    func testEverythingSharedIsIdenticalToTheCWParty() throws {
        let cw = try XCTUnwrap(PartyCatalog.party(id: "naqpcw"))
        XCTAssertEqual(naqp.counties, cw.counties, "one checklist, one generator")
        XCTAssertEqual(naqp.counties.count, 46)
        XCTAssertEqual(naqp.multipliers, cw.multipliers)
        XCTAssertEqual(naqp.homeState, cw.homeState)
        XCTAssertEqual(naqp.hasHomeRegion, cw.hasHomeRegion)
        XCTAssertEqual(naqp.excludedStateTokens, cw.excludedStateTokens)
        XCTAssertEqual(naqp.provinces, cw.provinces)
        XCTAssertEqual(naqp.stateAliases, cw.stateAliases)
        XCTAssertEqual(naqp.dxStyle, cw.dxStyle)
        XCTAssertEqual(naqp.maxSimultaneousCounties, cw.maxSimultaneousCounties)
        XCTAssertEqual(naqp.points, cw.points)
        XCTAssertEqual(naqp.dupeScope, cw.dupeScope)
        XCTAssertEqual(naqp.operatingTime, cw.operatingTime)
        XCTAssertEqual(naqp.callsignCounties, cw.callsignCounties)
        XCTAssertEqual(naqp.exchangeIncludesRST, cw.exchangeIncludesRST)
        XCTAssertEqual(naqp.exchangeIncludesSerial, cw.exchangeIncludesSerial)
        XCTAssertEqual(naqp.exchangeIncludesName, cw.exchangeIncludesName)
        XCTAssertEqual(naqp.bonuses, cw.bonuses)
        XCTAssertEqual(naqp.scoreMultipliers, cw.scoreMultipliers)
        XCTAssertEqual(naqp.outStateWorksHomeStationsOnly, cw.outStateWorksHomeStationsOnly)
    }

    func testCountryListSpotChecks() {
        for (token, name) in [("XE", "Mexico"), ("4U1", "United Nations HQ"), ("CM", "Cuba"),
                              ("KP4", "Puerto Rico"), ("CY0", "Sable I."), ("VP2V", "British Virgin Is.")] {
            XCTAssertEqual(naqp.county(for: token)?.name, name)
        }
        XCTAssertNil(naqp.county(for: "HI"), "HI alone is Hawaii")
    }

    // MARK: Scoring

    /// "Multiply total valid contacts by the sum of the number of multipliers
    /// worked on each band."
    func testMultipliersCountAgainOnEachBand() {
        let s = score([
            qso(call: "XE2X", band: .m20, their: "XE"),
            qso(call: "XE2X", band: .m40, their: "XE"),
            qso(call: "K5OT", band: .m20, their: "TX"),
            qso(call: "W5KU", band: .m20, their: "TX"),
            qso(call: "G4XYZ", band: .m20, their: "DX"),
        ])
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.multiplierKeys.count, 3, "XE on two bands, TX once, DX never")
        XCTAssertEqual(s.total, 15)
    }

    func testDupesArePerBand() {
        let s = score([qso(), qso(), qso(band: .m15)])
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeCount, 1)
    }

    /// "Stations may be worked once per band", whatever location was copied.
    func testAStationLoggedAgainWithAnotherLocationIsADupe() {
        let s = score([qso(their: "NY"), qso(their: "NJ")])
        XCTAssertEqual([s.validQSOs, s.dupeCount, s.multiplierCount], [1, 1, 1])
    }

    // MARK: Ten of the twelve hours

    /// "May operate up to 10 out of the 12 hours of the contest."
    func testASingleOperatorsEleventhHourDoesNotScore() {
        let rows = (0...660).filter { $0.isMultiple(of: 20) }.map { qso(call: "K\($0 % 10)A\($0)", minute: $0) }
        let s = score(rows)
        XCTAssertEqual(s.operatedMinutes, 600)
        XCTAssertEqual(s.outOfTimeCount, 3, "620, 640 and 660 minutes in")
        XCTAssertEqual(s.validQSOs, rows.count - 3)
    }

    /// "greater than or equal to 31 minutes (i.e., 30 intervening minutes".
    func testOffTimeStartsAtThirtyOneMinutesBetweenContacts() {
        XCTAssertEqual(score([qso(minute: 0), qso(call: "K5OT", minute: 30)]).offMinutes, 0)
        XCTAssertEqual(score([qso(minute: 0), qso(call: "K5OT", minute: 31)]).offMinutes, 30)
    }

    /// "May operate for the entire 12 hours of the contest" — multi-operator.
    func testTheLimitIsTheSingleOperatorsAlone() throws {
        let rule = try XCTUnwrap(naqp.operatingTime)
        XCTAssertEqual(rule, OperatingTimeRule(maxMinutes: 600, minOffMinutes: 30, appliesTo: ["operator": "SINGLE-OP"]))
        XCTAssertFalse(rule.applies(to: ["operator": "MULTI-OP"]))
    }

    // MARK: Exchange, messages, export

    func testExchangeParsing() {
        func accepts(_ text: String) -> Bool {
            if case .success = ExchangeParser.parse(text, party: naqp, role: .outOfState) { return true }
            return false
        }
        for good in ["XE", "TX", "DC", "ON", "DX"] { XCTAssertTrue(accepts(good), good) }
        for bad in ["TXX", "NA", "XE/6Y"] { XCTAssertFalse(accepts(bad), bad) }
    }

    func testTheRTTYDefaultsSendTheNameAndThePlaceTwice() throws {
        let rtty = MessageSets.rttyDefaults(for: try PartyLowering.lower(naqp))
        XCTAssertEqual(rtty.run[1], "{CALL} {NAME} {EXCH} {NAME} {EXCH}")
        XCTAssertEqual(rtty.searchPounce[1], "TU {NAME} {EXCH} {NAME} {EXCH}")
    }

    func testCabrilloCarriesTheHeaderRYAndTheNames() throws {
        let entry = log([qso()])
        let export = CabrilloExporter.export(log: entry, party: naqp, score: ScoreEngine.score(log: entry, party: naqp))
        XCTAssertTrue(export.contains("CONTEST: NAQP-RTTY"), export)
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        let fields = line.split(separator: " ").map(String.init)
        XCTAssertEqual(fields[2], "RY")
        XCTAssertEqual(Array(fields.suffix(6)), ["KE5CW", "TOM", "TX", "N2CU", "BILL", "NY"])
    }

    // MARK: Standing and caveats

    func testNAQPRTTYIsNotAChallengeContest() throws {
        let calendar = try XCTUnwrap(ChallengeCalendar.loadBundled())
        XCTAssertNil(calendar.contest(partyID: "naqprtty"))
        XCTAssertNil(calendar.contest(named: naqp.name))
    }

    func testCaveatsAreTheThreeMarkedItems() {
        XCTAssertEqual(naqp.caveats.map(\.kind),
                       [.ruleInference, .cosmetic, .cosmetic])
        for caveat in naqp.caveats {
            XCTAssertTrue(naqp.notes?.contains(caveat.detail ?? "missing") ?? false)
        }
        // Each summary has its own item's words. Until 2026-12-30 the notes named the
        // marker in passing, which counted as an item and shifted every detail by one.
        XCTAssertTrue(naqp.caveats[0].detail?.hasPrefix("CONTACTS PAST A SINGLE OPERATOR'S TENTH HOUR") ?? false)
        XCTAssertTrue(naqp.caveats[2].detail?.hasPrefix("THE CHECKLIST TOKEN") ?? false)
    }
}
