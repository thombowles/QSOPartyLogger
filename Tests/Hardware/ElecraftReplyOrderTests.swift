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

    /// A reply nothing asked for answers nothing owed: it is not placed,
    /// and it is never fresh — taken as old as the oldest, so a stray
    /// `KY0;` cannot release a packet (fix 6 review, Minor 1).
    func testAReplyNothingAskedForIsNeverFresh() {
        let (session, transport, collected) = session()
        let place = session.write("KY CQ;")
        transport.inject("TB000;")
        XCTAssertNil(collected.all.first?.query)
        XCTAssertEqual(collected.all.first?.isAfter(place), false)
        XCTAssertEqual(collected.all.first?.isAfter(-1), false, "not even after the very first write")
    }

    /// A duplicated reply, or one that arrives after its query was given up
    /// (an answer to a later query came first), answers nothing owed: it is
    /// never fresh.
    func testAReplyWhoseQueryIsNoLongerOwedIsNeverFresh() {
        let (session, transport, collected) = session()
        session.write("KY;")
        transport.inject("KY0;KY0;")                  // the second is a duplicate
        XCTAssertEqual(collected.all.map(\.query), [1, nil])
        XCTAssertEqual(collected.all.map { $0.isAfter(0) }, [true, false])

        let (later, laterTransport, laterCollected) = self.session()
        let place = later.write("IF;KY;")
        laterTransport.inject("KY0;")                 // answers the KY: the IF was lost
        laterTransport.inject("IF00014080000     +00000000 0060000201 ;")
        XCTAssertEqual(laterCollected.all.map(\.query), [2, nil])
        XCTAssertEqual(laterCollected.all.map { $0.isAfter(place) }, [true, false],
                       "an IF after its query was given up says nothing fresh")
    }

    /// G5, "Busy/Limited Access Indication": "If a command cannot respond
    /// due to such a condition, the K3 will return “?;”." The radio answers
    /// in order, so a `?;` stands where the oldest owed query's reply would
    /// have: it answers that query, whatever its kind.
    func testABusyReplyAnswersTheOldestOwedQueryOfAnyKind() {
        let (session, transport, collected) = session()
        session.write("IF;")
        let place = session.write("IF;")
        transport.inject("?;")
        transport.inject("IF00014080000     +00000000 0060000201 ;")
        XCTAssertEqual(collected.all.map(\.query), [1, 2])
        XCTAssertEqual(collected.all.map { $0.isAfter(place) }, [false, true],
                       "the IF reply answers the second IF, not the one refused")

        let (other, otherTransport, otherCollected) = self.session()
        other.write("TQ;KY;")
        otherTransport.inject("?;KY0;")
        XCTAssertEqual(otherCollected.all.map(\.query), [1, 2], "a ?; answers a TQ as well as an IF")
    }

    /// Fix 6 review, Important 1. Polling every 0.5 s, a query whose reply
    /// is lost never ages out, so before this a lost `IF` left every later
    /// `IF` reply matched to the poll before its own — for as long as the
    /// polls ran. The radio answers in order: when a reply answers the query
    /// at place q, every query of every kind written before q was lost.
    /// Three polls, the first poll's `IF;` answered `?;`.
    func testABusyReplyUnderSteadyPollingLeavesEveryLaterReplyPlacedByItsOwnQuery() {
        let (session, transport, collected) = session()
        let ifReply = "IF00014080000     +00000000 0060000201 ;"
        XCTAssertEqual(session.pollNow(), 0)               // IF 1, KS 2, IC 3
        transport.inject("?;KS020;IC00000;")
        XCTAssertEqual(session.pollNow(), 3)               // IF 4, KS 5, IC 6
        transport.inject(ifReply + "KS020;IC00000;")
        XCTAssertEqual(session.pollNow(), 6)               // IF 7, KS 8, IC 9
        transport.inject(ifReply + "KS020;IC00000;")
        XCTAssertEqual(collected.all.map(\.text).first, "?;")
        XCTAssertEqual(collected.all.map(\.query), [1, 2, 3, 4, 5, 6, 7, 8, 9])
    }

    /// The same when the `IF` reply is lost outright — garbled on the way,
    /// so nothing in it reads as an `IF`: the `KS` after it gives it up.
    func testALostReplyUnderSteadyPollingIsGivenUpByTheNextReplyAfterIt() {
        let (session, transport, collected) = session()
        let ifReply = "IF00014080000     +00000000 0060000201 ;"
        session.pollNow()                                  // IF 1, KS 2, IC 3
        transport.inject("I\u{7F}F0001;KS020;IC00000;")    // the IF reply garbled
        session.pollNow()                                  // IF 4, KS 5, IC 6
        transport.inject(ifReply + "KS020;IC00000;")
        session.pollNow()                                  // IF 7, KS 8, IC 9
        transport.inject(ifReply + "KS020;IC00000;")
        XCTAssertEqual(collected.all.map(\.query), [nil, 2, 3, 4, 5, 6, 7, 8, 9])
    }

    /// A reply of one kind lost while a later query of another kind is
    /// answered: the later answer gives it up, within the wait, so a query
    /// of the same kind written during the wait is placed by itself.
    func testALostReplyIsGivenUpByAnyAnswerAfterIt() {
        let clock = Clock()
        let (session, transport, collected) = session(clock: clock)
        session.write("TB;")                               // 1: its reply is lost
        clock.advance(ElecraftSession.pollInterval)
        let place = session.write("IF;TB;")                // 2, 3
        transport.inject("IF00014080000     +00000000 0060000201 ;TB000;")
        XCTAssertEqual(collected.all.map(\.query), [2, 3])
        XCTAssertEqual(collected.all.map { $0.isAfter(place) }, [true, true])
    }

    /// With nothing after it answered, a lost query is still forgotten after
    /// `unansweredAfter` — the only case the wait is for: queries of one kind
    /// alone, with no answer of another kind written after the lost one.
    func testALostReplyWithNothingAnsweredAfterItIsForgottenAfterTheWait() {
        let clock = Clock()
        let (session, transport, collected) = session(clock: clock)
        session.write("TB;")                               // its reply is lost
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
