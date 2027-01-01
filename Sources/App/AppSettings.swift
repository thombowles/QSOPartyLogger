import Foundation
import Observation

/// Machine-level preferences (radio wiring, messages, last profile) —
/// contest data lives in the document.
@Observable
final class AppSettings {
    @MainActor static let shared = AppSettings()

    private let defaults: UserDefaults

    /// Whether this settings object persists into `store`. Read-only, so the
    /// test bundle can prove `shared` was built on the redirected store —
    /// i.e. that nothing touched `AppSettings.shared` at app launch, before
    /// `TestBundleSetup` ran — without writing a byte anywhere.
    func isBacked(by store: UserDefaults) -> Bool { defaults === store }

    var radioID: String {
        didSet {
            defaults.set(radioID, forKey: "radioID")
            loadNetworkEndpoint()
        }
    }

    var portPath: String {
        didSet { defaults.set(portPath, forKey: "portPath") }
    }

    var baudRate: Int {
        didSet { defaults.set(baudRate, forKey: "baudRate") }
    }

    /// Network CAT (radios reached over TCP): host/IP and port — **the
    /// selected radio's own**. Each network radio keeps its pair
    /// (`networkEndpoints`), so switching between two of them is one pick in
    /// the radio bar rather than a retype of both fields. The two plain keys
    /// are still written, as the last pair in use.
    var tcpHost: String {
        didSet {
            defaults.set(tcpHost, forKey: "tcpHost")
            saveNetworkEndpoint()
        }
    }

    var tcpPort: Int {
        didSet {
            defaults.set(tcpPort, forKey: "tcpPort")
            saveNetworkEndpoint()
        }
    }

    // MARK: Host and port, per radio

    /// `[radioID: ["host": String, "port": Int]]`.
    private static let networkEndpointsKey = "networkEndpoints"

    /// Set while `radioID.didSet` is filling the two fields from a radio's
    /// saved pair, so that filling them is not mistaken for an edit.
    @ObservationIgnored private var isLoadingEndpoint = false

    private static func savedEndpoint(for radioID: String, in defaults: UserDefaults) -> (host: String, port: Int)? {
        guard let entry = defaults.dictionary(forKey: networkEndpointsKey)?[radioID] as? [String: Any],
              let host = entry["host"] as? String, let port = entry["port"] as? Int else { return nil }
        return (host, port)
    }

    private static func store(host: String, port: Int, for radioID: String, in defaults: UserDefaults) {
        var all = defaults.dictionary(forKey: networkEndpointsKey) ?? [:]
        all[radioID] = ["host": host, "port": port]
        defaults.set(all, forKey: networkEndpointsKey)
    }

    /// The pair a network radio starts on: its saved one, else what its
    /// descriptor offers. `nil` for a radio that is not reached over a network.
    private static func endpoint(for radioID: String, in defaults: UserDefaults) -> (host: String, port: Int)? {
        guard let descriptor = RadioRegistry.descriptor(id: radioID),
              let defaultPort = descriptor.defaultNetworkPort else { return nil }
        let saved = savedEndpoint(for: radioID, in: defaults)
        return (saved?.host ?? descriptor.defaultHost ?? "", saved?.port ?? Int(defaultPort))
    }

    /// Once: the single pair every network radio used to share becomes the
    /// selected radio's — or, with a serial radio selected, the first network
    /// radio's, which is the only one it can have been typed for. Marked done
    /// even with nothing to move, so a pair written later is never mistaken
    /// for an old shared one.
    private static func migrateSharedEndpoint(in defaults: UserDefaults, selectedRadioID: String) {
        guard defaults.object(forKey: networkEndpointsKey) == nil else { return }
        defaults.set([String: Any](), forKey: networkEndpointsKey)
        let host = defaults.string(forKey: "tcpHost") ?? ""
        guard !host.isEmpty else { return }
        let selected = RadioRegistry.descriptor(id: selectedRadioID)
        let owner = selected?.defaultNetworkPort != nil
            ? selected
            : RadioRegistry.all.first { $0.defaultNetworkPort != nil }
        guard let owner, let defaultPort = owner.defaultNetworkPort else { return }
        let port = defaults.object(forKey: "tcpPort") as? Int ?? Int(defaultPort)
        store(host: host, port: port, for: owner.id, in: defaults)
    }

    private func saveNetworkEndpoint() {
        guard !isLoadingEndpoint,
              RadioRegistry.descriptor(id: radioID)?.defaultNetworkPort != nil else { return }
        Self.store(host: tcpHost, port: tcpPort, for: radioID, in: defaults)
    }

    /// A newly picked network radio shows its own pair. A serial radio has
    /// none, and the fields — hidden for it — are left as they were.
    private func loadNetworkEndpoint() {
        guard let endpoint = Self.endpoint(for: radioID, in: defaults) else { return }
        isLoadingEndpoint = true
        tcpHost = endpoint.host
        tcpPort = endpoint.port
        isLoadingEndpoint = false
    }

    /// DX cluster (spots) connection.
    var clusterHost: String {
        didSet { defaults.set(clusterHost, forKey: "clusterHost") }
    }

    var clusterPort: Int {
        didSet { defaults.set(clusterPort, forKey: "clusterPort") }
    }

    /// Callsign lookup (spec 2026-08-25 decisions 6–7). Usernames and
    /// toggles live here; passwords only ever in the Keychain
    /// (`KeychainStore`), never in defaults.
    var qrzEnabled: Bool {
        didSet { defaults.set(qrzEnabled, forKey: "qrzEnabled") }
    }

    var qrzUsername: String {
        didSet { defaults.set(qrzUsername, forKey: "qrzUsername") }
    }

