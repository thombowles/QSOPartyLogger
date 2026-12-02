import XCTest
@testable import QSOPartyLogger

/// Texas QSO Party — the Texas DX Society's rules at txqp.net: the operating
/// rules captured 2026-07-25 (docs/research/tqp_operating_rules.txt) and the
/// rebuilt Rules page banked 2026-12-02 (docs/research/tqp_rules_2026.txt).
/// See docs/research/tqp_verify.md.
///
/// TQP's county data, out-of-state restriction and DXCC multipliers are pinned
/// in PartyCatalogTests; this file holds what the sponsor says about bands.
final class TexasQSOPartyTests: XCTestCase {

    var tqp: PartyDefinition!

    override func setUpWithError() throws {
        tqp = try XCTUnwrap(PartyCatalog.party(id: "tqp"), "bundled TQP should load")
    }

    /// "Operation on all Amateur bands is permitted, except on 60 meters, 30
    /// meters, 17 meters and 12 meters." The list stopped at 2 m until
    /// 2026-12-02, though the sentence never did.
    func testEveryBandButTheFourNamedExceptions() {
        XCTAssertEqual(
            tqp.validBands,
            [.m160, .m80, .m40, .m20, .m15, .m10, .m6, .m2, .cm125, .cm70, .cm33, .cm23])
        for excluded in [Band.m60, .m30, .m17, .m12] {
            XCTAssertFalse(tqp.validBands.contains(excluded), "\(excluded) is excepted by name")
        }
        XCTAssertEqual(
            Set(tqp.validBands).union([.m60, .m30, .m17, .m12]), Set(Band.allCases),
            "every band the app has, less the four exceptions")
    }

    /// The sentence is quoted where the operator can read it, with both of the
    /// captures that carry it.
    func testNotesCiteTheBandSentenceAndBothCaptures() {
        let notes = tqp.notes ?? ""
        XCTAssertTrue(notes.contains(
            "Operation on all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters and 12 meters."))
        XCTAssertTrue(notes.contains("fetched 2026-07-25"))
        XCTAssertTrue(notes.contains("tqp_rules_2026.txt"), "the rebuilt Rules page is banked")
        XCTAssertFalse(notes.contains("Confirm band list"), "the band list is no longer the open item")
    }

    /// Confirming the bands does not confirm the year: the current-year rules
    /// and the Cabrillo name (Appendix A of the constitution) are still open.
    func testStillPartiallyVerified() {
        XCTAssertTrue(tqp.isPartiallyVerified)
        XCTAssertTrue((tqp.notes ?? "").contains("Confirm the current-year rules before submitting."))
    }
}
