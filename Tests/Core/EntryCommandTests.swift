import XCTest
@testable import QSOPartyLogger

/// Typed commands in the callsign field: frequency, band, or mode — the
/// hands-on-keyboard alternative to reaching for radio controls.
final class EntryCommandTests: XCTestCase {

    func testParseFrequencyKHz() {
        XCTAssertEqual(EntryCommand.parse("14025"), .frequency(kHz: 14025))
        XCTAssertEqual(EntryCommand.parse("14025.5"), .frequency(kHz: 14025.5))
        XCTAssertEqual(EntryCommand.parse("7040"), .frequency(kHz: 7040))
        XCTAssertEqual(EntryCommand.parse("1815"), .frequency(kHz: 1815))
    }

    func testParseFrequencyMHzStyle() {
        XCTAssertEqual(EntryCommand.parse("14.025"), .frequency(kHz: 14025))
        XCTAssertEqual(EntryCommand.parse("3.550"), .frequency(kHz: 3550))
        XCTAssertEqual(EntryCommand.parse("50.095"), .frequency(kHz: 50095))
    }

    func testRejectsFrequencyOutsideEveryBand() {
        XCTAssertNil(EntryCommand.parse("599"), "an RST is not a QSY")
        XCTAssertNil(EntryCommand.parse("12345"))
        XCTAssertNil(EntryCommand.parse("14"), "bare small number is ambiguous")
        XCTAssertNil(EntryCommand.parse("6.000"), "6 MHz is out of band")
    }

    func testParseBand() {
        XCTAssertEqual(EntryCommand.parse("40M"), .band(.m40))
        XCTAssertEqual(EntryCommand.parse("20m"), .band(.m20))
        XCTAssertEqual(EntryCommand.parse("160M"), .band(.m160))
        XCTAssertEqual(EntryCommand.parse("70CM"), .band(.cm70))
        XCTAssertEqual(EntryCommand.parse("1.25M"), .band(.cm125))
    }

    /// "222" is what an operator types for 1.25 m — the only band whose spoken
    /// name is not its ADIF string. It has to beat the numeric branch, which
    /// would otherwise read it as 222 kHz and reject it.
    func testParse222AliasFor125Meters() {
        XCTAssertEqual(EntryCommand.parse("222"), .band(.cm125))
        XCTAssertEqual(EntryCommand.parse(" 222 "), .band(.cm125))
        XCTAssertEqual(EntryCommand.parse("223500"), .frequency(kHz: 223500))
        XCTAssertNil(EntryCommand.parse("160"), "bare band numbers stay unparsed for every other band")
    }

    /// Nobody says "thirty-three centimeters" on the air either.
    func testParse902And1296Aliases() {
        XCTAssertEqual(EntryCommand.parse("902"), .band(.cm33))
        XCTAssertEqual(EntryCommand.parse("1296"), .band(.cm23))
        XCTAssertEqual(EntryCommand.parse("33CM"), .band(.cm33))
        XCTAssertEqual(EntryCommand.parse("23cm"), .band(.cm23))
        XCTAssertEqual(EntryCommand.parse("902.1"), .frequency(kHz: 902100))
        XCTAssertEqual(EntryCommand.parse("1296.1"), .frequency(kHz: 1296100))
        XCTAssertEqual(EntryCommand.parse("1296100"), .frequency(kHz: 1296100))
    }

    func testParseMode() {
        XCTAssertEqual(EntryCommand.parse("CW"), .mode("CW"))
        XCTAssertEqual(EntryCommand.parse("ssb"), .mode("SSB"))
        XCTAssertEqual(EntryCommand.parse("USB"), .mode("USB"))
        XCTAssertEqual(EntryCommand.parse("lsb"), .mode("LSB"))
        XCTAssertEqual(EntryCommand.parse("rtty"), .mode("RTTY"))
        XCTAssertEqual(EntryCommand.parse("AM"), .mode("AM"))
        XCTAssertEqual(EntryCommand.parse("FM"), .mode("FM"))
    }

    /// The digital modes sponsors name most after RTTY (FT8 in 23 banked rule
    /// sets, FT4 in 19, PSK in 11). None can be a callsign: each lacks a suffix.
    func testParseDigitalSubModes() {
        XCTAssertEqual(EntryCommand.parse("FT8"), .mode("FT8"))
        XCTAssertEqual(EntryCommand.parse("ft4"), .mode("FT4"))
        XCTAssertEqual(EntryCommand.parse("PSK31"), .mode("PSK31"))
        XCTAssertEqual(EntryCommand.parse("DIGI"), .mode("DIGI"), "still the radio's data mode")
    }

    func testEveryOfferedModeIsATypedCommand() {
        for mode in ModeCatalog.offered {
            XCTAssertEqual(EntryCommand.parse(mode), .mode(mode), mode)
        }
    }

