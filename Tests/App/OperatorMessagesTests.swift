import XCTest
@testable import QSOPartyLogger

/// Recordings and F-key messages that follow the operator: each person's own
/// once they have made them, the station's until then.
@MainActor
final class OperatorMessagesTests: XCTestCase {
    private func scratch() -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("OperatorMessagesTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func document(memory: MessageMemory? = nil, partyID: String = "ksqp") -> LogDocument {
        let document = LogDocument()
        var station = StationProfile()
        station.callsign = "W5XYZ"
        document.log = ContestLog(partyID: partyID, station: station, myLocation: .outOfState(location: "TX"))
        document.stationID = "HERE"
        document.messageMemory = memory
        return document
    }

    private func set(_ cq: String) -> MessageSets {
        var sets = MessageSets.standard
        sets.run[0] = cq
        return sets
    }

    // MARK: F-key messages

    func testEachOperatorSendsTheirOwnAndTheStationsStayAsTheyAre() throws {
        let memory = MessageMemory(folder: scratch())
        let doc = document(memory: memory)
        doc.updateMessages(set("CQ STATION"), undoManager: nil)

        doc.signOn("W0BH")
        XCTAssertEqual(doc.messages, set("CQ STATION"), "the station's until they change them")
        doc.updateMessages(set("CQ BOB"), undoManager: nil)
        doc.signOn("KE5CW")
        XCTAssertEqual(doc.messages.run[0], "CQ STATION")
        doc.signOn("W0BH")
        XCTAssertEqual(doc.messages.run[0], "CQ BOB")
        doc.signOn(nil)
        XCTAssertEqual(doc.messages.run[0], "CQ STATION")

        XCTAssertEqual(memory.messages(for: "ksqp"), set("CQ STATION"))
        XCTAssertEqual(memory.forOperator("W0BH").messages(for: "ksqp"), set("CQ BOB"))
        XCTAssertEqual(try ContestLog.decode(from: doc.log.encoded()).operatorMessages, ["W0BH": set("CQ BOB")])
    }

    /// N1MM copies the master at the first sign-on, so a later correction to
    /// it reaches nobody. Here it reaches everyone who has not made their own.
    func testACorrectionToTheStationsReachesWhoeverUsesThem() {
        let doc = document()
        doc.signOn("W0BH")
        doc.updateMessages(doc.messages, undoManager: nil)
        XCTAssertTrue(doc.log.operatorMessages.isEmpty, "a Save that changes nothing makes no set")
        doc.signOn("w5xyz")
        XCTAssertNil(doc.messagesOwner, "the station's callsign edits the station's")
        doc.updateMessages(set("CQ FIXED"), undoManager: nil)
        doc.signOn("W0BH")
        XCTAssertEqual(doc.messages.run[0], "CQ FIXED")
    }

    func testUndoPutsBackTheSetOfWhoeverMadeTheEdit() {
        let memory = MessageMemory(folder: scratch())
        let doc = document(memory: memory)
        let undo = UndoManager()
        let stations = doc.log.messages
        doc.signOn("W0BH")
        doc.updateMessages(set("CQ BOB"), undoManager: undo)
        doc.signOn("KE5CW")
        undo.undo()
        XCTAssertTrue(doc.log.operatorMessages.isEmpty)
        XCTAssertNil(memory.forOperator("W0BH").messages(for: "ksqp"))
        XCTAssertEqual(doc.log.messages, stations)
        undo.redo()
        XCTAssertEqual(doc.log.operatorMessages, ["W0BH": set("CQ BOB")])
    }

    func testAnOperatorsSetIsWaitingInTheirNextLogAndFollowsTheContest() throws {
        let memory = MessageMemory(folder: scratch())
        try memory.forOperator("W0BH").remember(set("CQ BOB KS"), for: "ksqp")
        try memory.forOperator("W0BH").remember(set("CQ BOB CA"), for: "cqp")
        let doc = document(memory: memory)
        doc.signOn("W0BH")
        XCTAssertEqual(doc.messages.run[0], "CQ BOB KS")

        let undo = UndoManager()
        doc.updateStation(doc.log.station, location: .outOfState(location: "TX"), partyID: "cqp", undoManager: undo)
        XCTAssertEqual(doc.messages.run[0], "CQ BOB CA")
        undo.undo()
        XCTAssertEqual(doc.messages.run[0], "CQ BOB KS")
    }

    func testALogWithNoOperatorsSetsWritesNothingNew() throws {
        let text = String(decoding: try document().log.encoded(), as: UTF8.self)
        XCTAssertFalse(text.contains("operatorMessages"))
    }

    /// The folder is one no build takes for a contest's, and a portable call
    /// makes one folder, not two.
    func testAnOperatorsFolderIsApartFromTheContests() {
        let folder = scratch()
        XCTAssertFalse(VoiceLibrary.isValidPartyID(OperatorFolders.name))
        XCTAssertEqual(OperatorFolders.folder(for: "ve3/k1abc", in: folder).lastPathComponent, "VE3-K1ABC")
        XCTAssertNil(OperatorSignOn.messagesOwner(onDuty: "..", stationCall: "W5XYZ"))
    }

    // MARK: Recordings

    private func tone(_ seconds: Double) -> VoiceAudio {
        VoiceAudio(sampleRate: 48_000, samples: (0..<Int(seconds * 48_000)).map { 0.5 * sinf(Float($0) * 0.13) })
    }

