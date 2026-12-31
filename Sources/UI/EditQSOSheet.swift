import SwiftUI

/// Edit a single logged row with the same validation as the entry bar.
struct EditQSOSheet: View {
    let original: QSO
    let party: PartyDefinition?
    /// Where the log says this station is operating from — the edit sheet
    /// validates against exactly what the entry bar accepts.
    let role: ExchangeParser.Role
    /// The log's contest where it is its own exchange spec (ARRL DX,
    /// Sweepstakes, Field Day): the sheet then offers one field per received
    /// element, checked as the entry row checks it, in place of the party's
    /// flag-driven rows. `nil` for a party, POTA and a special event, whose
    /// sheet is exactly as it was.
    var contestEdit: ContestRowEdit? = nil
    /// The log names its operators, so a wrong one can be put right here.
    var showsOperator = false
    let onSave: (QSO) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var call = ""
    @State private var rstSent = ""
    @State private var rstRcvd = ""
    @State private var serialSent = ""
    @State private var serialRcvd = ""
    @State private var nameSent = ""
    @State private var nameRcvd = ""
    @State private var memberSent = ""
    @State private var memberRcvd = ""
    @State private var theirLoc = ""
    @State private var myLoc = ""
    @State private var band: Band = .m20
    @State private var rawMode = "CW"
    @State private var myParks = ""
    @State private var theirParks = ""
    @State private var theirState = ""
    @State private var notesText = ""
    @State private var operatorText = ""
    @State private var validationMessage: String?
    /// The contest path's fields, as typed, keyed by element id.
    @State private var rcvdValues: [String: String] = [:]
    @State private var sentValues: [String: String] = [:]

    /// What the contest's own rules say about the fields as they stand —
    /// drawn at each field, never in an alert.
    private var contestCheck: ContestRowEdit.Check? {
        contestEdit?.check(call: call, received: rcvdValues, sent: sentValues)
    }

    /// The POTA row's advisory fields: every log with no party but a contest
    /// that is its own exchange spec, which shows each only where its entry
    /// row has it.
    private var showsStateField: Bool {
        party == nil && (contestEdit?.form.contest.rowShowsState ?? true)
    }

    private var showsNotesField: Bool {
        party == nil && (contestEdit?.form.contest.rowShowsNotes ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Contact")
                .font(.title3.weight(.semibold))

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Call")
                    uppercasingTextField("", text: $call)
                        .font(.body.monospaced())
                        .frame(width: 140)
                }
                fieldMessage(contestCheck?.message(for: ContestRowEdit.callFieldID))
                GridRow {
                    Text("Band / Mode")
                    HStack {
                        Picker("", selection: $band) {
                            ForEach(bandOptions) { band in
                                Text(band.rawValue).tag(band)
                            }
                        }
                        .frame(width: 90)
                        Picker("", selection: $rawMode) {
                            ForEach(modeOptions, id: \.self) { Text($0).tag($0) }
                        }
                        .frame(width: 90)
                    }
                }
                if let contestEdit {
                    contestRows(contestEdit)
                }
                if contestEdit == nil, party?.exchangeIncludesRST ?? true {
                    GridRow {
                        Text("RST sent / rcvd")
                        HStack {
                            TextField("", text: $rstSent).frame(width: 60)
                            TextField("", text: $rstRcvd).frame(width: 60)
                        }
                    }
                }
                // A mistyped QSO number is the one thing an operator must be
                // able to correct after the fact, since the log checker cross-
                // references it against the other station's log.
                if party?.exchangeIncludesSerial ?? false {
                    GridRow {
                        Text("QSO nr sent / rcvd")
                        HStack {
                            TextField("", text: $serialSent).frame(width: 60)
                            TextField("", text: $serialRcvd).frame(width: 60)
                        }
                    }
                }
                // A miscopied name costs the contact at log checking exactly
                // as a serial does, so it is editable the same way.
                if party?.exchangeIncludesName ?? false {
                    GridRow {
                        Text("Name sent / rcvd")
                        HStack {
                            uppercasingTextField("", text: $nameSent).frame(width: 90)
                            uppercasingTextField("", text: $nameRcvd).frame(width: 90)
                        }
                    }
                }
                // The member element decides the QSO's points (Skeeter 3 /
                // QRP 2 / QRO 1), so a miscopied one moves the score — it
                // must be correctable after the fact.
                if let member = party?.memberExchange {
                    GridRow {
                        Text("\(member.shortTerm) sent / rcvd")
                        HStack {
                            uppercasingTextField("", text: $memberSent).frame(width: 90)
                            uppercasingTextField("", text: $memberRcvd).frame(width: 90)
                        }
                    }
                }
                // Not where the exchange has no location (MST): there is
                // nothing to correct, and nothing for the parser to accept.
                if contestEdit == nil, party?.exchangeIncludesLocation ?? true {
                    GridRow {
                        Text("My exchange")
                        uppercasingTextField("", text: $myLoc)
                            .font(.body.monospaced())
                            .frame(width: 100)
                    }
                    GridRow {
                        Text("Their exchange")
                        uppercasingTextField("", text: $theirLoc)
                            .font(.body.monospaced())
                            .frame(width: 100)
                    }
                }
                // Always shown, unlike the exchange elements above: tagging a
                // park after the fact is legitimate even for a log that was
                // never an activation — a hunter's own record of where the
                // other station was.
                GridRow {
                    Text("My park(s)")
                    uppercasingTextField("", text: $myParks)
                        .font(.body.monospaced())
                        .frame(width: 160)
                }
                GridRow {
                    Text("Their park(s)")
                    uppercasingTextField("", text: $theirParks)
                        .font(.body.monospaced())
                        .frame(width: 160)
                }
                // The POTA row's advisory fields (operator report 1,
                // 2026-08-25). A party row's state comes from its exchange
                // location, so these show only where the entry bar has them.
                if showsStateField {
                    GridRow {
                        Text("State")
                        uppercasingTextField("", text: $theirState)
                            .font(.body.monospaced())
                            .frame(width: 60)
                    }
                }
                if showsOperator {
                    GridRow {
                        Text("Operator")
                        uppercasingTextField("", text: $operatorText)
                            .font(.body.monospaced())
                            .frame(width: 100)
                    }
                }
                if showsNotesField {
                    GridRow {
                        Text("Notes")
                        TextField("", text: $notesText)
                            .frame(width: 220)
                    }
                }
            }

