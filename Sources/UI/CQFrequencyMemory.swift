import Foundation

/// The CQ frequency a log window remembers (⌘J returns to it; Run ⇄ S&P
/// follows the knob round it). It is a place the radio was tuned to, so it is
/// kept as the dial exactly as the radio reported it (ruling R17,
/// 2026-12-10) and turned into the shown number only where it is drawn. What
/// the shown number means can change with the radio still — the RTTY pane
/// coming or going — and that is never a QSY. View state only: nothing here
/// is saved.
@MainActor
struct CQFrequencyMemory {

    /// The radio's dial when the CQ frequency was taken.
    private(set) var dialHz: Int?

    /// Takes where the radio is now. False when it has reported nothing.
    @discardableResult
    mutating func capture(from radio: RadioController) -> Bool {
        guard let hz = radio.reportedFrequencyHz else { return false }
        dialHz = hz
        return true
    }

    /// The number to draw — the mark while the RTTY pane shows.
    func shownHz(on radio: RadioController) -> Int? {
        dialHz.map { radio.shownHz(forDialHz: $0) }
    }

    /// The kHz to hand `setFrequency(kHz:)` to return to it: the shown
    /// number, which that one path converts back to this same dial.
    func recallKHz(on radio: RadioController) -> Double? {
        shownHz(on: radio).map { Double($0) / 1000 }
    }

    /// Where the radio is relative to it, both measured on the dial; nil
    /// with no CQ frequency or no reported frequency.
    func zone(on radio: RadioController, toleranceHz: Int, leaveHz: Int) -> TuningPolicy.Zone? {
        guard let cq = dialHz, let vfo = radio.reportedFrequencyHz else { return nil }
        return TuningPolicy.zone(vfoHz: vfo, cqHz: cq, toleranceHz: toleranceHz, leaveHz: leaveHz)
    }
}
