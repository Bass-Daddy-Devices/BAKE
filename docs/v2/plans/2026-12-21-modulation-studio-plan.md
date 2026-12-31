# Modulation Studio Implementation Plan (V2 Phase 2, slice 2e-1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Edit a modulator's rig in place, give it several outputs, choose which output a Dock drag carries, and add Sample & Hold, Math, Logic and Quantizer to New Modulator.

**Architecture:**
- The Studio reuses Edit Inside's canvas swap: `editing` is set to the modulator's definition, and the canvas binding goes through `inside` and `storeInside`.
- `storeInside` also prunes the modulators' edges, so removing an output cleans up everywhere.
- The chosen output is view state in `CanvasModel`. It travels in the drag payload as `#<pin>`.

**Tech Stack:** Swift 6, SwiftUI (macOS 26), Swift Testing, XCUITest.

**Spec:** `docs/v2/specs/2026-12-21-modulation-studio-design.md` (main checkout, uncommitted)

## Global Constraints

- **Where things go:** worktree `.worktrees/modulation-studio`, branch `claude/modulation-studio`. Commit code only. This plan, the spec and the report stay uncommitted in the main checkout.
- **Commits:** list explicit paths in both `git add` and `git commit -F - <paths>`. End each message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **BakeGraph:** `Editing/*` is protected infra, and this spec is the scoped permission for it. BakeGraph changes land as `infra:` commits with their own tests, before any canvas code.
- **BakeCanvas:** depends on BakeGraph only.
- **Undo:** every user edit is one `$project.edit` (one undo step).
- **Builds and tests:** use `--scratch-path /tmp/bake-modstudio` for SwiftPM, and `-derivedDataPath /tmp/bake-dd-claude-modstudio` for xcodebuild.
- **Sound:** saved sound must not change. The existing `ModulatorRenderTests` and `ModulationGoldenTests` must stay green.

Run all commands from `.worktrees/modulation-studio/BakeCore` unless a step says otherwise.

---

### Task 1: `storeInside` prunes the modulators' edges (`infra:`)

**Files:**
- Modify: `Sources/BakeGraph/Editing/CustomNodeEditing.swift` (`storeInside`, about line 147)
- Test: `Tests/BakeGraphTests/ModulatorEditingTests.swift`

**Interfaces:**
- Produces: `storeInside(_:into:)` drops every `modulationEdges` entry whose modulator end (an instance of `definition` in `modulators`) names a pin it no longer has. For each dropped assignment it calls `setModulated(param, of: target, false)`.

- [ ] **Step 1: Write the failing tests** (append inside `ModulatorEditingTests`):

```swift
    /// A Wobble with a second output (`out2`, also from the LFO) driving two Filters' Cutoffs, one per output.
    private func twoOutputRig() throws -> (project: ProjectFile, definition: UUID, modulator: NodeID, first: NodeID, second: NodeID) {
        var project = ProjectFile()
        let definition = ModulatorFixture.lfo(in: &project)
        let index = try #require(project.customNodes.firstIndex { $0.id == definition })
        let lfo = try #require(project.customNodes[index].nodes.first { $0.kind == .lfo })
        let card = try #require(project.customNodes[index].outputCard)
        let cardIndex = try #require(project.customNodes[index].nodes.firstIndex { $0.id == card.id })
        project.customNodes[index].nodes[cardIndex].ports?.append(CustomPort(id: "out2", name: "Out 2"))
        project.customNodes[index].edges.append(Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: card.id, pin: "out2")))
        let added = project.addModulator(definition: definition)
        let modulator = try #require(added)
        let first = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        let second = project.addNode(.filters, at: CanvasPoint(x: 300, y: 0))
        try project.assign(PinRef(node: modulator, pin: "out1"), to: first, parameter: "cutoff")
        try project.assign(PinRef(node: modulator, pin: "out2"), to: second, parameter: "cutoff")
        return (project, definition, modulator, first, second)
    }

    @Test func removingAnOutputInsideDropsItsAssignmentsAndUnticks() throws {
        var (project, definition, modulator, first, second) = try twoOutputRig()
        var inner = try #require(project.inside(definition))
        let card = try #require(inner.nodes.first { $0.kind == .customOutput })
        inner.removePort("out2", of: card.id)
        project.storeInside(inner, into: definition)
        #expect(project.modulationEdges == [Edge(from: PinRef(node: modulator, pin: "out1"), to: PinRef(node: first, pin: cutoff))])
        #expect(project.node(first)?.modulated == ["cutoff"])
        #expect(project.node(second)?.modulated.isEmpty == true, "an empty Cutoff pin was left on the card")
    }

    @Test func editingInsideKeepsAssignmentsFromOutputsThatRemain() throws {
        var (project, definition, _, _, _) = try twoOutputRig()
        let before = project.modulationEdges
        let inner = try #require(project.inside(definition))
        project.storeInside(inner, into: definition)
        #expect(project.modulationEdges == before)
    }
```

