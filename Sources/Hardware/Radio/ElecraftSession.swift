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
/// One complete response, and where the query it answers stands in the order
/// queries were written (`ElecraftSession.write`'s place). `query` is nil
/// when the reply answers nothing owed: no query of its kind was owed a
/// reply — nothing this session wrote asked for it, it is a duplicate, or
/// its query was given up (an answer to a later query came first).
struct ElecraftReply: Sendable, Equatable {
    let text: String
    let query: Int?

    /// Whether this answers a query written with or after the write whose
    /// place is `place` — what the radio said after that write reached it.
    /// A reply that answers nothing owed is taken as old as the oldest, and
    /// is never after anything: a stray `KY0;` must not release a packet
    /// (fix 6 review, Minor 1).
    func isAfter(_ place: Int) -> Bool {
        query.map { $0 > place } ?? false
    }
}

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
    /// Held across a whole write — counting its queries and handing it to the
    /// port — so the order queries are counted in is the order they reach
    /// the radio, whichever thread (the poll timer, a driver) writes. Taken
    /// before `lock`, never inside it.
    private let writeLock = NSLock()
    private let pollQueue: DispatchQueue
    private let clock: @Sendable () -> TimeInterval
    private var transport: (any SerialTransport)?
    private var pollTimer: (any DispatchSourceTimer)?
    private var rxBuffer = String.UnicodeScalarView()
    private var onReply: (@Sendable (ElecraftReply) -> Void)?
    private var basePoll = ""
    private var extraPoll = ""
    /// How many answered queries have been written since `start`.
    private var queriesWritten = 0
    /// Each answered query still owed a reply, by its two letters, oldest
    /// first: its place in the order written, and when.
    private var owed: [String: [(place: Int, at: TimeInterval)]] = [:]

    init(queueLabel: String,
         clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        pollQueue = DispatchQueue(label: queueLabel, qos: .userInitiated)
        self.clock = clock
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
        start(transport: transport, setup: setup, pollCommands: pollCommands) { reply in
            onResponse(reply.text)
        }
    }

    /// As `start(…onResponse:)`, but each response comes with the place of
    /// the query it answers (`ElecraftReply`). `polls: false` leaves the
    /// timer off — a test then writes each poll itself (`pollNow`), so what
    /// the radio is asked, and when, is the test's to say.
    func start(
        transport: any SerialTransport,
        setup: String,
        pollCommands: String,
        polls: Bool = true,
        onReply: @escaping @Sendable (ElecraftReply) -> Void
    ) {
        lock.lock()
        self.transport = transport
        self.onReply = onReply
        basePoll = pollCommands
        queriesWritten = 0
        owed = [:]
        lock.unlock()

        transport.onReceive = { [weak self] data in
            self?.ingest(data)
        }
        write(setup)

        guard polls else { return }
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
        onReply = nil
        rxBuffer = String.UnicodeScalarView()
        basePoll = ""
        extraPoll = ""
        queriesWritten = 0
        owed = [:]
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

    /// Write `text`, and return its place: how many answered queries were
    /// written before it. A reply whose `query` is above that place answers
    /// a query written with `text` or after it — so a driver can tell a
    /// reply the radio made after `text` reached it from one it made
    /// before (the radio answers in the order it was asked).
    @discardableResult
    func write(_ text: String) -> Int {
        writeLock.lock()
        defer { writeLock.unlock() }
        lock.lock()
        guard let transport else {
            let place = queriesWritten
            lock.unlock()
            return place
        }
        let place = queriesWritten
        let now = clock()
        forgetUnansweredLocked(now: now)
        for kind in Self.answeredQueries(in: text) {
            queriesWritten += 1
            owed[kind, default: []].append((queriesWritten, now))
        }
        lock.unlock()
        transport.write(text)
        return place
    }

    /// Write the poll now, as the timer does; returns its place (`write`).
    @discardableResult
    func pollNow() -> Int {
        write(pollString)
    }

    /// The queries this family writes that the radio answers, each with a
    /// reply that begins with its own two letters (G5: `IF`, `KS`, `IC`,
    /// `OM`, `DT`, `KY`, `TB`, `TQ` are each GET with an RSP of that name).
    /// A set — `MD6;`, `KY text;`, `TX;`, `K31;` — has no reply, and is not
    /// counted.
    static let answeredQueryKinds: Set<String> = ["IF", "KS", "IC", "OM", "DT", "KY", "TB", "TQ"]

    /// The answered queries in `text`, in order: each command that is
    /// exactly one of `answeredQueryKinds` and nothing more.
    static func answeredQueries(in text: String) -> [String] {
        text.split(separator: ";", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { answeredQueryKinds.contains($0) }
    }

    /// G5, "Busy/Limited Access Indication": "If a command cannot respond
    /// due to such a condition, the K3 will return “?;”." It names no
    /// query; the radio answers in order, so it answers the oldest owed.
    static let busyReply = "?;"

    /// A query owed a reply this long is taken as lost. Most lost replies
    /// are given up sooner — a `?;` answers its query, and any reply to a
    /// query written later gives up every query before it (the radio
    /// answers in order) — so this is only for a lost reply with nothing
    /// answered after it: queries of one kind alone, each reply lost. A K3
    /// answers in well under one poll interval.
    static let unansweredAfter: TimeInterval = 3

    /// Precondition: `lock` is held.
    private func forgetUnansweredLocked(now: TimeInterval) {
        for (kind, queue) in owed {
            let kept = queue.filter { now - $0.at < Self.unansweredAfter }
            owed[kind] = kept.isEmpty ? nil : kept
        }
    }

    /// The place of the query `response` answers, and every owed query
    /// written before that place given up. The radio answers in the order
    /// it was asked, so a reply to the query at place q means each query
    /// of any kind written before q was answered already or lost — a reply
    /// garbled on the way, or answered `?;` — and is owed nothing more.
    /// Without that, one lost `IF` left every later `IF` reply matched to
    /// the poll before its own for as long as polling ran, since the lost
    /// one never aged out (fix 6 review, Important 1).
    ///
    /// A reply of a counted kind answers the oldest owed query of its kind;
    /// `?;` answers the oldest owed query of any kind. nil for a reply that
    /// answers nothing owed — none of its kind is owed (a duplicate, or one
    /// whose query was given up), or its kind is not counted — and gives
    /// nothing up: it is never fresh (`ElecraftReply.isAfter`). A duplicate
    /// while another of its kind is owed is indistinguishable from that
    /// one's answer, and is taken as it. Precondition: `lock` is held.
    private func placeOfQueryLocked(answeredBy response: String) -> Int? {
        let place: Int
        if response == Self.busyReply {
            guard let oldest = owed.values.compactMap({ $0.first?.place }).min() else { return nil }
            place = oldest
        } else {
            let kind = String(response.prefix(2))
            guard Self.answeredQueryKinds.contains(kind), let first = owed[kind]?.first else { return nil }
            place = first.place
        }
        for (kind, queue) in owed {
            let kept = queue.filter { $0.place > place }
            owed[kind] = kept.isEmpty ? nil : kept
        }
        return place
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
        var replies: [ElecraftReply] = []
        let now = clock()
        forgetUnansweredLocked(now: now)
        while let end = Self.endOfNextResponse(in: rxBuffer) {
            let response = String(String.UnicodeScalarView(rxBuffer[..<end]))
            replies.append(ElecraftReply(text: response, query: placeOfQueryLocked(answeredBy: response)))
            rxBuffer = String.UnicodeScalarView(rxBuffer[end...])
        }
        // Guard against garbage floods with no terminator.
        if rxBuffer.count > Self.maxBufferedCharacters { rxBuffer = String.UnicodeScalarView() }
        let deliver = onReply
        lock.unlock()

        for reply in replies {
            deliver?(reply)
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
