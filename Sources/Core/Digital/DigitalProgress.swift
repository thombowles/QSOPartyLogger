import Foundation

// Where the contact WSJT-X is making stands, in words — the decode list's
// contact line. A pure model: no UI, no socket. It is built only from what
// WSJT-X itself reports — its Status (DX call, Tx enabled, transmitting, the
// Tx watchdog, the message it is sending), the decodes addressed to this
// station, and the contacts it logs. Nothing is inferred that WSJT-X did not
// say: a message this file cannot name is shown as sent, unnamed.
//
// Provenance (`docs/research/wsjtx/wsjtx_3_0_2_logging_and_status_excerpts.txt`):
// Status's Tx Message is WSJT-X's `m_currentMessage` — the message being
// transmitted, kept after the transmission ends, and "TUNE" while tuning. The
// standard messages' shapes are `genStdMsgs`'s: Tx1 `<his> <my> <grid>`, Tx2
// `<his> <my> <report>`, Tx3 `<his> <my> R<report>`, Tx4 `… RR73` or `… RRR`,
// Tx5 `… 73`, the report printed `%+2.2d`; either call may be in angle
// brackets. In a special operating activity Tx2 and Tx3 carry the contest's
// exchange instead, which this file leaves unnamed.
//
// The messages come from the radio, so anything can be in them; nothing here
// may trap.

enum DigitalProgress {

    /// A decode addressed to this station: who sent it, when (UTC milliseconds
    /// past midnight, as WSJT-X gives it), and the message as decoded.
    struct Heard: Equatable, Sendable {
        let from: String
        let timeMs: UInt32
        let message: String
    }

    /// The last contact WSJT-X reported logging, and whether it is in a log here.
    struct Logged: Equatable, Sendable {
        let call: String
        let inLog: Bool
        /// The park pota.app had them at, when the row was given one.
        var park: String? = nil
    }

    /// What the message WSJT-X is sending, or last sent, is.
    enum Step: Equatable, Sendable {
        /// Nothing sent yet.
        case none
        case tune
        case cq
        /// Tx1: the other station's call, this one's, a grid (or the two calls alone).
        case call(String)
        /// Tx2: a signal report.
        case report(String)
        /// Tx3: `R` and a signal report.
        case rogerReport(String)
        /// Tx4: `RRR` or `RR73`.
        case rogers(String)
        /// Tx5: `73`.
        case signoff(String)
        /// A message this file does not name — free text, a contest exchange —
        /// and the call it opens with, if it opens with one.
        case other(String?)

        /// The call the message is addressed to.
        var call: String? {
            switch self {
            case .none, .tune, .cq: nil
            case .call(let c), .report(let c), .rogerReport(let c), .rogers(let c), .signoff(let c): c
            case .other(let c): c
            }
        }

        /// The step in words: "sending K1ABC a report" while transmitting,
        /// "sent K1ABC a report" after.
        func words(sending: Bool) -> String? {
            switch self {
            case .none: nil
            case .tune: sending ? "tuning" : "tuned"
            case .cq: sending ? "calling CQ" : "called CQ"
            case .call(let c): "\(sending ? "calling" : "called") \(c)"
            case .report(let c): "\(sending ? "sending" : "sent") \(c) a report"
            case .rogerReport(let c): "\(sending ? "sending" : "sent") \(c) R + report"
            case .rogers(let c): "\(sending ? "confirming" : "confirmed") with \(c)"
            case .signoff(let c): "\(sending ? "sending" : "sent") \(c) 73"
            case .other(let c?): "\(sending ? "sending" : "sent") to \(c)"
            case .other(nil): sending ? "sending" : "sent"
            }
        }
    }

    enum Tone: Equatable, Sendable { case idle, receiving, transmitting, logged, warning }

    /// The contact line: what it says, and how loudly.
    struct Line: Equatable, Sendable {
        let text: String
        let tone: Tone
    }

    static let separator = "  ·  "
    /// How many senders' last messages are kept.
    static let heardLimit = 16
    private static let messageLimit = 40

    // MARK: Reading messages

    /// Upper-cased words, angle brackets (a hashed call) dropped.
    private static func tokens(_ message: String) -> [String] {
        message.uppercased()
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(16)
            .map { token in String(token.filter { $0 != "<" && $0 != ">" }) }
    }

    private static func normal(_ call: String) -> String {
        String(call.uppercased().filter { !$0.isWhitespace && $0 != "<" && $0 != ">" }.prefix(13))
    }

