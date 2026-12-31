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

    private final class Station { var operating = false, contesting = false }

    private func make(_ engine: FakeEngine?, _ station: Station) -> AppUpdater {
        AppUpdater(engine: engine, isOperating: { _ in station.operating || station.contesting },
                   isContesting: { _ in station.contesting })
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

    func testStartedTwiceTheEngineStartsOnce() {
        let engine = FakeEngine(), updater = make(engine, Station())
        updater.start(); updater.start()
        XCTAssertEqual(engine.starts, 1)
        XCTAssertEqual(engine.background, 0, "nothing is checked in the first instant")
    }

    func testItLooksEachTimeTheAppOpensHoweverRecentTheLastCheck() {
        let engine = FakeEngine(), updater = make(engine, Station())
        engine.lastCheck = Date()
        updater.start()
        updater.startupTick()
        XCTAssertEqual(engine.background, 1)
        updater.tick()
        XCTAssertEqual(engine.background, 1, "after that, once a day")
    }

    /// A log window connects the radio as it opens. Held by that, an app
    /// whose radio stays connected would never look.
    func testARadioThatConnectedAsTheAppOpenedDoesNotHoldTheStartupCheck() {
        let engine = FakeEngine(), station = Station(), updater = make(engine, station)
        station.operating = true
        updater.start()
        updater.startupTick()
        XCTAssertEqual(engine.background, 1)
        engine.onPending?(.installsOnQuit(version: "1.17.0"))
        XCTAssertNil(updater.notice, "and nothing is said while the radio is connected")
    }

    func testOpenedDuringAContestTheStartupCheckWaitsForItsEnd() {
        let engine = FakeEngine(), station = Station(), updater = make(engine, station)
        engine.lastCheck = Date()
        station.contesting = true
        updater.start()
        updater.startupTick(); updater.tick()
        XCTAssertEqual(engine.background, 0)
        station.contesting = false
        updater.tick()
        XCTAssertEqual(engine.background, 1)
    }

    func testAskedForBeforeTheStartupCheckItIsNotLookedForTwice() {
        let engine = FakeEngine(), updater = make(engine, Station())
        engine.lastCheck = Date()
        updater.start()
        updater.checkNow()
        updater.startupTick()
        XCTAssertEqual(engine.asked, 1)
        XCTAssertEqual(engine.background, 0)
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
