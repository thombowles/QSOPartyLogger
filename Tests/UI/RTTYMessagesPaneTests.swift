import AppKit
import SwiftUI
import XCTest
@testable import QSOPartyLogger

/// The Messages editor's RTTY tab: eight rows of RTTY text per set, one
/// labelled field per row, and under a field the characters RTTY cannot
/// carry — inline, never a modal, never blocking the typing. Checked by
/// measurement and by the functions the view draws from, never by looking.
@MainActor
final class RTTYMessagesPaneTests: XCTestCase {

    private func minimum<V: View>(of view: V) -> CGSize {
        NSHostingController(rootView: view).sizeThatFits(in: .zero)
    }

    private var roundup: MessageSets.RTTYMessages {
        LogDocument.defaultRTTYMessages(contestID: "arrlrtty", sideID: "wve")
    }

    // MARK: The note under a field

    func testTheNoteListsWhatCannotBeSent() {
        XCTAssertNil(RTTYMessagesPane.unsendableNote("RU {MYCALL} {MYCALL} CQ"))
        XCTAssertNil(RTTYMessagesPane.unsendableNote("tu {MYCALL} cq"), "lower case goes out as upper case")
        XCTAssertEqual(RTTYMessagesPane.unsendableNote("QRZ [TX] é"), "RTTY can't send [ ] é — left out when sent")
    }

    /// A space is sendable, so a note can never name one; a line break the
    /// operator pastes is the sender's framing, not an error.
    func testSpacesAndLineBreaksAreNeverFlagged() {
        XCTAssertNil(RTTYMessagesPane.unsendableNote("TU  {MYCALL}\nCQ"))
    }

    /// On the radio's own modem the note says what that modem will not be
    /// handed — beside what RTTY cannot carry at all, both left out of what
    /// is sent (`RadioController.startRTTYOnTheRadiosModem`). Off it, Baudot
    /// alone, as before.
    func testOnTheRadiosModemTheNoteNamesWhatTheModemRefuses() {
        // ( and ! are in Baudot's figures; this modem refuses them.
        let modem: (String) -> [Character] = { text in text.filter { "(!".contains($0) } }
        XCTAssertEqual(RTTYMessagesPane.unsendableNote("CQ (TEST) é!", modemRefuses: modem),
                       "The radio's modem won't send ( é ! — left out when sent")
        XCTAssertNil(RTTYMessagesPane.unsendableNote("cq {MYCALL} test", modemRefuses: modem),
                     "macros are not text; lower case goes out as upper case")
        XCTAssertNil(RTTYMessagesPane.unsendableNote("CQ (TEST)!", modemRefuses: nil),
                     "off the modem's road, Baudot carries them")
        XCTAssertEqual(RTTYMessagesPane.unsendableNote("QRZ [TX] é", modemRefuses: nil),
                       "RTTY can't send [ ] é — left out when sent")
    }

    // MARK: The title

    /// The title is cut to one line only beside the modem picker, which
    /// shows only on the RTTY tab of a radio with both modems: the CW and
    /// Phone tabs, and an RTTY tab without the picker, keep the whole title.
    func testTheTitleIsCutOnlyBesideTheModemPicker() {
        XCTAssertNil(MessagesEditor.titleLineLimit(.cw, modemPickerShows: true))
        XCTAssertNil(MessagesEditor.titleLineLimit(.phone, modemPickerShows: true))
        XCTAssertNil(MessagesEditor.titleLineLimit(.digital, modemPickerShows: false))
        XCTAssertEqual(MessagesEditor.titleLineLimit(.digital, modemPickerShows: true), 1)
    }

    // MARK: The level, typed

    /// The typed percent is the keyboard's way to the level: whole percent,
    /// held to 0–50 whatever is typed.
    func testTheTypedLevelIsWholePercentHeldToItsRange() {
        XCTAssertEqual(RTTYSendControls.percent(0.25), 25)
        XCTAssertEqual(RTTYSendControls.percent(0.333), 33)
        XCTAssertEqual(RTTYSendControls.level(percent: 33), 0.33, accuracy: 1e-9)
        XCTAssertEqual(RTTYSendControls.level(percent: 80), AppSettings.rttyLevelRange.upperBound)
        XCTAssertEqual(RTTYSendControls.level(percent: -5), AppSettings.rttyLevelRange.lowerBound)
        XCTAssertEqual(RTTYSendControls.percent(7), 50, "a stored value out of range reads as its bound")
        for p in 0...50 { XCTAssertEqual(RTTYSendControls.percent(RTTYSendControls.level(percent: p)), p) }
    }

    // MARK: Layout

