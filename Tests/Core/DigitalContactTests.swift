// Tests/Core/DigitalContactTests.swift
import XCTest
@testable import QSOPartyLogger

/// What a contact WSJT-X logged becomes in the open log ("as received": the
/// report, the grid, nothing invented), the colour of a station calling CQ, and
/// the notice that says when these contacts earn nothing.
final class DigitalContactTests: XCTestCase {

    /// 2026-12-06 18:42:15 UTC.
    let timeOff = Date(timeIntervalSince1970: 1_796_582_535)

    // MARK: Builders

    func logged(call: String = "K1ABC", grid: String = "FN42", hz: UInt64 = 14_075_250, mode: String = "FT8",
                sent: String = "-07", rcvd: String = "-12",
                exchangeSent: String = "", exchangeReceived: String = "") -> WSJTXLoggedQSO {
        WSJTXLoggedQSO(id: "WSJT-X", timeOff: timeOff, dxCall: call, dxGrid: grid, txFrequencyHz: hz, mode: mode,
                       reportSent: sent, reportReceived: rcvd, txPower: "100", comments: "nice sig",
                       name: "Bob", timeOn: timeOff.addingTimeInterval(-60), operatorCall: "", myCall: "KE5CW",
                       myGrid: "EM10", exchangeSent: exchangeSent, exchangeReceived: exchangeReceived,
                       propagationMode: "")
    }

    var pota: ContestDefinition {
        get throws { try XCTUnwrap(ContestCatalog.contest(id: "pota")) }
    }

    func party(_ id: String) throws -> ContestDefinition {
        try PartyLowering.lower(XCTUnwrap(PartyCatalog.party(id: id)))
    }

    func potaLog(parks: [String] = []) -> ContestLog {
        var log = ContestLog(partyID: "pota", myPotaRefs: parks)
        log.station.callsign = "KE5CW"
        return log
    }

    func partyLog(_ id: String, _ location: MyLocation, qsos: [QSO] = []) -> ContestLog {
        var log = ContestLog(partyID: id, myLocation: location, qsos: qsos)
        log.station.callsign = "KE5CW"
        return log
    }

    func rows(_ qso: WSJTXLoggedQSO, _ log: ContestLog, _ contest: ContestDefinition) throws -> [QSO] {
        try DigitalContact.rows(for: qso, log: log, contest: contest).get()
    }

    /// CQ WW (the fixture) with a digital class and its zone not required:
    /// the shape of a contest whose only multiplier an FT8 contact can carry is
    /// the one its callsign names — the DXCC country.
    func callsignMultiplierContest() throws -> ContestDefinition {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cqwwcw", withExtension: "json"))
        let text = try XCTUnwrap(String(data: Data(contentsOf: url), encoding: .utf8))
        let digital = text.replacingOccurrences(of: "\"modeClasses\": [\"cw\"]",
                                                with: "\"modeClasses\": [\"cw\", \"digital\"]")
            .replacingOccurrences(of: "\"fixed\": true,", with: "\"fixed\": true, \"required\": false,")
        XCTAssertNotEqual(digital, text)
        let contest = try ContestDefinition.decode(Data(digital.utf8))
        XCTAssertTrue(contest.modeClasses.contains(.digital))
        return contest
    }

    // MARK: Rows

    func testRowCarriesExactlyWhatWasReceived() throws {
        let out = try rows(logged(), potaLog(), pota)
        XCTAssertEqual(out.count, 1)
        let row = try XCTUnwrap(out.first)
        XCTAssertEqual(row.call, "K1ABC")
        XCTAssertEqual(row.band, .m20)
        XCTAssertEqual(row.freqKHz, 14075)
        XCTAssertEqual(row.rawMode, "FT8")
        XCTAssertEqual(row.modeClass, .digital)
        XCTAssertEqual(row.timestampUTC, timeOff)
        XCTAssertEqual(row.sent, [ExchangeElementID.rst: "-07"])
        XCTAssertEqual(row.rcvd, [ExchangeElementID.rst: "-12", ExchangeElementID.grid: "FN42"])
        XCTAssertNil(row.notes)
        XCTAssertNil(row.callbook, "nothing looked up")
    }

    func testEmptyGridStoresNoGridKey() throws {
        let row = try XCTUnwrap(rows(logged(grid: ""), potaLog(), pota).first)
        XCTAssertNil(row.rcvd[ExchangeElementID.grid])
        XCTAssertEqual(row.rcvd, [ExchangeElementID.rst: "-12"])
    }

