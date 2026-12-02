import Foundation

/// Amateur bands supported by QSO parties. Raw value doubles as the ADIF band string.
enum Band: String, Codable, CaseIterable, Sendable, Identifiable {
    case m160 = "160m"
    case m80 = "80m"
    case m60 = "60m"
    case m40 = "40m"
    case m30 = "30m"
    case m20 = "20m"
    case m17 = "17m"
    case m15 = "15m"
    case m12 = "12m"
    case m10 = "10m"
    case m6 = "6m"
    case m2 = "2m"
    case cm125 = "1.25m"
    case cm70 = "70cm"
    case cm33 = "33cm"
    case cm23 = "23cm"

    var id: String { rawValue }

    /// US band edges in kHz (inclusive), per the ADIF 3.1.4 Band Enumeration
    /// (adif.org/314/ADIF_314.htm, read 2026-07-24) — the same table the raw
    /// values above come from — cross-checked against 47 CFR §97.301(a).
    ///
    /// 1.25 m is 222–225 MHz only. US amateurs also hold 219–220 MHz, but ADIF
    /// excludes it from the band and it is restricted to point-to-point digital
    /// links, so it is deliberately outside these edges.
    private static let edges: [(Band, ClosedRange<Int>)] = [
        (.m160, 1800...2000),
        (.m80, 3500...4000),
        (.m60, 5330...5410),
        (.m40, 7000...7300),
        (.m30, 10100...10150),
        (.m20, 14000...14350),
        (.m17, 18068...18168),
        (.m15, 21000...21450),
        (.m12, 24890...24990),
        (.m10, 28000...29700),
        (.m6, 50000...54000),
        (.m2, 144000...148000),
        (.cm125, 222000...225000),
        (.cm70, 420000...450000),
        (.cm33, 902000...928000),
        (.cm23, 1240000...1300000),
    ]

    static func from(freqKHz: Int) -> Band? {
        edges.first { $0.1.contains(freqKHz) }?.0
    }

    /// A frequency in kilohertz as the whole number the band edges are written
    /// in, to the nearest kilohertz — `nil` when it has none: NaN, ±infinity,
    /// or a magnitude `Int` cannot hold.
    ///
    /// `Int(_:)` traps on all three, and `Double(_:)` reads "nan", "inf" and
    /// "1e30" as numbers. So a frequency that came from outside — a cluster
    /// line, a hub page, a board row, the spot sheet's field — becomes an
    /// integer here, never through `Int(x.rounded())`.
    static func wholeKHz(_ kHz: Double) -> Int? {
        Int(exactly: kHz.rounded())
    }

    /// The band a frequency in kilohertz is on, to the nearest kilohertz.
    /// `nil` when it is on none — and when it is no frequency at all
    /// (`wholeKHz`), which is the same answer a frequency no band owns gets.
    static func from(freqKHz: Double) -> Band? {
        wholeKHz(freqKHz).flatMap { from(freqKHz: $0) }
    }

    /// US band edges in kHz — the band map's vertical extent.
    var rangeKHz: ClosedRange<Int> {
        Self.edges.first { $0.0 == self }!.1
    }

    /// Fallback frequency for rows logged without CAT data. At VHF and up these
    /// are the weak-signal calling frequencies from the ARRL band plan
    /// (arrl.org/band-plan): 50.095, 144.200, 222.100, 432.100 (read
    /// 2026-07-24), 902.100 and 1296.100 (`docs/research/band_plan_sources.md`,
    /// Source 5). 33 cm has two regional options, 902.100 and 903.100; the
    /// first listed is taken.
    var defaultFreqKHz: Int {
        switch self {
        case .m160: 1815
        case .m80: 3550
        case .m60: 5332
        case .m40: 7040
        case .m30: 10110
        case .m20: 14040
        case .m17: 18080
        case .m15: 21040
        case .m12: 24900
        case .m10: 28040
        case .m6: 50095
        case .m2: 144200
        case .cm125: 222100
        case .cm70: 432100
        case .cm33: 902100
        case .cm23: 1296100
        }
    }

    /// The Cabrillo `freq` column at 50 MHz and up, where the specification
    /// gives a band designator and not kilohertz — "freq is frequency or band:
    /// … 50, 70, 144, 222, 432, 902, 1.2G …"
    /// (`docs/research/cabrillo_qso_templates.txt`). The New York QSO Party's
    /// own sample log (`docs/research/nyqp_rules_2025.txt`, N2ZN) carries rows
    /// on all six — a sponsor confirming the specification. `nil` below 50 MHz,
    /// where the column is kHz.
    var cabrilloDesignator: String? {
        switch self {
        case .m160, .m80, .m60, .m40, .m30, .m20, .m17, .m15, .m12, .m10: nil
        case .m6: "50"
        case .m2: "144"
        case .cm125: "222"
        case .cm70: "432"
        case .cm33: "902"
        case .cm23: "1.2G"
        }
    }

    /// A picker's list: the contest's bands, plus the selected one when it is
    /// not among them. A picker whose selection has no entry renders blank
    /// while the value still applies — so a typed `432.15` with no radio, in a
    /// party whose file stops at 2 m, shows `70cm` (and the bar says it is not
    /// valid for the party) rather than showing nothing. The same rule
    /// `ModeCatalog.editList` gives the Mode picker.
    static func pickerList(offered: [Band], current: Band) -> [Band] {
        offered.contains(current) ? offered : [current] + offered
    }

    var adif: String { rawValue }
}
