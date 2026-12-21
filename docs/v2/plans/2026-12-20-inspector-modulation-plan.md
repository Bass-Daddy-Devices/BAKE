# Modulation from the Inspector Implementation Plan (V2 Phase 2, slice 2c)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Modulate any control from its Inspector row, with no wires and no card pins: create or pick a modulator, trim it, unlink it, and inspect, rename or delete the modulator.

**Architecture:**
- The model work comes first, as three `infra(BakeGraph)` commits, each with its own tests: quick modulators and lookups, `setParameter` on modulators, and fingerprints.
- `BakeCanvas` then gains two things: a row-state value (`ModulationRow.source`) with `CanvasModel.inspectedModulator`, and the Inspector views built on top of them.

**Tech Stack:** Swift 6, SwiftUI (macOS 26), Swift Testing, XCUITest.

**Spec:** `docs/v2/specs/2026-12-20-inspector-modulation-design.md`

## Global Constraints

- **Scoped permission:** the approved spec covers these files.
  - `BakeGraph/Editing/ModulatorEditing.swift`
  - `BakeGraph/Editing/GraphEditing.swift` (`setParameter` only)
  - `BakeGraph/Editing/UpstreamFingerprints.swift`
  - `BakeCanvas/Model/CanvasModel.swift`
  - `BakeCanvas/Model/InspectorSections.swift`
  - `BakeCanvas/Views/InspectorView.swift`
- **No schema, document-format, compiler or rendering changes.** A project without modulators renders and fingerprints exactly as before.
- **Commands:**
  - SwiftPM: `--scratch-path /tmp/bake-inspector-modulation`
  - App: `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-inspector-modulation …`
- **Commits:** list explicit paths in both `git add` and `git commit`, and end the message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **One undo step:** every user action is one `$project.edit { … }`.
- **New identifiers:**
  - `addModulation.<param>`, `modulator.<param>`, `trim.<param>`, `unlink.<param>`, `removePin.<param>`
  - `inspectorBack`, `modulatorName`, `deleteModulator`
  - target rows: `target.<param>`
- **Inside a custom node** (`model.isEditingInside`), the canvas binding is the definition being edited, which has no modulators. There, **+ Mod** offers only **Wire on Canvas**. This is a gap the spec didn't cover; report it.
- **UI tests:** they take over the owner's screen. Tell the owner before running them.

---

### Task 1: Quick modulators and lookups (`infra(BakeGraph)`)

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Editing/ModulatorEditing.swift`
- Create: `BakeCore/Tests/BakeGraphTests/QuickModulatorTests.swift`

**Interfaces:**
- Produces:
  - `static var quickModulatorKinds: [NodeKind]`
  - `mutating func addQuickModulator(_ kind: NodeKind) -> NodeID?`
  - `mutating func renameModulator(_ id: NodeID, to name: String)`
  - `func modulatorTargets(of id: NodeID) -> [ModulatorTarget]`, where `public struct ModulatorTarget: Hashable, Sendable { target: NodeID; parameter: ParameterID; output: PinID }`. It's a named struct instead of the spec's tuple, so tests can compare it and `ForEach` can identify it.
  - `func modulator(driving target: NodeID, parameter: ParameterID) -> PinRef?`

- [ ] **Step 1: Write the failing tests.**

```swift
import Testing
@testable import BakeGraph

struct QuickModulatorTests {
    private let origin = CanvasPoint(x: 0, y: 0)

    @Test func onlySourcesThatNeedNoInputQualify() {
        let kinds = ProjectFile.quickModulatorKinds
        #expect(kinds.contains(.lfo) && kinds.contains(.random) && kinds.contains(.macro))
        #expect(!kinds.contains(.envelopeFollower), "a follower needs audio")
        #expect(!kinds.contains(.filters))
        #expect(kinds.allSatisfy { NodeCategory.modulation.kinds.contains($0) })
    }

    @Test func aQuickLFOExposesItsControlsAndIsNumbered() throws {
        var project = ProjectFile()
        let first = try #require(project.addQuickModulator(.lfo))
        let second = try #require(project.addQuickModulator(.lfo))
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
        let id = try #require(project.addQuickModulator(.macro))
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
        let id = try #require(project.addQuickModulator(.random))
        project.renameModulator(id, to: "Wobble")
        project.renameModulator(id, to: "   ")
        #expect(project.modulator(id).flatMap { project.definition(of: $0) }?.name == "Wobble")
    }

