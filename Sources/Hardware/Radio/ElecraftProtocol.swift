import Foundation

/// Which radio in the Elecraft family answered. The one place a per-model
/// difference lives, because the memory count, the play sequence and the CW
/// keying path all depend on it.
enum ElecraftModel: Equatable, Sendable {
    case k3
    case kx3
    case kx2

    /// Whether this is one of the two portables. They share a switch map, a
    /// memory count and a keying path, so almost every decision is this
    /// question rather than which of the two answered.
    var isKX: Bool { self == .kx2 || self == .kx3 }
}

/// The data sub-modes `DT` names — "0 (DATA A), 1 (AFSK A), 2 (FSK D), or
/// 3 (PSK D)" (Pgmrs Ref G5).
enum ElecraftDataSubMode: Int, Equatable, Sendable {
    case dataA = 0
    case afskA = 1
    case fskD = 2
    case pskD = 3
}

/// The Elecraft CAT protocol itself: the byte strings the family speaks, and
/// the parsers for what it says back. ASCII commands terminated with `;`,
/// 38400-8N1 by default.
///
/// Verified against the Elecraft **Programmer's Reference revisions F2 and G5**
/// (identical for these commands), banked as
/// `docs/research/k3_programmers_reference_g5.txt`.
///
/// Pure and stateless on purpose. Two drivers speak this protocol over the same
/// wire and differ only in what they do with it — a K3/K3S is keyed on its own
/// control lines, a KX3/KX2 through the radio's keyer (Article 11, and
/// `docs/research/kx_cw_keying.md` for why) — so everything neither of them
/// owns exclusively lives here, where one test proves it for both.
enum ElecraftProtocol {

    static let baudRates = [4800, 9600, 19200, 38400]

    // MARK: Commands (pure builders — unit tested)

    static let cmdPollIF = "IF;"
    static let cmdPollKS = "KS;"
    static let cmdAutoInfoOff = "AI0;"
    static let cmdExtendedMode = "K31;"
    static let cmdPollOptions = "OM;"
    static let cmdPollIcons = "IC;"

    /// Sent once when the link opens. AI0 = deterministic polling; K31 = K3
    /// extended response mode; OM = which model answered and which option
    /// modules are fitted.
    static let setupCommands = cmdAutoInfoOff + cmdExtendedMode + cmdPollOptions

    /// IF = freq/mode/TX; KS = keyer speed; IC = icons, which carry the voice
    /// playback flag and the message bank.
    static let pollCommands = cmdPollIF + cmdPollKS + cmdPollIcons

    /// `RX` — "Terminates transmit in all modes, including message play and
    /// repeating messages" (Pgmrs Ref G5). One command, three jobs: it stops a
    /// voice memory playing, it unkeys after a recording from the Mac, and on a
    /// radio keyed through its own keyer it aborts CW.
    static let cmdReceive = "RX;"
    /// `TX` — "Same as activating PTT or using the XMIT switch. Applies to all
    /// modes except direct data, i.e. FSK-D and PSK-D" (Pgmrs Ref G5). Sent by
    /// the sound-card player before a recording, never at connect.
    static let cmdTransmit = "TX;"

    static func cmdSetFrequency(hz: Int) -> String {
        String(format: "FA%011d;", max(0, hz))
    }

    /// `KSnnn;` — "nnn is 008-050 (8-50 WPM)" (Pgmrs Ref G5), which is exactly
    /// the clamp.
    static func cmdSetKeyerSpeed(wpm: Int) -> String {
        String(format: "KS%03d;", min(50, max(8, wpm)))
    }

    /// MD command for an app mode; "SSB" resolves to the conventional
    /// sideband for the frequency (USB at/above 10 MHz, LSB below).
    ///
    /// `model` decides exactly one thing. G5's `MD` entry says "FM mode does
    /// not apply to the KX2", so a KX2 is never sent `MD4` — the same shape as
    /// the QMX driver refusing to emit a mode digit its radio does not have.
    /// It defaults to the model that has every mode, so the K3's callers and
    /// their tests are unaffected.
    static func cmdSetMode(rawMode: String, frequencyHz: Int, model: ElecraftModel = .k3) -> String? {
        let digit: Character? = switch rawMode.uppercased() {
        case "CW": "3"
        case "USB": "2"
        case "LSB": "1"
        case "SSB": frequencyHz >= 10_000_000 ? "2" : "1"
        case "RTTY", "DIGI": "6"
        case "AM": "5"
        case "FM": model == .kx2 ? nil : "4"
        default: nil
        }
        return digit.map { "MD\($0);" }
    }

