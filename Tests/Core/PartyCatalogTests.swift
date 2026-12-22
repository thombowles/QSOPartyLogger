import XCTest
@testable import QSOPartyLogger

final class PartyCatalogTests: XCTestCase {

    func loadedParty(_ id: String) throws -> PartyDefinition {
        let party = PartyCatalog.party(id: id)
        return try XCTUnwrap(party, "bundled party '\(id)' should load")
    }

    func testBundledPartiesLoad() throws {
        let parties = PartyCatalog.loadBundled()
        XCTAssertEqual(
            Set(parties.map(\.id)),
            ["alqp", "arqp", "azqp", "bcqp", "coqp", "cqp", "deqp", "fobb", "fqp", "gaqp", "hqp", "iaqp", "in7qpne", "idqp", "ilqp", "inqp", "ksqp", "kyqp", "mdc",
             "meqp", "miqp",
             "laqp", "mnqp", "moqp", "msqp", "naqpcw", "naqprtty", "naqpssb", "ncqp", "ndqp", "neqp", "newenglandqp", "nhqp", "nmqp", "njqp", "nyqp", "ohqp", "okqp", "oqp", "paqp", "qcqp", "scqp", "sdqp", "sevenqp", "skeeter", "sst", "mst", "cwt", "tnqp", "tqp", "vaqp", "vtqp",
             "warun", "wiqp", "wrt"]
        )
    }

    /// TQP writes the restriction into the QSO points rule itself: a non-Texas
    /// station counts points only "with any Texas station". A non-Texas contact
    /// is therefore worth nothing, and the flag suppresses points, multipliers
    /// and dupe accounting for it.
    func testTexasRestrictsOutOfStateCreditToTexasContacts() throws {
        let tqp = try XCTUnwrap(PartyCatalog.party(id: "tqp"))
        XCTAssertTrue(tqp.outStateWorksHomeStationsOnly)
        XCTAssertEqual(tqp.multipliers.outState.classes, [.county],
                       "a non-Texas entrant's only multiplier is Texas counties")
    }

    /// Which parties restrict an out-of-state entrant to home-state contacts.
    /// The flag suppresses points, multipliers and dupe accounting for every
    /// other row, so a party joining or leaving this list moves scores — it
    /// must be a deliberate edit backed by rule text, never incidental.
    ///
    /// Maine is the standing exception: its out-of-state entrants score each
    /// other, in the sponsor's own wording. NAQP joins it because it has no
    /// home state at all — rule 12 counts "a complete, correctly copied and
    /// logged two-way exchange between a North American station and any other
    /// station", so everyone works everyone. The Skeeter Hunt is the same
    /// shape: a QRP sprint with no home region, where every contact pays.
    /// FOBB is the third — "You run QRP CW – You can work Non-QRP Stations",
    /// and its own contacts count for both Home and Bumblebee entrants.
    /// The K1USN SST is the fourth: "1 point for each QSO regardless of QTH".
    /// ICWC's MST is the fifth: "counting 1 point per QSO", with no location
    /// in the exchange to restrict by. CWops' CWT is the sixth, in the same
    /// words — member or not, every station is a point. The WRT is the
    /// seventh: "Everyone Works Everyone", "1 Point per QSO".
    func testOutOfStateCreditRestrictionPerParty() {
        let unrestricted: Set<String> = ["cwt", "fobb", "meqp", "mst", "naqpcw", "naqprtty", "naqpssb", "skeeter", "sst", "wrt"]
        for party in PartyCatalog.loadBundled() {
            XCTAssertEqual(
                party.outStateWorksHomeStationsOnly,
                !unrestricted.contains(party.id),
                "\(party.id) changed who an out-of-state entrant may work for credit"
            )
        }
    }

    /// The three parties whose restriction was researched last, each quoting the
    /// sentence that backs it. TQP's is a points rule; the other two are the
    /// party Object, resolved by the standing precedent.
    func testLatelyResearchedRestrictionsKeepTheirMultiplierShape() throws {
        for id in ["alqp", "ksqp", "tqp"] {
            let party = try XCTUnwrap(PartyCatalog.party(id: id))
            XCTAssertTrue(party.outStateWorksHomeStationsOnly, id)
            XCTAssertEqual(
                party.multipliers.outState.classes, [.county],
                "\(id): an out-of-state entrant's only multiplier is a home-state county"
            )
        }
    }

    // MARK: Verification status (constitution Article 3)

