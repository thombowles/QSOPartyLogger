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
    /// The band map's verdict on a call, at the frequency the pane is on.
    let status: (String) -> SpotStatus

    private var isShown: Bool { store.status != .hidden }

    var body: some View {
        radioWired
            .onChange(of: superCheckKey) { if isShown { store.callLists.superCheck = superCheckCalls } }
            .onChange(of: callHistoryKey) { if isShown { store.callLists.callHistory = callHistoryCalls } }
            .onChange(of: logKey) { if isShown { store.callLists.log = logCalls } }
            .onChange(of: spotKey) { if isShown { store.callLists.spots = spotCalls } }
            .onChange(of: document.log.station.callsign) { if isShown { store.callLists.myCall = myCall } }
            .onChange(of: document.log.partyID) { refreshAllLists() }
    }

    /// The pane, following the radio — split from the lists' wiring for the
    /// type-checker's budget.
    private var radioWired: some View {
        VStack(spacing: 0) {
            if isShown {
                RTTYPane(store: store, radio: radio, status: status)
                Divider()
            }
        }
        .onAppear(perform: follow)
        .onChange(of: radio.rttyPaneShows) { follow() }
        .onChange(of: radio.isConnected) { follow() }
        // A reconnect brings a new driver: its stream, not the old one's.
        .onChange(of: sourceKey) { follow() }
        .onChange(of: isShown) { refreshAllLists() }
        .onChange(of: radio.isTransmitting) { store.setTransmitting(radio.isTransmitting) }
        // Measured on the dial: the shown number changing meaning is no QSY.
        .onChange(of: radio.reportedFrequencyHz) {
            store.tuned(toHz: radio.reportedFrequencyHz, toleranceHz: qsyToleranceHz)
        }
    }

    private var sourceKey: ObjectIdentifier? {
        radio.receiveAudioSource.map { ObjectIdentifier($0) }
    }

    /// The store follows the radio: the pane shows, the stream starts or
    /// stops, and why is logged.
    private func follow() {
        let shows = radio.rttyPaneShows
        let source = shows ? radio.receiveAudioSource : nil
        store.update(showing: shows, radio: source,
                     reason: shows ? nil : radio.rttyPaneHiddenReason)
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
/// control of its own — the keys on the calls heard come with them.
struct RTTYPane: View {
    let store: RTTYStore
    let radio: RadioController
    let status: (String) -> SpotStatus

    /// Characters decoded with less confidence than this are dimmed.
    static let dimBelow: Float = 0.5
    /// The text's height when the window has room; it gives way to the log
    /// table's floor when the window is at its smallest.
    static let textHeight: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RTTYPaneHeader(store: store, radio: radio)
            RTTYTextView(store: store, status: status)
                .frame(minHeight: 0, idealHeight: Self.textHeight, maxHeight: Self.textHeight)
            RTTYHeardRow(store: store, status: status)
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

    var body: some View {
        HStack(spacing: 8) {
            Text(Self.frequencyText(radio.radioState?.frequencyHz))
                .monospacedDigit()
                .lineLimit(1)
                .help("The mark — the frequency logged and spotted in RTTY")
            Text("RTTY")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            RTTYTuningView(spectrum: store.spectrum, tones: store.tones)
                .frame(width: 120, height: 18)
                .help("Receive audio around the tones; the markers are mark and space")
            if store.status == .receiving, let offset = Self.offsetText(store) {
                Text(offset)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("How far the signal is from the markers")
            }
            badge
        }
        .font(.callout)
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

// MARK: The text

/// Each transmission heard, a line with its time; this station's own in its
/// own colour behind a `›`. Uncertain characters are dimmed; calls heard are
/// in the band map's colours.
struct RTTYTextView: View {
    let store: RTTYStore
    let status: (String) -> SpotStatus

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    var body: some View {
        let colours = Dictionary(store.heard.map { ($0.call, status($0.call)) },
                                 uniquingKeysWith: { first, _ in first })
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(store.lines) { line in
                        Text(Self.attributed(line, calls: colours,
                                             time: Self.timeFormatter.string(from: line.time)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                }
            }
            .font(.system(.body, design: .monospaced))
            .onChange(of: store.lines.last?.characters.count) {
                if let last = store.lines.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: store.lines.last?.id) {
                if let last = store.lines.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
    }

    /// One line as drawn: the time, then the text — line breaks inside a
    /// transmission shown as spaces — with dimmed characters and coloured
    /// calls.
    static func attributed(_ line: RTTYLine, calls: [String: SpotStatus], time: String) -> AttributedString {
        var result = AttributedString(time + "  ")
        result.foregroundColor = .secondary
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

    /// Drawn after a call that only its shape and context recognised.
    static let unlistedMark = "?"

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
                        Text(heard.isListed ? heard.call : heard.call + Self.unlistedMark)
                            .monospaced()
                            .foregroundStyle(status(heard.call).color)
                            .help(heard.isListed
                                  ? "On a list: super check partial, call history, the log or spots"
                                  : "On no list — recognised by its shape and where it was sent")
                    }
                }
            }
        }
        .font(.callout)
    }
}
