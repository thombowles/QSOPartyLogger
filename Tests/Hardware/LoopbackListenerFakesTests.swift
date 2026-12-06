import XCTest
@testable import QSOPartyLogger

final class LoopbackListenerFakesTests: XCTestCase {
    func testFakeUDPRecordsRepliesToThePeerThatSent() {
        let fake = FakeUDPListener()
        let peer = UDPPeer(host: "127.0.0.1", port: 50000)
        let received = Box<[Data]>([])
        fake.onDatagram = { data, from in
            received.mutate { $0.append(data) }
            fake.send(Data([0x02]), to: from)
        }
        fake.receive(Data([0x01]), from: peer)
        XCTAssertEqual(received.value, [Data([0x01])])
        XCTAssertEqual(fake.sent.last?.1.port, 50000)
        XCTAssertEqual(fake.sent.last?.0, Data([0x02]))
    }

    func testFakeTCPReportsConnectReceiveDrop() {
        let fake = FakeTCPServer()
        let events = Box<[String]>([])
        fake.onClientConnected = { events.mutate { $0.append("connect") } }
        fake.onReceive = { _ in events.mutate { $0.append("receive") } }
        fake.onClientDisconnected = { events.mutate { $0.append("drop") } }
        fake.connect()
        fake.receive(Data([0x41]))
        fake.drop()
        XCTAssertEqual(events.value, ["connect", "receive", "drop"])
        fake.send(Data([0x42]))
        XCTAssertEqual(fake.sent, [Data([0x42])])
    }

    func testListenErrorDescriptionsNameThePort() {
        XCTAssertTrue(ListenError.portInUse(2237).errorDescription?.contains("2237") == true)
        XCTAssertTrue(ListenError.failed(port: 2237, errno: EACCES).errorDescription?.contains("2237") == true)
    }
}

/// A lock-guarded value the `@Sendable` callbacks can append to.
private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T { lock.withLock { stored } }
    func mutate(_ body: (inout T) -> Void) { lock.withLock { body(&stored) } }
}