    @Test func targetsAndDriversFollowTheAssignments() throws {
        var project = ProjectFile()
        let id = try #require(project.addQuickModulator(.lfo))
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
}
```

- [ ] **Step 2: Run them; they must fail to compile.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter QuickModulatorTests`
  - Expected: "type 'ProjectFile' has no member 'quickModulatorKinds'".
  - The `#require(project.addQuickModulator(.lfo))` calls are compile errors too, because `#require` can't wrap a mutating call. Step 3 fixes that.

- [ ] **Step 3: Assign mutating results before `#require`.** In the tests, change each `try #require(project.addQuickModulator(X))` to:

```swift
let added = project.addQuickModulator(X)
let id = try #require(added)
```

Use names that don't collide, such as `firstAdded`/`secondAdded` in the numbering test.

- [ ] **Step 4: Implement.** Append to the `ProjectFile` extension in `ModulatorEditing.swift`, and add `ModulatorTarget` above the extension:

```swift
/// One control a modulator drives.
public struct ModulatorTarget: Hashable, Sendable {
    public let target: NodeID
    public let parameter: ParameterID
    public let output: PinID

    public init(target: NodeID, parameter: ParameterID, output: PinID) {
        self.target = target
        self.parameter = parameter
        self.output = output
    }
}
```

```swift
    /// Modulation sources that work alone: a control output and no input they need. The rest
    /// (followers, Envelope) wait for audio taps in the Studio.
    public static var quickModulatorKinds: [NodeKind] {
        NodeCategory.modulation.kinds.filter { kind in
            let pins = NodeCatalog.definition(for: kind).pins
            return pins.contains { $0.direction == .output && $0.signal == .control }
                && !pins.contains { $0.direction == .input && $0.isRequired }
        }
    }

    /// A modulator holding one `kind` with its controls on the modulator, named "<Title> <n>".
    /// Nil for kinds that aren't in `quickModulatorKinds`.
    @discardableResult
    public mutating func addQuickModulator(_ kind: NodeKind) -> NodeID? {
        guard Self.quickModulatorKinds.contains(kind),
              let output = NodeCatalog.definition(for: kind).pins.first(where: { $0.direction == .output && $0.signal == .control })
        else { return nil }
        let promotable = ProjectFile.canPromote(kind)
            ? NodeCatalog.definition(for: kind).parameters.filter { $0.role != .hidden }.map(\.id) : []
        let source = Node(kind: kind, parameters: NodeCatalog.defaultParameters(for: kind),
                          promoted: promotable.isEmpty ? nil : promotable)
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out")])
        let title = kind.title
        let taken = customNodes.filter { $0.kind == .modulation && $0.name.hasPrefix(title + " ") }.count
        let definition = CustomNodeDefinition(
            name: "\(title) \(taken + 1)", kind: .modulation, nodes: [source, outputs],
            edges: [Edge(from: PinRef(node: source.id, pin: output.id), to: PinRef(node: outputs.id, pin: "out1"))]
        )
        customNodes.append(definition)
        return addModulator(definition: definition.id)
    }

    /// Renames a modulator (its own definition). Blank names are ignored.
    public mutating func renameModulator(_ id: NodeID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let definition = modulator(id)?.customDefinition,
              let index = customNodes.firstIndex(where: { $0.id == definition }) else { return }
        customNodes[index].name = trimmed
    }

    /// The controls a modulator drives, in assignment order. Taps aren't included.
    public func modulatorTargets(of id: NodeID) -> [ModulatorTarget] {
        modulationEdges.compactMap { edge in
            guard edge.from.node == id, let parameter = NodeCatalog.parameter(forModulationPin: edge.to.pin) else { return nil }
            return ModulatorTarget(target: edge.to.node, parameter: parameter, output: edge.from.pin)
        }
    }

    /// The modulator output driving a canvas node's control, if one does.
    public func modulator(driving target: NodeID, parameter: ParameterID) -> PinRef? {
        modulationEdge(into: PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter)))?.from
    }
```

