import Foundation
import Testing
@testable import BakeGraph

struct ModulatorCompileTests {
    /// Audio → Filters → Bake, with a Wobble (LFO) modulator on Cutoff.
    private struct Rig {
        var project: ProjectFile
        let modulator: NodeID
        let filters: NodeID
    }

    private func rig() throws -> Rig {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let bake = graph.add(.print)
        graph.connect(audio, to: filters)
        graph.connect(filters, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.lfo(in: &project))
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        return Rig(project: project, modulator: modulator, filters: filters)
    }

    @Test func aModulatorFlattensIntoAControlNodeOnTheTarget() throws {
        let rig = try rig()
        let flat = CustomNodeFlattener.flatten(rig.project)
        #expect(flat.errors.isEmpty)
        let lfo = try #require(flat.project.nodes.first { $0.kind == .lfo })
        #expect(flat.origin[lfo.id] == rig.modulator)
        let target = PinRef(node: rig.filters, pin: NodeCatalog.modulationPinID(for: "cutoff"))
        #expect(flat.project.edges.contains(Edge(from: PinRef(node: lfo.id, pin: "out"), to: target)))
        #expect(flat.project.modulators.isEmpty && flat.project.modulationEdges.isEmpty)
        _ = try GraphCompiler.compile(rig.project, assets: oneSecondStereo)
    }

    @Test func ungroupingNeverSeesModulators() throws {
        var rig = try rig()
        let grouped = rig.project.groupNodes([rig.filters], name: "Tone")
        let custom = try #require(grouped)
        rig.project.ungroup(custom)
        #expect(rig.project.modulators.count == 1)
        #expect(!rig.project.nodes.contains { $0.kind == .lfo })
    }

    @Test func anAudioDefinitionIsNotAModulator() throws {
        var rig = try rig()
        rig.project.customNodes[0].kind = .audio
        #expect(CustomNodeFlattener.flatten(rig.project).errors == [.notAModulator(rig.modulator)])
    }

    @Test func aModulationDefinitionCantSitOnTheCanvas() throws {
        var rig = try rig()
        let added = rig.project.addCustomNode(rig.project.customNodes[0].id, at: CanvasPoint(x: 0, y: 0))
        let id = try #require(added)
        #expect(CustomNodeFlattener.flatten(rig.project).errors == [.notAModulator(id)])
    }

    @Test func aModulatorCantOutputAudio() throws {
        var rig = try rig()
        let filters = Node(kind: .filters)
        let card = try #require(rig.project.customNodes[0].outputCard)
        rig.project.customNodes[0].nodes.append(filters)
        rig.project.customNodes[0].edges = [Edge(from: PinRef(node: filters.id, pin: "out"), to: PinRef(node: card.id, pin: "out1"))]
        #expect(CustomNodeFlattener.flatten(rig.project).errors == [.audioFromModulator(rig.modulator)])
    }

    @Test func aTapOnItsOwnTargetIsACycle() throws {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let bake = graph.add(.print)
        graph.connect(audio, to: filters)
        graph.connect(filters, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.follower(in: &project))
        let modulator = try #require(added)
        try project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: filters, pin: "out"))
        let output = PinRef(node: modulator, pin: "out1")
        // Editing refuses the loop (2e-2)…
        #expect(throws: ConnectionRejection.cycle) { try project.assign(output, to: filters, parameter: "cutoff") }
        // …but a document saved before that can still hold one, and the compiler still catches it.
        project.setModulated("cutoff", of: filters, true)
        project.modulationEdges.append(Edge(from: output, to: PinRef(node: filters, pin: NodeCatalog.modulationPinID(for: "cutoff"))))
        let failure = #expect(throws: CompileFailure.self) { try GraphCompiler.compile(project, assets: oneSecondStereo) }
        #expect(failure?.errors.contains { if case .cycle = $0 { true } else { false } } == true)
    }
}
