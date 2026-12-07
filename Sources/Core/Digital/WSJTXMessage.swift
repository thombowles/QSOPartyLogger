import Foundation

// The WSJT-X UDP message codec: bytes in, typed messages out; typed commands in,
// bytes out. No socket, no UI.
//
// Source: `docs/research/wsjtx/NetworkMessage.hpp`, WSJT-X master, fetched
// 2026-12-06 (Constitution Article 1). Qt wire forms:
// `docs/research/wsjtx/qt-datastream-format.md`.
//
// RECONCILIATION WITH THE BRIEF'S FIELD LISTS (checked 2026-12-06, in the
// header's own order). No difference was found in any list.
//   Heartbeat 0   id, max schema (quint32), version, revision            same
//   Status 1      id ... txMessage, 22 fields in the order of WSJTXStatus same
//   Decode 2      id, new, time, snr, dt (double), df, mode, message,
//                 low confidence, off air                                 same
//   Clear 3       id (+ quint8 window, In only; not sent by this app)     same
//   Reply 4       id, time, snr, dt, df, mode, message, low confidence,
//                 modifiers (quint8)                                      same
//   QSO Logged 5  id, time off, DX call, DX grid, tx freq (quint64), mode,
//                 report sent, report received, tx power, comments, name,
//                 time on, operator call, my call, my grid, exchange sent,
//                 exchange received, propagation mode                     same
//   Close 6, Halt Tx 8 (id, auto-Tx-only bool), SwitchConfiguration 14
//   (id, name)                                                            same
//   Configure 15  id, mode, frequency tolerance (quint32), submode, fast
//                 mode (bool), T/R period (quint32), Rx DF (quint32), DX call,
//                 DX grid, generate messages (bool)
// Message types and their numbers are the header's `enum Type`; the brief's
// "Clear 3, Reply 4, QSO Logged 5, Close 6, Halt Tx 8, Switch 14, Configure 15"
// match it. Type 12 (Logged ADIF) is the brief's "unknown type" example.
//
// CONFIGURE: which fields have a "no change" value. The header says: "For utf8
// string fields an empty value implies no change, for the quint32 Rx DF and
// Frequency Tolerance fields the maximum quint32 value implies no change."
//   mode             sent: the new mode
//   frequency tol.   sent: 0xFFFFFFFF (no change, per the header)
//   submode          sent: empty string (no change, per the header)
//   fast mode        sent: keeping.fastMode — a bool has no "no change" value
//   T/R period       sent: keeping.trPeriod — the header names no "no change"
//                    value for it (only Rx DF and Frequency Tolerance)
//   Rx DF            sent: 0xFFFFFFFF (no change, per the header)
//   DX call, DX grid sent: empty string (no change, per the header)
//   generate messages sent: false — a bool with no "no change" value, and
//                    WSJTXStatus carries nothing to keep; false asks WSJT-X
//                    not to generate the standard messages for the DX call
//                    (which is blank anyway), so nothing is changed
// Whether WSJT-X applies a kept T/R period that no longer suits the new mode is
// not stated by the header ("Invalid or unrecognized values will be silently
// ignored"); nothing was tried against a running WSJT-X.
//
// HIGHLIGHT CALLSIGN 13: id, callsign, background QColor, foreground QColor,
// highlight last (bool), in the header's order. An invalid QColor in either
// field clears that call's highlight; the callsign "CLEARALL!" clears WSJT-X's
// whole list (but, per the header, not what is already on screen). QColor's
// wire form is `qt-datastream-format.md`'s, from qtbase's own `operator<<`.

struct WSJTXStatus: Equatable, Sendable {
    var id: String; var dialFrequencyHz: UInt64; var mode: String; var dxCall: String
    var report: String; var txMode: String; var txEnabled: Bool; var transmitting: Bool
    var decoding: Bool; var rxDF: UInt32; var txDF: UInt32; var deCall: String
    var deGrid: String; var dxGrid: String; var txWatchdog: Bool; var subMode: String
    var fastMode: Bool; var specialOperationMode: UInt8; var frequencyTolerance: UInt32
    var trPeriod: UInt32; var configurationName: String; var txMessage: String
}

