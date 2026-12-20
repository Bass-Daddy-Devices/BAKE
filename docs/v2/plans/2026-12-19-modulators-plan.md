# Modulators Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A document can hold modulators that live off the main canvas. Each one drives canvas parameters, and can tap canvas audio, through edges that aren't drawn. Compiled, a modulator renders bit-identically to the same rig wired on the canvas.

**Architecture:** A modulator is a `.custom` `Node` stored in `ProjectFile.modulators`, and it points at a `CustomNodeDefinition` whose `kind` is `.modulation`. Its assignments and taps are plain `Edge`s, stored in `ProjectFile.modulationEdges`. When `CustomNodeFlattener.flatten` runs with `only == nil`, it adds both to the graph first. After that the existing flattening code runs unchanged, so `Scheduler` and `ParameterSignal` don't change.

**Tech Stack:** Swift 6, Swift Testing, BakeGraph (pure Swift), BakeRender (render proof).

**Spec:** `docs/v2/specs/2026-12-19-modulators-design.md`

## Global Constraints

- Work in worktree `.worktrees/infra-modulators`, branch `claude/infra-modulators`. Never in the main checkout.
- Schema stays **12**. No migration step.
- A document or `.bakenode` file with no modulators encodes **byte-for-byte** as before: `kind` is written only when it's `.modulation`, and `modulators` and `modulationEdges` only when they aren't empty.
- An input pin has one source at most, whether that's a canvas wire or a modulator.
- Protected infrastructure is in scope only for: `Model/CustomNodeDefinition.swift`, `Model/ProjectFile.swift`, `Editing/GraphEditing.swift`, `Editing/CustomNodeEditing.swift`, new `Editing/ModulatorEditing.swift`, `Compiler/CustomNodeFlattener.swift`, `Compiler/CompileError.swift`, `Compiler/GraphIssues.swift` (two messages), and `docs/v2/DECISIONS.md`.
- Commits: `infra(BakeGraph): …` for code, `test(BakeRender): …` for render proofs. `swift build --package-path BakeCore` after each step. Commit with explicit paths.
- Every commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Spec gap closed here

Grouping moves nodes into a definition, and ungrouping removes the instance. Either can leave a modulation edge pointing at a node that's no longer on the canvas, and the compiler would then fail with `unknownNode`. Task 2 adds `pruneModulationEdges()` and runs it after both operations. The assignment is dropped. Remapping it into the new nodes is an Open Question for the report.

---

### Task 1: Model, `CustomNodeKind`, `modulators`, `modulationEdges`

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Model/CustomNodeDefinition.swift`
- Modify: `BakeCore/Sources/BakeGraph/Model/ProjectFile.swift`
- Test: `BakeCore/Tests/BakeGraphTests/ModulatorModelTests.swift`

**Interfaces:**
- Produces: `public enum CustomNodeKind: String, Codable, Hashable, Sendable { case audio, modulation }`; `CustomNodeDefinition.kind: CustomNodeKind` (init parameter `kind: CustomNodeKind = .audio`, after `version`); `ProjectFile.modulators: [Node]`, `ProjectFile.modulationEdges: [Edge]` (init parameters with `[]` defaults, after `customNodes`).

- [ ] **Step 1: Write the failing tests**

```swift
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
            CustomNodeDefinition.self, from: Data(#"{"id": "00000000-0000-0000-0000-000000000001", "name": "A", "version": 1, "nodes": [], "edges": []}"#.utf8)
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
        project.modulationEdges = [Edge(from: PinRef(node: modulator.id, pin: "out1"), to: PinRef(node: target.id, pin: NodeCatalog.modulationPinID(for: "cutoff")))]
        let decoded = try JSONDecoder().decode(ProjectFile.self, from: JSONEncoder().encode(project))
        #expect(decoded == project)
        #expect(decoded.customNodes.first?.kind == .modulation)
    }
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `swift test --package-path BakeCore --filter ModulatorModelTests`
Expected: compile errors: `kind`, `modulators` and `modulationEdges` don't exist.

- [ ] **Step 3: Implement `CustomNodeKind` and `kind`**

In `CustomNodeDefinition.swift`, add above `CustomNodeDefinition`:

```swift
/// What a definition is for: a custom node on the canvas, or a modulator off it (V2), whose outputs carry control.
public enum CustomNodeKind: String, Codable, Hashable, Sendable {
    case audio
    case modulation
}
```

