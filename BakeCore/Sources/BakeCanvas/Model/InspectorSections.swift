import BakeGraph

/// What the Inspector shows for one node: its controls, split into Parameters and Settings, each with its pin.
public struct InspectorSections: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let isPinned: Bool
    }

    /// Where a control's modulation comes from.
    public enum ModulationSource: Equatable, Sendable {
        /// Not modulated, or ticked with nothing connected.
        case none
        /// A modulator (V2), named as the Inspector shows it.
        case modulator(NodeID, name: String)
        /// A V1 wire on the canvas.
        case canvasWire
    }

    /// A control that can be modulated, whether it's ticked (which adds its `mod.<param>` pin), and what drives it.
    public struct ModulationRow: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let isModulated: Bool
        public let source: ModulationSource
    }

    public let title: String
    public let parameters: [Row]
    public let modulation: [ModulationRow]
    public let settings: [Row]

    /// "LFO 1", or "LFO 1 › Out 2" when the modulator has more than one output.
    static func sourceName(of output: PinRef, in project: ProjectFile) -> String {
        let name = project.modulator(output.node).flatMap { project.definition(of: $0) }?.name ?? "Modulator"
        let ports = ModulatorDrop.outputs(of: output.node, in: project)
        guard ports.count > 1, let port = ports.first(where: { $0.id == output.pin }) else { return name }
        return "\(name) › \(port.name)"
    }

    /// Controls a setting has switched off are left out, as on the card.
    public init(node: Node, in project: ProjectFile) {
        title = project.definition(of: node)?.name ?? node.kind.title
        let visible = NodeCatalog.visibleParameters(of: node, in: project)
        let pinned = Set(node.pinnedParameters)
        let rows = visible.map { Row(parameter: $0, isPinned: pinned.contains($0.id)) }
        parameters = rows.filter { $0.parameter.role == .macro }
        settings = rows.filter { $0.parameter.role == .setting }
        modulation = visible.filter(\.isModulatable).map { parameter in
            let pin = PinRef(node: node.id, pin: NodeCatalog.modulationPinID(for: parameter.id))
            let source: ModulationSource = if let driver = project.modulator(driving: node.id, parameter: parameter.id) {
                .modulator(driver.node, name: Self.sourceName(of: driver, in: project))
            } else if project.edge(into: pin) != nil {
                .canvasWire
            } else {
                .none
            }
            return ModulationRow(parameter: parameter, isModulated: node.modulated.contains(parameter.id), source: source)
        }
    }

    /// The card face's controls: the pinned ones, in pin order, skipping any the node doesn't have or a setting hides.
    public static func cardControls(of node: Node, in project: ProjectFile) -> [ParameterDefinition] {
        let visible = Dictionary(NodeCatalog.visibleParameters(of: node, in: project).map { ($0.id, $0) }) { first, _ in first }
        return node.pinnedParameters.compactMap { visible[$0] }
    }
}