    func testCallsignsAreNotCommands() {
        XCTAssertNil(EntryCommand.parse("K5ABC"))
        XCTAssertNil(EntryCommand.parse("W1AW"))
        XCTAssertNil(EntryCommand.parse("KE5CW"))
        XCTAssertNil(EntryCommand.parse("N0AX/M"))
        XCTAssertNil(EntryCommand.parse("FT8WW"), "a mode token must match the whole field — FT8WW is Crozet")
        XCTAssertNil(EntryCommand.parse("FT4YM"), "and FT4YM is a real call too")
        XCTAssertNil(EntryCommand.parse(""))
        XCTAssertNil(EntryCommand.parse("   "))
    }

    func testWhitespaceTolerated() {
        XCTAssertEqual(EntryCommand.parse("  14025 "), .frequency(kHz: 14025))
        XCTAssertEqual(EntryCommand.parse(" cw "), .mode("CW"))
    }

    /// Above 100 a number was always kHz, so "146.52" was 146 kHz and rejected.
    /// A pointed number that is no band in kHz is megahertz.
    func testParseMegahertzAtVHFAndUp() {
        XCTAssertEqual(EntryCommand.parse("146.52"), .frequency(kHz: 146520), "2 m national FM simplex, as it is said")
        XCTAssertEqual(EntryCommand.parse("146.520"), .frequency(kHz: 146520))
        XCTAssertEqual(EntryCommand.parse("144.2"), .frequency(kHz: 144200), "2 m SSB calling")
        XCTAssertEqual(EntryCommand.parse("223.5"), .frequency(kHz: 223500), "1.25 m FM simplex — 223.5 kHz rounds to 224, no band, so MHz")
        XCTAssertEqual(EntryCommand.parse("446.0"), .frequency(kHz: 446000), "70 cm national FM simplex")
        XCTAssertEqual(EntryCommand.parse("146."), .frequency(kHz: 146000), "a trailing point is still megahertz")
        XCTAssertEqual(EntryCommand.parse("146.52051"), .frequency(kHz: 146520.51), "to the hertz: the radio is set in Hz")
    }

    /// kHz is tried first, exactly as ever: nothing already typed changes meaning.
    func testKilohertzStillWinsWhereItLandsInABand() {
        XCTAssertEqual(EntryCommand.parse("1825.5"), .frequency(kHz: 1825.5), "160 m, not 1825.5 MHz")
        XCTAssertEqual(EntryCommand.parse("14025.5"), .frequency(kHz: 14025.5))
        XCTAssertEqual(EntryCommand.parse("146520"), .frequency(kHz: 146520))
    }

    func testBareIntegersKeepTheirMeaning() {
        XCTAssertNil(EntryCommand.parse("446"), "no point, so kHz — and 446 kHz is no band")
        XCTAssertNil(EntryCommand.parse("599"), "an RST is not a QSY")
        XCTAssertNil(EntryCommand.parse("599.0"), "no band under either reading")
        XCTAssertNil(EntryCommand.parse("14"), "bare small number is ambiguous")
    }

    /// A number too big for `Int` is not a QSY — and must not trap on the way
    /// to `Band.from(freqKHz:)`. The call field has no length cap and ⌘V
    /// pastes whatever is on the clipboard. Nor is a malformed number one:
    /// `allSatisfy` lets "1.2.3" through and only `Double(_:)` refuses it.
    func testMalformedAndAbsurdNumbersAreNotCommands() {
        XCTAssertNil(EntryCommand.parse("99999999999999999999"), "20 digits: the kHz reading is past Int.max")
        XCTAssertNil(EntryCommand.parse("9300000000000000.1"), "16 digits and a point: the MHz reading is past Int.max")
        XCTAssertNil(EntryCommand.parse(String(repeating: "9", count: 400)), "Double(_:) yields infinity here, not nil")
        XCTAssertNil(EntryCommand.parse("1.2.3"), "two points parse as no number at all")
        XCTAssertNil(EntryCommand.parse("."), "and a bare point is not a frequency")
        XCTAssertNil(EntryCommand.parse(".52"), "a point with nothing before it is below 100 and lands in no band")
    }

    /// The kHz-first rule is unambiguous only while no value is in-band under
    /// both readings. That is a property of `Band`'s edges, not of the parser:
    /// today the highest MHz reading is far below the lowest kHz band edge
    /// (1800). A new band could end that in silence — this is what goes red.
    func testNoValueIsInBandAsBothKilohertzAndMegahertz() {
        for asKHz in Band.allCases {
            for asMHz in Band.allCases {
                let lo = max(Double(asKHz.rangeKHz.lowerBound), Double(asMHz.rangeKHz.lowerBound) / 1000)
                let hi = min(Double(asKHz.rangeKHz.upperBound), Double(asMHz.rangeKHz.upperBound) / 1000)
                XCTAssertGreaterThan(lo, hi, "\(asKHz.rawValue) read as kHz overlaps \(asMHz.rawValue) read as MHz")
            }
        }
    }
}
