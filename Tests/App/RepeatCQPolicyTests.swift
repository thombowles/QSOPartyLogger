import XCTest
@testable import QSOPartyLogger

/// Repeat CQ is a mode, not a run — N1MM's Alt+R: "You can stop repeat CQing
/// by beginning to enter a call-sign, or by hitting Escape … the program
/// remains in CQ repeat mode … After you complete manual input, if you press
/// F1, Repeat CQ will resume." (n1mmwp.hamdocs.com, Entry Window, fetched
/// 2026-08-15.) The gate already says a keystroke pauses the loop; this is
/// the other half — what sending F1 does while the mode is armed.
final class RepeatCQPolicyTests: XCTestCase {

    /// The report: "the CQ repeat disengages after I make a QSO. It should
    /// continue repeating CQ once I hit F1 or CQ again."
    func testF1InRunWithTheModeArmedRestartsTheLoop() {
        XCTAssertEqual(
            RepeatCQPolicy.onSend(index: 0, operatingMode: .run, armed: true),
            .restartLoop
        )
    }

    /// The same F1 with the mode off is one CQ, as it always was.
    func testF1WithTheModeOffSendsOnce() {
        XCTAssertEqual(
            RepeatCQPolicy.onSend(index: 0, operatingMode: .run, armed: false),
            .sendOnce
        )
    }

    /// Only F1 is the CQ. F2 during a paused loop is the exchange, once; the
    /// mode stays armed for the next F1.
    func testOtherSlotsSendOnceEvenWhenArmed() {
        for index in 1..<8 {
            XCTAssertEqual(
                RepeatCQPolicy.onSend(index: index, operatingMode: .run, armed: true),
                .sendOnce, "F\(index + 1)"
            )
        }
    }

    /// S&P F1 is "my call", never a CQ — no loop, whatever the toggle says.
    func testSearchAndPounceNeverLoops() {
        XCTAssertEqual(
            RepeatCQPolicy.onSend(index: 0, operatingMode: .searchPounce, armed: true),
            .sendOnce
        )
    }

    /// N1MM: Repeat CQ "is automatically turned off when no longer on the
    /// CQ-frequency and the mode changed to S&P." Leaving Run — by ⌘R or by
    /// tuning off the CQ frequency — takes the loop down; left running, its
    /// next pass would key S&P's F1, which is "my call", not a CQ.
    func testTheLoopContinuesOnlyInRun() {
        XCTAssertTrue(RepeatCQPolicy.continues(in: .run))
        XCTAssertFalse(RepeatCQPolicy.continues(in: .searchPounce))
    }

    // MARK: The toggle arms; the mode survives everything but the toggle (2026-08-16)

    /// The report: "don't start calling CQ when I click the repeat CQ
    /// button." N1MM: "When you first press F1 after selecting repeat CQs, an
    /// icon will appear … As long as the icon is visible, the CQ will repeat"
    /// — Alt+R selects the mode, F1 starts it. Article 11 says the same:
    /// nothing keys the radio until an F-key asks.
    func testTurningTheModeOnArmsItAndKeysNothing() {
        XCTAssertEqual(RepeatCQPolicy.onToggle(armed: true), .armOnly)
    }

    /// Off takes the loop down; a CQ already on the air is left to finish.
    func testTurningTheModeOffCancelsTheLoop() {
        XCTAssertEqual(RepeatCQPolicy.onToggle(armed: false), .cancelLoop)
    }

    /// The report: "make repeat CQ enable setting persistent when leaving RUN
    /// and coming back." Leaving Run, a CW ⇄ phone change and a disconnect
    /// all pause the loop; none of them turns the mode off — back in Run,
    /// the toggle is where the operator left it and F1 resumes.
    func testTheModeSurvivesEveryInterruptionButTheToggle() {
        for interruption in RepeatCQPolicy.Interruption.allCases {
            XCTAssertTrue(
                RepeatCQPolicy.staysArmed(through: interruption),
                "\(interruption) must pause the loop, not disarm the mode"
            )
        }
    }

    // MARK: Never a silent loop (2026-12-17, "Build the gate")

    /// The loop runs only on a path that can send: CW, phone whose keys can
    /// play, RTTY whose path is ready. Phone keys withheld — the radio not in
    /// a voice mode — leave F1 one refused press, never a loop.
    func testTheLoopRunsOnlyOnAPathThatCanSend() {
        XCTAssertTrue(RepeatCQPolicy.loopCanRun(connected: true, modeClass: .cw, phoneKeysReady: false,
                                                isRTTY: false, rttyReady: false))
        XCTAssertTrue(RepeatCQPolicy.loopCanRun(connected: true, modeClass: .phone, phoneKeysReady: true,
                                                isRTTY: false, rttyReady: false))
        XCTAssertFalse(RepeatCQPolicy.loopCanRun(connected: true, modeClass: .phone, phoneKeysReady: false,
                                                 isRTTY: false, rttyReady: false))
        XCTAssertTrue(RepeatCQPolicy.loopCanRun(connected: true, modeClass: .digital, phoneKeysReady: false,
                                                isRTTY: true, rttyReady: true))
        XCTAssertFalse(RepeatCQPolicy.loopCanRun(connected: true, modeClass: .digital, phoneKeysReady: true,
                                                 isRTTY: false, rttyReady: true))
        XCTAssertFalse(RepeatCQPolicy.loopCanRun(connected: false, modeClass: .cw, phoneKeysReady: true,
                                                 isRTTY: false, rttyReady: true))
    }

    /// A pass that found nothing to send — the path withheld since the loop
    /// started — pauses the loop (armed; F1 starts it again) instead of
    /// waiting out the interval and trying again in silence. The row's
    /// notice says why the keys are silent.
    func testAPassThatSendsNothingPausesTheLoop() {
        XCTAssertTrue(RepeatCQPolicy.goesOn(afterAPassThatSent: true))
        XCTAssertFalse(RepeatCQPolicy.goesOn(afterAPassThatSent: false))
    }
}
