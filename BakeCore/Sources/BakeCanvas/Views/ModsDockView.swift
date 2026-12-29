import BakeGraph
import SwiftUI

/// The Active Mods Dock (V2): one diamond per modulator, and + for a new one. Click to inspect, hover to
/// outline what it drives, drag onto a control to assign it.
struct ModsDockView: View {
    @Binding var project: ProjectFile
    let model: CanvasModel
    /// Opens the Inspector when a diamond is clicked while it's hidden.
    let showInspector: () -> Void
    /// Opens a modulator's rig in the Studio.
    let openStudio: (NodeID) -> Void
    /// The diamond whose output labels are showing (it has several outputs and was just clicked).
    @State private var choosingOutputFor: NodeID?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(project.modulators, id: \.id) { modulator in
                diamond(modulator)
            }
            Menu("Add Modulator", systemImage: "plus") {
                Menu("New Modulator") {
                    // Sources and processors, then the followers, which listen to a tap.
                    ForEach(ProjectFile.quickModulatorKinds.filter { !ProjectFile.needsTap($0) }, id: \.self) { kind in
                        newModulatorButton(kind)
                    }
                    Divider()
                    ForEach(ProjectFile.quickModulatorKinds.filter(ProjectFile.needsTap), id: \.self) { kind in
                        newModulatorButton(kind)
                    }
                }
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Add a modulator")
            .accessibilityIdentifier("addModulator")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Modulators")
        .accessibilityIdentifier("modsDock")
    }

    private func diamond(_ modulator: Node) -> some View {
        let name = project.definition(of: modulator)?.name ?? "Modulator"
        let isInspected = model.inspectedModulator == modulator.id
        let outputs = ModulatorDrop.outputs(of: modulator.id, in: project)
        let armed = model.armedOutput(of: modulator.id, in: project)
        // With several outputs the caption names the one a drag carries: "LFO 1 › Out 2".
        let caption = outputs.count > 1 ? "\(name) › \(outputs.first { $0.id == armed }?.name ?? "")" : name
        return Button { click(modulator.id) } label: {
            VStack(spacing: 2) {
                Image(systemName: isInspected ? "diamond.fill" : "diamond")
                    .font(.title3)
                    .foregroundStyle(SignalType.control.color)
                Text(caption).font(.caption2).lineLimit(1)
            }
            .frame(minWidth: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { openStudio(modulator.id) })
        .onHover { inside in
            if inside { model.hoveredModulator = modulator.id }
            else if model.hoveredModulator == modulator.id { model.hoveredModulator = nil }
        }
        .onDragSessionUpdated { session in
            // Lets drop targets refuse a loop before the drop, not only on it.
            switch session.phase {
            case .initial, .active:
                if let armed { model.draggedOutput = PinRef(node: modulator.id, pin: armed) }
            default:
                model.draggedOutput = nil
            }
        }
        .draggable(ModulatorDrop.payload(for: modulator.id, output: outputs.count > 1 ? armed : nil)) {
            // A drag preview gets no proposed size: fixedSize keeps the name from collapsing to "…".
            Label(caption, systemImage: "diamond.fill")
                .font(.caption)
                .foregroundStyle(SignalType.control.color)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: Capsule())
        }
        .popover(isPresented: Binding(
            get: { choosingOutputFor == modulator.id },
            set: { if !$0, choosingOutputFor == modulator.id { choosingOutputFor = nil } }
        ), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Drag which output?").font(.caption).foregroundStyle(.secondary)
                ForEach(outputs, id: \.id) { port in
                    Button {
                        model.armedOutputs[modulator.id] = port.id
                        choosingOutputFor = nil
                    } label: {
                        Label(port.name, systemImage: port.id == armed ? "diamond.fill" : "diamond")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("modOutput.\(port.id)")
                }
            }
            .padding(10)
            // A container, so its buttons keep their own identifiers.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("modOutputs")
        }
        .contextMenu {
            Button("Inspect") { inspect(modulator.id) }
            Button("Rename…") {
                inspect(modulator.id)
                model.isRenamingModulator = true
            }
            Button("Edit Rig") { openStudio(modulator.id) }
            Divider()
            Button("Delete Modulator", role: .destructive) { delete(modulator.id) }
        }
        .help("\(name): click to inspect, double-click to edit its rig, drag onto a control to modulate it")
        .accessibilityLabel(name)
        .accessibilityValue(caption)
        .accessibilityAddTraits(isInspected ? .isSelected : [])
        .accessibilityIdentifier("mod.\(modulator.id.rawValue.uuidString)")
    }

