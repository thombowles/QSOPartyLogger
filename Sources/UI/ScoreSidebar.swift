import AppKit
import SwiftUI

/// Running score, per-band QSO matrix, multiplier tracker, bonus status, and
/// (KSQP) 1x1 words. Spots live in the band map window (⌘B), not here.
struct ScoreSidebar: View {
    let log: ContestLog
    let party: PartyDefinition?
    let score: ScoreEngine.ScoreBreakdown
    /// The definitions of whatever `party` combines — empty for every ordinary
    /// party. Drives the per-contest QSO breakdown and the county grouping.
    var members: [PartyDefinition] = []
    /// Built with the evaluation's own `now` — see `AdvisorSection`. `nil`
    /// leaves the advisor out entirely, which is what the dashboard's
    /// read-only uses of this sidebar want.
    var advisorInput: ((Date) -> Advisor.Input)?
    var onTune: (Spot) -> Void = { _ in }
    /// Valid-QSO counts per band and mode, supplied by the window's
    /// `LiveScore` so this sidebar never folds the log itself. The
    /// dashboard's read-only uses leave it nil and compute as before.
    var bandModeCounts: [Band: [ModeClass: Int]]? = nil
    /// The log is a special event log (the contest's `eventStation` trait,
    /// read by the caller). It has no score: the card headlines the contact
    /// count and drops the points, mults and bonus rows, and the event's
    /// spread — states and DX — is drawn under it.
    var showsEventSpread: Bool = false
    /// The log's contest where it is its own exchange spec (ARRL DX,
    /// Sweepstakes, Field Day): its multiplier classes, score factors and
    /// declared bonuses, built by the window's `LiveScore` from the same fold
    /// as `score`. This view only draws it. `nil` for a party, POTA and a
    /// special event, whose sidebar is exactly as it was.
    var contest: ContestScoreboard? = nil
    /// The contest's operating-time limit; nil, and nothing drawn, for a
    /// contest without one.
    var hoursLimit: OperatingHours.Limit? = nil
    /// The needed multipliers on the air. A listed one is marked, and a click
    /// tunes to it. `nil` for the dashboard's read-only uses. Its board is
    /// read here, not by the window, so a new spot redraws this view alone.
    var spotted: SpottedMultModel? = nil
    /// The band the radio is on: a station there is marked more strongly.
    var currentBand: Band? = nil
    /// The link to the team's Macs, while this log is on it.
    var team: TeamLink? = nil
    var currentModeClass: ModeClass? = nil

