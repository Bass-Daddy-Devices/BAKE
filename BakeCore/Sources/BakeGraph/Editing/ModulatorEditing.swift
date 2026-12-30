import Foundation

/// One control a modulator drives.
public struct ModulatorTarget: Hashable, Sendable {
    public let target: NodeID
    public let parameter: ParameterID
    public let output: PinID

    public init(target: NodeID, parameter: ParameterID, output: PinID) {
        self.target = target
        self.parameter = parameter
        self.output = output
    }
}

/// Edits for modulators (V2): custom nodes off the canvas whose edges aren't drawn. A parameter's
/// `mod.<param>` pin has one source at most, whether a canvas wire or a modulator.
extension ProjectFile {
    public func modulator(_ id: NodeID) -> Node? {
        modulators.first { $0.id == id }
    }

    public func modulationEdge(into input: PinRef) -> Edge? {
        modulationEdges.first { $0.to == input }
    }

    /// Adds a modulator using `definition`; nil unless it's a `.modulation` definition.
    @discardableResult
    public mutating func addModulator(definition: UUID) -> NodeID? {
        guard customNodes.first(where: { $0.id == definition })?.kind == .modulation else { return nil }
        let modulator = Node(kind: .custom, customDefinition: definition)
        modulators.append(modulator)
        return modulator.id
    }

    /// Removes a modulator and its edges. Its targets stay ticked, as when a canvas LFO is deleted.
    public mutating func removeModulator(_ id: NodeID) {
        modulators.removeAll { $0.id == id }
        modulationEdges.removeAll { $0.from.node == id || $0.to.node == id }
    }

