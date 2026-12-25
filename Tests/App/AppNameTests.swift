import XCTest

/// The app was renamed from QSO Party Logger on 2026-12-25, for the people who
/// read it only. What installed copies, saved logs and settings are found by
/// kept the old name, and these say so. Read from the bundle the tests are
/// hosted in.
final class AppNameTests: XCTestCase {

    func testPeopleSeeTheNewName() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "KE5CW Contest Logger")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String, "KE5CW Contest Logger")
    }

    /// Finder and the Dock show the localized name only while the plain one is
    /// the file's own name.
    func testFinderIsAllowedToShowIt() {
        let plain = Bundle.main.infoDictionary
        XCTAssertEqual(plain?["CFBundleDisplayName"] as? String,
                       Bundle.main.bundleURL.deletingPathExtension().lastPathComponent)
        XCTAssertEqual(plain?["LSHasLocalizedDisplayName"] as? Bool, true)
    }

    /// Settings, the sandbox container and the updater all go by this one. A
    /// prefix, because a test run beside an open copy adds its own ending.
    func testTheIdentityDidNotChange() throws {
        XCTAssertTrue(try XCTUnwrap(Bundle.main.bundleIdentifier).hasPrefix("org.b5n.QSOPartyLogger"))
    }

    func testSavedLogsStillBelongToTheApp() throws {
        let types = try XCTUnwrap(
            Bundle.main.object(forInfoDictionaryKey: "UTExportedTypeDeclarations") as? [[String: Any]])
        let log = try XCTUnwrap(types.first { $0["UTTypeIdentifier"] as? String == "org.b5n.qsopartylogger.log" })
        let tags = try XCTUnwrap(log["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(tags["public.filename-extension"] as? [String], ["qplog"])
    }
}