    // MARK: Text — the radios' own CW/data modem (pure builders, unit tested)

    /// `TB;` — "Received Text Read/Transmit Text Count; GET only" (Pgmrs Ref
    /// G5). Read by `parseTB`, cut from the stream by its count in
    /// `ElecraftSession`.
    static let cmdPollText = "TB;"
    /// `TQ;` — "the preferred way to check RX/TX status since it requires far
    /// fewer bytes than an IF response" (Pgmrs Ref G5).
    static let cmdPollTransmit = "TQ;"
    /// `KY` carrying EOT — "^D (EOT, ASCII 04) Quickly terminates transmission;
    /// use with CW-to-DATA" (Pgmrs Ref G5, `KY`).
    static let cmdEndOfText = "KY \u{04};"
    /// `KY;` GET — "KYn; where n is 0 (CW text buffer not full) or 1 (buffer
    /// full)" (Pgmrs Ref G5).
    static let cmdPollBuffer = "KY;"
    /// `DT;` GET — the data sub-mode.
    static let cmdPollDataSubMode = "DT;"

    /// "`KY*[text];` where `*` is normally a BLANK and `[text]` is 0 to 24
    /// characters" (Pgmrs Ref G5).
    static let maxTextCharacters = 24

    /// **Always the blank form, never `KYW`.** G5: "If `*` is a W (for
    /// 'wait'), processing of any following host commands will be delayed
    /// until the current message has been sent … e.g., KS (keyer speed)."
    /// Deferring a speed change is exactly what Article 11 forbids, so the
    /// wait form is not merely unused here — it must never be built.
    static func cmdSendText(_ chunk: String) -> String { "KY \(chunk);" }

    /// `DTn;` — "0 (DATA A), 1 (AFSK A), 2 (FSK D), or 3 (PSK D)" (Pgmrs Ref
    /// G5). "Use DT only when the transceiver is in DATA mode; otherwise, the
    /// returned value may not be valid."
    static func cmdSetDataSubMode(_ subMode: ElecraftDataSubMode) -> String {
        "DT\(subMode.rawValue);"
    }

    /// Cut a message into packets the radio will accept whole.
    ///
    /// Breaks on the last space inside the window when there is one, and keeps
    /// that space at the end of the chunk it closes — a break that dropped it
    /// would run two words together on the air. A single word longer than a
    /// packet has to be cut somewhere, and is cut at the limit rather than
    /// discarded. (Moved here from `ElecraftKXDriver.chunks`, which still
    /// names it, so the K3's modem cuts its packets exactly as a KX does.)
    static func kyChunks(for text: String) -> [String] {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else { return [] }

        var remaining = Substring(cleaned)
        var chunks: [String] = []
        while !remaining.isEmpty {
            guard remaining.count > maxTextCharacters else {
                chunks.append(String(remaining))
                break
            }
            let windowEnd = remaining.index(remaining.startIndex, offsetBy: maxTextCharacters)
            let window = remaining[remaining.startIndex..<windowEnd]
            let breakAt = window.lastIndex(of: " ").map { remaining.index(after: $0) } ?? windowEnd
            chunks.append(String(remaining[remaining.startIndex..<breakAt]))
            remaining = remaining[breakAt...]
        }
        return chunks
    }

    /// The characters `KY` reads as something other than text to send, from
    /// G5's `KY` entry: the six prosigns ("( KN + AR = BT % AS * SK ! VE"),
    /// `<` ("Puts the K3 into TX TEST mode"), `>` ("Returns the K3 to TX
    /// NORM mode"), `@` ("normally terminates any CW message"), and `;`, which
    /// ends the packet itself. Read only by `modemText` — see there.
    static let modemCommandCharacters: Set<Character> = ["(", "+", "=", "%", "*", "!", "<", ">", "@", ";"]

    /// Text as the radio's modem may be handed it: upper case, with every
    /// command character above and every control character (EOT among them,
    /// "Quickly terminates transmission") left out. A message can then never
    /// put the radio in TX TEST, end itself early, or run into the command
    /// after it.
    ///
    /// **Called by tests only** (`testModemTextNeverCarriesTestModeOrASemicolon`).
    /// Both drivers filter a message with their own whitelist,
    /// `isCertainlySendable`, after turning every whitespace character into a
    /// space — stricter: it keeps only letters, figures, the space and
    /// `/ ? . , -`, so every character left out here is left out there. This
    /// list and its test stay as the record of what G5 says `KY` reads as a
    /// command — the characters the whitelist must never let through.
    static func modemText(_ text: String) -> String {
        String(text.uppercased().filter { character in
            !modemCommandCharacters.contains(character)
                && !character.unicodeScalars.contains { $0.properties.generalCategory == .control }
        })
    }

