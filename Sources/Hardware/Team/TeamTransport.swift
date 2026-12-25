import Foundation

/// One connection to another station, for as long as it lasts.
struct TeamConnectionID: Hashable, Sendable {
    let value: UUID
    init() { value = UUID() }
}

/// What the network tells the team link.
enum TeamTransportEvent: Sendable {
    /// A connection is up and secured with the team code.
    /// `isDialed`: this Mac made it. `address`: the one it was dialed at,
    /// when it was not discovered.
    case opened(TeamConnectionID, isDialed: Bool, address: String?)
    /// Bytes from the stream, in order, in pieces of any size.
    case received(TeamConnectionID, Data)
    /// Gone. A dialed one is tried again by the transport.
    case closed(TeamConnectionID)
    /// A station's team code is not this one's. `name` is nil when it was the
    /// other station that tried: it is refused before it can say who it is.
    case codeRefused(name: String?)
    /// Nothing answers at an address typed by hand. It is tried again.
    case unanswered(address: String)
    /// Other stations can connect to this Mac at this port.
    case listening(port: UInt16)
    /// Something the operator can act on — no permission, no network — or nil
    /// once it has cleared.
    case trouble(String?)
}

struct TeamTransportConfiguration: Equatable, Sendable {
    var stationID: String
    var stationName: String
    /// Normalized (`TeamCode.normalized`).
    var teamCode: String
    /// Typed by hand, for stations that cannot be discovered; empty for none
    /// (`TeamAddress.list`).
    var otherAddress: String
}

/// How stations find and reach each other, behind a protocol so tests join
/// two teams in memory and open no socket (Constitution Article 5).
protocol TeamTransport: AnyObject, Sendable {
    /// Called on any thread. Set before `start`.
    var onEvent: (@Sendable (TeamTransportEvent) -> Void)? { get set }
    func start(_ configuration: TeamTransportConfiguration)
    func send(_ data: Data, to connection: TeamConnectionID)
    /// Try once to reach a station a teammate knows of.
    func dial(_ address: String)
    /// Drop one connection, without a `.closed` event. A dialed one is tried
    /// again shortly — much later if it only duplicated another.
    func close(_ connection: TeamConnectionID, isDuplicate: Bool)
    /// Drop everything, once what was already sent has gone.
    func stop()
}
