import BakeGraph
import SwiftUI

/// The right-hand Inspector (V2): every control of the selected node, each with a pin that also puts it on the card,
/// or a modulator when one is being inspected.
struct InspectorView: View {
    /// The selected node as shown (slider previews applied); nil when nothing, or several nodes, are selected.
    let node: Node?
    @Binding var project: ProjectFile
    let model: CanvasModel
    /// Opens a modulator's rig in the Studio; nil hides Edit Rig.
    var editRig: ((NodeID) -> Void)?
    var inputSummaries: [PinID: NodeSummary] = [:]

    var body: some View {
        // Slider previews show while dragging, on a modulator as on a card.
        let shown = model.displayed(project)
        Group {
            if let id = model.inspectedModulator, let modulator = shown.modulator(id) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        modulatorView(modulator, in: shown)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if let node {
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

    /// Each control's modulation: + Mod when nothing drives it, else its source with Trim and unlink.
    @ViewBuilder
    private func modulationSection(_ rows: [InspectorSections.ModulationRow], node: Node) -> some View {
        Text("Modulation").font(.caption).foregroundStyle(.secondary)
        if rows.isEmpty {
            Text("Nothing to modulate").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(rows, id: \.parameter.id) { row in
            HStack(spacing: 6) {
                Text(row.parameter.name).font(.caption)
                Spacer()
                switch row.source {
                case .none:
                    if row.isModulated {
                        Button("Remove Pin", systemImage: "minus.circle") {
                            $project.edit { $0.setModulated(row.parameter.id, of: node.id, false) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Take the empty modulation pin off the card")
                        .accessibilityIdentifier("removePin.\(row.parameter.id)")
                    }
                    addModulationMenu(for: row.parameter.id, of: node)
                case .modulator(let id, let name):
                    Button(name) { model.inspectedModulator = id }
                        .buttonStyle(.link)
                        .font(.caption)
                        .help("Show \(name)")
                        .accessibilityIdentifier("modulator.\(row.parameter.id)")
                    Button("Unlink", systemImage: "xmark.circle") {
                        // Unticking removes the modulator's edge too, and leaves no empty pin on the card.
                        $project.edit { $0.setModulated(row.parameter.id, of: node.id, false) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Stop \(name) driving \(row.parameter.name)")
                    .accessibilityIdentifier("unlink.\(row.parameter.id)")
                case .canvasWire:
                    Text("From canvas wire").font(.caption).foregroundStyle(.secondary)
                }
            }
            if row.source != .none {
                trimSlider(row.parameter.id, of: node)
            }
        }
    }

    /// + Mod: an existing modulator, a new one, or a pin for a canvas wire (V1). Modulators belong to the
    /// project, so inside a custom node only the canvas wire is offered.
    private func addModulationMenu(for parameter: ParameterID, of node: Node) -> some View {
        Menu("Add Modulation", systemImage: "plus") {
            if !model.isEditingInside {
                ForEach(project.modulators, id: \.id) { modulator in
                    let name = project.definition(of: modulator)?.name ?? "Modulator"
                    let outputs = NodeCatalog.pins(of: modulator, in: project).filter { $0.direction == .output }
                    ForEach(outputs, id: \.id) { output in
                        let label = outputs.count == 1 ? name : "\(name) › \(NodeCatalog.label(of: output.id, on: modulator, in: project))"
                        let source = PinRef(node: modulator.id, pin: output.id)
                        // Shown but not offered when it would close a loop (2e-2), as in the Tap menu.
                        let loops = project.wouldLoop(assigning: source, to: node.id)
                        Button(loops ? "\(label) (would loop)" : label) {
                            $project.edit { try? $0.assign(source, to: node.id, parameter: parameter) }
                        }
                        .disabled(loops)
                    }
                }
                Menu("New Modulator") {
                    ForEach(ProjectFile.quickModulatorKinds, id: \.self) { kind in
                        Button(kind.title) {
                            // Creating and assigning is one edit, so one undo step.
                            $project.edit { project in
                                guard let modulator = project.addQuickModulator(kind) else { return }
                                // A follower listens to whatever feeds this card: upstream, so it never loops.
                                if ProjectFile.needsTap(kind), let source = ModulatorTaps.defaultTap(for: node.id, in: project) {
                                    try? project.setTap(PinRef(node: modulator, pin: "in1"), from: source)
                                }
                                try? project.assign(PinRef(node: modulator, pin: "out1"), to: node.id, parameter: parameter)
                            }
                        }
                        .accessibilityIdentifier("newModulator.\(kind.rawValue)")
                    }
                }
                Divider()
            }
            Button("Wire on Canvas") { $project.edit { $0.setModulated(parameter, of: node.id, true) } }
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Modulate this control")
        .accessibilityIdentifier("addModulation.\(parameter)")
    }

    /// −1…+1, previewed while dragging and written once on release (one undo step), like the old knob.
    private func trimSlider(_ parameter: ParameterID, of node: Node) -> some View {
        let trim = node.modulationTrims[parameter] ?? 1
        return HStack(spacing: 6) {
            Text("Trim").font(.caption2).foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { trim }, set: { model.previewTrim($0, for: parameter, of: node.id) }),
                in: -1...1,
                onEditingChanged: { editing in if !editing { $project.edit { model.commitTrim(in: &$0) } } }
            )
            .controlSize(.mini)
            .accessibilityLabel("Trim")
            .accessibilityValue(trim.formatted(.number.precision(.fractionLength(2))))
            .accessibilityIdentifier("trim.\(parameter)")
        }
    }

    /// A modulator in place of the selection: its name, its controls, what it drives, and Delete.
    @ViewBuilder
    private func modulatorView(_ modulator: Node, in shown: ProjectFile) -> some View {
        let sections = InspectorSections(node: modulator, in: shown)
        let values = NodeCatalog.resolvedParameters(of: modulator, in: shown)
        Button("Back", systemImage: "chevron.left") { model.inspectedModulator = nil }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("inspectorBack")
        ModulatorNameField(name: sections.title, model: model) { name in
            $project.edit { $0.renameModulator(modulator.id, to: name) }
        }
        Text("Controls").font(.caption).foregroundStyle(.secondary)
        if sections.parameters.isEmpty {
            Text("None").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(sections.parameters, id: \.parameter.id) { row in
            ParameterControl(parameter: row.parameter, value: values[row.parameter.id], node: modulator.id,
                             project: $project, model: model)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("row.\(row.parameter.id)")
        }
        if let editRig {
            Button("Edit Rig", systemImage: "square.on.square.dashed") { editRig(modulator.id) }
                .help("Open this modulator's nodes in the Studio")
                .accessibilityIdentifier("editRig")
        }
        let ports = ModulatorTaps.inputs(of: modulator.id, in: shown)
        if !ports.isEmpty {
            Divider()
            Text("Taps").font(.caption).foregroundStyle(.secondary)
            ForEach(ports, id: \.id) { port in
                TapRow(port: PinRef(node: modulator.id, pin: port.id), name: port.name, project: $project)
            }
        }
        Divider()
        Text("Targets").font(.caption).foregroundStyle(.secondary)
        let targets = shown.modulatorTargets(of: modulator.id)
        if targets.isEmpty {
            Text("Not driving anything").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(targets, id: \.self) { target in
            if let node = shown.node(target.target) {
                let card = shown.definition(of: node)?.name ?? node.kind.title
                let control = NodeCatalog.parameter(target.parameter, of: node, in: shown)?.name ?? target.parameter
                HStack(spacing: 6) {
                    Text("\(card) › \(control)").font(.caption)
                    Spacer()
                    Button("Unlink", systemImage: "xmark.circle") {
                        $project.edit { $0.setModulated(target.parameter, of: target.target, false) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Stop driving \(control)")
                    .accessibilityIdentifier("unlink.\(target.parameter)")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("target.\(target.parameter)")
                trimSlider(target.parameter, of: node)
            }
        }
        Divider()
        Button("Delete Modulator", systemImage: "trash", role: .destructive) {
            // Untick the targets so no empty pins appear on their cards; all one undo step.
            $project.edit { project in
                for target in project.modulatorTargets(of: modulator.id) {
                    project.setModulated(target.parameter, of: target.target, false)
                }
                project.removeModulator(modulator.id)
            }
            model.inspectedModulator = nil
        }
        .accessibilityIdentifier("deleteModulator")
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
        // A Dock diamond dropped on the row drives this control (V2).
        .modulatorDrop(onto: row.parameter, of: node.id, project: $project, model: model)
    }
}

/// One modulator input and the canvas audio it taps (Tap Audio From, 2e-2). Sources that would close a loop
/// are shown greyed out; picking one is one undo step.
private struct TapRow: View {
    let port: PinRef
    let name: String
    @Binding var project: ProjectFile

    var body: some View {
        let choices = ModulatorTaps.choices(for: port, in: project)
        let current = ModulatorTaps.source(of: port, in: project)
        let label = choices.first { $0.source == current }?.name
        HStack(spacing: 6) {
            Text(name).font(.caption)
            Spacer()
            Menu {
                Button("None") { tap(nil) }
                Divider()
                ForEach(choices, id: \.source) { choice in
                    Button(choice.wouldLoop ? "\(choice.name) (would loop)" : choice.name) { tap(choice.source) }
                        .disabled(choice.wouldLoop)
                }
            } label: {
                if let label {
                    Text(label)
                } else {
                    Text("Choose a source").foregroundStyle(.orange)
                }
            }
            .fixedSize()
            .help("The canvas audio \(name) listens to")
            .accessibilityLabel("Tap Audio From")
            .accessibilityValue(label ?? "Choose a source")
            .accessibilityIdentifier("tap.\(port.pin)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tapRow.\(port.pin)")
    }

    private func tap(_ source: PinRef?) {
        $project.edit { try? $0.setTap(port, from: source) }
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

/// A modulator's name, edited in place and written on Return.
private struct ModulatorNameField: View {
    let name: String
    let model: CanvasModel
    let onCommit: (String) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name", text: $draft)
            .font(.headline)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onAppear { draft = name; takeRenameRequest() }
            .onChange(of: name) { draft = name }
            .onChange(of: model.isRenamingModulator) { takeRenameRequest() }
            .onSubmit { if draft != name { onCommit(draft) } }
            .accessibilityIdentifier("modulatorName")
    }

    /// The Dock's Rename… asks for the name field once.
    private func takeRenameRequest() {
        guard model.isRenamingModulator else { return }
        model.isRenamingModulator = false
        isFocused = true
    }
}
