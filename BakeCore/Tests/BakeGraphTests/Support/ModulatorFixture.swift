import Foundation
@testable import BakeGraph

enum ModulatorFixture {
    /// A modulator definition: one LFO into the Outputs card's `out1`.
    @discardableResult
    static func lfo(in project: inout ProjectFile, parameters: [ParameterID: ParameterValue] = [:]) -> UUID {
        let lfo = Node(kind: .lfo, parameters: NodeCatalog.defaultParameters(for: .lfo).merging(parameters) { $1 })
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out 1")])
        let definition = CustomNodeDefinition(
            name: "Wobble", kind: .modulation, nodes: [lfo, outputs],
            edges: [Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1"))]
        )
        project.customNodes.append(definition)
        return definition.id
    }

    /// A modulator definition with a tap: Inputs `in1` → Envelope Follower → Outputs `out1`.
    @discardableResult
    static func follower(in project: inout ProjectFile) -> UUID {
        let inputs = Node(kind: .customInput, ports: [CustomPort(id: "in1", name: "Tap")])
        let follower = Node(kind: .envelopeFollower, parameters: NodeCatalog.defaultParameters(for: .envelopeFollower))
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out 1")])
        let definition = CustomNodeDefinition(
            name: "Follow", kind: .modulation, nodes: [inputs, follower, outputs],
            edges: [
                Edge(from: PinRef(node: inputs.id, pin: "in1"), to: PinRef(node: follower.id, pin: "in")),
                Edge(from: PinRef(node: follower.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1")),
            ]
        )
        project.customNodes.append(definition)
        return definition.id
    }
}
