import XCTest
@testable import QSOPartyLogger

/// Connect starting every slice's WSJT-X, through the script the operator
/// puts in place once. No test runs the script as it is: it opens WSJT-X.
@MainActor
final class DigitalLinkStarterTests: XCTestCase {

    private static let sliceB = "WSJT-X - SliceB"
    private static let peerB = UDPPeer(host: "127.0.0.1", port: 50_999)

    private func harness(running: Int, installed: Bool = true) -> DigitalLinkHarness {
        let h = DigitalLinkHarness()
        h.programCount = running
        h.canLaunchNamed = installed
        return h
    }

    // MARK: On Connect

    func testWithNoneRunningConnectStartsOneForEachSlice() async {
        let h = harness(running: 0)
        h.link.start(.init(slices: 3))
        XCTAssertEqual(h.launches, 1)
        XCTAssertEqual(h.namedLaunches, ["SliceB", "SliceC"])
        XCTAssertEqual(h.link.sliceSetup(count: 3).map(\.report), [.starting, .starting, .starting])
        h.link.stop()
    }

    func testWithoutTheScriptOnlyThePlainOneIsStarted() {
        let h = harness(running: 0, installed: false)
        h.link.start(.init(slices: 2))
        XCTAssertEqual(h.launches, 1)
        XCTAssertEqual(h.namedLaunches, [])
        h.link.stop()
    }

    func testWithOneSliceNoOtherIsStarted() {
        let h = harness(running: 0)
        h.link.start(.init(slices: 1))
        XCTAssertEqual(h.launches, 1)
        XCTAssertEqual(h.namedLaunches, [])
        h.link.stop()
    }