(If `Node.modulated` is not a collection with `isEmpty`, check `Node` in `Model/Node.swift` and compare with `[]` the way the existing test `assigningTicksTheParameterAndAddsAHiddenEdge` does.)

- [ ] **Step 2: Run them and check they fail**

`swift test --package-path . --scratch-path /tmp/bake-modstudio --filter ModulatorEditingTests`
Expected: `removingAnOutputInside…` FAILS because the `out2` edge is still present. `editingInsideKeeps…` passes.

- [ ] **Step 3: Implement.** In `storeInside`, after the existing `edges.removeAll { stale.contains($0) }`, add:

```swift
        // A modulator's wires are its assignments and taps: drop those on pins it no longer has, and
        // untick each dropped assignment's control so no empty pin is left on its card.
        let rigs = modulators.filter { $0.customDefinition == definition }
        let pinsByRig = Dictionary(uniqueKeysWithValues: rigs.map { ($0.id, Set(NodeCatalog.pins(of: $0, in: self).map(\.id))) })
        let lost = modulationEdges.filter { edge in
            if let pins = pinsByRig[edge.from.node] { return !pins.contains(edge.from.pin) }
            if let pins = pinsByRig[edge.to.node] { return !pins.contains(edge.to.pin) }
            return false
        }
        for edge in lost where pinsByRig[edge.from.node] != nil {
            if let parameter = NodeCatalog.parameter(forModulationPin: edge.to.pin) {
                setModulated(parameter, of: edge.to.node, false)
            }
        }
        modulationEdges.removeAll { lost.contains($0) }
```

Also extend the doc comment: "…are dropped, and so are a modulator's assignments and taps from pins it lost (its targets unticked)."

- [ ] **Step 4: Run the tests and check they pass**

`swift test --package-path . --scratch-path /tmp/bake-modstudio --filter "ModulatorEditingTests|CustomNode"`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/BakeGraph/Editing/CustomNodeEditing.swift Tests/BakeGraphTests/ModulatorEditingTests.swift
git commit -F - Sources/BakeGraph/Editing/CustomNodeEditing.swift Tests/BakeGraphTests/ModulatorEditingTests.swift <<'EOF'
infra: storeInside drops a modulator's edges on removed pins

