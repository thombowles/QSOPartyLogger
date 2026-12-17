import XCTest
@testable import QSOPartyLogger

/// Text a radio's own modem hands over (Article 11, "RTTY"), gathered into
/// the same bursts the app's decoder makes, so the pane, the call finder and
/// the exchange reader take it unchanged: a burst opens at the first
/// character, is rewritten under one id while text keeps coming, completes
/// after `RTTYMultiReceiver.hangTime` with none, and a burst that runs past
/// `RTTYMultiReceiver.maxBurstSeconds` is cut at a space. No clock but the
/// times handed in.
final class RTTYTextBursterTests: XCTestCase {

    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    func testTextArrivingInPiecesIsOneBurst() {
        var burster = RTTYTextBurster()
        let first = burster.add("CQ RU ", at: at(0))
        let second = burster.add("K5ZD K5ZD", at: at(0.4))
        let third = burster.add(" CQ", at: at(0.8))
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(third.count, 1)
        XCTAssertEqual(Set([first[0].id, second[0].id, third[0].id]).count, 1, "one transmission, one id")
        XCTAssertEqual(third[0].text, "CQ RU K5ZD K5ZD CQ")
        XCTAssertFalse(third[0].isComplete)
    }

    func testASecondOfSilenceCompletesIt() {
        var burster = RTTYTextBurster()
        let open = burster.add("CQ RU K5ZD", at: at(0))
        XCTAssertEqual(burster.tick(at: at(0.9)), [], "not yet a second")
        let done = burster.tick(at: at(0 + RTTYMultiReceiver.hangTime))
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(done.first?.id, open.first?.id)
        XCTAssertEqual(done.first?.text, "CQ RU K5ZD")
        XCTAssertEqual(done.first?.isComplete, true)
        XCTAssertEqual(burster.tick(at: at(5)), [], "completed once")
        // Text after the silence is another transmission.
        let next = burster.add("TU", at: at(6))
        XCTAssertNotEqual(next.first?.id, open.first?.id)
    }

    /// Text after a silence no tick has yet seen still completes the burst
    /// before it, then opens its own.
    func testTextAfterAnUnwatchedSilenceClosesTheBurstBefore() {
        var burster = RTTYTextBurster()
        let open = burster.add("K5ZD", at: at(0))
        let out = burster.add("N6RO", at: at(3))
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].id, open[0].id)
        XCTAssertTrue(out[0].isComplete)
        XCTAssertEqual(out[1].text, "N6RO")
        XCTAssertFalse(out[1].isComplete)
    }

    /// A CQ loop or a run of overs closer together than the hang time never
    /// goes quiet: every burst it makes is cut, at a space, by
    /// `maxBurstSeconds` (plus the search window the decoder also allows),
    /// so no line grows for an hour.
    func testAnHourOfNoiseIsCutAtSpaces() {
        var burster = RTTYTextBurster()
        var latest: [UUID: RTTYBurst] = [:]
        var completed: [RTTYBurst] = []
        var second = 0.0
        while second < 3600 {
            for burst in burster.add("RYE TOE ", at: at(second)) {
                latest[burst.id] = burst
                if burst.isComplete { completed.append(burst) }
            }
            second += 0.5
        }
        XCTAssertGreaterThanOrEqual(completed.count, 50)
        for burst in completed {
            XCTAssertEqual(burst.characters.last?.character.isWhitespace, true, "cut at a space: \(burst.text)")
            let span = (burst.characters.last?.time ?? 0) - (burst.characters.first?.time ?? 0)
            XCTAssertLessThanOrEqual(span, RTTYMultiReceiver.maxBurstSeconds + RTTYMultiReceiver.hardCutSeconds)
        }
        // Nothing lost and nothing doubled: the bursts, each in its latest
        // state, hold every character handed in.
        XCTAssertEqual(completed.count, Set(completed.map(\.id)).count, "a burst completes once")
        let total = latest.values.reduce(0) { $0 + $1.characters.count }
        XCTAssertEqual(total, 7200 * 8)
    }

    /// A "word" longer than any word, with no space to cut at, is cut after
    /// its last character once it has run the decoder's hard limit.
    func testTextWithNoSpaceIsCutOnceItRunsTooLong() {
        var burster = RTTYTextBurster()
        var completed: [RTTYBurst] = []
        var second = 0.0
        while second < 200 {
            completed += burster.add("RY", at: at(second)).filter(\.isComplete)
            second += 0.5
        }
        XCTAssertFalse(completed.isEmpty)
        for burst in completed {
            let span = (burst.characters.last?.time ?? 0) - (burst.characters.first?.time ?? 0)
            XCTAssertLessThanOrEqual(span, RTTYMultiReceiver.maxBurstSeconds + RTTYMultiReceiver.hardCutSeconds)
        }
    }

    func testEveryCharacterIsFullyConfident() {
        var burster = RTTYTextBurster()
        let bursts = burster.add("CQ K5ZD", at: at(0)) + burster.tick(at: at(2))
        // Review 9-1: a burster that made nothing would pass the loop below.
        XCTAssertEqual(bursts.count, 2, "the open burst, then the same burst completed")
        XCTAssertEqual(bursts.last?.text, "CQ K5ZD")
        for burst in bursts {
            XCTAssertFalse(burst.characters.isEmpty)
            XCTAssertTrue(burst.characters.allSatisfy { $0.confidence == 1 })
            XCTAssertEqual(burst.alternates, [])
        }
    }

    func testAnEmptyPieceChangesNothing() throws {
        var burster = RTTYTextBurster()
        XCTAssertEqual(burster.add("", at: at(0)), [], "nothing opens on nothing")
        let open = try XCTUnwrap(burster.add("K5ZD", at: at(1)).first, "the text opens a burst")
        XCTAssertEqual(burster.add("", at: at(1.5)), [])
        // An empty piece is no text: the silence still runs from 1 s, so
        // 2 s completes the burst 1 s opened (review 9-1: never nil == nil).
        let done = try XCTUnwrap(burster.tick(at: at(2)).first, "a second of silence completes it")
        XCTAssertEqual(done.id, open.id)
        XCTAssertTrue(done.isComplete)
        XCTAssertEqual(done.text, "K5ZD")
    }

    /// Review 9-3: a radio's modem may hand over CR, LF or both. A line break
    /// ends the word before it, as a space does, and never sits in a pane
    /// line as a character; no other control character does either.
    func testALineBreakEndsAWordAndIsNeverACharacter() throws {
        var burster = RTTYTextBurster()
        _ = burster.add("CQ RU K5ZD\r\n", at: at(0))
        _ = burster.add("K5ZD\rCQ\n", at: at(0.3))
        let last = try XCTUnwrap(burster.add("TEST\u{07}\tDE", at: at(0.6)).last)
        XCTAssertEqual(last.text, "CQ RU K5ZD K5ZD CQ TEST DE")
        XCTAssertFalse(last.characters.contains { ch in
            ch.character.unicodeScalars.contains { $0.properties.generalCategory == .control }
        }, "no control character in a line: \(last.characters.map(\.character))")
        // A piece that was only control characters is no text.
        XCTAssertEqual(burster.add("\u{07}", at: at(0.9)), [])
    }
}
