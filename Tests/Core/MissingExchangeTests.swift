import XCTest
@testable import QSOPartyLogger

/// A logged contact whose received exchange lacks an element its contest
/// marks `required` earns no credit and is left out of the Cabrillo file; the
/// ADIF keeps it (Tom's decision (b), 2026-12-06 — design
/// "Decided: a row missing its exchange"). A general engine rule: no party
/// names it, every contest's `required` flags drive it. An FT8 contact arrives
/// carrying only what WSJT-X received — a report — so without this rule an
/// in-state entrant's row with no location would score full points.
final class MissingExchangeTests: XCTestCase {

    var seq: TimeInterval = 0

    /// A row inside TQP's 2026 window, its received map exactly `rcvd`.
    func row(call: String = "W1AW", band: Band = .m20, mode: ModeClass = .digital,
             rcvd: [String: String]) -> QSO {
        seq += 60
        return QSO(
            timestampUTC: Date(timeIntervalSince1970: 1_790_000_000 + seq),
            call: call, band: band, modeClass: mode,
            rawMode: mode == .digital ? "FT8" : mode == .phone ? "SSB" : "CW",
            sent: [ExchangeElementID.rst: "-10", ExchangeElementID.location: "ANDE"],
            rcvd: rcvd
        )
    }

    func tqp() throws -> ContestDefinition { try XCTUnwrap(ContestCatalog.contest(id: "tqp")) }