    /// Which multiplier lists the operator has collapsed, remembered per party.
    @State private var settings = AppSettings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                copyShortcut
                if let team {
                    TeamSection(link: team, currentBand: currentBand, currentModeClass: currentModeClass)
                }
                if let advisorInput {
                    AdvisorSection(input: advisorInput, onTune: onTune)
                }
                totalsCard
                // Data-driven, not contest-driven: any log activating a park
                // shows the panel — a QSO party worked from one included
                // (spec 2026-08-25 decision 2; one log, both submissions).
                if !log.myPotaRefs.isEmpty {
                    PotaActivationSection(log: log)
                } else if showsEventSpread {
                    // The activation panel carries the same states · DX
                    // line, so an event worked from a park says it once.
                    EventSpreadSection(log: log)
                }
                if showsEventSpread { W1AWStatesSection(log: log) }
                if let party {
                    CombinedBreakdownSection(log: log, party: party, members: members)
                    bandModeSection(party)
                    bonusSection(party)
                    multiplierSection(party)
                    oneByOneSection(party)
                } else if let contest {
                    bandModeGrid(counts: bandModeCounts ?? [:], modes: contest.modeClasses)
                    contestFactorSection(contest)
                    contestMultiplierSection(contest)
                }
            }
            .padding(12)
        }
        // Capped so a fresh launch can't hand the sidebar half the window —
        // the entry/log side holds layout priority and takes the slack. The
        // floor is 250 rather than 230 because the score card now carries two
        // columns of figures, and a rate the operator reads at a glance can
        // neither shrink nor truncate.
        .frame(minWidth: 250, idealWidth: 270, maxWidth: 400)
        .background(.background.secondary)
    }

    // MARK: QSOs by band/mode

    private func bandModeSection(_ party: PartyDefinition) -> some View {
        bandModeGrid(
            counts: bandModeCounts ?? ScoreEngine.bandModeCounts(log: log, party: party),
            modes: party.allowedModeClasses
        )
    }

    /// The matrix itself, for whichever contest supplied the counts.
    private func bandModeGrid(counts: [Band: [ModeClass: Int]], modes: [ModeClass]) -> some View {
        let bands = Band.allCases.filter { counts[$0] != nil }

        func bandTotal(_ band: Band) -> Int {
            counts[band]?.values.reduce(0, +) ?? 0
        }
        func modeTotal(_ mode: ModeClass) -> Int {
            bands.reduce(0) { $0 + (counts[$1]?[mode] ?? 0) }
        }

        return VStack(alignment: .leading, spacing: 4) {
            Text("QSOs BY BAND")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            if bands.isEmpty {
                Text("No contacts yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 2) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        ForEach(modes, id: \.self) { mode in
                            Text(mode.shortLabel).foregroundStyle(.secondary)
                        }
                        Text("All").foregroundStyle(.secondary)
                    }
                    ForEach(bands, id: \.self) { band in
                        GridRow {
                            Text(band.rawValue).gridColumnAlignment(.leading)
                            ForEach(modes, id: \.self) { mode in
                                Text("\(counts[band]?[mode] ?? 0)")
                            }
                            Text("\(bandTotal(band))").fontWeight(.semibold)
                        }
                    }
                    if bands.count > 1 {
                        GridRow {
                            Text("All").fontWeight(.semibold).gridColumnAlignment(.leading)
                            ForEach(modes, id: \.self) { mode in
                                Text("\(modeTotal(mode))").fontWeight(.semibold)
                            }
                            Text("\(bands.reduce(0) { $0 + bandTotal($1) })").fontWeight(.bold)
                        }
                    }
                }
                .font(.caption.monospacedDigit())
            }
        }
    }

    struct Figure {
        var label: String
        var value: String
        var tint: Color?
    }

    private var scoreFigures: [Figure] {
        Self.figures(score: score, party: party, eventLog: Self.hasNoOneScore(party: party, eventLog: showsEventSpread))
    }

    /// Whether the card counts contacts because no one score belongs to the
    /// log: a special event has none, and a combined entry has one for each of
    /// its sponsors, which the QSOs BY PARTY rows show.
    nonisolated static func hasNoOneScore(party: PartyDefinition?, eventLog: Bool) -> Bool {
        eventLog || party?.combines.isEmpty == false
    }

    /// The card's big figure and the word over it: the score, or — for a log
    /// with no one score (`hasNoOneScore`) — the contact count.
    nonisolated static func headline(
        score: ScoreEngine.ScoreBreakdown, eventLog: Bool
    ) -> (heading: String, value: Int) {
        eventLog ? (EventSpread.totalHeading, score.validQSOs) : ("SCORE", score.total)
    }

    /// The score rows, in the order they are drawn. Category and dupes are
    /// conditional; the four above them never are, which is what lets the rate
    /// figures line up against them without any special-casing.
    ///
    /// A special event log keeps the dupes row alone: its contact count is
    /// the headline, and points, mults and bonus would be a column of zeros
    /// about a log that was never scored. The rate rows draw beside empty
    /// cells, as they do past the end of any shorter list.
    nonisolated static func figures(
        score: ScoreEngine.ScoreBreakdown, party: PartyDefinition?, eventLog: Bool
    ) -> [Figure] {
        var figures: [Figure] = eventLog ? [] : [
            Figure(label: "QSOs", value: "\(score.validQSOs)"),
            Figure(label: "Points", value: "\(score.qsoPoints)"),
            Figure(label: "Mults", value: "\(score.multiplierCount)"),
            Figure(label: "Bonus", value: "+\(score.bonusPoints)"),
        ]
        // A member party's summary email wants the three-way split ("Skeeter
        // QSOs - 23 / Non-Skeeter QRP QSOs - 5 / Non-Skeeter QRO QSOs"), so
        // the sidebar keeps it on screen. Appended after the fixed four so
        // the rate figures still line up against those.
        if let member = party?.memberExchange {
            // "Skeeters", not "Skeeter #" — this row counts stations, and the
            // short term beside a number reads as somebody's number.
            figures.append(Figure(label: member.memberPlural, value: "\(score.memberQSOs)"))
            figures.append(
                Figure(label: "QRP / QRO", value: "\(score.qrpQSOs) / \(score.otherQSOs)")
            )
        }
        // Added to the multipliers, not to the score: points × (mults + power).
        if !eventLog, score.multiplierAddend != 0 {
            figures.append(Figure(label: "Power", value: "+\(score.multiplierAddend)"))
        }
        if !eventLog, !score.categoryFactor.isOne {
            figures.append(Figure(label: "Category ×", value: score.categoryFactor.displayString))
        }
        for (place, points) in score.productByLocation.sorted(by: { $0.key < $1.key }) {
            figures.append(Figure(label: "From \(place)", value: "\(points)"))
        }
        if score.dupeCount > 0 {
            figures.append(
                Figure(label: "Dupes", value: "\(score.dupeCount)", tint: .orange)
            )
        }
        return figures
    }

    /// Timestamps of the rows the score counts. Dupes, wrong-mode and
    /// out-of-scope rows are not contest QSOs, so they are not rate either —
    /// and a county-line contact contributes all of its rows, because the
    /// `QSOs` figure beside it counts them that way.
    private var scoredTimestamps: [Date] {
        let excluded = score.dupeRowIDs
            .union(score.invalidRowIDs)
            .union(score.outOfScopeRowIDs)
        return log.qsos.filter { !excluded.contains($0.id) }.map(\.timestampUTC)
    }

    /// Score on the left, rate on the right.
    ///
    /// The tick is what makes the rate figures honest: without it every
    /// time-based window freezes between QSOs, and a run that died twenty
    /// minutes ago goes on reporting the rate it had when it was alive. 15
    /// seconds is finer than any figure's resolution, and only this card
    /// redraws — the rosters and county chips below are outside it.
    private var totalsCard: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            VStack(alignment: .leading, spacing: 8) {
                totalsGrid(
                    rate: RateColumn.rows(
                        RateMeter.reading(timestamps: scoredTimestamps, now: context.date)
                    )
                )
                if let hoursLimit,
                   let hours = OperatingHours.reading(log: log, limit: hoursLimit, now: context.date) {
                    Divider()
                    operatingHours(hours)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .contextMenu {
            Button("Copy Score Summary") { copySummary() }
        }
        .shortcutHint("⇧⌘C copy")
    }

    /// The keyboard half of the same action (⇧⌘C) — constitution rule 9.
    ///
    /// Zero-sized rather than a visible control in the SCORE heading row: that
    /// grid's four columns and their cell anchors are load-bearing, and a
    /// button dropped into it moves the rate column off the baselines the
    /// figures share.
    private var copyShortcut: some View {
        Button("Copy Score Summary") { copySummary() }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .buttonStyle(.plain)
            .frame(width: 0, height: 0)
            .opacity(0)
    }

    /// The whole summary, not just the total: score components, the band matrix
    /// and — for a combined entry — the per-sponsor counts, which is what N1MM's
    /// "Copy all" means by all.
    private func copySummary() {
        let text = ScoreSummaryText.make(
            log: log, party: party, score: score, members: members
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// One `Grid`, not two stacks side by side: the rate rows have to sit on
    /// the same baselines as the score rows, and aligning independent stacks
    /// means hardcoding an offset for the 30pt total that breaks at any other
    /// font size. Four columns — label, value, label, value.
    private func totalsGrid(rate: [RateColumn.Row]) -> some View {
        let figures = scoreFigures
        let headline = Self.headline(score: score, eventLog: Self.hasNoOneScore(party: party, eventLog: showsEventSpread))
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
            GridRow {
                heading(headline.heading).gridCellColumns(2)
            }
            GridRow {
                Text("\(headline.value.formatted())")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .gridCellColumns(2)
                // Alongside SCORE this sat a whole 30pt total above the
                // figures it names, reading as a heading for the card rather
                // than for the column. Anchored to the bottom of the total's
                // row it lands directly on top of them.
                heading("RATE")
                    .padding(.leading, gutter)
                    .gridCellAnchor(.bottomLeading)
                heading("/hr")
                    .gridCellAnchor(.bottomTrailing)
            }
            ForEach(0..<max(figures.count, rate.count), id: \.self) { index in
                GridRow {
                    let figure = figures.indices.contains(index) ? figures[index] : nil
                    Text(figure?.label ?? "")
                        .foregroundStyle(figure?.tint ?? .primary)
                    Text(figure?.value ?? "")
                        .foregroundStyle(figure?.tint ?? .primary)
                        .gridColumnAlignment(.trailing)

                    let row = rate.indices.contains(index) ? rate[index] : nil
                    Text(row?.label ?? "")
                        .foregroundStyle(.secondary)
                        .padding(.leading, gutter)
                        .help(row?.help ?? "")
                    Text(row?.value ?? "")
                        .gridColumnAlignment(.trailing)
                        .help(row?.help ?? "")
                }
            }
        }
        .font(.callout.monospacedDigit())
    }

    /// Hours used and left, on the same tick as the rate figures.
    private func operatingHours(_ hours: OperatingHours) -> some View {
        let tint: Color? = hours.status == .limitReached ? .red : hours.isLow ? .orange : nil
        return VStack(alignment: .leading, spacing: 3) {
            heading("OPERATING TIME")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                GridRow {
                    Text("Used")
                    Text(OperatingHours.clock(hours.usedMinutes)).gridColumnAlignment(.trailing)
                }
                GridRow {
                    Text("Left").foregroundStyle(tint ?? .primary)
                    Text(OperatingHours.clock(hours.leftMinutes)).foregroundStyle(tint ?? .primary)
                }
                if let breaks = hours.breaksText {
                    GridRow {
                        Text("Breaks")
                        Text(breaks)
                    }
                }
            }
            .font(.callout.monospacedDigit())
            if let status = hours.statusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(hours.status == .limitReached ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .help("Hours and minutes of the contest's operating limit, from your first contact, as if you worked a station now.")
    }

    /// Keeps the two halves of the card from reading as one run of columns.
    private let gutter: CGFloat = 10

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func bonusSection(_ party: PartyDefinition) -> some View {
        let bonuses = BonusStation.bonuses(party.bonuses, with: log.bonusStations)
        if !bonuses.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("BONUS")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(Array(bonuses.enumerated()), id: \.offset) { _, bonus in
                    switch bonus {
                    case .workStation(let call, let points, let scope):
                        let worked = log.qsos.contains { $0.call.uppercased() == call.uppercased() }
                        Label(
                            "\(call) +\(points)\(scopeLabel(scope))",
                            systemImage: worked ? "checkmark.circle.fill" : "circle"
                        )
                        .foregroundStyle(worked ? .green : .secondary)
                    case .mobileCountyCount(let per, let points):
                        Label(
                            "+\(points) per \(per) counties/mobile",
                            systemImage: score.bonusPoints > 0 ? "car.fill" : "car"
                        )
                        .foregroundStyle(score.bonusPoints > 0 ? .green : .secondary)
                    case .submission(let points):
                        Label("+\(points) for sending in the log",
                              systemImage: score.validQSOs > 0 ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(score.validQSOs > 0 ? .green : .secondary)
                    case .hoursOfDay(let bands, let from, let to, let points, let most):
                        Label("+\(points) per QSO on \(bands.map(\.rawValue).joined(separator: ", ")), \(from)–\(to)Z, up to \(most)",
                              systemImage: "sun.max")
                            .foregroundStyle(.secondary)
                    case .operatingGrid(let grids, let factor):
                        Label("×\(factor) QSO points from \(grids.joined(separator: ", "))", systemImage: "square.grid.3x3")
                            .foregroundStyle(.secondary)
                    case .activatedCountyCount(let minQSOs, let points, _, let unit, _, let listed):
                        Label(
                            "+\(points) per \(listed == nil ? "" : "listed ")\(party.countyTerm) activated (\(minQSOs)+ \(unit == .stations ? "stations" : "QSOs"))",
                            systemImage: "flag.checkered"
                        )
                        .help(listed?.joined(separator: ", ") ?? "")
                        .foregroundStyle(.secondary)
                    case .sweepTiers(let tiers):
                        let worked = score.workedValues(.county).count
                        ForEach(Array(tiers.enumerated()), id: \.offset) { _, tier in
                            Label(
                                "+\(tier.points) at \(tier.count) jurisdictions (\(worked)/\(tier.count))",
                                systemImage: worked >= tier.count ? "checkmark.seal.fill" : "seal"
                            )
                            .foregroundStyle(worked >= tier.count ? .green : .secondary)
                        }
                    case .designatedCountySweep(let counties, let need, let points):
                        // Counted through the engine's own predicate, so the
                        // progress shown is the set the bonus is paid on.
                        let worked = ScoreEngine
                            .designatedCountiesWorked(counties, log: log, party: party).count
                        Label(
                            "+\(points) at \(need) of \(counties.count) designated"
                                + " (\(worked)/\(need))",
                            systemImage: worked >= need ? "checkmark.seal.fill" : "seal"
                        )
                        .foregroundStyle(worked >= need ? .green : .secondary)
                    case .stationSweep(let calls, let points):
                        let worked = ScoreEngine.stationsWorked(calls, log: log, party: party).count
                        Label(
                            "+\(points) for all \(calls.count) stations (\(worked)/\(calls.count))",
                            systemImage: worked == calls.count ? "checkmark.seal.fill" : "seal"
                        )
                        .foregroundStyle(worked == calls.count ? .green : .secondary)
                    case .callAreaSum(let target, let points):
                        // The engine's own predicate again — the badge flips
                        // exactly when the score pays. The sponsor requires
                        // listing the qualifying calls in the summary email;
                        // picking them stays the operator's job.
                        let achieved = ScoreEngine.callAreaSumAchieved(
                            target: target, log: log, party: party)
                        Label(
                            "+\(points) when call areas sum to exactly \(target)",
                            systemImage: achieved ? "checkmark.seal.fill" : "seal"
                        )
                        .foregroundStyle(achieved ? .green : .secondary)
                    }
                }
                .font(.callout)
            }
        }
    }

    @ViewBuilder
    private func multiplierSection(_ party: PartyDefinition) -> some View {
        let rule = log.myLocation.isInState ? party.multipliers.inState : party.multipliers.outState
        let rosters = MultiplierRoster.classes(party: party, rule: rule)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("MULTIPLIERS — \(score.multiplierCount)\(scopeSuffix(rule.countScope))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button {
                    toggleAllSections(party, rosters: rosters)
                } label: {
                    Image(systemName: allCollapsed(party, rosters: rosters)
                          ? "chevron.down.square" : "chevron.up.square")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .help("Expand or collapse every multiplier list (⇧⌘M)")
                .shortcutHint("⇧⌘M")
            }

            // Every class the party counts, drawn whole — worked and still
            // needed — because a tracker that shows only what is done cannot
            // answer the question the operator is actually asking.
            ForEach(rosters) { roster in
                rosterSection(roster, party: party)
            }

            // Grids with no list to draw them from: how many, and how many
            // multipliers they come to where the sponsor divides them.
            if rule.classes.contains(.grid), !rosters.contains(where: { $0.multClass == .grid }) {
                let worked = score.workedValues(.grid)
                if !worked.isEmpty {
                    let count = score.classCounts[.grid] ?? 0
                    let made = score.classShares[MultClass.grid.rawValue]?.multipliers(for: count)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Grids (\(count))\(made.map { ", counting as \($0)" } ?? "")")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(worked.sorted().joined(separator: " "))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }

            // DX has no roster to draw: under prefix style any plausible
            // prefix is a multiplier, so worked tokens are all there is.
            if rule.classes.contains(.dx) {
                let worked = score.workedValues(.dx)
                let onAir = spottedValues(MultClass.dx.rawValue)
                if !worked.isEmpty || !onAir.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("DX (\(score.classCounts[.dx] ?? 0))")
                            Spacer(minLength: 4)
                            spottedCount(MultClass.dx.rawValue)
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        spottedValueChips(MultClass.dx.rawValue, values: onAir)
                        if !worked.isEmpty {
                            Text(worked.sorted().joined(separator: " "))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    // MARK: One roster

    @ViewBuilder
    private func rosterSection(
        _ roster: MultiplierRoster.ClassRoster, party: PartyDefinition
    ) -> some View {
        let key = sectionKey(party, roster.multClass)
        let isCollapsed = settings.collapsedMultSections.contains(key)
        let worked = workedTokens(roster)

        VStack(alignment: .leading, spacing: 3) {
            Button {
                toggleSection(key)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8))
                    Text(rosterTitle(roster, party: party))
                    Spacer(minLength: 4)
                    spottedCount(roster.multClass.rawValue)
                    Text(rosterCounts(roster, worked: worked))
                        .monospacedDigit()
                        .foregroundStyle(
                            worked.count == roster.entries.count ? .green : .secondary
                        )
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                if roster.multClass == .county {
                    // Counties keep their by-contest, by-state grouping — a
                    // combined log's 300 counties are unreadable as one grid.
                    countyGroups(roster, party: party, worked: worked)
                } else {
                    chips(roster, entries: roster.entries, worked: worked)
                }
            }
        }
    }

    private func rosterTitle(
        _ roster: MultiplierRoster.ClassRoster, party: PartyDefinition
    ) -> String {
        let name = label(for: roster.multClass, party: party)
        return roster.isMultClass ? name : "\(name) (award tracking)"
    }

    /// `12/51 · 34/306` — multipliers touched, then band/mode slots filled.
    /// The second figure is dropped where a multiplier counts only once, since
    /// it would repeat the first.
    private func rosterCounts(
        _ roster: MultiplierRoster.ClassRoster, worked: Set<String>
    ) -> String {
        let head = "\(worked.count)/\(roster.entries.count)"
        guard roster.slots.count > 1 else { return head }
        let filled = roster.entries.reduce(0) {
            $0 + MultiplierRoster.workedSlots($1, in: roster, score: score).count
        }
        return "\(head) · \(filled)/\(roster.entries.count * roster.slots.count)"
    }

    /// Tokens with at least one slot held. A roster the party does not score
    /// has no multiplier keys to read, so it comes from the log instead.
    private func workedTokens(_ roster: MultiplierRoster.ClassRoster) -> Set<String> {
        guard roster.isMultClass else {
            return MultiplierRoster.awardWorkedTokens(log: log, roster: roster)
        }
        return Set(
            roster.entries
                .filter { !MultiplierRoster.workedSlots($0, in: roster, score: score).isEmpty }
                .map(\.token)
        )
    }

    private func sectionKey(_ party: PartyDefinition, _ multClass: MultClass) -> String {
        "\(party.id).\(multClass.rawValue)"
    }

    private func toggleSection(_ key: String) {
        if settings.collapsedMultSections.contains(key) {
            settings.collapsedMultSections.remove(key)
        } else {
            settings.collapsedMultSections.insert(key)
        }
    }

    private func allCollapsed(
        _ party: PartyDefinition, rosters: [MultiplierRoster.ClassRoster]
    ) -> Bool {
        !rosters.isEmpty && rosters.allSatisfy {
            settings.collapsedMultSections.contains(sectionKey(party, $0.multClass))
        }
    }

    private func toggleAllSections(
        _ party: PartyDefinition, rosters: [MultiplierRoster.ClassRoster]
    ) {
        let keys = rosters.map { sectionKey(party, $0.multClass) }
        if allCollapsed(party, rosters: rosters) {
            settings.collapsedMultSections.subtract(keys)
        } else {
            settings.collapsedMultSections.formUnion(keys)
        }
    }

    private func scopeLabel(_ scope: BonusRule.WorkStationScope) -> String {
        switch scope {
        case .once: ""
        case .perMode: "/mode"
        case .perBandMode: "/band/mode"
        case .perHFBandMode: "/band/mode below 50 MHz"
        case .perQSO: "/QSO"
        }
    }

    private func scopeSuffix(_ scope: PartyDefinition.CountScope) -> String {
        switch scope {
        case .once: ""
        case .perMode: " (per mode)"
        case .perBand: " (per band)"
        case .perBandMode: " (per band/mode)"
        }
    }

    /// The county class is named by the party — its slot holds whatever the
    /// sponsor enumerates, which is not always a county.
    private func label(for multClass: MultClass, party: PartyDefinition) -> String {
        switch multClass {
        case .county: party.countyTermPlural.sentenceCased
        case .state: "States"
        case .province: "Provinces"
        case .section: "Sections"
        case .dx: "DX"
        // A member party names its own members ("Bumblebees"); the fallback
        // is never reached by a bundled party, since the class only counts
        // where a member exchange exists.
        case .member: party.memberExchange?.memberPlural ?? "Members"
        case .callsign: "Callsigns"
        case .grid: "Grids"
        case .club: "Club stations"
        }
    }

    /// Counties by member contest, then by state. A single-state party that
    /// combines nothing comes back as one unnamed, single-state group, which
    /// draws exactly the grid it always has.
    private func countyGroups(
        _ roster: MultiplierRoster.ClassRoster, party: PartyDefinition, worked: Set<String>
    ) -> some View {
        let byAbbr = Dictionary(
            roster.entries.map { ($0.token, $0) }, uniquingKeysWith: { first, _ in first }
        )
        return ForEach(CountyGrouping.groups(for: party, members: members)) { group in
            VStack(alignment: .leading, spacing: 3) {
                if let name = group.partyName {
                    heading(name, worked: worked, of: group.counties, weight: .bold)
                        .padding(.top, 2)
                }
                ForEach(group.states) { state in
                    // A single-state group is already named by the heading
                    // above it — "Delaware QSO Party" then "DE 1/3" is the
                    // same fact twice — and for an ordinary party the
                    // "Counties 12/105" line above says it.
                    if !group.isSingleState {
                        heading(state.state, worked: worked, of: state.counties, weight: .semibold)
                            .padding(.leading, 4)
                    }
                    chips(
                        roster,
                        entries: state.counties.compactMap { byAbbr[$0.abbr] },
                        worked: worked
                    )
                }
            }
        }
    }

    private func heading(
        _ text: String, worked: Set<String>, of counties: [County], weight: Font.Weight
    ) -> some View {
        let hit = counties.filter { worked.contains($0.abbr) }.count
        return HStack(spacing: 4) {
            Text(text)
            Spacer(minLength: 4)
            Text("\(hit)/\(counties.count)")
                .monospacedDigit()
                .foregroundStyle(hit == counties.count ? .green : .secondary)
        }
        .font(.caption2.weight(weight))
        .foregroundStyle(.secondary)
    }

    /// One chip per multiplier. Where the party counts a multiplier more than
    /// once — per band, per mode — the chip carries a strip of blocks below
    /// it, one per band, filled as that band is worked. N1MM's Multipliers
    /// window in a 270pt column.
    private func chips(
        _ roster: MultiplierRoster.ClassRoster,
        entries: [MultiplierRoster.Entry],
        worked: Set<String>
    ) -> some View {
        chipGrid(classID: roster.multClass.rawValue, entries: entries,
                 columns: roster.columns, slots: roster.slots) { entry in
            // An award-tracking list holds no multiplier keys, so its
            // worked set is the one already derived from the log.
            roster.isMultClass
                ? MultiplierRoster.workedSlots(entry, in: roster, score: score)
                : (worked.contains(entry.token) ? [""] : [])
        }
    }

    /// The grid behind `chips`, for any checklist: `held` answers which of
    /// an entry's slots the log holds.
    private func chipGrid(
        classID: String,
        entries: [MultiplierRoster.Entry],
        columns: [MultiplierRoster.Column],
        slots: [MultiplierRoster.Slot],
        held heldSlots: @escaping (MultiplierRoster.Entry) -> Set<String>
    ) -> some View {
        let perBand = columns.count > 1
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: perBand ? 46 : 40), spacing: 3)], spacing: 3
        ) {
            ForEach(entries) { entry in
                let held = heldSlots(entry)
                let onAir = openStations(classID, entry.token)
                let help = chipHelp(entry, slots: slots, held: held)
                let chip = chipLabel(
                    entry.token, columns: perBand ? columns : [], held: held,
                    onAir: Set(onAir.map(\.scope)), fill: chipFill(held: held.count, of: slots.count))
                if let spotted, !onAir.isEmpty {
                    SpottedMultChip(mult: .init(classID: classID, value: entry.token), stations: onAir,
                                    band: currentBand, help: help, model: spotted) { chip }
                } else {
                    chip.help(help)
                }
            }
        }
    }

    /// What a chip draws. `onAir` is the slots a spotted station would fill:
    /// their blocks are red, N1MM's "available" colour.
    private func chipLabel(
        _ token: String,
        columns: [MultiplierRoster.Column],
        held: Set<String>,
        onAir: Set<String>,
        fill: Color
    ) -> some View {
        VStack(spacing: 1) {
            Text(token)
                .font(.system(size: 9, design: .monospaced).weight(onAir.isEmpty ? .medium : .bold))
                .foregroundStyle(onAir.isEmpty ? Color.primary : Color.red)
                .frame(maxWidth: .infinity)
            if !columns.isEmpty {
                HStack(spacing: 1) {
                    ForEach(columns) { column in
                        let hit = column.slots.filter { held.contains($0.scope) }.count
                        RoundedRectangle(cornerRadius: 1)
                            .fill(column.slots.contains { onAir.contains($0.scope) }
                                  ? Color.red : blockFill(hit: hit, of: column.slots.count))
                            .frame(height: 3)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.vertical, 2)
        .background(fill, in: RoundedRectangle(cornerRadius: 3))
    }

    // MARK: Needed multipliers on the air

    private func openStations(_ classID: String, _ value: String) -> [SpottedMultBoard.Station] {
        spotted?.board.open(classID, value, held: score.multiplierKeys) ?? []
    }

    private func spottedValues(_ classID: String) -> [String] {
        spotted?.board.openValues(classID, band: currentBand, held: score.multiplierKeys) ?? []
    }

    /// "3 spotted" in a list's heading, so a collapsed list still says it.
    @ViewBuilder
    private func spottedCount(_ classID: String) -> some View {
        let count = spottedValues(classID).count
        if count > 0 {
            Text("\(count) spotted")
                .monospacedDigit()
                .foregroundStyle(.red)
                .help("Multipliers you still need that somebody has spotted — ⌘G tunes to the next one")
        }
    }

    /// The most chips a list with no checklist draws: every country on the
    /// air in the first hour of ARRL DX is a list of its own.
    nonisolated static let spottedChipLimit = 40

    /// Spotted multipliers with no checklist to be marked in — countries,
    /// prefixes — as chips of their own, this band's first.
    @ViewBuilder
    private func spottedValueChips(_ classID: String, values: [String]) -> some View {
        if let spotted, !values.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 3)], spacing: 3) {
                ForEach(values.prefix(Self.spottedChipLimit), id: \.self) { value in
                    let onAir = openStations(classID, value)
                    SpottedMultChip(mult: .init(classID: classID, value: value), stations: onAir,
                                    band: currentBand, help: "", model: spotted) {
                        chipLabel(value, columns: [], held: [], onAir: Set(onAir.map(\.scope)),
                                  fill: chipFill(held: 0, of: 1))
                    }
                }
            }
            if values.count > Self.spottedChipLimit {
                Text("+\(values.count - Self.spottedChipLimit) more spotted")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Grey when nothing is worked, full green when every band is, and a
    /// half-tint in between — so a chip never reads "done" while multipliers
    /// remain on it, which is the whole failure of a worked-only list.
    private func chipFill(held: Int, of total: Int) -> Color {
        if held == 0 { return Color.gray.opacity(0.12) }
        return held >= total ? Color.green.opacity(0.35) : Color.green.opacity(0.16)
    }

    private func blockFill(hit: Int, of total: Int) -> Color {
        if hit == 0 { return Color.gray.opacity(0.25) }
        return hit >= total ? Color.green : Color.green.opacity(0.5)
    }

    private func chipHelp(
        _ entry: MultiplierRoster.Entry,
        slots: [MultiplierRoster.Slot],
        held: Set<String>
    ) -> String {
        var parts: [String] = []
        if let name = entry.name { parts.append(name) }
        if entry.granted {
            parts.append("credited by the rules — nothing to work")
        } else if slots.count > 1 {
            let needed = slots.filter { !held.contains($0.scope) }
            parts.append(needed.isEmpty
                ? "worked on every band"
                : "still needed: " + needed.map(\.scope).joined(separator: ", "))
        } else {
            parts.append(held.isEmpty ? "not yet worked" : "worked")
        }
        return parts.joined(separator: " — ")
    }

    // MARK: A contest that is its own exchange spec

    /// What scales the score and what is added to it, each line with whether
    /// this log claims it — Field Day's and Winter Field Day's checklists.
    /// Nothing for a contest with no score factors.
    @ViewBuilder
    private func contestFactorSection(_ board: ContestScoreboard) -> some View {
        if !board.factors.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                heading("SCORE FACTORS" + (board.categoryFactor.map { " — \($0)" } ?? ""))
                ForEach(board.factors) { factorLine($0) }
            }
        }
        if !board.bonuses.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                heading("BONUS — +\(board.bonusPoints)")
                ForEach(board.bonuses) { factorLine($0) }
            }
        }
    }

    private func factorLine(_ line: ContestScoreboard.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: line.claimed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(line.claimed ? .green : .secondary)
            Text(line.label)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(line.value).monospacedDigit()
        }
        .font(.callout)
        .foregroundStyle(line.claimed ? .primary : .secondary)
    }

    /// Every multiplier class the entrant's side counts: its count, the count
    /// by band or by mode where it counts that way, and the checklist —
    /// worked and still needed — where the class has one.
    private func contestMultiplierSection(_ board: ContestScoreboard) -> some View {
        let keys = board.classes.map { contestSectionKey(board, $0) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                heading("MULTIPLIERS — \(board.multiplierCount)")
                Spacer(minLength: 4)
                Button {
                    toggleAllSections(keys: keys)
                } label: {
                    Image(systemName: allCollapsed(keys: keys)
                          ? "chevron.down.square" : "chevron.up.square")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .help("Expand or collapse every multiplier list (⇧⌘M)")
                .shortcutHint("⇧⌘M")
            }
            if board.classes.isEmpty {
                Text("This entry counts no multipliers")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(board.classes) { section in
                contestClassSection(section, key: contestSectionKey(board, section))
            }
        }
    }

    private func contestSectionKey(_ board: ContestScoreboard, _ section: ContestScoreboard.ClassSection) -> String {
        "\(board.contestID).\(section.id)"
    }

    @ViewBuilder
    private func contestClassSection(_ section: ContestScoreboard.ClassSection, key: String) -> some View {
        let isCollapsed = settings.collapsedMultSections.contains(key)
        VStack(alignment: .leading, spacing: 3) {
            Button {
                toggleSection(key)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8))
                    Text(section.title + scopeSuffix(section.scope))
                    Spacer(minLength: 4)
                    spottedCount(section.id)
                    Text(Self.contestCounts(section))
                        .monospacedDigit()
                        .foregroundStyle(
                            !section.entries.isEmpty && section.workedListed == section.entries.count
                                ? .green : .secondary
                        )
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                if !section.breakdown.isEmpty {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 58), spacing: 6, alignment: .leading)],
                        alignment: .leading, spacing: 2
                    ) {
                        ForEach(section.breakdown) { cell in
                            HStack(spacing: 3) {
                                Text(cell.label).foregroundStyle(.secondary)
                                Text("\(cell.count)").fontWeight(.semibold)
                            }
                        }
                    }
                    .font(.caption.monospacedDigit())
                }
                if !section.entries.isEmpty {
                    chipGrid(classID: section.id, entries: section.entries,
                             columns: section.columns, slots: section.slots) {
                        section.heldSlots($0)
                    }
                }
                let listed = Set(section.entries.map(\.token))
                spottedValueChips(section.id, values: spottedValues(section.id).filter { !listed.contains($0) })
                // Values with no checklist to sit in — every DXCC entity
                // worked, where the class has no finite list.
                if !section.unlisted.isEmpty {
                    Text(section.unlisted.joined(separator: " "))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
    }

    /// `12/83` against a checklist — then the multipliers held where a value
    /// counts more than once — or the bare count where there is no list.
    nonisolated static func contestCounts(_ section: ContestScoreboard.ClassSection) -> String {
        guard !section.entries.isEmpty else {
            return section.slots.count > 1 ? "\(section.worked) · \(section.count)" : "\(section.count)"
        }
        let head = "\(section.workedListed)/\(section.entries.count)"
        return section.slots.count > 1 ? "\(head) · \(section.count)" : head
    }

    private func allCollapsed(keys: [String]) -> Bool {
        !keys.isEmpty && keys.allSatisfy(settings.collapsedMultSections.contains)
    }

    private func toggleAllSections(keys: [String]) {
        if allCollapsed(keys: keys) {
            settings.collapsedMultSections.subtract(keys)
        } else {
            settings.collapsedMultSections.formUnion(keys)
        }
    }

    @ViewBuilder
    private func oneByOneSection(_ party: PartyDefinition) -> some View {
        if let config = party.oneByOne {
            let progress = OneByOneTracker.progress(calls: log.qsos.map(\.call), config: config)
            VStack(alignment: .leading, spacing: 6) {
                Text("1×1 WORDS")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(progress, id: \.word) { wordProgress in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 1.5) {
                            ForEach(Array(wordProgress.word.enumerated()), id: \.offset) { i, letter in
                                Text(String(letter))
                                    .font(.system(size: 10, design: .monospaced).weight(.bold))
                                    .frame(width: 13, height: 15)
                                    .background(
                                        wordProgress.assignments[i] != nil
                                            ? Color.green.opacity(0.4)
                                            : Color.gray.opacity(0.15),
                                        in: RoundedRectangle(cornerRadius: 2)
                                    )
                                    .help(wordProgress.assignments[i] ?? "needed")
                            }
                            if wordProgress.complete {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }
            }
        }
    }
}
