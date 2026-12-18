import Foundation

/// A radio the app can key over its control link for the duration of a
/// message it plays through a sound card. `TX;`/`RX;` on the Elecraft family.
/// Nothing about the audio: that goes out a CoreAudio device the operator
/// picked. Conform in the driver, and only where the maker's reference
/// documents the on and off commands (Article 11).
///
/// `Sendable` because the player keys from its own thread, between the lead
/// and the first sample; every driver is `@unchecked Sendable` behind a lock,
/// and this is where that promise is stated.
protocol TransmitControlCapable: RadioDriver, Sendable {
    func setTransmit(_ on: Bool)
}

/// A radio the app can key for another program that makes its own transmit
/// audio and gets it to the radio by itself — WSJT-X playing into an SDR
/// program's audio device. Only the key crosses this link: no audio, no
/// stream. For a radio whose phone messages go out as
/// `AudioStreamTransmitCapable`, so that it still has exactly one path for a
/// recording (Article 11) — every conforming driver today — and for a radio
/// with no path for a recording at all, which this does not give it one
/// (none is supported today; Article 11, amended 2026-12-17); a radio that is
/// `TransmitControlCapable` is keyed for a linked program through that, and
/// needs nothing here.
///
/// Conform in the driver, and only where the interface's own reference
/// documents the key and unkey commands (Article 12).
protocol ProgramTransmitCapable: RadioDriver, Sendable {
    /// Key or unkey for the linked program. Keying while already keyed, and
    /// unkeying with nothing held, send nothing.
    func setProgramTransmit(_ on: Bool)
    /// The radio would not key, or left transmit, while this key was held.
    /// The driver has already withdrawn the key when it calls this; the text
    /// is shown to the operator. A driver whose interface cannot tell it
    /// either calls this only for a key asked for with no connection.
    var onProgramTransmitLost: (@Sendable (String) -> Void)? { get set }
}

/// What a voice transport reports about one play. Exactly one terminal event
/// (`finished`, `stopped` or `failed`) per play; the radio is unkeyed before
/// any terminal event is reported.
enum TransmitAudioEvent: Equatable, Sendable {
    /// Audio has begun to go out.
    case started
    /// Played to the end; the radio is unkeyed.
    case finished
    /// Aborted; the radio is unkeyed.
    case stopped
    /// Never keyed, or unkeyed early. The text is shown to the operator.
    case failed(String)
}

/// A radio that takes transmit audio from the app over its own connection —
/// no sound card, no PTT line. The driver keys, streams, and unkeys, and it
/// reports each of those for real.
protocol AudioStreamTransmitCapable: RadioDriver {
    /// The rate the radio wants samples at. The caller resamples to it.
    var transmitSampleRate: Double { get }
    /// Key the radio, put `audio` on the air, unkey. One at a time: a second
    /// call while one is in flight stops the first. `play` is the caller's
    /// number for this message; every event about it carries that number
    /// back.
    func transmitAudio(_ audio: VoiceAudio, play: Int)
    /// Stops the play in flight; its `.stopped` carries its own number.
    func stopTransmitAudio()
    /// Every event names the play it is about — including the `.stopped` of
    /// a play a new call displaced, and a `.failed` raised inside
    /// `transmitAudio` itself — so a late event from the message before
    /// cannot be taken for the one on the air.
    var onTransmitAudioEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)? { get set }
    /// What the driver said and heard on this path, most recent last — the
    /// commands it sent, the replies and status lines it acted on, packet
    /// counts, and each event. Shown to the operator on request so a
    /// message that keyed but did not modulate can be diagnosed from the
    /// radio's own words rather than guessed at.
    var transmitAudioTranscript: [String] { get }
}

/// What a receive audio stream reports about itself. Not a transmission, so
/// there is no keying here and nothing a terminal event has to unkey.
enum ReceiveAudioEvent: Equatable, Sendable {
    /// The stream is open and samples are about to arrive.
    case started
    /// The stream ended, because it was asked to or the radio went away.
    case stopped
    /// It could not be opened, or broke while open. The text is shown to the
    /// operator.
    case failed(String)
}

