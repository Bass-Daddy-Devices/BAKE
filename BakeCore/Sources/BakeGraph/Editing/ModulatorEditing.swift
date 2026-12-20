import Foundation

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
        }
        modulationEdges.removeAll { $0.to == port }
        if let source { modulationEdges.append(Edge(from: source, to: port)) }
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
}