    /// Every bundled party is either fully verified or explicitly marked
    /// `verified: partial` — the setup sheet drives its warning off this, so a
    /// party silently changing status would silently change the UI.
    func testPartialVerificationStatusPerParty() throws {
        let expectedPartial: Set<String> = [
            "azqp", "hqp", "iaqp", "ilqp", "meqp", "nhqp", "njqp", "nyqp", "paqp",
            "sdqp", "tnqp", "tqp", "vtqp", "mnqp", "bcqp", "scqp", "ncqp", "okqp", "idqp",
            "wiqp", "vaqp", "laqp", "msqp", "moqp", "nmqp", "gaqp", "ndqp", "miqp", "oqp", "qcqp", "neqp", "fqp", "sevenqp", "inqp", "deqp", "newenglandqp", "arqp", "kyqp", "in7qpne",
            "skeeter",
            // FOBB: the zero-Bumblebee log is the one reading the sponsor's
            // printed defaults and its own calculator do not settle between.
            "fobb",
            // WRT: the page names no dupe rule (read as once per band) and
            // does not say whether a VE station's "State" is its province.
            "wrt",
            // NAQP RTTY: the rules set a single operator's 10 hours but not
            // what happens to contacts past them.
            "naqprtty",
        ]
        for party in PartyCatalog.loadBundled() {
            XCTAssertEqual(
                party.isPartiallyVerified,
                expectedPartial.contains(party.id),
                "\(party.id) partial-verification status changed — update the setup sheet "
                    + "expectations and this list deliberately, not incidentally"
            )
        }
    }

    /// Provenance prose must not be able to raise a false warning: the marker is
    /// matched literally, not by searching for the word "partial".
    func testPartialMarkerIsMatchedLiterallyNotByWordSearch() throws {
        let alqp = try loadedParty("alqp")
        XCTAssertFalse(alqp.isPartiallyVerified)

        func party(notes: String) throws -> PartyDefinition {
            let json = """
            {"schemaVersion":1,"id":"n","name":"N","cabrilloContest":"N","homeState":"KS",
            "countyAbbrLength":3,"validBands":["40m"],"points":{"phone":1,"cw":1,"digital":1},
            "dupeScope":"bandMode",
            "multipliers":{"inState":{"classes":["state"],"homeStateCountsViaCounty":false,"countScope":"once"},
            "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
            "bonuses":[],"counties":[{"abbr":"ALL","name":"Allen"}],
            "notes":"\(notes)"}
            """
            return try PartyCatalog.decode(Data(json.utf8))
        }

        XCTAssertFalse(
            try party(notes: "Counties partially rebuilt from the partial county map.")
                .isPartiallyVerified,
            "the word 'partial' in prose must not trigger the warning"
        )
        XCTAssertTrue(try party(notes: "verified: partial - band list unconfirmed.").isPartiallyVerified)
        XCTAssertTrue(try party(notes: "VERIFIED: PARTIAL - shouting still counts.").isPartiallyVerified)
    }

    /// The setup sheet shows the open-question tail inline and hides the
    /// provenance paragraph behind a disclosure, so the split has to be real.
    func testOpenQuestionsAreSeparatedFromProvenance() throws {
        let hqp = try loadedParty("hqp")
        let questions = try XCTUnwrap(hqp.openQuestions, "HQP's window conflict is an open question")
        XCTAssertTrue(questions.hasPrefix("OPEN QUESTION"))
        XCTAssertTrue(questions.contains("info@hawaiiqsoparty.org"))
        XCTAssertFalse(
            questions.contains("Multiplier entities are the 14"),
            "the provenance paragraph must not leak into the inline warning"
        )

        let tnqp = try loadedParty("tnqp")
        XCTAssertTrue(try XCTUnwrap(tnqp.openQuestions).contains("before the 2027 running"))

        // Fully verified parties have provenance but nothing to act on.
        XCTAssertNil(try loadedParty("mdc").openQuestions)
        XCTAssertNil(try loadedParty("ohqp").openQuestions)
    }

