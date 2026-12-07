import AppKit
import SwiftUI
import XCTest
@testable import QSOPartyLogger

/// The colours sent to WSJT-X (`SpotStatus.highlight`, Core) are the colours
/// the band map and decode list draw (`SpotStatus.color`, `BandMap.swift`).
/// Core cannot use SwiftUI, so the wire colours are numbers; this test resolves
/// the UI's own mapping to sRGB in the light appearance and pins the numbers
/// to it. A change to either mapping fails here until the other follows.
/// No window, no screen: an `NSColor` resolves under an `NSAppearance` alone.
final class HighlightColourPinTests: XCTestCase {

    /// One 8-bit step, plus a hair for the 16-bit and float conversions.
    static let roundingTolerance = 1.0 / 255 + 0.0001

    private struct RGB { let red, green, blue, alpha: Double }

    /// `color` resolved to sRGB under the light (aqua) appearance.
    private func lightSRGB(_ color: NSColor) throws -> RGB {
        var resolved: NSColor?
        try XCTUnwrap(NSAppearance(named: .aqua)).performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB)
        }
        let c = try XCTUnwrap(resolved, "\(color) has no sRGB form")
        return RGB(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)
    }

    private func wire(_ c: WSJTXColor) -> RGB {
        RGB(red: Double(c.red) / 65535, green: Double(c.green) / 65535, blue: Double(c.blue) / 65535, alpha: 1)
    }

    /// The colour the band map draws for `status`, as the wire colour must
    /// match it. The switch is exhaustive, so a new `SpotStatus` case does not
    /// compile here until it is given a pin.
    private func drawn(_ status: SpotStatus) throws -> NSColor {
        switch status {
        case .neededMultiplier, .unworked:
            return NSColor(status.color)
        case .worked:
            // The band map draws `.secondary`: a translucent label colour with
            // no fixed RGB, so it cannot be a highlight. The documented
            // stand-in (`SpotStatus.highlight`) is the system grey. Assert the
            // UI colour really is translucent, so this exemption ends the day
            // the band map changes to an opaque grey.
            let ui = try lightSRGB(NSColor(status.color))
            XCTAssertLessThan(ui.alpha, 1, "the band map's worked colour became opaque: pin to it instead")
            return NSColor.systemGray
        }
    }

    func testWireColoursAreTheBandMapsColours() throws {
        let all: [SpotStatus] = [.worked, .neededMultiplier, .unworked]
        for status in all {
            let ui = try lightSRGB(try drawn(status))
            let sent = wire(status.highlight.background)
            XCTAssertEqual(ui.alpha, 1, "\(status): the drawn colour is opaque")
            XCTAssertEqual(sent.red, ui.red, accuracy: Self.roundingTolerance, "\(status) red")
            XCTAssertEqual(sent.green, ui.green, accuracy: Self.roundingTolerance, "\(status) green")
            XCTAssertEqual(sent.blue, ui.blue, accuracy: Self.roundingTolerance, "\(status) blue")
        }
    }

    /// The text is black on every status: the readability the Core comment claims.
    func testForegroundIsBlackOnEveryStatus() {
        for status in [SpotStatus.worked, .neededMultiplier, .unworked] {
            XCTAssertEqual(status.highlight.foreground, WSJTXColor(red: 0, green: 0, blue: 0), "\(status)")
        }
    }
}
