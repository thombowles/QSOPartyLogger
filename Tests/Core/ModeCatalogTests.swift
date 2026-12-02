import XCTest
@testable import QSOPartyLogger

/// The raw modes the app offers by name. Sponsors score three classes and say
/// in so many words which raw modes fall in each — COQP "CW and Phone (SSB, AM,
/// FM)", NYQP "Phone only (SSB, FM, AM)", NDQP "SSB/FM both counts as Phone" —
/// so every entry must classify into the class it is offered under.
final class ModeCatalogTests: XCTestCase {

    func testTheEightOfferedModesInPickerOrder() {
        XCTAssertEqual(ModeCatalog.offered, ["CW", "SSB", "FM", "AM", "RTTY", "FT8", "FT4", "PSK31"],
                       "picker order: CW, the phone modes, then digital")
    }

    func testEveryOfferedModeClassifiesWhereSponsorsPutIt() {
        let expected: [String: ModeClass] = [
            "CW": .cw, "SSB": .phone, "FM": .phone, "AM": .phone,
            "RTTY": .digital, "FT8": .digital, "FT4": .digital, "PSK31": .digital,
        ]
        for mode in ModeCatalog.offered {
            XCTAssertEqual(ModeClass.classify(rawMode: mode), expected[mode], mode)
        }
    }

    func testTheListFollowsTheContestsClasses() {
        XCTAssertEqual(ModeCatalog.offered(classes: ModeClass.allCases, excluding: []), ModeCatalog.offered)
        XCTAssertEqual(ModeCatalog.offered(classes: [.phone, .cw], excluding: []), ["CW", "SSB", "FM", "AM"],
                       "a party with no digital class offers no digital mode")
        XCTAssertEqual(ModeCatalog.offered(classes: [.cw], excluding: []), ["CW"], "NAQP CW")
        XCTAssertEqual(ModeCatalog.offered(classes: [.phone], excluding: []), ["SSB", "FM", "AM"], "NAQP SSB")
        XCTAssertEqual(ModeCatalog.offered(classes: [.digital], excluding: []), ["RTTY", "FT8", "FT4", "PSK31"], "a digital-only contest")
    }

    func testABarredModeIsNotOffered() {
        XCTAssertEqual(ModeCatalog.offered(classes: ModeClass.allCases, excluding: ["FT8", "ft4"]),
                       ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"],
                       "barred modes compare case-blind — note the lowercase ft4")
    }

