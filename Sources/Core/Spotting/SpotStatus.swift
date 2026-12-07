import Foundation

/// What a spot is worth right now — the band map's three colours, and the
/// colour of the ghost call in the entry field.
///
/// N1MM Logger+ (Bandmap window, "Colors of the Incoming Spots", fetched
/// 2026-08-15): "Blue: Will be a good QSO, not a multiplier / Red: Single
/// Multiplier / Gray: Dupe". Green (double multiplier) is not drawn: a QSO
/// party contact carries one location.
enum SpotStatus: Equatable, Sendable {
    /// Worked on this band and mode, or superseded by a later spot — grey.
    case worked
    /// Unworked, and the location the app knows for the station would still
    /// add a multiplier — red.
    case neededMultiplier
    /// Unworked, not a multiplier — or location unknown — blue.
    case unworked
}

extension SpotStatus {
    /// The same three colours on the wire, for WSJT-X's Band Activity pane
    /// (`HighlightCallsign`). The one place they are defined as numbers.
    ///
    /// The band map draws with the system's own grey, red and blue
    /// (`BandMap.swift`, `SpotStatus.color`), which shift with the appearance;
    /// a highlight is one fixed colour, so these are those system colours'
    /// sRGB values in the light appearance, read from AppKit on macOS 26
    /// (`NSColor.systemGray` / `.systemRed` / `.systemBlue`).
    ///
    /// Both background and foreground are set, so the line reads the same
    /// whatever WSJT-X's own pane colours are, light or dark. The text is
    /// black: black on each background is at least 5.8:1 (WCAG contrast
    /// ratio: grey 6.4, red 5.9, blue 6.0), where white would be under 3.6:1.
    var highlight: (background: WSJTXColor, foreground: WSJTXColor) {
        let background = switch self {
        case .worked: WSJTXColor(red8: 142, green8: 142, blue8: 147)
        case .neededMultiplier: WSJTXColor(red8: 255, green8: 56, blue8: 60)
        case .unworked: WSJTXColor(red8: 0, green8: 136, blue8: 255)
        }
        return (background, WSJTXColor(red8: 0, green8: 0, blue8: 0))
    }
}
