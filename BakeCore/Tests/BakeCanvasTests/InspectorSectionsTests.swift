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
}
