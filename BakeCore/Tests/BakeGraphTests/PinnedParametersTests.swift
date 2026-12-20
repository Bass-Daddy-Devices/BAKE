import Foundation
import Testing
@testable import BakeGraph

/// `Node.pinnedParameters`: the controls a V2 card shows, in order (schema 12).
struct PinnedParametersTests {
    @Test func nodesSavedBeforePinsDecodeWithNone() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","kind":"filters","position":{"x":0,"y":0},"parameters":{},"modulated":[]}"#
        let node = try JSONDecoder().decode(Node.self, from: Data(json.utf8))
        #expect(node.pinnedParameters.isEmpty)
    }

    @Test func newNodesStartWithNoPins() {
        var project = ProjectFile()
        let id = project.addNode(.filters, at: CanvasPoint())
        #expect(project.nodes.first { $0.id == id }?.pinnedParameters == [])
        #expect(Node(kind: .lfo).pinnedParameters == [])
    }

    @Test func pinsKeepTheirOrderAndDropDuplicates() throws {
        let node = Node(kind: .filters, pinnedParameters: ["q", "cutoff", "q", "drive"])
        #expect(node.pinnedParameters == ["q", "cutoff", "drive"])

        let json = #"{"id":"00000000-0000-0000-0000-000000000001","kind":"filters","position":{"x":0,"y":0},"parameters":{},"modulated":[],"pinnedParameters":["q","cutoff","q"]}"#
        #expect(try JSONDecoder().decode(Node.self, from: Data(json.utf8)).pinnedParameters == ["q", "cutoff"])
    }

    @Test func pinningAppendsAndUnpinningRemoves() {
        var node = Node(kind: .filters)
        node.setPinnedOnCard("q", true)
        node.setPinnedOnCard("cutoff", true)
        node.setPinnedOnCard("q", true)
        #expect(node.pinnedParameters == ["q", "cutoff"])
        node.setPinnedOnCard("q", false)
        #expect(node.pinnedParameters == ["cutoff"])
        node.setPinnedOnCard("drive", false)
        #expect(node.pinnedParameters == ["cutoff"])
    }

    @Test func pinsAreSavedAndReadBackInOrder() throws {
        var project = ProjectFile()
        let id = project.addNode(.filters, at: CanvasPoint())
        let index = try #require(project.nodes.firstIndex { $0.id == id })
        project.nodes[index].setPinnedOnCard("q", true)
        project.nodes[index].setPinnedOnCard("cutoff", true)

        let reread = try ProjectPackage.project(from: ProjectPackage.fileWrapper(for: project))
        #expect(reread == project)
        #expect(reread.nodes[index].pinnedParameters == ["q", "cutoff"])
    }

    @Test func groupingAndUngroupingKeepsPins() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint())
        let lfo = project.addNode(.lfo, at: CanvasPoint(x: -300))
        let index = try #require(project.nodes.firstIndex { $0.id == filters })
        project.nodes[index].setPinnedOnCard("q", true)
        project.nodes[index].setPinnedOnCard("cutoff", true)
        let grouped = project.groupNodes([filters, lfo])
        let custom = try #require(grouped)
        #expect(project.customNodes.first?.nodes.first { $0.id == filters }?.pinnedParameters == ["q", "cutoff"])

        let restored = project.ungroup(custom)
        #expect(restored.contains(filters))
        #expect(project.nodes.first { $0.id == filters }?.pinnedParameters == ["q", "cutoff"])
        #expect(project.nodes.first { $0.id == lfo }?.pinnedParameters == [])
    }

    /// Edits only reach the document (one undo step) when the project compares unequal.
    @Test func pinningChangesTheDocument() throws {
        var project = ProjectFile()
        let id = project.addNode(.filters, at: CanvasPoint())
        let before = project
        let index = try #require(project.nodes.firstIndex { $0.id == id })
        project.nodes[index].setPinnedOnCard("cutoff", true)
        #expect(project != before)
        project.nodes[index].setPinnedOnCard("cutoff", false)
        #expect(project == before)
    }
}