    // MARK: Response parsing (pure — unit tested)

    /// `TBtrrs;` — "t is the count of buffered CW/data characters remaining to
    /// be sent (from KY packets); rr is the count of received CW/data
    /// characters available (00-40), and s is the corresponding
    /// variable-length receive text string … the response is TB000;" (Pgmrs
    /// Ref G5). Nil unless exactly `rr` characters and the closing semicolon
    /// follow the count — "semicolons … can appear in the text string", so the
    /// count, not the first `;`, is where the text ends.
    static func parseTB(_ response: String) -> (pending: Int, text: String)? {
        // Counted in scalars, one per byte as the session decodes them (ISO
        // Latin-1): a received CR LF is two characters to the radio but one
        // Swift `Character`.
        let scalars = Array(response.unicodeScalars)
        guard let count = textReplyCount(scalars),
              scalars.count == textReplyHeaderLength + count + 1, scalars.last == ";" else { return nil }
        var text = String.UnicodeScalarView()
        text.append(contentsOf: scalars[textReplyHeaderLength..<(textReplyHeaderLength + count)])
        return (pending: Int(scalars[2].value - 0x30), text: String(text))
    }

    /// `TB` and its three digits: `t`, then `rr`.
    static let textReplyHeaderLength = 5

    /// The received-text count `rr` of a `TB` reply, read from its header
    /// alone — nil unless the scalars begin `TB` and three digits. What
    /// `ElecraftSession` reads to know where a text reply ends. `TBX` (the
    /// KX's transmitted-text read) and anything else is nil.
    ///
    /// G5 gives `rr` as "the count of received CW/data characters available
    /// (00-40)". A header promising more is not a text reply — a line that
    /// lost bytes, or noise — and has no count: the session then cuts it at
    /// its first semicolon, so it cannot hold the replies behind it while
    /// characters that will never come fail to arrive.
    static func textReplyCount(_ scalars: some Collection<Unicode.Scalar>) -> Int? {
        let head = Array(scalars.prefix(textReplyHeaderLength))
        guard head.count == textReplyHeaderLength, head[0] == "T", head[1] == "B",
              head[2...].allSatisfy({ (0x30...0x39).contains($0.value) }) else { return nil }
        let count = Int(head[3].value - 0x30) * 10 + Int(head[4].value - 0x30)
        return count <= maxReceivedTextCount ? count : nil
    }

    /// The most received characters a `TB` reply carries: "(00-40)" (G5).
    static let maxReceivedTextCount = 40

    /// `TQ0;` (receive) or `TQ1;` (transmit). "TQ1 will be returned even
    /// during pseudo-transmit conditions such as TX TEST" (Pgmrs Ref G5).
    static func parseTQ(_ response: String) -> Bool? {
        switch response {
        case "TQ0;": false
        case "TQ1;": true
        default: nil
        }
    }

    /// `DTn;` → the data sub-mode.
    static func parseDT(_ response: String) -> ElecraftDataSubMode? {
        let chars = Array(response)
        guard chars.count == 4, response.hasPrefix("DT"), chars[3] == ";",
              let digit = chars[2].wholeNumberValue else { return nil }
        return ElecraftDataSubMode(rawValue: digit)
    }

    /// True when the radio says its CW buffer is full. Nil for anything that
    /// is not a `KY` status — including the bare `KY;` a driver itself
    /// writes, which is three characters and must never be read as an answer.
    ///
    /// K2 extended mode adds a third value, 2, meaning the buffer is empty
    /// *and* the previous string has finished sending; it is read the same way
    /// as 0 here, because both mean "there is room".
    static func parseKY(_ response: String) -> Bool? {
        guard response.hasPrefix("KY"), response.count >= 4 else { return nil }
        switch Array(response)[2] {
        case "0", "2": return false
        case "1": return true
        default: return nil
        }
    }

