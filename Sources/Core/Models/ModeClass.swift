import Foundation

/// Scoring class of a mode. Parties score by class; the concrete mode (SSB, RTTY…)
/// is kept separately on the QSO as `rawMode` for export.
enum ModeClass: String, Codable, CaseIterable, Sendable, Identifiable {
    case phone
    case cw
    case digital

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .phone: "Phone"
        case .cw: "CW"
        case .digital: "Digital"
        }
    }

    /// Column-width label for the sidebar's band/mode grids.
    var shortLabel: String {
        switch self {
        case .phone: "PH"
        case .cw: "CW"
        case .digital: "DIG"
        }
    }

    /// Default RST for the class (599 for keyed modes, 59 for phone).
    var defaultRST: String {
        self == .phone ? "59" : "599"
    }

    /// Classify an ADIF-style mode string. Digital voice — ADIF's DIGITALVOICE
    /// and its submodes — is phone, because a sponsor who says anything says
    /// so (Winter Field Day: "If the result is voice, it's Phone"; Field Day:
    /// "All voice contacts are equivalent"), and MCW is CW ("CW includes CW
    /// and MCW").
    static func classify(rawMode: String) -> ModeClass {
        switch rawMode.uppercased() {
        case "CW", "MCW": .cw
        case "SSB", "USB", "LSB", "AM", "FM", "PH": .phone
        case "DIGITALVOICE", "C4FM", "DMR", "DSTAR", "FREEDV", "M17": .phone
        default: .digital
        }
    }
}
