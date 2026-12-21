import SwiftUI

/// The log window's one seam for the RTTY pane (design 2026-12-09, "What the
/// operator sees"): directly above the entry row, there while the radio is
/// in RTTY and nothing otherwise. It also does the pane's wiring — the store
/// follows the radio from here — so `MainView` adds a single view and no
/// `onChange` of its own.
///
/// It reads the store's status, the radio, the log, the flow and the spots;
/// the lines, the calls heard and the tuning display are read by the pane's
/// own child views, so a new line re-renders the pane alone, never the entry
/// row.
struct RTTYPaneSlot: View {
    let store: RTTYStore
    let radio: RadioController
    let document: LogDocument
    let flow: EntryFlow
    let spotStore: SpotStore
    /// The digital tuning tolerance: a QSY further than this from where the
    /// calls were heard empties the row.
    let qsyToleranceHz: Int
    /// The device the radio's transmit audio goes out on: the receive audio
    /// is never played there (`RTTYStore.radioOutputUID`).
    var radioOutputUID: String? = nil
    /// The band map's verdict on a call, at the frequency the pane is on.
    let status: (String) -> SpotStatus
    /// The entry row's context, for an offer made from what was heard.
    var context: () -> EntryFlow.Context = { EntryFlow.Context() }
    /// A call clicked, in the text or the row: what ⇧⌘Return does.
    var onTakeCall: (String) -> Void = { _ in }

    private var isShown: Bool { store.status != .hidden }

    var body: some View {
        entryWired
            .onChange(of: superCheckKey) { if isShown { store.callLists.superCheck = superCheckCalls } }
            .onChange(of: callHistoryKey) { if isShown { store.callLists.callHistory = callHistoryCalls } }
            .onChange(of: logKey) { if isShown { store.callLists.log = logCalls } }
            .onChange(of: spotKey) { if isShown { store.callLists.spots = spotCalls } }
            .onChange(of: document.log.station.callsign) { if isShown { store.callLists.myCall = myCall } }
            .onChange(of: document.log.partyID) { refreshAllLists() }
    }

    /// The pane's reach into the entry row: the ghost call, the offered
    /// exchange, and a logged call leaving the row. Never writes the call
    /// field — only a key or a click does (design, anti-goals).
    private var entryWired: some View {
        radioWired
            .onChange(of: ghostKey) { refreshGhost() }
            .onChange(of: store.latestHeardLine) { offerFromTheAir() }
            // A contact logged — not the pane appearing, which moves the key
            // from -1 to the log's count.
            .onChange(of: logKey) { old, new in
                if isShown, old >= 0, new > old, let call = document.log.qsos.last?.call {
                    store.contactLogged(call)
                }
            }
    }

    /// Everything the ghost depends on, as one value to watch: the calls
    /// heard and their verdicts, the mode, the transmitter, the clock.
    private struct GhostKey: Equatable {
        var shown: Bool
        var heard: [RTTYHeardCall]
        var verdicts: [SpotStatus]
        var running: Bool
        var transmitting: Bool
        var endedAt: Date?
        var tick: Int
        var kHz: Int?
    }

    private var ghostKey: GhostKey {
        GhostKey(shown: isShown, heard: store.heard, verdicts: isShown ? store.heard.map { status($0.call) } : [],
                 running: document.log.operatingMode == .run, transmitting: store.isTransmitting,
                 endedAt: store.transmissionEndedAt, tick: store.clockTick,
                 kHz: radio.radioState?.frequencyHz)
    }

    private func refreshGhost() {
        guard isShown else {
            flow.updateHeardFrame(nil, atKHz: nil)
            return
        }
        let best = store.ghost(status: status, running: document.log.operatingMode == .run)
        flow.updateHeardFrame(best, atKHz: radio.radioState.map { Double($0.frequencyHz) / 1000 })
    }

