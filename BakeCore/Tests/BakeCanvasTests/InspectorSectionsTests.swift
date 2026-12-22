import BakeGraph
import Testing
@testable import BakeCanvas

struct InspectorSectionsTests {
    /// A Filters node with defaults, after `change`.
    private func filters(_ change: (inout ProjectFile, NodeID) -> Void = { _, _ in }) throws -> (ProjectFile, Node) {
        var project = ProjectFile()
        let id = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        change(&project, id)
        return (project, try #require(project.node(id)))
    }

    @Test func controlsSplitIntoParametersAndSettings() throws {
        let (project, node) = try filters()
        let sections = InspectorSections(node: node, in: project)
        #expect(sections.title == "Filters")
        #expect(Array(sections.parameters.map(\.parameter.id).prefix(5)) == ["type", "cutoff", "q", "drive", "phase"])
        #expect(sections.settings.map(\.parameter.id).contains("slope"))
        #expect(!sections.settings.map(\.parameter.id).contains("firTaps"), "FIR Length only shows for linear phase")
        #expect(sections.parameters.allSatisfy { !$0.isPinned } && sections.settings.allSatisfy { !$0.isPinned })
    }

    @Test func aSettingCanBringAControlBack() throws {
        let (project, node) = try filters { $0.setParameter("phase", of: $1, to: .choice("linear")) }
        #expect(InspectorSections(node: node, in: project).settings.map(\.parameter.id).contains("firTaps"))
    }

    @Test func pinsAreMarkedAndTheCardFollowsPinOrder() throws {
        let (project, node) = try filters {
            $0.setPinned("q", of: $1, true)
            $0.setPinned("cutoff", of: $1, true)
        }
        let sections = InspectorSections(node: node, in: project)
        #expect(sections.parameters.filter(\.isPinned).map(\.parameter.id) == ["cutoff", "q"])
        #expect(InspectorSections.cardControls(of: node, in: project).map(\.id) == ["q", "cutoff"])
    }

    @Test func theCardSkipsStaleAndHiddenPins() {
        let node = Node(kind: .filters, parameters: NodeCatalog.defaultParameters(for: .filters), pinnedParameters: ["gone", "firTaps", "cutoff"])
        let project = ProjectFile(nodes: [node])
        #expect(InspectorSections.cardControls(of: node, in: project).map(\.id) == ["cutoff"])
    }

    @Test func manualScenesKeepTheirPageOneControls() throws {
        let project = try #require(ManualScenes.project(named: "card"))
        let node = try #require(project.nodes.first)
        let pageOne = NodeCatalog.parameters(of: node, in: project).filter { $0.role == .macro }.map(\.id)
        #expect(!pageOne.isEmpty)
        #expect(node.pinnedParameters == pageOne)
    }

    @Test func modulationListsWhatCanBeModulatedAndWhatIsTicked() throws {
        let (project, node) = try filters { $0.setModulated("cutoff", of: $1, true) }
        let rows = InspectorSections(node: node, in: project).modulation
        #expect(rows.map(\.parameter.id) == ["type", "cutoff", "q", "drive"], "Phase can't be modulated")
        #expect(rows.filter(\.isModulated).map(\.parameter.id) == ["cutoff"])
    }

    @Test func modulationLeavesOutControlsASettingHides() throws {
        var project = ProjectFile()
        let id = project.addNode(.halfTime, at: CanvasPoint(x: 0, y: 0))
        let node = try #require(project.node(id))
        let rows = InspectorSections(node: node, in: project).modulation.map(\.parameter.id)
        #expect(rows.contains("smooth"))
        #expect(!rows.contains("grain"), "Grain only shows in granular mode")
    }

    @Test func modulationRowsSayWhereTheModulationComesFrom() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        let lfo = project.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        let added = project.addQuickModulator(.random)
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        project.setModulated("q", of: filters, true)
        try project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: filters, pin: "mod.q"))
        project.setModulated("drive", of: filters, true)
        let node = try #require(project.node(filters))
        let sources = Dictionary(uniqueKeysWithValues: InspectorSections(node: node, in: project).modulation.map { ($0.parameter.id, $0.source) })
        #expect(sources["cutoff"] == .modulator(modulator, name: "Random 1"))
        #expect(sources["q"] == .canvasWire)
        #expect(sources["drive"] == InspectorSections.ModulationSource.none, "ticked with nothing connected")
        #expect(sources["type"] == InspectorSections.ModulationSource.none)
    }

    @Test func aModulatorWithSeveralOutputsNamesTheOneDriving() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        let added = project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        try addSecondOutput(to: modulator, in: &project)
        try project.assign(PinRef(node: modulator, pin: "out2"), to: filters, parameter: "cutoff")
        let node = try #require(project.node(filters))
        let cutoff = InspectorSections(node: node, in: project).modulation.first { $0.parameter.id == "cutoff" }
        #expect(cutoff?.source == .modulator(modulator, name: "LFO 1 › Out 2"))
    }

    @MainActor @Test func changingTheSelectionLeavesTheModulatorView() {
        let model = CanvasModel()
        let node = NodeID()
        model.inspectedModulator = NodeID()
        model.select(node, extending: false)
        #expect(model.inspectedModulator == nil)
        // 2d: clicking the card that's already selected shows that card again (the Dock opened a modulator over it).
        model.inspectedModulator = NodeID()
        model.select(node, extending: false)
        #expect(model.inspectedModulator == nil, "clicking a card shows it, even when it was already selected")
    }
}
