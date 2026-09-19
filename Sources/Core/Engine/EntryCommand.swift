import Foundation

/// A radio command typed into the callsign field — frequency, band, or mode —
/// so QSY never requires leaving the keyboard. Enter executes the command
/// instead of logging; anything that could be a callsign parses as nil.
enum EntryCommand: Equatable {
    case frequency(kHz: Double)
    case band(Band)
    case mode(String)

    /// Every offered mode, the two explicit sidebands, and `DIGI` — the
    /// radio's data mode, logged as whatever digital mode is in force.
    static let modeTokens: Set<String> = Set(ModeCatalog.offered).union(["USB", "LSB", ModeCatalog.dataModeToken])

    /// Spoken band names that are not the ADIF band string. Only 1.25 m needs
    /// one: nobody says "one point two five meters" on the air, and "222" is
    /// otherwise read as 222 kHz and rejected as out of band. Bare band numbers
    /// deliberately do not work for the other bands — "160" stays an unparsed
    /// token, exactly as before.
    static let bandAliases: [String: Band] = ["222": .cm125]

    static func parse(_ text: String) -> EntryCommand? {
        let token = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard !token.isEmpty else { return nil }

        if modeTokens.contains(token) {
            return .mode(token)
        }
        if let band = Band.allCases.first(where: { $0.rawValue.uppercased() == token }) {
            return .band(band)
        }
        // Before the numeric branch below — "222" is numeric and would
        // otherwise be read as a frequency and rejected.
        if let band = bandAliases[token] {
            return .band(band)
        }

        // Frequency. Below 100 a number can only be megahertz, and only with a
        // point — "14.025", never a bare "14". At 100 and up it is kHz first,
        // exactly as ever ("14025.5", "1825.5"); a pointed number that lands in
        // no band as kHz is megahertz at VHF and up — "146.52", "446.0". No
        // value is in-band under both readings, and a bare integer stays kHz,
        // so "599" is still an RST and not a QSY.
        guard token.allSatisfy({ $0.isNumber || $0 == "." }),
              let value = Double(token) else { return nil }
        let hasPoint = token.contains(".")
        if value < 100 {
            return hasPoint ? qsy(toKHz: megahertzToKHz(value)) : nil
        }
        return qsy(toKHz: value) ?? (hasPoint ? qsy(toKHz: megahertzToKHz(value)) : nil)
    }

    /// MHz → kHz at 0.1 kHz resolution.
    private static func megahertzToKHz(_ mhz: Double) -> Double {
        (mhz * 10_000).rounded() / 10
    }

    /// A QSY only when it lands inside a known amateur band. (Not named
    /// `frequency(kHz:)`: that is the enum case's own constructor.)
    private static func qsy(toKHz kHz: Double) -> EntryCommand? {
        Band.from(freqKHz: Int(kHz.rounded())) == nil ? nil : .frequency(kHz: kHz)
    }
}
