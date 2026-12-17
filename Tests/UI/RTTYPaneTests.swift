import AppKit
import SwiftUI
import XCTest
@testable import QSOPartyLogger

/// The RTTY pane in the log window (design 2026-12-09, "What the operator
/// sees"): it costs the window none of its floor, and what it draws — dimmed
/// uncertain characters, this station's lines behind `›`, calls in the band
/// map's colours — is decided by functions pinned here.
@MainActor
final class RTTYPaneTests: XCTestCase {

    private func minimum<V: View>(of view: V) -> CGSize {
        NSHostingController(rootView: view).sizeThatFits(in: .zero)
    }

    private func character(_ c: Character, _ confidence: Float = 1) -> RTTYCharacter {
        RTTYCharacter(character: c, confidence: confidence, time: 0)
    }

    // MARK: The window's floor

    /// `NSHostingController.sizeThatFits(in: .zero)` is the window's minimum
    /// content size: with the pane showing it is what it is without it.
    func testThePaneShowingKeepsTheWindowsFloor() {
        let hidden = RTTYStore()
        let without = minimum(of: MainView(document: LogDocument(), rttyStore: hidden))

        let showing = RTTYStore()
        showing.update(showing: true, source: nil, reason: "No receive audio")
        for i in 0..<40 { showing.noteSent("CQ RU KE5CW KE5CW CQ \(i)", at: Date()) }
        let with = minimum(of: MainView(document: LogDocument(), rttyStore: showing))
        XCTAssertNotEqual(showing.status, .hidden, "the pane was there to be measured")
        // And the slot MainView holds does take room when the pane shows,
        // and none when it does not — so the equality above is the window's
        // slack absorbing it, not a pane that was never there.
        let document = LogDocument()
        func slot(_ store: RTTYStore) -> RTTYPaneSlot {
            RTTYPaneSlot(store: store, radio: RadioController(), document: document,
                         flow: EntryFlow(document: document), spotStore: SpotStore(),
                         qsyToleranceHz: 50, status: { _ in .unworked })
        }
        XCTAssertGreaterThan(minimum(of: slot(showing)).height, 30)
        XCTAssertEqual(minimum(of: slot(hidden)).height, 0)
        XCTAssertNotEqual(showing.status, .hidden)

        XCTAssertEqual(with.width, without.width, "minimum width with the pane \(with), without \(without)")
        XCTAssertEqual(with.height, without.height, "minimum height with the pane \(with), without \(without)")
        // The log window's floor, 560 × 360, directly.
        XCTAssertLessThanOrEqual(with.width, 560, "minimum with the pane \(with)")
        XCTAssertLessThanOrEqual(with.height, 360, "minimum with the pane \(with)")
    }

    /// The pane alone folds into the pane's 560-point floor.
    func testThePaneFitsThePaneFloor() {
        let store = RTTYStore()
        store.update(showing: true, source: nil, reason: "The radio refused the receive stream, at some length")
        let pane = RTTYPane(store: store, radio: RadioController(), status: { _ in .unworked })
        XCTAssertLessThanOrEqual(minimum(of: pane).width, 560 - 24)
    }

    // MARK: The text

    func testUncertainCharactersAreDimmed() {
        let line = RTTYLine(id: UUID(), time: Date(), characters: [
            character("C"), character("Q", 0.3), character(" "), character("X", 0.49), character("Y", 0.5),
        ], isOwn: false)
        let text = RTTYTextView.attributed(line, calls: [:], time: "18:04")
        let dimmed = text.runs.filter { $0.foregroundColor == .secondary }
            .map { String(text[$0.range].characters) }
            .joined()
        XCTAssertEqual(dimmed, "18:04  QX")
        XCTAssertEqual(String(text.characters), "18:04  CQ XY")
        XCTAssertEqual(RTTYPane.dimBelow, 0.5)
    }

    func testOwnLinesLeadWithTheMark() {
        let line = RTTYLine(id: UUID(), time: Date(),
                            characters: "\r\nK5ZD 599 TX TX ".map { character($0) }, isOwn: true)
        let text = RTTYTextView.attributed(line, calls: [:], time: "18:05")
        XCTAssertEqual(String(text.characters), "18:05  › K5ZD 599 TX TX")
    }

    func testLineBreaksInsideATransmissionAreSpaces() {
        let line = RTTYLine(id: UUID(), time: Date(),
                            characters: "\r\nCQ RU\r\nK5ZD".map { character($0) }, isOwn: false)
        XCTAssertEqual(String(RTTYTextView.attributed(line, calls: [:], time: "18:04").characters),
                       "18:04  CQ RU K5ZD")
    }

    /// A call heard is drawn in the band map's colour for it, every copy of
    /// it, and a word that only contains it is not.
    func testCallsHeardTakeTheBandMapsColours() {
        let colours = RTTYTextView.wordColours(Array("CQ K5ZD K5ZD XK5ZD"),
                                               calls: ["K5ZD": .neededMultiplier])
        XCTAssertEqual(colours.keys.sorted(), Array(3...6) + Array(8...11))
        XCTAssertTrue(colours.values.allSatisfy { $0 == .neededMultiplier })

        let line = RTTYLine(id: UUID(), time: Date(), characters: "CQ W1AW".map { character($0) }, isOwn: false)
        let text = RTTYTextView.attributed(line, calls: ["W1AW": .worked], time: "18:04")
        let grey = text.runs.filter { $0.foregroundColor == SpotStatus.worked.color }
            .map { String(text[$0.range].characters) }.joined()
        XCTAssertTrue(grey.hasSuffix("W1AW"), grey)
    }

    // MARK: The header

    func testTheOffsetIsShownOnlyWithASignal() {
        let store = RTTYStore()
        XCTAssertNil(RTTYPaneHeader.offsetText(store))
        XCTAssertFalse(store.isOnTune)
    }

    func testTheFrequencyIsKilohertzToTwoPlaces() {
        XCTAssertEqual(RTTYPaneHeader.frequencyText(14_085_000), "14085.00")
        XCTAssertEqual(RTTYPaneHeader.frequencyText(nil), "—")
    }
}