    /// The newest transmission heard, read for the station in the call
    /// field and offered in its exchange fields.
    private func offerFromTheAir() {
        guard isShown, let line = store.latestHeardLine, !line.isOwn else { return }
        guard let words = RTTYOfferWords.words(in: line.text, call: flow.entry.callNormalized,
                                               otherCalls: Set(store.heard.map(\.call))) else { return }
        flow.offerHeardExchange(words, context())
    }

    /// A word clicked in the text: a call heard is taken, as ⇧⌘Return takes
    /// it; any other word is offered to the exchange field it fits.
    private func wordClicked(_ word: String) {
        switch Self.click(on: word, heard: store.heard.map(\.call)) {
        case .take(let call): onTakeCall(call)
        case .offer(let word): flow.offerHeardExchange([word], clicked: true, context())
        }
    }

    enum Click: Equatable {
        case take(String)
        case offer(String)
    }

    /// What a click on `word` does: a call in the row of calls heard is
    /// taken; anything else is offered (and does nothing where it fits no
    /// field).
    static func click(on word: String, heard: [String]) -> Click {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return heard.contains(word) ? .take(word) : .offer(word)
    }

    /// The pane, following the radio — split from the lists' wiring for the
    /// type-checker's budget.
    private var radioWired: some View {
        VStack(spacing: 0) {
            if isShown {
                RTTYPane(store: store, radio: radio, status: status,
                         onWord: wordClicked, onCall: onTakeCall)
                Divider()
            }
        }
        .onAppear(perform: follow)
        .onChange(of: radioOutputUID) { store.radioOutputUID = radioOutputUID }
        .onChange(of: radio.rttyPaneShows) { follow() }
        .onChange(of: radio.isConnected) { follow() }
        // A reconnect brings a new driver: its stream, not the old one's.
        .onChange(of: sourceKey) { follow() }
        // The receive device chosen or cleared: the reason the pane shows.
        .onChange(of: radio.rttyReceiveUnreadyReason) { follow() }
        .onChange(of: isShown) { refreshAllLists() }
        .onChange(of: radio.isTransmitting) { store.setTransmitting(radio.isTransmitting) }
        // Measured on the dial: the shown number changing meaning is no QSY.
        .onChange(of: radio.reportedFrequencyHz) {
            store.tuned(toHz: radio.reportedFrequencyHz, toleranceHz: qsyToleranceHz)
        }
    }

    private var sourceKey: AnyHashable? {
        radio.rttyReceiveSource?.key
    }

    /// The store follows the radio: the pane shows, the stream starts or
    /// stops, and why is logged.
    private func follow() {
        store.radioOutputUID = radioOutputUID
        let shows = radio.rttyPaneShows
        let source = shows ? radio.rttyReceiveSource : nil
        store.update(showing: shows, source: source,
                     reason: shows ? radio.rttyReceiveUnreadyReason : radio.rttyPaneHiddenReason)
        store.setTransmitting(radio.isTransmitting)
        store.tuned(toHz: radio.reportedFrequencyHz, toleranceHz: qsyToleranceHz)
        refreshAllLists()
    }

    // MARK: The call finder's lists

    private var myCall: String { document.log.station.callsign.uppercased() }

    /// Cheap stand-ins for the two big lists, so they are rebuilt only when
    /// they change — never per contact or per spot.
    private var superCheckKey: String? {
        guard isShown, let database = flow.scpDatabase else { return nil }
        return "\(database.release ?? "")|\(database.recordCount)"
    }

    private var callHistoryKey: String? {
        guard isShown, let index = flow.callHistoryIndex, index.partyID == document.log.partyID else { return nil }
        return "\(index.partyID)|\(index.parsed.entriesByCall.count)"
    }

    /// The log and the spots are read only while the pane shows.
    private var logKey: Int { isShown ? document.log.qsos.count : -1 }
    private var spotKey: [String] { isShown ? spotStore.all.map(\.call) : [] }

    private var superCheckCalls: Set<String> { Set(flow.scpDatabase?.calls ?? []) }

    private var callHistoryCalls: Set<String> {
        guard let index = flow.callHistoryIndex, index.partyID == document.log.partyID else { return [] }
        return Set(index.parsed.entriesByCall.keys.map { $0.uppercased() })
    }

