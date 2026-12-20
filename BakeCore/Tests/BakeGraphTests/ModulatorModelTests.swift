import Foundation
import Testing
@testable import BakeGraph

struct ModulatorModelTests {
    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    @Test func oldFilesDecodeWithNoModulators() throws {
        let project = try JSONDecoder().decode(ProjectFile.self, from: Data(#"{"schemaVersion": 12}"#.utf8))
        #expect(project.modulators.isEmpty)
        #expect(project.modulationEdges.isEmpty)
        let definition = try JSONDecoder().decode(
            CustomNodeDefinition.self,
            from: Data(#"{"id": "00000000-0000-0000-0000-000000000001", "name": "A", "version": 1, "nodes": [], "edges": []}"#.utf8)
        )
        #expect(definition.kind == .audio)
    }

    @Test func documentsWithoutModulatorsWriteNoNewKeys() throws {
        var project = ProjectFile()
        project.customNodes = [CustomNodeDefinition(name: "Tone")]
        let text = try json(project)
        #expect(!text.contains("modulators"))
        #expect(!text.contains("modulationEdges"))
        #expect(!text.contains("\"kind\":\"audio\""))
    }

    @Test func modulatorsRoundTrip() throws {
        var project = ProjectFile()
        let definition = CustomNodeDefinition(name: "Wobble", kind: .modulation)
        project.customNodes = [definition]
        let modulator = Node(kind: .custom, customDefinition: definition.id)
        project.modulators = [modulator]
        let target = Node(kind: .filters)
        project.nodes = [target]
        project.modulationEdges = [
            Edge(from: PinRef(node: modulator.id, pin: "out1"), to: PinRef(node: target.id, pin: NodeCatalog.modulationPinID(for: "cutoff"))),
        ]
        let decoded = try JSONDecoder().decode(ProjectFile.self, from: JSONEncoder().encode(project))
        #expect(decoded == project)
        #expect(decoded.customNodes.first?.kind == .modulation)
    }
}
