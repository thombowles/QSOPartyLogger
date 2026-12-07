import Foundation

/// The DX Lab Suite Commander TCP protocol, as WSJT-X speaks it.
///
/// WSJT-X is the client: it writes `<command:N>Name<parameters:M>` followed by
/// M bytes of `<name:len>value` tokens, and reads bare `<CmdFreq:9>14074.000`
/// style replies. Every literal here is from
/// `docs/research/wsjtx/DXLabSuiteCommanderTransceiver.cpp`. No socket: the
/// listener feeds bytes in and writes the replies out.

/// One request from WSJT-X.
enum CommanderRequest: Equatable, Sendable {
    case getFrequency, getTXFrequency, getSplit, getMode, getTX
    case setFrequency(hz: Int)
    /// The mode as WSJT-X wrote it, e.g. "DATA-U".
    case setFrequencyAndMode(hz: Int, mode: String)
    case setMode(String)
    /// CmdTX (true) or CmdRX (false).
    case transmit(Bool)
    /// CmdQSXSplit, or CmdSplit with anything but `off`: split is asked for,
    /// and is not supported.
    case split
    /// `CmdSplit` with `off` — what WSJT-X writes with every mode change when
    /// its Split is None or Fake It (`do_tx_frequency (0, …)`, .cpp 239–242).
    /// Nothing to do: the app never has split on.
    case splitOff
    case unknown(String)
}

/// Turns the byte stream into requests. Incomplete tails are kept for the next read.
///
/// Strict framing (ruling R13): at every command boundary the bytes must be
/// the start of `<command:N>Name<parameters:M>`. WSJT-X's client writes
/// nothing else — every write is one whole command (`simple_command` and
/// `command_with_reply` in the banked `.cpp`), with nothing between commands.
/// Anything else — an HTTP request a web page aimed at this port, a stray
/// newline, a header that does not parse, a tail past `bufferLimit` — is a
/// protocol violation: the read it arrives in yields nothing, `violated` is
/// set for good, and the caller drops the connection.
struct CommanderParser: Sendable {
    private var buffer: [UInt8] = []
    /// The stream broke the framing; nothing more is parsed from it.
    private(set) var violated = false

    /// The longest tail kept; a legitimate command is far shorter than this.
    static let bufferLimit = 4096
    /// The longest `<name:len>` header looked for before giving up on it.
    private static let headerLimit = 32

    private static let commandOpen = Array("<command:".utf8)
    private static let parametersOpen = Array("<parameters:".utf8)

    mutating func feed(_ data: Data) -> [CommanderRequest] {
        guard !violated else { return [] }
        buffer.append(contentsOf: data)
        var out: [CommanderRequest] = []
        var pos = 0
        scan: while pos < buffer.count {
            // `<command:N>Name`, at the boundary and nowhere else.
            switch Self.opens(Self.commandOpen, in: buffer, at: pos) {
            case .malformed: return violate()
            case .incomplete: break scan
            case .token: break
            }
            switch Self.token(in: buffer, at: pos) {
            case .incomplete:
                break scan
            case .malformed:
                return violate()
            case .token(_, let commandValue, let afterCommand):
                // ...followed at once by `<parameters:M>` and its M units.
                switch Self.opens(Self.parametersOpen, in: buffer, at: afterCommand) {
                case .malformed: return violate()
                case .incomplete: break scan
                case .token: break
                }
                switch Self.token(in: buffer, at: afterCommand) {
                case .incomplete:
                    break scan
                case .malformed:
                    return violate()
                case .token(_, let params, let end):
                    let commandName = String(decoding: commandValue, as: UTF8.self)
                    out.append(Self.request(named: commandName, parameters: params))
                    pos = end
                }
            }
        }
        buffer.removeSubrange(0..<pos)
        if buffer.count > Self.bufferLimit { return violate() }
        return out
    }

    /// The stream broke the framing: nothing from this read, nothing ever again.
    private mutating func violate() -> [CommanderRequest] {
        violated = true
        buffer.removeAll()
        return []
    }

    /// Whether the bytes at `at` begin with `opening`: `.token` when they do,
    /// `.incomplete` when what is there so far is a true prefix of it, and
    /// `.malformed` at the first byte that differs.
    private static func opens(_ opening: [UInt8], in bytes: [UInt8], at: Int) -> Token {
        let available = min(opening.count, bytes.count - at)
        for k in 0..<available where bytes[at + k] != opening[k] { return .malformed }
        return available < opening.count ? .incomplete : .token(name: "", value: [], next: at)
    }

    // MARK: Tokenizer

    private enum Token {
        case token(name: String, value: [UInt8], next: Int)
        case incomplete
        case malformed
    }

    /// One `<name:len>value` at `at`, which must be a `<`.
    private static func token(in bytes: [UInt8], at: Int) -> Token {
        var i = at + 1
        let limit = min(bytes.count, at + headerLimit)
        while i < limit, bytes[i] != UInt8(ascii: ">") { i += 1 }
        if i >= limit || bytes[i] != UInt8(ascii: ">") {
            return bytes.count - at < headerLimit ? .incomplete : .malformed
        }
        let header = String(decoding: bytes[(at + 1)..<i], as: UTF8.self)
        let parts = header.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty,
              let length = Int(parts[1]), length >= 0, length <= bufferLimit else { return .malformed }
        let valueStart = i + 1
        guard let valueEnd = byteEnd(of: length, in: bytes, from: valueStart) else { return .incomplete }
        return .token(name: String(parts[0]), value: Array(bytes[valueStart..<valueEnd]), next: valueEnd)
    }