    /// The plain one was open already: SliceB's follows once the one running
    /// is known not to be it, and only once.
    func testTheSecondFollowsWhenOnlyThePlainOneWasOpen() async {
        let h = harness(running: 1)
        await h.linked(.init(slices: 2))
        h.link.tick()
        XCTAssertEqual(h.namedLaunches, [], "it may be running and not heard yet")
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat())
        h.link.tick()
        h.link.tick()
        XCTAssertEqual(h.namedLaunches, ["SliceB"])
        XCTAssertEqual(h.launches + h.plainLaunches, 0)
        h.link.stop()
    }

    /// Two WSJT-X with one rig name would share one set of settings.
    func testNoneIsStartedWhileOneRunsUnheard() async {
        let h = harness(running: 2)
        await h.linked(.init(slices: 2))
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat())
        h.link.tick()
        h.link.startSlice(1)
        XCTAssertEqual(h.namedLaunches, [], "the unheard one may be SliceB's")
        h.link.stop()
    }

    func testOneTheOperatorQuitStaysQuit() async {
        let h = harness(running: 2)
        await h.linked(.init(slices: 2))
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB), from: Self.peerB)
        await h.datagram(WSJTXWire.close(id: Self.sliceB), from: Self.peerB)
        h.programCount = 1
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat())
        h.link.tick()
        XCTAssertEqual(h.namedLaunches, [])
        h.link.stop()
    }

    // MARK: Letting go

    func testDisconnectClosesTheOnesThisAppStarted() async {
        let h = harness(running: 0)
        h.link.start(.init(slices: 2))
        h.programCount = 2
        await h.datagram(WSJTXWire.heartbeat())
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB), from: Self.peerB)
        let listener = h.udp
        h.link.stop()
        XCTAssertEqual(listener.sent.map(\.0), [WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3),
                                                WSJTXCommand.close(id: Self.sliceB).encoded(schema: 3)])
        XCTAssertEqual(listener.sent.map(\.1), [WSJTXWire.peer, Self.peerB])
    }

    // MARK: Setup's button

    func testASliceAddedWhileLinkedWaitsForItsButton() async {
        let h = harness(running: 1)
        await h.linked(.init(slices: 1))
        h.link.start(.init(slices: 2))
        h.clock += DigitalLink.reportingGrace
        await h.datagram(WSJTXWire.heartbeat())
        h.link.tick()
        XCTAssertEqual(h.namedLaunches, [], "the stepper opens nothing")
        h.link.startSlice(1)
        h.link.startSlice(1)
        XCTAssertEqual(h.namedLaunches, ["SliceB"], "a second press while it starts does nothing")
        h.link.startSlice(0)
        XCTAssertEqual(h.launches + h.plainLaunches, 0)
        h.link.stop()
    }

    func testStartingEndsWhenItIsHeardOrTheGraceIsOver() async {
        let h = harness(running: 0)
        h.link.start(.init(slices: 2))
        h.programCount = 2
        await h.datagram(WSJTXWire.heartbeat())
        XCTAssertEqual(h.link.sliceSetup(count: 2).map(\.report), [.reporting, .starting])
        h.clock += DigitalLink.reportingGrace
        h.link.tick()
        XCTAssertEqual(h.link.sliceSetup(count: 2)[1].report, .notReporting)
        h.link.stop()
    }

    // MARK: A start that fails

    func testAFailedStartIsSaidAndTheLinkGoesOn() async throws {
        let h = harness(running: 0)
        h.link.start(.init(slices: 2))
        h.programCount = 1
        await h.datagram(WSJTXWire.heartbeat())
        h.link.namedLaunchFailed("SliceB", reason: "no such file")
        XCTAssertEqual(h.link.phase, .linked)
        XCTAssertEqual(h.link.startNote, "SliceB's WSJT-X did not start: no such file")
        XCTAssertEqual(h.link.sliceSetup(count: 2)[1].report, .notRunning)
        // Started by hand after all: the note goes, and it is not closed.
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB), from: Self.peerB)
        XCTAssertNil(h.link.startNote)
        let listener = h.udp
        h.link.stop()
        XCTAssertEqual(listener.sent.map(\.0), [WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3)])
    }

    // MARK: The script

    /// The command Setup hands over, run as Terminal would, into a folder
    /// with a space and a quote in its name.
    func testTheSetupCommandPutsTheScriptInPlace() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Tom's Scripts \(UUID().uuidString)/app")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        XCTAssertFalse(DigitalLink.starterIsInstalled(in: folder))
        let command = DigitalLink.starterInstallCommand(folder: folder.path)
        XCTAssertFalse(command.contains("\n"), "one line, so one Return runs it")
        XCTAssertEqual(try run("/bin/zsh", ["-f", "-c", command]).status, 0)
        XCTAssertTrue(DigitalLink.starterIsInstalled(in: folder))
        let file = folder.appendingPathComponent(DigitalLink.starterName)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
        try "#!/bin/sh\n".write(to: file, atomically: false, encoding: .utf8)
        XCTAssertFalse(DigitalLink.starterIsInstalled(in: folder), "another version's script is not this one's")
    }

    /// The script with `echo` in place of `open`: every slice's name goes
    /// through, and nothing else does.
    func testTheScriptStartsWSJTXWithASlicesNameAndNothingElse() throws {
        let script = DigitalLink.starterScript.joined(separator: "\n")
        XCTAssertFalse(script.contains("'"), "each line is quoted with them")
        XCTAssertEqual(script.components(separatedBy: "/usr/bin/open").count, 2, "one thing opened")
        let harmless = script.replacingOccurrences(of: "/usr/bin/open", with: "/bin/echo open")
        for index in 1..<DigitalLink.instanceLimit {
            let name = try XCTUnwrap(DigitalLink.rigName(slice: index))
            let result = try run("/bin/sh", ["-c", harmless, "start-wsjtx", name])
            XCTAssertEqual(result.output, "open -n -g -b org.k1jt.wsjtx --args --rig-name=\(name)\n")
        }
        for wrong in ["", "SliceA", "SliceI", "SliceB; ls", "SliceB SliceC", "-a Terminal", "../SliceB"] {
            let result = try run("/bin/sh", ["-c", harmless, "start-wsjtx", wrong])
            XCTAssertEqual(result.status, 64, wrong)
            XCTAssertEqual(result.output, "", wrong)
        }
    }

    private func run(_ tool: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
