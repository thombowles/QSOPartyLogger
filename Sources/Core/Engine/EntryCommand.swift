import Foundation

/// A radio command typed into the callsign field — frequency, band, or mode —
/// so QSY never requires leaving the keyboard. Enter executes the command
/// instead of logging; anything that could be a callsign parses as nil.
enum EntryCommand: Equatable {
    case frequency(kHz: Double)
    case band(Band)
    case mode(String)
    /// `OPON` — N1MM's word for a new operator signing on.
    case signOn

    /// Every offered mode, the two explicit sidebands, and `DIGI` — the
    /// radio's data mode, logged as whatever digital mode is in force.
    static let modeTokens: Set<String> = Set(ModeCatalog.offered).union(["USB", "LSB", ModeCatalog.dataModeToken])

    /// Spoken band names that are not the ADIF band string. 1.25 m, 33 cm and
    /// 23 cm need one: nobody says "one point two five meters" or "thirty-three
    /// centimeters" on the air. They say "two twenty-two", "nine oh two" and
    /// "twelve ninety-six" — the numbers the activity sits on, which is why
    /// 23 cm's alias is its calling frequency's megahertz and not its 1240 lower
    /// edge. Typed bare, all three would otherwise be read as kHz and rejected.
    /// Bare band numbers deliberately do not work for the other bands — "160"
    /// stays an unparsed token, exactly as before.
    static let bandAliases: [String: Band] = ["222": .cm125, "902": .cm33, "1296": .cm23]

    static func parse(_ text: String) -> EntryCommand? {
        let token = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard !token.isEmpty else { return nil }

        if token == OperatorSignOn.command { return .signOn }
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
        // kHz first, wherever it can be kHz — below 100 it cannot be, since no
        // band starts under 1800 kHz.
        if value >= 100, let asKHz = qsy(toKHz: value) { return asKHz }
        guard hasPoint else { return nil }
        return qsy(toKHz: megahertzToKHz(value))
    }

    /// MHz → kHz at 1 Hz, the resolution the radio is set at
    /// (`RadioController.setFrequency(kHz:)`). Rounded rather than multiplied
    /// straight through, so 16.01 MHz is 16010.0 kHz and not 16010.000000000002.
    private static func megahertzToKHz(_ mhz: Double) -> Double {
        (mhz * 1_000_000).rounded() / 1000
    }

    /// A QSY only when it lands inside a known amateur band. (Not named
    /// `frequency(kHz:)`: that is the enum case's own constructor.) A number
    /// too big for `Int` is no band either — and must say so rather than trap,
    /// because the call field has no length cap and ⌘V pastes anything.
    private static func qsy(toKHz kHz: Double) -> EntryCommand? {
        guard let rounded = Int(exactly: kHz.rounded()), Band.from(freqKHz: rounded) != nil else { return nil }
        return .frequency(kHz: kHz)
    }
}