    var hamqthEnabled: Bool {
        didSet { defaults.set(hamqthEnabled, forKey: "hamqthEnabled") }
    }

    var hamqthUsername: String {
        didSet { defaults.set(hamqthUsername, forKey: "hamqthUsername") }
    }

    /// Which service is asked first when both are enabled; "" = the default
    /// (HamQTH — the operator's QRZ account is the free tier).
    var callbookPrimaryRaw: String {
        didSet { defaults.set(callbookPrimaryRaw, forKey: "callbookPrimaryRaw") }
    }

    var callbookPrimary: CallbookService? {
        CallbookService(rawValue: callbookPrimaryRaw)
    }

    // MARK: Linked copies between open logs

    /// With one log open in-state and others out-of-state, copy each contact
    /// logged out-of-state into the in-state log as its state, and keep the
    /// copy in step with its original (`LogLinker`). On by default — the
    /// operator asked for it, and every copy and every skip is announced
    /// under the entry row. Off, the linker does nothing at all: no copies,
    /// and no following of edits or deletes either. ⌥⌘L.
    var copyContactsToInStateLogs: Bool {
        didSet { defaults.set(copyContactsToInStateLogs, forKey: "copyContactsToInStateLogs") }
    }

    // MARK: Sending QSOs to RUMlogNG (N1MM's UDP contact packets)

    /// Send every logged, edited and deleted QSO to RUMlogNG — or any
    /// N1MM-compatible listener — as it happens (`QSOBroadcaster`). Off by
    /// default: a logger never starts talking to another program unasked.
    var qsoBroadcastEnabled: Bool {
        didSet { defaults.set(qsoBroadcastEnabled, forKey: "qsoBroadcastEnabled") }
    }

    /// Where the packets go: RUMlogNG on this Mac by default; another Mac's
    /// address, or a subnet broadcast (`192.168.1.255`), reaches one
    /// elsewhere.
    var qsoBroadcastHost: String {
        didSet { defaults.set(qsoBroadcastHost, forKey: "qsoBroadcastHost") }
    }

    /// N1MM's recommended port, and RUMlogNG's "QSOs received from N1MM"
    /// default.
    var qsoBroadcastPort: Int {
        didSet { defaults.set(qsoBroadcastPort, forKey: "qsoBroadcastPort") }
    }

    static let defaultQSOBroadcastHost = "127.0.0.1"
    static let defaultQSOBroadcastPort = 12060

    // MARK: The team (`TeamLink`)

    /// This Mac's id among the team's stations: made up once, never shown.
    let teamStationID: String

    /// What the others call this station. Starts as the Mac's name.
    var teamStationName: String {
        didSet { defaults.set(teamStationName, forKey: "teamStationName") }
    }

    /// The code every Mac on the team types. Kept here and not in the
    /// keychain: it is read aloud across a tent, and guards nothing else.
    var teamCode: String {
        didSet { defaults.set(teamCode, forKey: "teamCode") }
    }

    /// Cabrillo's transmitter column for contacts logged here: 0 or 1.
    var teamTransmitter: Int {
        didSet { defaults.set(teamTransmitter, forKey: "teamTransmitter") }
    }

    /// A station's address, for a network that blocks discovery.
    var teamOtherAddress: String {
        didSet { defaults.set(teamOtherAddress, forKey: "teamOtherAddress") }
    }

    /// Whether a log on the network is kept with N1MM Logger+ stations too.
    var teamReachesN1MM: Bool {
        didSet { defaults.set(teamReachesN1MM, forKey: "teamReachesN1MM") }
    }

    /// From any thread, for a save's file name.
    nonisolated static func savedTeamStationName(in defaults: UserDefaults = Preferences.store) -> String {
        let saved = defaults.string(forKey: "teamStationName")?.trimmingCharacters(in: .whitespaces) ?? ""
        return saved.isEmpty ? Host.current().localizedName ?? "Mac" : saved
    }

    private static func savedTeamStationID(in defaults: UserDefaults) -> String {
        if let saved = defaults.string(forKey: "teamStationID"), !saved.isEmpty { return saved }
        let made = String(format: "%08X", UInt32.random(in: .min ... .max))
        defaults.set(made, forKey: "teamStationID")
        return made
    }

    // MARK: The link to WSJT-X (FT8 and FT4)

    /// Where WSJT-X's UDP messages arrive: its Reporting › UDP Server port,
    /// 2237 by default there and here.
    var digitalLinkUDPPort: Int {
        didSet { defaults.set(digitalLinkUDPPort, forKey: "digitalLinkUDPPort") }
    }

    /// Where WSJT-X reaches the radio through this app, as its "DX Lab Suite
    /// Commander" rig's Network Server port.
    var digitalLinkRadioPort: Int {
        didSet { defaults.set(digitalLinkRadioPort, forKey: "digitalLinkRadioPort") }
    }

    /// The WSJT-X configuration to switch to while linked; blank leaves
    /// WSJT-X's configuration alone.
    var digitalLinkConfiguration: String {
        didSet { defaults.set(digitalLinkConfiguration, forKey: "digitalLinkConfiguration") }
    }

    /// A sound when a station the log needs is heard calling CQ.
    var digitalLinkAlertSound: Bool {
        didSet { defaults.set(digitalLinkAlertSound, forKey: "digitalLinkAlertSound") }
    }

    /// How many slices are monitored for FT8 and FT4, one WSJT-X each.
    var digitalLinkSlices: Int {
        didSet { defaults.set(digitalLinkSlices, forKey: "digitalLinkSlices") }
    }