  - If `CustomNodeDefinition.name` is `let`, stop: changing the model's mutability is outside this spec. Report it as an Infrastructure Request.
  - If `kind.title` isn't visible from `BakeGraph`, use the `NodeKindTitle.swift` property.

- [ ] **Step 5: Run.**
  - Run `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter "QuickModulatorTests|Modulator"`. Expected: all pass.
- [ ] **Step 6: Commit.** `infra(BakeGraph): quick modulators, rename, and target lookups`, with the two paths.

---

### Task 2: Editing a modulator's controls (`infra(BakeGraph)`), proven by a render

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Editing/GraphEditing.swift` (`setParameter`, about line 101)
- Modify: `BakeCore/Tests/BakeGraphTests/QuickModulatorTests.swift`
- Modify: `BakeCore/Tests/BakeRenderTests/ModulatorRenderTests.swift`

**Interfaces:**
- Consumes: `addQuickModulator` (Task 1).
- Produces: `setParameter(_:of:to:)` also edits modulators.

- [ ] **Step 1: Write the failing tests.** Add to `QuickModulatorTests`:

```swift
    @Test func setParameterEditsAModulatorsControl() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.lfo)
        let id = try #require(added)
        let lfo = try #require(project.modulator(id).flatMap { project.definition(of: $0) }?.nodes.first { $0.kind == .lfo })
        let rate = CustomNodeDefinition.promotedParameter("rate", of: lfo.id)
        project.setParameter(rate, of: id, to: .number(3))
        #expect(project.modulator(id)?.parameters[rate] == .number(3))
    }
```

Add to `ModulatorRenderTests`:

```swift
    @Test func aQuickLFORendersLikeTheWiredLFO() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let lfo = wired.patch.graph.add(.lfo, NodeCatalog.defaultParameters(for: .lfo).merging(lfoSettings) { $1 })
        wired.patch.wire(lfo, "out", to: wired.filters, cutoff)

        var quick = try base(in: directory)
        let added = quick.patch.graph.project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        let inner = try #require(quick.patch.graph.project.modulator(modulator)
            .flatMap { quick.patch.graph.project.definition(of: $0) }?.nodes.first { $0.kind == .lfo })
        for (parameter, value) in lfoSettings {
            quick.patch.graph.project.setParameter(CustomNodeDefinition.promotedParameter(parameter, of: inner.id), of: modulator, to: value)
        }
        try quick.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: quick.filters, parameter: "cutoff")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let actual = try await quick.patch.render(in: directory.appendingPathComponent("quick"), chunkFrames: 777)
        #expect(actual["main"] == expected["main"])
    }
```

- [ ] **Step 2: Run them; they must fail.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter "setParameterEditsAModulatorsControl|aQuickLFORendersLikeTheWiredLFO"`
  - Expected: both fail. The parameter stays `nil`, and the quick LFO keeps its default rate and shape, so the render differs.

- [ ] **Step 3: Implement.** Replace `setParameter` in `GraphEditing.swift`:

```swift
    public mutating func setParameter(_ parameter: ParameterID, of node: NodeID, to value: ParameterValue) {
        if let index = index(of: node) {
            guard let definition = NodeCatalog.parameter(parameter, of: nodes[index], in: self),
                  let resolved = NodeCatalog.resolve(value, for: definition) else { return }
            nodes[index].parameters[parameter] = resolved
            normalizePins(of: [node])
        } else if let index = modulators.firstIndex(where: { $0.id == node }) {
            // A modulator (V2): edited like a custom node's control; it has no canvas pins to normalise.
            guard let definition = NodeCatalog.parameter(parameter, of: modulators[index], in: self),
                  let resolved = NodeCatalog.resolve(value, for: definition) else { return }
            modulators[index].parameters[parameter] = resolved
        }
    }
```

- [ ] **Step 4: Run** `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter "QuickModulatorTests|ModulatorRenderTests|GraphEditing"`. Expected: all pass.
- [ ] **Step 5: Commit.** `infra(BakeGraph): setParameter edits modulators`, with the three paths.

---

