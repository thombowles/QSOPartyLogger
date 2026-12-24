import SwiftUI

/// A multiplier somebody has spotted and this log still needs: a red outline
/// round whatever the list draws for it, a click that tunes there, and a
/// right-click that lists every station good for it.
///
/// The outline is faint where every station is on another band, so the ones a
/// click can reach without changing band stand out.
struct SpottedMultChip<Label: View>: View {
    let mult: SpottedMultBoard.Mult
    let stations: [SpottedMultBoard.Station]
    let band: Band?
    /// What the list says of the multiplier itself; the stations follow it.
    let help: String
    let model: SpottedMultModel
    @ViewBuilder let label: Label

    private var isHere: Bool { stations.contains { $0.band == band } }

    var body: some View {
        Button {
            model.tune(to: mult)
        } label: {
            label
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.red.opacity(isHere ? 1 : 0.45), lineWidth: isHere ? 1.5 : 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Self.helpText(help, stations: stations))
        .contextMenu {
            ForEach(stations) { station in
                Button(station.line) { model.tune(to: station) }
            }
        }
        .accessibilityLabel("\(mult.value), needed, spotted")
        .accessibilityHint(Self.helpText(help, stations: stations))
    }

    /// The most stations a tooltip lists; the menu lists them all.
    nonisolated static var tooltipLimit: Int { 6 }

    nonisolated static func helpText(_ help: String, stations: [SpottedMultBoard.Station]) -> String {
        var lines = help.isEmpty ? [] : [help]
        lines += stations.prefix(tooltipLimit).map(\.line)
        if stations.count > tooltipLimit { lines.append("and \(stations.count - tooltipLimit) more") }
        lines.append(stations.count > 1 ? "Click to tune; click again for the next one" : "Click to tune")
        return lines.joined(separator: "\n")
    }
}