    func testKSQPCountyData() throws {
        let ksqp = try loadedParty("ksqp")
        XCTAssertEqual(ksqp.counties.count, 105)
        XCTAssertEqual(Set(ksqp.counties.map(\.abbr)).count, 105, "abbrs unique")
        XCTAssertEqual(ksqp.county(for: "WYA")?.name, "Wyandotte")
        XCTAssertEqual(ksqp.county(for: "MCP")?.name, "McPherson")
        XCTAssertEqual(ksqp.county(for: "mrn")?.name, "Marion")
        XCTAssertEqual(ksqp.countyAbbrLength, 3)
        XCTAssertEqual(ksqp.homeState, "KS")
        XCTAssertEqual(ksqp.cabrilloContest, "KS-QSO-PARTY")
        XCTAssertEqual(ksqp.points.points(for: .phone), 2)
        XCTAssertEqual(ksqp.points.points(for: .cw), 3)
        XCTAssertEqual(ksqp.points.points(for: .digital), 3)
        XCTAssertEqual(ksqp.oneByOne?.words.count, 4)
        XCTAssertEqual(ksqp.oneByOne?.wildcard, "KS0KS")
        XCTAssertEqual(ksqp.bonuses, [.workStation(call: "KS0KS", points: 100, scope: .once)])
        XCTAssertTrue(ksqp.multipliers.inState.homeStateCountsViaCounty)
        XCTAssertFalse(ksqp.validBands.contains(.m160), "KSQP has no 160m")
    }

    /// Miscellaneous rule 16: "Don’t include FT4/8 contacts in your regular KSQP
    /// log." They belong to the FT4/8 category, with its own log,
    /// YOURCALL_FT.LOG, which this app does not model. RTTY stays: "complete
    /// non-duplicate CW or RTTY contacts are worth 3 points". Re-read
    /// 2026-12-02. A contact logged in FT8 or FT4 anyway earns nothing in the
    /// regular log.
    func testKSQPKeepsFT4AndFT8OutOfTheRegularLog() throws {
        let ksqp = try loadedParty("ksqp")
        XCTAssertEqual(ksqp.excludedRawModes, ["FT8", "FT4"],
                       "'Don’t include FT4/8 contacts in your regular KSQP log.'")
        XCTAssertEqual(ModeCatalog.offered(for: ksqp), ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"],
                       "'complete non-duplicate CW or RTTY contacts are worth 3 points'")

        let t = Date(timeIntervalSince1970: 1_788_013_920)  // 2026-08-29 14:32Z
        var log = ContestLog(partyID: "ksqp")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = [
            QSO(timestampUTC: t, call: "W0FT", band: .m20, modeClass: .digital, rawMode: "FT8",
                rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "MRN"),
            QSO(timestampUTC: t.addingTimeInterval(60), call: "W0RY", band: .m20, modeClass: .digital,
                rawMode: "RTTY", rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "SED"),
        ]
        let s = ScoreEngine.score(log: log, party: ksqp)
        XCTAssertEqual(s.invalidModeCount, 1, "'Don’t include FT4/8 contacts in your regular KSQP log.'")
        XCTAssertEqual(s.qsoPoints, 3, "the RTTY contact's 3 alone")
        XCTAssertEqual(s.multiplierCount, 1, "Sedgwick only: a barred contact works no county")

        // And out of the Cabrillo file, which is what the sentence asks
        // (2026-12-02). The ADIF keeps it.
        XCTAssertTrue(ksqp.cabrilloOmitsExcludedModes)
        let cabrillo = CabrilloExporter.export(log: log, party: ksqp, score: s)
        XCTAssertFalse(cabrillo.contains("W0FT"), "'Don’t include FT4/8 contacts in your regular KSQP log.'")
        XCTAssertTrue(cabrillo.contains("W0RY"))
        XCTAssertTrue(AdifExporter.export(log: log, party: ksqp).contains("W0FT"), "the ADIF keeps every row")
        let notes = try XCTUnwrap(ksqp.notes)
        XCTAssertTrue(notes.contains("the Cabrillo export leaves it out, as the sponsor asks"))
        XCTAssertFalse(notes.contains("KEEP FT8/FT4 OUT OF THIS LOG"))
    }

    /// FT4/8 Single-Op is a second entry beside the regular one, "Only one
    /// entry per call sign is allowed plus one FT4/8 entry", with its own log
    /// and its own count, which one party definition cannot hold. It is
    /// recorded as a quiet caveat, as NEQP's FT8/FT4 competition is: it costs
    /// the regular log nothing, so it raises no warning (Tom, 2026-12-02).
    func testKSQPRecordsItsFT4And8CategoryAsAQuietCaveat() throws {
        let ksqp = try loadedParty("ksqp")
        XCTAssertEqual(ksqp.caveats.map(\.kind), [.cosmetic])
        XCTAssertTrue(ksqp.blockingCaveats.isEmpty, "a second entry costs the regular log nothing")
        let detail = try XCTUnwrap(ksqp.caveats.first?.detail)
        XCTAssertTrue(detail.contains("'Only one entry per call sign is allowed plus one FT4/8 entry'"))
        XCTAssertTrue(detail.contains("named YOURCALL_FT.LOG'"))
        XCTAssertTrue(detail.contains("'counting non-duplicate contacts (no multipliers)'"))
        XCTAssertFalse(ksqp.isPartiallyVerified, "a recorded limitation is not an unconfirmed rule")
    }

