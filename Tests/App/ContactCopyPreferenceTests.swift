import XCTest
@testable import QSOPartyLogger

/// The one preference behind linked copies between open logs — on unless
/// the operator turns it off, under its own key.
final class ContactCopyPreferenceTests: XCTestCase {

    /// A fixed suite name — `removePersistentDomain` leaves the plist behind,
    /// so a per-run UUID would litter Preferences (see PreferenceIsolationTests).
    private func scratchStore() throws -> UserDefaults {
        let suiteName = "org.b5n.QSOPartyLogger.tests.contactcopy"
        UserDefaults().removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        return try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    @MainActor
    func testAnEmptyStoreIsOn() throws {
        XCTAssertTrue(AppSettings(defaults: try scratchStore()).copyContactsToInStateLogs)
    }

    @MainActor
    func testOffPersistsUnderItsOwnKey() throws {
        let scratch = try scratchStore()
        let settings = AppSettings(defaults: scratch)
        settings.copyContactsToInStateLogs = false
        XCTAssertEqual(scratch.object(forKey: "copyContactsToInStateLogs") as? Bool, false)
        XCTAssertFalse(AppSettings(defaults: scratch).copyContactsToInStateLogs)
    }
}