    /// The SDR program's CAT port for each slice, first slice first. This app
    /// never opens them: they are what Setup says to enter in each WSJT-X.
    /// Always one for every slice there can be.
    var digitalLinkCATPorts: [Int] {
        didSet { defaults.set(digitalLinkCATPorts, forKey: "digitalLinkCATPorts") }
    }

    /// AetherSDR's own example of two WSJT-X gives its slices 4532 and 4533
    /// (docs/PROVENANCE.md); the rest carry on from there.
    static let defaultDigitalLinkCATPorts = (0..<DigitalLink.instanceLimit).map { 4532 + $0 }

    static let defaultDigitalLinkUDPPort = 2237
    static let defaultDigitalLinkRadioPort = 52002

    /// Connect to the cluster automatically when a contest opens.
    var clusterAutoConnect: Bool {
        didSet { defaults.set(clusterAutoConnect, forKey: "clusterAutoConnect") }
    }

    /// Previously used nodes, most recent first ("host:port").
    var clusterHistory: [String] {
        didSet { defaults.set(clusterHistory, forKey: "clusterHistory") }
    }

    /// Commands sent right after login, one per line. `sh/dx` backfills the
    /// band map with recent spots instead of waiting for new ones.
    var clusterCommands: String {
        didSet { defaults.set(clusterCommands, forKey: "clusterCommands") }
    }

    /// Hide spots posted by non-North-American spotters — in a stateside QSO
    /// party, EU/JA skimmer spots are noise.
    var northAmericanSpottersOnly: Bool {
        didSet { defaults.set(northAmericanSpottersOnly, forKey: "northAmericanSpottersOnly") }
    }

    /// Hide spots *of* stations outside North America — DX isn't workable
    /// exchange in a state QSO party.
    var northAmericanStationsOnly: Bool {
        didSet { defaults.set(northAmericanStationsOnly, forKey: "northAmericanStationsOnly") }
    }

    /// Hide stations already worked on the current band and mode.
    var hideWorkedSpots: Bool {
        didSet { defaults.set(hideWorkedSpots, forKey: "hideWorkedSpots") }
    }

    /// Hide automated RBN / skimmer spots.
    var hideSkimmerSpots: Bool {
        didSet { defaults.set(hideSkimmerSpots, forKey: "hideSkimmerSpots") }
    }

    /// Drop cluster spots older than this (minutes) — they go stale fast.
    var spotMaxAgeMinutes: Int {
        didSet { defaults.set(spotMaxAgeMinutes, forKey: "spotMaxAgeMinutes") }
    }

    /// The same for hub spots, which are hand-posted rather than skimmer-fed
    /// and stay useful much longer. The hub itself keeps them an hour, and at
    /// the cluster's 15 minutes a typical hub table empties on arrival.
    var hubSpotMaxAgeMinutes: Int {
        didSet { defaults.set(hubSpotMaxAgeMinutes, forKey: "hubSpotMaxAgeMinutes") }
    }

    /// Poll qsopartyhub.com for the active party, when the hub serves it.
    var hubSpotsEnabled: Bool {
        didSet { defaults.set(hubSpotsEnabled, forKey: "hubSpotsEnabled") }
    }

    /// Offer a hub spot's county in the exchange field when tuning to it.
    /// The value arrives marked unconfirmed — it is a spotter's claim, not
    /// something copied off the air.
    var prefillExchangeFromSpots: Bool {
        didSet { defaults.set(prefillExchangeFromSpots, forKey: "prefillExchangeFromSpots") }
    }

    /// The networks the spot sheet opens ticked — remembered from the last
    /// post, per network, so a park weekend and a home weekend each keep
    /// their own habit. Every network by default.
    var spotNetworks: Set<SpotNetwork> {
        didSet { defaults.set(spotNetworks.map(\.rawValue).sorted(), forKey: "spotNetworks") }
    }

    /// Download the active party's N1MM community call history file and offer
    /// what it says a station sends. On by default, like the hub: the file is
    /// fetched at party selection and at most once a day, never mid-contact.
    var callHistoryEnabled: Bool {
        didSet { defaults.set(callHistoryEnabled, forKey: "callHistoryEnabled") }
    }

    /// Super check partial: download MASTER.SCP automatically and show the
    /// known contest calls matching what is typed in the call field. On by
    /// default, like the hub and the call history file — the strip costs
    /// nothing until a fragment is typed.
    var superCheckEnabled: Bool {
        didSet { defaults.set(superCheckEnabled, forKey: "superCheckEnabled") }
    }

    /// Feeds to show on the band map; empty means every feed.
    var spotSources: Set<SpotSource> {
        didSet { defaults.set(spotSources.map(\.rawValue), forKey: "spotSources") }
    }

    /// The POTA activator board as a spot source while a *party* log is
    /// front — a POTA log always hunts and never reads this. Off by
    /// default: a contest band map should not grow a second feed unasked.
    var potaSpotsInParties: Bool {
        didSet { defaults.set(potaSpotsInParties, forKey: "potaSpotsInParties") }
    }

    /// Switch the radio between CW, SSB and FM to match the band plan when the
    /// app moves the frequency. Never applies to the VFO knob — see
    /// `BandPlan` and `MainView.applyBandPlanMode`.
    var followBandPlan: Bool {
        didSet { defaults.set(followBandPlan, forKey: "followBandPlan") }
    }

    // MARK: Tuning — the band map's TUNING section

    /// The spot under the VFO shows as a ghost call in the empty call field
    /// while searching; Space or Return (ESM) takes it. N1MM's call frame.
    var callFrameEnabled: Bool {
        didSet { defaults.set(callFrameEnabled, forKey: "callFrameEnabled") }
    }

