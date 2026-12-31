import SwiftUI

/// N1MM-style entry row: call, RSTs, exchange with live validation and
/// dupe / new-mult badges. Enter logs from any field. The empty call field
/// shows the spot under the VFO as a ghost call (N1MM's call frame); Space,
/// or Return under ESM, takes it.
struct EntryBar: View {
    @Bindable var entry: EntryState
    /// Still consulted for the row's `EntryState` questions (a missing name,
    /// an unreadable member element); the row's *shape* comes from `layout`.
    let party: PartyDefinition?
    /// The row's shape — which fields exist and where Space routes. Built by
    /// the window from the party/contest (`EntryLayout`); the bar itself
    /// decides nothing about contests.
    let layout: EntryLayout
    /// A quiet caption under the park field — the parsed reference(s) and the
    /// park's name when the offline directory knows it. Nil hides the line.
    var parkCaption: String? = nil
    /// The callbook's line for the call in the field — advisory garnish,
    /// nil-hidden. It never fills any field (spec 2026-08-25 decision 4's
    /// hard rule: the exchange is what was sent on the air).
    var callbookCaption: String? = nil
    /// The colour of the ghost call — the band map's colour for the spot under
    /// the VFO — and what Space does when the empty call field shows one.
    /// Defaulted so a bar built without a band map (the caret tests) is the
    /// bar it always was.
    var callFrameColor: Color = .secondary
    var onTakeCallFrame: () -> Void = {}
    /// The entry form of a contest that is its own exchange spec, and what
    /// the flow last read the row as — which fields cannot be read, which
    /// the station in the call field does not send. Both nil for every
    /// party and for POTA; the bar asks them and decides nothing itself.
    var form: ContestEntryForm? = nil
    var reading: ContestEntryForm.Reading? = nil
    /// Why this contact earns nothing, in the contest's own side labels.
    var creditNotice: String? = nil
    /// What Contest Setup still needs before this row can log.
    var setupNotice: String? = nil
    /// The operator's own key — Tab, ⇧Tab, or Space advancing — is taking
    /// the focus out of this field. Focus the app moves never calls it.
    var onLeaveField: (Field) -> Void = { _ in }
    let onLog: () -> Void

    enum Field: Hashable {
        case call, rstSent, rstRcvd, serialSent, serialRcvd, nameRcvd, exchange, memberRcvd
        case theirPark, theirState, notes
        /// One received element of a contest that is its own exchange spec,
        /// by element id (`ContestEntryForm.Field.id`) — the received number
        /// included.
        case element(String)
        // Space routing lives in `EntryLayout.swift` (`next(layout:)`): the
        // same rules this enum carried, driven by the row's layout — which
        // is how a POTA row's park joins the cycle while every party's
        // routing stays byte-for-byte (`EntryLayoutTests`).
    }