    private var logCalls: Set<String> { Set(document.log.qsos.map { $0.call.uppercased() }) }

    private var spotCalls: Set<String> { Set(spotStore.all.map { $0.call.uppercased() }) }

    private func refreshAllLists() {
        guard isShown else { return }
        store.callLists = RTTYCallLists(
            myCall: myCall,
            cqWord: flow.standaloneContest?.cqLabel ?? flow.party?.cqLabel,
            superCheck: superCheckCalls,
            callHistory: callHistoryCalls,
            log: logCalls,
            spots: spotCalls
        )
    }
}

/// The pane itself: the tuning header, the text, and the calls heard. No
/// control that takes the keyboard: the keys on the calls heard are the log
/// window's (⇧⌘↑ ⇧⌘↓ ⇧⌘Return), and a click on a word or a call acts
/// without moving the focus from the entry row.
struct RTTYPane: View {
    let store: RTTYStore
    let radio: RadioController
    let status: (String) -> SpotStatus
    /// A word clicked in the text.
    var onWord: (String) -> Void = { _ in }
    /// A call clicked in the row of calls heard.
    var onCall: (String) -> Void = { _ in }

    /// Characters decoded with less confidence than this are dimmed.
    static let dimBelow: Float = 0.5
    /// The text's height when the window has room; it gives way to the log
    /// table's floor when the window is at its smallest.
    static let textHeight: CGFloat = 96

    /// The wide strip, where the radio states its passband.
    private var passbandStrip: RTTYPassbandView? {
        guard store.hasTuning, let passband = store.passband else { return nil }
        return RTTYPassbandView(levels: store.passbandLevels, signals: store.signals, tones: store.tones,
                                passband: passband, runsUp: Self.runsUp(radio.rttyMarkRelation)) { [store, radio] hz in
            if case .tuned = radio.jumpRTTY(toAudioHz: hz, signals: store.signals, tones: store.tones) {
                store.passbandMoved()
            }
        }
    }

