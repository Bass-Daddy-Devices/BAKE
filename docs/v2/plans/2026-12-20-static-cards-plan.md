# Static Cards Implementation Plan (V2 Phase 2, slice 2b)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Cards stop flipping. Modulation ticks and Promote move into the Inspector. A ticked control's `mod.<param>` pin is hidden while a modulator drives it.

**Architecture:**
- The pin rule lives in `NodeLayout.ports`, the one list that drawing, anchors, hit-testing and wire-drop targets read.
- `NodeCardView` is given its hidden pins as a value, so its `.equatable()` check sees modulator changes.
- The Inspector gains a Modulation section and the Promote section.
- The flip machinery (`NodePage`, `flip`, `ModulationPage`, the `P1`/`P2` button, Space) is deleted last, once nothing depends on it.

**Tech Stack:** Swift 6, SwiftUI (macOS 26), Swift Testing, XCUITest.

**Spec:** `docs/v2/specs/2026-12-20-static-cards-design.md`

## Global Constraints

- **Scoped permission:** the approved spec covers only these `BakeCanvas` files: `NodeLayout.swift`, `CanvasModel.swift`, `NodeCardView.swift`, `ParameterControls.swift`, `InspectorSections.swift`, `InspectorView.swift`, `WorkspaceView.swift`.
- **No other source changes:** no `BakeGraph`, document, schema or rendering changes.
- **Build commands:**
  - SwiftPM: `swift build --package-path BakeCore --scratch-path /tmp/bake-static-cards`
  - Tests: `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards …`
  - App: `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-canvas-static-cards …`
- **Commits:** list explicit paths in both `git add` and `git commit`, and end the message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Identifiers:**
  - New: `modulate.<param>` for the Inspector's modulation checkboxes.
  - Kept: `inspector`, `row.<param>`, `pinToCard.<param>`, `pin.<id>`, `modulation.<param>` (the lane), `node.<kind>`.
  - Removed: `flip`.
- **UI tests:** they take over the owner's screen. Tell the owner before running them.

---

### Task 1: The pin rule in `NodeLayout`

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Geometry/NodeLayout.swift` (`ports`, `portRows`, new `hiddenPins`)
- Modify: `BakeCore/Sources/BakeCanvas/Model/CanvasModel.swift` (`startWire`, the candidates loop, about line 228)
- Create: `BakeCore/Tests/BakeCanvasTests/HiddenPinTests.swift`

**Interfaces:**
- Produces: `NodeLayout.hiddenPins(of node: Node, in project: ProjectFile) -> Set<PinID>`. `ports` and `portRows` leave those pins out.

- [ ] **Step 1: Write the failing tests.** `BakeCanvasTests` has no modulator fixture, so the file builds its own one-LFO modulator.

```swift
import BakeGraph
import CoreGraphics
import Testing
@testable import BakeCanvas