    private func newModulatorButton(_ kind: NodeKind) -> some View {
        Button(kind.title) { add(kind) }
            .accessibilityIdentifier("dockNewModulator.\(kind.rawValue)")
    }

    /// A new modulator, unassigned, opened in the Inspector so its controls can be set before dragging it.
    /// A processor (S&H, Math…) opens in the Studio instead, to wire something into it. A follower taps the
    /// selected card's first audio output, in the same edit, when exactly one card is selected.
    private func add(_ kind: NodeKind) {
        var added: NodeID?
        let selection = model.selection
        $project.edit { project in
            added = project.addQuickModulator(kind)
            guard let added, ProjectFile.needsTap(kind), selection.count == 1,
                  let card = selection.first.flatMap(project.node),
                  let pin = NodeCatalog.pins(of: card, in: project).first(where: { $0.direction == .output && $0.signal == .audio })
            else { return }
            let source = PinRef(node: card.id, pin: pin.id)
            let port = PinRef(node: added, pin: "in1")
            if !project.wouldLoop(tapping: source, into: port) { try? project.setTap(port, from: source) }
        }
        guard let added else { return }
        if ProjectFile.needsInput(kind) { openStudio(added) } else { inspect(added) }
    }

    private func inspect(_ id: NodeID) {
        model.inspectedModulator = id
        showInspector()
    }

    /// A click inspects; on a modulator with several outputs it also pops up their labels, to choose
    /// which one a drag carries.
    private func click(_ id: NodeID) {
        inspect(id)
        if ModulatorDrop.outputs(of: id, in: project).count > 1 { choosingOutputFor = id }
    }

    /// As the Inspector's Delete Modulator: untick its targets so no empty pins are left. One undo step.
    private func delete(_ id: NodeID) {
        $project.edit { project in
            for target in project.modulatorTargets(of: id) {
                project.setModulated(target.parameter, of: target.target, false)
            }
            project.removeModulator(id)
        }
        if model.inspectedModulator == id { model.inspectedModulator = nil }
        if model.hoveredModulator == id { model.hoveredModulator = nil }
    }
}

extension View {
    /// Dropping a Dock diamond here drives this control (replacing what drove it). Controls that can't be
    /// modulated, and any other dropped text, are left to the views around them.
    func modulatorDrop(onto parameter: ParameterDefinition, of node: NodeID, project: Binding<ProjectFile>, model: CanvasModel) -> some View {
        modifier(ModulatorDropTarget(parameter: parameter, node: node, project: project, model: model))
    }
}

private struct ModulatorDropTarget: ViewModifier {
    let parameter: ParameterDefinition
    let node: NodeID
    @Binding var project: ProjectFile
    let model: CanvasModel
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if parameter.isModulatable {
            // A drag this control can't take without closing a loop gets no outline (2e-2).
            let refused = model.draggedOutput.map { project.wouldLoop(assigning: $0, to: node) } ?? false
            content
                .overlay {
                    if isTargeted && !refused {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(SignalType.control.color, lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }
                .dropDestination(for: String.self) { texts, _ in
                    guard let output = texts.lazy.compactMap(ModulatorDrop.output(in:)).first,
                          !project.wouldLoop(assigning: output, to: node) else { return false }
                    var accepted = false
                    $project.edit { project in
                        accepted = (try? project.replaceModulation(of: node, parameter: parameter.id, with: output)) != nil
                    }
                    return accepted
                } isTargeted: { isTargeted = $0 }
        } else {
            content
        }
    }
}