Removing an output inside a modulator's rig drops its assignments and
unticks their targets, so no empty mod pins are left on cards.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
```

---

### Task 2: the new kinds in New Modulator (`infra:`)

**Files:**
- Modify: `Sources/BakeGraph/Editing/ModulatorEditing.swift` (`quickModulatorKinds`, about line 87)
- Test: `Tests/BakeGraphTests/QuickModulatorTests.swift`

**Interfaces:**
- Produces:
  - `ProjectFile.quickModulatorKinds == [.lfo, .random, .macro, .clock, .sampleAndHold, .math, .logic, .quantizer]`
  - `ProjectFile.needsInput(_ kind: NodeKind) -> Bool` (static), true for the last four

- [ ] **Step 1: Update and add the tests.** Change the expectation in `quickKindsAreTheRealSources` (rename it `quickKindsAreTheSourcesAndProcessors`) to the eight-kind list, in order. Then add:

```swift
    @Test func aQuickSampleAndHoldHasOneOutputAndItsControls() throws {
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
```

(Check `NodeKind.sampleAndHold.title` in `NodeKindTitle.swift`. If it isn't "Sample & Hold", expect `"\(NodeKind.sampleAndHold.title) 1"` instead.)

- [ ] **Step 2: Run them and check they fail**

`swift test --package-path . --scratch-path /tmp/bake-modstudio --filter QuickModulatorTests`
Expected: FAIL. The list has 4 kinds, and `needsInput` doesn't exist yet.

- [ ] **Step 3: Implement.** Replace the declaration and its comment:

```swift
    /// What New Modulator offers (2e-1): the sources, then the processors that shape another
    /// signal wired to them in the Studio. Envelope and the followers join in 2e-2, with taps.
    public static var quickModulatorKinds: [NodeKind] {
        [.lfo, .random, .macro, .clock, .sampleAndHold, .math, .logic, .quantizer]
    }

    /// Kinds that do little until something is wired into them, so New Modulator opens their Studio.
    public static func needsInput(_ kind: NodeKind) -> Bool {
        [.sampleAndHold, .math, .logic, .quantizer].contains(kind)
    }
```

- [ ] **Step 4: Run the tests and check they pass**

`swift test --package-path . --scratch-path /tmp/bake-modstudio --filter "QuickModulatorTests|ModulatorEditingTests"`
Expected: PASS.

- [ ] **Step 5: Commit** (`infra: New Modulator offers Sample & Hold, Math, Logic and Quantizer`), listing the two paths explicitly as in Task 1.

---

### Task 3: a Studio rig renders like the wired chain

**Files:**
- Test: `Tests/BakeRenderTests/ModulatorRenderTests.swift`

**Interfaces:**
- Consumes: `addQuickModulator`, `inside`, `storeInside`, `GraphEditing.connect`, `CustomNodeDefinition.promotedParameter`.

- [ ] **Step 1: Write the test** (append inside `ModulatorRenderTests`). It edits the way the Studio does: through `inside` and `storeInside`.

```swift
    @Test func aStudioRigRendersLikeTheWiredChain() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        // Canvas: LFO → S&H.signal → Filters Cutoff.
        var wired = try base(in: directory)
        let lfo = wired.patch.graph.add(.lfo, NodeCatalog.defaultParameters(for: .lfo).merging(lfoSettings) { $1 })
        let hold = wired.patch.graph.add(.sampleAndHold, NodeCatalog.defaultParameters(for: .sampleAndHold))
        wired.patch.wire(lfo, "out", to: hold, "signal")
        wired.patch.wire(hold, "out", to: wired.filters, cutoff)

        // Studio: a quick S&H modulator, with an LFO added inside and wired into its Signal.
        var studio = try base(in: directory)
        let added = studio.patch.graph.project.addQuickModulator(.sampleAndHold)
        let modulator = try #require(added)
        let definition = try #require(studio.patch.graph.project.modulator(modulator)?.customDefinition)
        var inner = try #require(studio.patch.graph.project.inside(definition))
        let innerHold = try #require(inner.nodes.first { $0.kind == .sampleAndHold })
        let innerLFO = inner.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        for (parameter, value) in lfoSettings { inner.setParameter(parameter, of: innerLFO, to: value) }
        try inner.connect(from: PinRef(node: innerLFO, pin: "out"), to: PinRef(node: innerHold.id, pin: "signal"))
        studio.patch.graph.project.storeInside(inner, into: definition)
        try studio.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: studio.filters, parameter: "cutoff")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let actual = try await studio.patch.render(in: directory.appendingPathComponent("studio"), chunkFrames: 777)
        let samples = try #require(expected["main"])
        #expect(samples.count == 2 && samples[0].count == 24_000)
        #expect(actual["main"] == samples)
    }