    private func record(_ memories: [Int], seconds: Double, in library: VoiceLibrary) throws {
        var set = VoiceMessageSet()
        for memory in memories {
            let name = VoiceLibrary.fileName(memory: memory)
            try AudioFileIO.write(tone(seconds), to: library.fileURL(partyID: "ksqp", fileName: name))
            set[memory] = VoiceClip(fileName: name, duration: seconds, trimStart: 0, trimEnd: seconds,
                                    gainDB: 0, recordedAt: Date(timeIntervalSince1970: 1_790_000_000))
        }
        try library.save(set, partyID: "ksqp")
    }

    private func wait(_ store: VoiceStore, until done: (VoiceStore) -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !done(store), Date() < deadline { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    func testTheOperatorsVoiceIsUsedAndTheStationsFillsTheGaps() async throws {
        let library = VoiceLibrary(folder: scratch())
        try record([1, 2], seconds: 1, in: library)
        try record([1], seconds: 0.5, in: library.forOperator("W0BH"))
        let store = VoiceStore(library: library)
        store.operatorCall = "W0BH"
        store.partyID = "ksqp"
        await wait(store) { $0.rendered.count == 2 }
        XCTAssertEqual(try XCTUnwrap(store.rendered[1]).duration, 0.5, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(store.rendered[2]).duration, 1, accuracy: 1e-3)
        XCTAssertEqual(store.borrowed, [2])
        XCTAssertEqual(store.set.recordedMemories, [1], "only their own can be edited")

        store.delete(memory: 1)
        await wait(store) { $0.borrowed == [1, 2] }
        XCTAssertEqual(try XCTUnwrap(store.rendered[1]).duration, 1, accuracy: 1e-3)
        XCTAssertEqual(try library.load(partyID: "ksqp").recordedMemories, [1, 2], "the station's are untouched")

        store.copyStations()
        await wait(store) { $0.rendered.count == 2 && $0.borrowed.isEmpty }
        XCTAssertEqual(store.set.recordedMemories, [1, 2])

        store.operatorCall = nil
        await wait(store) { $0.rendered.count == 2 }
        XCTAssertTrue(store.borrowed.isEmpty)
        XCTAssertEqual(store.partiesWithRecordings, ["ksqp"])
    }

    /// Signing someone else on mid-recording must not file it under them.
    func testARecordingUnderWayIsKeptForWhoeverStartedIt() throws {
        let library = VoiceLibrary(folder: scratch())
        let recorder = VoiceStoreTests.FakeRecorder()
        recorder.result = tone(0.3)
        let store = VoiceStore(library: library, makeRecorder: { recorder })
        store.partyID = "ksqp"
        store.operatorCall = "W0BH"
        try store.record(memory: 3, inputDeviceUID: nil)
        store.operatorCall = "KE5CW"
        XCTAssertFalse(store.isRecording)
        XCTAssertEqual(try library.forOperator("W0BH").load(partyID: "ksqp").recordedMemories, [3])
        XCTAssertTrue(store.set.isEmpty)
        XCTAssertTrue(try library.load(partyID: "ksqp").isEmpty)
    }

    func testOperatorsSetsMoveToTheCloudFolderWithTheRest() throws {
        let mac = scratch(), cloud = scratch()
        let bob = "W0BH"
        try VoiceLibrary(folder: mac).forOperator(bob).save(VoiceMessageSet(), partyID: "ksqp")
        XCTAssertEqual(try VoiceLibrary(folder: cloud).adoptSets(from: VoiceLibrary(folder: mac)), ["W0BH/ksqp"])
        try MessageMemory(folder: mac).forOperator(bob).remember(set("CQ BOB"), for: "ksqp")
        XCTAssertEqual(try MessageMemory(folder: cloud).adoptSets(from: MessageMemory(folder: mac)), ["W0BH/ksqp"])
        XCTAssertEqual(MessageMemory(folder: cloud).forOperator(bob).messages(for: "ksqp"), set("CQ BOB"))
    }

    // MARK: On the air

    func testAStationsRecordingIsNamedAsOneAndNeverSentUnderAnotherName() {
        let doc = document()
        doc.log.operatingMode = .run
        doc.signOn("W0BH")
        let flow = EntryFlow(document: doc)
        let audio = VoiceAudio.silence(seconds: 0.1, sampleRate: 48_000)
        flow.voiceRecordings = [1: audio, 2: audio, 3: audio]
        flow.borrowedRecordings = [1, 3]
        let context = EntryFlow.Context(modeClass: .phone, rawMode: "USB", radioConnected: true,
                                        phoneSource: .recordings(ready: true))
        XCTAssertEqual(flow.borrowedVoiceNotice(context: context),
                       "F1 and F3 play the station's recordings — W0BH has none there yet. "
                           + "Record them in the Messages editor (⇧⌘V).")
        XCTAssertNotEqual(flow.transmission(at: 0, context: context), .silent)

        var own = doc.messages
        own.voiceMemoryNames[0] = "QRZ"
        doc.updateMessages(own, undoManager: nil)
        XCTAssertEqual(flow.transmission(at: 0, context: context), .silent, "not the message they mean")
        XCTAssertEqual(flow.borrowedVoiceNotice(context: context)?.hasPrefix("F3 plays "), true)

        flow.borrowedRecordings = []
        XCTAssertNil(flow.borrowedVoiceNotice(context: context))
    }
}
