import SwiftUI

/// The network, at the top of the sidebar while this log is on it: where every
/// station is, who is on it, and whether its log matches this one. N1MM puts
/// this in a window of its own; here it is always in sight, and it reads the
/// link itself so a heartbeat redraws this and nothing else.
struct TeamSection: View {
    let link: TeamLink
    let currentBand: Band?
    let currentModeClass: ModeClass?

    /// More stations than this, and one with nothing to report takes one line,
    /// so a big team does not push the score off the screen.
    private static let roomy = 4

    private var missing: Int { link.stations.count { $0.lostAt != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("MULTI-OP NETWORK").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Spacer()
                Text(summary).font(.caption).foregroundStyle(needsLook ? .orange : .secondary)
            }
            ForEach(link.stations) { peer in
                TeamPeerRow(peer: peer, isOnMyBand: isOnMyBand(peer),
                            isCompact: link.stations.count > Self.roomy, forget: { link.forget(peer) })
            }
        }
    }

    private var needsLook: Bool {
        trouble != nil || link.stations.contains { $0.needsLook }
    }

    private var trouble: String? { link.trouble ?? link.n1mm.trouble }

    private var summary: String {
        if trouble != nil || link.n1mm.isContestUnknown { return "network trouble — ⌥⌘N" }
        if link.stations.isEmpty { return "looking for stations…" }
        if missing > 0 { return missing == 1 ? "1 station missing" : "\(missing) stations missing" }
        let keptOut = link.stations.count(where: \.isKeptOut)
        if keptOut > 0 { return (keptOut == 1 ? "1 station" : "\(keptOut) stations") + " not connected — ⌥⌘N" }
        if link.stations.contains(where: { $0.problem != nil || $0.difference != nil }) { return "needs a look — ⌥⌘N" }
        guard link.stations.allSatisfy(\.isInStep) else { return "catching up" }
        return "all in step"
    }

    /// Two transmitters on one band and mode is either a mistake or a dupe
    /// factory, and nobody notices it from their own chair.
    private func isOnMyBand(_ peer: TeamLink.Peer) -> Bool {
        guard peer.lostAt == nil, let status = peer.status, !status.band.isEmpty,
              status.band == currentBand?.rawValue else { return false }
        return ModeClass.classify(rawMode: status.mode) == currentModeClass
    }
}

/// One station, on two lines that fit the sidebar's narrowest width.
struct TeamPeerRow: View {
    let peer: TeamLink.Peer
    var isOnMyBand = false
    var isCompact = false
    var forget: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 16)
                Text(peer.name).fontWeight(.semibold).lineLimit(1)
                if let call = peer.status?.operatorCall, !call.isEmpty {
                    Text(call).monospaced().foregroundStyle(Color.accentColor)
                }
                Spacer(minLength: 4)
                if isOneLine {
                    Text([peer.status?.band, peer.status?.mode].compactMap(\.self).joined(separator: " "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help(detail)
                }
                if peer.lostAt != nil {
                    Button("Dismiss", systemImage: "xmark.circle.fill", action: forget)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Take \(peer.name) off the list — it comes back by itself if it rejoins")
                } else if peer.problem == nil, let status = peer.status {
                    Text("\(status.contactCount)").monospacedDigit().foregroundStyle(.secondary)
                        .help(peer.isN1MM ? "Contacts logged there that are in this log — an N1MM Logger+ station"
                              : peer.isInStep ? "Contacts in its log — the same as this one"
                                            : "Contacts in its log — still catching up")
                }
            }
            .font(.callout)
            if !isOneLine {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(isPlain ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 22)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var icon: String {
        if peer.lostAt != nil { return "wifi.slash" }
        if peer.isKeptOut { return "nosign" }
        if peer.problem != nil || peer.difference != nil { return "exclamationmark.triangle.fill" }
        guard peer.isInStep else { return "arrow.triangle.2.circlepath" }
        // Hollow: its contacts are all here, and its setup is for people to compare.
        return peer.unsaid.isEmpty ? "checkmark.circle.fill" : "checkmark.circle"
    }

    private var tint: Color {
        peer.lostAt != nil || peer.problem != nil || peer.difference != nil ? .orange
            : !peer.isInStep ? .secondary : peer.unsaid.isEmpty ? .green : .secondary
    }

    private var isOneLine: Bool { isCompact && isPlain }

    private var isPlain: Bool { !peer.needsLook && !isOnMyBand }

    private var detail: String {
        Self.warning(peer) ?? (Self.doing(peer.status) + (isOnMyBand ? " — same band and mode as you" : "")
            + (peer.unsaid.isEmpty ? "" : " — compare setup by eye"))
    }

    /// "40m CW 7034 Run"
    static func doing(_ status: TeamStatus?) -> String {
        guard let status else { return "Connecting…" }
        return [status.band, status.mode, status.frequencyKHz.map(String.init) ?? "",
                status.isRunning ? "Run" : "S&P"]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func warning(_ peer: TeamLink.Peer) -> String? {
        if let lost = peer.lostAt {
            return "Not heard since \(UTCTime.zulu(lost)). Its contacts arrive when it is back."
        }
        if peer.isKeptOut, let problem = peer.problem { return "\(peer.name) is not connected: it \(problem)." }
        if let problem = peer.problem ?? peer.difference { return "\(peer.name) \(problem)." }
        guard peer.isClockOff, let offset = peer.clockOffset else { return nil }
        let size = abs(offset) < 120 ? "\(Int(abs(offset).rounded())) seconds"
            : "\(Int((abs(offset) / 60).rounded())) minutes"
        return "Its clock is \(size) \(offset > 0 ? "ahead of" : "behind") this Mac’s, so contact times will disagree."
    }
}

extension TeamLink.Peer {
    /// Something here a person has to see to.
    var needsLook: Bool { lostAt != nil || problem != nil || difference != nil || isClockOff }
}