    /// Tuning past the leave-Run distance from the CQ frequency switches to
    /// S&P. N1MM: "QSYing will switch to S&P mode. Press Alt+F11 to disable
    /// this automatic mode change."
    var autoLeaveRun: Bool {
        didSet { defaults.set(autoLeaveRun, forKey: "autoLeaveRun") }
    }

    /// Tuning back within the tolerance of the CQ frequency switches to Run.
    /// Off is N1MM's "Do not automatically switch to Run on CQ-frequency".
    var autoReturnToRun: Bool {
        didSet { defaults.set(autoReturnToRun, forKey: "autoReturnToRun") }
    }

    /// How close the VFO must be to a spot for the call frame, and to the CQ
    /// frequency to be "on" it — per mode class, as N1MM's Configurer has it.
    var tuningToleranceHz: TuningDistances {
        didSet {
            if let data = try? JSONEncoder().encode(tuningToleranceHz) {
                defaults.set(data, forKey: "tuningToleranceHz")
            }
        }
    }

    /// How far off the CQ frequency counts as leaving it. Larger than the
    /// tolerance so a QRM dodge stays in Run.
    var leaveRunDistanceHz: TuningDistances {
        didSet {
            if let data = try? JSONEncoder().encode(leaveRunDistanceHz) {
                defaults.set(data, forKey: "leaveRunDistanceHz")
            }
        }
    }

    /// Mode classes to show; empty means every mode.
    var spotModes: Set<ModeClass> {
        didSet { defaults.set(spotModes.map(\.rawValue), forKey: "spotModes") }
    }

    /// Bands to show; empty means every band.
    var spotBands: Set<Band> {
        didSet { defaults.set(spotBands.map(\.rawValue), forKey: "spotBands") }
    }

    /// How big spot labels are drawn on the band map. Eyesight and display
    /// density, so machine-level like the rest of this file rather than saved
    /// into a log. Deliberately outside the funnel popover's **Reset All**,
    /// which is about filters — clearing a band filter should not resize
    /// anyone's text.
    var spotLabelSize: SpotLabelSize {
        didSet { defaults.set(spotLabelSize.rawValue, forKey: "spotLabelSize") }
    }

    /// Whether the band map is fastened to the side of its log window, or
    /// floats free — and which side. Machine-level, like the label size: with
    /// two logs open the operator is bolting all of his maps, not one. Outside
    /// the funnel's **Reset All** for the same reason the label size is.
    var bandMapBolted: Bool {
        didSet { defaults.set(bandMapBolted, forKey: "bandMapBolted") }
    }

    var bandMapBoltSide: BandMapBolt.Side {
        didSet { defaults.set(bandMapBoltSide.rawValue, forKey: "bandMapBoltSide") }
    }

    /// Whether the band map was up when the operator last had a say — ⌘B, or
    /// the panel's close button. A log window opening with this on opens its
    /// map. Machine-level like the bolt: with two tabs open he is showing his
    /// maps, not one.
    var bandMapShown: Bool {
        didSet { defaults.set(bandMapShown, forKey: "bandMapShown") }
    }

    /// Where the band map was last — saved on its every move and resize, so
    /// the next open puts it back. Nil until it has been opened once, and
    /// ignored (not restored) when it is off every screen.
    var bandMapFrame: CGRect? {
        didSet { Self.store(frame: bandMapFrame, forKey: "bandMapFrame", in: defaults) }
    }

    /// Where the decode list (FT8 and FT4 through WSJT-X) was last — saved on
    /// its every move and resize. Nil until it has been opened once; ignored
    /// when off every screen. Only where it was: whether it was up is not
    /// remembered, because showing it starts the link and may launch WSJT-X,
    /// which happens only when the operator asks (ruling R12). A profile
    /// saved by an earlier build still carries a `decodeListShown` key; it is
    /// never read.
    var decodeListFrame: CGRect? {
        didSet { Self.store(frame: decodeListFrame, forKey: "decodeListFrame", in: defaults) }
    }

    /// Where the log window was last — one frame for every log window, saved
    /// on its every move and resize, restored to a window that opens alone
    /// (one opening into the tab group takes the group's frame).
    var logWindowFrame: CGRect? {
        didSet { Self.store(frame: logWindowFrame, forKey: "logWindowFrame", in: defaults) }
    }

