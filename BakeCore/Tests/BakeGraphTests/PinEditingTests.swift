import Foundation
import Testing
@testable import BakeGraph

struct PinEditingTests {
    private let origin = CanvasPoint(x: 0, y: 0)

    @Test func pinningAppendsAndUnpinningRemoves() {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: origin)
        project.setPinned("q", of: filters, true)
        project.setPinned("cutoff", of: filters, true)
        #expect(project.node(filters)?.pinnedParameters == ["q", "cutoff"])
        project.setPinned("q", of: filters, false)
        #expect(project.node(filters)?.pinnedParameters == ["cutoff"])
    }

    @Test func parametersTheNodeLacksAreIgnored() {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: origin)
        let before = project
        project.setPinned("nope", of: filters, true)
        #expect(project == before)
    }

    @Test func newCustomNodesPinAllTheirControls() throws {
        var project = ProjectFile()
        let macro = project.addNode(.macro, at: origin)
        let filters = project.addNode(.filters, at: CanvasPoint(x: 300, y: 0))
        project.setPromoted("q", of: filters, true)
        let grouped = project.groupNodes([macro, filters], name: "Tone")
        let custom = try #require(grouped)
        let expected = [CustomNodeDefinition.macroParameter(1), CustomNodeDefinition.promotedParameter("q", of: filters)]
        #expect(project.node(custom)?.pinnedParameters == expected)
        let added = project.addCustomNode(project.customNodes[0].id, at: origin)
        let second = try #require(added)
        #expect(project.node(second)?.pinnedParameters == expected)
    }
}
