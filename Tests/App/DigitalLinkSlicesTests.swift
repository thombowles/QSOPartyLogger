import SwiftUI
import XCTest
@testable import QSOPartyLogger

/// Setup for several slices: which WSJT-X belongs to which, whether each is
/// running and reporting here, and what is said when one is not.
@MainActor
final class DigitalLinkSlicesTests: XCTestCase {

    private static let sliceB = "WSJT-X - SliceB"
    private static let peerB = UDPPeer(host: "127.0.0.1", port: 50_999)

    private func hearB(_ h: DigitalLinkHarness, id: String = sliceB, dialHz: UInt64 = 7_074_000) async {
        await h.datagram(WSJTXWire.heartbeat(id: id), from: Self.peerB)
        await h.datagram(WSJTXWire.status(id: id, dialHz: dialHz), from: Self.peerB)
    }

    // MARK: The rows

    func testTwoSlicesReportingAreEachOnTheirOwnRow() async {
        let h = DigitalLinkHarness()
        h.programCount = 2
        await h.linked(.init(udpPort: 2238, slices: 2))
        await hearB(h)
        let rows = h.link.sliceSetup(count: 2)
        XCTAssertEqual(rows.map(\.letter), ["A", "B"])
        XCTAssertEqual(rows.map(\.program), ["WSJT-X", "SliceB"])
        XCTAssertEqual(rows.map(\.report), [.reporting, .reporting])
        XCTAssertEqual(rows.map(\.place), ["FT8  14.074 MHz  20m", "FT8  7.074 MHz  40m"])
        XCTAssertEqual(rows.map(\.radioIsRight), [true, true])
        XCTAssertNil(h.link.unheardNote)
        h.link.stop()
        XCTAssertEqual(h.link.sliceSetup(count: 2).map(\.report), [.notLinked, .notLinked])
    }