/// Receive audio for the built-in RTTY modem to decode, from wherever it
/// comes: a radio's own connection (`ReceiveAudioCapable`) or a sound card
/// the operator picked, which belongs to the app and not to a driver
/// (Article 11, "RTTY", as amended 2026-12-09 and 2026-12-17).
///
/// A receive stream is not a transmission and keys nothing: opening one sends
/// no key, no `TX;`, no audio the other way. Nothing starts on connect; the
/// app starts it when the operator is in RTTY and the pane shows
/// (`startReceiveAudio()`), and stops it when the pane goes or the radio
/// disconnects (`stopReceiveAudio()`). Nothing transmits.
protocol ReceiveAudioSource: AnyObject {
    /// The rate of the samples delivered, in Hz. The receiver resamples to
    /// its own.
    var receiveSampleRate: Double { get }
    /// Open the stream. Idempotent: starting a stream that is already open
    /// changes nothing and reports nothing new. Keys nothing.
    func startReceiveAudio()
    /// Close the stream. Stopping one that is not open does nothing.
    func stopReceiveAudio()
    /// Mono samples as they arrive, at `receiveSampleRate`. May be called from
    /// any thread.
    var onReceiveAudio: (@Sendable ([Float]) -> Void)? { get set }
    /// The stream's start, stop and failure. May be called from any thread;
    /// a `.failed` text is shown to the operator as it stands.
    var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)? { get set }
}

/// A radio that hands the app its receive audio over its own connection, for
/// the built-in RTTY modem to decode (Article 11, "RTTY", as amended
/// 2026-12-09). Conform in the driver, where the radio can hand over its
/// receive audio, and nothing in the app layer names the radio (Article 10).
protocol ReceiveAudioCapable: RadioDriver, ReceiveAudioSource {}

/// What the radio's reported frequency means while it is in the data mode
/// RTTY uses on it, for tones this app makes.
enum RTTYDialRelation: Equatable, Sendable {
    /// The radio shows the mark. `audio` is the sideband the receive audio
    /// runs on — on `.lower` a signal higher in the audio is lower on the
    /// band, on `.upper` higher — so Align knows which way to move; nil
    /// when the driver does not say (a radio with its own modem and no
    /// audio to the app), and Align is then refused.
    case markIsDial(audio: DataSideband?)
    /// Lower sideband: the mark is `hz` below the dial.
    case markBelowDial(hz: Int)
    /// Upper sideband: the mark is `hz` above the dial.
    case markAboveDial(hz: Int)
}

/// A radio in an audio data mode reports its suppressed carrier, not the mark;
/// the frequency the operator logs, spots and tunes to in RTTY is the mark.
/// The driver states how the two relate and which tones suit the mode it is in
/// (Article 11, "RTTY", as amended 2026-12-09). It is a statement about the
/// radio at that moment, not a per-driver constant, and the conversion itself
/// lives in one place in the app, which names no radio (Article 10). Declares
/// facts only: it starts nothing and keys nothing.
protocol RTTYTonesCapable: RadioDriver {
    /// nil when the radio is not in the data mode RTTY uses on it.
    var rttyDialRelation: RTTYDialRelation? { get }
    /// The tones to make for the radio in that mode.
    var rttyTones: RTTYTones { get }
    /// Why the relation is withheld although the radio is in an RTTY mode —
    /// a setting on the radio the app's modem cannot work with — in words
    /// for the operator, saying what to change. nil when the relation is
    /// stated, or the radio is simply not in an RTTY mode. Additive: the
    /// default is nil, so a driver that never withholds says nothing.
    var rttyUnreadyReason: String? { get }
    /// Why tones this app makes are not sent to this radio at all, although
    /// it is heard — a road not yet proven on the air — in words for the
    /// operator. While non-nil no tones are played toward the radio by any
    /// key, CAT or VOX. The tones' road alone: a radio's own modem, where it
    /// has one, is not stopped by it (`TextModemCapable.textModemSendRefusal`
    /// is that road's). Additive: the default is nil, so a driver that says
    /// nothing sends as before.
    var rttySendRefusal: String? { get }
    /// The tones' peak this radio must be given, as a share of full scale —
    /// for a radio that reads the tones' frequency from its sound card and
    /// keys on their level, where the operator's level (held to half of full
    /// scale, for a transmitter that is driven by it) would never key it.
    /// nil, the default, is every other radio: the operator's level is used.
    var rttyToneLevel: Double? { get }
    /// The audio the radio hands over in that mode, low edge to high, in Hz
    /// — for a radio whose receive filter there is wide and fixed, and which
    /// has no panadapter to tune by: the app then shows the whole of it and
    /// finds the RTTY signals in it. nil, the default, is every other radio:
    /// only the audio around the tones is shown. A fact about the radio,
    /// from its manual; it starts nothing.
    var rttyReceivePassbandHz: ClosedRange<Double>? { get }
}

