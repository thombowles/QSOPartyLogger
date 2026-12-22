import XCTest
@testable import QSOPartyLogger

/// `AppUpdater` over a fake engine: no Sparkle, no network, no window.
@MainActor
final class AppUpdaterTests: XCTestCase {

    private final class FakeEngine: UpdateEngine {
        struct Refused: Error {}
        var lastCheck: Date?
        var isBusy = false
        var onPending: ((UpdatePolicy.Pending) -> Void)?
        var refusesToStart = false
        var starts = 0, background = 0, asked = 0
        func start() throws { starts += 1; if refusesToStart { throw Refused() } }
        func checkInBackground() { background += 1 }
        func checkNow() { asked += 1 }
    }

    private final class Station { var operating = false }

    private func make(_ engine: FakeEngine?, _ station: Station) -> AppUpdater {
        AppUpdater(engine: engine, isOperating: { _ in station.operating })
    }

    func testABuildWithNoFeedDoesNothing() {
        let updater = make(nil, Station())
        updater.start(); updater.tick(); updater.checkNow()
        XCTAssertFalse(updater.isAvailable)
        XCTAssertNil(updater.notice)
    }

    /// The test host is a build with no feed, so nothing here can reach out.
    func testThisBuildHasNoFeed() {
        XCTAssertNil(SparkleUpdateEngine.ifConfigured())
    }

    func testEveryWindowMayStartItAndTheEngineStartsOnce() {
        let engine = FakeEngine(), updater = make(engine, Station())
        updater.start(); updater.start()
        XCTAssertEqual(engine.starts, 1)
        XCTAssertEqual(engine.background, 0, "nothing is checked as a window opens")
    }

    func testAContestHoldsTheCheckAndItGoesOutWhenTheContestEnds() {
        let engine = FakeEngine(), station = Station(), updater = make(engine, station)
        updater.start()
        station.operating = true
        updater.tick()
        XCTAssertEqual(engine.background, 0)
        station.operating = false
        updater.tick()
        XCTAssertEqual(engine.background, 1)
    }

    func testABusyEngineIsLeftAlone() {
        let engine = FakeEngine(), updater = make(engine, Station())
        updater.start()
        engine.isBusy = true
        updater.tick()
        XCTAssertEqual(engine.background, 0)
    }

    /// A radio connected while the download was running: it lands unseen, and
    /// the line appears once the operating is over.
    func testTheNoticeIsHiddenWhileOperating() {
        let engine = FakeEngine(), station = Station(), updater = make(engine, station)
        updater.start()
        updater.tick()
        station.operating = true
        updater.tick()
        engine.onPending?(.installsOnQuit(version: "1.12.0"))
        XCTAssertNil(updater.notice)
        station.operating = false
        updater.tick()
        XCTAssertEqual(updater.notice, "Version 1.12.0 installs when you quit")
        XCTAssertEqual(engine.background, 1, "and it does not look again")
    }

    func testTheOperatorMayAlwaysAsk() {
        let engine = FakeEngine(), station = Station(), updater = make(engine, station)
        station.operating = true
        updater.checkNow()
        XCTAssertEqual(engine.asked, 1)
    }

    func testAnEngineThatWillNotStartIsNeverAskedToCheck() {
        let engine = FakeEngine(), updater = make(engine, Station())
        engine.refusesToStart = true
        updater.start(); updater.tick(); updater.checkNow()
        XCTAssertEqual(engine.background + engine.asked, 0)
    }
}
