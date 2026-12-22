import XCTest
@testable import QSOPartyLogger

/// When the app may look for its own update. The rule that matters is the
/// first one: never while operating.
final class UpdatePolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3600

    private func log(from start: TimeInterval, to end: TimeInterval) -> UpdatePolicy.OpenLog {
        .init(windows: [.init(start: now.addingTimeInterval(start), end: now.addingTimeInterval(end))], lastContact: nil)
    }

    func testAConnectedRadioIsOperating() {
        XCTAssertTrue(UpdatePolicy.isOperating(radioConnected: true, logs: [], now: now))
    }

    func testAnOpenLogsRunningWindowIsOperatingAndItsEdgesAreExact() {
        func operating(_ log: UpdatePolicy.OpenLog) -> Bool {
            UpdatePolicy.isOperating(radioConnected: false, logs: [log], now: now)
        }
        XCTAssertTrue(operating(log(from: -hour, to: hour)))
        XCTAssertTrue(operating(log(from: 0, to: hour)), "the first second counts")
        XCTAssertFalse(operating(log(from: -hour, to: 0)), "the end is outside")
        XCTAssertFalse(operating(log(from: hour, to: 2 * hour)))
    }

    /// POTA and special event logs have no window.
    func testARecentContactIsOperatingWithNoWindow() {
        func operating(contactAgo: TimeInterval) -> Bool {
            let log = UpdatePolicy.OpenLog(windows: [], lastContact: now.addingTimeInterval(-contactAgo))
            return UpdatePolicy.isOperating(radioConnected: false, logs: [log], now: now)
        }
        XCTAssertTrue(operating(contactAgo: hour))
        XCTAssertFalse(operating(contactAgo: 2 * hour))
    }

    func testNothingOpenIsNotOperating() {
        XCTAssertFalse(UpdatePolicy.isOperating(radioConnected: false, logs: [], now: now))
    }

    private func shouldCheck(ago: TimeInterval?, operating: Bool = false, pending: UpdatePolicy.Pending? = nil) -> Bool {
        UpdatePolicy.shouldCheck(
            lastCheck: ago.map { now.addingTimeInterval(-$0) }, now: now, isOperating: operating, pending: pending
        )
    }

    func testChecksOnceADay() {
        XCTAssertTrue(shouldCheck(ago: nil))
        XCTAssertFalse(shouldCheck(ago: 23 * hour))
        XCTAssertTrue(shouldCheck(ago: 24 * hour))
    }

    func testNeverWhileOperatingHoweverLongItHasBeen() {
        XCTAssertFalse(shouldCheck(ago: nil, operating: true))
        XCTAssertFalse(shouldCheck(ago: 1000 * hour, operating: true))
    }

    func testNotAgainOnceAnUpdateIsWaiting() {
        XCTAssertFalse(shouldCheck(ago: 48 * hour, pending: .installsOnQuit(version: "1.12.0")))
    }

    func testALastCheckInTheFutureDoesNotStopChecks() {
        XCTAssertTrue(shouldCheck(ago: -1000 * hour))
    }

    func testTheNoticesNameTheVersion() {
        XCTAssertEqual(UpdatePolicy.Pending.installsOnQuit(version: "1.12.0").notice, "Version 1.12.0 installs when you quit")
        XCTAssertEqual(UpdatePolicy.Pending.available(version: "1.12.0").notice,
                       "Version 1.12.0 is available — Check for Updates (⌥⌘U)")
    }

    func testAContestsWindowsComeFromItsScheduleOrItsWeeklySessions() throws {
        let dated = try XCTUnwrap(ContestCatalog.contest(id: "arrl10m"))
        XCTAssertEqual(dated.scheduleWindows(around: now), try XCTUnwrap(dated.schedule))
        let weekly = try XCTUnwrap(ContestCatalog.contest(id: "cwt"))
        XCTAssertFalse(weekly.scheduleWindows(around: now).isEmpty)
        let pota = try XCTUnwrap(ContestCatalog.contest(id: "pota"))
        XCTAssertTrue(pota.scheduleWindows(around: now).isEmpty)
    }
}
