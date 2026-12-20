import BakeGraph
import SwiftUI

/// The right-hand Inspector (V2): every control of the selected node, each with a pin that also puts it on the card.
struct InspectorView: View {
    /// The selected node as shown (slider previews applied); nil when nothing, or several nodes, are selected.
    let node: Node?
    @Binding var project: ProjectFile
    let model: CanvasModel
    var inputSummaries: [PinID: NodeSummary] = [:]

    var body: some View {
        Group {
            if let node {
                let sections = InspectorSections(node: node, in: project)
                let values = NodeCatalog.resolvedParameters(of: node, in: project)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(sections.title).font(.headline)
                        section("Parameters", sections.parameters, node: node, values: values)
                        if !sections.settings.isEmpty {
                            Divider()
                            section("Settings", sections.settings, node: node, values: values)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView("No Selection", systemImage: "slider.horizontal.3",
                                       description: Text("Select a node to see its controls."))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inspector")
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [InspectorSections.Row], node: Node, values: [ParameterID: ParameterValue]) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary)
        if rows.isEmpty {
            Text("None").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(rows, id: \.parameter.id) { row in
            InspectorRow(row: row, value: values[row.parameter.id], node: node, project: $project, model: model,
                         inputSummaries: inputSummaries)
        }
    }
}

/// One control and its pin: hollow = Inspector only, filled = on the card too.
private struct InspectorRow: View {
    let row: InspectorSections.Row
    let value: ParameterValue?
    let node: Node
    @Binding var project: ProjectFile
    let model: CanvasModel
    let inputSummaries: [PinID: NodeSummary]

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ParameterControl(
                parameter: row.parameter, value: value, node: node.id, project: $project, model: model,
                modulation: ControlModulation.of(row.parameter.id, on: node, inputs: inputSummaries)
            )
            Button(row.isPinned ? "Unpin from Card" : "Pin to Card", systemImage: row.isPinned ? "pin.fill" : "pin") {
                $project.edit { $0.setPinned(row.parameter.id, of: node.id, !row.isPinned) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(row.isPinned ? Color.pink : Color.secondary)
            .help(row.isPinned ? "Take \(row.parameter.name) off the card" : "Show \(row.parameter.name) on the card")
            .accessibilityIdentifier("pinToCard.\(row.parameter.id)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("row.\(row.parameter.id)")
    }
}
