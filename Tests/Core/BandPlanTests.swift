import XCTest
@testable import QSOPartyLogger

/// CW→phone crossovers. Every boundary here traces to 47 CFR §97.305(c),
/// §97.301(a) for the 80/75 m split, or the ARRL band plan for 160 m — see
/// `docs/research/band_plan_sources.md`.
final class BandPlanTests: XCTestCase {

    // MARK: Crossovers

    func testCrossoverOnEveryBandWithASplit() {
        let cases: [(band: String, phoneStart: Double)] = [
            ("160m", 1843),
            ("80m", 3600),
            ("40m", 7125),
            ("20m", 14150),
            ("17m", 18110),
            ("15m", 21200),
            ("12m", 24930),
            ("10m", 28300),
            ("6m", 50100),
            ("2m", 144100),
        ]
        for (band, phoneStart) in cases {
            XCTAssertEqual(
                BandPlan.radioMode(atKHz: phoneStart - 1), .cw,
                "\(band): just below \(phoneStart) is CW"
            )
            XCTAssertEqual(
                BandPlan.radioMode(atKHz: phoneStart), .phone,
                "\(band): the crossover itself is phone"
            )
            XCTAssertEqual(
                BandPlan.radioMode(atKHz: phoneStart + 1), .phone,
                "\(band): above \(phoneStart) is phone"
            )
        }
    }

    // MARK: Sideband convention

