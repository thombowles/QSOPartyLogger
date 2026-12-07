import XCTest
@testable import QSOPartyLogger

/// `exchangeIncludesLocation: false` — an exchange with no location in it —
/// and `nameBeforeSerial`, the sent order where a name and a number are both
/// exchanged. ICWC's MST prints both in one line: "Exchange: Name and QSO
/// serial number" (docs/research/mst_rules_2026.txt).
///
/// Every QSO party's exchange carries a location, so both keys default to
/// what every bundled party already does (Article 4).
final class NoLocationExchangeTests: XCTestCase {

    /// A minimal party, decoded rather than constructed.
    private func party(_ extraKeys: String = #""exchangeIncludesLocation": false, "nameBeforeSerial": true,"#,
                       classes: String = #"["callsign"]"#,
                       scope: String = "once") throws -> PartyDefinition {
        let json = """
        {
          "schemaVersion": 1, "id": "noloctest", "name": "No Location Test",
          "cabrilloContest": "NOLOC", "homeState": "NA", "countyAbbrLength": 2,
          \(extraKeys)
          "validBands": ["40m", "20m"],
          "points": {"phone": 1, "cw": 1, "digital": 1},
          "dupeScope": "bandMode",
          "multipliers": {
            "inState":  {"classes": \(classes), "homeStateCountsViaCounty": false, "countScope": "\(scope)"},
            "outState": {"classes": \(classes), "homeStateCountsViaCounty": false, "countScope": "\(scope)"}
          },
          "bonuses": [], "counties": [], "hasHomeRegion": false,
          "exchangeIncludesRST": false, "exchangeIncludesSerial": true, "exchangeIncludesName": true,
          "allowedModes": ["cw"]
        }
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    private var seq: TimeInterval = 0
    private func qso(_ call: String, band: Band = .m20, serial: Int = 1, name: String = "PI") -> QSO {
        seq += 30
        return QSO(timestampUTC: Date(timeIntervalSince1970: 1_796_821_200 + seq),
                   call: call, band: band, modeClass: .cw, rawMode: "CW", freqKHz: 14_035,
                   rstSent: "599", rstRcvd: "599", serialSent: Int(seq / 30), serialRcvd: serial,
                   nameSent: "TOM", nameRcvd: name, myLoc: "", theirLoc: "")
    }

    private func log(_ qsos: [QSO], state: String = "TX") -> ContestLog {
        var station = StationProfile(callsign: "KE5CW")
        station.stateProvince = state
        return ContestLog(partyID: "noloctest", station: station,
                          myLocation: .outOfState(location: ""), qsos: qsos, exchangeName: "TOM")
    }

    // MARK: The keys

    /// Article 4: no bundled party that predates the keys reads differently.
    func testBundledPartiesKeepTheirLocationAndTheirOrder() {
        for party in PartyCatalog.loadBundled() where party.id != "mst" {
            XCTAssertTrue(party.exchangeIncludesLocation, party.id)
            XCTAssertFalse(party.nameBeforeSerial, party.id)
        }
    }

    func testTheKeysDecode() throws {
        let party = try party()
        XCTAssertFalse(party.exchangeIncludesLocation)
        XCTAssertTrue(party.nameBeforeSerial)
        let plain = try self.party("")
        XCTAssertTrue(plain.exchangeIncludesLocation)
        XCTAssertFalse(plain.nameBeforeSerial)
    }

    /// With no location there is nothing for a state, province or DX class
    /// to count — such a file is refused rather than loaded to score zero.
    func testALocationClassWithoutALocationIsRefused() {
        XCTAssertThrowsError(try party(classes: #"["state", "province", "dx"]"#)) { error in
            XCTAssertEqual(error as? PartyValidationError, .locationRequired)
        }
        XCTAssertNoThrow(try party(classes: #"["callsign"]"#))
    }

    // MARK: Lowering

    func testNoLocationElementIsLowered() throws {
        let contest = try PartyLowering.lower(try party())
        XCTAssertEqual(contest.exchange.map(\.id), ["name", "serial"], "the sponsor's order: name, then number")
        XCTAssertNil(contest.exchange.first { $0.id == ExchangeElementID.location })
    }

    func testTheDefaultOrderIsNumberThenName() throws {
        let contest = try PartyLowering.lower(try party(#""exchangeIncludesLocation": false,"#))
        XCTAssertEqual(contest.exchange.map(\.id), ["serial", "name"])
        let located = try PartyLowering.lower(try party("", classes: #"["state"]"#))
        XCTAssertEqual(located.exchange.map(\.id), ["serial", "name", "location"])
    }

    // MARK: Messages

    func testTheDefaultMessagesSendNameThenNumberAndNoLocation() throws {
        let party = try party()
        let messages = MessageSets.defaults(for: party)
        XCTAssertEqual(messages.run[1], "{CALL} {NAME} {SERIAL}")
        XCTAssertEqual(messages.searchPounce[1], "{NAME} {SERIAL}")
        XCTAssertEqual(messages.searchPounce[6], "R {NAME} {SERIAL}")
        XCTAssertEqual(MessageSets.defaults(for: try PartyLowering.lower(party)), messages,
                       "the party's defaults and the lowered contest's are one derivation")
    }

    func testWithoutTheOrderKeyTheNumberLeads() throws {
        let party = try party(#""exchangeIncludesLocation": false,"#)
        let messages = MessageSets.defaults(for: party)
        XCTAssertEqual(messages.run[1], "{CALL} {SERIAL} {NAME}")
        XCTAssertEqual(MessageSets.defaults(for: try PartyLowering.lower(party)), messages)
    }

    /// The defaults agree with the party, and a message that drops the
    /// number is still caught — judged on the messages that carry the
    /// number or the name, since nothing here mentions `{EXCH}`.
    func testTheMismatchCheckReadsTheNumberAndNameMessages() throws {
        let party = try party()
        var messages = MessageSets.defaults(for: party)
        XCTAssertNil(messages.exchangeMismatch(with: party))
        messages.run[1] = "{CALL} {NAME}"
        XCTAssertEqual(messages.exchangeMismatch(with: party), .missingSerial)
    }

    // MARK: The entry row

    func testTheRowHasNoExchangeField() throws {
        let layout = EntryLayout(party: try party(), contest: nil, isActivation: false)
        XCTAssertFalse(layout.showsLocation)
        XCTAssertFalse(layout.showsRST)
        XCTAssertTrue(layout.showsSerial)
        XCTAssertTrue(layout.showsName)
        // Space: call → number → name → back to the call.
        XCTAssertEqual(EntryBar.Field.call.next(layout: layout), .serialRcvd)
        XCTAssertEqual(EntryBar.Field.serialRcvd.next(layout: layout), .nameRcvd)
        XCTAssertEqual(EntryBar.Field.nameRcvd.next(layout: layout), .call)
    }

    /// Without an exchange field the number and the name are the exchange,
    /// so Return in one of them with something unreadable asks for a repeat.
    func testTheNumberAndNameFieldsAreTheExchangeCursor() {
        XCTAssertEqual(EntryBar.Field.serialRcvd.esmCursor(hasExchangeField: false), .exchange)
        XCTAssertEqual(EntryBar.Field.nameRcvd.esmCursor(hasExchangeField: false), .exchange)
        // Every party with an exchange field reads exactly as before.
        XCTAssertEqual(EntryBar.Field.serialRcvd.esmCursor(hasExchangeField: true), .other)
        XCTAssertEqual(EntryBar.Field.nameRcvd.esmCursor(hasExchangeField: true), .other)
        XCTAssertEqual(EntryBar.Field.call.esmCursor(hasExchangeField: false), .call)
        XCTAssertEqual(EntryBar.Field.exchange.esmCursor(hasExchangeField: true), .exchange)
        XCTAssertEqual(EntryBar.Field.rstRcvd.esmCursor(hasExchangeField: false), .other)
    }

    /// The row is valid once the number and the name are copied, and idle —
    /// which keeps Return calling — until then.
    func testTheRowIsValidOnceNumberAndNameAreCopied() throws {
        let party = try party()
        let entry = EntryState()
        let empty = log([])
        func revalidate() { entry.revalidate(party: party, log: empty, band: .m20, modeClass: .cw) }

        revalidate()
        XCTAssertEqual(entry.exchangeStatus, .idle, "no call, nothing to judge")

        entry.call = "K1RV"
        revalidate()
        XCTAssertEqual(entry.exchangeStatus, .idle, "a call alone is still calling")

        entry.serialRcvd = "12"
        revalidate()
        XCTAssertEqual(entry.exchangeStatus, .idle, "no name yet")

        entry.nameRcvd = "PI"
        revalidate()
        XCTAssertEqual(entry.exchangeStatus, .valid([""]))
        XCTAssertTrue(entry.isNewMult, "a callsign never worked is a multiplier")

        entry.serialRcvd = "1Z"
        revalidate()
        guard case .invalid = entry.exchangeStatus else {
            return XCTFail("a number that is not a number must not log as none")
        }

        entry.serialRcvd = ""
        revalidate()
        XCTAssertEqual(entry.exchangeStatus, .idle, "the number is part of the exchange")
    }

    /// Text left in the hidden exchange field — a state remembered from
    /// another contest — is never parsed into the row.
    func testHiddenExchangeTextIsIgnored() throws {
        let entry = EntryState()
        entry.call = "K1RV"
        entry.exchange = "MA"
        entry.serialRcvd = "3"
        entry.nameRcvd = "PI"
        entry.revalidate(party: try party(), log: log([]), band: .m20, modeClass: .cw)
        XCTAssertEqual(entry.exchangeStatus, .valid([""]))
    }

    /// The dupe needs only the call, so it warns before any exchange is
    /// copied — and names no location, there being none.
    func testTheDupeWarningNeedsOnlyTheCall() throws {
        let party = try party()
        let entry = EntryState()
        let worked = log([qso("K1RV", band: .m20)])
        entry.call = "K1RV"

        entry.revalidate(party: party, log: worked, band: .m20, modeClass: .cw)
        XCTAssertEqual(entry.dupeWarning, "DUPE: K1RV already worked on 20m CW")

        entry.revalidate(party: party, log: worked, band: .m40, modeClass: .cw)
        XCTAssertNil(entry.dupeWarning, "another band is another contact")
        XCTAssertFalse(entry.isNewMult, "but the same callsign is no new multiplier")
    }

    // MARK: Scoring

    /// Rows that carry no location either way score: a point each, and the
    /// callsign is the multiplier.
    func testRowsWithoutALocationScore() throws {
        let score = ScoreEngine.score(log: log([
            qso("K1RV", band: .m20),
            qso("K1RV", band: .m40),
            qso("N1DC", band: .m20),
            qso("N1DC", band: .m20),
        ]), party: try party())
        XCTAssertEqual(score.validQSOs, 3)
        XCTAssertEqual(score.dupeCount, 1)
        XCTAssertEqual(score.multiplierKeys.count, 2)
        XCTAssertEqual(score.total, 6)
    }

    // MARK: Export and editing

    /// The QSO line carries the exchange in sent order and no location
    /// column; the header's LOCATION is the station profile's state, since
    /// the contest never asked for one.
    func testCabrilloHasNoLocationColumn() throws {
        let party = try party()
        let contest = log([qso("K1RV", serial: 5)])
        let export = CabrilloExporter.export(log: contest, party: party,
                                             score: ScoreEngine.score(log: contest, party: party))
        XCTAssertTrue(export.contains("LOCATION: TX\n"), export)
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        let fields = line.split(separator: " ").map(String.init)
        XCTAssertEqual(Array(fields.suffix(6)), ["KE5CW", "TOM", "1", "K1RV", "PI", "5"])
    }

    func testCabrilloLocationFallsBackToDXWithoutAProfileState() throws {
        let party = try party()
        let contest = log([qso("K1RV")], state: "")
        let export = CabrilloExporter.export(log: contest, party: party,
                                             score: ScoreEngine.score(log: contest, party: party))
        XCTAssertTrue(export.contains("LOCATION: DX\n"), export)
    }

    func testBulkEditOffersNoLocation() throws {
        XCTAssertFalse(BulkEdit.fields(for: try party()).contains(.myLoc))
        XCTAssertTrue(BulkEdit.fields(for: try party("", classes: #"["state"]"#)).contains(.myLoc))
        XCTAssertTrue(BulkEdit.fields(for: nil).contains(.myLoc))
    }

    func testTheLogSummaryReadsNumberAndName() throws {
        let row = qso("K1RV", serial: 5)
        XCTAssertEqual(ExchangeSummary.received(row, party: try party()), "5 PI")
    }
}