    /// Whether the wide strip draws low audio on the left: it draws up the
    /// band to the right, so on lower sideband the audio is drawn reversed.
    /// Upper sideband's way where the radio does not say.
    static func runsUp(_ relation: RTTYDialRelation?) -> Bool {
        relation.flatMap(RadioController.audioRunsUp) ?? true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // A radio with wide audio and no panadapter: the whole of what
            // it passes, to tune by — in the header's own row where the
            // window is wide enough for it, in a row of its own where not.
            if let strip = passbandStrip {
                ViewThatFits(in: .horizontal) {
                    RTTYPaneHeader(store: store, radio: radio, inlineStrip: strip)
                    VStack(alignment: .leading, spacing: 4) {
                        RTTYPaneHeader(store: store, radio: radio)
                        strip
                            .frame(height: RTTYPassbandView.height)
                            .help(RTTYPassbandView.helpText)
                    }
                }
            } else {
                RTTYPaneHeader(store: store, radio: radio)
            }
            RTTYTextView(store: store, status: status, onWord: onWord)
                .frame(minHeight: 0, idealHeight: Self.textHeight, maxHeight: Self.textHeight)
            RTTYHeardRow(store: store, status: status, onCall: onCall)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

// MARK: The header

/// The mark, the mode, the tuning display with its two markers, and the
/// badge — "On tune", "Receiving", or why nothing is being decoded.
struct RTTYPaneHeader: View {
    let store: RTTYStore
    let radio: RadioController
    /// The whole passband, drawn in this row between the mode and the
    /// tuning display — where the pane found the row wide enough for it.
    var inlineStrip: RTTYPassbandView?

    var body: some View {
        HStack(spacing: 8) {
            Text(Self.frequencyText(radio.radioState?.frequencyHz))
                .monospacedDigit()
                .lineLimit(1)
                .help("The mark — the frequency logged and spotted in RTTY")
            Text("RTTY")
                .foregroundStyle(.secondary)
            if let inlineStrip {
                inlineStrip
                    .frame(minWidth: RTTYPassbandView.inlineMinWidth, idealWidth: RTTYPassbandView.inlineMinWidth,
                           maxWidth: .infinity)
                    .frame(height: RTTYPassbandView.inlineHeight)
                    .help(RTTYPassbandView.helpText)
            } else {
                Spacer(minLength: 8)
            }
            // A radio's own modem hands over text and no audio: no tuning.
            if store.hasTuning {
                RTTYTuningView(spectrum: store.spectrum, tones: store.tones)
                    .frame(width: 120, height: 18)
                    .help("Receive audio around the tones; the markers are mark and space")
            }
            if store.hasTuning, store.status == .receiving, let offset = Self.offsetText(store) {
                Text(offset)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("How far the signal is from the markers")
            }
            if store.hasTuning { monitorButton }
            badge
        }
        .font(.callout)
    }

    /// The receive audio on this Mac's own output, or not (⇧⌘H). It never
    /// takes the keyboard from the entry row.
    private var monitorButton: some View {
        Button {
            store.toggleMonitor()
        } label: {
            Image(systemName: Self.monitorSymbol(store.monitor))
                .foregroundStyle(Self.monitorIsRefused(store.monitor) ? Color.orange : Color.secondary)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(Self.monitorHelp(store.monitor))
        .accessibilityLabel("Hear receive audio on this Mac")
        .accessibilityValue(Self.monitorValue(store.monitor))
        .shortcutHint("⇧⌘H")
    }

    static func monitorSymbol(_ monitor: RTTYStore.Monitor) -> String {
        switch monitor {
        case .off: "speaker.slash"
        case .on: "speaker.wave.2.fill"
        case .unavailable: "speaker.badge.exclamationmark"
        }
    }

    static func monitorIsRefused(_ monitor: RTTYStore.Monitor) -> Bool {
        if case .unavailable = monitor { return true }
        return false
    }

    static func monitorValue(_ monitor: RTTYStore.Monitor) -> String {
        switch monitor {
        case .off: "Off"
        case .on: "On"
        case .unavailable(let reason): reason
        }
    }

    /// The button's help: what it does while off or on, why not while it
    /// cannot play.
    static func monitorHelp(_ monitor: RTTYStore.Monitor) -> String {
        switch monitor {
        case .off: "Hear the radio's receive audio on this Mac's speakers (⇧⌘H)"
        case .on: "The radio's receive audio is playing on this Mac's sound output — set how loud with the Mac's volume (⇧⌘H turns it off)"
        case .unavailable(let reason): "\(reason) (⇧⌘H turns it off)"
        }
    }

    @ViewBuilder private var badge: some View {
        switch store.status {
        case .hidden:
            EmptyView()
        case .receiving:
            if store.isOnTune {
                Text("On tune").foregroundStyle(.green)
            } else {
                Text("Receiving").foregroundStyle(.secondary)
            }
        case .notReady(let reason):
            Label(reason, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(reason)
        }
    }

    /// kHz to two places, as the radio bar shows it; a dash with none.
    static func frequencyText(_ hz: Int?) -> String {
        guard let hz else { return "—" }
        return String(format: "%.2f", Double(hz) / 1000)
    }

    /// The tuning error while a signal is there; nil while the squelch is
    /// shut, when the number means nothing.
    @MainActor static func offsetText(_ store: RTTYStore) -> String? {
        guard store.isSquelchOpen else { return nil }
        return String(format: "%+.0f Hz", store.offsetHz)
    }
}

/// The audio around the two tones, relative to its own peak, with the mark
/// and space markers.
struct RTTYTuningView: View {
    let spectrum: [Float]
    let tones: RTTYTones

    /// The range drawn below the peak.
    static let rangeDB: Float = 40

    var body: some View {
        Canvas { context, size in
            let n = spectrum.count
            guard n > 0 else { return }
            let width = size.width / CGFloat(n)
            let peak = spectrum.max() ?? 0
            for (i, level) in spectrum.enumerated() {
                let fraction = CGFloat(max(0, min(1, (level - (peak - Self.rangeDB)) / Self.rangeDB)))
                let height = fraction * size.height
                let bar = CGRect(x: CGFloat(i) * width, y: size.height - height,
                                 width: max(1, width - 1), height: height)
                context.fill(Path(bar), with: .color(.secondary))
            }
            for hz in [tones.mark, tones.space] {
                let bin = RTTYMultiReceiver.spectrumBin(of: hz, bins: n, tones: tones)
                let x = (CGFloat(bin) + 0.5) * width
                var marker = Path()
                marker.move(to: CGPoint(x: x, y: 0))
                marker.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(marker, with: .color(.accentColor), lineWidth: 1)
            }
        }
        .accessibilityLabel("Tuning display")
    }
}

/// The whole receive passband, up the band to the right: the audio relative
/// to its own peak, the mark and space markers where the decoder listens,
/// and a bracket over each RTTY signal found. A click retunes the radio so
/// what was clicked sits on the markers (the found signal there, if one is);
/// ⌥⌘↑ / ⌥⌘↓ step through the found signals from the keyboard.
struct RTTYPassbandView: View {
    let levels: [Float]
    let signals: [RTTYPassbandSignal]
    let tones: RTTYTones
    let passband: ClosedRange<Double>
    /// Low audio on the left (upper sideband); false draws it reversed.
    var runsUp = true
    var onPick: (Double) -> Void = { _ in }

    static let height: CGFloat = 30
    /// In the header's row: its height there, and the least width worth
    /// drawing 3 kHz in — narrower than this and it takes a row of its own.
    static let inlineHeight: CGFloat = 22
    static let inlineMinWidth: CGFloat = 360
    /// The passband's floor is drawn this far above the bottom, and a
    /// signal this far over the floor reaches the top (a stronger one
    /// raises the top with it): noise is a low line, signals stand on it.
    static let floorMarginDB: Float = 3
    static let fullScaleDB: Float = 25

    /// The levels drawn at the bottom and the top of the strip.
    static func scale(for levels: [Float]) -> (bottom: Float, top: Float) {
        guard !levels.isEmpty else { return (0, 1) }
        let floor = levels.sorted()[levels.count / 2]
        return (floor - floorMarginDB, max(levels.max() ?? floor, floor + fullScaleDB))
    }
    /// The band along the top that holds the signals' brackets.
    static let bracketBand: CGFloat = 6
    static let helpText = "Everything the radio hears. A bracket marks an RTTY signal: click it, or press ⌥⌘↑ / ⌥⌘↓ "
        + "for the next one up or down the band, and the radio retunes so it sits on the markers. "
        + "⇧⌘T takes the nearest. Your transmit frequency moves with the radio."

    /// Where `hz` of audio is drawn, 0 at the left edge and 1 at the right.
    static func fraction(of hz: Double, passband: ClosedRange<Double>, runsUp: Bool) -> Double {
        let position = RTTYPassbandScope.position(of: hz, in: passband)
        return runsUp ? position : 1 - position
    }

    /// The audio frequency drawn at `fraction` across the strip.
    static func hz(at fraction: Double, passband: ClosedRange<Double>, runsUp: Bool) -> Double {
        RTTYPassbandScope.hz(at: runsUp ? fraction : 1 - fraction, in: passband)
    }

    /// "3 RTTY signals", for VoiceOver.
    static func accessibilityValue(_ signals: [RTTYPassbandSignal]) -> String {
        switch signals.count {
        case 0: "No RTTY signal found"
        case 1: "1 RTTY signal found"
        default: "\(signals.count) RTTY signals found"
        }
    }

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                draw(&context, size)
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                guard geometry.size.width > 0 else { return }
                onPick(Self.hz(at: Double(point.x / geometry.size.width), passband: passband, runsUp: runsUp))
            }
        }
        .background(Color.secondary.opacity(0.08))
        .accessibilityElement()
        .accessibilityLabel("Receive passband")
        .accessibilityValue(Self.accessibilityValue(signals))
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        func x(_ hz: Double) -> CGFloat {
            CGFloat(Self.fraction(of: hz, passband: passband, runsUp: runsUp)) * size.width
        }
        let n = levels.count
        if n > 0 {
            let width = size.width / CGFloat(n)
            let (bottom, top) = Self.scale(for: levels)
            let room = size.height - Self.bracketBand
            for (i, level) in levels.enumerated() {
                let share = CGFloat(max(0, min(1, (level - bottom) / (top - bottom))))
                let column = runsUp ? i : n - 1 - i
                let bar = CGRect(x: CGFloat(column) * width, y: size.height - share * room,
                                 width: max(1, width), height: share * room)
                context.fill(Path(bar), with: .color(.secondary))
            }
        }
        for hz in [tones.mark, tones.space] {
            var marker = Path()
            marker.move(to: CGPoint(x: x(hz), y: 0))
            marker.addLine(to: CGPoint(x: x(hz), y: size.height))
            context.stroke(marker, with: .color(.accentColor), lineWidth: 1)
        }
        let half = abs(tones.space - tones.mark) / 2
        for signal in signals {
            let a = x(signal.centreHz - half), b = x(signal.centreHz + half)
            var bracket = Path()
            bracket.move(to: CGPoint(x: min(a, b), y: Self.bracketBand))
            bracket.addLine(to: CGPoint(x: min(a, b), y: 1.5))
            bracket.addLine(to: CGPoint(x: max(a, b), y: 1.5))
            bracket.addLine(to: CGPoint(x: max(a, b), y: Self.bracketBand))
            context.stroke(bracket, with: .color(.green), lineWidth: 1.5)
        }
    }
}

// MARK: The text

/// Each transmission heard, a line with its time; this station's own in its
/// own colour behind a `›`. Uncertain characters are dimmed; calls heard are
/// in the band map's colours.
struct RTTYTextView: View {
    let store: RTTYStore
    let status: (String) -> SpotStatus
    /// A word of a line heard, clicked.
    var onWord: (String) -> Void = { _ in }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// The lines shown — held while a call heard is selected
    /// (`RTTYStore.shownLines`), so nothing scrolls under the selection.
    var body: some View {
        let colours = Dictionary(store.heard.map { ($0.call, status($0.call)) },
                                 uniquingKeysWith: { first, _ in first })
        let lines = store.shownLines
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        lineView(line, colours: colours)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                }
            }
            .font(.system(.body, design: .monospaced))
            .onChange(of: lines.last?.characters.count) {
                if let last = lines.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: lines.last?.id) {
                if let last = lines.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
    }

