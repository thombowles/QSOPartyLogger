import SwiftUI

/// Contest setup: party, station profile, category pickers, and my location
/// (state or 1–4 counties for county-line operation).
struct SetupSheet: View {
    let document: LogDocument
    /// The download client, for the party section's call history row. `nil`
    /// in previews; the row simply hides.
    var callHistory: CallHistoryClient?
    /// The MASTER.SCP client, for the super check partial row. `nil` in
    /// previews; the row still renders, minus status and Refresh.
    var scp: SCPClient? = nil
    /// The park directory client, for the POTA section's picker. `nil` in
    /// previews; the picker still takes typed references.
    var parks: PotaParkClient? = nil
    /// One-shot location for the grid square and the nearest-parks sort.
    /// `nil` in previews; the Locate button simply hides. Named
    /// `locationProvider` because `save()` already has a `location` local of
    /// an entirely different type.
    var locationProvider: (any LocationProviding)? = nil
    @Environment(\.dismiss) private var dismiss
    /// The document window's undo manager, passed in by the presenter — never
    /// read from this sheet's own environment, which is not the window's and
    /// silently drops the dirty mark (see `MessagesEditor.undoManager`).
    let undoManager: UndoManager?
    /// How to close when presented as a dialog window (`CenteredDialog`)
    /// rather than a sheet — the environment's `dismiss` closes a sheet and
    /// nothing else. Nil in previews and wherever it is still a sheet.
    var close: (() -> Void)? = nil
    /// For a new log: take the setup from a teammate instead of filling this
    /// in (`TeamPane`), which also opens by itself once a multi-operator
    /// entry is set up. Nil leaves both out.
    var joinTeam: (() -> Void)? = nil

    @State private var settings = AppSettings.shared

    @State private var partyID = "ksqp"
    @State private var station = StationProfile()
    @State private var isInState = false
    @State private var stateToken = ""
    @State private var selectedCounties: [String] = []
    @State private var countySearch = ""
    @State private var exchangeName = ""
    @State private var exchangeMember = ""
    /// What the selected contest itself asks for, read off its
    /// `ContestDefinition`: the category values it admits, its entry class,
    /// objectives and declared bonuses — and, for a contest that is its own
    /// exchange spec, the side and what that side sends. This sheet only
    /// draws it (`ContestSetup`).
    @State private var setup = ContestSetup()
    @State private var selectedParks: [String] = []
    /// A special event log's own two settings — its name ("WAS-250") and
    /// whether its contacts also go to the operator's logbook.
    @State private var eventName = ""
    @State private var sendsToLogbook = false
    /// States worked W1AW in outside this log, as typed (`W1AWStates`).
    @State private var w1awStatesText = ""
    /// The station as it stood when the picker crossed into an event log
    /// this sitting — what crossing back restores (`EventStation.leaving`).
    @State private var stationBeforeEvent: StationProfile?
    @State private var locating = false
    @State private var locationNote: String?
    @State private var locatedFix: LocationFix?

    @FocusState private var focused: Field?

    private enum Field: Hashable {
        case callsign, stateToken, countySearch, exchangeName, exchangeMember
        /// One of a standalone contest's sent elements, by element id.
        case sent(String)
    }

    private var parties: [PartyDefinition] {
        PartyCatalog.allParties()
    }

    private var party: PartyDefinition? {
        parties.first { $0.id == partyID }
    }

    /// v2-only contests, POTA today — listed after the parties, never among
    /// them.
    private var standaloneContests: [ContestDefinition] {
        ContestCatalog.standalone()
    }

    private var standaloneContest: ContestDefinition? {
        standaloneContests.first { $0.id == partyID }
    }

    /// A log operated under an event's callsign — the contest's own trait,
    /// never its id. Such a log has two calls and no entry category.
    private var isEventLog: Bool {
        standaloneContest?.eventStation == true
    }

    /// The selected contest's rules as the engine reads them — a party's
    /// lowered, a standalone contest's own. Nil for an id with none installed.
    private var selectedContest: ContestDefinition? {
        party == nil ? standaloneContest : ContestCatalog.contest(id: partyID)
    }