    func testPickerTokenKeepsAnOfferedModeAndCollapsesTheRest() {
        for mode in ModeCatalog.offered { XCTAssertEqual(ModeCatalog.pickerToken(for: mode), mode) }
        XCTAssertEqual(ModeCatalog.pickerToken(for: "fm"), "FM", "the defect: a typed FM used to collapse to SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "USB"), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "LSB"), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "PH"), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "DIGI"), "RTTY")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "OLIVIA"), "RTTY", "an unknown word falls to its class's first entry")
    }

    func testEditListShowsARowsOwnModeWithoutRewritingIt() {
        let offered = ["CW", "SSB", "FM", "AM"]
        XCTAssertEqual(ModeCatalog.editList(offered: offered, current: "USB"), ["USB", "CW", "SSB", "FM", "AM"],
                       "a USB row from CAT shows USB, and an untouched save keeps it")
        XCTAssertEqual(ModeCatalog.editList(offered: offered, current: "FT8"), ["FT8", "CW", "SSB", "FM", "AM"],
                       "a row in a mode the party does not offer still shows what it is")
        XCTAssertEqual(ModeCatalog.editList(offered: offered, current: "FM"), offered, "nothing added when it is already there")
    }

    func testOfferedForNoPartyIsEverything() {
        XCTAssertEqual(ModeCatalog.offered(for: nil), ModeCatalog.offered, "POTA and the general contests: every mode")
    }

    func testOfferedForAPartyFollowsItsClasses() throws {
        let coqp = try XCTUnwrap(PartyCatalog.party(id: "coqp"))
        XCTAssertEqual(ModeCatalog.offered(for: coqp), ["CW", "SSB", "FM", "AM"],
                       "COQP: 'Modes. CW and Phone (SSB, AM, FM). Digital modes are not permitted.'")
    }

    /// A picker's selection must be one of its own entries, or SwiftUI renders
    /// it blank while the value still applies.
    func testPickerTokenHeldToAListNeverLeavesTheList() {
        let noDigital = ModeCatalog.offered(classes: [.phone, .cw], excluding: [])
        XCTAssertEqual(ModeCatalog.pickerToken(for: "USB", in: noDigital), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "FM", in: noDigital), "FM")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "FT8", in: noDigital), "CW",
                       "an FT8 row in a party with no digital class: the list's first entry, never a tag the picker lacks")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "FT8", in: []), "FT8", "an empty list has nothing to fall to")
    }

    // MARK: What a contact is logged as

    func testWithNoRadioTheManualPickerIsTheMode() {
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: nil, manual: "FM", digital: "FT8"), "FM")
    }

    func testTheRadiosWordStandsForEveryModeItCanName() {
        for mode in ["CW", "USB", "LSB", "FM", "AM"] {
            XCTAssertEqual(ModeCatalog.loggedRawMode(radio: mode, manual: "CW", digital: "FT8"), mode)
        }
    }

    /// Every driver reports a data mode as "RTTY" (`K3Mode.data`, Flex
    /// DIGU/DIGL): a radio cannot know what the sound card is sending.
    func testADataModeRadioLogsTheOperatorsDigitalMode() {
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: "RTTY", manual: "CW", digital: "FT8"), "FT8")
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: "RTTY", manual: "CW", digital: "RTTY"), "RTTY",
                       "the default: nothing changes until the operator says otherwise")
    }

    /// A driver that passes an unknown mode word through (the Flex driver's
    /// default) must not have it replaced: the bar shows what will be logged,
    /// and that is only a guard while it shows the truth.
    func testAWordTheAppHasNoCaseForIsLoggedAsItself() {
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: "PKT", manual: "CW", digital: "FT8"), "PKT")
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: "rtty", manual: "CW", digital: "FT8"), "FT8", "the data word, case-blind")
    }

    // MARK: What a typed mode means for the log

    func testATypedDIGIKeepsTheDigitalModeInForce() {
        XCTAssertEqual(ModeCatalog.loggedMode(forTyped: "DIGI", digitalInForce: "FT8"), "FT8")
        XCTAssertEqual(ModeCatalog.loggedMode(forTyped: "digi", digitalInForce: "RTTY"), "RTTY")
    }

    func testEveryOtherTypedModeIsItself() {
        XCTAssertEqual(ModeCatalog.loggedMode(forTyped: "FT4", digitalInForce: "FT8"), "FT4")
        XCTAssertEqual(ModeCatalog.loggedMode(forTyped: "ssb", digitalInForce: "FT8"), "SSB")
    }

    // MARK: A sponsor's barred modes

    private func party(excludedModes: String?) throws -> PartyDefinition {
        let key = excludedModes.map { ",\"excludedModes\":\($0)" } ?? ""
        let json = """
        {"schemaVersion":1,"id":"xmt","name":"Excluded Modes Test","cabrilloContest":"XMT",
        "homeState":"KS","countyAbbrLength":3,
        "validBands":["40m","20m"],
        "points":{"phone":1,"cw":1,"digital":1},"dupeScope":"bandMode"\(key),
        "multipliers":{
          "inState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"},
          "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
        "bonuses":[],
        "counties":[{"abbr":"ALL","name":"Allen"},{"abbr":"BAR","name":"Barton"}]}
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    /// Additive (Article 4): an absent key bars nothing, so every existing file
    /// behaves exactly as it did.
    func testAnAbsentKeyBarsNothing() throws {
        let p = try party(excludedModes: nil)
        XCTAssertEqual(p.excludedRawModes, [])
        XCTAssertEqual(ModeCatalog.offered(for: p), ModeCatalog.offered)
    }

    func testABarredModeLeavesThePartysPickers() throws {
        let p = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        XCTAssertEqual(p.excludedRawModes, ["FT8", "FT4"])
        XCTAssertEqual(ModeCatalog.offered(for: p), ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"])
    }

    /// Spec Open question #4, answered (a) by Tom on 2026-12-02: "Log what you
    /// declared (FT8). The row gets no points or mults, which is what those
    /// sponsors' rules say." The station's digital mode reaches the log as
    /// declared, even where the contest bars it. It is not swapped for RTTY,
    /// which would score and export `RY`. The bar says so before the contact
    /// is made, and the engine voids the row.
    func testABarredDigitalModeIsLoggedAsDeclaredAndFlagged() throws {
        let p = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        let logged = ModeCatalog.loggedRawMode(radio: "RTTY", manual: "CW", digital: "FT8")
        XCTAssertEqual(logged, "FT8", "a data-mode radio logs the declared mode, barred or not")
        XCTAssertEqual(ModeCatalog.notices(refused: nil, logged: logged, party: p),
                       ["FT8 not valid for Excluded Modes Test"],
                       "the standing note, like the band note, for as long as FT8 is what will be logged")
        XCTAssertEqual(ModeCatalog.notices(refused: nil, logged: "RTTY", party: p), [], "an offered mode says nothing")
        XCTAssertEqual(ModeCatalog.typedMode("DIGI", digitalInForce: "FT8", party: p), .refused(logged: "FT8"),
                       "DIGI means the declared mode, and that does not change to suit the contest")
        var log = ContestLog(partyID: p.id)
        log.myLocation = .inState(counties: ["ALL"])
        log.qsos = [QSO(timestampUTC: Date(timeIntervalSince1970: 1_800_000_000),
                        call: "K0ABC", band: .m20, modeClass: .digital, rawMode: logged,
                        rstSent: "599", rstRcvd: "599", myLoc: "ALL", theirLoc: "BAR")]
        let s = ScoreEngine.score(log: log, party: p)
        XCTAssertEqual(s.qsoPoints, 0, "a barred mode earns nothing")
        XCTAssertEqual(s.multiplierCount, 0)
        XCTAssertEqual(s.invalidModeCount, 1)
    }

    /// The bar's mode notes: a refusal lasts until the radio or picker next
    /// moves; the standing note lasts as long as the mode. One line when the
    /// two agree, and nothing at all for a contest that runs everything.
    func testTheRadioBarsModeNotes() throws {
        let p = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        XCTAssertEqual(ModeCatalog.notices(refused: "ft4", logged: "RTTY", party: p),
                       ["FT4 not valid for Excluded Modes Test"], "a refusal alone, while the logged mode is fine")
        XCTAssertEqual(ModeCatalog.notices(refused: "FT8", logged: "FT8", party: p),
                       ["FT8 not valid for Excluded Modes Test"], "said once, not twice")
        XCTAssertEqual(ModeCatalog.notices(refused: "FT4", logged: "FT8", party: p),
                       ["FT4 not valid for Excluded Modes Test", "FT8 not valid for Excluded Modes Test"])
        let naqpcw = try XCTUnwrap(PartyCatalog.party(id: "naqpcw"))
        XCTAssertEqual(ModeCatalog.notices(refused: nil, logged: "USB", party: naqpcw),
                       ["USB not valid for North American QSO Party, CW"],
                       "a radio sitting in a mode the contest does not run says so too")
        XCTAssertEqual(ModeCatalog.notices(refused: nil, logged: "FT8", party: nil), [],
                       "POTA and the general contests run everything")
    }

    /// One rule for the typed path: a mode is accepted exactly when the
    /// contest's pickers would offer it — its class is run, and its sponsor
    /// does not bar it. (Found in review of Task 2: a guard that consulted
    /// `excludedModes` alone would still let `FT8` into Colorado, which bars
    /// digital by class and so names no mode to exclude.)
    func testATypedModeIsAcceptedExactlyWhenThePickerWouldOfferIt() throws {
        let barred = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        XCTAssertFalse(ModeCatalog.isOffered("ft8", for: barred), "barred by name, case-blind")
        XCTAssertTrue(ModeCatalog.isOffered("RTTY", for: barred))
        XCTAssertTrue(ModeCatalog.isOffered("USB", for: barred), "USB and LSB stand or fall with SSB")
        let coqp = try XCTUnwrap(PartyCatalog.party(id: "coqp"))
        XCTAssertFalse(ModeCatalog.isOffered("RTTY", for: coqp), "COQP: 'Digital modes are not permitted.' — barred by class")
        XCTAssertTrue(ModeCatalog.isOffered("FM", for: coqp), "COQP: 'CW and Phone (SSB, AM, FM)'")
        XCTAssertTrue(ModeCatalog.isOffered("FT8", for: nil), "POTA and the general contests: everything")
        XCTAssertEqual(ModeCatalog.refusal(of: "ft8", contestName: "Idaho QSO Party"), "FT8 not valid for Idaho QSO Party")
    }

    /// The typed-mode path's whole decision. A refusal carries the word that
    /// WOULD have been logged — `DIGI` resolved first — and the view changes
    /// nothing on it: not the radio, not the picker, not the station's digital
    /// mode, which every contest tab shares.
    func testTheTypedModePathsWholeDecision() throws {
        let barred = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        XCTAssertEqual(ModeCatalog.typedMode("FT8", digitalInForce: "RTTY", party: barred), .refused(logged: "FT8"))
        XCTAssertEqual(ModeCatalog.typedMode("rtty", digitalInForce: "RTTY", party: barred), .accepted(logged: "RTTY"))
        XCTAssertEqual(ModeCatalog.typedMode("DIGI", digitalInForce: "PSK31", party: barred), .accepted(logged: "PSK31"),
                       "DIGI is the digital mode in force")
        XCTAssertEqual(ModeCatalog.typedMode("DIGI", digitalInForce: "FT8", party: barred), .refused(logged: "FT8"),
                       "and refused when that is a barred mode")
        XCTAssertEqual(ModeCatalog.typedMode("USB", digitalInForce: "RTTY", party: barred), .accepted(logged: "USB"))
        let coqp = try XCTUnwrap(PartyCatalog.party(id: "coqp"))
        XCTAssertEqual(ModeCatalog.typedMode("DIGI", digitalInForce: "RTTY", party: coqp), .refused(logged: "RTTY"),
                       "a class the contest does not run")
        XCTAssertEqual(ModeCatalog.typedMode("FT8", digitalInForce: "RTTY", party: nil), .accepted(logged: "FT8"))
    }
}
