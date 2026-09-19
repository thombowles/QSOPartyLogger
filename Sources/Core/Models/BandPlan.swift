import Foundation

/// Where CW ends, phone begins and FM takes over on each band, so a QSY can
/// put the radio in the right mode without the operator reaching for the mode
/// knob.
///
/// **Not to be confused with `SpotFilter.modeClass`.** That one guesses what
/// mode a *cluster spot* is in — a comment-first heuristic that wants the FT8
/// watering holes and is allowed to be wrong. This decides what mode *your
/// radio* should be in, from the regulations, and must not be wrong. The two
/// tables answer different questions and neither should be rewritten in terms
/// of the other.
///
/// Sources, banked in `docs/research/band_plan_sources.md`:
///
/// - **47 CFR §97.305(c)** (law.cornell.edu/cfr/text/47/97.305, read
///   2026-07-25) — the emission-type table, which is what says where phone is
///   permitted at all. Deliberately *not* §97.301(a)'s license-class phone
///   edges: the logger does not know the operator's class, and putting a radio
///   in SSB is not itself an unlawful act.
/// - **47 CFR §97.301(a)** (read 2026-07-25) for the one boundary §97.305(c)
///   names without a number: 80 m is 3.500–3.600 MHz and 75 m is 3.600–4.000
///   MHz in ITU Region 2, so the crossover is 3600 kHz.
/// - **ARRL band plan** (arrl.org/band-plan, read 2026-07-25) for 160 m alone,
///   where §97.305(c) permits phone across the whole band and so supplies no
///   crossover. The plan reads "1.843-2.000 SSB, SSTV and other wideband
///   modes".
/// - **ARRL band plan** again for where FM begins (read 2026-09-19) —
///   `fmFrom`, banked as Source 6.
enum BandPlan {

    private enum PhoneEdge {
        /// Phone starts at this frequency in kHz; below it the band is CW.
        case from(Double)
        /// Phone is never authorized on the band, so all of it is CW.
        case never
    }

    /// Where phone begins on each band. A band is absent when no defensible
    /// CW/phone boundary exists:
    ///
    /// - **60 m** — five channels, USB by rule with CW and data also permitted.
    ///   Nothing about a frequency there implies one mode over another.
    /// - **1.25 m, 70 cm** — all-mode allocations whose plans are organised by
    ///   activity (EME, beacons, repeater pairs, FM simplex), not by a single
    ///   CW→phone split. They do have an FM edge (`fmFrom`); below it the plan
    ///   has no opinion, except to take FM back to SSB.
    /// - **33 cm, 23 cm** — plans that interleave weak-signal, ATV, digital and
    ///   FM segments all the way up. No single split, so no opinion.
    private static let plan: [Band: PhoneEdge] = [
        .m160: .from(1843),   // ARRL band plan; §97.305(c) permits phone band-wide
        .m80: .from(3600),    // §97.301(a): 80 m 3.500–3.600, 75 m 3.600–4.000 (Region 2)
        .m40: .from(7125),    // §97.305(c); the 7.075–7.100 phone row is Region 1/3 + Pacific
        .m30: .never,         // §97.305(c) gives 30 m an RTTY/data row and no phone row
        .m20: .from(14150),
        .m17: .from(18110),
        .m15: .from(21200),
        .m12: .from(24930),
        .m10: .from(28300),
        .m6: .from(50100),    // §97.305(c) phone from 50.1; ARRL "50.0-50.1 CW, beacons"
        .m2: .from(144100),   // §97.305(c) phone from 144.1; ARRL "144.05-144.10 General CW"
    ]

    /// Where FM begins — a separate fact from the CW/phone crossover. The edge
    /// is the lower bound of the lowest repeater or FM row of the ARRL band
    /// plan above which the plan lists no CW, SSB, weak-signal, EME, beacon or
    /// satellite row: above it FM is the only phone mode the plan has a use
    /// for. Rows banked in `docs/research/band_plan_sources.md`, Source 6.
    ///
    /// 2 m's edge is 146.010, not 144.600: "144.60-144.90 FM repeater inputs"
    /// has weak-signal, linear-translator and OSCAR rows above it. 33 cm and
    /// 23 cm have none — their plans interleave weak-signal, ATV and FM.
    private static let fmFrom: [Band: Double] = [
        .m10: 29_520,     // "29.520-29.590 Repeater Inputs", "29.600 FM Simplex"
        .m6: 51_120,      // "51.12-51.48 Repeater inputs (19 channels)"
        .m2: 146_010,     // "146.01-146.37 Repeater inputs", "146.52 National Simplex Calling Frequency"
        .cm125: 222_250,  // "222.25-223.38 FM repeater inputs only"
        .cm70: 442_000,   // "442.00-445.00 Repeater inputs and outputs", "446.00 National simplex frequency"
    ]

    /// What the plan expects at a frequency. Private: callers see raw mode
    /// strings; the enum is what makes `rawModeChange` exhaustive.
    private enum PlanMode: String {
        case cw = "CW", ssb = "SSB", fm = "FM"
    }

    private static func planMode(atKHz kHz: Double) -> PlanMode? {
        guard let band = Band.from(freqKHz: Int(kHz.rounded())) else { return nil }
        if let fm = fmFrom[band], kHz >= fm { return .fm }
        guard let edge = plan[band] else { return nil }
        switch edge {
        case .never: return .cw
        case .from(let phoneStart): return kHz >= phoneStart ? .ssb : .cw
        }
    }