    /// This station's own line as one text; a line heard as its words, each
    /// clickable, flowing as the text would.
    @ViewBuilder
    private func lineView(_ line: RTTYLine, colours: [String: SpotStatus]) -> some View {
        let time = Self.timeFormatter.string(from: line.time)
        if line.isOwn {
            Text(Self.attributed(line, calls: colours, time: time))
        } else {
            FlowLayout(horizontalSpacing: 0, verticalSpacing: 0) {
                Text(Self.timePrefix(time))
                ForEach(Self.words(line, calls: colours), id: \.index) { word in
                    Text(word.text)
                        .contentShape(Rectangle())
                        .onTapGesture { onWord(word.word) }
                }
            }
        }
    }

    /// One word of a line heard, as drawn — with the space after it — and
    /// as a click hands it on.
    struct Word: Equatable {
        let index: Int
        let word: String
        let text: AttributedString
    }

    /// The words of a line heard, drawn exactly as `attributed` draws the
    /// line after its time: put back together they are that text.
    static func words(_ line: RTTYLine, calls: [String: SpotStatus]) -> [Word] {
        let body = attributed(line, calls: calls, time: "")
        let prefix = timePrefix("").characters.count
        let characters = Array(body.characters)
        var words: [Word] = []
        var start = prefix
        while start < characters.count {
            var end = start
            while end < characters.count, !characters[end].isWhitespace { end += 1 }
            var next = end
            while next < characters.count, characters[next].isWhitespace { next += 1 }
            let from = body.index(body.startIndex, offsetByCharacters: start)
            let to = body.index(body.startIndex, offsetByCharacters: next)
            words.append(Word(index: words.count, word: String(characters[start..<end]),
                              text: AttributedString(body[from..<to])))
            start = next
        }
        return words
    }

