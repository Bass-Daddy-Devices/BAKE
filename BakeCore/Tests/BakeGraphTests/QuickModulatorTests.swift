import Testing
@testable import BakeGraph

/// V2 (2c): the one-source modulators **+ Mod ▸ New Modulator** creates, and the lookups the Inspector uses.
struct QuickModulatorTests {
    private let origin = CanvasPoint(x: 0, y: 0)

    /// 2d: only sources that do something alone. Sample & Hold, Math, Logic, Quantizer, Envelope and the
    /// followers join in 2e, with inputs and taps.
    @Test func quickKindsAreTheSourcesAndProcessors() {
        #expect(ProjectFile.quickModulatorKinds == [.lfo, .random, .macro, .clock, .sampleAndHold, .math, .logic, .quantizer])
    }

    @Test func aQuickSampleAndHoldHasOneOutputAndItsName() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.sampleAndHold)
        let modulator = try #require(added)
        let node = try #require(project.modulator(modulator))
        let outputs = NodeCatalog.pins(of: node, in: project).filter { $0.direction == .output }
        #expect(outputs.map(\.id) == ["out1"])
        #expect(project.definition(of: node)?.name == "Sample & Hold 1")
    }

    @Test func onlyTheProcessorsNeedAnInput() {
        #expect(ProjectFile.quickModulatorKinds.filter(ProjectFile.needsInput) == [.sampleAndHold, .math, .logic, .quantizer])
    }

    @Test func aQuickLFOExposesItsControlsAndIsNumbered() throws {
        var project = ProjectFile()
        let firstAdded = project.addQuickModulator(.lfo)
        let first = try #require(firstAdded)
        let secondAdded = project.addQuickModulator(.lfo)
        let second = try #require(secondAdded)
        let modulator = try #require(project.modulator(first))
        let definition = try #require(project.definition(of: modulator))
        #expect(definition.kind == .modulation)
        #expect(definition.name == "LFO 1")
        #expect(project.modulator(second).flatMap { project.definition(of: $0) }?.name == "LFO 2")
        let lfo = try #require(definition.nodes.first { $0.kind == .lfo })
        let controls = NodeCatalog.parameters(of: modulator, in: project).map(\.id)
        #expect(controls.contains(CustomNodeDefinition.promotedParameter("rate", of: lfo.id)))
        #expect(NodeCatalog.pins(of: modulator, in: project).map(\.id) == ["out1"])
    }

    @Test func aQuickMacroIsItsOwnDial() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.macro)
        let id = try #require(added)
        let modulator = try #require(project.modulator(id))
        #expect(NodeCatalog.parameters(of: modulator, in: project).map(\.id) == [CustomNodeDefinition.macroParameter(1)])
    }

    @Test func kindsThatDontQualifyAddNothing() {
        var project = ProjectFile()
        #expect(project.addQuickModulator(.filters) == nil)
        #expect(project.addQuickModulator(.envelopeFollower) == nil)
        #expect(project.modulators.isEmpty && project.customNodes.isEmpty)
    }

    @Test func renamingIgnoresBlankNames() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.random)
        let id = try #require(added)
        project.renameModulator(id, to: "Wobble")
        project.renameModulator(id, to: "   ")
        #expect(project.modulator(id).flatMap { project.definition(of: $0) }?.name == "Wobble")
    }

    @Test func targetsAndDriversFollowTheAssignments() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.lfo)
        let id = try #require(added)
        let filters = project.addNode(.filters, at: origin)
        try project.assign(PinRef(node: id, pin: "out1"), to: filters, parameter: "q")
        try project.assign(PinRef(node: id, pin: "out1"), to: filters, parameter: "cutoff")
        #expect(project.modulatorTargets(of: id) == [
            ModulatorTarget(target: filters, parameter: "q", output: "out1"),
            ModulatorTarget(target: filters, parameter: "cutoff", output: "out1"),
        ])
        #expect(project.modulator(driving: filters, parameter: "q") == PinRef(node: id, pin: "out1"))
        #expect(project.modulator(driving: filters, parameter: "drive") == nil)
    }

    @Test func setParameterEditsAModulatorsControl() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.lfo)
        let id = try #require(added)
        let lfo = try #require(project.modulator(id).flatMap { project.definition(of: $0) }?.nodes.first { $0.kind == .lfo })
        let rate = CustomNodeDefinition.promotedParameter("rate", of: lfo.id)
        project.setParameter(rate, of: id, to: .number(3))
        #expect(project.modulator(id)?.parameters[rate] == .number(3))
    }

    /// Filters plus two quick LFOs; the first drives Cutoff.
    private func driven() throws -> (ProjectFile, filters: NodeID, first: NodeID, second: NodeID) {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: origin)
        let firstAdded = project.addQuickModulator(.lfo)
        let first = try #require(firstAdded)
        let secondAdded = project.addQuickModulator(.lfo)
        let second = try #require(secondAdded)
        try project.assign(PinRef(node: first, pin: "out1"), to: filters, parameter: "cutoff")
        return (project, filters, first, second)
    }

    @Test func replacingTakesOverFromAnotherModulator() throws {
        var (project, filters, _, second) = try driven()
        try project.replaceModulation(of: filters, parameter: "cutoff", with: PinRef(node: second, pin: "out1"))
        #expect(project.modulator(driving: filters, parameter: "cutoff") == PinRef(node: second, pin: "out1"))
        #expect(project.modulationEdges.count == 1)
    }

    @Test func replacingTakesOverFromACanvasWire() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: origin)
        let lfo = project.addNode(.lfo, at: origin)
        project.setModulated("q", of: filters, true)
        try project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: filters, pin: "mod.q"))
        let added = project.addQuickModulator(.random)
        let modulator = try #require(added)
        try project.replaceModulation(of: filters, parameter: "q", with: PinRef(node: modulator, pin: "out1"))
        #expect(project.edge(into: PinRef(node: filters, pin: "mod.q")) == nil)
        #expect(project.modulator(driving: filters, parameter: "q") == PinRef(node: modulator, pin: "out1"))
    }

    @Test func replacingAFreeControlAssignsIt() throws {
        var (project, filters, _, second) = try driven()
        try project.replaceModulation(of: filters, parameter: "q", with: PinRef(node: second, pin: "out1"))
        #expect(project.modulator(driving: filters, parameter: "q") == PinRef(node: second, pin: "out1"))
        #expect(project.node(filters)?.modulated.contains("q") == true)
    }

    @Test func replacingWithTheSameSourceChangesNothing() throws {
        var (project, filters, first, _) = try driven()
        let before = project
        try project.replaceModulation(of: filters, parameter: "cutoff", with: PinRef(node: first, pin: "out1"))
        #expect(project == before)
    }

    @Test func aRejectedReplacementLeavesTheProjectAlone() throws {
        var (project, filters, _, second) = try driven()
        let before = project
        #expect(throws: ConnectionRejection.unknownPin) {
            try project.replaceModulation(of: filters, parameter: "nonsense", with: PinRef(node: second, pin: "out1"))
        }
        #expect(project == before)
    }
}
