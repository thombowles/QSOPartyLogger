import XCTest
@testable import QSOPartyLogger

/// The person at the key, kept apart from the call on the air.
final class OperatorSignOnTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func row(_ call: String, op: String?, at offset: TimeInterval = 0, group: UUID = UUID()) -> QSO {
        var row = QSO(groupID: group, timestampUTC: start.addingTimeInterval(offset), call: call, band: .m20,
                      modeClass: .cw, rawMode: "CW", freqKHz: 14_035, rstSent: "599", rstRcvd: "599",
                      myLoc: "TX", theirLoc: "SED")
        row.operatorCall = op
        return row
    }

    private func log(_ rows: [QSO], operators: String = "") -> ContestLog {
        var station = StationProfile()
        station.callsign = "W5XYZ"
        station.operators = operators
        return ContestLog(partyID: "ksqp", station: station, myLocation: .outOfState(location: "TX"), qsos: rows)
    }

    @MainActor private func document(_ log: ContestLog) -> LogDocument {
        let document = LogDocument()
        document.log = log
        document.stationID = "HERE"
        return document
    }

    func testWhatIsACallsign() {
        XCTAssertEqual(OperatorSignOn.call(from: " w0bh "), "W0BH")
        XCTAssertEqual(OperatorSignOn.call(from: "VE3/K1ABC"), "VE3/K1ABC")
        for bad in ["", "PAT", "123", "W0 BH", "W0-BH"] { XCTAssertNil(OperatorSignOn.call(from: bad), bad) }
    }

    func testOPONIsACommandNotACall() {
        XCTAssertEqual(EntryCommand.parse("opon"), .signOn)
        XCTAssertNil(EntryCommand.parse("OP0N"))
    }

    @MainActor
    func testContactsCarryWhoeverIsSignedOnWhenTheyAreLogged() {
        let doc = document(log([]))
        doc.append(qsos: [row("K1AA", op: nil)], undoManager: nil)
        doc.signOn("W0BH")
        doc.append(qsos: [row("K2BB", op: nil)], undoManager: nil)
        doc.signOn("KE5CW")
        doc.append(qsos: [row("K3CC", op: nil), row("K4DD", op: "N0AX")], undoManager: nil)
        doc.signOn(nil)
        doc.append(qsos: [row("K5EE", op: nil)], undoManager: nil)
        XCTAssertEqual(doc.log.qsos.map(\.operatorCall), [nil, "W0BH", "KE5CW", "N0AX", nil])
        XCTAssertEqual(doc.log.station.callsign, "W5XYZ")
    }

    /// Undoing a deletion must not credit the contact to whoever sits there now.
    @MainActor
    func testADeletedContactComesBackAsItWas() {
        let undo = UndoManager()
        let old = row("K1AA", op: nil)
        let doc = document(log([old]))
        doc.signOn("W0BH")
        doc.remove(ids: [old.id], undoManager: undo)
        undo.undo()
        XCTAssertEqual(doc.log.qsos, [old])
    }

    @MainActor
    func testASignOnStaysOnTheMacItWasMadeOnAndSurvivesTheFile() throws {
        let doc = document(log([]))
        doc.signOn("W0BH")
        let read = try ContestLog.decode(from: doc.log.encoded())
        let here = document(read)
        XCTAssertEqual(here.operatorOnDuty, "W0BH")
        here.stationID = "ELSEWHERE"
        XCTAssertNil(here.operatorOnDuty)
    }

    func testALogNobodySignedOnToWritesNothingNew() throws {
        let text = String(decoding: try log([row("K1AA", op: nil)]).encoded(), as: UTF8.self)
        for key in ["operatorOnDuty", "operatorCall", "loggedBy", "transmitter\"", "\"team\""] {
            XCTAssertFalse(text.contains(key), key)
        }
    }

    // MARK: The exports

    func testCabrilloNamesEveryOperator() {
        let rows = [row("K1AA", op: "W0BH"), row("K2BB", op: "KE5CW", at: 60), row("K3CC", op: "W0BH", at: 120)]
        XCTAssertEqual(OperatorSignOn.cabrillo(log(rows)), "W0BH KE5CW")
        XCTAssertEqual(OperatorSignOn.cabrillo(log(rows, operators: "ke5cw @k1ttt")), "KE5CW @K1TTT W0BH")
        XCTAssertEqual(OperatorSignOn.cabrillo(log([row("K1AA", op: nil)])), "W5XYZ")
        XCTAssertEqual(OperatorSignOn.cabrillo(log([], operators: "ke5cw")), "KE5CW")
    }

    func testADIFKeepsTheTwoCallsApart() throws {
        let contest = try XCTUnwrap(ContestCatalog.contest(id: "ksqp"))
        let log = log([row("K1AA", op: "W0BH"), row("K2BB", op: nil, at: 60)])
        let adif = AdifExporter.export(log: log, contest: contest)
        XCTAssertEqual(adif.components(separatedBy: "<station_callsign:5>W5XYZ").count, 3)
        XCTAssertTrue(adif.contains("<operator:4>W0BH"))
        XCTAssertTrue(adif.contains("<operator:5>W5XYZ"))
    }

    // MARK: Putting it right

    func testAStretchIsCreditedToTheRightOperatorAtOnce() throws {
        let rows = [row("K1AA", op: nil), row("K2BB", op: "KE5CW")]
        func apply(_ text: String) -> Result<[QSO], BulkEdit.Failure> {
            BulkEdit.apply(.text(text), field: .operatorCall, to: rows, party: nil, isInState: false)
        }
        XCTAssertEqual(try apply("w0bh").get().map(\.operatorCall), ["W0BH", "W0BH"])
        XCTAssertEqual(try apply(" ").get().map(\.operatorCall), [nil, nil])
        XCTAssertThrowsError(try apply("PAT").get())
    }

    func testACountyLineIsOneContactInTheTally() {
        let line = UUID()
        let rows = [row("K1AA", op: "W0BH", group: line), row("K1AA", op: "W0BH", group: line),
                    row("K2BB", op: "KE5CW", at: -60), row("K3CC", op: nil)]
        XCTAssertEqual(OperatorSignOn.tallies(rows), [.init(call: "KE5CW", contacts: 1), .init(call: "W0BH", contacts: 1)])
    }
}