### Task 3: Fingerprints include modulators (`infra(BakeGraph)`)

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Editing/UpstreamFingerprints.swift`
- Modify: `BakeCore/Tests/BakeGraphTests/UpstreamFingerprintsTests.swift`

- [ ] **Step 1: Write the failing tests.** Add to `UpstreamFingerprintsTests`:

```swift
    /// Filters driven by a quick LFO modulator, and an untouched Print downstream of nothing.
    private func modulatedFilters() throws -> (ProjectFile, NodeID, NodeID) {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        let added = project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        return (project, filters, modulator)
    }

    @Test func editingAModulatorMakesItsTargetsStale() throws {
        var (project, filters, modulator) = try modulatedFilters()
        let before = project.upstreamFingerprints()
        let control = try #require(project.modulator(modulator).flatMap { NodeCatalog.parameters(of: $0, in: project).first })
        project.setParameter(control.id, of: modulator, to: control.defaultValue == .number(1) ? .number(2) : .number(1))
        #expect(project.upstreamFingerprints()[filters] != before[filters])
    }

    @Test func reassigningOrTrimmingMakesTheTargetStale() throws {
        var (project, filters, modulator) = try modulatedFilters()
        let before = project.upstreamFingerprints()
        project.unlink(target: filters, parameter: "cutoff")
        #expect(project.upstreamFingerprints()[filters] != before[filters])
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        #expect(project.upstreamFingerprints()[filters] == before[filters])
        project.setTrim(-0.5, for: "cutoff", of: filters)
        #expect(project.upstreamFingerprints()[filters] != before[filters])
    }

    @Test func anUnassignedModulatorChangesNoFingerprint() {
        var chain = Chain()
        let before = chain.project.upstreamFingerprints()
        chain.project.addQuickModulator(.lfo)
        #expect(chain.project.upstreamFingerprints() == before)
    }
```

  - If `ParameterDefinition` has no `defaultValue` member, use the name the catalog uses (check `NodeDefinition.swift`). Pick any value different from the control's current resolved value.
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter UpstreamFingerprintsTests`
  - Expected: `editingAModulatorMakesItsTargetsStale` and the unlink expectation fail. The trim expectation already passes, because the trim lives on the node.

- [ ] **Step 2: Implement.** In `upstreamFingerprints()`:
  - Build `byID` from `nodes + modulators`.
  - Build `feeders` from `edges + modulationEdges`.
  - Hash each `edge in edges + modulationEdges where cone.contains(edge.to.node)`.
  - Keep `for node in nodes` as the outer loop, so results are for canvas nodes only.
  - Update the doc comment: "…every node feeding it (directly or not, modulators included)…".

- [ ] **Step 3: Run** `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter "BakeGraphTests"`. Expected: all pass.
- [ ] **Step 4: Commit.** `infra(BakeGraph): fingerprints follow modulators`, with the two paths.

---

### Task 4: Row state and `inspectedModulator` (`BakeCanvas`)

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Model/InspectorSections.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Model/CanvasModel.swift`
- Modify: `BakeCore/Tests/BakeCanvasTests/InspectorSectionsTests.swift`

**Interfaces:**
- Produces:
  - `InspectorSections.ModulationSource` (`.none`, `.modulator(NodeID, name: String)`, `.canvasWire`) and `ModulationRow.source`
  - `CanvasModel.inspectedModulator: NodeID?`, cleared when the selection changes

- [ ] **Step 1: Write the failing tests.** Add to `InspectorSectionsTests`:

```swift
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

    @MainActor @Test func changingTheSelectionLeavesTheModulatorView() {
        let model = CanvasModel()
        model.inspectedModulator = NodeID()
        model.select(NodeID(), extending: false)
        #expect(model.inspectedModulator == nil)
    }
```

  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter InspectorSectionsTests`
  - Expected: fails to compile ("has no member 'source'").

- [ ] **Step 2: Implement `InspectorSections`.**

```swift
    /// Where a control's modulation comes from.
    public enum ModulationSource: Equatable, Sendable {
        /// Not modulated, or ticked with nothing connected.
        case none
        case modulator(NodeID, name: String)
        /// A V1 wire on the canvas.
        case canvasWire
    }
```

Add `public let source: ModulationSource` to `ModulationRow`, and build the rows with:

```swift
        modulation = visible.filter(\.isModulatable).map { parameter in
            let pin = PinRef(node: node.id, pin: NodeCatalog.modulationPinID(for: parameter.id))
            let source: ModulationSource = if let driver = project.modulator(driving: node.id, parameter: parameter.id) {
                .modulator(driver.node, name: project.modulator(driver.node).flatMap { project.definition(of: $0) }?.name ?? "Modulator")
            } else if project.edge(into: pin) != nil {
                .canvasWire
            } else {
                .none
            }
            return ModulationRow(parameter: parameter, isModulated: node.modulated.contains(parameter.id), source: source)
        }
```