    /// The raw mode the plan expects at a frequency — "CW", "SSB" or "FM" — or
    /// `nil` where it has no opinion. "SSB" rather than USB/LSB on purpose:
    /// `RadioController` resolves the sideband against the freshest frequency
    /// it knows (`resolvedRawMode`), and a driver falls back to its own polled
    /// frequency if a bare "SSB" ever reaches it. Never a digital mode.
    static func planRawMode(atKHz kHz: Double) -> String? {
        planMode(atKHz: kHz)?.rawValue
    }

    /// The mode the radio belongs in at a frequency, or `nil` on the bands and
    /// frequencies where the plan has no opinion. Only ever `.cw` or `.phone` —
    /// the band plan never selects a digital mode.
    static func radioMode(atKHz kHz: Double) -> ModeClass? {
        planRawMode(atKHz: kHz).map(ModeClass.classify(rawMode:))
    }

    /// The mode to switch to when QSYing to `kHz` while operating in
    /// `currentMode`, or `nil` to leave the mode alone.
    ///
    /// Two cases deliberately leave it alone beyond "the plan has no opinion":
    ///
    /// - The mode is already right, so a QSY can never thrash the radio.
    /// - The operator is running a digital mode and the target is the band's
    ///   CW/data portion, where that digital mode is perfectly at home. N1MM's
    ///   manual makes the mirror-image promise — it "does not switch the radio
    ///   automatically to a digital mode if you click within a digital band
    ///   segment" — and dragging a RTTY operator into CW is the same
    ///   presumption in the other direction. Moving into the *phone* segment
    ///   does switch them, because RTTY does not belong there.
    static func modeChange(toKHz kHz: Double, currentMode: ModeClass) -> ModeClass? {
        guard let target = radioMode(atKHz: kHz), target != currentMode else { return nil }
        if currentMode == .digital, target == .cw { return nil }
        return target
    }

    /// The raw mode to command when QSYing to `kHz` while operating in
    /// `currentRawMode`, or `nil` to leave the radio alone — the tune path's
    /// question, where `modeChange` is the needed-mult chips'. Both read the
    /// same tables.
    ///
    /// Into an FM segment: FM, unless it already is. Into an SSB segment: a
    /// phone mode that is not FM is already right and is left alone (the
    /// operator's USB, LSB or AM); FM is not — it does not belong there. Into
    /// the CW portion: the class rules of `modeChange`, unchanged.
    ///
    /// One case where the plan has no opinion and still acts: FM, below the
    /// FM edge of a band that has one. FM above the edge is this plan's doing,
    /// and below it FM does not belong — even on 1.25 m and 70 cm, where the
    /// plan will not choose between CW and SSB. Two sponsors' own frequency
    /// tables (IAQP, SDQP: 432.105 / 432.150 / 446.550) walk an operator from
    /// one to the other.
    static func rawModeChange(toKHz kHz: Double, currentRawMode: String) -> String? {
        let current = currentRawMode.uppercased()
        let currentClass = ModeClass.classify(rawMode: current)
        guard let target = planMode(atKHz: kHz) else {
            guard current == PlanMode.fm.rawValue,
                  let band = Band.from(freqKHz: Int(kHz.rounded())),
                  let fmStart = fmFrom[band], kHz < fmStart else { return nil }
            return PlanMode.ssb.rawValue
        }
        switch target {
        case .fm: return current == PlanMode.fm.rawValue ? nil : PlanMode.fm.rawValue
        case .ssb: return currentClass == .phone && current != PlanMode.fm.rawValue ? nil : PlanMode.ssb.rawValue
        case .cw: return currentClass == .phone ? PlanMode.cw.rawValue : nil
        }
    }

    /// The tune path's whole decision: the raw mode to command after an
    /// app-initiated QSY, or `nil` — because the operator has switched the
    /// follow off, because the plan has nothing to change, because the contest
    /// does not run the target's class (a CW-only sponsor's band plan has no
    /// phone segment as far as that contest is concerned), or because its
    /// sponsor bars that raw mode by name (`excludedModes`). The same rule the
    /// pickers, the typed path and the engine follow: one route to a mode must
    /// not be the exception. `allowedClasses` nil means no party: everything is
    /// allowed.
    static func rawModeToCommand(toKHz kHz: Double, currentRawMode: String,
                                 followBandPlan: Bool, allowedClasses: [ModeClass]?,
                                 excludedRawModes: [String] = []) -> String? {
        guard followBandPlan,
              let rawMode = rawModeChange(toKHz: kHz, currentRawMode: currentRawMode),
              allowedClasses?.contains(ModeClass.classify(rawMode: rawMode)) ?? true,
              !excludedRawModes.contains(where: { $0.caseInsensitiveCompare(rawMode) == .orderedSame })
        else { return nil }
        return rawMode
    }

    /// The sideband "SSB" means at a frequency — the raw mode a driver is
    /// actually sent. IARU Region 2 Band Plan (September 2020), Definitions:
    /// "For SSB phone operations below 10 MHz use lower sideband (LSB); above
    /// 10 MHz use upper sideband (USB). Exception: On 60 m band (5.3 MHz) the
    /// best practice is to use upper sideband (USB)." The 60 m exception is
    /// US regulation besides — §97.303(h)(3) puts the phone carrier 1.5 kHz
    /// below the channel center, an upper-sideband carrier. Quotes banked in
    /// `docs/research/band_plan_sources.md` (Source 4).
    static func sidebandRawMode(atKHz kHz: Double) -> String {
        if Band.from(freqKHz: Int(kHz.rounded())) == .m60 { return "USB" }
        return kHz < 10_000 ? "LSB" : "USB"
    }
}
