import Foundation

/// The transport half of an Elecraft link: holds the port, polls it, and cuts
/// the incoming byte stream into complete `;`-terminated responses.
///
/// Split out of the driver because both Elecraft drivers need exactly this and
/// neither needs to think about it. It carries **no radio state** — no model, no
/// mode, no voice bookkeeping — which is what makes it testable on its own and
/// what keeps the two drivers' state machines the only place their behaviour can
/// differ.
///
/// `@unchecked Sendable` behind a lock, like every driver here: the poll timer
/// fires on its own queue and the transport calls back on another.
final class ElecraftSession: @unchecked Sendable {

    /// How often the radio is asked for its state. Fast enough for the band
    /// map's VFO marker; slow enough that the reference's warning about
    /// "continuous, fast polling" does not apply.
    static let pollInterval: TimeInterval = 0.5
    /// Delay before the first poll, so the setup commands land first.
    static let firstPollDelay: TimeInterval = 0.2
    /// A stream with no terminator in this many characters is garbage, and is
    /// dropped rather than grown without bound.
    static let maxBufferedCharacters = 4096

    private let lock = NSLock()
    private let pollQueue: DispatchQueue
    private var transport: (any SerialTransport)?
    private var pollTimer: (any DispatchSourceTimer)?
    private var rxBuffer = String.UnicodeScalarView()
    private var onResponse: (@Sendable (String) -> Void)?
    private var basePoll = ""
    private var extraPoll = ""

    init(queueLabel: String) {
        pollQueue = DispatchQueue(label: queueLabel, qos: .userInitiated)
    }

    /// Attach to an open transport, write `setup` once, and begin polling.
    ///
    /// `setup` goes out **before** the timer starts, so the radio has been told
    /// how to answer before it is first asked. `onResponse` is called on the
    /// transport's own callback thread, once per complete response.
    func start(
        transport: any SerialTransport,
        setup: String,
        pollCommands: String,
        onResponse: @escaping @Sendable (String) -> Void
    ) {
        lock.lock()
        self.transport = transport
        self.onResponse = onResponse
        basePoll = pollCommands
        lock.unlock()

        transport.onReceive = { [weak self] data in
            self?.ingest(data)
        }
        transport.write(setup)

        let timer = DispatchSource.makeTimerSource(queue: pollQueue)
        timer.schedule(deadline: .now() + Self.firstPollDelay, repeating: Self.pollInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.write(self.pollString)
        }
        timer.resume()
        lock.lock()
        pollTimer = timer
        lock.unlock()
    }

    /// Idempotent (Article 13): stopping a session that never started, or
    /// stopping twice, does nothing.
    func stop() {
        lock.lock()
        pollTimer?.cancel()
        pollTimer = nil
        transport = nil
        onResponse = nil
        rxBuffer = String.UnicodeScalarView()
        basePoll = ""
        extraPoll = ""
        lock.unlock()
    }

    /// Commands a driver adds to every poll, after its own — `TB;` while its
    /// radio's modem is read. Empty until a driver asks; the session itself
    /// never decides to poll anything.
    func setExtraPoll(_ commands: String) {
        lock.withLock { extraPoll = commands }
    }

    /// What the timer writes: the driver's poll, then any extra.
    var pollString: String {
        lock.withLock { basePoll + extraPoll }
    }

    func write(_ text: String) {
        currentTransport()?.write(text)
    }

    private func currentTransport() -> (any SerialTransport)? {
        lock.withLock { transport }
    }

    /// Accumulate bytes and emit whole responses.
    ///
    /// ISO Latin-1, not UTF-8: an `IC` response is made of bytes with the high
    /// bit always set, and decoding those as UTF-8 would mangle them. Latin-1
    /// maps every byte to exactly one scalar in 0x00...0xFF, which is what
    /// `ElecraftProtocol.parseIC` reads.
    ///
    /// The buffer is kept as scalars, one per byte, because a `TB` reply is
    /// cut by a count of bytes (see `endOfNextResponse`).
    private func ingest(_ data: Data) {
        guard let text = String(data: data, encoding: .isoLatin1) else { return }
        lock.lock()
        rxBuffer.append(contentsOf: text.unicodeScalars)
        var responses: [String] = []
        while let end = Self.endOfNextResponse(in: rxBuffer) {
            responses.append(String(String.UnicodeScalarView(rxBuffer[..<end])))
            rxBuffer = String.UnicodeScalarView(rxBuffer[end...])
        }
        // Guard against garbage floods with no terminator.
        if rxBuffer.count > Self.maxBufferedCharacters { rxBuffer = String.UnicodeScalarView() }
        let deliver = onResponse
        lock.unlock()

        for response in responses {
            deliver?(response)
        }
    }

    /// Where the first complete response in `buffer` ends (just past its
    /// `;`), or nil while it is still arriving.
    ///
    /// Every response ends at its first `;` — except a `TB` reply, whose text
    /// may hold semicolons: "Since an RX count is provided, semicolons—which
    /// are legal for text decode in some data modes—can appear in the text
    /// string. A terminating semicolon is still provided as a check" (Pgmrs
    /// Ref G5, `TB`). So a buffer that begins `TB` and three digits ends
    /// `5 + rr` bytes in, at that checking semicolon; it waits until they
    /// have come. If the byte there is not a semicolon the count was not the
    /// radio's (a truncated line, noise), and the reply is cut at its first
    /// `;` like any other, so the response behind it is not swallowed.
    static func endOfNextResponse(in buffer: String.UnicodeScalarView) -> String.UnicodeScalarView.Index? {
        let header = ElecraftProtocol.textReplyHeaderLength
        let head = Array(buffer.prefix(header))
        if head.count < header, head.count >= 2, head[0] == "T", head[1] == "B",
           head[2...].allSatisfy({ (0x30...0x39).contains($0.value) }) {
            return nil      // a text reply's count is still arriving
        }
        if let count = ElecraftProtocol.textReplyCount(buffer) {
            let checkAt = header + count
            guard buffer.count > checkAt else { return nil }
            let check = buffer.index(buffer.startIndex, offsetBy: checkAt)
            if buffer[check] == ";" { return buffer.index(after: check) }
        }
        return buffer.firstIndex(of: ";").map { buffer.index(after: $0) }
    }
}
