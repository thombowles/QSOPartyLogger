import Foundation

/// How a call heard reached the call field — for the log, and for the one
/// rule that tells them apart: Return never takes a heard ghost in Run.
enum RTTYTakeHow: String, Sendable {
    /// ⇧⌘Return on the selected call heard.
    case key
    /// A click on a call, in the text or in the row of calls heard.
    case click
    /// The ghost call, by Space — or, searching, by Return under ESM.
    case ghost
}

/// The ghost call drawn from the calls heard (design 2026-12-09, "What the
/// operator sees", "Ghost call"; rulings R2 and R19). Pure.
///
/// - "Best" is a new multiplier first, then a new station, newest first;
///   never a dupe, never this station's own call.
/// - Searching, a call heard in the last `outranksSpotSeconds` outranks a
///   spot under the VFO; an older one is the ghost only where no spot is.
/// - Running, only a call heard since this station's last transmission
///   ended is the ghost: none while transmitting, none before the first
///   transmission of the session. Return never takes it there (EntryFlow).
enum RTTYGhost {

    /// "A call heard in the last 30 seconds outranks a spot under the VFO."
    static let outranksSpotSeconds: TimeInterval = 30

    /// The best of `heard` (newest first) for the ghost, or nil.
    static func best(
        in heard: [RTTYHeardCall], status: (String) -> SpotStatus, myCall: String,
        running: Bool, transmissionEndedAt: Date?, isTransmitting: Bool
    ) -> RTTYHeardCall? {
        if running {
            guard !isTransmitting, transmissionEndedAt != nil else { return nil }
        }
        let own = myCall.trimmingCharacters(in: .whitespaces).uppercased()
        var best: (call: RTTYHeardCall, rank: Int)?
        for call in heard {
            guard call.call != own else { continue }
            if running, let ended = transmissionEndedAt, call.heardAt < ended { continue }
            let rank: Int
            switch status(call.call) {
            case .worked: continue
            case .neededMultiplier: rank = 0
            case .unworked: rank = 1
            }
            // `heard` is newest first, so the first of a rank wins it.
            if best == nil || rank < best!.rank { best = (call, rank) }
        }
        return best?.call
    }

    /// The ghost the empty call field shows: the spot under the VFO or the
    /// call heard, by the rules above. `heard` is the call heard as a spot
    /// (`SpotSource.heard`), heard at `heardAt`.
    static func frame(spot: Spot?, heard: Spot?, heardAt: Date?, running: Bool, now: Date) -> Spot? {
        guard let heard else { return spot }
        if running { return heard }
        guard let spot else { return heard }
        guard let heardAt else { return spot }
        return now.timeIntervalSince(heardAt) <= outranksSpotSeconds ? heard : spot
    }
}

/// The words of one transmission heard that the offered exchange reads, for
/// the station in the call field (design 2026-12-09, "Exchange offered": "the
/// text that station sends"). Pure.
enum RTTYOfferWords {

    /// The words after `call`'s first copy, its further copies left out; a
    /// transmission without `call` that holds another call heard is another
    /// station's, and gives nil; one with neither is read whole.
    static func words(in text: String, call: String, otherCalls: Set<String>) -> [String]? {
        let call = call.trimmingCharacters(in: .whitespaces).uppercased()
        guard !call.isEmpty else { return nil }
        let words = text.uppercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if let first = words.firstIndex(of: call) {
            return words[(first + 1)...].filter { $0 != call }
        }
        if words.contains(where: { $0 != call && otherCalls.contains($0) }) { return nil }
        return words
    }
}
