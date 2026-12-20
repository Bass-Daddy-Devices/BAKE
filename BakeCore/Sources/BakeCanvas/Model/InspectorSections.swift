import BakeGraph

/// What the Inspector shows for one node: its controls, split into Parameters and Settings, each with its pin.
public struct InspectorSections: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let isPinned: Bool
    }

    /// A control that can be modulated, and whether it's ticked (which adds its `mod.<param>` pin).
    public struct ModulationRow: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let isModulated: Bool
    }

    public let title: String
    public let parameters: [Row]
    public let modulation: [ModulationRow]
    public let settings: [Row]

    /// Controls a setting has switched off are left out, as on the card.
    public init(node: Node, in project: ProjectFile) {
        title = project.definition(of: node)?.name ?? node.kind.title
        let visible = NodeCatalog.visibleParameters(of: node, in: project)
        let pinned = Set(node.pinnedParameters)
        let rows = visible.map { Row(parameter: $0, isPinned: pinned.contains($0.id)) }
        parameters = rows.filter { $0.parameter.role == .macro }
        settings = rows.filter { $0.parameter.role == .setting }
        modulation = visible.filter(\.isModulatable).map { ModulationRow(parameter: $0, isModulated: node.modulated.contains($0.id)) }
    }

    /// The card face's controls: the pinned ones, in pin order, skipping any the node doesn't have or a setting hides.
    public static func cardControls(of node: Node, in project: ProjectFile) -> [ParameterDefinition] {
        let visible = Dictionary(NodeCatalog.visibleParameters(of: node, in: project).map { ($0.id, $0) }) { first, _ in first }
        return node.pinnedParameters.compactMap { visible[$0] }
    }
}
