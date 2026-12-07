import Foundation

extension ContestEntryForm {
    /// The form of a log whose contest is its own exchange spec, or nil: for
    /// a party (`contest` is nil — `EntryFlow.standaloneContest` already says
    /// so), and for POTA and a special event, whose exchange is a signal
    /// report and whose table, edit sheet and sidebar stay as they were. The
    /// one question every reader outside the entry row asks before it draws
    /// anything contest-shaped.
    static func ownExchange(contest: ContestDefinition?, sideID: String) -> ContestEntryForm? {
        guard let contest else { return nil }
        let form = ContestEntryForm(contest: contest, sideID: sideID)
        return form.hasExchange ? form : nil
    }
}

/// Editing one logged row of a contest that is its own exchange spec: which
/// fields the sheet offers, what it shows beside each, and what Save writes.
///
/// Pure, like the form it reads — the sheet draws this and decides nothing.
/// The received fields are the entry row's own (`ContestEntryForm.all`),
/// validated by the same `read`, so a value the row would refuse cannot be
/// edited in afterwards. What the entrant sent is fixed in Contest Setup and
/// stamped per row; only the two per-contact elements — the report and the
/// QSO number — are correctable here, as they are for a party.
struct ContestRowEdit: Sendable {

    /// The id the call field's message is filed under. No exchange element
    /// can take it: element ids are the contest's own, and a `callEcho` has
    /// no field.
    static let callFieldID = "\u{1F}call"

    /// A sent element the sheet offers.
    struct SentField: Equatable, Identifiable, Sendable {
        let id: String
        let kind: ExchangeElement.Kind
        let label: String
    }

    let form: ContestEntryForm
    /// The report and the number, where this side sends them, in send order.
    let sentFields: [SentField]

    init(form: ContestEntryForm) {
        self.form = form
        sentFields = form.contest.sentElements(for: form.side)
            .filter { $0.kind == .rst || $0.kind == .serial }
            .map { SentField(id: $0.id, kind: $0.kind, label: $0.label) }
    }

    // MARK: What the pickers offer

    /// The contest's bands, plus the row's own when it is not among them —
    /// the rule `Band.pickerList` gives every picker.
    func bandOptions(current: Band) -> [Band] {
        Band.pickerList(offered: form.contest.bands, current: current)
    }

    /// The modes the contest runs: its classes, less what its sponsor bars,
    /// kept to its allow-list where it has one — plus the row's own raw mode,
    /// so an untouched save never rewrites it.
    func modeOptions(current: String) -> [String] {
        ModeCatalog.editList(offered: ContestOffer.modes(form.contest), current: current)
    }

    // MARK: Seeding

    /// The row's received exchange as the fields show it, keyed by element id.
    func receivedValues(of row: QSO) -> [String: String] {
        Dictionary(uniqueKeysWithValues: form.all.map { ($0.id, row.rcvd[$0.id] ?? "") })
    }

    /// The row's sent report and number.
    func sentValues(of row: QSO) -> [String: String] {
        Dictionary(uniqueKeysWithValues: sentFields.map { ($0.id, row.sent[$0.id] ?? "") })
    }

    // MARK: Checking

    /// What the sheet says about the fields as typed. An `Error` so a
    /// refused save can hand it back (`apply`).
    struct Check: Error, Equatable, Sendable {
        let reading: ContestEntryForm.Reading
        /// Field id → why it cannot be saved. Blocks Save.
        let failures: [String: String]
        /// Field id → a caution that does not block: a required element left
        /// empty costs the contact its credit, and the row may still be
        /// saved — it happened.
        let cautions: [String: String]
        /// Under the call: the station is on a side this entrant earns
        /// nothing from. Never blocks.
        let callCaution: String?

        var canSave: Bool { failures.isEmpty }

        /// The message to draw at a field, and whether it blocks.
        func message(for fieldID: String) -> (text: String, blocks: Bool)? {
            if let failure = failures[fieldID] { return (failure, true) }
            if let caution = cautions[fieldID] { return (caution, false) }
            if fieldID == ContestRowEdit.callFieldID, let callCaution { return (callCaution, false) }
            return nil
        }
    }

    static let missingCaution = "Empty — without it this contact earns no credit and is left out of the Cabrillo file."

    func check(call: String, received: [String: String], sent: [String: String], bundle: Bundle = .main) -> Check {
        let reading = form.read(call: call, values: received, bundle: bundle)
        var failures: [String: String] = [:]
        for failure in reading.failures where failures[failure.fieldID] == nil {
            failures[failure.fieldID] = failure.message
        }
        if call.trimmingCharacters(in: .whitespaces).isEmpty {
            failures[Self.callFieldID] = "Enter a callsign."
        }
        for field in sentFields {
            let raw = (sent[field.id] ?? "").trimmingCharacters(in: .whitespaces)
            // Empty is allowed: the report falls back to the mode's default
            // and a contact may have gone out without a number.
            guard !raw.isEmpty, let element = form.contest.exchange.first(where: { $0.id == field.id }) else { continue }
            if case .failure(let failure) = ExchangeValidator.validate(raw, element: element, contest: form.contest,
                                                                      side: form.side, bundle: bundle) {
                failures[field.id] = failure.errorDescription ?? "Not a valid \(field.label.lowercased())."
            }
        }
        var cautions: [String: String] = [:]
        for id in reading.missing where failures[id] == nil { cautions[id] = Self.missingCaution }

        var callCaution: String?
        if !reading.creditable, let worked = reading.workedSide {
            let theirs = form.contest.side(id: worked)?.label ?? worked
            let mine = form.contest.side(id: form.side)?.label ?? form.side
            callCaution = "\(theirs) stations earn a \(mine) entry no credit — the contact is kept and scores nothing."
        }
        return Check(reading: reading, failures: failures, cautions: cautions, callCaution: callCaution)
    }

    // MARK: Saving

    /// The row as Save writes it, or the check that refused it. Only the
    /// keys the sheet has a field for are written: every other key of `sent`
    /// and `rcvd` — the entrant's Setup elements, a WSJT-X grid, a typed
    /// state — is carried through untouched.
    func apply(to row: QSO, call: String, band: Band, rawMode: String,
               received: [String: String], sent: [String: String], bundle: Bundle = .main) -> Result<QSO, Check> {
        let check = check(call: call, received: received, sent: sent, bundle: bundle)
        guard check.canSave else { return .failure(check) }

        var updated = row
        updated.call = call.trimmingCharacters(in: .whitespaces).uppercased()
        updated.band = band
        updated.rawMode = rawMode
        updated.modeClass = ModeClass.classify(rawMode: rawMode)

        var rcvd = row.rcvd
        for field in form.all { rcvd[field.id] = nil }
        // The reading's values, normalised by kind, with the mode's default
        // report where the field was emptied — what logging the row would
        // have stored.
        rcvd.merge(form.received(check.reading, defaultRST: updated.modeClass.defaultRST)) { _, new in new }
        updated.rcvd = rcvd

        var out = row.sent
        for field in sentFields {
            let raw = (sent[field.id] ?? "").trimmingCharacters(in: .whitespaces)
            guard let element = form.contest.exchange.first(where: { $0.id == field.id }) else { continue }
            if raw.isEmpty {
                out[field.id] = field.kind == .rst ? updated.modeClass.defaultRST : nil
            } else if case .success(let accepted) = ExchangeValidator.validate(
                raw, element: element, contest: form.contest, side: form.side, bundle: bundle), let value = accepted.first {
                out[field.id] = value
            }
        }
        updated.sent = out
        return .success(updated)
    }
}
