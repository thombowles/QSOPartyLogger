import XCTest
@testable import QSOPartyLogger

/// The session says which query each reply answers, in the order queries
/// were written, so a driver can tell what the radio said after a write
/// reached it from what it said before. A K3 answers in the order it is
/// asked; the session counts only the queries G5 gives a reply of their own
/// name (`IF`, `KS`, `IC`, `OM`, `DT`, `KY`, `TB`, `TQ`).
final class ElecraftReplyOrderTests: XCTestCase {

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var _all: [ElecraftReply] = []
        var all: [ElecraftReply] { lock.withLock { _all } }
        func add(_ reply: ElecraftReply) { lock.withLock { _all.append(reply) } }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var _now: TimeInterval = 100
        var now: TimeInterval { lock.withLock { _now } }
        func advance(_ seconds: TimeInterval) { lock.withLock { _now += seconds } }
    }

    private func session(clock: Clock = Clock(), setup: String = "")
        -> (ElecraftSession, MockSerialTransport, Collected) {
        let session = ElecraftSession(queueLabel: "org.b5n.QSOPartyLogger.test.reply-order",
                                      clock: { clock.now })
        let transport = MockSerialTransport()
        let collected = Collected()
        session.start(transport: transport, setup: setup, pollCommands: ElecraftProtocol.pollCommands,
                      polls: false) { collected.add($0) }
        addTeardownBlock { session.stop() }
        return (session, transport, collected)
    }

    func testOnlyQueriesWithAReplyAreCounted() {
        XCTAssertEqual(ElecraftSession.answeredQueries(in: "IF;KS;IC;KY;TB;TQ;DT;OM;"),
                       ["IF", "KS", "IC", "KY", "TB", "TQ", "DT", "OM"])
        XCTAssertEqual(ElecraftSession.answeredQueries(in: "KY CQ TEST;IF;KY;MD6;DT1;K31;TX;RX;AI0;"), ["IF", "KY"],
                       "a packet, a mode, a sub-mode, a format switch and the keying are sets: no reply")
    }

    /// The place a write returns is the count of queries before it; a reply
    /// to a query in that write or after is after the place.
    func testAReplyIsPlacedByTheQueryItAnswers() {
        let (session, transport, collected) = session()
        let poll = session.write("KS;TB;")
        let packet = session.write("KY CQ;IF;KY;")
        XCTAssertEqual(poll, 0)
        XCTAssertEqual(packet, 2)
        transport.inject("KS020;TB000;")
        transport.inject("IF00014080000     +00000000 0060000201 ;")
        transport.inject("KY0;")
        let places = collected.all.map(\.query)
        XCTAssertEqual(collected.all.map(\.text).first, "KS020;")
        XCTAssertEqual(places, [1, 2, 3, 4], "KS and TB from the poll, then IF and KY from the packet's tail")
        XCTAssertEqual(collected.all.map { $0.isAfter(packet) }, [false, false, true, true])
    }

    /// Two `IF`s owed: the first `IF` reply answers the older one.
    func testRepliesOfOneKindAnswerTheirQueriesOldestFirst() {
        let (session, transport, collected) = session()
        session.write("IF;")
        let place = session.write("KY CQ;IF;")
        let ifReply = "IF00014080000     +00000000 0060000201 ;"
        transport.inject(ifReply + ifReply)
        XCTAssertEqual(collected.all.map { $0.isAfter(place) }, [false, true])
    }

    /// A reply nothing asked for is not known to be older than anything.
    func testAReplyNothingAskedForIsNotPlaced() {
        let (session, transport, collected) = session()
        let place = session.write("KY CQ;")
        transport.inject("TB000;")
        XCTAssertNil(collected.all.first?.query)
        XCTAssertEqual(collected.all.first?.isAfter(place), true)
    }

    /// A query never answered — a garbled or refused reply — is forgotten
    /// after `unansweredAfter`, so the next reply of its kind is placed by
    /// the query it really answers.
    func testALostReplyIsForgottenAndTheOrderRecovers() {
        let clock = Clock()
        let (session, transport, collected) = session(clock: clock)
        session.write("TB;")                         // its reply is lost
        clock.advance(ElecraftSession.unansweredAfter + 0.1)
        let place = session.write("KY CQ;TB;")
        transport.inject("TB000;")
        XCTAssertEqual(collected.all.first?.query, 2)
        XCTAssertEqual(collected.all.first?.isAfter(place), true)
    }

    /// `pollNow` writes exactly what the timer writes.
    func testPollNowWritesThePoll() {
        let (session, transport, _) = session()
        session.setExtraPoll("TB;")
        transport.clearWritten()
        XCTAssertEqual(session.pollNow(), 0)
        XCTAssertEqual(transport.allWritten, ElecraftProtocol.pollCommands + "TB;")
    }

    /// The setup is written as before, and counted like any write.
    func testTheSetupIsWrittenFirstAndCounted() {
        let (session, transport, _) = session(setup: ElecraftProtocol.setupCommands)
        XCTAssertEqual(transport.allWritten, ElecraftProtocol.setupCommands)
        XCTAssertEqual(session.write("IF;"), 1, "the setup's OM; is owed a reply")
    }

    /// Stopped, nothing is written and nothing counted.
    func testAStoppedSessionWritesNothing() {
        let (session, transport, _) = session()
        session.stop()
        transport.clearWritten()
        XCTAssertEqual(session.write("IF;"), 0)
        XCTAssertEqual(transport.allWritten, "")
    }
}