    @FocusState.Binding var focus: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // One line wherever it fits — the fields are fixed width, so the
            // row's ideal is its minimum — and a flow of the same fields
            // below that, so a narrow window folds the member and P2P fields
            // onto a second line rather than clipping the Log button.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    fields
                    statusBadge
                    Spacer()
                    logButton
                }
                FlowLayout(horizontalSpacing: 10, verticalSpacing: 6) {
                    fields
                    statusBadge
                    logButton
                }
            }
            if let warning = entry.dupeWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            // What Contest Setup still owes this row — standing, not
            // dismissable: it clears itself the moment Setup is complete.
            if let setupNotice {
                Label(setupNotice, systemImage: "gearshape.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // A contact that will score nothing says so before it is logged.
            if let creditNotice {
                Label(creditNotice, systemImage: "nosign")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .invalid(let message) = entry.exchangeStatus {
                Label(message, systemImage: "xmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if entry.exchangeIsUnconfirmed {
                Label("Exchange came from a spot — confirm it on the air before logging",
                      systemImage: "dot.radiowaves.left.and.right")
                    .font(.callout)
                    .foregroundStyle(.orange)
            } else if (entry.exchangeIsAutoFilled && entry.exchangeOrigin == .callHistory)
                        || entry.hasCallHistoryElement {
                // Quieter than the spot warning on purpose: the file is a
                // curated roster, not a stranger's live claim — but it is
                // still last season's data, and what is heard always wins.
                Label("From the call history file — log what you copy",
                      systemImage: "text.book.closed")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Its own line rather than another branch of the chain above:
            // a garbled park and a garbled exchange are separate mistakes,
            // and the operator should see whichever ones they have made.
            if entry.invalidTheirPark() {
                Label("P2P park doesn't parse — they look like US-3315; "
                      + "comma-separate an n-fer",
                      systemImage: "xmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            // The park named back, when the offline directory knows it —
            // confirmation the reference points where the operator thinks.
            if let parkCaption {
                Label(parkCaption, systemImage: "leaf")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Who the callbook says this is — name, state, grid, how far.
            // Advisory only; nothing here is ever written into a field.
            if let callbookCaption {
                Label(callbookCaption, systemImage: "person.text.rectangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: focus) { _, landed in
            guard landed == .rstSent || landed == .rstRcvd else { return }
            selectStrengthDigit()
        }
    }

    /// Landing in a signal report selects the S digit alone, so 599 → 579 is
    /// one keystroke rather than retyping the group — the behaviour the N1MM
    /// manual describes for Tab.
    ///
    /// SwiftUI's TextField exposes no selection, so this reaches the window's
    /// field editor, which becomes first responder a runloop turn after the
    /// focus change lands.
    private func selectStrengthDigit() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
                // R S T — the strength digit is the middle one, and the second
                // character in both the CW (599) and phone (59) forms.
                guard editor.string.count >= 2 else { return }
                editor.setSelectedRange(NSRange(location: 1, length: 1))
            }
        }
    }

    private var canLog: Bool {
        guard !entry.callNormalized.isEmpty else { return false }
        // A row with an exchange field logs only a parsed exchange; a row
        // without one (POTA) has nothing to parse — call and parks decide.
        // A party with no location (MST) is still a party: its row is valid
        // once its number and name are copied (`revalidateWithoutLocation`).
        // A contest that is its own exchange spec is valid once everything
        // the worked station sends is copied and readable.
        if layout.showsLocation || party != nil || layout.contestRow != nil {
            guard case .valid = entry.exchangeStatus else { return false }
        }
        return !entry.missingName(party: party)
            && !entry.invalidMember(party: party)
            && !entry.invalidTheirPark()
    }

    /// The entry fields in Tab order, as many as the party needs.
    @ViewBuilder
    private var fields: some View {
        field("Call", text: $entry.callTyped, width: 140, focusTag: .call,
              ghost: entry.call.isEmpty
                  ? entry.callFrame.map { (text: $0.call, color: callFrameColor, heard: $0.source == .heard) }
                  : nil)
        if layout.showsRST {
            field("RST S", text: $entry.rstSent, width: 60, focusTag: .rstSent)
            field("RST R", text: $entry.rstRcvd, width: 60, focusTag: .rstRcvd,
                  offered: entry.rstRcvdIsHeard)
        }
        if layout.showsSerial {
            field("Ser S", text: $entry.serialSent, width: 60, focusTag: .serialSent)
            field("Ser R", text: $entry.serialRcvd, width: 60, focusTag: .serialRcvd)
        }
        if let row = layout.contestRow {
            contestFields(row)
        }
        if layout.showsName {
            field("Name", text: $entry.nameTyped, width: 100,
                  focusTag: .nameRcvd, provisional: entry.nameIsAutoFilled)
        }
        if layout.showsLocation {
            field(
                layout.locationLabel,
                text: $entry.exchangeTyped,
                width: 170,
                focusTag: .exchange,
                provisional: entry.exchangeIsAutoFilled
            )
            // Provisional text from our own log is something the operator
            // copied once already. A county from a spot is a stranger's
            // claim about a station never worked, so it gets the louder
            // treatment — what was heard must never look like what was
            // merely asserted.
            .overlay {
                if entry.exchangeIsUnconfirmed {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .foregroundStyle(.orange)
                        .padding(.top, 16)
                        .allowsHitTesting(false)
                }
            }
            .help(entry.exchangeIsUnconfirmed
                  ? "From a spot, not copied — confirm it before logging"
                  : "")
        }
        if let member = layout.member {
            // After the location, the way it is sent ("559 NJ NR 13").
            // A number or a power with its unit — "13" or "5W".
            field(member.shortTerm, text: $entry.memberTyped, width: 80,
                  focusTag: .memberRcvd, provisional: entry.memberIsAutoFilled)
                // The field is narrow and its label cannot say all
                // three cases, of which the blank one is the least
                // guessable.
                .help("\(member.term), or their power (5W, 100W). "
                      + "Leave empty if they sent neither — that scores as QRO.")
        }
        // State before the park (operator report, 2026-08-26): the state is
        // every contact's copy, the park only a P2P's — the common field
        // sits closer to the reports, and Tab and Space walk this order.
        if layout.showsTheirState {
            field("State", text: $entry.stateTyped, width: 54,
                  focusTag: .theirState, provisional: entry.stateIsAutoFilled)
                .help("Their state as you copied it (\"59 Missouri\") — "
                      + "advisory, exported as ADIF STATE, counted in the "
                      + "activation panel. Grey text is the app's offer — "
                      + "the park's side, an earlier contact's, or the "
                      + "callbook's; typing takes it over.")
        }
        if layout.showsTheirPark {
            field("P2P park(s)", text: $entry.theirParkTyped,
                  width: 110, focusTag: .theirPark)
                .help("The other station's POTA reference(s) when they are "
                      + "in a park too — US-3315 (a bare number expands: "
                      + "3315 → US-3315), comma-separated for an n-fer. "
                      + "Leave empty otherwise.")
        }
        if layout.showsNotes {
            field("Notes", text: $entry.notesTyped, width: 140,
                  focusTag: .notes, uppercases: false)
                .help("Your note on this contact — ADIF COMMENT. "
                      + "Tab reaches it; Space stays out of prose.")
        }
    }

    /// The fields of a contest that is its own exchange spec: the number
    /// each way, then every other received element in send order.
    @ViewBuilder
    private func contestFields(_ row: EntryLayout.ContestRow) -> some View {
        if let label = row.serialSentLabel {
            field(label, text: $entry.serialSent, width: 60, focusTag: .serialSent)
        }
        if let serial = row.serial {
            contestField(serial, label: row.serialRcvdLabel, text: $entry.serialRcvd)
        }
        ForEach(row.fields.filter { form?.shows($0, call: entry.callNormalized) ?? true }) { element in
            contestField(element, label: element.label, text: Binding(
                get: { entry.elementValue(element.id) },
                set: { entry.setElementValue($0, for: element.id) }
            ))
        }
    }

    /// One element field. Text the app offered — what the station sent
    /// before, or what the call history file says it sends — is grey until
    /// the operator types in the field. Text the form cannot read is ringed
    /// in red at the field itself, with the validator's words as its tooltip; a field the
    /// station in the call field does not send is dimmed — still there, and
    /// still reached by Tab, because the side is a guess from a callsign.
    private func contestField(
        _ element: ContestEntryForm.Field, label: String, text: Binding<String>
    ) -> some View {
        let failure = reading?.failure(for: element.id)
        let asked = form?.applies(element, workedSide: reading?.workedSide) ?? true
        let heard = element.id == form?.serial?.id ? entry.serialRcvdIsHeard : entry.elementIsHeard(element.id)
        return field(label, text: text, width: EntryLayout.fieldWidth(columns: element.columns),
                     focusTag: .element(element.id),
                     provisional: entry.elementIsAutoFilled(element.id) && !heard,
                     offered: heard)
            .overlay {
                if failure != nil {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(.red, lineWidth: 1.5)
                        .padding(.top, 16)
                        .allowsHitTesting(false)
                }
            }
            .opacity(asked ? 1 : 0.45)
            .help(failure ?? (asked ? "" : "The station in the call field does not send this — Tab still reaches it"))
            .accessibilityHint(failure ?? "")
    }

    /// Where Space goes from `tag`. A party's row routes by its layout; a
    /// contest's by its form, for the side the call in the field is on —
    /// read now rather than from the last revalidation, so the route can
    /// never trail the call by a keystroke.
    private func spaceTarget(from tag: Field) -> Field {
        guard let form else { return tag.next(layout: layout) }
        let worked = form.read(call: entry.callNormalized, values: entry.values(for: form)).workedSide
        return tag.next(form: form, workedSide: worked, layout: layout)
    }

    private var logButton: some View {
        Button("Log", action: onLog)
            .keyboardShortcut(.defaultAction)
            .disabled(!canLog)
            .shortcutHint("⏎")
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch entry.exchangeStatus {
        case .idle:
            EmptyView()
        case .valid(let locations):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                if locations.count > 1 {
                    Text("COUNTY LINE ×\(locations.count)")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.2), in: Capsule())
                }
                if entry.isNewMult {
                    Text("NEW MULT")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.green.opacity(0.25), in: Capsule())
                }
            }
        case .invalid:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }

    /// `provisional` greys the text: the app put it there from what it knows
    /// about the station, and the first keystroke makes it the operator's.
    ///
    /// Every field in the row is built to hold upper case, including the two
    /// that never need it: a report and a QSO number are digits, which fold to
    /// themselves, so the reports cost nothing and the row stays one shape.
    private func field(
        _ label: String,
        text: Binding<String>,
        width: CGFloat,
        focusTag: Field,
        provisional: Bool = false,
        offered: Bool = false,
        ghost: (text: String, color: Color, heard: Bool)? = nil,
        uppercases: Bool = true
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            // Notes keep the operator's own case — "2-fer w/ Bob" is prose,
            // not a token; every other field folds to caps as always.
            Group {
                if uppercases {
                    uppercasingTextField("", text: text)
                } else {
                    TextField("", text: text)
                }
            }
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                // Grey: what the app knows of the station. Blue: what it
                // was heard sending in RTTY just now (design 2026-12-09,
                // "← offered, in blue"). The first keystroke makes either
                // the operator's.
                .foregroundStyle(offered ? AnyShapeStyle(.blue)
                                 : provisional ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .frame(width: width)
                // N1MM's call frame, drawn inside the field: the spot the VFO
                // is on, in the map's colour for it, while the field is empty.
                // Not interactive — Space or Return takes it.
                .overlay(alignment: .leading) {
                    if let ghost {
                        Text(ghost.text)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(ghost.color)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                            .accessibilityLabel(ghost.heard ? "Call heard in RTTY: \(ghost.text)"
                                                : "Spot under the VFO: \(ghost.text)")
                    }
                }
                .focused($focus, equals: focusTag)
                .onSubmit(onLog)
                .autocorrectionDisabled()
                // Space advances rather than typing one, in every field — from
                // the exchange it wraps back to the call, so the row cycles.
                // Mults are separated with "/" or "," instead.
                .onKeyPress(.space) {
                    // An empty call field showing a ghost: Space takes it —
                    // "if a call is in the callframe, space will load it into
                    // the call textbox" — and stays put. Otherwise it advances.
                    if focusTag == .call, entry.call.isEmpty, entry.callFrame != nil {
                        onTakeCallFrame()
                        return .handled
                    }
                    onLeaveField(focusTag)
                    focus = spaceTarget(from: focusTag)
                    return .handled
                }
                // Tab and ⇧Tab (a backtab character) move the focus natively;
                // the row only hears that they did, and lets them through.
                .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")], phases: .down) { _ in
                    onLeaveField(focusTag)
                    return .ignored
                }
        }
    }
}