```

(The S&H control output pin is `controlOut`. Check its id in `NodeCatalog.swift` (search `static let controlOut`) and use it in place of `"out"` if it differs. `patch.wire(_:_:to:_:)` is the Support helper the other tests use; check its exact signature in `Tests/BakeRenderTests/Support/`.)

- [ ] **Step 2: Run it**

`swift test --package-path . --scratch-path /tmp/bake-modstudio --filter ModulatorRenderTests`
Expected: PASS. Flattening already handles rigs with several nodes; this test pins that down. If it fails, stop and report: the bug would be in the flattener (protected infra).

- [ ] **Step 3: Commit** (`test(BakeRender): a Studio-edited rig renders like the wired chain`).

---

### Task 4: canvas model — output payload, armed output, labels, Studio categories

**Files:**
- Modify:
  - `Sources/BakeCanvas/Model/ModulatorDrop.swift`
  - `Sources/BakeCanvas/Model/CanvasModel.swift`
  - `Sources/BakeCanvas/Model/InspectorSections.swift` (line 42–43)
  - `Sources/BakeCanvas/Model/NodeSearch.swift`
- Test:
  - `Tests/BakeCanvasTests/ModulatorDropTests.swift`
  - `Tests/BakeCanvasTests/InspectorSectionsTests.swift`
  - `Tests/BakeCanvasTests/NodeSearchTests.swift`

**Interfaces:**
- Produces:
  - `ModulatorDrop.payload(for: NodeID, output: PinID? = nil) -> String`
  - `ModulatorDrop.output(in: String) -> PinRef?` (no `#` means pin `"out1"`)
  - `ModulatorDrop.outputs(of: NodeID, in: ProjectFile) -> [CustomPort]` (the definition's `outputPorts`, in order)
  - `CanvasModel.armedOutputs: [NodeID: PinID]`
  - `CanvasModel.armedOutput(of: NodeID, in: ProjectFile) -> PinID?`
  - `NodeCategory.offered(inside: CustomNodeKind?) -> [NodeCategory]`
  - `InspectorSections.ModulationSource.modulator(id, name:)`, whose name reads "<name> › <port name>" when the modulator has two or more outputs

- [ ] **Step 1: Write the failing tests.** In `ModulatorDropTests`:

```swift
    @Test func theOutputTravelsInThePayload() {
        let id = NodeID()
        #expect(ModulatorDrop.output(in: ModulatorDrop.payload(for: id, output: "out2")) == PinRef(node: id, pin: "out2"))
        #expect(ModulatorDrop.output(in: ModulatorDrop.payload(for: id)) == PinRef(node: id, pin: "out1"))
        #expect(ModulatorDrop.modulator(in: ModulatorDrop.payload(for: id, output: "out2")) == id)
        #expect(ModulatorDrop.output(in: "hello") == nil)
        #expect(ModulatorDrop.output(in: "bake-modulator:not-a-uuid#out2") == nil)
    }

    @MainActor @Test func theArmedOutputFallsBackToTheFirst() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        let model = CanvasModel()
        #expect(model.armedOutput(of: modulator, in: project) == "out1")
        model.armedOutputs[modulator] = "out2"
        #expect(model.armedOutput(of: modulator, in: project) == "out1", "out2 doesn't exist")
        let definition = try #require(project.modulator(modulator)?.customDefinition)
        let index = try #require(project.customNodes.firstIndex { $0.id == definition })
        let card = try #require(project.customNodes[index].nodes.firstIndex { $0.kind == .customOutput })
        project.customNodes[index].nodes[card].ports?.append(CustomPort(id: "out2", name: "Out 2"))
        #expect(model.armedOutput(of: modulator, in: project) == "out2")
        #expect(ModulatorDrop.outputs(of: modulator, in: project).map(\.name) == ["Out", "Out 2"])
    }
```

In `NodeSearchTests`:

```swift
    @Test func theStudioOffersOnlyModulation() {
        #expect(NodeCategory.offered(inside: .modulation) == [.modulation])
        #expect(!NodeCategory.offered(inside: .audio).contains(.inOut))
        #expect(!NodeCategory.offered(inside: .audio).contains(.batch))
        #expect(NodeCategory.offered(inside: nil) == NodeCategory.allCases.filter(\.isInAddMenu))
    }
```

In `InspectorSectionsTests`, add a test. Build a quick LFO and add an `out2` port as above. Assign `out2` to a Filters' cutoff with `project.assign`. Then expect the Cutoff row's source to be `.modulator(modulator, name: "LFO 1 › Out 2")`. Also expect a single-output modulator to keep its plain name "LFO 1" (the existing test covers this; leave it).

(If `.modulation` has subcategories with `parent == .modulation`, `offered(inside: .modulation)` must include them too. Check `NodeCategory.parent` and write the expectation as `NodeCategory.allCases.filter { $0.isInAddMenu && ($0 == .modulation || $0.parent == .modulation) }`.)

- [ ] **Step 2: Run them and check they fail.** `swift test … --filter "ModulatorDropTests|NodeSearchTests|InspectorSectionsTests"`. Expected: compile errors, because these APIs don't exist yet.

- [ ] **Step 3: Implement.**

`ModulatorDrop.swift`: replace `payload(for:)` and `modulator(in:)`, and add `output(in:)` and `outputs(of:in:)`:

```swift
    /// Plain text, so the drag needs no custom type declared by the app. `#<pin>` names the output;
    /// without it a drop uses `out1` (every 2d diamond).
    public static func payload(for modulator: NodeID, output: PinID? = nil) -> String {
        prefix + modulator.rawValue.uuidString + (output.map { "#" + $0 } ?? "")
    }

    /// The modulator a dropped string names; nil for any other text.
    public static func modulator(in text: String) -> NodeID? { output(in: text)?.node }

    /// The modulator output a dropped string names; nil for any other text.
    public static func output(in text: String) -> PinRef? {
        guard text.hasPrefix(prefix) else { return nil }
        let parts = text.dropFirst(prefix.count).split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, let uuid = UUID(uuidString: String(first)) else { return nil }
        let pin = parts.count == 2 && !parts[1].isEmpty ? String(parts[1]) : "out1"
        return PinRef(node: NodeID(uuid), pin: pin)
    }

    /// A modulator's outputs, in order: its definition's Outputs card ports.
    public static func outputs(of modulator: NodeID, in project: ProjectFile) -> [CustomPort] {
        project.modulator(modulator).flatMap { project.definition(of: $0) }?.outputPorts ?? []
    }
```

`CanvasModel.swift` (next to `hoveredModulator`):

```swift
    /// The output each modulator's Dock diamond drags, chosen from its output labels (view state, not saved).
    public var armedOutputs: [NodeID: PinID] = [:]

    /// The armed output while the modulator still has it; otherwise its first output.
    public func armedOutput(of modulator: NodeID, in project: ProjectFile) -> PinID? {
        let outputs = ModulatorDrop.outputs(of: modulator, in: project).map(\.id)
        if let armed = armedOutputs[modulator], outputs.contains(armed) { return armed }
        return outputs.first
    }
```

`InspectorSections.swift` lines 42–43: compute the name with the output when there are two or more outputs:

```swift
            let source: ModulationSource = if let driver = project.modulator(driving: node.id, parameter: parameter.id) {
                .modulator(driver.node, name: Self.sourceName(of: driver, in: project))
```

and add:

```swift
    /// "LFO 1", or "LFO 1 › Out 2" when the modulator has more than one output.
    static func sourceName(of output: PinRef, in project: ProjectFile) -> String {
        let name = project.modulator(output.node).flatMap { project.definition(of: $0) }?.name ?? "Modulator"
        let ports = ModulatorDrop.outputs(of: output.node, in: project)
        guard ports.count > 1, let port = ports.first(where: { $0.id == output.pin }) else { return name }
        return "\(name) › \(port.name)"
    }
```

`NodeSearch.swift`: add an extension. It is the same filter `WorkspaceView.offeredCategories` uses today, plus the Studio case.

```swift
extension NodeCategory {
    /// What Add Node offers: everything on the patch; inside a custom node no In & Out or Batch; inside
    /// a modulator's Studio only the Modulation group.
    public static func offered(inside kind: CustomNodeKind?) -> [NodeCategory] {
        allCases.filter { category in
            guard category.isInAddMenu else { return false }
            switch kind {
            case nil: return true
            case .modulation: return category == .modulation || category.parent == .modulation
            default: return category != .inOut && category != .batch
            }
        }
    }
}
```

(Use `.audio` plus `.modulation` in place of `default:` if `CustomNodeKind` has exactly those two cases.)

- [ ] **Step 4: Run the tests and check they pass.** Run the same filter, plus `CanvasModelTests`. Expected: PASS.

- [ ] **Step 5: Commit** (`feat(BakeCanvas): modulator outputs in drags, labels and the Studio's Add Node`), listing the 4 source and 3 test paths explicitly.

---

### Task 5: open and leave the Studio

**Files:**
- Modify:
  - `Sources/BakeCanvas/Views/WorkspaceView.swift`: `offeredCategories`, `enterCustomNode`, `InsideBar`, the Dock and Inspector construction
  - `Sources/BakeCanvas/Views/ModsDockView.swift`
  - `Sources/BakeCanvas/Views/InspectorView.swift`

**Interfaces:**
- Consumes: `NodeCategory.offered(inside:)`, `ProjectFile.needsInput`.
- Produces:
  - `ModsDockView(project:model:showInspector:openStudio:)`, where `openStudio: (NodeID) -> Void`
  - `InspectorView(..., editRig: ((NodeID) -> Void)? = nil)`
  - accessibility ids: `editRig`, `studioDone`

- [ ] **Step 1: WorkspaceView.** Add:

```swift
    /// The kind of definition being edited inside, if any: a modulator's rig is the Studio.
    private var editingKind: CustomNodeKind? {
        editing.flatMap { id in project.customNodes.first { $0.id == id }?.kind }
    }

    /// Opens a modulator's rig in place (the Modulation Studio), as Edit Inside does for a custom node.
    private func enterStudio(_ modulator: NodeID) {
        guard editing == nil, let definition = project.modulator(modulator)?.customDefinition,
              project.customNodes.contains(where: { $0.id == definition }) else { return }
        model.clearSelection()
        model.inspectedModulator = nil
        model.hoveredModulator = nil
        model.isEditingInside = true
        editing = definition
    }
```

- Change `offeredCategories` to `NodeCategory.offered(inside: editing == nil ? nil : editingKind)`, and update its doc comment.
- Pass `openStudio: enterStudio` to `ModsDockView`, and `editRig: enterStudio` to `InspectorView`.
- In the top overlay, pass `isStudio: editingKind == .modulation` to `InsideBar`. When `isStudio` is true, pass nil for `saveToLibrary` and `export` (`.bakenode` is for custom nodes; `.bakemod` comes in 2e-3).

- [ ] **Step 2: InsideBar.** Add `var isStudio = false`.
  - When `isStudio`:
    - The leading button is `Button("Done", systemImage: "checkmark", action: leave)`, with the same Esc shortcut, help "Back to the patch (Esc)", and `.accessibilityIdentifier("studioDone")`.
    - The caption reads `Text("— Modulator")`, plus `Text("Its outputs drive what it's assigned to.").font(.caption).foregroundStyle(.secondary)` in place of "Changes apply to every…".
    - The name field's help reads "The modulator's name".
  - Otherwise, leave everything unchanged.

- [ ] **Step 3: ModsDockView.**
  - Add `let openStudio: (NodeID) -> Void`.
  - On the diamond button add `.simultaneousGesture(TapGesture(count: 2).onEnded { openStudio(modulator.id) })`.
  - Add `Button("Edit Rig") { openStudio(modulator.id) }` to the context menu, after Rename….
  - Update `.help` to "\(name): click to inspect, double-click to edit its rig, drag onto a control to modulate it".
  - In `add(_:)`, after inspecting, call `if ProjectFile.needsInput(kind) { openStudio(added) }`.

- [ ] **Step 4: InspectorView.**
  - Add `var editRig: ((NodeID) -> Void)?`.
  - In `modulatorView`, after the Controls rows and before the first `Divider()`, add:

```swift
        if let editRig {
            Button("Edit Rig", systemImage: "square.on.square.dashed") { editRig(modulator.id) }
                .help("Open this modulator's nodes in the Studio")
                .accessibilityIdentifier("editRig")
        }
```

- [ ] **Step 5: Build and run the canvas tests**

`swift build --package-path . --scratch-path /tmp/bake-modstudio && swift test --package-path . --scratch-path /tmp/bake-modstudio --filter BakeCanvasTests`
Expected: builds and PASSES.

- [ ] **Step 6: Commit** (`feat(BakeCanvas): the Modulation Studio — edit a modulator's rig in place`), listing the 3 paths explicitly.

---

### Task 6: choose the output on the diamond; drops use it

**Files:**
- Modify:
  - `Sources/BakeCanvas/Views/ModsDockView.swift`: the diamond, and the `ModulatorDropTarget` drop
  - `Sources/BakeCanvas/Views/NodeCardView.swift`: the card drop menu's assignment

**Interfaces:**
- Consumes: `ModulatorDrop.payload(for:output:)`, `ModulatorDrop.output(in:)`, `ModulatorDrop.outputs(of:in:)`, `CanvasModel.armedOutputs`, `CanvasModel.armedOutput(of:in:)`.
- Produces: accessibility ids `modOutput.<pin>` (popover items) and `modOutputs` (the popover).

- [ ] **Step 1: Diamond.** In `ModsDockView.diamond(_:)`:
  - Compute these values:
    - `let outputs = ModulatorDrop.outputs(of: modulator.id, in: project)`
    - `let armed = model.armedOutput(of: modulator.id, in: project)`
    - `let caption = outputs.count > 1 ? "\(name) › \(outputs.first { $0.id == armed }?.name ?? "")" : name`
  - Use `caption` for the label `Text`, the drag preview `Label`, and `.accessibilityValue(caption)`. Keep `accessibilityLabel(name)`, so 2d tests that find `buttons["LFO 1"]` still work.
  - The drag payload becomes `ModulatorDrop.payload(for: modulator.id, output: outputs.count > 1 ? armed : nil)`.
  - Add `@State private var choosingOutputFor: NodeID?`.
  - In `inspect(_:)`, set `choosingOutputFor = id` when `ModulatorDrop.outputs(of: id, in: project).count > 1`. Not in `add`: new modulators have one output.
  - Attach the popover:

```swift
        .popover(isPresented: Binding(
            get: { choosingOutputFor == modulator.id },
            set: { if !$0, choosingOutputFor == modulator.id { choosingOutputFor = nil } }
        ), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Drag which output?").font(.caption).foregroundStyle(.secondary)
                ForEach(outputs, id: \.id) { port in
                    Button {
                        model.armedOutputs[modulator.id] = port.id
                        choosingOutputFor = nil
                    } label: {
                        Label(port.name, systemImage: port.id == armed ? "diamond.fill" : "diamond")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("modOutput.\(port.id)")
                }
            }
            .padding(10)
            .accessibilityIdentifier("modOutputs")
        }
```

- [ ] **Step 2: Drops.**
  - In `ModulatorDropTarget`, change the guard to `guard let output = texts.lazy.compactMap(ModulatorDrop.output(in:)).first else { return false }`, and assign `with: output`.
  - In `NodeCardView`, find where the dropped text is parsed for the drop menu (search `ModulatorDrop.modulator(in:`). Keep a `PinRef` from `ModulatorDrop.output(in:)` in `PendingModulatorDrop` instead of the bare modulator, and pass it to `replaceModulation`. Leave the menu's labels unchanged.

- [ ] **Step 3: Build and run the tests**

`swift build … && swift test … --filter BakeCanvasTests`
Expected: PASS.

- [ ] **Step 4: Commit** (`feat(BakeCanvas): pick a modulator's output on its diamond; drags carry it`), listing the 2 paths explicitly.

---

### Task 7: UI tests (warn the user first: they take over the screen)

**Files:**
- Modify: `BAKE/BAKEUITests/CanvasUITests.swift` (repo root `BAKE/`, not `BakeCore/`)

- [ ] **Step 1: Write the tests.** Use the existing helpers (`launchWithNewDocument`, `addNode`, `select`):

```swift
    func testDoubleClickingADiamondOpensTheStudio() {
        let app = launchWithNewDocument()
        app.descendants(matching: .any)["addModulator"].firstMatch.click()
        app.menuItems["New Modulator"].hover()
        app.menuItems["LFO"].click()
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        let diamond = dock.buttons["LFO 1"].firstMatch
        XCTAssertTrue(diamond.waitForExistence(timeout: 2))
        diamond.doubleClick()
        XCTAssertTrue(app.staticTexts["— Modulator"].waitForExistence(timeout: 2), "the Studio didn't open")
        XCTAssertTrue(dock.waitForNonExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["node.lfo"].firstMatch.exists, "the rig's LFO isn't on the canvas")
        app.buttons["studioDone"].click()
        XCTAssertTrue(dock.waitForExistence(timeout: 2))
    }

    func testASecondOutputCanBeChosenAndDragged() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        app.descendants(matching: .any)["addModulator"].firstMatch.click()
        app.menuItems["New Modulator"].hover()
        app.menuItems["LFO"].click()
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        let diamond = dock.buttons["LFO 1"].firstMatch
        XCTAssertTrue(diamond.waitForExistence(timeout: 2))
        app.buttons["editRig"].click()
        // Inside: add Math and wire its output onto the Outputs card's spare pin, making a second output.
        addNode("Math", from: "Modulation", in: app)
        let math = app.descendants(matching: .any)["node.math"].firstMatch
        let outputs = app.descendants(matching: .any)["node.customOutput"].firstMatch
        XCTAssertTrue(math.waitForExistence(timeout: 2))
        math.descendants(matching: .any)["pin.out"].firstMatch
            .press(forDuration: 0.3, thenDragTo: outputs.descendants(matching: .any)["pin.out2"].firstMatch)
        app.buttons["studioDone"].click()
        // Pick the second output, then drag it onto Filters' Cutoff row.
        diamond.click()
        let second = app.descendants(matching: .any)["modOutput.out2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 2), "no output labels popped up")
        second.click()
        select(app.descendants(matching: .any)["node.filters"].firstMatch, titled: "Filters")
        let row = app.descendants(matching: .any)["row.cutoff"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        diamond.press(forDuration: 0.5, thenDragTo: row)
        let link = app.descendants(matching: .any)["modulator.cutoff"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 2))
        XCTAssertTrue(link.label.hasPrefix("LFO 1 › "), "the link doesn't name the output: \(link.label)")
        XCTAssertNotEqual(link.label, "LFO 1 › Out", "the drag carried the first output")
    }
```

Before running, check these against the real code:
- the menu-driving pattern in `testTheDockAddsAndInspectsModulators`
- the pin accessibility ids on cards (search `pin.` in `NodeCardView.swift`)
- the spare pin's id: `NodeCatalog.spareBoundaryPin`

If the menu labels differ from these, adjust the queries. Don't change app code to suit the test.

- [ ] **Step 2: Build the app**

`xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-modstudio build`, run from the worktree root.
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Tell the user, then run the UI tests** in the background, logging to a file. xcodebuild can hang after the tests finish, so read the log with sleeps.

`(xcodebuild … test -only-testing:BAKEUITests/CanvasUITests > /tmp/modstudio-ui.log 2>&1 &)`, then poll `grep -E "Executed|error:|failed" /tmp/modstudio-ui.log`.
Expected: all CanvasUITests pass, the 2d ones included.

If XCUITest can't drive the wire drag reliably, drop the second test. Output choice is then covered only by Task 4's unit tests, and the report says so.

- [ ] **Step 4: Commit** (`test(BAKEUITests): the Modulation Studio and output choice`), listing the path explicitly.

---

### Task 8: verify and report

- [ ] Run `./Tools/verify-branch.sh > /tmp/modstudio-verify.log 2>&1` from the worktree root. Every target must be green.
- [ ] Push only after the user's OK. First check that `git ls-remote --heads origin claude/modulation-studio` is empty, then `git push -u origin claude/modulation-studio`.
- [ ] Write `reports/2026-12-21-claude-modulation-studio.md` in the MAIN checkout, uncommitted. Include:
  - the verbatim output of the AGENTS.md §9 proof commands and of `verify-branch.sh`
  - the infra changes (Tasks 1–2)
  - Open Questions:
    - the outputs are named after what's wired into them (there's no **+** on the Outputs card)
    - S&H, Math, Logic and Quantizer give their silent-input output until something is wired inside
    - 2d's open items that are still open
- [ ] Merge only after the user's OK, using the temp-worktree procedure (with the tree identity check).
