import XCTest
@testable import QSOPartyLogger

final class ContestCatalogStandaloneTests: XCTestCase {
    /// The Setup picker's tail section: v2-only contests — ids no
    /// PartyDefinition claims. POTA and the Special Event Station log today;
    /// every party stays in the party rows it has always had.
    func testStandaloneIsExactlyPotaAndTheEventLog() {
        let standalone = ContestCatalog.standalone(bundle: .main)
        XCTAssertEqual(standalone.map(\.id), ["arrl10m", "arrl160", "arrlfd", "arrldxcw", "arrldxssb", "arrlsscw", "arrlssssb", "arrlrtty", "cqwpxrtty", "pota", "specialevent", "tspota", "wfd"])
        let partyIDs = Set(PartyCatalog.loadBundled(bundle: .main).map(\.id))
        XCTAssertTrue(partyIDs.isDisjoint(with: standalone.map(\.id)))
    }
}