Inside the struct: add `public var kind: CustomNodeKind` after `version`. Extend `init` with `kind: CustomNodeKind = .audio` after `version` and assign it. Add `kind` to `CodingKeys`. In `init(from:)`, pass `kind: try container.decodeIfPresent(CustomNodeKind.self, forKey: .kind) ?? .audio`. Then add:

```swift
    /// `kind` is written only for modulators, so audio definitions save exactly as before.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(version, forKey: .version)
        if kind != .audio { try container.encode(kind, forKey: .kind) }
        try container.encode(nodes, forKey: .nodes)
        try container.encode(edges, forKey: .edges)
    }
```

- [ ] **Step 4: Implement the `ProjectFile` fields**

In `ProjectFile.swift`, add after `customNodes`:

```swift
    /// Modulators (V2): custom nodes off the canvas, each using a `.modulation` definition in `customNodes`.
    public var modulators: [Node]
    /// Edges not drawn on the canvas: a modulator's output into a canvas node's `mod.<param>`, or a canvas
    /// node's audio into a modulator's input (a tap).
    public var modulationEdges: [Edge]
```

Add `modulators: [Node] = [], modulationEdges: [Edge] = []` to `init` and assign them. Add `modulators, modulationEdges` to `CodingKeys`. In `init(from:)`, use `decodeIfPresent(...) ?? []` for both. Add:

```swift
    /// The V2 sections are written only when used, so documents without modulators save exactly as before.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(settings, forKey: .settings)
        try container.encode(nodes, forKey: .nodes)
        try container.encode(edges, forKey: .edges)
        try container.encode(assets, forKey: .assets)
        try container.encode(customNodes, forKey: .customNodes)
        if !modulators.isEmpty { try container.encode(modulators, forKey: .modulators) }
        if !modulationEdges.isEmpty { try container.encode(modulationEdges, forKey: .modulationEdges) }
    }
```

- [ ] **Step 5: Run the tests and the whole BakeGraph suite**

Run: `swift test --package-path BakeCore --filter BakeGraphTests`
Expected: all pass. `ProjectPackageTests` and `CustomNodeFileTests` prove that existing files still round-trip.

- [ ] **Step 6: Commit**

```bash
git add BakeCore/Sources/BakeGraph/Model/CustomNodeDefinition.swift BakeCore/Sources/BakeGraph/Model/ProjectFile.swift BakeCore/Tests/BakeGraphTests/ModulatorModelTests.swift
git commit -m "infra(BakeGraph): modulators and modulation edges in the document" -- <those paths>
```

---

### Task 2: Editing

**Files:**
- Create: `BakeCore/Sources/BakeGraph/Editing/ModulatorEditing.swift`
- Modify: `BakeCore/Sources/BakeGraph/Editing/GraphEditing.swift` (`removeNodes`, `setModulated`, `checkConnection`)
- Modify: `BakeCore/Sources/BakeGraph/Editing/CustomNodeEditing.swift` (`groupNodes` end, `ungroup` after `self = flat.project`)
- Test: `BakeCore/Tests/BakeGraphTests/ModulatorEditingTests.swift`

**Interfaces:**
- Consumes: Task 1's fields.
- Produces (all on `extension ProjectFile`): `func modulator(_ id: NodeID) -> Node?`; `func modulationEdge(into input: PinRef) -> Edge?`; `@discardableResult mutating func addModulator(definition: UUID) -> NodeID?`; `mutating func removeModulator(_ id: NodeID)`; `mutating func assign(_ output: PinRef, to target: NodeID, parameter: ParameterID) throws(ConnectionRejection)`; `mutating func unlink(target: NodeID, parameter: ParameterID)`; `mutating func setTap(_ port: PinRef, from source: PinRef?) throws(ConnectionRejection)`; `mutating func pruneModulationEdges()`.
- Test fixture used by Tasks 2–4: `ModulatorFixture.lfo(in:)`, which adds a `.modulation` definition (Outputs card port `out1` fed by an LFO) and returns its ID. `ModulatorFixture.follower(in:)` adds a definition: Inputs card `in1` → Envelope Follower → Outputs card `out1`.

- [ ] **Step 1: Add the fixture**

