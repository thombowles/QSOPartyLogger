import Foundation

/// Where a spot came from. The two feeds differ in more than origin: a hub
/// spot carries a county and stays useful for far longer, so lifetime and
/// multiplier handling both key off this.
enum SpotSource: String, Codable, Sendable {
    /// A DX cluster node — the historical source, and still the high-volume one.
    case cluster
    /// qsopartyhub.com, the board several QSO party sponsors point operators at.
    case hub
    /// Your own log. Nobody spotted this station; you worked him, and the band
    /// map carries him so the frequency does not read as empty ten minutes
    /// later. N1MM's bandmap does the same for calls the operator typed.
    case local
    /// POTA's activator board — the spot carries the activator's park, which
    /// is what a hunter pounces for (spec 2026-08-25 decision 3).
    case pota
    /// A call the RTTY decoder heard, drawn as the ghost call (design
    /// 2026-12-09, "Ghost call"). Never in the spot store: it lives only in
    /// the entry row's call frame.
    case heard
}

/// One spot. Identity is call + band, so a re-spot of the same station
/// replaces the older entry instead of stacking up.
struct Spot: Identifiable, Equatable, Sendable {
    var call: String
    var freqKHz: Double
    var spotter: String
    var comment: String
    var receivedAt: Date
    /// County abbreviation, when the source knew one. Cluster spots never do;
    /// hub spots usually do, and it is the multiplier the party is scored on.
    var county: String?
    var source: SpotSource = .cluster
    /// The activator's POTA park, when the source knew one — the board's
    /// core datum; nil from every other feed.
    var park: String? = nil
    /// Whether the frequency was read as typed or recovered from a value that
    /// was not valid as written. A reconstructed frequency is inference, and
    /// the operator should be told before the radio moves there.
    var frequencyConfidence: HubFrequency.Confidence = .reported
    /// A later spot on this frequency corrected this call. Marked rather than
    /// dropped — the heuristic rests on few observed instances.
    var isSuperseded: Bool = false

    /// `nil` for a frequency on no band — and for one that is no frequency
    /// (NaN, infinity, beyond `Int`). This sits under `id`, which the store
    /// evaluates on every add, so it must never trap whatever built the spot.
    var band: Band? {
        Band.from(freqKHz: freqKHz)
    }

    var id: String {
        "\(call)|\(band?.rawValue ?? "?")"
    }
}
