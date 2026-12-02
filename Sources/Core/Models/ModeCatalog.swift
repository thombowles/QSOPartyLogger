import Foundation

/// The raw modes the app offers by name, and the rules that turn a picker's
/// word into a list and a radio's word into a picker entry.
///
/// A raw mode is a string on purpose (`QSO.rawMode`): the log keeps whatever a
/// radio or an older build wrote, and `ModeClass.classify` files it under one
/// of the three classes sponsors score by. This table is only what the app
/// *offers*. The eight are the modes the bundled sponsors' own rules name most
/// (banked captures, counted 2026-09-19: SSB 51 contests, RTTY 28, FM 23,
/// FT8 23, FT4 19, AM 18, PSK 11 — then a cliff to JS8 at 4), and sponsors say
/// in so many words that FM and AM are phone: COQP "CW and Phone (SSB, AM,
/// FM)", NYQP "Phone only (SSB, FM, AM)", NDQP "SSB/FM both counts as Phone".
enum ModeCatalog {

    /// Picker order. Each entry's class is `ModeClass.classify(rawMode:)`.
    static let offered = ["CW", "SSB", "FM", "AM", "RTTY", "FT8", "FT4", "PSK31"]

    /// The typed command for the radio's data mode, and the word
    /// `RadioController.resolvedRawMode` hands a driver for a digital sub-mode.
    /// CAT vocabulary, not a mode a contact is logged in. The drivers spell it
    /// themselves in their own mode tables — that is their protocol's word to
    /// own — but the app layer spells it here and nowhere else.
    static let dataModeToken = "DIGI"

    /// The list a picker shows: `offered`, kept to the contest's classes, minus
    /// what its sponsor bars.
    static func offered(classes: [ModeClass], excluding: [String]) -> [String] {
        let barred = Set(excluding.map { $0.uppercased() })
        return Self.offered.filter { classes.contains(ModeClass.classify(rawMode: $0)) && !barred.contains($0) }
    }

    /// The list for a party — every class and nothing barred when there is
    /// none (POTA, a general contest). The one place a party's mode rules
    /// reach a picker.
    ///
    /// TODO(spec §1.4): party-shaped. A v2 contest's own `allowedRawModes` /
    /// `excludedRawModes` are enforced by the engine and invisible here, so for
    /// a standalone contest the pickers can offer a mode the fold will void.
    /// No bundled v2 contest sets either; retire with the party bridge.
    static func offered(for party: PartyDefinition?) -> [String] {
        offered(classes: party?.allowedModeClasses ?? ModeClass.allCases, excluding: party?.excludedRawModes ?? [])
    }

    /// Any raw mode → the picker entry that stands for it. USB and LSB are
    /// SSB; an offered mode is itself; anything else is its class's first
    /// entry (CW / SSB / RTTY).
    static func pickerToken(for rawMode: String) -> String {
        let raw = rawMode.uppercased()
        if raw == "USB" || raw == "LSB" { return "SSB" }
        if offered.contains(raw) { return raw }
        switch ModeClass.classify(rawMode: raw) {
        case .cw: return "CW"
        case .phone: return "SSB"
        case .digital: return "RTTY"
        }
    }

    /// `pickerToken(for:)`, held to a list. A picker's selection must be one
    /// of its own entries — SwiftUI renders anything else blank while the value
    /// still applies — so a raw mode whose entry the list lacks (an `FT8` row in
    /// a party with no digital class) falls to the list's first entry.
    static func pickerToken(for rawMode: String, in list: [String]) -> String {
        let token = pickerToken(for: rawMode)
        return list.contains(token) ? token : (list.first ?? token)
    }

    /// Edit Contact's list: the offered modes plus the row's own raw mode when
    /// that is not among them, so a `USB` row from CAT shows `USB` and an
    /// untouched save keeps it — the picker must never rewrite a mode the
    /// operator did not touch.
    static func editList(offered: [String], current: String) -> [String] {
        offered.contains(current) ? offered : [current] + offered
    }

    // MARK: What a contact is logged as