Create `BakeCore/Tests/BakeGraphTests/Support/ModulatorFixture.swift`, and an identical copy at `BakeCore/Tests/BakeRenderTests/Support/ModulatorFixture.swift` (with `@testable import BakeGraph`). Test targets can't share files.

```swift
import Foundation
@testable import BakeGraph

enum ModulatorFixture {
    /// A modulator definition: one LFO into the Outputs card's `out1`.
    @discardableResult
    static func lfo(in project: inout ProjectFile, parameters: [ParameterID: ParameterValue] = [:]) -> UUID {
        let lfo = Node(kind: .lfo, parameters: NodeCatalog.defaultParameters(for: .lfo).merging(parameters) { $1 })
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out 1")])
        let definition = CustomNodeDefinition(
            name: "Wobble", kind: .modulation, nodes: [lfo, outputs],
            edges: [Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1"))]
        )
        project.customNodes.append(definition)
        return definition.id
    }

    /// A modulator definition with a tap: Inputs `in1` → Envelope Follower → Outputs `out1`.
    @discardableResult
    static func follower(in project: inout ProjectFile) -> UUID {
        let inputs = Node(kind: .customInput, ports: [CustomPort(id: "in1", name: "Tap")])
        let follower = Node(kind: .envelopeFollower, parameters: NodeCatalog.defaultParameters(for: .envelopeFollower))
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out 1")])
        let definition = CustomNodeDefinition(
            name: "Follow", kind: .modulation, nodes: [inputs, follower, outputs],
            edges: [
                Edge(from: PinRef(node: inputs.id, pin: "in1"), to: PinRef(node: follower.id, pin: "in")),
                Edge(from: PinRef(node: follower.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1")),
            ]
        )
        project.customNodes.append(definition)
        return definition.id
    }
}
```

- [ ] **Step 2: Write the failing tests**

```swift
import Foundation
import Testing
@testable import BakeGraph

struct ModulatorEditingTests {
    private let cutoff = NodeCatalog.modulationPinID(for: "cutoff")

    private func setUp() throws -> (ProjectFile, modulator: NodeID, filters: NodeID) {
        var project = ProjectFile()
        let definition = ModulatorFixture.lfo(in: &project)
        let modulator = try #require(project.addModulator(definition: definition))
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        return (project, modulator, filters)
    }

    @Test func onlyModulationDefinitionsMakeModulators() {
        var project = ProjectFile()
        project.customNodes = [CustomNodeDefinition(name: "Tone")]
        #expect(project.addModulator(definition: project.customNodes[0].id) == nil)
        #expect(project.modulators.isEmpty)
    }

    @Test func assigningTicksTheParameterAndAddsAHiddenEdge() throws {
        var (project, modulator, filters) = try setUp()
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        #expect(project.node(filters)?.modulated == ["cutoff"])
        #expect(project.modulationEdges == [Edge(from: PinRef(node: modulator, pin: "out1"), to: PinRef(node: filters, pin: cutoff))])
        #expect(project.edges.isEmpty)
    }

    @Test func aPinTakesOneSource() throws {
        var (project, modulator, filters) = try setUp()
        let lfo = project.addNode(.lfo, at: CanvasPoint(x: 0, y: 0))
        project.setModulated("cutoff", of: filters, true)
        try project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: filters, pin: cutoff))
        #expect(throws: ConnectionRejection.inputOccupied) {
            try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        }
        project.removeEdge(project.edges[0])
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        #expect(project.checkConnection(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: filters, pin: cutoff)) == .inputOccupied)
    }

    @Test func unknownOutputsAndUnmodulatableParametersAreRejected() throws {
        var (project, modulator, filters) = try setUp()
        #expect(throws: ConnectionRejection.unknownPin) {
            try project.assign(PinRef(node: modulator, pin: "out9"), to: filters, parameter: "cutoff")
        }
        #expect(throws: ConnectionRejection.unknownPin) {
            try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "nope")
        }
    }

    @Test func unlinkKeepsTheTickAndTrim() throws {
        var (project, modulator, filters) = try setUp()
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        project.setTrim(0.5, for: "cutoff", of: filters)
        project.unlink(target: filters, parameter: "cutoff")
        #expect(project.modulationEdges.isEmpty)
        #expect(project.node(filters)?.modulated == ["cutoff"])
        #expect(project.node(filters)?.modulationTrims["cutoff"] == 0.5)
    }

    @Test func removingEitherEndDropsTheEdge() throws {
        var (project, modulator, filters) = try setUp()
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        var a = project
        a.removeNodes([filters])
        #expect(a.modulationEdges.isEmpty)
        var b = project
        b.removeModulator(modulator)
        #expect(b.modulators.isEmpty && b.modulationEdges.isEmpty)
        var c = project
        c.setModulated("cutoff", of: filters, false)
        #expect(c.modulationEdges.isEmpty)
    }

    @Test func tapsTakeAudioOutputsOnly() throws {
        var project = ProjectFile()
        let definition = ModulatorFixture.follower(in: &project)
        let modulator = try #require(project.addModulator(definition: definition))
        let audio = project.addNode(.audio, at: CanvasPoint(x: 0, y: 0))
        let lfo = project.addNode(.lfo, at: CanvasPoint(x: 0, y: 0))
        let port = PinRef(node: modulator, pin: "in1")
        #expect(throws: ConnectionRejection.typeMismatch) { try project.setTap(port, from: PinRef(node: lfo, pin: "out")) }
        try project.setTap(port, from: PinRef(node: audio, pin: "out"))
        #expect(project.modulationEdges == [Edge(from: PinRef(node: audio, pin: "out"), to: port)])
        try project.setTap(port, from: nil)
        #expect(project.modulationEdges.isEmpty)
    }

    @Test func groupingATargetDropsItsAssignment() throws {
        var (project, modulator, filters) = try setUp()
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        _ = project.groupNodes([filters], name: "Tone")
        #expect(project.modulationEdges.isEmpty)
        #expect(project.modulators.count == 1)
    }
}
```