    /// `IF[f]*****+yyyyrx*00tmvspbd1*;` — freq at [2..12], TX flag at 28, mode at 29.
    static func parseIF(_ response: String) -> RadioState? {
        let chars = Array(response)
        guard chars.count >= 31, chars[0] == "I", chars[1] == "F" else { return nil }
        guard let freq = Int(String(chars[2..<13])) else { return nil }
        guard let mode = K3Mode(rawValue: chars[29]) else { return nil }
        return RadioState(
            frequencyHz: freq,
            rawMode: mode.rawMode,
            isTransmitting: chars[28] == "1"
        )
    }

    /// `FAnnnnnnnnnnn;` → Hz.
    static func parseFA(_ response: String) -> Int? {
        guard response.hasPrefix("FA"), response.count >= 13 else { return nil }
        return Int(String(Array(response)[2..<13]))
    }

    /// `MDn;` → mode.
    static func parseMD(_ response: String) -> K3Mode? {
        guard response.hasPrefix("MD"), response.count >= 3 else { return nil }
        return K3Mode(rawValue: Array(response)[2])
    }

    /// `KSnnn;` → WPM. "nnn is 008-050 (8-50 WPM)" (Pgmrs Ref G5), so a
    /// reading outside that range is not the radio speaking — it is line
    /// noise, and RF on the serial cable during a transmission is the classic
    /// source. It is rejected here rather than clamped: clamping is how a
    /// flipped bit ("KS015;" → "KS815;") became a real 50 WPM on the front
    /// panel, because the app adopted the reading and wrote it back through
    /// `cmdSetKeyerSpeed`'s clamp. The next poll is half a second away.
    static func parseKS(_ response: String) -> Int? {
        guard response.hasPrefix("KS"), response.count >= 5,
              let wpm = Int(String(Array(response)[2..<5])),
              (8...50).contains(wpm) else { return nil }
        return wpm
    }

    /// `OM` — installed option modules, and on the KX models a product
    /// identifier. Both variants carry a 12-character field; the reference
    /// prints the K3 example with a space after `OM`, so one is tolerated.
    ///
    /// K3/K3S: `APXSDFfLVR--`, index 4 = `D` when the KDVR3 recorder is fitted.
    /// KX3/KX2: `APF---TBXI0n`, where `0n` is `01` for a KX2 and `02` for a KX3
    /// — neither has a `D` position, because the recorder is built in.
    ///
    /// **The KX branch also insists index 4 is not `D`, which the discriminator
    /// does not strictly need.** The reference reserves the K3's trailing dashes
    /// "for future module letters and product ID", so a later K3 could report an
    /// identifier where only a KX reports one today. The two families play a
    /// memory with different command sequences — and are now keyed by different
    /// drivers — so a K3 read as a KX would be sent bytes from the wrong table.
    /// No KX can carry a `D` at index 4 — it is a reserved dash there — so this
    /// rejects nothing real, and it keeps a recorder-equipped K3 resolving as a
    /// K3 whatever lands in 10–11.
    static func parseOM(_ response: String) -> (model: ElecraftModel, voice: VoiceKeyerStatus)? {
        guard response.hasPrefix("OM") else { return nil }
        var body = response.dropFirst(2)
        if body.hasSuffix(";") { body = body.dropLast() }
        let field = Array(body.trimmingCharacters(in: .whitespaces))
        guard field.count >= 12 else { return nil }

        if field[4] != "D", field[10] == "0" {
            if field[11] == "1" { return (.kx2, .available(count: 2)) }
            if field[11] == "2" { return (.kx3, .available(count: 2)) }
        }
        return (.k3, field[4] == "D" ? .available(count: 8) : .notInstalled)
    }

    /// `ICabcde;` — five 8-bit flag bytes. Byte a bit B2 is "MSG is playing"
    /// and bit B3 is the message bank (0 = bank 1). B7 is always 1 so that no
    /// control character reaches the host, which is why this reads unicode
    /// scalar values rather than `asciiValue`: the transport decodes ISO
    /// Latin-1, so every byte becomes exactly one scalar in 0x00...0xFF.
    ///
    /// The bank is meaningful only on a K3; a KX has no message banks and its
    /// caller ignores that half.
    static func parseIC(_ response: String) -> (playing: Bool, bank: Int)? {
        let scalars = Array(response.unicodeScalars)
        guard scalars.count >= 8, scalars[0] == "I", scalars[1] == "C" else { return nil }
        let a = scalars[2].value
        return (playing: (a >> 2) & 1 == 1, bank: (a >> 3) & 1 == 1 ? 2 : 1)
    }
}
