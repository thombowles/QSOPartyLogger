import Foundation

/// What an N1MM station says of its own contest setup beyond the two categories of
/// its `STATUS`: the place in its contacts, where it fills that in, and all of
/// it in N1MM's *Broadcast Data* (Configure Ports), when that is told to send Contacts
/// and Score to this Mac. Off in N1MM until somebody turns it on.
///
/// Read by tag rather than as XML: N1MM's own page shows a contact with an
/// unclosed tag (`docs/research/n1mm-udp-contactinfo.md`).
struct N1MMSetup: Equatable, Sendable {
    /// "The contents of the Sent Exchange box in the contest setup dialog".
    var sentExchange: String?
    /// The county or state its last contact was sent from.
    var place: String?
    /// The Cabrillo categories of a Score message, by its attribute names.
    var categories: [String: String] = [:]

    /// Both as this Mac last had its own, and it has moved on: where the station
    /// is now it says with its next contact.
    mutating func forgetExchange() { (sentExchange, place) = (nil, nil) }

    var saysExchange: Bool { sentExchange != nil || place != nil }
    /// Both have come: all it can say.
    var isWhole: Bool { saysExchange && !categories.isEmpty }

    /// One message, and the callsign and station it is from.
    struct Message: Equatable, Sendable {
        var call: String
        var station: String?
        var setup: N1MMSetup
    }

    static func message(_ data: Data) -> Message? {
        let text = String(decoding: data, as: UTF8.self)
        func value(_ tag: String) -> String? {
            guard let open = text.range(of: "<\(tag)>"),
                  let close = text.range(of: "</\(tag)>", range: open.upperBound..<text.endIndex) else { return nil }
            return String(text[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.contains("<contactinfo>") || text.contains("<contactreplace>") {
            guard let call = value("mycall"), let sent = value("SentExchange"), !sent.isEmpty else { return nil }
            return Message(call: call.uppercased(), station: value("StationName")?.uppercased(),
                           setup: N1MMSetup(sentExchange: sent.uppercased()))
        }
        guard text.contains("<dynamicresults>"), let call = value("call"),
              let open = text.range(of: "<class "),
              let close = text.range(of: ">", range: open.upperBound..<text.endIndex) else { return nil }
        var categories: [String: String] = [:]
        for match in text[open.upperBound..<close.lowerBound].matches(of: /(\w+)\s*=\s*"([^"]*)"/) {
            categories[String(match.1)] = String(match.2).uppercased()
        }
        return categories.isEmpty ? nil : Message(call: call.uppercased(), station: nil, setup: N1MMSetup(categories: categories))
    }

    mutating func take(_ newer: N1MMSetup) {
        if let sent = newer.sentExchange { sentExchange = sent }
        if !newer.categories.isEmpty { categories = newer.categories }
    }
}
