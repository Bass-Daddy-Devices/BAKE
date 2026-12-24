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

    // MARK: Loops (2e-2)

    /// Audio → Filters → Delay → Bake, and a Follow (tap) modulator.
    private func tapRig() throws -> (project: ProjectFile, modulator: NodeID, audio: NodeID, filters: NodeID, delay: NodeID) {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let delay = graph.add(.delay, NodeCatalog.defaultParameters(for: .delay))
        let bake = graph.add(.print)
        graph.connect(audio, to: filters)
        graph.connect(filters, to: delay)
        graph.connect(delay, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.follower(in: &project))
        return (project, try #require(added), audio, filters, delay)
    }

    @Test func tappingDownstreamOfATargetWouldLoop() throws {
        var rig = try tapRig()
        let port = PinRef(node: rig.modulator, pin: "in1")
        try rig.project.assign(PinRef(node: rig.modulator, pin: "out1"), to: rig.filters, parameter: "cutoff")
        #expect(rig.project.wouldLoop(tapping: PinRef(node: rig.delay, pin: "out"), into: port))
        #expect(rig.project.wouldLoop(tapping: PinRef(node: rig.filters, pin: "out"), into: port))
        #expect(!rig.project.wouldLoop(tapping: PinRef(node: rig.audio, pin: "out"), into: port))
    }

    @Test func assigningUpstreamOfATapWouldLoop() throws {
        var rig = try tapRig()
        try rig.project.setTap(PinRef(node: rig.modulator, pin: "in1"), from: PinRef(node: rig.filters, pin: "out"))
        let output = PinRef(node: rig.modulator, pin: "out1")
        #expect(rig.project.wouldLoop(assigning: output, to: rig.filters), "the tapped card itself")
        #expect(rig.project.wouldLoop(assigning: output, to: rig.audio), "upstream of the tap")
        #expect(!rig.project.wouldLoop(assigning: output, to: rig.delay), "downstream of the tap")
    }

    @Test func unrelatedChainsDontLoop() throws {
        var rig = try tapRig()
        let otherAudio = rig.project.addNode(.audio, at: CanvasPoint(x: 0, y: 400))
        let otherFilters = rig.project.addNode(.filters, at: CanvasPoint(x: 300, y: 400))
        try rig.project.connect(from: PinRef(node: otherAudio, pin: "out"), to: PinRef(node: otherFilters, pin: "in"))
        try rig.project.setTap(PinRef(node: rig.modulator, pin: "in1"), from: PinRef(node: rig.delay, pin: "out"))
        #expect(!rig.project.wouldLoop(assigning: PinRef(node: rig.modulator, pin: "out1"), to: otherFilters))
    }

    /// Audio → Feedback → Filters → Bake, with Filters → Feedback.return closing the loop.
    @Test func aFeedbackReturnDoesntCount() throws {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let feedback = graph.add(.feedback, NodeCatalog.defaultParameters(for: .feedback))
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let bake = graph.add(.print)
        graph.connect(audio, to: feedback)
        graph.connect(feedback, to: filters)
        graph.connect(filters, to: feedback, "return")
        graph.connect(filters, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.follower(in: &project))
        let modulator = try #require(added)
        try project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: feedback, pin: "out"))
        // Filters reaches Feedback only through the return wire, which the scheduler doesn't order by.
        #expect(!project.wouldLoop(assigning: PinRef(node: modulator, pin: "out1"), to: filters))
    }

    @Test func loopingEditsThrowAndChangeNothing() throws {
        var rig = try tapRig()
        let port = PinRef(node: rig.modulator, pin: "in1")
        let output = PinRef(node: rig.modulator, pin: "out1")
        try rig.project.assign(output, to: rig.filters, parameter: "cutoff")
        let before = rig.project
        #expect(throws: ConnectionRejection.cycle) {
            try rig.project.setTap(port, from: PinRef(node: rig.delay, pin: "out"))
        }
        #expect(rig.project == before)

        rig.project.unlink(target: rig.filters, parameter: "cutoff")
        try rig.project.setTap(port, from: PinRef(node: rig.filters, pin: "out"))
        let tapped = rig.project
        #expect(throws: ConnectionRejection.cycle) { try rig.project.assign(output, to: rig.filters, parameter: "q") }
        #expect(rig.project == tapped)
        #expect(throws: ConnectionRejection.cycle) { try rig.project.replaceModulation(of: rig.filters, parameter: "cutoff", with: output) }
        #expect(rig.project == tapped)
    }

}