/// V2: a ticked control's `mod.<param>` pin is hidden while a modulator drives it.
@MainActor
struct HiddenPinTests {
    /// Filters with Cutoff and Resonance ticked (spawned pins sort by name: `mod.cutoff` above `mod.q`),
    /// and an unassigned LFO modulator.
    private struct Rig {
        var project: ProjectFile
        let filters: NodeID
        let modulator: NodeID
        var node: Node { get throws { try #require(project.node(filters)) } }
    }

    private func rig() throws -> Rig {
        var project = ProjectFile()
        let lfo = Node(kind: .lfo, parameters: NodeCatalog.defaultParameters(for: .lfo))
        let outputs = Node(kind: .customOutput, ports: [CustomPort(id: "out1", name: "Out 1")])
        let definition = CustomNodeDefinition(
            name: "Wobble", kind: .modulation, nodes: [lfo, outputs],
            edges: [Edge(from: PinRef(node: lfo.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1"))]
        )
        project.customNodes.append(definition)
        let added = project.addModulator(definition: definition.id)
        let modulator = try #require(added)
        let filters = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        project.setModulated("q", of: filters, true)
        project.setModulated("cutoff", of: filters, true)
        return Rig(project: project, filters: filters, modulator: modulator)
    }

    private func ids(_ node: Node, _ project: ProjectFile) -> [PinID] {
        NodeLayout.ports(of: node, in: project).map(\.pin.id)
    }

    @Test func tickedPinsWithNothingConnectedShow() throws {
        let r = try rig()
        #expect(ids(try r.node, r.project).contains("mod.q"))
        #expect(NodeLayout.hiddenPins(of: try r.node, in: r.project).isEmpty)
    }

    @Test func pinsWiredOnTheCanvasShow() throws {
        var r = try rig()
        let lfo = r.project.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        try r.project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: r.filters, pin: "mod.q"))
        #expect(ids(try r.node, r.project).contains("mod.q"))
        #expect(NodeLayout.hiddenPins(of: try r.node, in: r.project).isEmpty)
    }

    @Test func pinsAModulatorDrivesHideAndThePinsBelowMoveUp() throws {
        var r = try rig()
        let before = try #require(NodeLayout.anchor(of: "mod.cutoff", on: try r.node, in: r.project))
        try r.project.assign(PinRef(node: r.modulator, pin: "out1"), to: r.filters, parameter: "cutoff")
        let node = try r.node
        #expect(NodeLayout.hiddenPins(of: node, in: r.project) == ["mod.cutoff"])
        #expect(!ids(node, r.project).contains("mod.cutoff"))
        #expect(NodeLayout.anchor(of: "mod.cutoff", on: node, in: r.project) == nil)
        #expect(NodeLayout.anchor(of: "mod.q", on: node, in: r.project) == before, "Resonance's pin moves up into Cutoff's row")
        #expect(NodeLayout.portRows(of: node, in: r.project) == 2)
    }

    @Test func unlinkingShowsThePinAgain() throws {
        var r = try rig()
        try r.project.assign(PinRef(node: r.modulator, pin: "out1"), to: r.filters, parameter: "q")
        r.project.unlink(target: r.filters, parameter: "q")
        #expect(ids(try r.node, r.project).contains("mod.q"))
    }

    /// Guard: a hidden pin is never offered as a wire's drop target. (It's also occupied, so this
    /// passes before Task 1 too; the change keeps every pin list reading `NodeLayout.ports`.)
    @Test func aHiddenPinIsNotADropTarget() throws {
        var r = try rig()
        try r.project.assign(PinRef(node: r.modulator, pin: "out1"), to: r.filters, parameter: "q")
        let lfo = r.project.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        let model = CanvasModel()
        model.dragWire(from: PinRef(node: lfo, pin: "out"), toView: CGPoint(x: -1000, y: -1000), in: r.project)
        let candidates = try #require(model.pendingWire?.candidates)
        #expect(!candidates.contains(PinRef(node: r.filters, pin: "mod.q")))
        #expect(candidates.contains(PinRef(node: r.filters, pin: "mod.cutoff")))
    }
}
```

- [ ] **Step 2: Run them; they must fail to compile.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter HiddenPinTests`
  - Expected: "type 'NodeLayout' has no member 'hiddenPins'".

- [ ] **Step 3: Implement.** In `NodeLayout.swift`, replace `ports` and `portRows` and add `hiddenPins`:

```swift
    /// Inputs on the left (fixed pins, then spawned modulation pins), outputs on the right; each
    /// side fills rows from the top. Pins a modulator drives aren't shown (`hiddenPins`).
    public static func ports(of node: Node, in project: ProjectFile) -> [PortSlot] {
        let hidden = hiddenPins(of: node, in: project)
        let pins = NodeCatalog.pins(of: node, in: project).filter { !hidden.contains($0.id) }
        let inputs = pins.filter { $0.direction == .input }
        let outputs = pins.filter { $0.direction == .output }
        return inputs.enumerated().map { PortSlot(pin: $1, side: .left, row: $0) }
            + outputs.enumerated().map { PortSlot(pin: $1, side: .right, row: $0) }
    }

    public static func portRows(of node: Node, in project: ProjectFile) -> Int {
        let slots = ports(of: node, in: project)
        let inputs = slots.count { $0.side == .left }
        return max(inputs, slots.count - inputs, 1)
    }

    /// V2: a ticked control's `mod.<param>` pin is hidden while a modulator drives it. A canvas wire
    /// keeps it shown (a pin can't have both), and so does having nothing connected, so it can be wired.
    public static func hiddenPins(of node: Node, in project: ProjectFile) -> Set<PinID> {
        guard !project.modulationEdges.isEmpty else { return [] }
        return Set(node.modulated.map(NodeCatalog.modulationPinID(for:)).filter {
            project.modulationEdge(into: PinRef(node: node.id, pin: $0)) != nil
        })
    }
```

In `CanvasModel.startWire`, change the candidates loop to read the shown pins:

```swift
            for other in NodeLayout.ports(of: node, in: project).map({ PinRef(node: node.id, pin: $0.pin.id) }) {
```

- [ ] **Step 4: Run the tests.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter "HiddenPinTests|NodeLayoutTests|CanvasModelTests"`
  - Expected: all pass.

- [ ] **Step 5: Commit.**

```bash
P="BakeCore/Sources/BakeCanvas/Geometry/NodeLayout.swift BakeCore/Sources/BakeCanvas/Model/CanvasModel.swift BakeCore/Tests/BakeCanvasTests/HiddenPinTests.swift"
git add $P && git commit -F - $P   # message: feat(BakeCanvas): hide modulation pins a modulator drives
```

---

### Task 2: Cards redraw when their hidden pins change

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Views/NodeCardView.swift`: new property after `definition`, and `==`
- Modify: `BakeCore/Sources/BakeCanvas/Views/WorkspaceView.swift`: pass it where the card is built (about line 256)
- Modify: `BakeCore/Tests/BakeCanvasTests/NodeCardEqualityTests.swift`

**Interfaces:**
- Consumes: `NodeLayout.hiddenPins(of:in:)` (Task 1).
- Produces: `NodeCardView.hiddenPins: Set<PinID>`, defaulting to `[]`.

- [ ] **Step 1: Write the failing test.** Give the helper a `hiddenPins` argument and add a test.

```swift
    private func card(_ node: Node, model: CanvasModel, hiddenPins: Set<PinID> = []) -> NodeCardView {
        NodeCardView(
            node: node, isSelected: false, issues: [], issuePins: [], fileName: nil, outputSeconds: nil,
            folderName: nil, isBaking: false, waveform: nil, isPlaying: false, hiddenPins: hiddenPins,
            project: .constant(ProjectFile(nodes: [node])), model: model, actions: NodeActions()
        )
    }

    @Test func aModulatorTakingOverAPinRedrawsTheCard() {
        let model = CanvasModel()
        var node = Node(kind: .filters, parameters: NodeCatalog.defaultParameters(for: .filters))
        node.setModulated("cutoff", true)
        #expect(card(node, model: model) != card(node, model: model, hiddenPins: ["mod.cutoff"]))
    }
```

- [ ] **Step 2: Run it; it must fail to compile.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter NodeCardEqualityTests`
  - Expected: "extra argument 'hiddenPins'".

- [ ] **Step 3: Implement.**
  - In `NodeCardView`, directly after `var definition: CustomNodeDefinition? = nil`, add:
    ```swift
        /// Spawned pins a modulator drives (`NodeLayout.hiddenPins`): they live in the project's
        /// modulation edges, which `==` doesn't otherwise see.
        var hiddenPins: Set<PinID> = []
    ```
  - In `==`, append `&& lhs.hiddenPins == rhs.hiddenPins` after the `pinnedParameters` comparison.
  - In `WorkspaceView`, after `definition: shown.definition(of: node),` add:
    ```swift
                    hiddenPins: NodeLayout.hiddenPins(of: node, in: shown),
    ```

- [ ] **Step 4: Run the BakeCanvas suite.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter BakeCanvasTests`
  - Expected: all pass.

- [ ] **Step 5: Commit.** `fix(BakeCanvas): cards redraw when a modulator takes over a pin`, with the three paths.

---

### Task 3: Modulation and Promote in the Inspector

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Model/InspectorSections.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/InspectorView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/ParameterControls.swift`: move `PromoteSection` out
- Modify: `BakeCore/Tests/BakeCanvasTests/InspectorSectionsTests.swift`

**Interfaces:**
- Produces: `InspectorSections.ModulationRow { parameter: ParameterDefinition; isModulated: Bool }` and `InspectorSections.modulation: [ModulationRow]`.
- `PromoteSection` becomes internal (not `private`) in `InspectorView.swift`. `ModulationPage` still uses it until Task 4.

- [ ] **Step 1: Write the failing tests.** Add to `InspectorSectionsTests`:

```swift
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
```

- [ ] **Step 2: Run them; they must fail to compile.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter InspectorSectionsTests`
  - Expected: "value of type 'InspectorSections' has no member 'modulation'".

- [ ] **Step 3: Implement `InspectorSections`.** Add the row type and the property, and fill it in `init`:

```swift
    /// A control that can be modulated, and whether it's ticked (which adds its `mod.<param>` pin).
    public struct ModulationRow: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let isModulated: Bool
    }

    public let modulation: [ModulationRow]
```

Then, in `init`, after `settings = …`:

```swift
        modulation = visible.filter(\.isModulatable).map { ModulationRow(parameter: $0, isModulated: node.modulated.contains($0.id)) }
```

Store `let visible = NodeCatalog.visibleParameters(of: node, in: project)` once, and build `rows` from `visible` so the catalog is read once.

- [ ] **Step 4: Implement the view.**
  - Cut `PromoteSection` from `ParameterControls.swift` and paste it at the end of `InspectorView.swift`, dropping `private`. It's unchanged otherwise.
  - In `InspectorView.body`, replace the `VStack` contents with:

```swift
                        Text(sections.title).font(.headline)
                        section("Parameters", sections.parameters, node: node, values: values)
                        Divider()
                        modulationSection(sections.modulation, node: node)
                        if !sections.settings.isEmpty {
                            Divider()
                            section("Settings", sections.settings, node: node, values: values)
                        }
                        if model.isEditingInside, ProjectFile.canPromote(node.kind) {
                            Divider()
                            PromoteSection(node: node, project: $project)
                        }
```

  - Add this to `InspectorView`:

```swift
    /// Page 2's ticks (V1 wiring): ticking adds the control's `mod.<param>` pin; unticking removes its wire.
    @ViewBuilder
    private func modulationSection(_ rows: [InspectorSections.ModulationRow], node: Node) -> some View {
        Text("Modulation").font(.caption).foregroundStyle(.secondary)
        if rows.isEmpty {
            Text("Nothing to modulate").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(rows, id: \.parameter.id) { row in
            Toggle(row.parameter.name, isOn: Binding(
                get: { row.isModulated },
                set: { isOn in $project.edit { $0.setModulated(row.parameter.id, of: node.id, isOn) } }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)
            .accessibilityIdentifier("modulate.\(row.parameter.id)")
        }
    }
```

- [ ] **Step 5: Run the BakeCanvas suite and build.**
  - Run `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter BakeCanvasTests`. Expected: all pass.
  - Run `swift build --package-path BakeCore --scratch-path /tmp/bake-static-cards`. Expected: no new warnings in these files.
- [ ] **Step 6: Commit.** `feat(BakeCanvas): modulation and Promote in the Inspector`, with the four paths.

---

### Task 4: Remove the flips

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Views/NodeCardView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Model/CanvasModel.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/WorkspaceView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/ParameterControls.swift`: delete `ModulationPage`
- Modify: `BakeCore/Tests/BakeCanvasTests/CanvasModelTests.swift`

There's no new unit test: this task deletes behaviour. The compiler proves nothing still uses the deleted API, and Task 5's `testCardsDoNotFlip` checks the result in the app.

- [ ] **Step 1: Tests first.** In `CanvasModelTests`:
  - Delete `flippingTogglesTheVisiblePage`.
  - In the keyboard test, delete the last two lines (`model.flipSelection()` and the `page(of:)` expectation).
  - Rename the MARK `// MARK: Selection, deletion, pages, adding` to `// MARK: Selection, deletion, adding`.

- [ ] **Step 2: `CanvasModel`.** Delete:
  - the `NodePage` enum and its doc comment (top of the file)
  - `private var pages`
  - the `// MARK: Pages` section (`page(of:)`, `flip(_:)`)
  - `for node in removable { pages[node] = nil }` in `deleteSelection`
  - `flipSelection()` and its doc comment

- [ ] **Step 3: `NodeCardView`.**
  - Update the doc comment above the struct to: `/// One node card (V2): header, pins, and its face — the node's picture and pinned controls. All other editing is in the Inspector.`
  - In `body`, delete `let flipped = …`, change `header(flipped: flipped)` to `header()`, and replace `pages(flipped: flipped)` with:

```swift
                MacroPage(
                    node: node, fileName: fileName, isFileMissing: isFileMissing, folderName: folderName,
                    batchFileCount: batchFileCount, combinationCounts: combinationCounts, sliceMarks: sliceMarks, firstFileName: firstFileName, waveform: waveform, isPlaying: isPlaying,
                    summary: summary, isSummaryStale: isSummaryStale, inputSummaries: inputSummaries,
                    outputSummaries: outputSummaries, actions: actions, project: $project, model: model
                )
                .padding(10)
```

  - Delete the `Button(flipped ? "Show Controls Page" : "Show Modulation Page")` accessibility action.
  - Delete `pages(flipped:)` and its doc comment, and `FlipFace` and the `AnyTransition.flipFace` extension.
  - Change `private func header(flipped: Bool)` to `private func header()`, and delete its `if !isBoundary { Button(flipped ? "P2" : "P1") … }` block.

- [ ] **Step 4: `WorkspaceView`.**
  - Delete the `.onKeyPress(.space) { … }` handler.
  - Change the comment `// Keyboard: Tab between cards, arrows to nudge them, Space to flip their page.` to `// Keyboard: Tab between cards, arrows to nudge them.`
  - Change `// Only while the canvas itself has focus: typing in a card's field keeps Tab and Space.` to `… keeps Tab.`

- [ ] **Step 5: `ParameterControls.swift`.** Delete `ModulationPage` and its doc comment. Then make `PromoteSection` in `InspectorView.swift` `private` again, since nothing else uses it.

- [ ] **Step 6: Build, test and check.**
  - Run `swift test --package-path BakeCore --scratch-path /tmp/bake-static-cards --filter "BakeCanvasTests|BakeGraphTests"`. Expected: all pass.
  - Build the app with `xcodebuild … build`. Expected: BUILD SUCCEEDED.
  - Run `grep -rn "flip\|NodePage\|ModulationPage" BakeCore/Sources/BakeCanvas`. The only match should be the unrelated Ring Mod comment in `MoreNodeVisuals.swift`.
- [ ] **Step 7: Commit.** `feat(BakeCanvas): cards no longer flip`, with the five paths.

---

### Task 5: UI tests

**Files:**
- Modify: `BAKE/BAKEUITests/CanvasUITests.swift`
- Modify: `BAKE/BAKEUITests/ManualScreenshotTests.swift`

- [ ] **Step 1: `testTickingAParameterSpawnsAPinAndUndoRemovesIt`.** Replace everything from `card.buttons["flip"].click()` through the checkbox assertion with:

```swift
        select(card, titled: "Filters")
        let tick = app.descendants(matching: .any)["inspector"].firstMatch.checkBoxes["modulate.cutoff"]
        XCTAssertTrue(tick.waitForExistence(timeout: 2))
        tick.click()
        XCTAssertEqual(tick.value as? Int, 1, "checkbox click did not toggle")
```

- [ ] **Step 2: `testTickingAParameterShowsItsModulationLane`.**
  - Replace the lines from `card.buttons["flip"].click()` through `cutoff.click()` with:

```swift
        let cutoff = app.descendants(matching: .any)["inspector"].firstMatch.checkBoxes["modulate.cutoff"]
        XCTAssertTrue(cutoff.waitForExistence(timeout: 2))
        cutoff.click()
```

  - Keep `select(card, titled: "Filters")` before it, and keep the Inspector lane assertions.
  - Update the doc comment: "Ticking a parameter in the Inspector puts a lane under its control…".

- [ ] **Step 3: `testPageTwoSettingsChange`.** Rename it to `testSettingsChangeInTheInspector`. Keep its doc comment's owner report, and add "(now in the Inspector)". The body after the card exists:

```swift
        select(card, titled: "Flanger")
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let polarity = inspector.descendants(matching: .any)["row.feedbackPolarity"].popUpButtons.firstMatch
        XCTAssertTrue(polarity.waitForExistence(timeout: 2))
        polarity.click()
        app.menuItems["Negative"].firstMatch.click()
        XCTAssertEqual(polarity.value as? String, "Negative", "picker did not change")

        let damping = inspector.sliders["HF Damping"].firstMatch
        XCTAssertLessThan(damping.normalizedSliderPosition, 0.5)
        damping.adjust(toNormalizedSliderPosition: 0.9)
        XCTAssertGreaterThan(damping.normalizedSliderPosition, 0.8, "slider did not change")
```

- [ ] **Step 4: New test**, next to `testPinningAControlPutsItOnTheCard`:

```swift
    /// V2: cards don't flip. No P1/P2 button, and Space on a selected card shows no Page 2.
    @MainActor
    func testCardsDoNotFlip() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        XCTAssertFalse(card.buttons["flip"].exists, "the card still has a flip button")
        select(card, titled: "Filters")
        app.typeKey(" ", modifierFlags: [])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(card.checkBoxes.count, 0, "Space showed Page 2's ticks on the card")
    }
```

- [ ] **Step 5: `ManualScreenshotTests`.** Rename `testCardFrontAndPage2` to `testCardFront`, and delete its last three lines (the flip click, `sleep(1)` and the "card-page2" save).
- [ ] **Step 6: Run.**
  - Tell the owner first, because these tests take over the screen.
  - Run: `xcodebuild test -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-canvas-static-cards -only-testing:BAKEUITests/CanvasUITests`
  - Expected: 13 tests, 0 failures.
  - If an Inspector control is off-screen (the ScrollView), scroll the Inspector to it rather than changing the app, and note this in the report.
- [ ] **Step 7: Commit.** `test(BAKEUITests): cards don't flip; ticks and settings in the Inspector`, with the two paths.

---

### Task 6: Verify, push, report

- [ ] Run `git fetch origin`, then `git ls-remote --heads origin claude/canvas-static-cards`. It must be empty: the branch has never been pushed.
- [ ] Ask the owner, then `git push -u origin claude/canvas-static-cards`.
- [ ] Run `./Tools/verify-branch.sh > /tmp/static-cards-verify.log 2>&1`. It must print GREEN.
- [ ] Write the report to `reports/2026-12-20-claude-canvas-static-cards.md` in the main checkout. That folder is gitignored. Follow the format of `2026-12-20-claude-canvas-inspector.md`, with the complete verify output pasted at the end.