    /// A message as the line prints it: trimmed, and no longer than a
    /// standard message can be.
    private static func display(_ message: String) -> String {
        String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(messageLimit))
    }

    /// `+05`, `-12`: a signal report as WSJT-X prints it.
    private static func isReport(_ token: String) -> Bool {
        let u = Array(token.unicodeScalars.map(\.value))
        guard u.count == 3, u[0] == 0x2B || u[0] == 0x2D else { return false }
        return (0x30...0x39).contains(u[1]) && (0x30...0x39).contains(u[2])
    }

    static func step(of txMessage: String) -> Step {
        let words = tokens(txMessage)
        guard let first = words.first, let last = words.last else { return .none }
        if words == ["TUNE"] { return .tune }
        if first == "CQ" || first == "QRZ" { return .cq }
        guard DecodeList.isCall(first) else { return .other(nil) }
        switch words.count {
        case 2:
            if last == "73" { return .signoff(first) }
            return DecodeList.isCall(last) ? .call(first) : .other(first)
        case 3:
            guard DecodeList.isCall(words[1]) else { return .other(first) }
            if DecodeList.isGrid(last) { return .call(first) }
            if isReport(last) { return .report(first) }
            if last.hasPrefix("R"), isReport(String(last.dropFirst())) { return .rogerReport(first) }
            if last == "RRR" || last == "RR73" { return .rogers(first) }
            if last == "73" { return .signoff(first) }
            return .other(first)
        default:
            return .other(first)
        }
    }

    /// The decode as something said to this station — nil unless it opens with
    /// this station's call (or its base call) and then names its sender.
    static func heard(_ decode: WSJTXDecode, myCall: String) -> Heard? {
        let me = normal(myCall)
        guard !me.isEmpty else { return nil }
        let parts: [Substring] = me.split(separator: "/")
        let base = parts.max(by: { $0.count < $1.count }).map { String($0) } ?? me
        let words = tokens(decode.message)
        guard words.count >= 2, words[0] == me || words[0] == base, DecodeList.isCall(words[1]) else {
            return nil
        }
        return Heard(from: words[1], timeMs: decode.timeMs, message: display(decode.message))
    }

    /// `1852` on the minute, `1852:15` off it.
    static func utc(_ timeMs: UInt32) -> String {
        let seconds = Int(timeMs / 1000) % 86_400
        var text = String(format: "%02d%02d", seconds / 3600, (seconds / 60) % 60)
        if seconds % 60 != 0 { text += String(format: ":%02d", seconds % 60) }
        return text
    }

    // MARK: The logged note

    /// Whether WSJT-X's new Status means the logged contact is behind it: the
    /// DX call has moved to another station, or a transmission has begun (or
    /// its message changed) that is not to the logged station — the next CQ,
    /// say. Until then the line keeps saying the contact was logged.
    static func endsLoggedNote(_ logged: Logged, from old: WSJTXStatus?, to new: WSJTXStatus) -> Bool {
        let dx = normal(new.dxCall)
        if !dx.isEmpty, dx != normal(logged.call) { return true }
        guard new.transmitting else { return false }
        let began = !(old?.transmitting ?? false) || old?.txMessage != new.txMessage
        guard began else { return false }
        guard let to = step(of: new.txMessage).call else { return true }
        return to != normal(logged.call)
    }

    // MARK: The line

    /// The contact line for a linked WSJT-X; nil before its first Status.
    static func line(status: WSJTXStatus?, heard: [Heard], logged: Logged?) -> Line? {
        guard let status else { return nil }
        if status.txWatchdog {
            return Line(text: "WSJT-X's Tx watchdog stopped the transmitter", tone: .warning)
        }
        let step = step(of: status.txMessage)
        let raw = display(status.txMessage)
        let loggedWords = logged.map {
            $0.inLog ? "\($0.call) logged" + ($0.park.map { " at \($0) (pota.app)" } ?? "") : "\($0.call) logged by WSJT-X — not in a log here"
        }

        if status.transmitting {
            var parts = ["TRANSMITTING"]
            if let words = step.words(sending: true) { parts.append(words) }
            if !raw.isEmpty, step != .tune { parts.append(raw) }
            if let loggedWords { parts.append(loggedWords) }
            return Line(text: parts.joined(separator: separator), tone: .transmitting)
        }

        if let logged, let loggedWords {
            let parts = [loggedWords, status.txEnabled ? "Tx enabled" : "Tx off"]
            return Line(text: parts.joined(separator: separator), tone: logged.inLog ? .logged : .warning)
        }

        let dx = normal(status.dxCall)
        let heardWords = dx.isEmpty ? nil : heard.last(where: { $0.from == dx }).map {
            "heard \(utc($0.timeMs)): \($0.message)"
        }

        guard status.txEnabled else {
            guard !dx.isEmpty else { return Line(text: "No contact in progress", tone: .idle) }
            let parts = ["Tx off", "DX call \(dx)"] + (heardWords.map { [$0] } ?? [])
            return Line(text: parts.joined(separator: separator), tone: .idle)
        }

        var parts = ["Receiving"]
        if dx.isEmpty {
            parts.append(step == .cq ? "called CQ — listening for a caller" : "Tx enabled")
        } else if step.call == dx, var words = step.words(sending: false) {
            if case .other = step, !raw.isEmpty { words += ": \(raw)" }
            parts.append(words)
            parts.append(heardWords ?? "no reply from \(dx) yet")
        } else {
            parts.append("\(dx) is next — Tx enabled")
            if let heardWords { parts.append(heardWords) }
        }
        return Line(text: parts.joined(separator: separator), tone: .receiving)
    }
}
