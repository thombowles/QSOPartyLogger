import XCTest
@testable import QSOPartyLogger

/// Which states a special event log has worked W1AW/portable in — ARRL's
/// America250 WAS endorsement. The callsigns come from ARRL's schedule
/// (docs/research/gen_was250.py); what is tested here is how a logged call
/// is read against them.
final class W1AWStatesTests: XCTestCase {

    private var award: W1AWAward!

    override func setUpWithError() throws {
        award = try XCTUnwrap(W1AWAward.load())
    }

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func qso(_ call: String, state: String? = nil, band: Band = .m20,
                     at iso: String = "2026-12-23T14:00:00Z") -> QSO {
        var q = QSO(timestampUTC: date(iso), call: call, band: band, modeClass: .cw, rawMode: "CW",
                    freqKHz: 14040, rstSent: "599", rstRcvd: "599", myLoc: "", theirLoc: "")
        q.theirState = state
        return q
    }

    private func log(_ qsos: [QSO], elsewhere: [String] = [], callsign: String = "KE5CW") -> ContestLog {
        var log = ContestLog(partyID: "specialevent")
        log.station.callsign = callsign
        log.qsos = qsos
        log.w1awStatesElsewhere = elsewhere
        return log
    }

    // MARK: The bundled file

    func testTheFileNamesEveryStateOnce() {
        XCTAssertEqual(Set(award.stations.keys), MultClass.usStates)
        XCTAssertEqual(Set(award.stations.values).count, 50)
        XCTAssertEqual(award.excludedBands, ["60m"])
    }

    // MARK: Reading a call

    func testEveryListedCallIsItsState() {
        for (state, call) in award.stations {
            XCTAssertEqual(award.reading(call: call, typedState: nil), .state(state), call)
        }
        XCTAssertEqual(award.reading(call: "w1aw/5tx", typedState: nil), .state("TX"))
    }

    /// The callbook places W1AW in Connecticut; the call on the air wins.
    func testTheCallOutranksTheStateField() {
        XCTAssertEqual(award.reading(call: "W1AW/5TX", typedState: "CT"), .state("TX"))
    }

    func testADistrictOnlyCallNeedsAStateOfThatDistrict() {
        XCTAssertEqual(award.reading(call: "W1AW/9", typedState: "il"), .state("IL"))
        XCTAssertEqual(award.reading(call: "W1AW/9", typedState: "CT"), .unplaced)
        XCTAssertEqual(award.reading(call: "W1AW/9", typedState: nil), .unplaced)
        XCTAssertEqual(award.reading(call: "W1AW/6CA", typedState: nil), .state("CA"))
    }

    func testAStateSignedFromTheWrongDistrictIsNotBelieved() {
        XCTAssertEqual(award.reading(call: "W1AW/4TX", typedState: nil), .unplaced)
    }

    func testHeadquartersTerritoriesAndOtherCallsAreNotCounted() {
        for call in ["W1AW", "W1AW/KP4", "W1AW/KH2", "K5TX", "N1AW/5TX"] {
            XCTAssertEqual(award.reading(call: call, typedState: "TX"), .notCounted, call)
        }
    }

    // MARK: The tally

    func testWorkedAndNeededAddUpToFifty() throws {
        let states = try XCTUnwrap(W1AWStates.tally(
            log: log([qso("W1AW/5MS"), qso("W1AW/0MO"), qso("W1AW/0MO", band: .m30), qso("K5AAA")],
                     elsewhere: ["IL", "VT"]),
            award: award))
        XCTAssertEqual(states.worked, ["IL", "MO", "MS", "VT"])
        XCTAssertEqual(states.needed.reduce(0) { $0 + $1.states.count }, 46)
        XCTAssertEqual(states.total, 50)
        XCTAssertEqual(states.unplaced, 0)
        XCTAssertEqual(states.needed.map(\.label),
                       ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "KH6", "KL7"])
        XCTAssertEqual(states.needed.first { $0.label == "1" }?.states, ["CT", "MA", "ME", "NH", "RI"])
    }

    func testSixtyMetersAndOtherYearsDoNotCount() {
        XCTAssertNil(W1AWStates.tally(log: log([
            qso("W1AW/5TX", band: .m60),
            qso("W1AW/5TX", at: "2025-12-31T23:59:59Z"),
            qso("W1AW/5TX", at: "2027-01-01T00:00:00Z"),
        ]), award: award))
        XCTAssertEqual(W1AWStates.tally(log: log([qso("W1AW/5TX", at: "2026-12-31T23:59:59Z")]),
                                        award: award)?.worked, ["TX"])
    }

    func testAContactWithNoStateIsReportedNotGuessed() {
        let states = W1AWStates.tally(log: log([qso("W1AW/9")]), award: award)
        XCTAssertEqual(states?.unplaced, 1)
        XCTAssertEqual(states?.worked, [])
    }

    func testALogThatIsNotChasingItSaysNothing() {
        XCTAssertNil(W1AWStates.tally(log: log([]), award: award))
        XCTAssertNil(W1AWStates.tally(log: log([qso("K5AAA", state: "TX")]), award: award))
        XCTAssertNil(W1AWStates.tally(log: log([qso("W1AW/9IL")], callsign: "W1AW/5"), award: award),
                     "operating as W1AW is the other end of the award")
    }

    func testAllFiftyLeavesNothingNeeded() {
        let states = W1AWStates.tally(log: log(award.stations.values.map { qso($0) }), award: award)
        XCTAssertEqual(states?.worked.count, 50)
        XCTAssertEqual(states?.needed, [])
    }

    // MARK: What Setup types, and what is stored

    func testTypedStatesAreReadAndTheRestNamed() {
        let read = award.parseStates("vt, IL  il Kansas DC")
        XCTAssertEqual(read.states, ["IL", "VT"])
        XCTAssertEqual(read.unknown, ["KANSAS", "DC"])
    }

    func testTheLogKeepsThemAndAnyOtherLogIsWrittenAsBefore() throws {
        let saved = try JSONEncoder().encode(log([], elsewhere: ["IL", "VT"]))
        XCTAssertEqual(try JSONDecoder().decode(ContestLog.self, from: saved).w1awStatesElsewhere, ["IL", "VT"])
        let plain = String(decoding: try JSONEncoder().encode(log([])), as: UTF8.self)
        XCTAssertFalse(plain.contains("w1awStatesElsewhere"))
    }

    // MARK: The words

    func testTheSidebarsWords() throws {
        let one = try XCTUnwrap(W1AWStates.tally(log: log([qso("W1AW/5MS"), qso("W1AW/9")]), award: award))
        XCTAssertEqual(W1AWStatesText.count(one), "1 of 50 worked")
        XCTAssertEqual(W1AWStatesText.unplaced(one), "1 W1AW contact has no state. Edit it and fill in State.")
        let clean = try XCTUnwrap(W1AWStates.tally(log: log([qso("W1AW/5MS")]), award: award))
        XCTAssertNil(W1AWStatesText.unplaced(clean))
    }
}
