import BakeGraph
import CoreGraphics
import Testing
@testable import BakeCanvas

/// V2: a ticked control's `mod.<param>` pin is hidden while a modulator drives it.
@MainActor
struct HiddenPinTests {
    /// Filters with Cutoff and Resonance ticked (spawned pins sort by name: `mod.cutoff` above `mod.q`),
    /// and an unassigned LFO modulator.
    private struct Rig {
        var project: ProjectFile
        let filters: NodeID
        let modulator: NodeID
        var node: Node { get throws { try #require(project.node(filters)) } }
    }

    private func rig() throws -> Rig {
        var project = ProjectFile()
        let lfo = Node(kind: .lfo, parameters: NodeCatalog.defaultParameters(for: .lfo))
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out 1")])
        let definition = CustomNodeDefinition(
            name: "Wobble", kind: .modulation, nodes: [lfo, outputs],
            edges: [Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1"))]
        )
        project.customNodes.append(definition)
        let added = project.addModulator(definition: definition.id)
        let modulator = try #require(added)
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        project.setModulated("q", of: filters, true)
        project.setModulated("cutoff", of: filters, true)
        return Rig(project: project, filters: filters, modulator: modulator)
    }

    private func ids(_ node: Node, _ project: ProjectFile) -> [PinID] {
        NodeLayout.ports(of: node, in: project).map(\.pin.id)
    }

    @Test func tickedPinsWithNothingConnectedShow() throws {
        let r = try rig()
        #expect(ids(try r.node, r.project).contains("mod.q"))
        #expect(NodeLayout.hiddenPins(of: try r.node, in: r.project).isEmpty)
    }

    @Test func pinsWiredOnTheCanvasShow() throws {
        var r = try rig()
        let lfo = r.project.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        try r.project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: r.filters, pin: "mod.q"))
        #expect(ids(try r.node, r.project).contains("mod.q"))
        #expect(NodeLayout.hiddenPins(of: try r.node, in: r.project).isEmpty)
    }

    @Test func pinsAModulatorDrivesHideAndThePinsBelowMoveUp() throws {
        var r = try rig()
        let before = try #require(NodeLayout.anchor(of: "mod.cutoff", on: try r.node, in: r.project))
        try r.project.assign(PinRef(node: r.modulator, pin: "out1"), to: r.filters, parameter: "cutoff")
        let node = try r.node
        #expect(NodeLayout.hiddenPins(of: node, in: r.project) == ["mod.cutoff"])
        #expect(!ids(node, r.project).contains("mod.cutoff"))
        #expect(NodeLayout.anchor(of: "mod.cutoff", on: node, in: r.project) == nil)
        #expect(NodeLayout.anchor(of: "mod.q", on: node, in: r.project) == before, "Resonance's pin moves up into Cutoff's row")
        #expect(NodeLayout.portRows(of: node, in: r.project) == 2)
    }

    @Test func unlinkingShowsThePinAgain() throws {
        var r = try rig()
        try r.project.assign(PinRef(node: r.modulator, pin: "out1"), to: r.filters, parameter: "q")
        r.project.unlink(target: r.filters, parameter: "q")
        #expect(ids(try r.node, r.project).contains("mod.q"))
    }

    /// Guard: a hidden pin is never offered as a wire's drop target. (It's also occupied, so this
    /// passes before Task 1 too; the change keeps every pin list reading `NodeLayout.ports`.)
    @Test func aHiddenPinIsNotADropTarget() throws {
        var r = try rig()
        try r.project.assign(PinRef(node: r.modulator, pin: "out1"), to: r.filters, parameter: "q")
        let lfo = r.project.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        let model = CanvasModel()
        model.dragWire(from: PinRef(node: lfo, pin: "out"), toView: CGPoint(x: -1000, y: -1000), in: r.project)
        let candidates = try #require(model.pendingWire?.candidates)
        #expect(!candidates.contains(PinRef(node: r.filters, pin: "mod.q")))
        #expect(candidates.contains(PinRef(node: r.filters, pin: "mod.cutoff")))
    }
}