    func testARigNameOfTheOperatorsOwnTakesTheFirstSliceLeftOver() async {
        let h = DigitalLinkHarness()
        h.programCount = 3
        await h.linked(.init(slices: 3))
        await hearB(h, id: "WSJT-X - Forty")
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB))
        XCTAssertEqual(h.link.sliceSetup(count: 3).map(\.program), ["WSJT-X", "SliceB", "Forty"])
        XCTAssertEqual(h.link.sliceSetup(count: 1).map(\.program), ["WSJT-X"])
        h.link.stop()
    }

    func testTheRadioTicksOnlyOnWhatTheReportsShow() async {
        let h = DigitalLinkHarness()
        h.programCount = 2
        await h.linked(.init(slices: 2))
        await hearB(h, dialHz: 14_074_000)
        XCTAssertEqual(h.link.sliceSetup(count: 2).map(\.radioIsRight), [true, false], "both are on one slice")
        await hearB(h, dialHz: 0)
        XCTAssertFalse(h.link.sliceSetup(count: 2)[1].radioIsRight, "no frequency reported")
        h.link.radioPath = .throughApp
        XCTAssertFalse(h.link.sliceSetup(count: 2)[0].radioIsRight, "this app's radio follows the picked slice")
        h.link.stop()
    }

    func testASilentSliceIsNotTicked() async {
        let h = DigitalLinkHarness()
        h.programCount = 2
        await h.linked(.init(slices: 2))
        await hearB(h)
        h.clock += 40
        await h.datagram(WSJTXWire.heartbeat())
        h.clock += 10
        h.link.tick()
        let b = h.link.sliceSetup(count: 2)[1]
        XCTAssertEqual(b.report, .silent)
        XCTAssertNil(b.place)
        XCTAssertFalse(b.radioIsRight)
        h.link.stop()
    }

    // MARK: Running, but reporting somewhere else

    /// What happened on 2026-12-29: SliceB's port was right and its UDP Server
    /// was still the network's broadcast address, so nothing reached the app.
    func testASecondWSJTXThatDoesNotReportIsNamedWithItsFix() async throws {
        let h = DigitalLinkHarness()
        h.programCount = 2
        await h.linked(.init(udpPort: 2238, slices: 2))
        h.link.tick()
        XCTAssertEqual(h.link.sliceSetup(count: 2)[1].report, .notReporting)
        XCTAssertNil(h.link.unheardNote, "it may have only just started")
        h.clock += DigitalLink.reportingGrace
        h.link.tick()
        let note = try XCTUnwrap(h.link.unheardNote)
        XCTAssertTrue(note.hasPrefix("SliceB is running but not reporting here."), note)
        XCTAssertTrue(note.contains("127.0.0.1") && note.contains("2238"), note)
        await hearB(h)
        XCTAssertNil(h.link.unheardNote, "gone as soon as it is heard")
        h.link.stop()
    }

    func testOneNotRunningIsSaidInSetupOnly() async {
        let h = DigitalLinkHarness()
        h.programCount = 1
        await h.linked(.init(slices: 2))
        h.clock += DigitalLink.reportingGrace
        h.link.tick()
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat())
        h.link.tick()
        XCTAssertEqual(h.link.sliceSetup(count: 2)[1].report, .notRunning)
        XCTAssertNil(h.link.unheardNote)
        h.link.stop()
    }

    /// Which of two missing ones is running cannot be told from a count.
    func testWithTwoMissingAndOneRunningNeitherIsNamed() throws {
        let h = DigitalLinkHarness()
        h.programCount = 1
        h.link.start(.init(slices: 2))
        h.link.tick()
        h.clock += DigitalLink.reportingGrace
        h.link.tick()
        XCTAssertEqual(h.link.sliceSetup(count: 2).map(\.report), [.notHeard, .notHeard])
        let note = try XCTUnwrap(h.link.unheardNote)
        XCTAssertTrue(note.hasPrefix("A WSJT-X is running but not reporting here."), note)
        XCTAssertEqual(h.plainLaunches, 0, "the one running may be the plain one")
        h.link.stop()
    }

    /// A WSJT-X kept for something else — WSPR, say — is nobody's business
    /// while the slices asked for are all heard.
    func testAnExtraWSJTXIsNotComplainedOf() async {
        let h = DigitalLinkHarness()
        h.programCount = 2
        await h.linked(.init(slices: 1))
        h.link.tick()
        h.clock += DigitalLink.reportingGrace
        h.link.tick()
        XCTAssertEqual(h.link.unheardPrograms, 1)
        XCTAssertNil(h.link.unheardNote)
        h.link.stop()
    }

    // MARK: Starting the plain one beside a second

    func testThePlainWSJTXIsStartedWhenOnlyTheSecondIsRunning() async {
        let h = DigitalLinkHarness()
        h.programCount = 1
        h.link.start(.init(slices: 2))
        XCTAssertEqual(h.launches, 0)
        await hearB(h)
        h.link.tick()
        XCTAssertEqual(h.plainLaunches, 0, "the plain one may yet be heard")
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB))
        h.link.tick()
        h.link.tick()
        XCTAssertEqual(h.plainLaunches, 1, "once")
        await h.datagram(WSJTXWire.heartbeat())
        let listener = h.udp
        h.link.stop()
        XCTAssertEqual(listener.sent.map(\.0), [WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3)],
                       "the one this app started is closed, and SliceB is left open")
    }

    func testThePlainWSJTXTheOperatorQuitStaysQuit() async {
        let h = DigitalLinkHarness()
        h.programCount = 2
        await h.linked(.init(slices: 2))
        await hearB(h)
        await h.datagram(WSJTXWire.close())
        h.programCount = 1
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB))
        h.link.tick()
        XCTAssertEqual(h.plainLaunches, 0)
        h.link.stop()
    }

    func testWithOneSliceANamedWSJTXIsEnough() async {
        let h = DigitalLinkHarness()
        h.programCount = 1
        h.link.start(.init(slices: 1))
        await hearB(h)
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB))
        h.link.tick()
        XCTAssertEqual(h.plainLaunches, 0)
        h.link.stop()
    }

    // MARK: Settings

    func testChangingTheNumberOfSlicesDoesNotRestartTheLink() async {
        let h = DigitalLinkHarness()
        await h.linked(.init(slices: 1))
        h.link.start(.init(slices: 2))
        XCTAssertEqual(h.udpPorts, [2237], "the same listener")
        XCTAssertEqual(h.link.phase, .linked)
        XCTAssertEqual(h.link.slices, 2)
        h.link.start(.init(udpPort: 2238, slices: 2))
        XCTAssertEqual(h.udpPorts, [2237, 2238])
        h.link.stop()
    }

    // MARK: What Setup says

    func testTheStartCommandNamesTheSliceAndQuotesAPathThatNeedsIt() {
        XCTAssertEqual(DigitalLink.startCommand(rigName: "SliceB", appPath: "/Applications/wsjtx.app"),
                       "open -n /Applications/wsjtx.app --args --rig-name=SliceB")
        XCTAssertEqual(DigitalLink.startCommand(rigName: "SliceC", appPath: "/Applications/Tom's Radio/wsjtx.app"),
                       "open -n '/Applications/Tom'\\''s Radio/wsjtx.app' --args --rig-name=SliceC")
        XCTAssertNil(DigitalLink.rigName(slice: 0), "slice A's is the plain one")
        XCTAssertEqual(DigitalLink.rigName(slice: 7), "SliceH")
    }

    func testTwoSlicesMayNotShareACATPort() {
        let texts = ["4532", "4532", "4532"]
        XCTAssertEqual(DigitalLinkPane.catPortError(texts, slice: 1, of: 2),
                       "The same port as slice A — each slice needs its own")
        XCTAssertNil(DigitalLinkPane.catPortError(["4532", "4533", "4533"], slice: 1, of: 2),
                     "a slice not monitored is not in the way")
        XCTAssertEqual(DigitalLinkPane.catPortError(["4532", "x"], slice: 1, of: 2), DigitalLinkPane.notAPortText)
    }

    /// The pane is a popover: with every slice it can have, it must still be
    /// a height a small screen holds, and scroll.
    func testThePaneFitsASmallScreenHoweverManySlices() async {
        let h = DigitalLinkHarness()
        let before = AppSettings.shared.digitalLinkSlices
        defer { AppSettings.shared.digitalLinkSlices = before }
        for slices in [1, 2, DigitalLink.instanceLimit] {
            AppSettings.shared.digitalLinkSlices = slices
            let pane = DigitalLinkPane(link: h.link, ownership: DecodeListOwnership(link: { h.link }))
            let size = NSHostingController(rootView: pane).sizeThatFits(in: CGSize(width: 10_000, height: 10_000))
            XCTAssertEqual(size.width, 420, accuracy: 1, "\(slices) slices")
            XCTAssertLessThanOrEqual(size.height, 640, "\(slices) slices")
            XCTAssertGreaterThan(size.height, 400, "\(slices) slices")
        }
    }
}