    func testExchangeStringsGoToNotesVerbatim() throws {
        let row = try XCTUnwrap(rows(logged(exchangeSent: "TX", exchangeReceived: "MA"), potaLog(), pota).first)
        XCTAssertEqual(row.notes, "WSJT-X exchange — sent TX, received MA")
        XCTAssertEqual(Set(row.rcvd.keys), [ExchangeElementID.rst, ExchangeElementID.grid])
        XCTAssertNil(row.theirState)
        XCTAssertEqual(row.theirLoc, "")
    }

    func testMySideIsStampedAsForATypedContact() throws {
        var activation = potaLog(parks: ["US-1234"])
        activation.operatingMode = .run
        let parkRow = try XCTUnwrap(rows(logged(), activation, pota).first)
        XCTAssertEqual(parkRow.myPotaRefs, ["US-1234"])
        XCTAssertEqual(parkRow.posture, .run)

        var texas = partyLog("tqp", .inState(counties: ["DALS"]))
        texas.operatingMode = .searchPounce
        let out = try rows(logged(), texas, party("tqp"))
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out.first?.sent[ExchangeElementID.location], "DALS")
        XCTAssertEqual(out.first?.posture, texas.operatingMode)
        XCTAssertNil(out.first?.rcvd[ExchangeElementID.location], "their county was not received")
    }

    func testCountyLineMakesOneRowPerCountySharingAGroup() throws {
        let out = try rows(logged(), partyLog("tqp", .inState(counties: ["DALS", "DAWS"])), party("tqp"))
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].groupID, out[1].groupID)
        XCTAssertNotEqual(out[0].id, out[1].id)
        XCTAssertEqual(Set(out.map { $0.sent[ExchangeElementID.location] ?? "" }), ["DALS", "DAWS"])
        XCTAssertTrue(out.allSatisfy { $0.rcvd == [ExchangeElementID.rst: "-12", ExchangeElementID.grid: "FN42"] })
    }

    func testNoSerialIsAssigned() throws {
        let earlier = QSO(call: "W6AA", band: .m20, modeClass: .cw, rawMode: "CW",
                          sent: [ExchangeElementID.rst: "599", ExchangeElementID.serial: "7"],
                          rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.serial: "12"])
        var log = partyLog("cqp", .outOfState(location: "TX"), qsos: [earlier])
        let before = log.nextSerial
        let out = try rows(logged(), log, party("cqp"))
        XCTAssertEqual(out.count, 1)
        XCTAssertTrue(out.allSatisfy { $0.sent[ExchangeElementID.serial] == nil })
        XCTAssertTrue(out.allSatisfy { $0.rcvd[ExchangeElementID.serial] == nil })
        XCTAssertTrue(out.allSatisfy { $0.sent[ExchangeElementID.name] == nil })
        log.qsos.append(contentsOf: out)
        XCTAssertEqual(log.nextSerial, before)
    }

    func testFrequencyOutsideEveryBandIsRefused() throws {
        let result = DigitalContact.rows(for: logged(hz: 14_999_000), log: potaLog(), contest: try pota)
        XCTAssertEqual(result, .failure(.noBand(hz: 14_999_000)))
        XCTAssertEqual(DigitalContact.Refusal.noBand(hz: 14_999_000).reason,
                       "14.999 MHz is outside every band this app logs")
        XCTAssertEqual(DigitalContact.rows(for: logged(hz: 0), log: potaLog(), contest: try pota),
                       .failure(.noBand(hz: 0)))
        XCTAssertEqual(DigitalContact.rows(for: logged(hz: .max), log: potaLog(), contest: try pota),
                       .failure(.noBand(hz: .max)))
    }

    func testEmptyCallIsRefused() throws {
        for call in ["", "   ", "\t\n"] {
            XCTAssertEqual(DigitalContact.rows(for: logged(call: call), log: potaLog(), contest: try pota),
                           .failure(.emptyCall))
        }
        XCTAssertFalse(DigitalContact.Refusal.emptyCall.reason.isEmpty)
    }

    func testFT4IsLoggedAsFT4() throws {
        let row = try XCTUnwrap(rows(logged(mode: "FT4"), potaLog(), pota).first)
        XCTAssertEqual(row.rawMode, "FT4")
        XCTAssertEqual(row.modeClass, .digital)
    }

    /// Everything from WSJT-X is untrusted: a lower-case padded call is folded,
    /// a grid that is not one is dropped (the contact still happened), a report
    /// is kept as text, and an empty mode is refused rather than guessed.
    func testUntrustedFieldsAreCleanedOrRefused() throws {
        let row = try XCTUnwrap(rows(logged(call: " k1abc ", grid: "fn42AB", mode: " ft8", sent: " +05 ",
                                            rcvd: "R-03"), potaLog(), pota).first)
        XCTAssertEqual(row.call, "K1ABC")
        XCTAssertEqual(row.rawMode, "FT8")
        XCTAssertEqual(row.rcvd[ExchangeElementID.grid], "FN42ab")
        XCTAssertEqual(row.sent[ExchangeElementID.rst], "+05")
        XCTAssertEqual(row.rcvd[ExchangeElementID.rst], "R-03")
        for bad in ["RR73", "ZZ99", "FN4", "FN42A", "73", "FN42ZZ", "ＦＮ42"] {
            let r = try XCTUnwrap(rows(logged(grid: bad), potaLog(), pota).first)
            XCTAssertNil(r.rcvd[ExchangeElementID.grid], bad)
        }
        let blankReports = try XCTUnwrap(rows(logged(sent: "", rcvd: " "), potaLog(), pota).first)
        XCTAssertNil(blankReports.sent[ExchangeElementID.rst], "no default report is invented")
        XCTAssertNil(blankReports.rcvd[ExchangeElementID.rst])
        XCTAssertEqual(DigitalContact.rows(for: logged(mode: " "), log: potaLog(), contest: try pota),
                       .failure(.emptyMode))
        XCTAssertFalse(DigitalContact.Refusal.emptyMode.reason.isEmpty)
    }

    // MARK: The verdict

    func status(_ call: String, grid: String? = "FN42", band: Band = .m20, mode: String = "FT8",
                log: ContestLog, contest: ContestDefinition, worked: Bool = false) -> SpotStatus {
        DigitalContact.status(call: call, grid: grid, band: band, rawMode: mode, log: log, contest: contest,
                              multiplierKeys: ScoreEngine.score(log: log, contest: contest).multiplierKeys,
                              worked: { _ in worked })
    }

    func testWorkedIsGrey() throws {
        var seen: QSO?
        let verdict = DigitalContact.status(
            call: "k1abc", grid: "FN42", band: .m20, rawMode: "FT8", log: potaLog(), contest: try pota,
            multiplierKeys: [], worked: { seen = $0; return true })
        XCTAssertEqual(verdict, .worked)
        // The dupe test is asked of the row that would be logged.
        XCTAssertEqual(seen?.call, "K1ABC")
        XCTAssertEqual(seen?.band, .m20)
        XCTAssertEqual(seen?.rawMode, "FT8")
        XCTAssertEqual(seen?.rcvd, [ExchangeElementID.grid: "FN42"])
    }

    func testPotaCallerIsBlue() throws {
        XCTAssertEqual(status("K1ABC", log: potaLog(), contest: try pota), .unworked)
    }

    func testPartyCallerIsNeverRedEvenWhenStationMemoryKnowsACounty() throws {
        let tqp = try party("tqp")
        // Worked on 40 m with a county: a CW contact would copy one on 20 m and
        // be a multiplier. An FT8 contact copies none, so nothing remembered
        // may turn the decode red.
        let earlier = QSO(call: "W5XYZ", band: .m40, modeClass: .cw, rawMode: "CW",
                          sent: [ExchangeElementID.rst: "599", ExchangeElementID.location: "DALS"],
                          rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.location: "HARR"])
        let log = partyLog("tqp", .inState(counties: ["DALS"]), qsos: [earlier])
        XCTAssertEqual(status("W5XYZ", log: log, contest: tqp), .unworked)
        XCTAssertEqual(status("DL1AA", log: log, contest: tqp), .unworked,
                       "a DX caller is no multiplier either while the row lacks its location")
    }

    func testBarredModeIsBlue() throws {
        let ilqp = try party("ilqp")
        let log = partyLog("ilqp", .outOfState(location: "TX"))
        XCTAssertEqual(status("W9AWE", log: log, contest: ilqp), .unworked)
    }

    func testCallsignMultiplierIsRed() throws {
        let contest = try callsignMultiplierContest()
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = "KE5CW"
        log.sideID = "all"
        XCTAssertEqual(status("DL1AA", log: log, contest: contest), .neededMultiplier)
        // Germany already worked on 20 m: no longer a multiplier there.
        log.qsos = [QSO(timestampUTC: timeOff, call: "DL2BB", band: .m20, modeClass: .digital, rawMode: "FT8",
                        sent: [ExchangeElementID.rst: "-10"], rcvd: [ExchangeElementID.rst: "-10"])]
        XCTAssertEqual(status("DL1AA", log: log, contest: contest), .unworked)
        XCTAssertEqual(status("DL1AA", band: .m40, log: log, contest: contest), .neededMultiplier)
    }

    // MARK: W1AW states (ARRL's America250 WAS)

    /// An event log under the operator's own call, W1AW worked in Mississippi.
    private func eventLog(callsign: String = "KE5CW", elsewhere: [String] = ["IL"]) -> ContestLog {
        var log = ContestLog(partyID: "specialevent")
        log.station.callsign = callsign
        log.w1awStatesElsewhere = elsewhere
        log.qsos = [QSO(timestampUTC: timeOff, call: "W1AW/5MS", band: .m40, modeClass: .cw, rawMode: "CW",
                        sent: [:], rcvd: [:])]
        return log
    }

    private func stateVerdict(_ call: String, _ log: ContestLog, band: Band = .m20, contest id: String = "specialevent",
                              at time: Date? = nil, worked: Bool = false) throws -> DigitalContact.Verdict {
        let contest = try XCTUnwrap(ContestCatalog.contest(id: id))
        return DigitalContact.verdict(call: call, grid: nil, band: band, rawMode: "FT8", log: log, contest: contest,
                                      multiplierKeys: [],
                                      states: DigitalContact.StateChase(log: log, contest: contest),
                                      now: time ?? timeOff, worked: { _ in worked })
    }

    func testANeededW1AWStateIsRedAndNamed() throws {
        let log = eventLog()
        XCTAssertEqual(try stateVerdict("W1AW/5TX", log), .init(status: .neededMultiplier, need: "new state TX"))
        XCTAssertEqual(try stateVerdict("W1AW/KL7", log).need, "new state AK")
        // Worked on 40 m, or in another log: the state is held, the band is new.
        XCTAssertEqual(try stateVerdict("W1AW/5MS", log), .unworked)
        XCTAssertEqual(try stateVerdict("W1AW/9IL", log), .unworked)
        XCTAssertEqual(try stateVerdict("W1AW/5TX", log, worked: true), .init(status: .worked))
    }

    func testAStateTheAwardWouldNotCreditIsNotNeeded() throws {
        let log = eventLog()
        XCTAssertEqual(try stateVerdict("W1AW/5TX", log, band: .m60), .unworked, "60 m is excluded")
        XCTAssertEqual(try stateVerdict("W1AW/5TX", log, at: Date(timeIntervalSince1970: 1_798_761_600)), .unworked,
                       "2027-01-01T00:00:00Z")
        for call in ["W1AW", "W1AW/KP4", "W1AW/9", "K5TX"] {
            XCTAssertEqual(try stateVerdict(call, log), .unworked, call)
        }
    }

    /// The same logs the sidebar's W1AW STATES section is drawn for.
    func testOnlyAnEventLogChasingTheAwardNeedsStates() throws {
        var fresh = eventLog(elsewhere: [])
        fresh.qsos = []
        XCTAssertEqual(try stateVerdict("W1AW/5TX", fresh), .unworked)
        XCTAssertEqual(try stateVerdict("W1AW/5TX", eventLog(callsign: "W1AW/5")), .unworked)
        var parks = eventLog()
        parks.partyID = "pota"
        XCTAssertEqual(try stateVerdict("W1AW/5TX", parks, contest: "pota"), .unworked)
    }

    // MARK: The notice

    func testNoticeForUnmodelledParty() throws {
        let tqp = try party("tqp")
        for location in [MyLocation.inState(counties: ["DALS"]), .outOfState(location: "OK")] {
            XCTAssertEqual(DigitalContact.notice(rawMode: "FT8", log: partyLog("tqp", location), contest: tqp,
                                                 contestName: "Texas QSO Party"),
                           "Texas QSO Party: FT8 contacts log as received and earn no credit")
        }
        XCTAssertEqual(DigitalContact.notice(rawMode: "ft4", log: partyLog("tqp", .outOfState(location: "OK")),
                                             contest: tqp, contestName: "Texas QSO Party"),
                       "Texas QSO Party: FT4 contacts log as received and earn no credit")
    }

    func testNoticeForBarredModeUsesTheRadioBarWords() throws {
        let ilqp = try party("ilqp")
        XCTAssertEqual(DigitalContact.notice(rawMode: "FT8", log: partyLog("ilqp", .outOfState(location: "TX")),
                                             contest: ilqp, contestName: "Illinois QSO Party"),
                       ModeCatalog.refusal(of: "FT8", contestName: "Illinois QSO Party"))
    }

    func testNoNoticeForPota() throws {
        XCTAssertNil(DigitalContact.notice(rawMode: "FT8", log: potaLog(), contest: try pota,
                                           contestName: "Parks on the Air (POTA)"))
    }
}