    /// IARU Region 2 Band Plan (September 2020), Definitions: "For SSB phone
    /// operations below 10 MHz use lower sideband (LSB); above 10 MHz use
    /// upper sideband (USB)." — `docs/research/band_plan_sources.md`.
    func testSidebandConventionPerBand() {
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 1850), "LSB", "160m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 3790), "LSB", "75m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 7188), "LSB", "40m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 14225), "USB", "20m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 18140), "USB", "17m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 21300), "USB", "15m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 24950), "USB", "12m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 28400), "USB", "10m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 50125), "USB", "6m")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 144200), "USB", "2m")
    }

    /// The R2 definition's own exception, and US regulation besides
    /// (§97.303(h)(3) puts the phone carrier 1.5 kHz below channel center —
    /// an upper-sideband carrier): 60 m is USB despite being below 10 MHz.
    func testSixtyMetersIsUpperSidebandDespiteBeingBelow10MHz() {
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 5332), "USB")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 5357), "USB")
        XCTAssertEqual(BandPlan.sidebandRawMode(atKHz: 5405), "USB")
    }

    func testTypicalContestFrequencies() {
        XCTAssertEqual(BandPlan.radioMode(atKHz: 14040), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 14250), .phone)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 7040), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 7220), .phone)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 3550), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 3850), .phone)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 21350), .phone)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 28040), .cw)
    }

    /// The band map plots the whole band, so both edges must answer.
    func testBandEdges() {
        XCTAssertEqual(BandPlan.radioMode(atKHz: 14000), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 14350), .phone)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 1800), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 2000), .phone)
    }

    /// 47 CFR §97.305(c) gives 30 m an RTTY/data row and no phone row.
    func test30MetersIsNeverPhone() {
        XCTAssertEqual(BandPlan.radioMode(atKHz: 10100), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 10140), .cw)
        XCTAssertEqual(BandPlan.radioMode(atKHz: 10150), .cw)
    }

    /// The band plan never claims to know a mode it cannot defend.
    func testBandsWithNoDefensibleSplit() {
        XCTAssertNil(BandPlan.radioMode(atKHz: 5332), "60 m is channelized")
        XCTAssertNil(BandPlan.radioMode(atKHz: 5405), "60 m is channelized")
        XCTAssertNil(BandPlan.radioMode(atKHz: 222100), "1.25 m is all-mode")
        XCTAssertNil(BandPlan.radioMode(atKHz: 432100), "70 cm is all-mode")
    }

    func testOutsideEveryBandHasNoOpinion() {
        XCTAssertNil(BandPlan.radioMode(atKHz: 5000), "WWV, not an amateur band")
        XCTAssertNil(BandPlan.radioMode(atKHz: 27185), "CB, not an amateur band")
        XCTAssertNil(BandPlan.radioMode(atKHz: 0))
    }

    // MARK: Mode changes

    func testChangesModeWhenTheSegmentDisagrees() {
        XCTAssertEqual(BandPlan.modeChange(toKHz: 14250, currentMode: .cw), .phone)
        XCTAssertEqual(BandPlan.modeChange(toKHz: 14040, currentMode: .phone), .cw)
        XCTAssertEqual(BandPlan.modeChange(toKHz: 7220, currentMode: .cw), .phone)
    }

    /// Nothing to do means nothing sent — a QSY can never thrash the radio.
    func testNoChangeWhenTheModeIsAlreadyRight() {
        XCTAssertNil(BandPlan.modeChange(toKHz: 14040, currentMode: .cw))
        XCTAssertNil(BandPlan.modeChange(toKHz: 14250, currentMode: .phone))
    }

    func testNoChangeWhereThePlanHasNoOpinion() {
        XCTAssertNil(BandPlan.modeChange(toKHz: 5332, currentMode: .cw))
        XCTAssertNil(BandPlan.modeChange(toKHz: 5332, currentMode: .phone))
        XCTAssertNil(BandPlan.modeChange(toKHz: 27185, currentMode: .cw))
    }

    /// A RTTY operator moving around the CW/data portion of a band stays in
    /// RTTY — that mode belongs there. Moving into the phone segment does
    /// switch them, because RTTY does not belong there.
    func testDigitalOperatorIsLeftAloneInTheDataPortion() {
        XCTAssertNil(BandPlan.modeChange(toKHz: 14080, currentMode: .digital))
        XCTAssertNil(BandPlan.modeChange(toKHz: 7040, currentMode: .digital))
        XCTAssertNil(BandPlan.modeChange(toKHz: 10140, currentMode: .digital), "30 m is all data")
        XCTAssertEqual(BandPlan.modeChange(toKHz: 14250, currentMode: .digital), .phone)
    }

    /// The band plan only ever selects CW or SSB, so a digital mode can never
    /// come out of it.
    func testNeverSelectsADigitalMode() {
        for kHz in stride(from: 1800.0, through: 148_000.0, by: 137) {
            XCTAssertNotEqual(BandPlan.radioMode(atKHz: kHz), .digital, "\(kHz) kHz")
            for current in ModeClass.allCases {
                XCTAssertNotEqual(
                    BandPlan.modeChange(toKHz: kHz, currentMode: current), .digital,
                    "\(kHz) kHz from \(current)"
                )
            }
        }
    }

    // MARK: Raw mode strings

    /// "SSB" not "USB"/"LSB": `RadioController` picks the sideband from the
    /// frequency. Every raw mode the plan emits has to survive the round trip
    /// through the classifier the log and the entry bar use.
    func testEveryRawModeThePlanEmitsRoundTrips() {
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 14_040), "CW")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 14_250), "SSB")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 146_520), "FM")
        XCTAssertEqual(ModeClass.classify(rawMode: "CW"), .cw)
        XCTAssertEqual(ModeClass.classify(rawMode: "SSB"), .phone)
        XCTAssertEqual(ModeClass.classify(rawMode: "FM"), .phone)
    }

    /// The K3 resolves "SSB" to the conventional sideband, so the string the
    /// band plan emits has to be one the driver accepts.
    func testDriversAcceptTheBandPlansRawModes() {
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "CW", frequencyHz: 14_040_000), "MD3;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "SSB", frequencyHz: 14_250_000), "MD2;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "SSB", frequencyHz: 3_850_000), "MD1;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "FM", frequencyHz: 146_520_000), "MD4;")
    }

    // MARK: FM — docs/research/band_plan_sources.md, Source 6

    func testFMEdgeOnEveryBandThatHasOne() {
        let cases: [(band: String, fmStart: Double)] = [
            ("10m", 29_520), ("6m", 51_120), ("2m", 146_010), ("1.25m", 222_250), ("70cm", 442_000),
        ]
        for (band, fmStart) in cases {
            XCTAssertNotEqual(BandPlan.planRawMode(atKHz: fmStart - 1), "FM", "\(band): just below \(fmStart) is not FM")
            XCTAssertEqual(BandPlan.planRawMode(atKHz: fmStart), "FM", "\(band): the edge itself is FM")
            XCTAssertEqual(BandPlan.planRawMode(atKHz: fmStart + 1), "FM", "\(band): above \(fmStart) is FM")
        }
    }

    /// The frequencies sponsors actually suggest for FM: COQP 52.525 and
    /// 146.52, IAQP/SDQP 52.550 / 146.550 / 446.550, WIQP 223.520 and 446.025.
    func testTheSponsorsFMFrequenciesAreFM() {
        for kHz in [29_600.0, 52_525, 52_550, 146_520, 146_550, 147_555, 223_500, 223_520, 446_000, 446_025, 446_550] {
            XCTAssertEqual(BandPlan.planRawMode(atKHz: kHz), "FM", "\(kHz) kHz")
        }
    }

    func testBelowTheFMEdgeTheOldAnswersStand() {
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 144_200), "SSB", "2 m SSB calling")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 144_650), "SSB", "144.60–144.90 is not the edge: weak-signal rows lie above it")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 50_125), "SSB")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 28_400), "SSB")
        XCTAssertNil(BandPlan.planRawMode(atKHz: 432_100), "70 cm still has no CW/phone crossover")
        XCTAssertNil(BandPlan.planRawMode(atKHz: 222_100), "nor has 1.25 m")
    }

    func testThirtyThreeAndTwentyThreeCentimetersHaveNoOpinion() {
        for kHz in [902_100.0, 927_500, 1_294_500, 1_296_100] {
            XCTAssertNil(BandPlan.planRawMode(atKHz: kHz), "\(kHz) kHz")
            XCTAssertNil(BandPlan.rawModeChange(toKHz: kHz, currentRawMode: "FM"))
        }
    }

    func testRawModeChangeTransitionTable() {
        let fm = 146_520.0, ssb = 14_250.0, cw = 14_040.0
        // Plan says FM
        XCTAssertNil(BandPlan.rawModeChange(toKHz: fm, currentRawMode: "FM"))
        for current in ["USB", "SSB", "AM", "CW", "RTTY", "FT8"] {
            XCTAssertEqual(BandPlan.rawModeChange(toKHz: fm, currentRawMode: current), "FM", current)
        }
        // Plan says SSB
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: "FM"), "SSB", "FM does not belong in an SSB segment")
        for current in ["USB", "LSB", "SSB", "AM"] {
            XCTAssertNil(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: current), "\(current) is already right")
        }
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: "CW"), "SSB")
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: "RTTY"), "SSB", "RTTY does not belong in the phone segment")
        // Plan says CW
        XCTAssertNil(BandPlan.rawModeChange(toKHz: cw, currentRawMode: "CW"))
        XCTAssertNil(BandPlan.rawModeChange(toKHz: cw, currentRawMode: "RTTY"), "a digital operator is at home in the CW/data portion")
        XCTAssertNil(BandPlan.rawModeChange(toKHz: cw, currentRawMode: "FT8"))
        for current in ["USB", "FM", "AM"] {
            XCTAssertEqual(BandPlan.rawModeChange(toKHz: cw, currentRawMode: current), "CW", current)
        }
        // No opinion
        XCTAssertNil(BandPlan.rawModeChange(toKHz: 432_100, currentRawMode: "USB"), "no CW/phone split on 70 cm: USB is left alone")
        XCTAssertNil(BandPlan.rawModeChange(toKHz: 5_332, currentRawMode: "CW"))
    }

    /// FM above the edge is this plan's doing, so below it the plan takes it
    /// back — even on 1.25 m and 70 cm, where it will not choose between CW and
    /// SSB. IAQP's and SDQP's own tables list 432.105 / 432.150 / 446.550: an
    /// operator following them must not arrive on the weak-signal segment in FM.
    func testFMIsTakenBackToSSBBelowTheEdgeWhereThePlanHasNoOtherOpinion() {
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: 432_100, currentRawMode: "FM"), "SSB", "70 cm weak-signal calling")
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: 432_150, currentRawMode: "FM"), "SSB", "IAQP's own 70 cm SSB frequency")
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: 222_100, currentRawMode: "FM"), "SSB", "1.25 m weak-signal calling")
        for current in ["USB", "LSB", "AM", "CW", "RTTY", "FT8"] {
            XCTAssertNil(BandPlan.rawModeChange(toKHz: 432_100, currentRawMode: current), "\(current): still no opinion")
        }
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: 446_000, currentRawMode: "USB"), "FM", "and above the edge, FM as ever")
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: 223_500, currentRawMode: "USB"), "FM")
        XCTAssertNil(BandPlan.rawModeChange(toKHz: 902_100, currentRawMode: "FM"), "33 cm has no FM edge, so nothing to take back")
        XCTAssertNil(BandPlan.rawModeChange(toKHz: 5_332, currentRawMode: "FM"), "nor has 60 m")
    }

    func testTheTunePathsWholeDecision() {
        XCTAssertEqual(BandPlan.rawModeToCommand(toKHz: 146_520, currentRawMode: "USB", followBandPlan: true, allowedClasses: nil), "FM")
        XCTAssertNil(BandPlan.rawModeToCommand(toKHz: 146_520, currentRawMode: "USB", followBandPlan: false, allowedClasses: nil),
                     "Follow band plan on QSY is off: the radio is left alone")
        XCTAssertNil(BandPlan.rawModeToCommand(toKHz: 14_250, currentRawMode: "CW", followBandPlan: true, allowedClasses: [.cw]),
                     "a CW-only contest has no phone segment")
        XCTAssertEqual(BandPlan.rawModeToCommand(toKHz: 14_250, currentRawMode: "CW", followBandPlan: true, allowedClasses: [.phone, .cw]), "SSB")
        XCTAssertNil(BandPlan.rawModeToCommand(toKHz: 146_550, currentRawMode: "FM", followBandPlan: true, allowedClasses: nil), "already right")
    }

    /// The tune path is a route to a mode like any other: it honours a sponsor's
    /// barred modes as the pickers, the typed path and the engine do. No bundled
    /// sponsor bars CW, SSB or FM — this is what holds the line the day one does.
    func testTheTunePathHonoursASponsorsBarredModes() {
        XCTAssertNil(BandPlan.rawModeToCommand(toKHz: 146_520, currentRawMode: "USB", followBandPlan: true,
                                               allowedClasses: nil, excludedRawModes: ["fm"]),
                     "barred by name, case-blind: the radio is left where it is")
        XCTAssertEqual(BandPlan.rawModeToCommand(toKHz: 146_520, currentRawMode: "USB", followBandPlan: true,
                                                 allowedClasses: nil, excludedRawModes: ["FT8", "FT4"]), "FM",
                       "the sponsors that bar FT8/FT4 do not touch the tune path")
        XCTAssertEqual(BandPlan.rawModeToCommand(toKHz: 14_250, currentRawMode: "CW", followBandPlan: true,
                                                 allowedClasses: [.phone, .cw], excludedRawModes: []), "SSB")
    }

    /// The needed-mult chips ask the class-level question and the tune path the
    /// raw one. They read the same tables, so they cannot disagree.
    func testRawAndClassLevelAnswersNeverDisagree() {
        let currents = ["CW", "USB", "LSB", "AM", "FM", "RTTY", "FT8"]
        for kHz in stride(from: 1_800.0, through: 450_000.0, by: 37.0) {
            for current in currents {
                let cls = ModeClass.classify(rawMode: current)
                let byClass = BandPlan.modeChange(toKHz: kHz, currentMode: cls)
                let byRaw = BandPlan.rawModeChange(toKHz: kHz, currentRawMode: current)
                if let byClass {
                    XCTAssertEqual(byRaw.map(ModeClass.classify(rawMode:)), byClass, "\(kHz) kHz from \(current)")
                } else if let byRaw {
                    XCTAssertEqual(ModeClass.classify(rawMode: byRaw), cls,
                                   "\(kHz) kHz from \(current): a raw change with no class change stays inside the class (FM ⇄ SSB)")
                }
            }
        }
    }
}