            if let message = validationMessage {
                Label(message, systemImage: "xmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            call = original.call
            rstSent = original.rstSent
            rstRcvd = original.rstRcvd
            serialSent = original.serialSent.map(String.init) ?? ""
            serialRcvd = original.serialRcvd.map(String.init) ?? ""
            nameSent = original.nameSent ?? ""
            nameRcvd = original.nameRcvd ?? ""
            memberSent = original.memberSent ?? ""
            memberRcvd = original.memberRcvd ?? ""
            theirLoc = original.theirLoc
            myLoc = original.myLoc
            band = original.band
            rawMode = original.rawMode
            myParks = (original.myPotaRefs ?? []).joined(separator: ",")
            theirParks = (original.theirPotaRefs ?? []).joined(separator: ",")
            theirState = original.theirState ?? ""
            notesText = original.notes ?? ""
            operatorText = original.operatorCall ?? ""
            if let contestEdit {
                rcvdValues = contestEdit.receivedValues(of: original)
                sentValues = contestEdit.sentValues(of: original)
            }
        }
    }

    // MARK: A contest that is its own exchange spec

    /// The report and the number this side sends, then one row per received
    /// element in the order the exchange goes out — each with what the
    /// contest's rules say about it directly beneath.
    @ViewBuilder
    private func contestRows(_ edit: ContestRowEdit) -> some View {
        let check = contestCheck
        ForEach(edit.sentFields) { field in
            GridRow {
                Text("\(field.label) sent")
                uppercasingTextField("", text: value(in: $sentValues, field.id))
                    .font(.body.monospaced())
                    .frame(width: 70)
            }
            fieldMessage(check?.message(for: field.id))
        }
        ForEach(edit.form.all) { field in
            GridRow {
                Text("\(field.label) rcvd")
                uppercasingTextField("", text: value(in: $rcvdValues, field.id))
                    .font(.body.monospaced())
                    .frame(width: CGFloat(max(field.columns, 4)) * 11 + 26)
            }
            fieldMessage(check?.message(for: field.id))
        }
    }

    private func value(in values: Binding<[String: String]>, _ id: String) -> Binding<String> {
        Binding(
            get: { values.wrappedValue[id] ?? "" },
            set: { values.wrappedValue[id] = $0 }
        )
    }