    private func pane(_ draft: MessagesDraft, _ mode: OperatingMode = .run) -> RTTYMessagesPane {
        RTTYMessagesPane(draft: .constant(draft), editMode: mode)
    }

    /// A note takes one caption line under its own field and nothing else
    /// moves sideways: the noted pane is as wide as the clean one.
    func testANoteAddsALineUnderItsFieldOnly() {
        let clean = MessagesDraft(.standard, rttyDefaults: roundup)
        var noted = clean
        noted[rtty: .run, 3] = "{MYCALL} [QRZ]"
        let a = minimum(of: pane(clean)), b = minimum(of: pane(noted))
        XCTAssertEqual(a.width, b.width, "clean \(a), noted \(b)")
        XCTAssertGreaterThan(b.height, a.height, "the note is drawn")
        XCTAssertLessThan(b.height - a.height, 24, "one caption line, clean \(a), noted \(b)")
    }

    /// The sheet's size: its content's fitting size. Not `sizeThatFits(in:
    /// .zero)` — the editor's `minWidth`/`minHeight` frame proposes its floor
    /// to the content and reports the floor back, whatever overflows it.
    private func fitting<V: View>(_ view: V) -> CGSize {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 900, height: CGFloat.infinity))
    }

    /// The whole editor opened on the RTTY tab keeps the floor the CW tab
    /// has — clean, and with every row carrying a note at once: switching
    /// tabs, or typing a character RTTY cannot send, never resizes the sheet.
    func testTheEditorOnTheRTTYTabKeepsTheCWTabsFloor() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RTTYMessagesPaneTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let suite = "RTTYMessagesPaneTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let voice = VoiceStore(library: VoiceLibrary(folder: folder))
        func editor(_ tab: ModeClass, _ draft: MessagesDraft? = nil) -> MessagesEditor {
            MessagesEditor(document: LogDocument(), settings: settings, voiceStatus: .unsupported,
                           voiceBank: nil, voiceStore: voice, radio: RadioController(),
                           undoManager: nil, onPlayToRadio: { _ in }, initialClass: tab, measuring: draft)
        }
        let cw = fitting(editor(.cw)), rtty = fitting(editor(.digital))
        XCTAssertEqual(rtty, cw, "RTTY tab \(rtty), CW tab \(cw)")
        XCTAssertEqual(cw, CGSize(width: 900, height: 560), "the floor, not content, decides")

        var noted = MessagesDraft(.standard, rttyDefaults: roundup)
        for i in 0..<MessagesDraft.slotCount { noted[rtty: .run, i] = "{MYCALL} [\(i)] é QRZ QRZ QRZ" }
        XCTAssertNotNil(RTTYMessagesPane.unsendableNote(noted[rtty: .run, 7]), "precondition: every row is noted")
        XCTAssertEqual(fitting(editor(.digital, noted)), cw, "every row noted")
    }

    // MARK: Radio audio in

    /// ⌥⌘I steps through "Not chosen" and the input devices, round.
    func testTheKeyStepsThroughTheInputDevicesAndBackToNotChosen() {
        let devices = [AudioDevice(uid: "a", name: "Codec A"), AudioDevice(uid: "b", name: "Codec B")]
        XCTAssertEqual(RTTYAudioInRow.next(after: nil, in: devices), "a")
        XCTAssertEqual(RTTYAudioInRow.next(after: "a", in: devices), "b")
        XCTAssertNil(RTTYAudioInRow.next(after: "b", in: devices))
        XCTAssertEqual(RTTYAudioInRow.next(after: "gone", in: devices), "a", "a device no longer listed steps to the first")
        XCTAssertNil(RTTYAudioInRow.next(after: nil, in: []))
    }

    /// Review Minor 9: ⌥⌘I is the key, and pressing it steps the setting the
    /// picker shows — the same step the static above computes.
    func testOptionCommandIStepsTheChosenInput() throws {
        XCTAssertEqual(RTTYAudioInRow.stepShortcut, KeyboardShortcut("i", modifiers: [.command, .option]))
        let suite = "RTTYMessagesPaneTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let devices = [AudioDevice(uid: "a", name: "Codec A"), AudioDevice(uid: "b", name: "Codec B")]
        RTTYAudioInRow.step(settings, devices: devices)
        XCTAssertEqual(settings.rttyInputDeviceUID, "a")
        RTTYAudioInRow.step(settings, devices: devices)
        XCTAssertEqual(settings.rttyInputDeviceUID, "b")
        RTTYAudioInRow.step(settings, devices: devices)
        XCTAssertNil(settings.rttyInputDeviceUID)
    }

    /// Review Minor 8: both pickers on the RTTY tab keep a device that is
    /// chosen but unplugged in place, as *Not connected* — never a blank.
    func testBothDevicePickersShowAChosenAbsentDeviceAsNotConnected() {
        let devices = [AudioDevice(uid: "a", name: "Codec A")]
        XCTAssertEqual(RTTYDevicePicker.rows(devices: devices, chosen: "gone").map(\.label),
                       ["Not chosen", "Codec A", "Not connected"])
        XCTAssertEqual(RTTYDevicePicker.rows(devices: devices, chosen: "gone").last?.uid, "gone")
        XCTAssertEqual(RTTYDevicePicker.rows(devices: devices, chosen: "a").map(\.label), ["Not chosen", "Codec A"])
        XCTAssertEqual(RTTYDevicePicker.rows(devices: devices, chosen: nil).map(\.label), ["Not chosen", "Codec A"])
        XCTAssertNil(RTTYDevicePicker.rows(devices: [], chosen: nil).first?.uid)
    }

    /// With the device rows showing — a radio heard through a sound card, its
    /// input on the Run / S&P row, its output and PTT on the tab row —
    /// the RTTY tab still keeps the floor, every row noted.
    func testWithTheDeviceRowTheRTTYTabKeepsTheFloor() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RTTYMessagesPaneTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let suite = "RTTYMessagesPaneTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        let radio = RadioController()
        radio.makeDriver = { _ in RadioControllerRTTYTests.TonesOnlyDriver() }
        radio.audioInputDeviceID = { _ in nil }
        radio.watchAudioDevices = { _ in NSObject() }
        radio.connect(settings: settings)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyHearsThroughASoundCard, "precondition: the row shows")
        let voice = VoiceStore(library: VoiceLibrary(folder: folder))
        var noted = MessagesDraft(.standard, rttyDefaults: roundup)
        for i in 0..<MessagesDraft.slotCount { noted[rtty: .run, i] = "{MYCALL} [\(i)] é QRZ QRZ QRZ" }
        let editor = MessagesEditor(document: LogDocument(), settings: settings, voiceStatus: .unsupported,
                                    voiceBank: nil, voiceStore: voice, radio: radio,
                                    undoManager: nil, onPlayToRadio: { _ in }, initialClass: .digital, measuring: noted)
        XCTAssertEqual(fitting(editor), CGSize(width: 900, height: 560))
    }

    // MARK: Which modem

    /// ⌥⌘O is the key, and it switches the setting the picker shows, both
    /// ways; the picker's words name no maker's mode.
    func testOptionCommandOSwitchesTheModem() throws {
        XCTAssertEqual(RTTYModemRow.switchShortcut, KeyboardShortcut("o", modifiers: [.command, .option]))
        let suite = "RTTYMessagesPaneTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.rttyModemChoice, .radioModem)
        RTTYModemRow.switchModem(settings)
        XCTAssertEqual(settings.rttyModemChoice, .appModem)
        RTTYModemRow.switchModem(settings)
        XCTAssertEqual(settings.rttyModemChoice, .radioModem)
        XCTAssertEqual(RTTYModemChoice.allCases.map(RTTYModemRow.label),
                       ["The radio's own modem", "This app's modem"])
    }

    /// The row shows only on a radio with both modems; with it and the
    /// device rows showing (this app's modem chosen), every field noted,
    /// the RTTY tab keeps the floor.
    func testWithTheModemRowTheRTTYTabKeepsTheFloor() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RTTYMessagesPaneTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let suite = "RTTYMessagesPaneTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        settings.rttyModemChoice = .appModem
        let radio = RadioController()
        radio.makeDriver = { _ in RadioControllerRTTYModemTests.BothDriver() }
        radio.audioInputDeviceID = { _ in nil }
        radio.watchAudioDevices = { _ in NSObject() }
        radio.connect(settings: settings)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyOffersBothModems, "precondition: the modem row shows")
        XCTAssertTrue(radio.rttyHearsThroughASoundCard, "precondition: the device rows show")
        let voice = VoiceStore(library: VoiceLibrary(folder: folder))
        var noted = MessagesDraft(.standard, rttyDefaults: roundup)
        for i in 0..<MessagesDraft.slotCount { noted[rtty: .run, i] = "{MYCALL} [\(i)] é QRZ QRZ QRZ" }
        let editor = MessagesEditor(document: LogDocument(), settings: settings, voiceStatus: .unsupported,
                                    voiceBank: nil, voiceStore: voice, radio: radio,
                                    undoManager: nil, onPlayToRadio: { _ in }, initialClass: .digital, measuring: noted)
        XCTAssertEqual(fitting(editor), CGSize(width: 900, height: 560))
    }
}
