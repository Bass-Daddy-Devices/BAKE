import Foundation
import Testing
@testable import BakeGraph

struct ModulatorEditingTests {
    private let cutoff = NodeCatalog.modulationPinID(for: "cutoff")

    /// A Filters node and a Wobble (LFO) modulator, not yet assigned.
    private struct Rig {
        var project: ProjectFile
        let modulator: NodeID
        let filters: NodeID
        var output: PinRef { PinRef(node: modulator, pin: "out1") }
    }

    private func rig() throws -> Rig {
        var project = ProjectFile()
        let definition = ModulatorFixture.lfo(in: &project)
        let added = project.addModulator(definition: definition)
        let modulator = try #require(added)
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        return Rig(project: project, modulator: modulator, filters: filters)
    }

    @Test func onlyModulationDefinitionsMakeModulators() {
        var project = ProjectFile()
        project.customNodes = [CustomNodeDefinition(name: "Tone")]
        #expect(project.addModulator(definition: project.customNodes[0].id) == nil)
        #expect(project.modulators.isEmpty)
    }

    @Test func assigningTicksTheParameterAndAddsAHiddenEdge() throws {
        var rig = try rig()
        try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        #expect(rig.project.node(rig.filters)?.modulated == ["cutoff"])
        #expect(rig.project.modulationEdges == [Edge(from: rig.output, to: PinRef(node: rig.filters, pin: cutoff))])
        #expect(rig.project.edges.isEmpty)
    }

    @Test func aPinTakesOneSource() throws {
        var rig = try rig()
        let lfo = rig.project.addNode(.lfo, at: CanvasPoint(x: 0, y: 0))
        rig.project.setModulated("cutoff", of: rig.filters, true)
        try rig.project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: rig.filters, pin: cutoff))
        #expect(throws: ConnectionRejection.inputOccupied) {
            try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        }
        rig.project.removeEdge(rig.project.edges[0])
        try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        #expect(rig.project.checkConnection(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: rig.filters, pin: cutoff)) == .inputOccupied)
    }

    @Test func unknownOutputsAndUnmodulatableParametersAreRejected() throws {
        var rig = try rig()
        #expect(throws: ConnectionRejection.unknownPin) {
            try rig.project.assign(PinRef(node: rig.modulator, pin: "out9"), to: rig.filters, parameter: "cutoff")
        }
        #expect(throws: ConnectionRejection.unknownPin) {
            try rig.project.assign(rig.output, to: rig.filters, parameter: "nope")
        }
        #expect(rig.project.modulationEdges.isEmpty)
    }

    @Test func unlinkKeepsTheTickAndTrim() throws {
        var rig = try rig()
        try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        rig.project.setTrim(0.5, for: "cutoff", of: rig.filters)
        rig.project.unlink(target: rig.filters, parameter: "cutoff")
        #expect(rig.project.modulationEdges.isEmpty)
        #expect(rig.project.node(rig.filters)?.modulated == ["cutoff"])
        #expect(rig.project.node(rig.filters)?.modulationTrims["cutoff"] == 0.5)
    }

    @Test func removingEitherEndDropsTheEdge() throws {
        var rig = try rig()
        try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        var removedTarget = rig.project
        removedTarget.removeNodes([rig.filters])
        #expect(removedTarget.modulationEdges.isEmpty)
        var removedModulator = rig.project
        removedModulator.removeModulator(rig.modulator)
        #expect(removedModulator.modulators.isEmpty && removedModulator.modulationEdges.isEmpty)
        var unticked = rig.project
        unticked.setModulated("cutoff", of: rig.filters, false)
        #expect(unticked.modulationEdges.isEmpty)
    }

    @Test func tapsTakeAudioOutputsOnly() throws {
        var project = ProjectFile()
        let definition = ModulatorFixture.follower(in: &project)
        let added = project.addModulator(definition: definition)
        let modulator = try #require(added)
        let audio = project.addNode(.audio, at: CanvasPoint(x: 0, y: 0))
        let lfo = project.addNode(.lfo, at: CanvasPoint(x: 0, y: 0))
        let port = PinRef(node: modulator, pin: "in1")
        #expect(throws: ConnectionRejection.typeMismatch) { try project.setTap(port, from: PinRef(node: lfo, pin: "out")) }
        #expect(throws: ConnectionRejection.unknownPin) { try project.setTap(PinRef(node: modulator, pin: "in9"), from: nil) }
        try project.setTap(port, from: PinRef(node: audio, pin: "out"))
        #expect(project.modulationEdges == [Edge(from: PinRef(node: audio, pin: "out"), to: port)])
        try project.setTap(port, from: nil)
        #expect(project.modulationEdges.isEmpty)
    }

    @Test func groupingATargetDropsItsAssignment() throws {
        var rig = try rig()
        try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        _ = rig.project.groupNodes([rig.filters], name: "Tone")
        #expect(rig.project.modulationEdges.isEmpty)
        #expect(rig.project.modulators.count == 1)
    }

    /// A Wobble with a second output (`out2`, also from the LFO) driving two Filters' Cutoffs, one per output.
    private func twoOutputRig() throws -> (project: ProjectFile, definition: UUID, modulator: NodeID, first: NodeID, second: NodeID) {
        var project = ProjectFile()
        let definition = ModulatorFixture.lfo(in: &project)
        let index = try #require(project.customNodes.firstIndex { $0.id == definition })
        let lfo = try #require(project.customNodes[index].nodes.first { $0.kind == .lfo })
        let card = try #require(project.customNodes[index].outputCard)
        let cardIndex = try #require(project.customNodes[index].nodes.firstIndex { $0.id == card.id })
        project.customNodes[index].nodes[cardIndex].ports?.append(CustomPort(id: "out2", name: "Out 2"))
        project.customNodes[index].edges.append(Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: card.id, pin: "out2")))
        let added = project.addModulator(definition: definition)
        let modulator = try #require(added)
        let first = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        let second = project.addNode(.filters, at: CanvasPoint(x: 300, y: 0))
        try project.assign(PinRef(node: modulator, pin: "out1"), to: first, parameter: "cutoff")
        try project.assign(PinRef(node: modulator, pin: "out2"), to: second, parameter: "cutoff")
        return (project, definition, modulator, first, second)
    }

    @Test func removingAnOutputInsideDropsItsAssignmentsAndUnticks() throws {
        var (project, definition, modulator, first, second) = try twoOutputRig()
        var inner = try #require(project.inside(definition))
        let card = try #require(inner.nodes.first { $0.kind == .customOutput })
        inner.removePort("out2", of: card.id)
        project.storeInside(inner, into: definition)
        #expect(project.modulationEdges == [Edge(from: PinRef(node: modulator, pin: "out1"), to: PinRef(node: first, pin: cutoff))])
        #expect(project.node(first)?.modulated == ["cutoff"])
        #expect(project.node(second)?.modulated == [], "an empty Cutoff pin was left on the card")
    }

    @Test func editingInsideKeepsAssignmentsFromOutputsThatRemain() throws {
        var (project, definition, _, _, _) = try twoOutputRig()
        let before = project.modulationEdges
        let inner = try #require(project.inside(definition))
        project.storeInside(inner, into: definition)
        #expect(project.modulationEdges == before)
    }
}
