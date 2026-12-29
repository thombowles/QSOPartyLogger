import Foundation

/// What Setup and the decode list say about monitoring several slices: which
/// WSJT-X belongs to which slice, whether each is running and reporting here,
/// and what to change when one is not (design 2026-12-29, slices in Setup).
///
/// This app cannot read or write WSJT-X's settings — its sandbox keeps it out
/// of other programs' files — so each thing said here comes from what WSJT-X
/// reports, or from counting the WSJT-X that are running.
extension DigitalLink {

    /// One slice, and the WSJT-X that listens to it.
    struct Slice: Identifiable, Equatable, Sendable {
        enum Report: Equatable, Sendable {
            /// The link is not running, so nothing can be known.
            case notLinked
            case notRunning
            /// This app has just asked for it, and it is not heard yet.
            case starting
            /// Running, and sending its reports somewhere else.
            case notReporting
            /// Not heard; more are missing than are running unheard, so which
            /// of them is running cannot be told.
            case notHeard
            /// Heard this session, then nothing for `silenceLimit`.
            case silent
            case reporting
        }

        let index: Int
        /// The WSJT-X's own short name: `WSJT-X`, or its rig name.
        let program: String
        let report: Report
        /// Its mode, frequency and band, as it reports them.
        let place: String?
        /// Its radio connection looks right, as far as the reports can show.
        let radioIsRight: Bool

        var id: Int { index }
        var letter: String { DigitalLink.sliceLetter(index) }
    }

    nonisolated static func sliceLetter(_ index: Int) -> String {
        guard (0..<26).contains(index), let scalar = UnicodeScalar(65 + index) else { return "\(index + 1)" }
        return String(Character(scalar))
    }

    /// The rig name Setup gives a slice's WSJT-X; the first has none.
    nonisolated static func rigName(slice index: Int) -> String? {
        index == 0 ? nil : "Slice" + sliceLetter(index)
    }

    /// The id a slice's WSJT-X reports under when Setup's names are used.
    nonisolated static func programID(slice index: Int) -> String {
        rigName(slice: index).map { plainID + " - " + $0 } ?? plainID
    }

    /// The Terminal command that starts a WSJT-X with a rig name, for an
    /// operator who has not put the script in place (`DigitalLink+Starter.swift`).
    nonisolated static func startCommand(rigName: String, appPath: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-")
        let isPlain = appPath.unicodeScalars.allSatisfy(plain.contains)
        let path = isPlain ? appPath : shellQuoted(appPath)
        return "open -n \(path) --args --rig-name=\(rigName)"
    }

    /// The first `count` slices. The plain WSJT-X is slice A's; each other is
    /// matched by its rig name, and one with a rig name of the operator's own
    /// takes the first slice left over.
    func sliceSetup(count: Int) -> [Slice] {
        let count = min(max(count, 1), Self.instanceLimit)
        var matched: [Int: Instance] = [:]
        for index in 0..<count {
            let id = Self.programID(slice: index)
            matched[index] = instances.first { $0.id == id }
        }
        var others = instances.filter { instance in
            instance.id != Self.plainID && !matched.values.contains { $0.id == instance.id }
        }[...]
        for index in 1..<max(count, 1) where matched[index] == nil { matched[index] = others.popFirst() }

        let missing = count - matched.count
        return (0..<count).map { index in
            let instance = matched[index]
            let report: Slice.Report
            if let instance {
                report = instance.isLost ? .silent : .reporting
            } else if !Self.isUp(phase) {
                report = .notLinked
            } else if starting[index] != nil {
                report = .starting
            } else if unheardPrograms == 0 {
                report = .notRunning
            } else {
                report = unheardPrograms >= missing ? .notReporting : .notHeard
            }
            return Slice(index: index,
                         program: instance?.name ?? Self.rigName(slice: index) ?? Self.programName,
                         report: report,
                         place: instance.flatMap { $0.isLost ? nil : Self.place($0) },
                         radioIsRight: report == .reporting && instance.map { radioIsRight($0, index: index) } == true)
        }
    }

    /// `FT8  14.074 MHz  20m`.
    private nonisolated static func place(_ instance: Instance) -> String? {
        guard let status = instance.status else { return nil }
        let mhz = String(format: "%.3f MHz", locale: Locale(identifier: "en_US_POSIX"),
                         Double(status.dialFrequencyHz) / 1_000_000)
        return [status.mode, mhz, instance.band?.rawValue].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: "  ")
    }

    /// The first: not through this app, whose radio follows the slice picked
    /// in the SDR program. Any other: on a frequency no other WSJT-X is on,
    /// which two sharing a slice never are.
    private func radioIsRight(_ instance: Instance, index: Int) -> Bool {
        if index == 0 { return radioPath == .ownConnection }
        guard let dial = instance.status.flatMap({ Int(exactly: $0.dialFrequencyHz) }), dial > 0 else { return false }
        return !instances.contains { other in
            guard other.id != instance.id, !other.isLost,
                  let there = other.status.flatMap({ Int(exactly: $0.dialFrequencyHz) }) else { return false }
            let (gap, overflow) = dial.subtractingReportingOverflow(there)
            return !overflow && gap.magnitude < UInt(Self.sameDialHz)
        }
    }

    /// What to set in a WSJT-X that does not report here.
    nonisolated static func reportingFix(port: Int) -> String {
        "In its Settings › Reporting, set UDP Server to 127.0.0.1 and the port to \(port), then press OK"
    }

    /// For the decode list: a WSJT-X that should be in it runs, but sends its
    /// reports elsewhere. Nil while enough are heard for the slices asked for
    /// — one more may be there for another purpose, WSPR say.
    var unheardNote: String? {
        guard Self.isUp(phase), unheardIsSettled, unheardPrograms > 0, instances.count < slices else { return nil }
        let silent = sliceSetup(count: slices).filter { $0.report == .notReporting }
        let who = silent.isEmpty ? "A WSJT-X" : silent.map(\.program).joined(separator: " and ")
        return "\(who) \(silent.count > 1 ? "are" : "is") running but not reporting here. "
            + Self.reportingFix(port: listeningPort)
    }
}
