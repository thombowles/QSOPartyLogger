import Foundation

/// What the network tells the N1MM link.
enum N1MMTransportEvent: Sendable {
    /// A broadcast from the station at `host`. This Mac's own come back too.
    case heard(Data, host: String)
    /// Bytes from the station at `host`, in order, on a connection it made.
    case received(Data, host: String, connection: UUID)
    /// A connection that station made is gone.
    case closed(connection: UUID)
    /// This Mac's own connection to the station is up, or gone.
    case linked(host: String)
    case unlinked(host: String)
    /// The ports are open: stations can reach this Mac.
    case listening
    /// Something the operator can act on, or nil once it has cleared.
    case trouble(String?)
}

/// How this Mac reaches N1MM stations: a broadcast to be found by, and a pair
/// of TCP connections with each, one made from either end. A station speaks
/// only on the one it made. Behind a protocol so tests open no socket
/// (Constitution Article 5).
protocol N1MMTransport: AnyObject, Sendable {
    /// Called on any thread. Set before `start`.
    var onEvent: (@Sendable (N1MMTransportEvent) -> Void)? { get set }
    func start()
    /// Say to every network this Mac is on that it is here. The address in
    /// the beacon is filled in for each.
    func announce(_ beacon: N1MMBeacon)
    /// Keep a connection to the station at `host`, dialing again if it drops.
    func link(to host: String)
    func unlink(from host: String)
    /// Dropped unless linked.
    func send(_ data: Data, to host: String)
    /// Drop everything, once what was already sent has gone.
    func stop()
}