extension RTTYTonesCapable {
    var rttyUnreadyReason: String? { nil }
    var rttySendRefusal: String? { nil }
    var rttyToneLevel: Double? { nil }
    var rttyReceivePassbandHz: ClosedRange<Double>? { nil }
}

/// A radio whose own modem takes text over CAT, sends it as RTTY itself, and
/// hands back the text it decodes (Article 11, "RTTY", as amended 2026-12-09
/// and 2026-12-17; Article 13's `TextModemCapable` row). The driver owns the
/// radio's bytes — entering the modem's mode, the packets and their pacing
/// against the radio's buffer, the received-text poll, the stop — and nothing
/// in the app layer names the radio (Article 10).
///
/// Chosen, never fallen back to: where a driver is also `RTTYTonesCapable`,
/// the operator's choice (`selectTextModem`) decides which of the two roads
/// the mode word RTTY selects and which relation is stated; the app never
/// switches between them by itself. Nothing keys on connect: a received-text
/// poll is not a transmission, and nothing goes on the air until `sendText`.
protocol TextModemCapable: RadioDriver {
    /// Which of the radio's RTTY roads the operator chose. For a driver that
    /// also states RTTY tones, this decides what the mode word RTTY selects
    /// and which relation is stated. A driver with only the modem ignores false.
    /// Writes nothing to the radio: the choice commands no mode (the next
    /// `setMode(rawMode: "RTTY")` does). The app tells the driver before
    /// `start(transport:)`, and again only when the choice changes.
    func selectTextModem(_ on: Bool)
    /// Stated while the radio is in the mode its modem sends and reads RTTY in.
    var textModemDialRelation: RTTYDialRelation? { get }
    /// Why it is withheld, in words saying what to change; default nil.
    var textModemUnreadyReason: String? { get }
    /// Begin reading the text the modem decodes. Keys nothing.
    func startTextReceive()
    /// Stop reading it. Stopping when not reading does nothing.
    func stopTextReceive()
    /// Text as the radio hands it over, in pieces as they arrive. May be
    /// called from any thread.
    var onTextReceived: (@Sendable (String) -> Void)? { get set }
    /// One at a time. Every event names its play; `.finished` is the radio's
    /// own end, after it has left transmit.
    ///
    /// Every `sendText` ends in exactly one terminal event for its play —
    /// `.finished`, `.stopped` or `.failed` — within a bounded time the
    /// driver owns: a message the radio never starts, or never ends, is
    /// ended by the driver (the radio returned to receive first) and reported
    /// `.failed`. The app sets no clock of its own on this road, because only
    /// the driver knows how long the radio's message lasts; without that
    /// bound a lost end would leave the app sending for ever, and Repeat CQ
    /// waiting on it.
    func sendText(_ text: String, play: Int)
    /// Stops the message in flight; its `.stopped` carries its own number.
    func stopText()
    /// Every event names the play it is about, as on
    /// `AudioStreamTransmitCapable`, so a late event from the message before
    /// cannot be taken for the one on the air. May be called from any thread.
    var onTextSendEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)? { get set }
    /// The characters of `text` the modem will not be handed.
    func textModemUnsendable(in text: String) -> [Character]
    /// Why nothing is handed to the radio's own modem at all — a road not yet
    /// proven on the air — in words for the operator. This road's alone: it
    /// never stops this app's tones (`RTTYTonesCapable.rttySendRefusal` is
    /// theirs, and never stops this road). Additive: the default is nil, so a
    /// driver that says nothing sends.
    var textModemSendRefusal: String? { get }
}

extension TextModemCapable {
    var textModemUnreadyReason: String? { nil }
    var textModemSendRefusal: String? { nil }
}

/// The sound-card path: plays a clip to an output device and keys the radio
/// around it. A protocol so `RadioController` is tested against a fake.
protocol VoicePlaying: AnyObject {
    /// `deviceUID` nil = the system default output. `keyRadio`, when given, is
    /// called with `true` `leadMs` before the first sample and `false`
    /// `tailMs` after the last; nil means VOX — never key. `onEvent` fires
    /// `.started` when audio begins and one terminal event at the end.
    func play(_ audio: VoiceAudio, deviceUID: String?, gain: Float,
              keyRadio: (@Sendable (Bool) -> Void)?, leadMs: Int, tailMs: Int,
              onEvent: @escaping @Sendable (TransmitAudioEvent) -> Void)
    func stop()
}
