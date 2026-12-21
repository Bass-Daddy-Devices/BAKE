import BakeGraph
import Foundation

/// Dragging a modulator from the Dock (V2): what the drag carries, and what a drop on a card offers.
public enum ModulatorDrop {
    private static let prefix = "bake-modulator:"

    /// Plain text, so the drag needs no custom type declared by the app.
    public static func payload(for modulator: NodeID) -> String {
        prefix + modulator.rawValue.uuidString
    }

    /// The modulator a dropped string names; nil for any other text.
    public static func modulator(in text: String) -> NodeID? {
        guard text.hasPrefix(prefix), let uuid = UUID(uuidString: String(text.dropFirst(prefix.count))) else { return nil }
        return NodeID(uuid)
    }

    /// One control a drop on a card can drive, and what drives it now.
    public struct Choice: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let source: InspectorSections.ModulationSource
    }

    /// The card's modulatable controls: free ones first, then driven ones, each in catalog order.
    public static func choices(on node: Node, in project: ProjectFile) -> [Choice] {
        let all = InspectorSections(node: node, in: project).modulation.map { Choice(parameter: $0.parameter, source: $0.source) }
        return all.filter { $0.source == .none } + all.filter { $0.source != .none }
    }

    /// The cards a modulator drives: outlined while the pointer is over its diamond.
    public static func targets(of modulator: NodeID?, in project: ProjectFile) -> Set<NodeID> {
        guard let modulator else { return [] }
        return Set(project.modulatorTargets(of: modulator).map(\.target))
    }
}