- [ ] **Step 3: Run to verify they fail**

Run: `swift test --package-path BakeCore --filter ModulatorEditingTests`
Expected: compile errors (the editing functions don't exist yet).

- [ ] **Step 4: Implement `ModulatorEditing.swift`**

```swift
import Foundation

/// Edits for modulators (V2): custom nodes off the canvas whose edges aren't drawn. A parameter's
/// `mod.<param>` pin has one source at most, whether a canvas wire or a modulator.
extension ProjectFile {
    public func modulator(_ id: NodeID) -> Node? {
        modulators.first { $0.id == id }
    }

    public func modulationEdge(into input: PinRef) -> Edge? {
        modulationEdges.first { $0.to == input }
    }

    /// Adds a modulator using `definition`; nil unless it's a `.modulation` definition.
    @discardableResult
    public mutating func addModulator(definition: UUID) -> NodeID? {
        guard customNodes.first(where: { $0.id == definition })?.kind == .modulation else { return nil }
        let modulator = Node(kind: .custom, customDefinition: definition)
        modulators.append(modulator)
        return modulator.id
    }

    /// Removes a modulator and its edges. Its targets stay ticked, as when a canvas LFO is deleted.
    public mutating func removeModulator(_ id: NodeID) {
        modulators.removeAll { $0.id == id }
        modulationEdges.removeAll { $0.from.node == id || $0.to.node == id }
    }

    /// Drives `parameter` of the canvas node `target` from a modulator's output, ticking it.
    public mutating func assign(_ output: PinRef, to target: NodeID, parameter: ParameterID) throws(ConnectionRejection) {
        guard let modulator = modulator(output.node),
              NodeCatalog.pins(of: modulator, in: self).contains(where: { $0.id == output.pin && $0.direction == .output }),
              let index = index(of: target),
              NodeCatalog.parameter(parameter, of: nodes[index], in: self)?.isModulatable == true
        else { throw .unknownPin }
        let input = PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter))
        if edge(into: input) != nil || modulationEdge(into: input) != nil { throw .inputOccupied }
        nodes[index].setModulated(parameter, true)
        modulationEdges.append(Edge(from: output, to: input))
    }

    /// Stops a modulator driving `parameter`; the tick and trim stay for the next assignment.
    public mutating func unlink(target: NodeID, parameter: ParameterID) {
        let input = PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter))
        modulationEdges.removeAll { $0.to == input }
    }

    /// Feeds a modulator's input from a canvas node's audio output (Tap Audio From), or clears it.
    public mutating func setTap(_ port: PinRef, from source: PinRef?) throws(ConnectionRejection) {
        guard let modulator = modulator(port.node),
              NodeCatalog.pins(of: modulator, in: self).contains(where: { $0.id == port.pin && $0.direction == .input })
        else { throw .unknownPin }
        if let source {
            guard let pin = pin(source), pin.direction == .output else { throw .unknownPin }
            guard pin.signal == .audio else { throw .typeMismatch }
        }
        modulationEdges.removeAll { $0.to == port }
        if let source { modulationEdges.append(Edge(from: source, to: port)) }
    }

    /// Drops modulation edges whose canvas end is no longer on the canvas (after grouping or ungrouping).
    public mutating func pruneModulationEdges() {
        let canvas = Set(nodes.map(\.id))
        let mods = Set(modulators.map(\.id))
        modulationEdges.removeAll { edge in
            let assignment = mods.contains(edge.from.node) && canvas.contains(edge.to.node)
            let tap = canvas.contains(edge.from.node) && mods.contains(edge.to.node)
            return !assignment && !tap
        }
    }
}
```

If the compiler reports that the custom node's input pins aren't listed by `NodeCatalog.pins(of:in:)` for the modulator, check `customInterface(of:)` in `Catalog/CustomNodeInterface.swift`. It returns `inputs` for any definition with an Inputs card. Don't add a special case without reporting it.

- [ ] **Step 5: Hook the existing edits**

In `GraphEditing.swift`:
- `removeNodes`: after `edges.removeAll { … }` add `modulationEdges.removeAll { ids.contains($0.from.node) || ids.contains($0.to.node) }`.
- `setModulated`: inside `if !isModulated { … }` add `modulationEdges.removeAll { $0.to == spawned }`.
- `checkConnection`: change `if edge(into: target) != nil { return .inputOccupied }` to `if edge(into: target) != nil || modulationEdge(into: target) != nil { return .inputOccupied }`.

In `CustomNodeEditing.swift`:
- `groupNodes`: directly after `edges = outerEdges`, add `pruneModulationEdges()`.
- `ungroup`: directly after `self = flat.project`, add `pruneModulationEdges()`.

- [ ] **Step 6: Run the BakeGraph suite**

Run: `swift test --package-path BakeCore --filter BakeGraphTests`
Expected: all pass.

- [ ] **Step 7: Commit**

```bash
git commit -m "infra(BakeGraph): assign, unlink and tap modulators" -- BakeCore/Sources/BakeGraph/Editing BakeCore/Tests/BakeGraphTests/ModulatorEditingTests.swift BakeCore/Tests/BakeGraphTests/Support/ModulatorFixture.swift BakeCore/Tests/BakeRenderTests/Support/ModulatorFixture.swift
```
(`git add` the new files first.)

---

### Task 3: Compile: flatten modulators, and the two new errors

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Compiler/CustomNodeFlattener.swift` (start of `flatten`, plus a new `modulatorErrors`)
- Modify: `BakeCore/Sources/BakeGraph/Compiler/CompileError.swift` (2 cases + `mappingNodes`)
- Modify: `BakeCore/Sources/BakeGraph/Compiler/GraphIssues.swift` (2 messages)
- Test: `BakeCore/Tests/BakeGraphTests/ModulatorCompileTests.swift`

**Interfaces:**
- Consumes: Tasks 1–2, `ModulatorFixture`.
- Produces: `CompileError.notAModulator(NodeID)`, `CompileError.audioFromModulator(NodeID)`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import BakeGraph

struct ModulatorCompileTests {
    /// Audio → Filters → Bake with a Wobble modulator on Cutoff.
    private func patch() throws -> (ProjectFile, modulator: NodeID, filters: NodeID) {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let bake = graph.add(.print)
        graph.connect(audio, to: filters)
        graph.connect(filters, to: bake)
        var project = graph.project
        let modulator = try #require(project.addModulator(definition: ModulatorFixture.lfo(in: &project)))
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        return (project, modulator, filters)
    }

    @Test func aModulatorFlattensIntoAControlNodeOnTheTarget() throws {
        let (project, modulator, filters) = try patch()
        let flat = CustomNodeFlattener.flatten(project)
        #expect(flat.errors.isEmpty)
        let lfo = try #require(flat.project.nodes.first { $0.kind == .lfo })
        #expect(flat.origin[lfo.id] == modulator)
        #expect(flat.project.edges.contains(Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: filters, pin: NodeCatalog.modulationPinID(for: "cutoff")))))
        #expect(flat.project.modulators.isEmpty && flat.project.modulationEdges.isEmpty)
        _ = try GraphCompiler.compile(project, assets: oneSecondStereo)
    }

    @Test func ungroupingNeverSeesModulators() throws {
        var (project, _, filters) = try patch()
        let custom = try #require(project.groupNodes([filters], name: "Tone"))
        project.ungroup(custom)
        #expect(project.modulators.count == 1)
        #expect(!project.nodes.contains { $0.kind == .lfo })
    }

    @Test func anAudioDefinitionIsNotAModulator() throws {
        var (project, modulator, _) = try patch()
        project.customNodes[0].kind = .audio
        #expect(CustomNodeFlattener.flatten(project).errors == [.notAModulator(modulator)])
    }

    @Test func aModulationDefinitionCantSitOnTheCanvas() throws {
        var (project, _, _) = try patch()
        let id = try #require(project.addCustomNode(project.customNodes[0].id, at: CanvasPoint(x: 0, y: 0)))
        #expect(CustomNodeFlattener.flatten(project).errors == [.notAModulator(id)])
    }

    @Test func aModulatorCantOutputAudio() throws {
        var (project, modulator, _) = try patch()
        let filters = Node(kind: .filters)
        let card = try #require(project.customNodes[0].outputCard)
        project.customNodes[0].nodes.append(filters)
        project.customNodes[0].edges = [Edge(from: PinRef(node: filters.id, pin: "out"), to: PinRef(node: card.id, pin: "out1"))]
        #expect(CustomNodeFlattener.flatten(project).errors == [.audioFromModulator(modulator)])
    }

    @Test func aTapOnItsOwnTargetIsACycle() throws {
        var project = ProjectFile()
        let audio = project.addNode(.audio, at: CanvasPoint(x: 0, y: 0))
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        let bake = project.addNode(.print, at: CanvasPoint(x: 0, y: 0))
        try project.connect(from: PinRef(node: audio, pin: "out"), to: PinRef(node: filters, pin: "in"))
        try project.connect(from: PinRef(node: filters, pin: "out"), to: PinRef(node: bake, pin: "in"))
        let modulator = try #require(project.addModulator(definition: ModulatorFixture.follower(in: &project)))
        try project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: filters, pin: "out"))
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        #expect(throws: CompileFailure.self) { try GraphCompiler.compile(project, assets: [:]) }
    }
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `swift test --package-path BakeCore --filter ModulatorCompileTests`
Expected: compile errors (the new `CompileError` cases don't exist yet).

- [ ] **Step 3: Add the error cases**

In `CompileError.swift`, after `outputInCustomNode`:

```swift
    /// A modulator whose definition isn't a `.modulation` one, or a `.modulation` definition used on the canvas.
    case notAModulator(NodeID)
    /// A modulator whose output carries audio; modulators only send control.
    case audioFromModulator(NodeID)
```

In `mappingNodes`:

```swift
        case .notAModulator(let node): return .notAModulator(map(node))
        case .audioFromModulator(let node): return .audioFromModulator(map(node))
```

In `GraphIssues.swift`, after `.outputInCustomNode`:

```swift
        case .notAModulator(let node):
            add("This uses a modulator's definition in the wrong place: modulators live in the Mods Dock, custom nodes on the canvas.", to: node)
        case .audioFromModulator(let node):
            add("A modulator can only send control signals. Open it and remove the audio from its outputs.", to: node)
```

- [ ] **Step 4: Fold modulators into `flatten`**

At the start of `flatten`, change the signature's body opening to:

```swift
    static func flatten(_ project: ProjectFile, only: NodeID? = nil, naming: Naming = .derived) -> Result {
        // Modulators compile as custom nodes whose edges aren't drawn. Ungroup (`only`) leaves them alone.
        var project = project
        if only == nil {
            let found = modulatorErrors(project)
            guard found.isEmpty else { return Result(project: project, origin: [:], outputs: [:], errors: found) }
            project.nodes += project.modulators
            project.edges += project.modulationEdges
            project.modulators = []
            project.modulationEdges = []
        }
        let instances = project.nodes.filter { $0.kind == .custom && (only == nil || $0.id == only) }
```

(The `let instances` line already exists. Insert the new lines above it.)

Add to the enum:

```swift
    /// Each modulator uses a `.modulation` definition that sends only control; no such definition sits on the canvas.
    static func modulatorErrors(_ project: ProjectFile) -> [CompileError] {
        var errors: [CompileError] = []
        for modulator in project.modulators {
            guard let definition = project.definition(of: modulator) else { continue } // the flattener reports it missing
            if definition.kind != .modulation {
                errors.append(.notAModulator(modulator.id))
            } else if sendsAudio(definition) {
                errors.append(.audioFromModulator(modulator.id))
            }
        }
        for node in project.nodes where project.definition(of: node)?.kind == .modulation {
            errors.append(.notAModulator(node.id))
        }
        return errors
    }

    /// Whether anything audio reaches the Outputs card: an audio output inside, or an input (a tap) passed straight through.
    private static func sendsAudio(_ definition: CustomNodeDefinition) -> Bool {
        guard let card = definition.outputCard?.id else { return false }
        return definition.edges.contains { edge in
            guard edge.to.node == card, let source = definition.nodes.first(where: { $0.id == edge.from.node }) else { return false }
            if source.kind == .customInput { return true }
            return NodeCatalog.pins(of: source).first { $0.id == edge.from.pin }?.signal == .audio
        }
    }
```

A modulator whose `kind` isn't `.custom` is a hand-edited file. `definition(of:)` returns nil for it, so the flattener leaves it as an ordinary node. That's acceptable and needs no special case.

- [ ] **Step 5: Run the BakeGraph suite**

Run: `swift test --package-path BakeCore --filter BakeGraphTests`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git commit -m "infra(BakeGraph): compile modulators as custom nodes" -- BakeCore/Sources/BakeGraph/Compiler BakeCore/Tests/BakeGraphTests/ModulatorCompileTests.swift
```

---

### Task 4: Render proof: bit-identical to the same rig wired on the canvas

**Files:**
- Test: `BakeCore/Tests/BakeRenderTests/ModulatorRenderTests.swift`

**Interfaces:**
- Consumes: `Patch` (`Tests/BakeRenderTests/Support/Patch.swift`), `ModulatorFixture`, the Task 2 editing API, `TestProject.add(_:_:modulated:)`.

- [ ] **Step 1: Write the tests**

```swift
import Foundation
import Testing
@testable import BakeGraph
@testable import BakeRender

struct ModulatorRenderTests {
    private let sourceAsset = AssetID(UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!)
    private let lfoSettings: [ParameterID: ParameterValue] = ["rate": .number(3), "shape": .choice("triangle")]

    /// Audio → Filters → Bake; returns the patch and the Audio and Filters IDs.
    private func base(in directory: URL) throws -> (Patch, audio: NodeID, filters: NodeID) {
        var patch = Patch()
        try patch.source(sourceAsset, channels: 2, frames: 24_000, in: directory)
        let audio = patch.graph.add(.audio, NodeCatalog.defaultParameters(for: .audio), asset: sourceAsset)
        let filters = patch.graph.add(.filters, NodeCatalog.defaultParameters(for: .filters), modulated: ["cutoff"])
        patch.wire(audio, "out", to: filters)
        patch.bake("main", from: filters)
        patch.graph.project.setTrim(-0.6, for: "cutoff", of: filters)
        return (patch, audio, filters)
    }

    @Test func anLFOModulatorRendersLikeTheWiredLFO() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let lfo = wired.0.graph.add(.lfo, NodeCatalog.defaultParameters(for: .lfo).merging(lfoSettings) { $1 })
        wired.0.wire(lfo, "out", to: wired.filters, NodeCatalog.modulationPinID(for: "cutoff"))

        var modulated = try base(in: directory)
        let definition = ModulatorFixture.lfo(in: &modulated.0.graph.project, parameters: lfoSettings)
        let modulator = try #require(modulated.0.graph.project.addModulator(definition: definition))
        try modulated.0.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: modulated.filters, parameter: "cutoff")

        let expected = try await wired.0.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let chunked = try await modulated.0.render(in: directory.appendingPathComponent("mod"), chunkFrames: 777)
        let whole = try await modulated.0.render(in: directory.appendingPathComponent("whole"), chunkFrames: 1 << 20)
        let samples = try #require(expected["main"])
        #expect(samples.count == 2 && samples[0].count == 24_000)
        #expect(chunked["main"] == samples)
        #expect(whole["main"] == samples)

        let dry = try await base(in: directory).0.render(in: directory.appendingPathComponent("dry"), chunkFrames: 777)
        #expect(dry["main"] != samples, "the modulation must actually move the sound")
    }

    @Test func aFollowerTapRendersLikeTheWiredFollower() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let follower = wired.0.graph.add(.envelopeFollower, NodeCatalog.defaultParameters(for: .envelopeFollower))
        wired.0.wire(wired.audio, "out", to: follower)
        wired.0.wire(follower, "out", to: wired.filters, NodeCatalog.modulationPinID(for: "cutoff"))

        var modulated = try base(in: directory)
        let definition = ModulatorFixture.follower(in: &modulated.0.graph.project)
        let modulator = try #require(modulated.0.graph.project.addModulator(definition: definition))
        try modulated.0.graph.project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: modulated.audio, pin: "out"))
        try modulated.0.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: modulated.filters, parameter: "cutoff")

        let expected = try await wired.0.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let actual = try await modulated.0.render(in: directory.appendingPathComponent("mod"), chunkFrames: 777)
        #expect(try #require(expected["main"]) == actual["main"])
    }
}
```

`Patch.render` goes through `RenderEngine.render` and decodes the Bake file, so the length and channel-count check (`samples.count == 2 && samples[0].count == 24_000`) covers the end-to-end requirement.

- [ ] **Step 2: Run**

Run: `swift test --package-path BakeCore --filter ModulatorRenderTests`
Expected: PASS. If the samples differ, **stop**. A mismatch means the flattened graph differs from the wired one; first compare the two flattened `edges` and node parameters. Never loosen the assertion.

- [ ] **Step 3: Commit**

```bash
git commit -m "test(BakeRender): modulators render like the same rig wired on the canvas" -- BakeCore/Tests/BakeRenderTests/ModulatorRenderTests.swift
```

---

### Task 5: Decision, verification, report, push

**Files:**
- Modify: `docs/v2/DECISIONS.md` (new `D-083` at the top, above D-082)
- Create: `reports/2026-12-19-claude-infra-modulators.md`

- [ ] **Step 1: DECISIONS entry**

```markdown
## D-083 — Modulators are custom nodes off the canvas; schema stays 12 (2026-12-19)

Decided with the owner; design in [specs](./specs/2026-12-19-modulators-design.md).

- **Model.** A modulator is a `.custom` node in `ProjectFile.modulators`, using a `CustomNodeDefinition` with `kind: .modulation`. Its assignments (`outK → target.mod.<param>`) and audio taps (`canvas out → inK`) are ordinary `Edge`s in `ProjectFile.modulationEdges`, never drawn. Trims stay on the target node; a pin has one source, wire or modulator.
- **Compile.** `CustomNodeFlattener` adds modulators and their edges to the graph before flattening, so they render exactly as the same rig wired on the canvas (proven bit for bit). `Scheduler` and `ParameterSignal` are untouched.
- **Schema 12, no bump.** Nothing shipped at 12, and the new fields decode as empty; documents without modulators save byte-for-byte as before. v1.0.0 already refuses schema-12 files.
```

- [ ] **Step 2: Full verification**

Run: `./Tools/verify-branch.sh` (from the worktree root). It must print GREEN. If it doesn't, fix the problem and re-run. Don't write the report around a failure.

- [ ] **Step 3: Commit the decision, push, then write the report**

```bash
git commit -m "docs(v2): D-083 modulators are custom nodes off the canvas" -- docs/v2/DECISIONS.md
git ls-remote --heads origin claude/infra-modulators   # must be empty (never pushed) before the first push
git push -u origin claude/infra-modulators
```

Write `reports/2026-12-19-claude-infra-modulators.md` in the same shape as `reports/2026-12-19-claude-schema-11.md`:
- What landed (a commit table)
- Proof: the verbatim outputs from AGENTS.md §9 and the full verify-script output
- **Infrastructure Requests:**
  - `UpstreamFingerprints` has to include modulators.
  - `CompileFailure.Inside` for modulators.
- **Open Questions:** grouping or ungrouping a target drops its assignment rather than remapping it.