struct WSJTXDecode: Equatable, Sendable {
    var id: String; var isNew: Bool; var timeMs: UInt32; var snr: Int32
    var deltaTime: Double; var deltaFrequency: UInt32; var mode: String
    var message: String; var lowConfidence: Bool; var offAir: Bool
}

struct WSJTXLoggedQSO: Equatable, Sendable {
    var id: String; var timeOff: Date; var dxCall: String; var dxGrid: String
    var txFrequencyHz: UInt64; var mode: String; var reportSent: String
    var reportReceived: String; var txPower: String; var comments: String
    var name: String; var timeOn: Date; var operatorCall: String; var myCall: String
    var myGrid: String; var exchangeSent: String; var exchangeReceived: String
    var propagationMode: String
}

enum WSJTXMessage: Equatable, Sendable {
    case heartbeat(id: String, maxSchema: UInt32, version: String, revision: String)
    case status(WSJTXStatus)
    case decode(WSJTXDecode)
    case clear(id: String)
    case qsoLogged(WSJTXLoggedQSO)
    case close(id: String)
    case other(type: UInt32, id: String)

    static let magic: UInt32 = 0xADBC_CBDA
    static let highestSchema: UInt32 = 3

    /// nil for a wrong magic, a schema above 3, or a body too short to hold an id.
    static func parse(_ datagram: Data) -> WSJTXMessage? {
        var r = QtDataStreamReader(datagram)
        do {
            guard try r.uint32() == magic else { return nil }
            guard try r.uint32() <= highestSchema else { return nil }
            let type = try r.uint32()
            let id = try r.utf8()
            switch type {
            case 0:
                let maxSchema = try r.uint32()
                return .heartbeat(id: id, maxSchema: maxSchema,
                                  version: try r.utf8(), revision: try r.utf8())
            case 1: return .status(try parseStatus(&r, id: id))
            case 2: return .decode(try parseDecode(&r, id: id))
            case 3: return .clear(id: id)
            case 5: return .qsoLogged(try parseLogged(&r, id: id))
            case 6: return .close(id: id)
            default: return .other(type: type, id: id)
            }
        } catch {
            return nil
        }
    }

    /// Everything up to and including the `decoding` flag is required. Past it,
    /// a datagram that ends keeps the fields read so far and defaults the rest,
    /// because those later fields were added to the header over time.
    private static func parseStatus(_ r: inout QtDataStreamReader, id: String) throws -> WSJTXStatus {
        var s = WSJTXStatus(
            id: id, dialFrequencyHz: try r.uint64(), mode: try r.utf8(), dxCall: try r.utf8(),
            report: try r.utf8(), txMode: try r.utf8(), txEnabled: try r.bool(),
            transmitting: try r.bool(), decoding: try r.bool(),
            rxDF: 0, txDF: 0, deCall: "", deGrid: "", dxGrid: "", txWatchdog: false,
            subMode: "", fastMode: false, specialOperationMode: 0, frequencyTolerance: 0,
            trPeriod: 0, configurationName: "", txMessage: "")
        do {
            s.rxDF = try r.uint32()
            s.txDF = try r.uint32()
            s.deCall = try r.utf8()
            s.deGrid = try r.utf8()
            s.dxGrid = try r.utf8()
            s.txWatchdog = try r.bool()
            s.subMode = try r.utf8()
            s.fastMode = try r.bool()
            s.specialOperationMode = try r.uint8()
            s.frequencyTolerance = try r.uint32()
            s.trPeriod = try r.uint32()
            s.configurationName = try r.utf8()
            s.txMessage = try r.utf8()
        } catch {
            // The datagram ended: keep what was read.
        }
        return s
    }

    private static func parseDecode(_ r: inout QtDataStreamReader, id: String) throws -> WSJTXDecode {
        WSJTXDecode(id: id, isNew: try r.bool(), timeMs: try r.timeMs(), snr: try r.int32(),
                    deltaTime: try r.double(), deltaFrequency: try r.uint32(), mode: try r.utf8(),
                    message: try r.utf8(), lowConfidence: try r.bool(), offAir: try r.bool())
    }

