import Foundation

/// The TCI command grammar, as text: builders for what the app sends and a
/// parser for what a server sends. Pure — unit tested without a transport.
///
/// Written against *TCI Protocol 2.1*, Expert Electronics, September 2026
/// (github.com/ExpertSDR3/TCI at commit 6cbccdd7, banked as
/// `docs/research/tci_protocol_2_1.pdf`). Section numbers below are that
/// document's. Where a server's behaviour differs from it, the difference and
/// its source are in `docs/research/tci_sources.md`.
enum TCIProtocol {

    // MARK: Parsing (3.1, 4.7)

    /// One command: its name, lower-cased ("The case of letters does not
    /// matter", 3.1), and its arguments as sent.
    struct Command: Equatable {
        let name: String
        let args: [String]
    }

    /// Splits a text frame into commands. 3.1: name, `:`, arguments separated
    /// by `,`, and `;` to end. 4.7 note 1: "Empty arguments are discarded
    /// during parsing." Anything without a name is dropped; nothing here can
    /// fail, because a server's bad line must never stop the ones after it.
    static func parse(_ text: String) -> [Command] {
        var commands: [Command] = []
        for piece in text.split(separator: ";", omittingEmptySubsequences: true) {
            let body = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            let name: String
            var args: [String] = []
            if let colon = body.firstIndex(of: ":") {
                name = body[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                args = body[body.index(after: colon)...]
                    .split(separator: ",", omittingEmptySubsequences: true)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            } else {
                name = body.lowercased()
            }
            guard !name.isEmpty else { continue }
            commands.append(Command(name: name, args: args))
        }
        return commands
    }

    /// 4.7 note 3: "A logical argument is true if it equals true or 1 in any
    /// case; any other value is considered false."
    static func bool(_ arg: String) -> Bool {
        arg.lowercased() == "true" || arg == "1"
    }

    // MARK: Builders (4.2)

    /// `VFO:arg1,arg2,arg3;` — receiver, channel, Hz. Always channel 0 (VFO A).
    static func vfo(trx: Int, hz: Int) -> String { "vfo:\(trx),0,\(hz);" }

    /// `MODULATION:arg1,arg2;` — receiver, mode name.
    static func modulation(trx: Int, name: String) -> String { "modulation:\(trx),\(name);" }

    /// `VFO:arg1,arg2;` — the read form: receiver, channel.
    static func readVFO(trx: Int) -> String { "vfo:\(trx),0;" }

    /// `MODULATION:arg1;` — the read form.
    static func readModulation(trx: Int) -> String { "modulation:\(trx);" }

    /// `CW_MACROS_SPEED;` — the read form.
    static let readMacroSpeed = "cw_macros_speed;"

    /// `DIGL_OFFSET;` — the read form (4.2, "Adjust the frequency offset for
    /// DIGL mode"; reply `DIGL_OFFSET:arg1;`, Hz). A read keys nothing.
    static let readDIGLOffset = "digl_offset;"

    /// `CW_MACROS_SPEED:arg1;` — the speed text is sent at, 1…60 WPM.
    static func macroSpeed(_ wpm: Int) -> String { "cw_macros_speed:\(wpm);" }

    /// `CW_KEYER_SPEED:arg1;` — the paddle keyer's speed. The document keeps
    /// it apart from the macro speed, so a speed change sets both.
    static func keyerSpeed(_ wpm: Int) -> String { "cw_keyer_speed:\(wpm);" }

    /// `CW_MACROS_STOP;` — "Immediate stop of CW transmission."
    static let cwStop = "cw_macros_stop;"

    // MARK: Builders — transmit audio (4.2 `TRX`, 4.3)

    /// `AUDIO_SAMPLERATE:arg1;` — the rate of the audio stream, both ways.
    static let audioRate48k = "audio_samplerate:48000;"

    /// `AUDIO_START:arg1;` — starts the audio stream for a receiver. The
    /// document makes the `tci` transmit source conditional on it.
    static func audioStart(trx: Int) -> String { "audio_start:\(trx);" }

    /// `AUDIO_STOP:arg1;`
    static func audioStop(trx: Int) -> String { "audio_stop:\(trx);" }

    /// `TRX:arg1,arg2,arg3;` — receiver, transmit on or off, and when keying,
    /// where the audio comes from: `tci` is the stream this connection
    /// carries, instead of the microphone.
    static func key(trx: Int, on: Bool) -> String {
        on ? "trx:\(trx),true,tci;" : "trx:\(trx),false;"
    }

    /// `TRX:arg1,arg2;` — the same command with no audio source, the
    /// document's own first example (`TRX:0,true;`): key for a program whose
    /// audio reaches the radio by another road. "If an argument is absent,
    /// the signal is taken from the microphone" is the document's rule;
    /// AetherSDR's is that a key with no source on a digital mode takes the
    /// radio's DAX transmit path (`trxWantsAudio`, `TciServer.cpp` at
    /// 0bd3a8f373 — see `docs/research/tci_sources.md`).
    static func programKey(trx: Int, on: Bool) -> String {
        on ? "trx:\(trx),true;" : "trx:\(trx),false;"
    }

    // MARK: CW text (3.2.1)

    /// Characters that must not reach the wire inside macro text. `:` `,`
    /// `;` are the protocol's own separators; the document gives replacements
    /// (`^` `~` `*`) for the server to convert back, but a server that does
    /// not would key the replacement, so they are removed instead. `<` and
    /// `>` change the speed by 5 WPM and `|` runs letters together — a stray
    /// one in a message would change what goes on the air.
    private static let cwStripped: Set<Character> = [":", ",", ";", "<", ">", "|"]

    /// Upper-cased, with the characters above removed and whitespace runs
    /// collapsed to one space.
    static func cleanCWText(_ text: String) -> String {
        String(text.uppercased().filter { !cwStripped.contains($0) })
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// `CW_MACROS:arg1,arg2;` — receiver, text. `nil` when cleaning leaves
    /// nothing to send.
    static func cwMacro(trx: Int, text: String) -> String? {
        let cleaned = cleanCWText(text)
        return cleaned.isEmpty ? nil : "cw_macros:\(trx),\(cleaned);"
    }

    // MARK: Modes

    /// A server's mode name → the app's ADIF-style mode. 4.1 says only that
    /// "the modulation is conveyed by the name"; the names are the ones the
    /// document's examples use (AM, LSB, USB, FM, NFM, DIGL, DIGU) and the
    /// ones AetherSDR lists. An unknown name passes through upper-cased, so a
    /// mode this table has never heard of still shows as itself. The three
    /// data modes are all `RTTY` here; the driver keeps the server's own name
    /// beside it, for the sideband and the mark.
    ///
    /// The phone modes are the app's voice modes, so the recordings gate
    /// reads them as the direct Flex connection reads the same radio's
    /// (2026-12-17): `nfm` is FM, and AetherSDR's `sam` (its list,
    /// `TciProtocol.cpp` 397; the radio's "Synchronous Amplitude
    /// Modulation", flex_smartsdr_supported_modes.txt) is AM. `dsb` is on
    /// that list with no banked meaning, and `wfm` on none: both pass
    /// through, and are refused.
    static func appRawMode(tciName: String) -> String {
        switch tciName.lowercased() {
        case "cw", "cwr": "CW"
        case "fm", "nfm": "FM"
        case "am", "sam": "AM"
        case "digu", "digl", "rtty": "RTTY"
        default: tciName.uppercased()
        }
    }

    /// The sideband of a server's data mode — `digl`, `digu` (4.2
    /// `MODULATION`; the document's own names) — and nil for every other
    /// mode, including a server's own `rtty`: what is known of that mode
    /// (AetherSDR's) is stated by the driver's `rttyDialRelation`.
    static func dataSideband(tciName: String) -> DataSideband? {
        switch tciName.lowercased() {
        case "digl": .lower
        case "digu": .upper
        default: nil
        }
    }

    /// The app's mode → the name to send, or `nil` to send nothing. "SSB"
    /// resolves to the conventional sideband for the frequency — upper at and
    /// above 10 MHz, lower below — as every driver here does (Article 13).
    ///
    /// "RTTY" is the lower data mode, `digl`, where the app's own tones put
    /// the mark 2125 Hz below the dial (design 2026-12-09, "The mark
    /// frequency") — unless `serversOwnRTTY` says this server's own `rtty`
    /// is a mode whose mark is known (AetherSDR's, the FlexRadio's RTTY
    /// mode; `docs/research/tci_sources.md`, "The server's own RTTY mode")
    /// and the server lists it: then `rtty`, as the operator asked on
    /// 2026-12-15. "DIGI" — FT8, FT4, PSK31, a linked program's data mode —
    /// stays on the upper one, `digu`.
    ///
    /// `offered` is the server's `MODULATIONS_LIST`, lower-cased. Empty means
    /// the list has not arrived, not that nothing is allowed; a non-empty list
    /// that lacks the name means the server does not have that mode.
    static func tciName(forAppMode mode: String, frequencyHz: Int, offered: Set<String>,
                        serversOwnRTTY: Bool = false) -> String? {
        let name: String
        switch mode.uppercased() {
        case "CW": name = "cw"
        case "USB": name = "usb"
        case "LSB": name = "lsb"
        case "SSB": name = frequencyHz >= 10_000_000 ? "usb" : "lsb"
        case "RTTY": name = serversOwnRTTY && offered.contains("rtty") ? "rtty" : "digl"
        case "DIGI": name = "digu"
        case "AM": name = "am"
        case "FM": name = !offered.contains("fm") && offered.contains("nfm") ? "nfm" : "fm"
        default: return nil
        }
        return offered.isEmpty || offered.contains(name) ? name : nil
    }
}
