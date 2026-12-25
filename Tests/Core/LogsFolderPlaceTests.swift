import XCTest
@testable import QSOPartyLogger

final class LogsFolderPlaceTests: XCTestCase {
    private typealias Place = LogsFolderPlace

    func testAFolderIsNamedTheWayFinderDoes() {
        let cloud = Place(path: "/Users/op/Library/Mobile Documents/com~apple~CloudDocs/Radio/Logs/", isInICloud: true)
        XCTAssertEqual(cloud.kind, .iCloudDrive)
        XCTAssertEqual(cloud.trail, "iCloud Drive ▸ Radio ▸ Logs")
        let documents = Place(path: "/Users/op/Documents/Logs", isInICloud: true)
        XCTAssertEqual(documents.kind, .iCloudDrive)
        XCTAssertEqual(documents.trail, "iCloud Drive ▸ Documents ▸ Logs")
        let local = Place(path: "/Users/op/Documents/Logs")
        XCTAssertEqual(local.kind, .thisMac)
        XCTAssertEqual(local.trail, "Documents ▸ Logs")
    }

    func testOtherServicesGoByTheirOwnNames() {
        let drive = Place(path: "/Users/op/Library/CloudStorage/GoogleDrive-op@example.com/My Drive/Logs")
        XCTAssertEqual(drive.kind, .synced("Google Drive"))
        XCTAssertEqual(drive.trail, "Google Drive ▸ My Drive ▸ Logs", "no address on screen")
        XCTAssertEqual(Place(path: "/Users/op/Library/CloudStorage/Dropbox/Logs").kind, .synced("Dropbox"))
        XCTAssertFalse(drive.explanation.contains("iCloud"))
    }

    func testAFolderThatCanGoAwaySaysSo() {
        XCTAssertEqual(Place(path: "/Volumes/shack/Logs", isOnServer: true).kind, .server)
        let stick = Place(path: "/Volumes/FD STICK/Logs")
        XCTAssertEqual(stick.kind, .drive("FD STICK"))
        XCTAssertEqual(stick.trail, "FD STICK ▸ Logs")
        let gone = Place(path: "/Volumes/FD STICK/Logs", exists: false)
        XCTAssertEqual(gone.kind, .missing)
        XCTAssertEqual(gone.trail, "FD STICK ▸ Logs", "still says which")
    }
}