    /// The time in front of a line, in its colour.
    static func timePrefix(_ time: String) -> AttributedString {
        var result = AttributedString(time + "  ")
        result.foregroundColor = .secondary
        return result
    }

    /// One line as drawn: the time, then the text — line breaks inside a
    /// transmission shown as spaces — with dimmed characters and coloured
    /// calls.
    static func attributed(_ line: RTTYLine, calls: [String: SpotStatus], time: String) -> AttributedString {
        var result = timePrefix(time)
        if line.isOwn {
            var own = AttributedString("› " + Self.flattened(line.text))
            own.foregroundColor = .accentColor
            result += own
            return result
        }
        var characters = line.characters.map { c -> RTTYCharacter in
            var c = c
            if c.character.isNewline { c.character = " " }
            return c
        }
        while characters.first?.character == " " { characters.removeFirst() }
        let colours = wordColours(characters.map(\.character), calls: calls)
        for (i, c) in characters.enumerated() {
            var piece = AttributedString(String(c.character))
            if let status = colours[i] {
                piece.foregroundColor = status.color
            } else if c.confidence < dimBelow {
                piece.foregroundColor = .secondary
            }
            result += piece
        }
        return result
    }

    static var dimBelow: Float { RTTYPane.dimBelow }

    /// For each character inside a word that is a call heard, that call's
    /// status.
    static func wordColours(_ characters: [Character], calls: [String: SpotStatus]) -> [Int: SpotStatus] {
        var colours: [Int: SpotStatus] = [:]
        var start: Int?
        for i in 0...characters.count {
            let isSpace = i == characters.count || characters[i].isWhitespace
            if !isSpace, start == nil { start = i }
            if isSpace, let s = start {
                let word = String(characters[s..<i]).uppercased()
                if let status = calls[word] { for k in s..<i { colours[k] = status } }
                start = nil
            }
        }
        return colours
    }

