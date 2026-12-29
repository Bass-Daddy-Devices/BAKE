import BakeGraph

/// Tap Audio From (V2, 2e-2): which canvas audio a modulator's inputs can listen to.
public enum ModulatorTaps {
    /// One canvas output a modulator input can tap.
    public struct Choice: Equatable, Sendable {
        public let source: PinRef
        /// "Filters", or "Frequency Splitter › Low" when the card has more than one audio output.
        public let name: String
        /// Tapping it would close a loop: it's shown, but can't be chosen.
        public let wouldLoop: Bool
    }

    /// A modulator's inputs: its definition's Inputs card ports.
    public static func inputs(of modulator: NodeID, in project: ProjectFile) -> [CustomPort] {
        project.modulator(modulator).flatMap { project.definition(of: $0) }?.inputPorts ?? []
    }

    /// Every audio output of every canvas card, in canvas order.
    public static func choices(for port: PinRef, in project: ProjectFile) -> [Choice] {
        project.nodes.flatMap { node -> [Choice] in
            let outputs = NodeCatalog.pins(of: node, in: project).filter { $0.direction == .output && $0.signal == .audio }
            let card = project.definition(of: node)?.name ?? node.kind.title
            return outputs.map { pin in
                let source = PinRef(node: node.id, pin: pin.id)
                let name = outputs.count > 1 ? "\(card) › \(NodeCatalog.label(of: pin.id, on: node, in: project))" : card
                return Choice(source: source, name: name, wouldLoop: project.wouldLoop(tapping: source, into: port))
            }
        }
    }

    /// The canvas output feeding a modulator input, if it has a tap.
    public static func source(of port: PinRef, in project: ProjectFile) -> PinRef? {
        project.modulationEdge(into: port)?.from
    }

    /// What + Mod taps for a new follower on `target`: whatever feeds the card's first audio input. It is
    /// upstream of the target, so it never loops. Nil when nothing is wired there.
    public static func defaultTap(for target: NodeID, in project: ProjectFile) -> PinRef? {
        guard let node = project.node(target),
              let input = NodeCatalog.pins(of: node, in: project).first(where: { $0.direction == .input && $0.signal == .audio })
        else { return nil }
        return project.edge(into: PinRef(node: target, pin: input.id))?.from
    }
}