    /// Where a value of `units` UTF-16 code units, starting at `from`, ends in
    /// `bytes`; nil if the buffer does not yet hold all of it.
    ///
    /// WSJT-X writes `QString::size()` for every declared length (cpp lines 93-94,
    /// 214-215, 220-221, 251-252) and then sends the text as UTF-8 bytes
    /// (`toLocal8Bit`, line 454), so a locale's multibyte group separator makes the
    /// byte count larger than the declared count. A four-byte scalar is two units.
    /// A byte that is not valid UTF-8 counts as one unit, so garbage cannot stall
    /// the parser; a multibyte scalar cut short by the end of the buffer is
    /// incomplete (wait for the next read).
    private static func byteEnd(of units: Int, in bytes: [UInt8], from: Int) -> Int? {
        var pos = from
        var counted = 0
        while counted < units {
            guard pos < bytes.count else { return nil }
            let lead = bytes[pos]
            let continuations: Int
            switch lead {
            case 0xC2...0xDF: continuations = 1
            case 0xE0...0xEF: continuations = 2
            case 0xF0...0xF4: continuations = 3
            default: continuations = 0   // ASCII, a stray continuation, or an invalid lead
            }
            var width = 1
            var scalarUnits = 1
            if continuations > 0 {
                let available = min(continuations, bytes.count - pos - 1)
                var valid = true
                for k in 1...max(available, 1) where available > 0 {
                    if bytes[pos + k] & 0xC0 != 0x80 { valid = false; break }
                }
                if valid {
                    if available < continuations { return nil }
                    width = continuations + 1
                    scalarUnits = continuations == 3 ? 2 : 1
                }
            }
            pos += width
            counted += scalarUnits
        }
        return pos
    }

    /// Every token in a parameters block, in order, as name to value text.
    private static func tokens(in params: [UInt8]) -> [(name: String, value: String)] {
        var out: [(String, String)] = []
        var pos = 0
        while pos < params.count {
            guard let start = params[pos...].firstIndex(of: UInt8(ascii: "<")) else { break }
            switch token(in: params, at: start) {
            case .token(let name, let value, let next):
                out.append((name, String(decoding: value, as: UTF8.self)))
                pos = next
            case .incomplete, .malformed:
                pos = start + 1
            }
        }
        return out
    }

    /// Every ASCII digit of a frequency value, read as an integer: WSJT-X always
    /// writes three decimals of kHz, so the digits are hertz whatever the locale.
    private static func hertz(_ value: String) -> Int? {
        let digits = value.unicodeScalars.filter { $0.value >= 0x30 && $0.value <= 0x39 }
        return digits.isEmpty ? nil : Int(String(String.UnicodeScalarView(digits)))
    }

    private static func request(named name: String, parameters: [UInt8]) -> CommanderRequest {
        let params = tokens(in: parameters)
        func value(_ key: String) -> String? { params.first { $0.name == key }?.value }
        switch name {
        case "CmdGetFreq": return .getFrequency
        case "CmdGetTXFreq": return .getTXFrequency
        case "CmdSendSplit": return .getSplit
        case "CmdSendMode": return .getMode
        case "CmdSendTx": return .getTX
        case "CmdTX": return .transmit(true)
        case "CmdRX": return .transmit(false)
        case "CmdSetFreq":
            guard let hz = value("xcvrfreq").flatMap(hertz) else { return .unknown(name) }
            return .setFrequency(hz: hz)
        case "CmdSetFreqMode":
            guard let hz = value("xcvrfreq").flatMap(hertz), let mode = value("xcvrmode") else { return .unknown(name) }
            return .setFrequencyAndMode(hz: hz, mode: mode)
        case "CmdSetMode":
            guard let mode = value("1") else { return .unknown(name) }
            return .setMode(mode)
        case "CmdQSXSplit": return .split
        case "CmdSplit": return value("1")?.lowercased() == "off" ? .splitOff : .split
        default: return .unknown(name)
        }
    }
}

/// What the app answers. Replies carry no terminator (the C++ reads whatever one read returns).
enum CommanderReply {
    static func frequency(hz: Int) -> Data { reply("CmdFreq", kilohertz(hz)) }
    static func txFrequency(hz: Int) -> Data { reply("CmdTXFreq", kilohertz(hz)) }
    static func split(_ on: Bool) -> Data { reply("CmdSplit", on ? "ON" : "OFF") }
    static func mode(_ commanderMode: String) -> Data { reply("CmdMode", commanderMode) }
    static func tx(_ on: Bool) -> Data { reply("CmdTX", on ? "ON" : "OFF") }

    private static func reply(_ name: String, _ value: String) -> Data {
        Data("<\(name):\(value.utf8.count)>\(value)".utf8)
    }

    /// `n.nnn` kHz, as the C++ reads it with the C locale.
    /// No real frequency is negative: one is answered as 0, never as a
    /// malformed number (or a trap in the padding below).
    private static func kilohertz(_ hz: Int) -> String {
        let hz = max(0, hz)
        let fraction = String(hz % 1000)
        return "\(hz / 1000)." + String(repeating: "0", count: 3 - fraction.count) + fraction
    }
}

/// Commander's mode names against the app's.
enum CommanderMode {
    /// What to hand `RadioController.setMode`.
    static func radioMode(for commanderMode: String) -> String {
        switch commanderMode {
        case "DATA-U", "DATA-L": return ModeCatalog.dataModeToken
        case "CW-R": return "CW"
        case "RTTY-R": return "RTTY"
        default: return commanderMode
        }
    }

    /// What to tell WSJT-X. Every driver reports the data mode as "RTTY".
    static func commanderMode(forRadio rawMode: String?) -> String {
        switch rawMode {
        case "RTTY": return "DATA-U"
        case "USB", "LSB", "CW", "AM", "FM": return rawMode!
        default: return "USB"
        }
    }
}