    /// A frame is stored as `NSStringFromRect`'s text — readable in the plist,
    /// and read back through `NSRectFromString`, which turns anything it
    /// cannot parse into the zero rect. A rect with no area — the parse
    /// failure, or a hand-edited file — reads as nothing remembered.
    private static func store(frame: CGRect?, forKey key: String, in defaults: UserDefaults) {
        if let frame {
            defaults.set(NSStringFromRect(frame), forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    /// Internal, and static, so the app's scene can read the saved window
    /// frame at launch straight from the store — never through `shared`,
    /// which must not be built before the test bundle redirects preferences
    /// (`PreferenceIsolationTests`).
    nonisolated static func storedFrame(forKey key: String, in defaults: UserDefaults) -> CGRect? {
        guard let text = defaults.string(forKey: key) else { return nil }
        let rect = NSRectFromString(text)
        guard rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    /// The spot filters as the engine wants them. `workedCalls` and
    /// `allowedModes` are supplied by the caller — they come from the log and
    /// the active party, not from stored preferences.
    func spotFilterOptions(
        workedCalls: Set<String>,
        allowedModes: [ModeClass] = [],
        workedCallCounties: Set<String> = []
    ) -> SpotFilter.Options {
        SpotFilter.Options(
            northAmericanSpottersOnly: northAmericanSpottersOnly,
            northAmericanStationsOnly: northAmericanStationsOnly,
            hideWorked: hideWorkedSpots,
            hideSkimmer: hideSkimmerSpots,
            modes: spotModes,
            bands: spotBands,
            allowedModes: allowedModes,
            sources: spotSources,
            workedCalls: workedCalls,
            workedCallCounties: workedCallCounties
        )
    }

    var wpm: Int {
        didSet { defaults.set(wpm, forKey: "wpm") }
    }

    // There is no keyer-backend preference. Every radio has exactly one way to
    // send CW — its key lines if it has them, its own keyer if it does not
    // (Article 11) — so there was never a second option to pick. The stored
    // `keyerBackend` token is left in UserDefaults, unread and harmless.

    var keyerLineConfig: KeyerLineConfig {
        didSet {
            if let data = try? JSONEncoder().encode(keyerLineConfig) {
                defaults.set(data, forKey: "keyerLineConfig")
            }
        }
    }

    /// Enter Sends Message (N1MM-style ESM): Return sends the contextually
    /// next message instead of only logging.
    var esmEnabled: Bool {
        didSet { defaults.set(esmEnabled, forKey: "esmEnabled") }
    }

    /// Send cut numbers when keying CW: 0→T and 9→N, in both the {RST} and
    /// {SERIAL} macros (599 → 5NN, 40 → 4T). (See `cwCutNumberOne`.)
    var cwCutNumbers: Bool {
        didSet { defaults.set(cwCutNumbers, forKey: "cwCutNumbers") }
    }

    /// Also cut 1→A. Opt-in and off by default: 1→A has real currency in
    /// contest CW but is not universal, and a number cut in a way the
    /// receiving operator does not expect costs a repeat. A second Bool
    /// rather than folding both into an enum, because `cwCutNumbers` is a live
    /// UserDefaults token — migrating it would silently reset the choice of
    /// anyone who had already turned cut numbers on.
    var cwCutNumberOne: Bool {
        didSet { defaults.set(cwCutNumberOne, forKey: "cwCutNumberOne") }
    }

    /// Gap between repeat-CQ transmissions, in seconds.
    var repeatIntervalSeconds: Double {
        didSet { defaults.set(repeatIntervalSeconds, forKey: "repeatIntervalSeconds") }
    }

    // MARK: Voice messages recorded on this Mac

    /// Where phone keys get their audio on a radio that offers both sources.
    /// Recordings by default (Article 11 as amended 2026-08-15); the radio's
    /// own memories are the option, offered only when it reports some.
    var phoneMessageSource: PhoneMessageSource {
        didSet { defaults.set(phoneMessageSource.rawValue, forKey: "phoneMessageSource") }
    }

    /// Microphone for recording; nil = the system default input.
    var voiceInputDeviceUID: String? {
        didSet { defaults.set(voiceInputDeviceUID, forKey: "voiceInputDeviceUID") }
    }

    /// The radio's audio input, for the sound-card path; nil = not chosen,
    /// which leaves that path not ready rather than guessing a device — the
    /// Mac's speakers are never the radio.
    var voiceOutputDeviceUID: String? {
        didSet { defaults.set(voiceOutputDeviceUID, forKey: "voiceOutputDeviceUID") }
    }

    /// Transmit audio level, 0…1, applied to both paths.
    var voiceLevel: Double {
        didSet { defaults.set(voiceLevel, forKey: "voiceLevel") }
    }

    /// RTTY transmit level, as a fraction of full scale — the tones' peak.
    /// Its own setting, not the phone level (design 2026-12-09, "Transmit").
    /// Held inside `rttyLevelRange`, whose top is half of full scale, so no
    /// setting can clip the tones, and over-driving the radio takes a
    /// deliberate trip to the top of the slider; the radio's own transmit
    /// level control is where the drive is set (README: no ALC).
    var rttyLevel: Double {
        didSet { defaults.set(rttyLevel, forKey: "rttyLevel") }
    }

    /// The sound-card input the radio's receive audio comes in on, for RTTY on
    /// a radio with no audio stream of its own; nil = not chosen, which leaves
    /// the pane saying so rather than guessing — never the system default,
    /// because the Mac's microphone is never the radio (Article 11, "RTTY").
    var rttyInputDeviceUID: String? {
        didSet { defaults.set(rttyInputDeviceUID, forKey: "rttyInputDeviceUID") }
    }

    /// On a radio with its own RTTY modem and this app's too, which sends and
    /// reads RTTY — the radio's own by default (design 2026-12-09, call 9).
    /// Consulted only where the radio has both (`RadioController
    /// .rttyOffersBothModems`); chosen, never fallen back from (Article 11).
    var rttyModemChoice: RTTYModemChoice {
        didSet { defaults.set(rttyModemChoice.rawValue, forKey: "rttyModemChoice") }
    }

    /// What `rttyLevel` may be: 0 to −6 dBFS. The level control's range, the
    /// clamp on a stored value, and the bound the sender applies.
    static let rttyLevelRange: ClosedRange<Double> = 0...0.5
    static let defaultRTTYLevel = 0.25

    /// `level` held inside `rttyLevelRange`; a value that is not a number is
    /// the default.
    static func boundedRTTYLevel(_ level: Double) -> Double {
        guard level.isFinite else { return defaultRTTYLevel }
        return min(rttyLevelRange.upperBound, max(rttyLevelRange.lowerBound, level))
    }

    /// How the sound-card path keys the radio.
    var voicePTT: VoicePTTMode {
        didSet { defaults.set(voicePTT.rawValue, forKey: "voicePTT") }
    }

    /// Milliseconds between keying the radio and the first sample, 0…500.
    var voicePTTLeadMs: Int {
        didSet { defaults.set(voicePTTLeadMs, forKey: "voicePTTLeadMs") }
    }

    /// Multiplier roster sections the operator has collapsed, keyed
    /// `"<partyID>.<multClass>"`. Absent means expanded, so a party seen for
    /// the first time shows its whole checklist rather than hiding it.
    var collapsedMultSections: Set<String> {
        didSet { defaults.set(Array(collapsedMultSections), forKey: "collapsedMultSections") }
    }

    /// Show the Advisor section in the score sidebar. On by default: it is
    /// silent until it has something true to say, so an operator who never
    /// wants it never sees it either way.
    var advisorEnabled: Bool {
        didSet { defaults.set(advisorEnabled, forKey: "advisorEnabled") }
    }

    /// Advisor section collapsed to its header (⇧⌘A).
    var advisorCollapsed: Bool {
        didSet { defaults.set(advisorCollapsed, forKey: "advisorCollapsed") }
    }

    /// Advisory kinds the operator never wants to hear from, by raw value.
    var advisorMutedKinds: Set<Advisor.Advisory.Kind> {
        didSet {
            defaults.set(advisorMutedKinds.map(\.rawValue).sorted(), forKey: "advisorMutedKinds")
        }
    }

    /// What the advisor is optimising for (⌥⌘A).
    ///
    /// Global rather than per-log on purpose: a State QSO Party Challenge
    /// season is a season, not a log, and an operator chasing it is chasing it
    /// every weekend. Per-log would mean a `ContestLog` field — revisit only
    /// if the global setting proves wrong in practice.
    var advisorGoal: Advisor.Goal {
        didSet { defaults.set(advisorGoal.rawValue, forKey: "advisorGoal") }
    }

    var lastStationProfile: StationProfile? {
        didSet {
            if let profile = lastStationProfile,
               let data = try? JSONEncoder().encode(profile) {
                defaults.set(data, forKey: "lastStationProfile")
            }
        }
    }

    /// Shortcut hints (⌘/, Help › Keyboard Shortcut Hints): every button
    /// wears its key, and the legend under the messages row lists the keys
    /// that have no button. Global, like the advisor goal — a preference
    /// about the operator, not the log. Off by default: hints are for
    /// learning the keys, not for keeping.
    var showShortcutHints: Bool {
        didSet { defaults.set(showShortcutHints, forKey: "showShortcutHints") }
    }

    /// `defaults` is injected so a test can exercise settings against a scratch
    /// suite. It defaults to `Preferences.store`, which is `.standard` in the
    /// app — production behaviour is unchanged.
    init(defaults: UserDefaults = Preferences.store) {
        self.defaults = defaults
        let storedRadioID = defaults.string(forKey: "radioID") ?? RadioRegistry.defaultRadioID
        radioID = storedRadioID
        portPath = defaults.string(forKey: "portPath") ?? ""
        baudRate = defaults.object(forKey: "baudRate") as? Int ?? RadioRegistry.defaultBaud
        Self.migrateSharedEndpoint(in: defaults, selectedRadioID: storedRadioID)
        if let endpoint = Self.endpoint(for: storedRadioID, in: defaults) {
            tcpHost = endpoint.host
            tcpPort = endpoint.port
        } else {
            tcpHost = defaults.string(forKey: "tcpHost") ?? ""
            // 0 only in a serial-only catalog, where the host/port fields are
            // never shown; `RadioController.connect` substitutes the connected
            // radio's own port for any value outside 1...65535 regardless.
            tcpPort = defaults.object(forKey: "tcpPort") as? Int
                ?? RadioRegistry.defaultNetworkPort.map { Int($0) } ?? 0
        }
        clusterHost = defaults.string(forKey: "clusterHost") ?? ""
        clusterPort = defaults.object(forKey: "clusterPort") as? Int ?? 7300
        qrzEnabled = defaults.object(forKey: "qrzEnabled") as? Bool ?? false
        qrzUsername = defaults.string(forKey: "qrzUsername") ?? ""
        hamqthEnabled = defaults.object(forKey: "hamqthEnabled") as? Bool ?? false
        hamqthUsername = defaults.string(forKey: "hamqthUsername") ?? ""
        callbookPrimaryRaw = defaults.string(forKey: "callbookPrimaryRaw") ?? ""
        copyContactsToInStateLogs = defaults.object(forKey: "copyContactsToInStateLogs") as? Bool ?? true
        qsoBroadcastEnabled = defaults.object(forKey: "qsoBroadcastEnabled") as? Bool ?? false
        qsoBroadcastHost = defaults.string(forKey: "qsoBroadcastHost") ?? Self.defaultQSOBroadcastHost
        // A port outside the range falls back to N1MM's rather than to
        // nothing: a hand-edited preference file must never leave the
        // sender with no destination.
        qsoBroadcastPort = (defaults.object(forKey: "qsoBroadcastPort") as? Int)
            .flatMap { (1...65535).contains($0) ? $0 : nil } ?? Self.defaultQSOBroadcastPort
        teamStationID = Self.savedTeamStationID(in: defaults)
        teamStationName = Self.savedTeamStationName(in: defaults)
        teamCode = defaults.string(forKey: "teamCode") ?? ""
        teamTransmitter = defaults.integer(forKey: "teamTransmitter") == 1 ? 1 : 0
        teamOtherAddress = defaults.string(forKey: "teamOtherAddress") ?? ""
        teamReachesN1MM = defaults.bool(forKey: "teamReachesN1MM")
        // Out-of-range ports fall back the same way: the link must always
        // have a port it can try to listen on.
        digitalLinkUDPPort = (defaults.object(forKey: "digitalLinkUDPPort") as? Int)
            .flatMap { (1...65535).contains($0) ? $0 : nil } ?? Self.defaultDigitalLinkUDPPort
        digitalLinkRadioPort = (defaults.object(forKey: "digitalLinkRadioPort") as? Int)
            .flatMap { (1...65535).contains($0) ? $0 : nil } ?? Self.defaultDigitalLinkRadioPort
        digitalLinkConfiguration = defaults.string(forKey: "digitalLinkConfiguration") ?? ""
        digitalLinkSlices = min(max(defaults.object(forKey: "digitalLinkSlices") as? Int ?? 1, 1),
                                DigitalLink.instanceLimit)
        let savedCATPorts = defaults.array(forKey: "digitalLinkCATPorts") as? [Int] ?? []
        digitalLinkCATPorts = Self.defaultDigitalLinkCATPorts.enumerated().map { index, standard in
            savedCATPorts.indices.contains(index) && (1...65535).contains(savedCATPorts[index])
                ? savedCATPorts[index] : standard
        }
        digitalLinkAlertSound = defaults.object(forKey: "digitalLinkAlertSound") as? Bool ?? true
        clusterAutoConnect = defaults.object(forKey: "clusterAutoConnect") as? Bool ?? false
        clusterHistory = defaults.stringArray(forKey: "clusterHistory") ?? []
        clusterCommands = defaults.string(forKey: "clusterCommands") ?? "sh/dx 30"
        northAmericanSpottersOnly = defaults.object(forKey: "northAmericanSpottersOnly") as? Bool ?? false
        northAmericanStationsOnly = defaults.object(forKey: "northAmericanStationsOnly") as? Bool ?? false
        hideWorkedSpots = defaults.object(forKey: "hideWorkedSpots") as? Bool ?? false
        hideSkimmerSpots = defaults.object(forKey: "hideSkimmerSpots") as? Bool ?? false
        spotMaxAgeMinutes = defaults.object(forKey: "spotMaxAgeMinutes") as? Int ?? 15
        hubSpotMaxAgeMinutes = defaults.object(forKey: "hubSpotMaxAgeMinutes") as? Int ?? 60
        hubSpotsEnabled = defaults.object(forKey: "hubSpotsEnabled") as? Bool ?? true
        prefillExchangeFromSpots =
            defaults.object(forKey: "prefillExchangeFromSpots") as? Bool ?? true
        spotNetworks = defaults.stringArray(forKey: "spotNetworks")
            .map { Set($0.compactMap(SpotNetwork.init(rawValue:))) } ?? Set(SpotNetwork.allCases)
        callHistoryEnabled = defaults.object(forKey: "callHistoryEnabled") as? Bool ?? true
        superCheckEnabled = defaults.object(forKey: "superCheckEnabled") as? Bool ?? true
        spotSources = Set((defaults.stringArray(forKey: "spotSources") ?? [])
            .compactMap(SpotSource.init(rawValue:)))
        potaSpotsInParties = defaults.object(forKey: "potaSpotsInParties") as? Bool ?? false
        collapsedMultSections = Set(defaults.stringArray(forKey: "collapsedMultSections") ?? [])
        advisorEnabled = defaults.object(forKey: "advisorEnabled") as? Bool ?? true
        advisorCollapsed = defaults.object(forKey: "advisorCollapsed") as? Bool ?? false
        advisorMutedKinds = Set(
            (defaults.stringArray(forKey: "advisorMutedKinds") ?? [])
                .compactMap(Advisor.Advisory.Kind.init(rawValue:))
        )
        // An unreadable token falls back to Score rather than to nothing: a
        // hand-edited preference file must never leave the advisor with no
        // yardstick, since every weighting reads one.
        advisorGoal = Advisor.Goal(rawValue: defaults.string(forKey: "advisorGoal") ?? "") ?? .score
        followBandPlan = defaults.object(forKey: "followBandPlan") as? Bool ?? true
        callFrameEnabled = defaults.object(forKey: "callFrameEnabled") as? Bool ?? true
        autoLeaveRun = defaults.object(forKey: "autoLeaveRun") as? Bool ?? true
        autoReturnToRun = defaults.object(forKey: "autoReturnToRun") as? Bool ?? true
        // Unreadable data falls back to the defaults rather than to nothing.
        tuningToleranceHz = defaults.data(forKey: "tuningToleranceHz")
            .flatMap { try? JSONDecoder().decode(TuningDistances.self, from: $0) }
            ?? .defaultTolerance
        leaveRunDistanceHz = defaults.data(forKey: "leaveRunDistanceHz")
            .flatMap { try? JSONDecoder().decode(TuningDistances.self, from: $0) }
            ?? .defaultLeaveRun
        spotModes = Set((defaults.stringArray(forKey: "spotModes") ?? []).compactMap(ModeClass.init(rawValue:)))
        spotBands = Set((defaults.stringArray(forKey: "spotBands") ?? []).compactMap(Band.init(rawValue:)))
        // An unreadable token falls back to the default rather than to nothing:
        // a hand-edited or downgraded preference file must never leave the band
        // map with no label size at all.
        spotLabelSize = SpotLabelSize(rawValue: defaults.string(forKey: "spotLabelSize") ?? "")
            ?? .small
        bandMapBolted = defaults.object(forKey: "bandMapBolted") as? Bool ?? false
        // The same rule: an unreadable side falls back to the right, never to
        // a bolted map with no side.
        bandMapBoltSide = BandMapBolt.Side(rawValue: defaults.string(forKey: "bandMapBoltSide") ?? "")
            ?? .right
        bandMapShown = defaults.object(forKey: "bandMapShown") as? Bool ?? false
        bandMapFrame = Self.storedFrame(forKey: "bandMapFrame", in: defaults)
        decodeListFrame = Self.storedFrame(forKey: "decodeListFrame", in: defaults)
        logWindowFrame = Self.storedFrame(forKey: "logWindowFrame", in: defaults)
        wpm = defaults.object(forKey: "wpm") as? Int ?? 22
        keyerLineConfig = (defaults.data(forKey: "keyerLineConfig")
            .flatMap { try? JSONDecoder().decode(KeyerLineConfig.self, from: $0) })
            ?? KeyerLineConfig()
        esmEnabled = defaults.object(forKey: "esmEnabled") as? Bool ?? false
        cwCutNumbers = defaults.object(forKey: "cwCutNumbers") as? Bool ?? false
        cwCutNumberOne = defaults.object(forKey: "cwCutNumberOne") as? Bool ?? false
        repeatIntervalSeconds = defaults.object(forKey: "repeatIntervalSeconds") as? Double ?? 3.0
        // Unreadable tokens fall back to the defaults, and out-of-range numbers
        // are clamped rather than trusted — a hand-edited preference file must
        // never leave the phone keys with no source or the level at 700%.
        phoneMessageSource = PhoneMessageSource(rawValue: defaults.string(forKey: "phoneMessageSource") ?? "")
            ?? .recordings
        voiceInputDeviceUID = defaults.string(forKey: "voiceInputDeviceUID")
        voiceOutputDeviceUID = defaults.string(forKey: "voiceOutputDeviceUID")
        rttyInputDeviceUID = defaults.string(forKey: "rttyInputDeviceUID")
        rttyModemChoice = RTTYModemChoice(rawValue: defaults.string(forKey: "rttyModemChoice") ?? "")
            ?? .radioModem
        voiceLevel = min(1, max(0, defaults.object(forKey: "voiceLevel") as? Double ?? 0.6))
        rttyLevel = Self.boundedRTTYLevel(defaults.object(forKey: "rttyLevel") as? Double ?? Self.defaultRTTYLevel)
        voicePTT = VoicePTTMode(rawValue: defaults.string(forKey: "voicePTT") ?? "") ?? .radioCommand
        voicePTTLeadMs = min(500, max(0, defaults.object(forKey: "voicePTTLeadMs") as? Int ?? 120))
        lastStationProfile = defaults.data(forKey: "lastStationProfile")
            .flatMap { try? JSONDecoder().decode(StationProfile.self, from: $0) }
        showShortcutHints = defaults.object(forKey: "showShortcutHints") as? Bool ?? false
    }

    /// CW cut numbers: 0→T and 9→N always, 1→A when `cutOne` is set
    /// (599 → 5NN, 199 → ANN). Applied to the {RST} and {SERIAL} values only —
    /// callsigns and exchanges are never altered.
    static func applyCutNumbers(_ value: String, cutOne: Bool = false) -> String {
        String(value.map { c -> Character in
            switch c {
            case "9": "N"
            case "0": "T"
            case "1": cutOne ? "A" : c
            default: c
            }
        })
    }

    /// Expand message macros against current entry state.
    static func expandMacros(
        _ template: String,
        myCall: String,
        call: String,
        rst: String,
        exchange: String,
        serial: String = "",
        name: String = "",
        member: String = "",
        myParks: String = "",
        event: String = "",
        cutNumbers: Bool = false,
        cutOne: Bool = false
    ) -> String {
        let event = event.trimmingCharacters(in: .whitespaces)
        func cut(_ value: String) -> String {
            cutNumbers ? applyCutNumbers(value, cutOne: cutOne) : value
        }
        func value(for token: MacroToken) -> String {
            switch token {
            case .myCall: myCall
            case .call: call
            case .rst: cut(rst)
            // The QSO number, for parties that exchange one instead of a
            // report (CQP). Defaults to empty, so message sets that never
            // mention it expand exactly as before.
            case .serial: cut(serial)
            // The sent name, for parties whose exchange carries one (NAQP,
            // MNQP). Never cut — it is not a number.
            case .name: name
            case .exchange: exchange
            // The member-number-or-power element, already in its on-air form
            // ("NR 13" or "5W" — the caller shapes it). Never cut: cutting
            // would turn "NR 13" into "NR A3" for a value the other station
            // has to log verbatim, and half the values are powers anyway.
            case .member: member
            // The own park(s), space-joined by the caller. Never cut — a
            // reference, not a number.
            case .myPark: myParks
            // The log's event name. Never cut — a name, not a number.
            case .event: event
            }
        }
        // An event log's name is optional and its default CQ mentions it
        // ("CQ {EVENT} {MYCALL}"). With no name the token goes together with
        // one adjoining space, so the CQ keys "CQ W1AW/5" and not a doubled
        // word space. Only that gap is closed: spaces typed anywhere else are
        // the operator's CW spacing and are never collapsed.
        var template = template
        if event.isEmpty {
            let token = MacroToken.event.rawValue
            for gap in ["\(token) ", " \(token)", token] {
                template = template.replacingOccurrences(of: gap, with: "")
            }
        }
        // Iterating the cases rather than chaining one `replacingOccurrences`
        // per token: a new macro is then a new case, and this file stops
        // compiling until the switch above gives it a value — where a
        // forgotten link in a chain would silently key the token literally.
        // `allCases` order is expansion order.
        let expanded = MacroToken.allCases.reduce(template) {
            $0.replacingOccurrences(of: $1.rawValue, with: value(for: $1))
        }
        return expanded.trimmingCharacters(in: .whitespaces)
    }
}