    func inStateTQPLog(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "tqp")
        log.station.callsign = "KE5CW"
        log.myLocation = .inState(counties: ["ANDE"])
        log.qsos = qsos
        return log
    }

    // MARK: Scoring

    func testInStateEntrantRowWithNoLocationEarnsNoCredit() throws {
        let q = row(rcvd: [ExchangeElementID.rst: "-07"])
        let s = ScoreEngine.score(log: inStateTQPLog([q]), contest: try tqp())
        XCTAssertTrue(s.outOfScopeRowIDs.contains(q.id), "no location: no credit, flagged like an unworkable side")
        XCTAssertEqual(s.validQSOs, 0)
        XCTAssertEqual(s.qsoPoints, 0)
    }

    func testTheSameRowWithAStateIsValid() throws {
        let q = row(rcvd: [ExchangeElementID.rst: "-07", ExchangeElementID.location: "MA"])
        let s = ScoreEngine.score(log: inStateTQPLog([q]), contest: try tqp())
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertFalse(s.outOfScopeRowIDs.contains(q.id))
    }

    func testAMissingExchangeRowIsNotADupeAnchor() throws {
        let incomplete = row(rcvd: [ExchangeElementID.rst: "-07"])
        let complete = row(rcvd: [ExchangeElementID.rst: "-03", ExchangeElementID.location: "MA"])
        let s = ScoreEngine.score(log: inStateTQPLog([incomplete, complete]), contest: try tqp())
        XCTAssertEqual(s.validQSOs, 1, "the complete row counts")
        XCTAssertEqual(s.dupeCount, 0, "the incomplete row anchors no dupe")
        XCTAssertFalse(s.dupeRowIDs.contains(complete.id))
        XCTAssertTrue(s.outOfScopeRowIDs.contains(incomplete.id))

        // A party's dupe key carries the received location, so the TQP pair
        // above differ anyway. NAQP's missing name leaves the key the same:
        // without the rule the incomplete row would anchor and the complete
        // one would be the dupe.
        let naqp = try XCTUnwrap(ContestCatalog.contest(id: "naqpcw"))
        let noName = row(call: "K1ABC", mode: .cw, rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.location: "MA"])
        let named = row(call: "K1ABC", mode: .cw, rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.location: "MA",
                                                         ExchangeElementID.name: "BOB"])
        var log = ContestLog(partyID: "naqpcw")
        log.station.callsign = "KE5CW"
        log.myLocation = .outOfState(location: "TX")
        log.qsos = [noName, named]
        let n = ScoreEngine.score(log: log, contest: naqp)
        XCTAssertEqual(n.validQSOs, 1)
        XCTAssertEqual(n.dupeCount, 0)
        XCTAssertTrue(n.outOfScopeRowIDs.contains(noName.id))
        XCTAssertFalse(n.dupeRowIDs.contains(named.id))
    }

    func testPotaRowWithOnlyAReportIsValid() throws {
        let pota = try XCTUnwrap(ContestCatalog.contest(id: "pota"))
        var log = ContestLog(partyID: "pota")
        log.station.callsign = "KE5CW"
        let q = row(rcvd: [ExchangeElementID.rst: "-07"])
        log.qsos = [q]
        let s = ScoreEngine.score(log: log, contest: pota)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertTrue(s.outOfScopeRowIDs.isEmpty)
    }

    func testSpecialEventRowWithOnlyAReportIsValid() throws {
        let event = try XCTUnwrap(ContestCatalog.contest(id: "specialevent"))
        var log = ContestLog(partyID: "specialevent")
        log.station.callsign = "KE5CW"
        let q = row(rcvd: [ExchangeElementID.rst: "-07"])
        log.qsos = [q]
        let s = ScoreEngine.score(log: log, contest: event)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertTrue(s.outOfScopeRowIDs.isEmpty)
    }

    /// Skeeter Hunt's member-or-power element is lowered `required: false` —
    /// a blank one is a valid QRO station, not a missing field.
    func testOptionalElementMayBeMissing() throws {
        let skeeter = try XCTUnwrap(ContestCatalog.contest(id: "skeeter"))
        XCTAssertEqual(skeeter.exchange.first { $0.kind == .memberOrPower }?.required, false)
        let q = row(mode: .cw, rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.location: "MA"])
        let log = ContestLog(partyID: "skeeter", station: StationProfile(callsign: "KE5CW"),
                             myLocation: .outOfState(location: "TX"), qsos: [q],
                             exchangeMember: "20", entryClassID: "X1")
        let s = ScoreEngine.score(log: log, contest: skeeter)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertTrue(s.outOfScopeRowIDs.isEmpty)
    }

    // MARK: Exports

    func testCabrilloLeavesTheRowOut() throws {
        let contest = try tqp()
        let incomplete = row(call: "K1ABC", rcvd: [ExchangeElementID.rst: "-07"])
        let complete = row(call: "W1AW", rcvd: [ExchangeElementID.rst: "-03", ExchangeElementID.location: "MA"])
        let log = inStateTQPLog([incomplete, complete])
        let text = CabrilloExporter.export(log: log, contest: contest,
                                           score: ScoreEngine.score(log: log, contest: contest))
        let qsoLines = text.split(separator: "\n").filter { $0.hasPrefix("QSO:") }
        XCTAssertEqual(qsoLines.count, 1)
        XCTAssertTrue(qsoLines[0].contains("W1AW"))
        XCTAssertFalse(text.contains("K1ABC"))
    }

    func testAdifKeepsTheRow() throws {
        let incomplete = row(call: "K1ABC", rcvd: [ExchangeElementID.rst: "-07"])
        let complete = row(call: "W1AW", rcvd: [ExchangeElementID.rst: "-03", ExchangeElementID.location: "MA"])
        let text = AdifExporter.export(log: inStateTQPLog([incomplete, complete]), contest: try tqp())
        XCTAssertTrue(text.contains("<call:5>K1ABC"))
        XCTAssertTrue(text.contains("<call:4>W1AW"))
    }

    // MARK: The serial is exempt (owner, 2026-12-06, after N1MM's Log Window
    // page: "Missing or duplicated serial numbers in the log do not matter")

    func cqpOutLog(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "cqp")
        log.station.callsign = "KE5CW"
        log.myLocation = .outOfState(location: "TX")
        log.qsos = qsos
        return log
    }

    func testCqpRowWithNoSerialIsValidAndScoresAsBefore() throws {
        let cqp = try XCTUnwrap(ContestCatalog.contest(id: "cqp"))
        let noSerial = row(call: "W6A", mode: .cw, rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.location: "SCLA"])
        var withSerial = noSerial
        withSerial.serialRcvd = 11
        let without = ScoreEngine.score(log: cqpOutLog([noSerial]), contest: cqp)
        let with = ScoreEngine.score(log: cqpOutLog([withSerial]), contest: cqp)
        XCTAssertEqual(without.validQSOs, 1)
        XCTAssertTrue(without.outOfScopeRowIDs.isEmpty)
        XCTAssertEqual(without.qsoPoints, with.qsoPoints)
        XCTAssertEqual(without.total, with.total)
    }

    func testCabrilloStillWritesACqpRowWithNoSerial() throws {
        let cqp = try XCTUnwrap(ContestCatalog.contest(id: "cqp"))
        let log = cqpOutLog([row(call: "W6A", mode: .cw, rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.location: "SCLA"])])
        let text = CabrilloExporter.export(log: log, contest: cqp, score: ScoreEngine.score(log: log, contest: cqp))
        let qsoLines = text.split(separator: "\n").filter { $0.hasPrefix("QSO:") }
        XCTAssertEqual(qsoLines.count, 1)
        XCTAssertTrue(qsoLines[0].contains("W6A"))
    }

    func testMissingRequiredReceivedIgnoresTheSerial() throws {
        let cqp = try XCTUnwrap(ContestCatalog.contest(id: "cqp"))
        XCTAssertTrue(cqp.exchange.contains { $0.id == ExchangeElementID.serial && $0.required })
        XCTAssertEqual(cqp.missingRequiredReceived(in: [ExchangeElementID.location: "SCLA"],
                                                   workedSide: PartyLowering.insideID), [])
    }

    /// The exemption is for the serial *kind*, as everywhere else a serial is
    /// recognised — not for the element that happens to have the id
    /// "serial". The same contest with its serial under another id still
    /// exempts it.
    func testMissingRequiredReceivedIgnoresASerialUnderAnotherID() throws {
        let cqp = try XCTUnwrap(ContestCatalog.contest(id: "cqp"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(cqp)) as? [String: Any])
        var exchange = try XCTUnwrap(json["exchange"] as? [[String: Any]])
        let index = try XCTUnwrap(exchange.firstIndex { $0["id"] as? String == ExchangeElementID.serial })
        exchange[index]["id"] = "nr"
        json["exchange"] = exchange
        let renamed = try JSONDecoder().decode(ContestDefinition.self,
                                               from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(renamed.exchange.contains { $0.id == "nr" && $0.kind == .serial && $0.required })
        XCTAssertFalse(renamed.exchange.contains { $0.id == ExchangeElementID.serial })
        XCTAssertEqual(renamed.missingRequiredReceived(in: [ExchangeElementID.location: "SCLA"],
                                                       workedSide: PartyLowering.insideID), [])
    }

    func testCqpRowWithASerialButNoLocationEarnsNoCredit() throws {
        let cqp = try XCTUnwrap(ContestCatalog.contest(id: "cqp"))
        // An in-state entrant works everyone, so only the rule can take the
        // credit away (out of state, a row with no county is unworkable anyway).
        let q = row(call: "W6A", mode: .cw, rcvd: [ExchangeElementID.rst: "599", ExchangeElementID.serial: "11"])
        var log = cqpOutLog([q])
        log.myLocation = .inState(counties: ["SCLA"])
        let s = ScoreEngine.score(log: log, contest: cqp)
        XCTAssertEqual(s.validQSOs, 0)
        XCTAssertTrue(s.outOfScopeRowIDs.contains(q.id))
    }

    // MARK: The query

    func testMissingRequiredReceivedNamesTheElement() throws {
        let contest = try tqp()
        XCTAssertEqual(contest.missingRequiredReceived(in: [ExchangeElementID.rst: "-07"],
                                                       workedSide: PartyLowering.outsideID),
                       ["location"])
        XCTAssertEqual(contest.missingRequiredReceived(in: [ExchangeElementID.location: "MA"],
                                                       workedSide: PartyLowering.outsideID),
                       [], "a report never counts: it has a default")
    }
}
