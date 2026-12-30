import BakeGraph
import Foundation

/// Dragging a modulator from the Dock (V2): what the drag carries, and what a drop on a card offers.
public enum ModulatorDrop {
    private static let prefix = "bake-modulator:"

    /// Plain text, so the drag needs no custom type declared by the app. `#<pin>` names the output;
    /// without it a drop uses `out1` (every 2d diamond).
    public static func payload(for modulator: NodeID, output: PinID? = nil) -> String {
        prefix + modulator.rawValue.uuidString + (output.map { "#" + $0 } ?? "")
    }

    /// The modulator a dropped string names; nil for any other text.
    public static func modulator(in text: String) -> NodeID? {
        output(in: text)?.node
    }

    /// The modulator output a dropped string names; nil for any other text.
    public static func output(in text: String) -> PinRef? {
        guard text.hasPrefix(prefix) else { return nil }
        let parts = text.dropFirst(prefix.count).split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, let uuid = UUID(uuidString: String(first)) else { return nil }
        let pin = parts.count == 2 && !parts[1].isEmpty ? String(parts[1]) : "out1"
        return PinRef(node: NodeID(uuid), pin: pin)
    }

    /// A modulator's outputs, in order: its definition's Outputs card ports.
    public static func outputs(of modulator: NodeID, in project: ProjectFile) -> [CustomPort] {
        project.modulator(modulator).flatMap { project.definition(of: $0) }?.outputPorts ?? []
    }

    /// One control a drop on a card can drive, and what drives it now.
    public struct Choice: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let source: InspectorSections.ModulationSource
    }

    /// The card's modulatable controls: free ones first, then driven ones, each in catalog order. With the
    /// dragged `output`, a card it can't drive without closing a loop offers nothing (2e-2).
    public static func choices(on node: Node, in project: ProjectFile, for output: PinRef? = nil) -> [Choice] {
        if let output, project.wouldLoop(assigning: output, to: node.id) { return [] }
        let all = InspectorSections(node: node, in: project).modulation.map { Choice(parameter: $0.parameter, source: $0.source) }
        return all.filter { $0.source == .none } + all.filter { $0.source != .none }
    }

    /// The cards a modulator drives: outlined while the pointer is over its diamond.
    public static func targets(of modulator: NodeID?, in project: ProjectFile) -> Set<NodeID> {
        guard let modulator else { return [] }
        return Set(project.modulatorTargets(of: modulator).map(\.target))
    }
}