    /// The raw mode a contact made right now is logged with.
    ///
    /// No radio: the Mode picker's word. A radio that names its mode (CW, USB,
    /// LSB, FM, AM — or any word the app has no case for): the radio's word, as
    /// ever. A radio in its *data* mode: the operator's digital mode. Every
    /// driver reports data as the one word "RTTY" (`K3Mode.data` and
    /// `.dataReverse`, `QMXMode.fsk` and `.fskReverse`, Flex DIGU/DIGL),
    /// because a radio cannot know whether the sound card is sending RTTY or
    /// FT8, and Cabrillo needs to (`RY` against `DG`).
    ///
    /// Keyed on that word and not on the digital *class*: `ModeClass.classify`
    /// files every unknown word under digital, and a driver that passes an
    /// unknown word through must have it shown and logged as itself — the bar
    /// shows what will be logged, and that is only a guard while it is true.
    static func loggedRawMode(radio: String?, manual: String, digital: String) -> String {
        guard let radio else { return manual }
        return radio.uppercased() == "RTTY" ? digital : radio
    }

    // There is deliberately no step between the station's digital mode and the
    // log. One used to stand here, `digitalMode(chosen:offered:)`, swapping a
    // mode the contest bars for the first digital mode it offers. That logged
    // an FT8 contact as RTTY: scored, and exported `RY`. Tom's answer to the
    // spec's Open question #4 (2026-12-02) was to log what was declared: a
    // barred mode makes an invalid-mode row, and `notices` says so in the bar.

    /// What a typed mode means for the log. `DIGI` names the radio's data mode,
    /// so it keeps whatever digital mode is already in force; every other typed
    /// mode is itself.
    static func loggedMode(forTyped typed: String, digitalInForce: String) -> String {
        let mode = typed.uppercased()
        return mode == dataModeToken ? digitalInForce : mode
    }

    // MARK: A typed mode the contest does not offer

    /// Whether a typed mode is one the contest's pickers would offer: its class
    /// is run and its sponsor does not bar it. One rule for both, because the
    /// operator's question is the same — "can I log this here?" — and because a
    /// party that bars a whole class (Colorado: "Digital modes are not
    /// permitted") names no mode to exclude. USB and LSB stand or fall with SSB.
    static func isOffered(_ rawMode: String, for party: PartyDefinition?) -> Bool {
        offered(for: party).contains(pickerToken(for: rawMode))
    }

    /// What the radio bar says when a typed mode is refused — the same words as
    /// its "not valid" note for a band, inline and never a modal.
    static func refusal(of rawMode: String, contestName: String) -> String {
        "\(rawMode.uppercased()) not valid for \(contestName)"
    }

    /// The radio bar's mode notes, in order. First, a typed mode just refused,
    /// which lasts until the radio or the picker next moves. Then the standing
    /// note for the mode the next contact will be logged in, while the contest
    /// does not offer it. That is the band note's twin, and it lasts as long
    /// as the mode does. Both read "FT8 not valid for Idaho QSO Party", and
    /// when they say the same thing the bar says it once.
    ///
    /// The standing note is half of Tom's answer to the spec's Open question
    /// #4 (2026-12-02). The station's digital mode is logged as declared, so a
    /// barred mode makes a row with no points and no multipliers, which is
    /// what those sponsors' rules say. The bar says so before the contact is
    /// made, not after. It shows for any mode the contest does not run, such
    /// as a radio sitting in USB during a CW-only contest.
    static func notices(refused: String?, logged: String, party: PartyDefinition?) -> [String] {
        var notes = refused.map { [refusal(of: $0, contestName: party?.name ?? "this contest")] } ?? []
        if let party, !isOffered(logged, for: party) {
            let standing = refusal(of: logged, contestName: party.name)
            if !notes.contains(standing) { notes.append(standing) }
        }
        return notes
    }

    /// What a typed mode command comes to.
    enum TypedMode: Equatable {
        /// Accepted: the mode a contact would now be logged in.
        case accepted(logged: String)
        /// Refused — the contest does not offer it — and nothing changes.
        case refused(logged: String)
    }

    /// The typed-mode path's whole decision: `DIGI` resolved to the digital mode
    /// in force, then held to what the contest's pickers would offer.
    static func typedMode(_ typed: String, digitalInForce: String, party: PartyDefinition?) -> TypedMode {
        let logged = loggedMode(forTyped: typed, digitalInForce: digitalInForce)
        return isOffered(logged, for: party) ? .accepted(logged: logged) : .refused(logged: logged)
    }
}