    /// Drives `parameter` of the canvas node `target` from a modulator's output, ticking it.
    public mutating func assign(_ output: PinRef, to target: NodeID, parameter: ParameterID) throws(ConnectionRejection) {
        guard let modulator = modulator(output.node),
              NodeCatalog.pins(of: modulator, in: self).contains(where: { $0.id == output.pin && $0.direction == .output }),
              let index = index(of: target),
              NodeCatalog.parameter(parameter, of: nodes[index], in: self)?.isModulatable == true
        else { throw .unknownPin }
        let input = PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter))
        if edge(into: input) != nil || modulationEdge(into: input) != nil { throw .inputOccupied }
        if wouldLoop(assigning: output, to: target) { throw .cycle }
        nodes[index].setModulated(parameter, true)
        modulationEdges.append(Edge(from: output, to: input))
    }

    /// Stops a modulator driving `parameter`; the tick and trim stay for the next assignment.
    public mutating func unlink(target: NodeID, parameter: ParameterID) {
        let input = PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter))
        modulationEdges.removeAll { $0.to == input }
    }

    /// Feeds a modulator's input from a canvas node's audio output (Tap Audio From), or clears it.
    public mutating func setTap(_ port: PinRef, from source: PinRef?) throws(ConnectionRejection) {
        guard let modulator = modulator(port.node),
              NodeCatalog.pins(of: modulator, in: self).contains(where: { $0.id == port.pin && $0.direction == .input })
        else { throw .unknownPin }
        if let source {
            guard let pin = pin(source), pin.direction == .output else { throw .unknownPin }
            guard pin.signal == .audio else { throw .typeMismatch }
            if wouldLoop(tapping: source, into: port) { throw .cycle }
        }
        modulationEdges.removeAll { $0.to == port }
        if let source { modulationEdges.append(Edge(from: source, to: port)) }
    }

    /// Canvas wires and modulation edges as one graph, without the Feedback back-edges (as the scheduler
    /// orders it): a modulator is a node, its taps feed it and its assignments leave it.
    private func modulationOrdering() -> [Edge] {
        var combined = self
        combined.edges += modulationEdges
        return combined.orderingEdges()
    }

    /// Whether feeding `port` from `source` would close a loop: `source` is downstream of something the
    /// modulator drives. The port's current tap can't count: it leads into the modulator, not away from it.
    public func wouldLoop(tapping source: PinRef, into port: PinRef) -> Bool {
        ProjectFile.reach(from: [port.node], along: modulationOrdering(), forward: true).contains(source.node)
    }

    /// Whether driving a control of `target` from `output` would close a loop: one of the modulator's tap
    /// sources is `target` or downstream of it.
    public func wouldLoop(assigning output: PinRef, to target: NodeID) -> Bool {
        ProjectFile.reach(from: [target], along: modulationOrdering(), forward: true).contains(output.node)
    }

    /// Drops modulation edges whose canvas end is no longer on the canvas (after grouping or ungrouping).
    public mutating func pruneModulationEdges() {
        let canvas = Set(nodes.map(\.id))
        let mods = Set(modulators.map(\.id))
        modulationEdges.removeAll { edge in
            let assignment = mods.contains(edge.from.node) && canvas.contains(edge.to.node)
            let tap = canvas.contains(edge.from.node) && mods.contains(edge.to.node)
            return !assignment && !tap
        }
    }

    /// What New Modulator offers: every modulation kind (2e-2). The sources, then the processors that shape
    /// another signal wired to them in the Studio, then the followers, which listen to a tap.
    public static var quickModulatorKinds: [NodeKind] {
        [.lfo, .random, .macro, .clock, .envelope, .sampleAndHold, .math, .logic, .quantizer,
         .envelopeFollower, .pitchFollower, .transientDetector, .featureFollower]
    }

    /// Kinds that follow audio: their quick modulator has an input, "Tap", fed by Tap Audio From.
    public static func needsTap(_ kind: NodeKind) -> Bool {
        [.envelopeFollower, .pitchFollower, .transientDetector, .featureFollower].contains(kind)
    }

    /// Kinds that do little until something is wired into them, so New Modulator opens their Studio.
    public static func needsInput(_ kind: NodeKind) -> Bool {
        [.sampleAndHold, .math, .logic, .quantizer].contains(kind)
    }

    /// A modulator holding one `kind` with its controls on the modulator, named "<Title> <n>".
    /// A follower also gets an Inputs card with one port, "Tap", and an output for each of its control
    /// outputs, named as its pins are (Out, Confidence). Nil for kinds that aren't in `quickModulatorKinds`.
    @discardableResult
    public mutating func addQuickModulator(_ kind: NodeKind) -> NodeID? {
        let controlOutputs = Self.defaultPins(of: kind).filter { $0.direction == .output && $0.signal == .control }
        guard Self.quickModulatorKinds.contains(kind), let first = controlOutputs.first else { return nil }
        // A Macro can't be promoted: it is already the definition's `macro.1` control.
        let promotable = Self.canPromote(kind)
            ? NodeCatalog.definition(for: kind).parameters.filter { $0.role != .hidden }.map(\.id) : []
        let source = Node(kind: kind, parameters: NodeCatalog.defaultParameters(for: kind),
                          promoted: promotable.isEmpty ? nil : promotable)
        // Every other kind keeps the one output it had in 2e-1.
        let exposed = Self.needsTap(kind) ? controlOutputs : [first]
        let ports = exposed.enumerated().map { index, pin in
            CustomPort(id: "out\(index + 1)", name: Self.needsTap(kind) ? NodeCatalog.label(of: pin.id, on: source) : "Out")
        }
        let outputs = Node(kind: .customOutput, ports: ports)
        var nodes = [source, outputs]
        var edges = zip(exposed, ports).map { pin, port in
            Edge(from: PinRef(node: source.id, pin: pin.id), to: PinRef(node: outputs.id, pin: port.id))
        }
        if Self.needsTap(kind) {
            let inputs = Node(kind: .customInput, ports: [CustomPort(id: "in1", name: "Tap")])
            nodes.insert(inputs, at: 0)
            edges.insert(Edge(from: PinRef(node: inputs.id, pin: "in1"), to: PinRef(node: source.id, pin: "in")), at: 0)
        }
        let title = kind.title
        let taken = customNodes.filter { $0.kind == .modulation && $0.name.hasPrefix(title + " ") }.count
        let definition = CustomNodeDefinition(
            name: "\(title) \(taken + 1)", kind: .modulation, nodes: nodes, edges: edges
        )
        customNodes.append(definition)
        return addModulator(definition: definition.id)
    }

    /// A default node's pins, repeated ones included (a Macro's `out1`).
    private static func defaultPins(of kind: NodeKind) -> [PinDefinition] {
        NodeCatalog.pins(of: Node(kind: kind, parameters: NodeCatalog.defaultParameters(for: kind)))
    }

    /// Renames a modulator (its own definition). Blank names are ignored.
    public mutating func renameModulator(_ id: NodeID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let definition = modulator(id)?.customDefinition,
              let index = customNodes.firstIndex(where: { $0.id == definition }) else { return }
        customNodes[index].name = trimmed
    }

    /// The controls a modulator drives, in assignment order. Taps aren't included.
    public func modulatorTargets(of id: NodeID) -> [ModulatorTarget] {
        modulationEdges.compactMap { edge in
            guard edge.from.node == id, let parameter = NodeCatalog.parameter(forModulationPin: edge.to.pin) else { return nil }
            return ModulatorTarget(target: edge.to.node, parameter: parameter, output: edge.from.pin)
        }
    }

    /// The modulator output driving a canvas node's control, if one does.
    public func modulator(driving target: NodeID, parameter: ParameterID) -> PinRef? {
        modulationEdge(into: PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter)))?.from
    }

    /// Drives `parameter` of `target` from `output`, replacing whatever drives it now (a modulator or a
    /// canvas wire). Throws as `assign` does, leaving the project unchanged.
    public mutating func replaceModulation(of target: NodeID, parameter: ParameterID, with output: PinRef) throws(ConnectionRejection) {
        let input = PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter))
        if modulationEdge(into: input)?.from == output { return }
        var changed = self
        changed.modulationEdges.removeAll { $0.to == input }
        changed.edges.removeAll { $0.to == input }
        try changed.assign(output, to: target, parameter: parameter)
        self = changed
    }
}