    /// A field's message on the row under it: red where it blocks Save, quiet
    /// where it is only a caution.
    @ViewBuilder
    private func fieldMessage(_ message: (text: String, blocks: Bool)?) -> some View {
        if let message {
            GridRow {
                Text("")
                Label(message.text, systemImage: message.blocks ? "xmark.circle.fill" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(message.blocks ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The contest's offered modes plus this row's own raw mode when that is
    /// not among them — keyed on `original`, so the row's real mode stays in
    /// the list whatever the operator picks.
    private var modeOptions: [String] {
        if let contestEdit { return contestEdit.modeOptions(current: original.rawMode) }
        return ModeCatalog.editList(offered: ModeCatalog.offered(for: party), current: original.rawMode)
    }

    /// The same for the band: a row logged on a band the party's file does not
    /// list — 70 cm typed with no radio in a party whose file stops at 2 m —
    /// still shows its band, and an untouched save keeps it.
    private var bandOptions: [Band] {
        if let contestEdit { return contestEdit.bandOptions(current: original.band) }
        return Band.pickerList(offered: party?.validBands ?? Band.allCases, current: original.band)
    }

    private func save() {
        let theirTrimmed = theirLoc.trimmingCharacters(in: .whitespaces).uppercased()
        if let party, party.exchangeIncludesLocation {
            // A row holds exactly one location per side.
            let parsed = ExchangeParser.parse(theirTrimmed, party: party, role: role, rawMode: rawMode)
            switch parsed {
            case .failure(let error):
                validationMessage = error.localizedDescription
                return
            case .success(let exchange) where exchange.locations.count != 1:
                validationMessage = "One location per row — use separate rows for county lines."
                return
            case .success:
                break
            }
        }
        // Both park lists before anything is written, so a rejected one
        // leaves the row untouched rather than half-changed.
        let parsedMine: [String]
        switch PotaRef.parseList(myParks) {
        case .failure(let failure):
            validationMessage = failure.message
            return
        case .success(let refs):
            parsedMine = refs
        }
        let parsedTheirs: [String]
        switch PotaRef.parseList(theirParks) {
        case .failure(let failure):
            validationMessage = failure.message
            return
        case .success(let refs):
            parsedTheirs = refs
        }
        var operatorCall = original.operatorCall
        if showsOperator {
            operatorCall = OperatorSignOn.call(from: operatorText)
            if operatorCall == nil, !operatorText.trimmingCharacters(in: .whitespaces).isEmpty {
                validationMessage = "The operator does not look like a callsign."
                return
            }
        }
        if let contestEdit {
            // The contest's own fields: refused values are already named at
            // their fields, so a refusal here writes nothing and says nothing
            // more.
            guard case .success(var updated) = contestEdit.apply(
                to: original, call: call, band: band, rawMode: rawMode,
                received: rcvdValues, sent: sentValues
            ) else { return }
            updated.myPotaRefs = parsedMine.isEmpty ? nil : parsedMine
            updated.theirPotaRefs = parsedTheirs.isEmpty ? nil : parsedTheirs
            if showsStateField {
                let state = theirState.trimmingCharacters(in: .whitespaces).uppercased()
                updated.theirState = state.isEmpty ? nil : state
            }
            if showsNotesField {
                let note = notesText.trimmingCharacters(in: .whitespaces)
                updated.notes = note.isEmpty ? nil : note
            }
            updated.operatorCall = operatorCall
            onSave(updated)
            dismiss()
            return
        }
        var updated = original
        updated.call = call.trimmingCharacters(in: .whitespaces).uppercased()
        updated.rstSent = rstSent.trimmingCharacters(in: .whitespaces)
        updated.rstRcvd = rstRcvd.trimmingCharacters(in: .whitespaces)
        updated.serialSent = Int(serialSent.trimmingCharacters(in: .whitespaces))
        updated.serialRcvd = Int(serialRcvd.trimmingCharacters(in: .whitespaces))
        let sentName = nameSent.trimmingCharacters(in: .whitespaces).uppercased()
        let rcvdName = nameRcvd.trimmingCharacters(in: .whitespaces).uppercased()
        updated.nameSent = sentName.isEmpty ? nil : sentName
        updated.nameRcvd = rcvdName.isEmpty ? nil : rcvdName
        let sentMember = memberSent.trimmingCharacters(in: .whitespaces).uppercased()
        let rcvdMember = memberRcvd.trimmingCharacters(in: .whitespaces).uppercased()
        updated.memberSent = sentMember.isEmpty ? nil : sentMember
        updated.memberRcvd = rcvdMember.isEmpty ? nil : rcvdMember
        updated.theirLoc = theirTrimmed
        updated.myLoc = myLoc.trimmingCharacters(in: .whitespaces).uppercased()
        updated.band = band
        updated.rawMode = rawMode
        updated.modeClass = ModeClass.classify(rawMode: rawMode)
        updated.myPotaRefs = parsedMine.isEmpty ? nil : parsedMine
        updated.theirPotaRefs = parsedTheirs.isEmpty ? nil : parsedTheirs
        if party == nil {
            let state = theirState.trimmingCharacters(in: .whitespaces).uppercased()
            updated.theirState = state.isEmpty ? nil : state
            let note = notesText.trimmingCharacters(in: .whitespaces)
            updated.notes = note.isEmpty ? nil : note
        }
        updated.operatorCall = operatorCall
        onSave(updated)
        dismiss()
    }
}
