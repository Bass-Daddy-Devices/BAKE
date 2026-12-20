import Foundation
import Testing
@testable import BakeGraph

/// Schema 12: documents saved by V1 (schema 11 or earlier) keep their card layout, their Page 1 controls, as pins.
struct PinnedParametersMigrationTests {
    private func load(_ json: String) throws -> ProjectFile {
        let wrapper = FileWrapper(directoryWithFileWrappers: ["project.json": FileWrapper(regularFileWithContents: Data(json.utf8))])
        return try ProjectPackage.project(from: wrapper)
    }

    private func node(_ kind: String, _ extra: String = "") -> String {
        #"{"id":"\#(UUID().uuidString)","kind":"\#(kind)","position":{"x":0,"y":0},"parameters":{},"modulated":[]\#(extra)}"#
    }

    private func pageOne(_ kind: NodeKind) -> [ParameterID] {
        NodeCatalog.definition(for: kind).parameters.filter { $0.role == .macro }.map(\.id)
    }

    /// Saved at `schema` and opened again, through the package path that migrates.
    private func reopened(_ project: ProjectFile, at schema: Int) throws -> ProjectFile {
        var saved = project
        saved.schemaVersion = schema
        return try ProjectPackage.project(from: ProjectPackage.fileWrapper(for: saved))
    }

    @Test func v1NodesPinTheirPageOneControlsInCardOrder() throws {
        let project = try load(#"{"schemaVersion":11,"nodes":[\#(node("filters")),\#(node("lfo")),\#(node("transientDetector"))]}"#)
        #expect(project.schemaVersion == ProjectFile.currentSchemaVersion)
        #expect(project.nodes[0].pinnedParameters == ["type", "cutoff", "q", "drive", "phase"])
        #expect(project.nodes[0].pinnedParameters == pageOne(.filters))
        // LFO's Rate and Cycles each show only under one Sync; both are pinned so the card can still show either.
        #expect(project.nodes[1].pinnedParameters == ["shape", "rate", "cycles", "depth"])
        // Every Transient Detector control is a setting: nothing was on its card.
        #expect(project.nodes[2].pinnedParameters == [])
    }

    @Test func everyKindPinsExactlyItsPageOneControls() throws {
        let kinds = NodeKind.allCases.filter { $0 != .custom }
        let project = try load(#"{"schemaVersion":11,"nodes":[\#(kinds.map { node($0.rawValue) }.joined(separator: ","))]}"#)
        for (kind, node) in zip(kinds, project.nodes) {
            #expect(node.pinnedParameters == pageOne(kind), "\(kind)")
        }
    }

    @Test func switchesFromBeforeSchema10PinTheFanOutCard() throws {
        let project = try load(#"{"schemaVersion":9,"nodes":[\#(node("stepSwitch"))]}"#)
        #expect(project.nodes[0].kind == .stepSwitchFanOut)
        #expect(project.nodes[0].pinnedParameters == pageOne(.stepSwitchFanOut))
        #expect(project.nodes[0].pinnedParameters.contains("outputs"))
    }

    @Test func v2DocumentsKeepTheirPinsAsSaved() throws {
        let project = try load(
            #"{"schemaVersion":12,"nodes":[\#(node("filters")),\#(node("filters", #","pinnedParameters":["q","cutoff"]"#))]}"#
        )
        #expect(project.nodes[0].pinnedParameters == [])
        #expect(project.nodes[1].pinnedParameters == ["q", "cutoff"])
    }

    @Test func migrationChangesNothingButThePins() throws {
        var project = ProjectFile()
        let lfo = project.addNode(.lfo, at: CanvasPoint())
        let filters = project.addNode(.filters, at: CanvasPoint(x: 300))
        let bake = project.addNode(.print, at: CanvasPoint(x: 600))
        project.setParameter("cutoff", of: filters, to: .number(1_234))
        project.setModulated("cutoff", of: filters, true)
        try project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: filters, pin: NodeCatalog.modulationPinID(for: "cutoff")))
        try project.connect(from: PinRef(node: filters, pin: "out"), to: PinRef(node: bake, pin: "in"))

        var migrated = try reopened(project, at: 11)
        #expect(migrated.nodes.allSatisfy { !$0.pinnedParameters.isEmpty })
        #expect(migrated.edges == project.edges)
        for index in migrated.nodes.indices { migrated.nodes[index].pinnedParameters = [] }
        #expect(migrated == project)
    }

    /// A Macro and a Filters with Q promoted, grouped.
    private func customPatch() throws -> (ProjectFile, instance: NodeID, filters: NodeID) {
        var project = ProjectFile()
        let macro = project.addNode(.macro, at: CanvasPoint())
        let filters = project.addNode(.filters, at: CanvasPoint(x: 300))
        project.setPromoted("q", of: filters, true)
        let grouped = project.groupNodes([macro, filters], name: "Tone")
        let instance = try #require(grouped)
        // As V1 saved it: grouping pins a new custom node's controls since V2, but V1 files carry no pins.
        for index in project.nodes.indices { project.nodes[index].pinnedParameters = [] }
        return (project, instance, filters)
    }

    @Test func customNodesPinTheirMacrosAndPromotedControlsAndTheirInsides() throws {
        let (project, instance, filters) = try customPatch()
        #expect(project.nodes.allSatisfy { $0.pinnedParameters.isEmpty })

        let migrated = try reopened(project, at: 11)
        let card = try #require(migrated.nodes.first { $0.id == instance })
        #expect(card.pinnedParameters == ["macro.1", CustomNodeDefinition.promotedParameter("q", of: filters)])
        let inside = try #require(migrated.customNodes.first).nodes
        #expect(inside.first { $0.id == filters }?.pinnedParameters == pageOne(.filters))
        #expect(inside.first { $0.kind == .macro }?.pinnedParameters == pageOne(.macro))
        #expect(inside.filter { $0.kind == .customInput || $0.kind == .customOutput }.allSatisfy { $0.pinnedParameters.isEmpty })
    }

    /// A library file and a document holding the same V1 definition migrate to the same definition, so importing one
    /// into the other doesn't add a copy.
    @Test func aBakenodeAndADocumentMigrateTheSameDefinitionAlike() throws {
        let (project, _, _) = try customPatch()
        let definition = try #require(project.customNodes.first)
        var file = CustomNodeFile(definition: definition, from: project)
        file.schemaVersion = 11
        let fromFile = try CustomNodeFile.decoded(try file.encoded())

        var document = try reopened(project, at: 11)
        #expect(fromFile.definition == document.customNodes.first)
        #expect(document.importCustomNode(fromFile) == definition.id)
        #expect(document.customNodes.count == 1)
    }

    @Test func workflowsInV1BakesAreMigrated() throws {
        var project = ProjectFile()
        _ = project.addNode(.filters, at: CanvasPoint())
        let bake = project.addNode(.print, at: CanvasPoint(x: 400))
        project.schemaVersion = 11
        let read = try #require(BakedWorkflow.decoded(try BakedWorkflow(bakeNode: bake, project: project).encoded()))
        #expect(read.project.schemaVersion == ProjectFile.currentSchemaVersion)
        #expect(read.project.nodes[0].pinnedParameters == pageOne(.filters))
        #expect(read.project.nodes[1].pinnedParameters == ["prefix"])
    }

    @Test func newDocumentsAreNotTouched() throws {
        var project = ProjectFile()
        _ = project.addNode(.filters, at: CanvasPoint())
        #expect(try ProjectPackage.project(from: ProjectPackage.fileWrapper(for: project)) == project)
    }
}
