import XCTest
@testable import QSOPartyLogger

/// What a log's contest offers the pickers and filters. A party answers for
/// itself as it always has; a contest that is its own rules answers from its
/// own file; POTA and a special event — which list every band and all three
/// classes — are offered exactly what a log with no contest is.
final class ContestOfferTests: XCTestCase {
    typealias C = OwnExchangeContests

    func testAOneBandContestOffersItsOneBand() throws {
        XCTAssertEqual(ContestOffer.bands(party: nil, standalone: try C.oneSixty()), [.m160])
        XCTAssertEqual(ContestOffer.bands(party: nil, standalone: try C.tenMeter()), [.m10])
        XCTAssertEqual(ContestOffer.bands(party: nil, standalone: try C.dx()), [.m40, .m20, .m15])
    }

    func testAPartyAnswersForItselfAndNoContestOffersEverything() throws {
        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        XCTAssertEqual(ContestOffer.bands(party: ksqp, standalone: nil), ksqp.validBands)
        XCTAssertEqual(ContestOffer.bands(party: ksqp, standalone: try C.oneSixty()), ksqp.validBands,
                       "a party is never overruled")
        XCTAssertEqual(ContestOffer.modes(party: ksqp, standalone: nil), ModeCatalog.offered(for: ksqp))
        XCTAssertEqual(ContestOffer.modeClasses(party: ksqp, standalone: nil), ksqp.allowedModeClasses)
        XCTAssertEqual(ContestOffer.excludedRawModes(party: ksqp, standalone: nil), ksqp.excludedRawModes)

        XCTAssertEqual(ContestOffer.bands(party: nil, standalone: nil), Band.allCases)
        XCTAssertEqual(ContestOffer.modes(party: nil, standalone: nil), ModeCatalog.offered(for: nil))
        XCTAssertNil(ContestOffer.modeClasses(party: nil, standalone: nil))
        XCTAssertEqual(ContestOffer.excludedRawModes(party: nil, standalone: nil), [])
    }

    /// The two bundled report-only contests must see no change: same bands in
    /// the same order, same modes.
    func testPotaAndASpecialEventAreOfferedWhatTheyAlwaysWere() throws {
        for id in ["pota", "specialevent"] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            XCTAssertEqual(ContestOffer.bands(party: nil, standalone: contest), Band.allCases, id)
            XCTAssertEqual(ContestOffer.modes(party: nil, standalone: contest), ModeCatalog.offered(for: nil), id)
            XCTAssertEqual(ContestOffer.modeClasses(party: nil, standalone: contest).map(Set.init),
                           Set(ModeClass.allCases), id)
            XCTAssertEqual(ContestOffer.excludedRawModes(party: nil, standalone: contest), [], id)
            for band in Band.allCases {
                XCTAssertNil(ContestOffer.contestRefusing(band, party: nil, standalone: contest), "\(id) \(band)")
            }
        }
    }

    func testAContestOffersTheModesOfItsClasses() throws {
        XCTAssertEqual(ContestOffer.modes(party: nil, standalone: try C.dx()), ["CW"])
        XCTAssertEqual(ContestOffer.modes(party: nil, standalone: try C.tenMeter()), ["CW", "SSB", "FM", "AM"])
        XCTAssertEqual(ContestOffer.modeClasses(party: nil, standalone: try C.tenMeter()), [.cw, .phone])
    }

    func testAContestsOwnRawModeListsReachThePicker() throws {
        func contest(allowed: [String]? = nil, excluded: [String] = []) throws -> ContestDefinition {
            let c = ContestDefinition(
                id: "t-modes", name: "Test Modes", family: .dx, bands: [.m20], modeClasses: [.cw, .phone, .digital],
                allowedRawModes: allowed, excludedRawModes: excluded, sides: C.oneSide,
                exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()]),
                           ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()])],
                multipliers: [], points: [PointRule(points: 1)], dupe: DupeRule(scope: .bandMode),
                cabrillo: CabrilloSpec(contest: "TEST-MODES", location: .state))
            try c.validate()
            return c
        }
        XCTAssertEqual(ContestOffer.modes(try contest(excluded: ["FT8", "ft4"])),
                       ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"],
                       "barred as ModeCatalog bars a party's: by the upper-cased name")
        XCTAssertEqual(ContestOffer.modes(try contest(allowed: ["cw", "RTTY"])), ["CW", "RTTY"])
        XCTAssertEqual(ContestOffer.modes(try contest(allowed: ["OLIVIA"])), ["OLIVIA"],
                       "a mode the app does not offer by name is shown rather than an empty picker")
        XCTAssertEqual(ContestOffer.excludedRawModes(party: nil, standalone: try contest(excluded: ["FT8"])), ["FT8"])
    }

    func testTheRadioBarsNoteNamesTheContestThatRefusesTheBand() throws {
        let oneSixty = try C.oneSixty()
        XCTAssertNil(ContestOffer.contestRefusing(.m160, party: nil, standalone: oneSixty))
        XCTAssertEqual(ContestOffer.contestRefusing(.m20, party: nil, standalone: oneSixty), "Test 160-Meter Contest")
        XCTAssertNil(ContestOffer.contestRefusing(.m20, party: nil, standalone: nil))

        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        let refused = try XCTUnwrap(Band.allCases.first { !ksqp.validBands.contains($0) })
        XCTAssertEqual(ContestOffer.contestRefusing(refused, party: ksqp, standalone: nil), ksqp.name)
        XCTAssertNil(ContestOffer.contestRefusing(ksqp.validBands[0], party: ksqp, standalone: nil))
    }
}
