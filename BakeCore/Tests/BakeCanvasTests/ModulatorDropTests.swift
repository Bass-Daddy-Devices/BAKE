import BakeGraph
import Foundation
import Testing
@testable import BakeCanvas

/// V2 (2d): what a dragged Dock diamond carries, and what a drop on a card offers.
struct ModulatorDropTests {
    @Test func thePayloadRoundTripsAndOtherTextIsIgnored() {
        let id = NodeID()
        #expect(ModulatorDrop.modulator(in: ModulatorDrop.payload(for: id)) == id)
        #expect(ModulatorDrop.modulator(in: "hello") == nil)
        #expect(ModulatorDrop.modulator(in: "bake-modulator:not-a-uuid") == nil)
        #expect(ModulatorDrop.modulator(in: id.rawValue.uuidString) == nil)
    }

    @Test func aCardOffersFreeControlsFirstThenDrivenOnes() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint())
        let added = project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        let node = try #require(project.node(filters))
        let choices = ModulatorDrop.choices(on: node, in: project)
        let ids = choices.map(\.parameter.id)
        #expect(Array(ids.prefix(3)) == ["type", "q", "drive"], "free controls first, in catalog order")
        #expect(ids.last == "cutoff")
        #expect(choices.last?.source == .modulator(modulator, name: "LFO 1"))
        #expect(Set(ids) == Set(InspectorSections(node: node, in: project).modulation.map(\.parameter.id)))
    }

    @Test func aCardWithNothingToModulateOffersNothing() throws {
        var project = ProjectFile()
        let print = project.addNode(.print, at: CanvasPoint())
        let node = try #require(project.node(print))
        #expect(InspectorSections(node: node, in: project).modulation.isEmpty, "Print has no modulatable controls")
        #expect(ModulatorDrop.choices(on: node, in: project).isEmpty)
    }

    @Test func hoveringOutlinesTheCardsAModulatorDrives() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint())
        let delay = project.addNode(.delay, at: CanvasPoint())
        _ = project.addNode(.reverb, at: CanvasPoint())
        let added = project.addQuickModulator(.random)
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "q")
        let delayNode = try #require(project.node(delay))
        let delayControl = try #require(InspectorSections(node: delayNode, in: project).modulation.first)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: delay, parameter: delayControl.parameter.id)
        #expect(ModulatorDrop.targets(of: modulator, in: project) == [filters, delay])
        #expect(ModulatorDrop.targets(of: nil, in: project).isEmpty)
    }

    @Test func theOutputTravelsInThePayload() {
        let id = NodeID()
        #expect(ModulatorDrop.output(in: ModulatorDrop.payload(for: id, output: "out2")) == PinRef(node: id, pin: "out2"))
        #expect(ModulatorDrop.output(in: ModulatorDrop.payload(for: id)) == PinRef(node: id, pin: "out1"))
        #expect(ModulatorDrop.modulator(in: ModulatorDrop.payload(for: id, output: "out2")) == id)
        #expect(ModulatorDrop.output(in: "hello") == nil)
        #expect(ModulatorDrop.output(in: "bake-modulator:not-a-uuid#out2") == nil)
    }

    @MainActor @Test func theArmedOutputFallsBackToTheFirst() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        let model = CanvasModel()
        #expect(model.armedOutput(of: modulator, in: project) == "out1")
        model.armedOutputs[modulator] = "out2"
        #expect(model.armedOutput(of: modulator, in: project) == "out1", "out2 doesn't exist yet")
        try addSecondOutput(to: modulator, in: &project)
        #expect(model.armedOutput(of: modulator, in: project) == "out2")
        #expect(ModulatorDrop.outputs(of: modulator, in: project).map(\.name) == ["Out", "Out 2"])
    }

    /// 2e-2: a modulator tapping Filters can't drive Filters (or anything after it): that card offers nothing.
    @Test func aDropLeavesOutCardsThatWouldLoop() throws {
        var project = ProjectFile()
        let audio = project.addNode(.audio, at: CanvasPoint(x: 0, y: 0))
        let filters = project.addNode(.filters, at: CanvasPoint(x: 300, y: 0))
        let delay = project.addNode(.delay, at: CanvasPoint(x: 600, y: 0))
        try project.connect(from: PinRef(node: audio, pin: "out"), to: PinRef(node: filters, pin: "in"))
        try project.connect(from: PinRef(node: filters, pin: "out"), to: PinRef(node: delay, pin: "in"))
        let added = project.addQuickModulator(.envelopeFollower)
        let modulator = try #require(added)
        try project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: filters, pin: "out"))
        let output = PinRef(node: modulator, pin: "out1")

        let filtersNode = try #require(project.node(filters))
        let delayNode = try #require(project.node(delay))
        let audioNode = try #require(project.node(audio))
        #expect(ModulatorDrop.choices(on: filtersNode, in: project, for: output).isEmpty, "the tapped card itself")
        #expect(ModulatorDrop.choices(on: audioNode, in: project, for: output).isEmpty, "upstream of the tap")
        #expect(!ModulatorDrop.choices(on: delayNode, in: project, for: output).isEmpty, "downstream of the tap is fine")
        #expect(!ModulatorDrop.choices(on: filtersNode, in: project).isEmpty, "without an output nothing is left out")
    }
}

/// Gives a modulator's definition a second output port, `out2` ("Out 2"), unwired.
func addSecondOutput(to modulator: NodeID, in project: inout ProjectFile) throws {
    let definition = try #require(project.modulator(modulator)?.customDefinition)
    let index = try #require(project.customNodes.firstIndex { $0.id == definition })
    let card = try #require(project.customNodes[index].nodes.firstIndex { $0.kind == .customOutput })
    project.customNodes[index].nodes[card].ports?.append(CustomPort(id: "out2", name: "Out 2"))
}