    private static func flattened(_ text: String) -> String {
        text.map { $0.isNewline ? " " : $0 }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: The calls heard

/// The last ten calls recognised, newest first, in the band map's colours.
/// A call on no list carries a mark saying so.
struct RTTYHeardRow: View {
    let store: RTTYStore
    let status: (String) -> SpotStatus
    /// A call clicked: what ⇧⌘Return does.
    var onCall: (String) -> Void = { _ in }

    /// Drawn after a call that only its shape and context recognised.
    static let unlistedMark = "?"
    /// The keys, at the row's end.
    static let keysHint = "⇧⌘↑ ⇧⌘↓ move · ⇧⌘Return take"

    var body: some View {
        HStack(spacing: 8) {
            Text("Calls heard")
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if store.heard.isEmpty {
                        Text("none yet").foregroundStyle(.tertiary)
                    }
                    ForEach(store.heard, id: \.call) { heard in
                        call(heard)
                    }
                }
            }
            Text(Self.keysHint)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .layoutPriority(-1)
        }
        .font(.callout)
    }

    /// One call: its band-map colour, framed while selected; a click takes it.
    private func call(_ heard: RTTYHeardCall) -> some View {
        let selected = store.selectedCall == heard.call
        return Text(heard.isListed ? heard.call : heard.call + Self.unlistedMark)
            .monospaced()
            .foregroundStyle(status(heard.call).color)
            .padding(.horizontal, 3)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onCall(heard.call) }
            .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            .help(heard.isListed
                  ? "On a list: super check partial, call history, the log or spots — click or ⇧⌘Return to take it"
                  : "On no list — recognised by its shape and where it was sent — click or ⇧⌘Return to take it")
    }
}
