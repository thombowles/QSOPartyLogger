import Foundation

/// Which modem sends and reads RTTY, on a radio that has its own and can also
/// take tones this app makes (Article 11, "RTTY": "Where a radio has both, the
/// operator chooses; the app never falls back from one to the other"). A
/// radio with one road uses it whatever this says. Raw values are
/// UserDefaults storage, never display — the picker supplies its own neutral
/// words, and no maker's mode name (Article 10).
enum RTTYModemChoice: String, Codable, CaseIterable, Sendable {
    /// The radio's own modem, over CAT — the default (design 2026-12-09,
    /// call 9: "the default RTTY path is the radio's modem over the CAT
    /// cable").
    case radioModem
    /// This app's modem: tones made here, the radio's receive audio decoded
    /// here.
    case appModem
}