    private static func parseLogged(_ r: inout QtDataStreamReader, id: String) throws -> WSJTXLoggedQSO {
        WSJTXLoggedQSO(
            id: id, timeOff: try r.dateTime(), dxCall: try r.utf8(), dxGrid: try r.utf8(),
            txFrequencyHz: try r.uint64(), mode: try r.utf8(), reportSent: try r.utf8(),
            reportReceived: try r.utf8(), txPower: try r.utf8(), comments: try r.utf8(),
            name: try r.utf8(), timeOn: try r.dateTime(), operatorCall: try r.utf8(),
            myCall: try r.utf8(), myGrid: try r.utf8(), exchangeSent: try r.utf8(),
            exchangeReceived: try r.utf8(), propagationMode: try r.utf8())
    }
}

/// An RGB `QColor` as Qt holds it: 16 bits a component. nil where one is
/// expected means an invalid `QColor` — in Highlight Callsign, "clear".
struct WSJTXColor: Equatable, Sendable {
    var red: UInt16; var green: UInt16; var blue: UInt16
}

extension WSJTXColor {
    /// 8-bit components stored the way Qt's `QColor::setRgb` stores them
    /// (`c * 0x101`, so 0xFF becomes 0xFFFF).
    init(red8: UInt8, green8: UInt8, blue8: UInt8) {
        self.init(red: UInt16(red8) * 0x101, green: UInt16(green8) * 0x101, blue: UInt16(blue8) * 0x101)
    }
}

enum WSJTXCommand: Equatable, Sendable {
    case reply(to: WSJTXDecode, modifiers: UInt8)
    case haltTx(id: String, autoTxOnly: Bool)
    case configureMode(id: String, mode: String, keeping: WSJTXStatus)
    case switchConfiguration(id: String, name: String)
    case close(id: String)
    case highlight(id: String, call: String, background: WSJTXColor?, foreground: WSJTXColor?, lastOnly: Bool)

    /// The header's callsign for "clear the whole highlight list".
    static let clearAllCallsign = "CLEARALL!"

    func encoded(schema: UInt32) -> Data {
        var w = QtDataStreamWriter()
        w.uint32(WSJTXMessage.magic)
        w.uint32(schema)
        switch self {
        case .reply(let d, let modifiers):
            w.uint32(4)
            w.utf8(d.id)
            w.timeMs(d.timeMs)
            w.int32(d.snr)
            w.double(d.deltaTime)
            w.uint32(d.deltaFrequency)
            w.utf8(d.mode)
            w.utf8(d.message)
            w.bool(d.lowConfidence)
            w.uint8(modifiers)
        case .haltTx(let id, let autoTxOnly):
            w.uint32(8)
            w.utf8(id)
            w.bool(autoTxOnly)
        case .configureMode(let id, let mode, let kept):
            w.uint32(15)
            w.utf8(id)
            w.utf8(mode)
            w.uint32(.max)                  // frequency tolerance: no change
            w.utf8("")                      // submode: no change
            w.bool(kept.fastMode)           // no "no change" value
            w.uint32(kept.trPeriod)         // no "no change" value named
            w.uint32(.max)                  // Rx DF: no change
            w.utf8("")                      // DX call: no change
            w.utf8("")                      // DX grid: no change
            w.bool(false)                   // generate messages
        case .switchConfiguration(let id, let name):
            w.uint32(14)
            w.utf8(id)
            w.utf8(name)
        case .close(let id):
            w.uint32(6)
            w.utf8(id)
        case .highlight(let id, let call, let background, let foreground, let lastOnly):
            w.uint32(13)
            w.utf8(id)
            w.utf8(call)
            w.color(background)
            w.color(foreground)
            w.bool(lastOnly)
        }
        return w.data
    }
}

private extension QtDataStreamWriter {
    /// `operator<<(QDataStream &, const QColor &)` for stream versions 7 and
    /// later: qint8 spec, then quint16 alpha, red, green, blue, pad. A valid
    /// colour is spec 1 (`Rgb`), opaque; an invalid one is spec 0 (`Invalid`)
    /// with the fields `QColor::invalidate()` leaves: alpha 0xFFFF, the rest 0.
    mutating func color(_ c: WSJTXColor?) {
        uint8(c == nil ? 0 : 1)
        uint16(0xFFFF)
        uint16(c?.red ?? 0)
        uint16(c?.green ?? 0)
        uint16(c?.blue ?? 0)
        uint16(0)
    }

    mutating func uint16(_ v: UInt16) {
        uint8(UInt8(v >> 8))
        uint8(UInt8(v & 0xFF))
    }
}