- [ ] **Step 3: Implement `CanvasModel`.**
  - Change the selection to:
    ```swift
    public private(set) var selection: Set<NodeID> = [] {
        didSet { if selection != oldValue { inspectedModulator = nil } }
    }
    ```
  - Add next to it:
    ```swift
    /// The modulator the Inspector shows instead of the selection (V2); nil shows the selection.
    public var inspectedModulator: NodeID?
    ```

- [ ] **Step 4: Run** `swift test --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation --filter BakeCanvasTests`. Expected: all pass.
- [ ] **Step 5: Commit.** `feat(BakeCanvas): modulation rows know their source; inspected modulator`, with the three paths.

---

### Task 5: The Inspector's modulation rows and modulator view

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Views/InspectorView.swift`

**Interfaces:**
- Consumes everything from Tasks 1–4.

- [ ] **Step 1: Replace `modulationSection`** with rows that follow `row.source`. Add these helpers to `InspectorView`:

```swift
    /// The modulation row for one control: + Mod, or who drives it with its Trim and unlink.
    @ViewBuilder
    private func modulationSection(_ rows: [InspectorSections.ModulationRow], node: Node) -> some View {
        Text("Modulation").font(.caption).foregroundStyle(.secondary)
        if rows.isEmpty {
            Text("Nothing to modulate").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(rows, id: \.parameter.id) { row in
            HStack(spacing: 6) {
                Text(row.parameter.name).font(.caption)
                Spacer()
                switch row.source {
                case .none:
                    if row.isModulated {
                        Button("Remove Pin", systemImage: "minus.circle") {
                            $project.edit { $0.setModulated(row.parameter.id, of: node.id, false) }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help("Take the empty modulation pin off the card")
                        .accessibilityIdentifier("removePin.\(row.parameter.id)")
                    }
                    addModulationMenu(for: row.parameter.id, of: node)
                case .modulator(let id, let name):
                    Button(name) { model.inspectedModulator = id }
                        .buttonStyle(.link).font(.caption)
                        .accessibilityIdentifier("modulator.\(row.parameter.id)")
                    Button("Unlink", systemImage: "xmark.circle") {
                        // Unticking also removes the modulator's edge, and leaves no empty pin.
                        $project.edit { $0.setModulated(row.parameter.id, of: node.id, false) }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .accessibilityIdentifier("unlink.\(row.parameter.id)")
                case .canvasWire:
                    Text("From canvas wire").font(.caption).foregroundStyle(.secondary)
                }
            }
            if row.source != .none {
                trimSlider(row.parameter.id, of: node)
            }
        }
    }

    /// The + Mod menu: an existing modulator, a new one, or a pin for a canvas wire (V1).
    private func addModulationMenu(for parameter: ParameterID, of node: Node) -> some View {
        Menu("Add Modulation", systemImage: "plus") {
            if !model.isEditingInside {
                ForEach(project.modulators, id: \.id) { modulator in
                    let name = project.definition(of: modulator)?.name ?? "Modulator"
                    let outputs = NodeCatalog.pins(of: modulator, in: project).filter { $0.direction == .output }
                    ForEach(outputs, id: \.id) { output in
                        Button(outputs.count == 1 ? name : "\(name) › \(NodeCatalog.label(of: output.id, on: modulator, in: project))") {
                            $project.edit { try? $0.assign(PinRef(node: modulator.id, pin: output.id), to: node.id, parameter: parameter) }
                        }
                    }
                }
                Menu("New Modulator") {
                    ForEach(ProjectFile.quickModulatorKinds, id: \.self) { kind in
                        Button(kind.title) {
                            $project.edit { project in
                                guard let modulator = project.addQuickModulator(kind) else { return }
                                try? project.assign(PinRef(node: modulator, pin: "out1"), to: node.id, parameter: parameter)
                            }
                        }
                        .accessibilityIdentifier("newModulator.\(kind.rawValue)")
                    }
                }
                Divider()
            }
            Button("Wire on Canvas") { $project.edit { $0.setModulated(parameter, of: node.id, true) } }
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Modulate this control")
        .accessibilityIdentifier("addModulation.\(parameter)")
    }

    /// −1…+1, previewed while dragging and written once on release (one undo step), like the old knob.
    private func trimSlider(_ parameter: ParameterID, of node: Node) -> some View {
        HStack(spacing: 6) {
            Text("Trim").font(.caption2).foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { node.modulationTrims[parameter] ?? 1 },
                               set: { model.previewTrim($0, for: parameter, of: node.id) }),
                in: -1...1,
                onEditingChanged: { editing in if !editing { $project.edit { model.commitTrim(in: &$0) } } }
            )
            .controlSize(.mini)
            .accessibilityLabel("Trim")
            .accessibilityValue(String(format: "%.2f", node.modulationTrims[parameter] ?? 1))
            .accessibilityIdentifier("trim.\(parameter)")
        }
    }
```

- [ ] **Step 2: The modulator view.**
  - In `body`, choose what to show:
    ```swift
    let shown = model.displayed(project)
    if let id = model.inspectedModulator, let modulator = shown.modulator(id) {
        modulatorView(modulator, in: shown)
    } else if let node { …existing… } else { …placeholder… }
    ```
  - Wrap the modulator view in the same `ScrollView`/`VStack`/padding.
  - Add:

```swift
    @ViewBuilder
    private func modulatorView(_ modulator: Node, in shown: ProjectFile) -> some View {
        let sections = InspectorSections(node: modulator, in: shown)
        let values = NodeCatalog.resolvedParameters(of: modulator, in: shown)
        Button("Back", systemImage: "chevron.left") { model.inspectedModulator = nil }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("inspectorBack")
        ModulatorNameField(name: sections.title) { name in $project.edit { $0.renameModulator(modulator.id, to: name) } }
        Text("Controls").font(.caption).foregroundStyle(.secondary)
        ForEach(sections.parameters, id: \.parameter.id) { row in
            ParameterControl(parameter: row.parameter, value: values[row.parameter.id], node: modulator.id, project: $project, model: model)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("row.\(row.parameter.id)")
        }
        Divider()
        Text("Targets").font(.caption).foregroundStyle(.secondary)
        let targets = shown.modulatorTargets(of: modulator.id)
        if targets.isEmpty {
            Text("Not driving anything").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(targets, id: \.self) { target in
            if let node = shown.node(target.target) {
                let card = shown.definition(of: node)?.name ?? node.kind.title
                let control = NodeCatalog.parameter(target.parameter, of: node, in: shown)?.name ?? target.parameter
                HStack {
                    Text("\(card) › \(control)").font(.caption)
                    Spacer()
                    Button("Unlink", systemImage: "xmark.circle") {
                        $project.edit { $0.setModulated(target.parameter, of: target.target, false) }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .accessibilityIdentifier("unlink.\(target.parameter)")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("target.\(target.parameter)")
                trimSlider(target.parameter, of: node)
            }
        }
        Divider()
        Button("Delete Modulator", systemImage: "trash", role: .destructive) {
            $project.edit { project in
                for target in project.modulatorTargets(of: modulator.id) {
                    project.setModulated(target.parameter, of: target.target, false)
                }
                project.removeModulator(modulator.id)
            }
            model.inspectedModulator = nil
        }
        .accessibilityIdentifier("deleteModulator")
    }
```

  - Unlink calls `setModulated(false)` alone: it already removes the modulation edge into the spawned pin and unticks the control, which is the spec's `unlink` followed by `setModulated(false)` in one call.

  - Add the name field as a private view at the end of the file:

```swift
/// A modulator's name: edited in place, written on Return or when focus leaves.
private struct ModulatorNameField: View {
    let name: String
    let onCommit: (String) -> Void
    @State private var draft = ""

    var body: some View {
        TextField("Name", text: $draft)
            .font(.headline)
            .textFieldStyle(.plain)
            .onAppear { draft = name }
            .onChange(of: name) { draft = name }
            .onSubmit { if draft != name { onCommit(draft) } }
            .accessibilityIdentifier("modulatorName")
    }
}
```

- [ ] **Step 3: Build and test.**
  - Run `swift build --package-path BakeCore --scratch-path /tmp/bake-inspector-modulation`. Expected: no new warnings in `InspectorView.swift`.
  - Run `swift test … --filter "BakeCanvasTests|BakeGraphTests"`. Expected: all pass.
  - Build the app with `xcodebuild … build`. Expected: BUILD SUCCEEDED.
- [ ] **Step 4: Commit.** `feat(BakeCanvas): modulate from the Inspector; modulator view`, with the one path.

---

### Task 6: UI tests

**Files:**
- Modify: `BAKE/BAKEUITests/CanvasUITests.swift`

- [ ] **Step 1: The two tick-based tests now use + Mod.** In `testTickingAParameterSpawnsAPinAndUndoRemovesIt` and `testTickingAParameterShowsItsModulationLane`, replace the `modulate.cutoff` checkbox lookup and click with:

```swift
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let add = inspector.descendants(matching: .any)["addModulation.cutoff"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 2))
        add.click()
        app.menuItems["Wire on Canvas"].firstMatch.click()
```

  - Delete the checkbox `value` assertion.
  - The pin and lane assertions stay as they are. Wire on Canvas ticks the control, so the pin and lane appear just as the checkbox made them.

- [ ] **Step 2: New test.**

```swift
    /// V2 (2c): modulate from the Inspector with no wire. New LFO, Trim, its own Rate, unlink, undo.
    @MainActor
    func testModulatingFromTheInspector() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let add = inspector.descendants(matching: .any)["addModulation.cutoff"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 2))
        add.click()
        app.menuItems["New Modulator"].firstMatch.hover()
        let lfo = app.menuItems["LFO"].firstMatch
        XCTAssertTrue(lfo.waitForExistence(timeout: 2))
        lfo.click()

        let source = inspector.buttons["modulator.cutoff"]
        XCTAssertTrue(source.waitForExistence(timeout: 2), "Cutoff doesn't name its modulator")
        XCTAssertEqual(source.label, "LFO 1")
        XCTAssertTrue(inspector.sliders["trim.cutoff"].exists, "no Trim slider")
        XCTAssertFalse(app.descendants(matching: .any)["pin.mod.cutoff"].exists, "a modulator-driven pin showed on the card")

        source.click()
        let name = inspector.textFields["modulatorName"]
        XCTAssertTrue(name.waitForExistence(timeout: 2), "the modulator view didn't open")
        let rate = inspector.sliders["Rate"].firstMatch
        XCTAssertTrue(rate.exists)
        let before = rate.value as? String
        rate.adjust(toNormalizedSliderPosition: 0.9)
        XCTAssertNotEqual(rate.value as? String, before, "Rate didn't change")
        XCTAssertTrue(inspector.descendants(matching: .any)["target.cutoff"].exists, "Targets doesn't list Cutoff")
        inspector.buttons["inspectorBack"].click()

        XCTAssertTrue(source.waitForExistence(timeout: 2))
        inspector.buttons["unlink.cutoff"].click()
        XCTAssertTrue(source.waitForNonExistence(timeout: 2), "unlink left the modulator on Cutoff")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(source.waitForExistence(timeout: 2), "undo didn't restore the modulator")
    }
```

- [ ] **Step 3: Run.**
  - Tell the owner first, because these tests take over the screen.
  - Run: `xcodebuild test … -derivedDataPath /tmp/bake-dd-claude-inspector-modulation -only-testing:BAKEUITests/CanvasUITests`
  - Expected: 14 tests, 0 failures.
  - If a SwiftUI `Menu` inside the Inspector isn't found as `addModulation.cutoff` with `descendants(matching: .any)`, try `inspector.menuButtons[...]`. Change the test, not the app, and note it in the report.
- [ ] **Step 4: Commit.** `test(BAKEUITests): modulate from the Inspector`, with the one path.

---

### Task 7: Verify, push, report

- [ ] Run `git fetch origin`, then `git ls-remote --heads origin claude/inspector-modulation`. It must be empty.
- [ ] Ask the owner, then `git push -u origin claude/inspector-modulation`.
- [ ] Run `./Tools/verify-branch.sh > /tmp/inspector-modulation-verify.log 2>&1`. It must print GREEN.
- [ ] Write the report to `reports/2026-12-20-claude-inspector-modulation.md` in the main checkout, in the format of the 2b report, with the complete verify output.
  - Open Questions must include: no **+ Mod** modulators while editing inside a custom node; grouping still drops modulator assignments.