    func testTQPCountyData() throws {
        let tqp = try loadedParty("tqp")
        XCTAssertEqual(tqp.counties.count, 254)
        XCTAssertEqual(Set(tqp.counties.map(\.abbr)).count, 254)
        XCTAssertEqual(tqp.county(for: "DSMI")?.name, "Deaf Smith")
        XCTAssertEqual(tqp.county(for: "EPAS")?.name, "El Paso")
        XCTAssertEqual(tqp.county(for: "TGRE")?.name, "Tom Green")
        XCTAssertEqual(tqp.county(for: "BEE")?.name, "Bee")
        XCTAssertEqual(tqp.county(for: "HARR")?.name, "Harris")
        XCTAssertEqual(tqp.county(for: "HRSN")?.name, "Harrison")
        XCTAssertEqual(tqp.countyAbbrLength, 4)
        XCTAssertEqual(tqp.bonuses, [.mobileCountyCount(per: 5, points: 500)])
    }

    func testOutStateTokensExcludeHomeState() throws {
        let ksqp = try loadedParty("ksqp")
        XCTAssertFalse(ksqp.validOutStateTokens.contains("KS"))
        XCTAssertTrue(ksqp.validOutStateTokens.contains("TX"))
        XCTAssertTrue(ksqp.validOutStateTokens.contains("ON"))
        XCTAssertTrue(ksqp.validOutStateTokens.contains("DX"))
        XCTAssertTrue(ksqp.validOutStateTokens.contains("DC"))
        XCTAssertEqual(MultClass.canadianProvinces.count, 13)
        XCTAssertEqual(MultClass.usStates.count, 50)
    }

    func testDuplicateAbbreviationRejected() throws {
        let json = """
        {"schemaVersion":1,"id":"bad","name":"Bad","cabrilloContest":"BAD","homeState":"KS",
        "countyAbbrLength":3,"validBands":["40m"],"points":{"phone":1,"cw":1,"digital":1},
        "dupeScope":"bandMode",
        "multipliers":{"inState":{"classes":["state"],"homeStateCountsViaCounty":false,"countScope":"once"},
        "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
        "bonuses":[],
        "counties":[{"abbr":"ALL","name":"Allen"},{"abbr":"ALL","name":"Other"}]}
        """
        XCTAssertThrowsError(try PartyCatalog.decode(Data(json.utf8))) { error in
            XCTAssertEqual(error as? PartyValidationError, .duplicateAbbreviation("ALL"))
        }
    }

    func testBonusRuleRoundTrip() throws {
        let rules: [BonusRule] = [
            .workStation(call: "KS0KS", points: 100, scope: .once),
            .mobileCountyCount(per: 5, points: 500),
        ]
        let data = try JSONEncoder().encode(rules)
        let decoded = try JSONDecoder().decode([BonusRule].self, from: data)
        XCTAssertEqual(decoded, rules)
    }

    /// A party file that passes the v1 checks but cannot lower into the model
    /// is refused at load with the model's own error, not scored silently.
    func testDecodeRefusesAPartyThatDoesNotLower() throws {
        // An alias that targets a state the party excludes: the v1 schema
        // allows it, the model's token set cannot express it.
        let json = """
        {"schemaVersion":1,"id":"nl","name":"No Lower","cabrilloContest":"NL","homeState":"KS","countyAbbrLength":3,
         "counties":[{"abbr":"MRN","name":"Marion"}],"excludedStateTokens":["MD"],"stateAliases":{"DC":"MD"},
         "validBands":["20m"],"allowedModes":["cw"],"points":{"phone":1,"cw":1,"digital":1},"dupeScope":"bandMode",
         "multipliers":{"inState":{"classes":["state"],"homeStateCountsViaCounty":false,"countScope":"once"},
                        "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
         "bonuses":[]}
        """
        XCTAssertThrowsError(try PartyCatalog.decode(Data(json.utf8))) { error in
            XCTAssertTrue(error is ContestValidationError, "\(error)")
        }
    }

    func testBundledLoadIsMemoised() {
        let a = PartyCatalog.loadBundled(), b = PartyCatalog.loadBundled()
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(a.count, 55)
    }
}
