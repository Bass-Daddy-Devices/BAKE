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
                        Divider()
                        modulationSection(sections.modulation, node: node)
                        if !sections.settings.isEmpty {
                            Divider()
                            section("Settings", sections.settings, node: node, values: values)
                        }
                        if model.isEditingInside, ProjectFile.canPromote(node.kind) {
                            Divider()
                            PromoteSection(node: node, project: $project)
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

    /// Page 2's ticks (V1 wiring): ticking adds the control's `mod.<param>` pin; unticking removes its wire.
    @ViewBuilder
    private func modulationSection(_ rows: [InspectorSections.ModulationRow], node: Node) -> some View {
        Text("Modulation").font(.caption).foregroundStyle(.secondary)
        if rows.isEmpty {
            Text("Nothing to modulate").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(rows, id: \.parameter.id) { row in
            Toggle(row.parameter.name, isOn: Binding(
                get: { row.isModulated },
                set: { isOn in $project.edit { $0.setModulated(row.parameter.id, of: node.id, isOn) } }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)
            .accessibilityIdentifier("modulate.\(row.parameter.id)")
        }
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

/// Inside a custom node: which of this card's controls also show on the custom node, as its own.
private struct PromoteSection: View {
    let node: Node
    @Binding var project: ProjectFile

    var body: some View {
        let parameters = NodeCatalog.definition(for: node.kind).parameters.filter { $0.role != .hidden }
        VStack(alignment: .leading, spacing: 6) {
            Text("On the Custom Node").font(.caption).foregroundStyle(.secondary)
            ForEach(parameters, id: \.id) { parameter in
                Toggle(parameter.name, isOn: Binding(
                    get: { node.promoted?.contains(parameter.id) == true },
                    set: { isOn in $project.edit { $0.setPromoted(parameter.id, of: node.id, isOn) } }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
            }
        }
    }
}
