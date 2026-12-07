import XCTest
@testable import QSOPartyLogger

/// `locationAcceptsMemberNumber` — a member number in the location slot.
/// CWops' CWT: "First Name and CWops member number. Non-members will send
/// First Name, and State, Province, or DX Country prefix."
/// (docs/research/cwt_rules_2026.txt). One element, two readings, so it is
/// the location field that takes the number.
///
/// No bundled party before CWT sets it: every other party's field rejects a
/// number exactly as it did (Article 4).
final class MemberNumberLocationTests: XCTestCase {

    /// A minimal party, decoded rather than constructed.
    private func party(_ extraKeys: String = #""locationAcceptsMemberNumber": true, "dxStyle": "prefix", "dxTokenAliases": ["CWA"], "acceptsDXToken": false,"#) throws -> PartyDefinition {
        let json = """
        {
          "schemaVersion": 1, "id": "nrtest", "name": "Number Test",
          "cabrilloContest": "NRTEST", "homeState": "NA", "countyAbbrLength": 2,
          \(extraKeys)
          "validBands": ["40m", "20m"],
          "points": {"phone": 1, "cw": 1, "digital": 1},
          "dupeScope": "bandMode",
          "multipliers": {
            "inState":  {"classes": ["callsign"], "homeStateCountsViaCounty": false, "countScope": "once"},
            "outState": {"classes": ["callsign"], "homeStateCountsViaCounty": false, "countScope": "once"}
          },
          "bonuses": [], "counties": [], "hasHomeRegion": false,
          "exchangeIncludesRST": false, "exchangeIncludesName": true,
          "allowedModes": ["cw"]
        }
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    private func accepts(_ text: String, _ party: PartyDefinition) -> Bool {
        if case .success = ExchangeParser.parse(text, party: party, role: .outOfState) { return true }
        return false
    }

    private var seq: TimeInterval = 0
    private func qso(_ call: String, band: Band = .m20, their: String, mine: String = "1234") -> QSO {
        seq += 30
        return QSO(timestampUTC: Date(timeIntervalSince1970: 1_796_821_200 + seq),
                   call: call, band: band, modeClass: .cw, rawMode: "CW", freqKHz: 14_035,
                   rstSent: "599", rstRcvd: "599", nameSent: "TOM", nameRcvd: "PI",
                   myLoc: mine, theirLoc: their)
    }

    private func log(_ qsos: [QSO], mine: String = "1234") -> ContestLog {
        var station = StationProfile(callsign: "KE5CW")
        station.stateProvince = "TX"
        return ContestLog(partyID: "nrtest", station: station,
                          myLocation: .outOfState(location: mine), qsos: qsos, exchangeName: "TOM")
    }

    // MARK: The key

    func testBundledPartiesTakeNoNumber() {
        for party in PartyCatalog.loadBundled() where party.id != "cwt" {
            XCTAssertFalse(party.locationAcceptsMemberNumber, party.id)
            XCTAssertFalse(accepts("2381", party), party.id)
        }
    }

    func testWhatAMemberNumberIs() {
        for good in ["1", "12", "2381", "99999", "0012"] {
            XCTAssertTrue(PartyDefinition.isMemberNumber(good), good)
        }
        for bad in ["", "0", "000", "123456", "12A", "A12", "1.5", "-1", "١٢"] {
            XCTAssertFalse(PartyDefinition.isMemberNumber(bad), bad)
        }
    }

    /// The number rides the location slot, so a party without one — or with
    /// a member element of its own — cannot ask for it.
    func testTheKeyNeedsALocationAndNoMemberElement() {
        XCTAssertThrowsError(try party(#""locationAcceptsMemberNumber": true, "exchangeIncludesLocation": false,"#)) {
            XCTAssertEqual($0 as? PartyValidationError, .memberNumberNeedsLocation)
        }
        let member = #""memberExchange": {"term": "Club number", "shortTerm": "Nr", "memberPlural": "Members", "memberPoints": 3, "qrpPoints": 2, "otherPoints": 1, "qrpMaxWatts": {"phone": 10, "cw": 5, "digital": 5}},"#
        XCTAssertThrowsError(try party(#""locationAcceptsMemberNumber": true,"# + member)) {
            XCTAssertEqual($0 as? PartyValidationError, .memberNumberNeedsLocation)
        }
    }

    // MARK: The received exchange

    /// A number, a state, a province, a DX country prefix, or the alias.
    func testTheFieldTakesANumberOrAPlace() throws {
        let party = try party()
        for good in ["2381", "1", "MA", "ON", "DL", "G", "CWA", "cwa", " 77 "] {
            XCTAssertTrue(accepts(good, party), good)
        }
        for bad in ["ZZZ", "0", "123456", "12/34", "2381/MA", "12A"] {
            XCTAssertFalse(accepts(bad, party), bad)
        }
        guard case .success(let parsed) = ExchangeParser.parse("2381", party: party, role: .outOfState) else {
            return XCTFail("a number parses")
        }
        XCTAssertEqual(parsed.locations, ["2381"], "logged as sent")
    }

    func testWithoutTheKeyANumberIsRefused() throws {
        let plain = try party(#""dxStyle": "prefix","#)
        XCTAssertFalse(accepts("2381", plain))
        XCTAssertTrue(accepts("MA", plain))
    }

    /// The lowered contest's validator agrees with the entry row's parser,
    /// token by token.
    func testTheValidatorAgreesWithTheParser() throws {
        let party = try party()
        let contest = try PartyLowering.lower(party)
        let element = try XCTUnwrap(contest.exchange.first { $0.id == ExchangeElementID.location })
        XCTAssertEqual(element.label, "Nr or S/P/C")
        XCTAssertTrue(element.setsSent(by: ["all"]).contains(ExchangeValidator.memberNumberSet))
        for text in ["2381", "1", "0", "123456", "MA", "ON", "DL", "CWA", "ZZZ", "12/34", "2381/MA", "12A", ""] {
            let validated: Bool = { if case .success = ExchangeValidator.validate(text, element: element, contest: contest, side: "all") { true } else { false } }()
            XCTAssertEqual(validated, accepts(text, party), "\"\(text)\"")
        }
        XCTAssertEqual(ExchangeValidator.owningSet(of: "2381", element: element, contest: contest, side: "all"),
                       ExchangeValidator.memberNumberSet)
        XCTAssertEqual(ExchangeValidator.owningSet(of: "MA", element: element, contest: contest, side: "all"), "states")
    }

    // MARK: The entrant's own token

    func testAnEntrantMaySendANumberAPlaceOrAPrefix() throws {
        let party = try party()
        for good in ["1234", "TX", "ON", "DL", "CWA", "tx"] {
            XCTAssertTrue(party.acceptsEntrantToken(good), good)
        }
        for bad in ["ZZZ", "0", "", "123456"] {
            XCTAssertFalse(party.acceptsEntrantToken(bad), bad)
        }
        // Without the key the question is the one Setup always asked.
        let plain = try self.party(#""dxStyle": "prefix","#)
        XCTAssertFalse(plain.acceptsEntrantToken("1234"))
        XCTAssertFalse(plain.acceptsEntrantToken("DL"))
        XCTAssertTrue(plain.acceptsEntrantToken("TX"))
        for bundled in PartyCatalog.loadBundled() where !bundled.locationAcceptsMemberNumber {
            for token in ["TX", "ON", "DX", "DL", "1234", "ZZZ"] {
                XCTAssertEqual(bundled.acceptsEntrantToken(token), bundled.validEntrantTokens.contains(token),
                               "\(bundled.id) \(token)")
            }
        }
    }

    func testTheFieldIsLabelledForBoth() throws {
        let layout = EntryLayout(party: try party(), contest: nil, isActivation: false)
        XCTAssertTrue(layout.showsLocation)
        XCTAssertEqual(layout.locationLabel, "Nr or S/P/C")
        let plain = EntryLayout(party: try party(""), contest: nil, isActivation: false)
        XCTAssertEqual(plain.locationLabel, "Location")
    }

    // MARK: Scoring and export

    /// Nothing counts the number: a member and a non-member are each a
    /// point, and each callsign a multiplier.
    func testTheNumberCountsForNothing() throws {
        let party = try party()
        let score = ScoreEngine.score(log: log([
            qso("K1RV", their: "2381"),
            qso("N1DC", their: "MA"),
            qso("DL1ABC", their: "DL"),
            qso("K1RV", band: .m40, their: "2381"),
        ]), party: party)
        XCTAssertEqual(score.validQSOs, 4)
        XCTAssertEqual(score.qsoPoints, 4)
        XCTAssertEqual(score.multiplierKeys.count, 3)
        XCTAssertEqual(score.total, 12)
    }

    /// The QSO line carries the number as sent; the header's LOCATION is
    /// never a member number.
    func testCabrilloLocationIsNeverANumber() throws {
        let party = try party()
        let member = log([qso("K1RV", their: "2381")])
        let export = CabrilloExporter.export(log: member, party: party,
                                             score: ScoreEngine.score(log: member, party: party))
        XCTAssertTrue(export.contains("LOCATION: TX\n"), export)
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        XCTAssertEqual(Array(line.split(separator: " ").map(String.init).suffix(6)),
                       ["KE5CW", "TOM", "1234", "K1RV", "PI", "2381"])

        // A non-member's own state is a location and is written as one.
        let nonMember = log([qso("K1RV", their: "2381", mine: "OK")], mine: "OK")
        let other = CabrilloExporter.export(log: nonMember, party: party,
                                            score: ScoreEngine.score(log: nonMember, party: party))
        XCTAssertTrue(other.contains("LOCATION: OK\n"), other)
    }

    /// ADIF: the number is the received exchange string, never a state.
    func testAdifKeepsTheNumberOutOfTheStateField() throws {
        let party = try party()
        let adif = AdifExporter.export(log: log([qso("K1RV", their: "2381"), qso("N1DC", their: "MA")]), party: party)
            .lowercased()
        XCTAssertTrue(adif.contains("<srx_string:4>2381"), adif)
        XCTAssertFalse(adif.contains("<state:4>2381"))
        XCTAssertTrue(adif.contains("<state:2>ma"))
    }

    // MARK: Call history

    /// The N1MM file's one exchange column holds a number for a member and
    /// an S/P/C for a non-member; either is offered.
    func testCallHistoryOffersTheNumberOrThePlace() throws {
        let party = try party()
        let file = CallHistoryFile.parse("""
        # CWOPS
        !!Order!!,Call,Name,Exch1,UserText
        K1RV,PI,2381,
        2E0JGV,DAVID,G,
        N0XYZ,AL,XX,
        """)
        let member = try XCTUnwrap(CallHistoryFile.candidate(for: "K1RV", in: file, party: party, role: .outOfState))
        XCTAssertEqual(member.exchange, "2381")
        XCTAssertEqual(member.name, "PI")
        let nonMember = try XCTUnwrap(CallHistoryFile.candidate(for: "2E0JGV", in: file, party: party, role: .outOfState))
        XCTAssertEqual(nonMember.exchange, "G")
        let unreadable = try XCTUnwrap(CallHistoryFile.candidate(for: "N0XYZ", in: file, party: party, role: .outOfState))
        XCTAssertNil(unreadable.exchange, "a value the field would refuse is never offered")
        XCTAssertEqual(unreadable.name, "AL")
    }
}