    /// `setup` for the selected contest, as the log and the station being
    /// edited stand. Rebuilt when the picker moves: another contest's side
    /// and sent values are not this one's.
    private func rebuildSetup() {
        setup = ContestSetup(contest: selectedContest, standalone: party == nil,
                             log: document.log, station: station)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Contest Setup")
                .font(.title2.weight(.semibold))
                .padding()

            Form {
                Section("Contest") {
                    Picker("Contest", selection: $partyID) {
                        ForEach(PartyCatalog.pickerEntries()) { entry in
                            // NO VERIFICATION MARKER HERE. It used to carry
                            // "⚠︎" for every partially-verified party, which was
                            // 39 of 46 -- so the list read as a catalogue of
                            // broken things. Choosing a contest and knowing how
                            // the app handles it are different jobs, and the
                            // notice below re-renders with the selection, so it
                            // is already the before-you-commit surface.
                            //
                            // A party that is part of a combined entry is nested
                            // under it rather than listed on its own.
                            Text(entry.isMember
                                 ? "      ↳ \(entry.party.name)"
                                 : entry.party.name)
                                .tag(entry.party.id)
                        }
                        // v2-only contests trail the parties — POTA today.
                        if !standaloneContests.isEmpty {
                            Divider()
                            ForEach(standaloneContests) { contest in
                                Text(contest.name).tag(contest.id)
                            }
                        }
                    }
                    if let party, !party.combines.isEmpty {
                        Text("One log for all four. Use this only if you are outside "
                             + "all four regions — otherwise choose your own party below it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let windows = party?.schedule ?? standaloneContest?.schedule, !windows.isEmpty {
                        Text(scheduleText(windows))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let sessions = party?.weeklySessions ?? standaloneContest?.weeklySessions, !sessions.isEmpty {
                        Text(weeklyText(sessions))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let party {
                        verificationNotice(party)
                    } else if let standaloneContest {
                        verificationNotice(standaloneContest)
                    }
                    if let party {
                        callHistoryRow(id: party.id, source: party.callHistory)
                    } else if let standaloneContest {
                        callHistoryRow(id: standaloneContest.id,
                                       source: standaloneContest.sources.callHistory)
                    }
                    if standaloneContest?.parks != nil {
                        Text("Pick your park(s) below to activate; leave them "
                             + "empty to hunt. A contact counts only with one "
                             + "of the contest's parks at one end of it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if standaloneContest?.potaProgram == true {
                        Text("Always on — no schedule. Pick your park(s) below "
                             + "to activate; leave them empty to hunt. Dupes "
                             + "reset each UTC day and at each new park.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if isEventLog {
                        Text("No schedule and no score. The callsign is the "
                             + "event's; the operator is you. ⌘E writes the "
                             + "ADIF the event's coordinator needs.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        eventLogbookRows
                    }
                    superCheckRow
                }

                // Every field here folds to caps as it is typed — the binding,
                // not `.textCase(.uppercase)`, which restyles the drawn glyphs
                // and leaves the stored string in whatever case was typed. It
                // also styled the *label*, which is why this section used to
                // shout CALLSIGN and GRID SQUARE at an operator whose other
                // rows said Name and Email.
                //
                // Email is the exception: see `StationProfile.normalized()`.
                Section("Station") {
                    uppercasingTextField(isEventLog ? "Event callsign" : "Callsign",
                                         text: $station.callsign)
                        .font(.body.monospaced())
                        .focused($focused, equals: .callsign)
                    if isEventLog { eventIdentityRows }
                    uppercasingTextField("Name", text: $station.name)
                    TextField("Email", text: $station.email)
                    uppercasingTextField("Address", text: $station.address)
                    // One field per row, each with its own label, exactly like
                    // the five rows around them.
                    //
                    // These five used to share two rows. That packed three
                    // fields into a space sized for one, so `.frame(width: 70)`
                    // squeezed "State" into a two-line label beside a sliver of
                    // a field. Grouping them under a single `LabeledContent`
                    // fixed the squeeze and introduced a worse fault: a
                    // TextField's title renders *after* its field there, so the
                    // row read `[  ] City [ ] ST [  ] ZIP` and every label sat
                    // between two fields, belonging to neither.
                    //
                    // A `prompt:` would put the hint inside the box, but it
                    // disappears the moment the field is filled -- and "USA" in
                    // an unlabelled box is the same question all over again. A
                    // label that persists is the whole job here, and the Form's
                    // own label column is where one goes.
                    uppercasingTextField("City", text: $station.city)
                    uppercasingTextField("State / province", text: $station.stateProvince)
                    uppercasingTextField("ZIP", text: $station.postalCode)
                    uppercasingTextField("Country", text: $station.country)
                    // Free text, always — a Mac with no usable fix must still
                    // be able to say where it is. Locate only fills it in.
                    LabeledContent("Grid square") {
                        HStack(spacing: 6) {
                            uppercasingTextField("", text: $station.gridLocator)
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())
                                .frame(width: 100)
                            if locationProvider != nil {
                                Button {
                                    Task { await locate() }
                                } label: {
                                    if locating {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("Locate", systemImage: "location.fill")
                                    }
                                }
                                .disabled(locating)
                                .help("Fill the grid square from this Mac's location")
                            }
                        }
                    }
                    if let locationNote {
                        Text(locationNote)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if isEventLog { eventStationFactRows }
                    uppercasingTextField("Club (optional)", text: $station.club)
                }

                // An event log enters nothing, so it has no category to
                // declare — and its operator is asked for above, under the
                // event's callsign, not here as a multi-op list.
                if !isEventLog {
                    categorySection
                    scoreFactorSections
                }

                // Universal and party-agnostic: POTA rides any contest. The
                // selection is the *current* activation; each contact is
                // stamped as it is logged, so a mid-contest park change (or
                // a rove) affects later rows only.
                Section("POTA Activation") {
                    Text("Operating from a park? Pick it and every contact is stamped "
                         + "for the POTA upload. Leave empty otherwise.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    PotaParkPicker(selected: $selectedParks,
                                   origin: parkOrigin,
                                   originLabel: parkOriginLabel,
                                   client: parks)
                }

                // Only where a party defines an exchange location — a POTA
                // log's whereabouts is its park list, chosen above.
                if party != nil {
                    // "My Exchange" where the exchange has no location (MST):
                    // the name is then all there is to set.
                    Section(party?.exchangeIncludesLocation == false ? "My Exchange" : "My Location") {
                        if let party {
                        // The other half of "what I send", for the parties
                        // whose exchange carries a name (NAQP, MNQP). One
                        // name for the whole contest — the sponsors' own
                        // rule — so it is set here, not per contact.
                        if party.exchangeIncludesName {
                            LabeledContent("Exchange name") {
                                uppercasingTextField("", text: $exchangeName)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.body.monospaced())
                                    .focused($focused, equals: .exchangeName)
                                    .frame(width: 120)
                            }
                            Text("Sent in every exchange; the rules require one name for the whole contest.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // The other contest-long sent element: a member's
                        // number, or an output power for everyone else
                        // (Skeeter Hunt: "NR 13" versus "5W").
                        if let member = party.memberExchange {
                            LabeledContent(member.term.sentenceCased) {
                                uppercasingTextField("", text: $exchangeMember)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.body.monospaced())
                                    .focused($focused, equals: .exchangeMember)
                                    .frame(width: 120)
                            }
                            Text("Your \(member.term) — or your output power "
                                 + "(5W, 500MW) if you don't have one.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // A party with no home region has no inside to be on
                        // one side of, so it is never asked: NAQP's entrants
                        // all send the same shape, and the old segmented
                        // picker made a Texan choose "Outside the other NA
                        // countries" and a Mexican choose "Inside" — after
                        // which the header exported as a pseudo-state the
                        // operator was told to hand-fix. One question now.
                        if party.hasHomeRegion {
                            Picker("Operating from", selection: $isInState) {
                                Text("Outside \(party.inStateLabel)").tag(false)
                                Text("Inside \(party.inStateLabel)").tag(true)
                            }
                            .pickerStyle(.segmented)
                        }

                        if isInState && party.hasHomeRegion {
                            countyPicker(party)
                        } else if party.exchangeIncludesLocation {
                            // LabeledContent, not the TextField's own title. In
                            // a grouped Form the title is pulled out into the
                            // leading label column, so a .frame(width:) on the
                            // field sizes the label *and* the field together --
                            // which is what collapsed this row: "State /
                            // Province / DX" wrapped to three lines and left a
                            // borderless sliver with nothing on screen to aim
                            // at. Splitting them means the width applies to the
                            // control alone, and the label keeps its own case.
                            // The field folds through the binding, so the token
                            // this log *stores* is upper case and not merely
                            // drawn that way.
                            LabeledContent(party.hasHomeRegion ? "State / DX"
                                           : party.locationAcceptsMemberNumber ? "Number or S/P/C" : "My location") {
                                uppercasingTextField("", text: $stateToken)
                                    .textFieldStyle(.roundedBorder)
                                    .focused($focused, equals: .stateToken)
                                    .frame(width: 120)
                            }
                            Text(locationHint(party))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                }

                // A contest that is its own exchange spec: which side of it
                // the entrant is on, and what that side sends. A party has
                // the section above instead; POTA and an event log, neither.
                if setup.ownsExchange {
                    contestExchangeSection
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if let joinTeam {
                    Button("Join a Multi-Op Network…") {
                        closeSheet()
                        joinTeam()
                    }
                    .keyboardShortcut("n", modifiers: [.command, .option])
                    .help("Another Mac is already set up for this entry: take its setup and keep one log with it (⌥⌘N)")
                }
                Spacer()
                Button("Cancel") { closeSheet() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 560, height: 700)
        // Land on whatever still needs an answer, rather than opening with no
        // focus at all and making the operator hunt for the field with a mouse.
        .onAppear {
            load()
            focused = initialFocus
            // After load(), never as a `.task` alongside it: the auto-fill
            // reads the grid square load() just populated, and racing it
            // would fill a field that was never empty.
            Task { await autoFillGrid() }
        }
        // Flipping to "Outside" reveals an empty field that Save is gated on;
        // flipping to "Inside" reveals a county list nobody can filter without
        // the cursor in the search box. Either way the work is in the field the
        // toggle just exposed, so put the cursor there.
        .onChange(of: isInState) { _, nowInState in
            if nowInState {
                focused = selectedCounties.isEmpty ? .countySearch : nil
            } else {
                focused = stateToken.isEmpty ? .stateToken : nil
            }
        }
        // Landing on a name party seeds the name the moment the field
        // appears, not only when the sheet opened on one — and a class
        // party's picker must hold one of *its* ids, not a stale one from
        // whatever party the log was on before.
        .onChange(of: partyID) { old, new in
            seedExchangeName()
            crossEventBoundary(from: old, to: new)
            // After the crossing, which may have moved the callsign: the
            // side follows the station as it now stands.
            rebuildSetup()
        }
        // The side of a contest that has more than one follows the callsign
        // until the operator picks.
        .onChange(of: station.callsign) {
            setup.callsignChanged(station: station)
        }
    }

    // MARK: Category

    /// One picker per Cabrillo axis, offering what the contest admits
    /// (`ContestSetup`). A party admits everything, so its pickers list what
    /// they always listed.
    @ViewBuilder
    private var categorySection: some View {
        Section("Category") {
            Picker("Operator", selection: $station.categoryOperator) {
                ForEach(setup.operatorChoices(current: station.categoryOperator)) {
                    Text($0.label).tag($0.value)
                }
            }
            categoryProblem(.operator)
            // SO vs SOA is its own axis, not an operator class — NAQP
            // rule 5A/5B is the canonical pair, and the sponsors that
            // do not split on it simply ignore the header.
            Picker("Assisted", selection: $station.categoryAssisted) {
                ForEach(setup.assistedChoices(current: station.categoryAssisted)) {
                    Text($0.label).tag($0.value)
                }
            }
            categoryProblem(.assisted)
            // The consequence, stated by the control that causes it.
            // Orange only once it actually bites — this log already
            // has spots on the record that the claim now contradicts;
            // otherwise it is a plain statement of what the default
            // selection means.
            if station.categoryAssisted == .nonAssisted {
                Label(SpottingPolicy.setupCaution, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(document.log.usedSpots
                                     ? AnyShapeStyle(Color.orange)
                                     : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Power", selection: $station.categoryPower) {
                ForEach(setup.powerChoices(current: station.categoryPower)) {
                    Text($0.label).tag($0.value)
                }
            }
            categoryProblem(.power)
            Picker("Station", selection: $station.categoryStation) {
                ForEach(setup.stationChoices(current: station.categoryStation)) {
                    Text($0.label).tag($0.value)
                }
            }
            categoryProblem(.station)
            Picker("Transmitters", selection: $station.categoryTransmitter) {
                ForEach(setup.transmitterChoices(current: station.categoryTransmitter)) {
                    Text($0.label).tag($0.value)
                }
            }
            categoryProblem(.transmitter)
            optionalCategoryRows
            // A class table the contest declares (Skeeter Hunt X1–X4,
            // Field Day's power tiers), shown only where one exists. The
            // factor multiplies the whole score, so the label carries it.
            if !setup.entryClasses.isEmpty {
                Picker("Entry class", selection: $setup.entryClassID) {
                    ForEach(setup.entryClasses, id: \.id) { entryClass in
                        Text("\(entryClass.id) — \(entryClass.label)")
                            .tag(entryClass.id)
                    }
                }
            }
            uppercasingTextField("Operators (multi-op)", text: $station.operators)
                .font(.body.monospaced())
            Text("Space-separated calls; @ marks the host station. Blank = your callsign.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The axes only some contests have — single-band entries, overlays, a
    /// time category. Each appears where the contest lists values for it, or
    /// where this log already claims one the contest must be seen not to
    /// have; a party lists none, so none of these rows is drawn for one.
    @ViewBuilder
    private var optionalCategoryRows: some View {
        let bands = setup.bandChoices(current: station.categoryBand)
        if !bands.isEmpty {
            Picker("Band", selection: Binding(
                get: { ContestSetup.bandSelection(station.categoryBand) },
                set: { station.categoryBand = ContestSetup.storedBand($0) }
            )) {
                ForEach(bands) { Text($0.label).tag($0.value) }
            }
            categoryProblem(.band)
        }
        if let note = setup.modeNote {
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        let overlays = setup.overlayChoices(current: station.categoryOverlay)
        if !overlays.isEmpty {
            Picker("Overlay", selection: Binding(
                get: { ContestSetup.optionalSelection(station.categoryOverlay) },
                set: { station.categoryOverlay = ContestSetup.storedOptional($0) }
            )) {
                ForEach(overlays) { Text($0.label).tag($0.value) }
            }
            categoryProblem(.overlay)
        }
        let times = setup.timeChoices(current: station.categoryTime)
        if !times.isEmpty {
            Picker("Time", selection: Binding(
                get: { ContestSetup.optionalSelection(station.categoryTime) },
                set: { station.categoryTime = ContestSetup.storedOptional($0) }
            )) {
                ForEach(times) { Text($0.label).tag($0.value) }
            }
            categoryProblem(.time)
        }
    }

    /// A stored category the contest does not admit, said under its picker.
    /// The value stays selected and marked; nothing is changed for the
    /// operator.
    @ViewBuilder
    private func categoryProblem(_ axis: ContestSetup.Axis) -> some View {
        if let problem = setup.categoryProblem(axis, station: station) {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Objectives and bonuses

    /// What the operator declares rather than logs — Winter Field Day's
    /// objectives, Field Day's checklist bonuses — from the contest's
    /// `scoreFactors`. One labelled control per row; a contest with neither
    /// draws neither section.
    @ViewBuilder
    private var scoreFactorSections: some View {
        if !setup.objectiveOptions.isEmpty {
            Section("Objectives") {
                ForEach(setup.objectiveOptions, id: \.id) { objective in
                    Toggle(ContestSetup.objectiveLabel(objective), isOn: Binding(
                        get: { setup.isClaimed(objective: objective.id) },
                        set: { setup.setObjective(objective.id, claimed: $0) }
                    ))
                }
            }
        }
        if !setup.bonusOptions.isEmpty {
            Section("Bonuses") {
                ForEach(setup.bonusOptions, id: \.id) { bonus in
                    bonusRow(bonus)
                }
            }
        }
    }

    /// A plain bonus is claimed or not; a counted one takes how many, held
    /// to the most the contest pays for.
    @ViewBuilder
    private func bonusRow(_ bonus: ScoreFactors.DeclaredBonus) -> some View {
        if bonus.perCount != nil {
            LabeledContent(ContestSetup.bonusLabel(bonus)) {
                TextField("", text: Binding(
                    get: { ContestSetup.countText(setup.bonusCount(bonus.id)) },
                    set: { setup.setBonus(bonus.id, count: ContestSetup.count(fromText: $0)) }
                ), prompt: Text("0"))
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .frame(width: 60)
            }
        } else {
            Toggle(ContestSetup.bonusLabel(bonus), isOn: Binding(
                get: { setup.bonusCount(bonus.id) > 0 },
                set: { setup.setBonus(bonus.id, count: $0 ? 1 : 0) }
            ))
        }
    }

    // MARK: A standalone contest's exchange

    @ViewBuilder
    private var contestExchangeSection: some View {
        let rows = setup.sentRows(log: document.log, station: station)
        if !setup.sides.isEmpty || !rows.isEmpty {
            Section("My Exchange") {
                if !setup.sides.isEmpty {
                    Picker("Entering as", selection: Binding(
                        get: { setup.sideID },
                        set: { setup.chooseSide($0, station: station) }
                    )) {
                        ForEach(setup.sides) { side in
                            Text(side.label).tag(side.id)
                        }
                    }
                    if let note = setup.sideNote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(rows) { row in
                    sentRow(row)
                }
            }
        }
    }

    /// One sent element: its label in the Form's label column, its field,
    /// and under it what the field takes or what is wrong with it. Built
    /// like the party's location row above — `LabeledContent`, never the
    /// field's own title, so the width sizes the control alone.
    @ViewBuilder
    private func sentRow(_ row: ContestSetup.SentRow) -> some View {
        LabeledContent(row.label) {
            uppercasingTextField("", text: Binding(
                get: { setup.sentText(row.id) },
                set: { setup.setSent(row.id, $0) }
            ), prompt: row.placeholder.isEmpty ? nil : Text(row.placeholder))
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .focused($focused, equals: .sent(row.id))
                .frame(width: row.placeholder.isEmpty ? 120 : 220)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.orange, lineWidth: row.isError ? 1.5 : 0)
                )
                .help(row.note ?? "")
        }
        if let note = row.note {
            Text(note)
                .font(.caption)
                .foregroundStyle(row.isError
                                 ? AnyShapeStyle(Color.orange)
                                 : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Picking an event contest for a log that opened as yourself moves
    /// your call down to the operator and leaves the callsign empty for the
    /// event's, with the cursor in it; picking something else after all puts
    /// your call back. Decided by the two contests' own trait (`EventStation`
    /// holds the rule), so a second event-type contest would behave the same.
    ///
    /// The station as it stood at the crossing is kept, and its two calls
    /// are handed back on the way out: looking at the event log and going
    /// back changes nothing, whatever was in Operators.
    private func crossEventBoundary(from old: String, to new: String) {
        let wasEvent = ContestCatalog.contest(id: old)?.eventStation == true
        let isEvent = ContestCatalog.contest(id: new)?.eventStation == true
        guard wasEvent != isEvent else { return }
        if isEvent {
            stationBeforeEvent = station
            station = EventStation.entering(station)
            if station.callsign.isEmpty { focused = .callsign }
        } else {
            station = EventStation.leaving(station, restoring: stationBeforeEvent)
            stationBeforeEvent = nil
        }
    }

    /// Under the event's callsign: who is at the key, and what the event is
    /// called. One labelled field per row, like every row around them.
    @ViewBuilder
    private var eventIdentityRows: some View {
        uppercasingTextField("Operator (your call)", text: $station.operators)
            .font(.body.monospaced())
        // A name, not a token: it keeps the case it is typed in.
        TextField("Event name (optional)", text: $eventName, prompt: Text("WAS-250"))
        if let award = W1AWAward.shared, showsW1AWStatesRow(award) {
            uppercasingTextField("W1AW states from other logs", text: $w1awStatesText)
                .font(.body.monospaced())
            let unknown = award.parseStates(w1awStatesText).unknown
            Text(unknown.isEmpty
                 ? "Optional, such as IL VT. The sidebar counts them with the ones worked here."
                 : "Not a state, so left out: \(unknown.joined(separator: " "))")
                .font(.caption)
                .foregroundStyle(unknown.isEmpty ? AnyShapeStyle(HierarchicalShapeStyle.secondary)
                                                 : AnyShapeStyle(Color.orange))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Asked while the award runs, or where a log already answers it — and
    /// never of a log operated as W1AW.
    private func showsW1AWStatesRow(_ award: W1AWAward) -> Bool {
        !station.callsign.uppercased().hasPrefix("W1AW")
            && (Date() < award.before || !document.log.w1awStatesElsewhere.isEmpty)
    }

    /// The station's own facts an event log writes on every ADIF record —
    /// the grid square above, and these.
    @ViewBuilder
    private var eventStationFactRows: some View {
        uppercasingTextField("County", text: $station.county)
        uppercasingTextField("CQ zone", text: $station.cqZone)
        uppercasingTextField("ITU zone", text: $station.ituZone)
        // What is typed here but will not reach the file, said now and
        // from the exporter's own check — not found out by the coordinator.
        ForEach(AdifExporter.EventFields.leftOut(station), id: \.self) { note in
            Text(note)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The per-log switch for the operator's own logbook. Off by default:
    /// an event's contacts are the event callsign's, and its coordinator
    /// uploads them.
    @ViewBuilder
    private var eventLogbookRows: some View {
        Toggle("Send this log's contacts to RUMlogNG", isOn: $sendsToLogbook)
        Text("Off keeps event contacts out of your own logbook.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Where the park picker measures "nearest" from. The Locate button's
    /// fix wins; the typed grid square is the offline answer; neither means
    /// no nearest list at all.
    private var parkOrigin: (latitude: Double, longitude: Double)? {
        if let locatedFix { return (locatedFix.latitude, locatedFix.longitude) }
        return Maidenhead.center(of: station.gridLocator)
    }

    private var parkOriginLabel: String {
        if locatedFix != nil { return "your location" }
        let grid = station.gridLocator.trimmingCharacters(in: .whitespaces).uppercased()
        return grid.isEmpty ? "" : "grid \(grid)"
    }

    /// The Locate button. A failure leaves the field exactly as it was —
    /// free text the operator can fill in themselves — and says which
    /// failure it was, since a denied permission and a Mac that cannot place
    /// itself need different things done about them.
    private func locate() async {
        guard let locationProvider else { return }
        locating = true
        // The old note goes now, not when the next attempt succeeds: a stale
        // failure sitting under the button through a fresh press reads as
        // this press having failed too.
        locationNote = nil
        defer { locating = false }
        switch await GridLocate.run(locationProvider) {
        case .filled(let grid, let fix):
            station.gridLocator = grid
            locatedFix = fix
        case .failed(let message):
            locationNote = message
        }
    }

    /// Silent only when nothing will be asked of the operator: the
    /// permission dialog is reserved for the Locate button. An already-typed
    /// grid is never overwritten, and a silent failure stays silent — the
    /// operator did not ask for this one, so it must not put a complaint on
    /// screen.
    private func autoFillGrid() async {
        guard let locationProvider, locationProvider.isAuthorized,
              station.gridLocator.trimmingCharacters(in: .whitespaces).isEmpty
        else { return }
        guard case .filled(let grid, let fix) = await GridLocate.run(locationProvider)
        else { return }
        station.gridLocator = grid
        locatedFix = fix
    }

    /// Callsign first when it is missing — nothing can be saved without it.
    /// Otherwise the location token, which is the other half of `canSave` and
    /// the field most likely to be blank on a freshly opened log.
    private var initialFocus: Field {
        if station.callsign.trimmingCharacters(in: .whitespaces).isEmpty {
            return .callsign
        }
        // A standalone contest's own exchange: the first element still
        // waiting for an answer.
        if setup.ownsExchange {
            return setup.firstUnanswered(log: document.log, station: station).map(Field.sent) ?? .callsign
        }
        // No location to ask for (MST): the name is what is left to set.
        if let party, !party.exchangeIncludesLocation {
            return party.exchangeIncludesName ? .exchangeName : .callsign
        }
        if !isInState && stateToken.isEmpty {
            return .stateToken
        }
        return isInState ? .countySearch : .stateToken
    }

    /// What this app will and will not do for the selected party.
    ///
    /// **Orange is reserved for `blockingCaveats`** — the app will mis-score or
    /// mis-export this party, which is worth interrupting someone for. It is no
    /// longer keyed on `isPartiallyVerified`, which fired on 39 of 46 parties
    /// and so said nothing. Stale sources, inferred readings and cosmetic notes
    /// keep the informational tone; the full provenance paragraph stays behind
    /// the disclosure, and is offered for every party.
    ///
    /// Which group a line belongs to is decided by `ContestNotice`, and **every
    /// group it hands back is drawn with its own heading** — colour on its own
    /// never has to explain why one bullet is orange and the next is grey.
    ///
    /// **One `ForEach`, over `ContestNotice.rows`.** Drawing the two groups from
    /// two sibling `ForEach`es gave this section two rows identified `0`, and
    /// on a re-diff — opening *Rules provenance* — the first orange bullet
    /// came back carrying the grey line's text and colour. `Row.id` is
    /// namespaced by tone; there is nothing left for a row to collide with.
    @ViewBuilder
    private func verificationNotice(_ party: PartyDefinition) -> some View {
        ForEach(ContestNotice(party: party).rows) { row in
            noticeRow(row)
        }

        if let notes = party.notes {
            DisclosureGroup("Rules provenance") {
                Text(notes)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .font(.caption)
        }
    }

    /// The same notice for a contest that is its own exchange spec. One with
    /// no typed caveats — Parks on the Air, a special-event log — draws
    /// nothing here, provenance included: their rows above already say what
    /// they are.
    @ViewBuilder
    private func verificationNotice(_ contest: ContestDefinition) -> some View {
        if !contest.caveats.isEmpty {
            ForEach(ContestNotice(contest: contest).rows) { row in
                noticeRow(row)
            }

            if let notes = contest.notes {
                DisclosureGroup("Rules provenance") {
                    Text(notes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .font(.caption)
            }
        }
    }

    /// The contest's N1MM call history file: the toggle, what revision is
    /// cached, and a Refresh that overrides the once-a-day check. Hidden for
    /// the contests with no file upstream — there is nothing to control.
    @ViewBuilder
    private func callHistoryRow(id: String, source: CallHistorySource?) -> some View {
        if let source {
            Toggle("Download call history (what stations usually send)",
                   isOn: $settings.callHistoryEnabled)
                .font(.caption)
            if settings.callHistoryEnabled {
                HStack(spacing: 8) {
                    let status = callHistoryStatus(id: id)
                    Text(status.text)
                        .font(.caption)
                        .foregroundStyle(status.isError
                                         ? AnyShapeStyle(.orange)
                                         : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                    if let callHistory {
                        Button("Refresh") {
                            Task {
                                await callHistory.refreshIfStale(
                                    id: id, source: source, force: true)
                            }
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    /// Super check partial: the toggle, what release is cached, and a
    /// Refresh that overrides the once-a-day check. Global — one
    /// MASTER.SCP serves every party — so unlike the call history row it
    /// never hides with the party.
    @ViewBuilder
    private var superCheckRow: some View {
        Toggle("Super check partial (known calls shown while you type)",
               isOn: $settings.superCheckEnabled)
            .font(.caption)
        if settings.superCheckEnabled {
            HStack(spacing: 8) {
                let status = superCheckStatus
                Text(status.text)
                    .font(.caption)
                    .foregroundStyle(status.isError
                                     ? AnyShapeStyle(.orange)
                                     : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                if let scp {
                    Button("Refresh") {
                        Task { await scp.refreshIfStale(force: true) }
                    }
                    .font(.caption)
                }
            }
        }
    }

    private var superCheckStatus: (text: String, isError: Bool) {
        guard let scp else { return ("", false) }
        switch scp.status {
        case .checking:
            return ("Checking supercheckpartial.com…", false)
        case .downloading:
            return ("Downloading…", false)
        case .ready(let records, let release):
            return ("\(records) calls — release \(release)", false)
        case .failed(let message):
            return (message, true)
        case .idle:
            break
        }
        if let meta = scp.cachedMeta() {
            return ("Cached release — fetched "
                    + meta.fetchedAt.formatted(date: .abbreviated, time: .omitted),
                    false)
        }
        return ("Downloads automatically — nothing to set up.", false)
    }

    private func callHistoryStatus(id: String) -> (text: String, isError: Bool) {
        guard let callHistory else { return ("", false) }
        return callHistory.statusLine(for: id)
    }

    /// A heading or a bullet — never both for one `Row.id`, so the branch a row
    /// takes is fixed for the life of its identity.
    @ViewBuilder
    private func noticeRow(_ row: ContestNotice.Row) -> some View {
        if let systemImage = row.systemImage {
            Label(row.text, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(row.tone.style)
        } else {
            Text("• \(row.text)")
                .font(row.tone.bulletFont)
                .foregroundStyle(row.tone.style)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func countyPicker(_ party: PartyDefinition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(countyCapText(party))
                    .font(.caption)
                Spacer()
                if !selectedCounties.isEmpty {
                    Text(selectedCounties.joined(separator: "/"))
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundStyle(.blue)
                }
            }
            TextField("Search \(party.countyTermPlural)…", text: $countySearch)
                .focused($focused, equals: .countySearch)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 4)], spacing: 4) {
                    ForEach(filteredCounties(party)) { county in
                        let selected = selectedCounties.contains(county.abbr)
                        Button {
                            toggle(county.abbr)
                        } label: {
                            HStack(spacing: 4) {
                                Text(county.abbr).font(.caption.monospaced().weight(.bold))
                                Text(county.name).font(.caption2).lineLimit(1)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                selected ? Color.accentColor.opacity(0.3) : Color.gray.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 160)
        }
    }

    /// What may be typed in the location field. A party with a home region
    /// asks only about the outside world; a party without one accepts its own
    /// code list too, so the hint names it and shows the shape of a code —
    /// an entrant in Bermuda should not have to guess between VP9 and BDA.
    private func locationHint(_ party: PartyDefinition) -> String {
        guard !party.hasHomeRegion else { return "Two-letter state or province, or DX." }
        // CWT: "First Name and CWops member number. Non-members will send
        // First Name, and State, Province, or DX Country prefix."
        if party.locationAcceptsMemberNumber {
            return "Your member number — or, if you are not a member, your state, "
                + "province or DX country prefix."
        }
        // A no-home-region party may enumerate nothing at all (Skeeter Hunt:
        // its multipliers are the standard tables) — no code list to hint at.
        guard !party.counties.isEmpty else { return "Your state or province, or DX." }
        let examples = party.counties.prefix(3).map(\.abbr).joined(separator: ", ")
        return "Your state or province, DX, or one of this party's "
            + "\(party.counties.count) location codes (\(examples), …)."
    }

    private func countyCapText(_ party: PartyDefinition) -> String {
        let cap = min(ExchangeParser.maxCounties, party.maxSimultaneousCounties)
        let term = party.countyTerm
        return cap == 1
            ? "\(term.sentenceCased) (this party does not permit \(term)-line operation):"
            : "\(party.countyTermPlural.sentenceCased) (1–\(cap); more than one = \(term) line):"
    }

    private func scheduleText(_ windows: [PartyDefinition.ScheduleWindow]) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d HHmm'Z'"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return windows
            .map { "\(formatter.string(from: $0.start)) – \(formatter.string(from: $0.end))" }
            .joined(separator: "  ·  ")
    }

    /// The sponsor's weekly formula, then the next session as a date — the
    /// one thing the formula leaves the operator to work out.
    private func weeklyText(_ sessions: [WeeklySession]) -> String {
        let now = Date()
        let summary = WeeklySession.summary(sessions)
        guard let next = WeeklySession.windows(sessions, around: now).first(where: { $0.end > now }) else {
            return summary
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d HHmm'Z'"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let lead = next.start <= now ? "on now until" : "next"
        return "\(summary)  ·  \(lead) \(formatter.string(from: next.start <= now ? next.end : next.start))"
    }

    private func filteredCounties(_ party: PartyDefinition) -> [County] {
        let query = countySearch.trimmingCharacters(in: .whitespaces).uppercased()
        guard !query.isEmpty else { return party.counties }
        return party.counties.filter {
            $0.abbr.contains(query) || $0.name.uppercased().contains(query)
        }
    }

    private func toggle(_ abbr: String) {
        let cap = min(ExchangeParser.maxCounties, party?.maxSimultaneousCounties ?? ExchangeParser.maxCounties)
        if let idx = selectedCounties.firstIndex(of: abbr) {
            selectedCounties.remove(at: idx)
        } else if selectedCounties.count < cap {
            selectedCounties.append(abbr)
        }
    }

    private var canSave: Bool {
        guard !station.callsign.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        // A standalone v2 contest (POTA) has no exchange location, name or
        // member element to gate on — a callsign is the whole requirement.
        // An event log needs its second call too: the operator.
        // A contest that is its own exchange spec needs every element its
        // side sends readable, and none the exchange requires left empty.
        guard let party else {
            guard let standaloneContest else { return false }
            guard !standaloneContest.eventStation || EventStation.hasBothCalls(station) else { return false }
            return setup.canSave(log: document.log, station: station)
        }
        // A name party without a name cannot produce one submittable line —
        // gated exactly as the location token is.
        if party.exchangeIncludesName,
           exchangeName.trimmingCharacters(in: .whitespaces).isEmpty {
            return false
        }
        // A member party's sent element must be readable — a number or a
        // power with its unit — because every exchange carries it and the
        // other stations score by what they copy.
        if party.memberExchange != nil,
           MemberExchange.parse(exchangeMember) == nil {
            return false
        }
        // An exchange with no location (MST) has none to gate on.
        guard party.exchangeIncludesLocation else { return true }
        if isInState && party.hasHomeRegion {
            return !selectedCounties.isEmpty
        }
        return party.acceptsEntrantToken(stateToken.trimmingCharacters(in: .whitespaces))
    }

    private func load() {
        partyID = document.log.partyID
        station = document.log.station
        switch document.log.myLocation {
        case .inState(let counties):
            isInState = true
            selectedCounties = counties
        case .outOfState(let location):
            isInState = false
            stateToken = location
        }
        // A log written before this party dropped its inside/outside choice —
        // or one carried over from a party that has one — arrives as a county
        // selection there is no longer a control for. Its token *is* the
        // location, so it lands in the field the operator can see.
        if party?.hasHomeRegion == false, isInState {
            isInState = false
            stateToken = selectedCounties.first ?? ""
            selectedCounties = []
        }
        if stateToken.isEmpty {
            stateToken = station.stateProvince.uppercased()
        }
        exchangeName = document.log.exchangeName
        exchangeMember = document.log.exchangeMember
        selectedParks = document.log.myPotaRefs
        eventName = document.log.eventName
        sendsToLogbook = document.log.sendsToLogbook
        w1awStatesText = document.log.w1awStatesElsewhere.joined(separator: " ")
        seedExchangeName()
        rebuildSetup()
    }

    /// A name party with no name yet starts from the operator's own first
    /// name — the overwhelmingly common choice, and one keystroke to replace.
    private func seedExchangeName() {
        guard party?.exchangeIncludesName == true,
              exchangeName.trimmingCharacters(in: .whitespaces).isEmpty,
              let first = station.name.split(separator: " ").first
        else { return }
        exchangeName = first.uppercased()
    }

    private func save() {
        // A new log with more than one operator is about to need its team.
        let openTeam = document.log.setupCompleted || station.categoryOperator != .multiOp ? nil : joinTeam
        // Every field, not just the callsign. The bindings already fold what is
        // typed here; this is what catches a profile carried in from an older
        // log, where the fields were only styled upper case and stored whatever
        // was typed.
        station = station.normalized()
        // No home region, no in-state case: every entrant is a peer location,
        // and the token they typed is what the exports carry.
        // And where the exchange has no location at all (MST) the log stores
        // none — the state seeded from the station profile was never shown,
        // and stamping it on every row would log something never sent.
        // A contest that is its own exchange spec has no party location
        // either: its side and what it sends go in whole, below.
        let location: MyLocation = setup.ownsExchange || party?.exchangeIncludesLocation == false
            ? .outOfState(location: "")
            : isInState && party?.hasHomeRegion != false
            ? .inState(counties: selectedCounties)
            : .outOfState(location: stateToken.trimmingCharacters(in: .whitespaces).uppercased())
        document.updateStation(
            setup.remembering(in: station), location: location, partyID: partyID,
            exchangeName: exchangeName, exchangeMember: exchangeMember,
            entryClassID: setup.entryClassID, myPotaRefs: selectedParks,
            eventName: eventName, sendsToLogbook: sendsToLogbook,
            w1awStatesElsewhere: W1AWAward.shared?.parseStates(w1awStatesText).states,
            sideID: setup.ownsExchange ? setup.sideID : nil,
            sentExchange: setup.ownsExchange ? setup.storedSentExchange() : nil,
            selectedObjectives: setup.storedObjectives,
            declaredBonuses: setup.storedBonuses,
            undoManager: undoManager
        )
        closeSheet()
        openTeam?()
    }

    private func closeSheet() {
        if let close { close() } else { dismiss() }
    }
}
