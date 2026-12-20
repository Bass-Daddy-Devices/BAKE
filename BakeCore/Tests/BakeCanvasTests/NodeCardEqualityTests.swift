import BakeGraph
import SwiftUI
import Testing
@testable import BakeCanvas

/// Cards skip redrawing when `==` says nothing changed, so `==` must notice everything the card shows.
@MainActor
struct NodeCardEqualityTests {
    private func card(_ node: Node, model: CanvasModel) -> NodeCardView {
        NodeCardView(
            node: node, isSelected: false, issues: [], issuePins: [], fileName: nil, outputSeconds: nil,
            folderName: nil, isBaking: false, waveform: nil, isPlaying: false,
            project: .constant(ProjectFile(nodes: [node])), model: model, actions: NodeActions()
        )
    }

    @Test func pinningAControlRedrawsTheCard() {
        let model = CanvasModel()
        let node = Node(kind: .filters, parameters: NodeCatalog.defaultParameters(for: .filters))
        var pinned = node
        pinned.setPinnedOnCard("cutoff", true)
        #expect(card(node, model: model) != card(pinned, model: model))
    }
}
