# Inspector Implementation Plan (V2 Phase 2, slice 2a)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A persistent right-hand Inspector edits every control of the selected node, and its pin buttons choose which controls the card shows.

**Architecture:** `InspectorSections` is a pure value built from a node and the project. It holds the Parameters and Settings rows, each with a pinned flag, plus the card's control list, and unit tests cover it. `InspectorView` draws it with the existing `ParameterControl`, attached to the canvas with SwiftUI `.inspector`. Pins are written through `ProjectFile.setPinned`, one document write each.

**Tech Stack:** Swift 6, SwiftUI (macOS 26), Swift Testing, XCUITest.

**Spec:** `docs/v2/specs/2026-12-20-inspector-design.md`

## Global Constraints

- Worktree `.worktrees/canvas-inspector`, branch `claude/canvas-inspector`. Never in the main checkout.
- `BakeCanvas` imports `BakeGraph` only. It never renders and never touches the disk.
- Every user edit is one write to the document binding (`$project.edit { … }`), so one undo step.
- Accessibility identifiers:
  - `inspector` (the panel)
  - `row.<parameter>` (each row)
  - `pinToCard.<parameter>` (each pin button; `pin.<id>` is already taken by wiring pins)
  - `toggleInspector` (the toolbar button)
- Inspector: open by default, `@SceneStorage("inspectorShown")`, toolbar button `sidebar.trailing`, ⌥⌘I.
- The renderer never reads pins, so this slice can't change sound.
- Commits: `infra(BakeGraph): …`, `feat(BakeCanvas): …`, `test(BAKEUITests): …`. Run `swift build --package-path BakeCore` after each step. Commit with explicit paths, ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Build into scratch path `/tmp/bake-canvas-inspector` (SwiftPM) and DerivedData `/tmp/bake-dd-claude-canvas-inspector` (xcodebuild).

---

### Task 1: `setPinned`, and custom nodes that start pinned

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Editing/GraphEditing.swift` (after `setModulated`)
- Modify: `BakeCore/Sources/BakeGraph/Editing/CustomNodeEditing.swift` (`groupNodes`, `addCustomNode`)
- Test: `BakeCore/Tests/BakeGraphTests/PinEditingTests.swift`

**Interfaces:**
- Produces: `ProjectFile.setPinned(_ parameter: ParameterID, of node: NodeID, _ isPinned: Bool)`.

- [ ] **Step 1: Failing tests**

```swift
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
```

- [ ] **Step 2: Run them and watch them fail**

`swift test --package-path BakeCore --scratch-path /tmp/bake-canvas-inspector --filter PinEditingTests`. They should fail to compile, because `setPinned` doesn't exist yet.

- [ ] **Step 3: Implement**

In `GraphEditing.swift`, after `setModulated`:

```swift
    /// Shows a control on the card face (V2), or takes it off. Parameters the node doesn't have are ignored.
    public mutating func setPinned(_ parameter: ParameterID, of node: NodeID, _ isPinned: Bool) {
        guard let index = index(of: node), NodeCatalog.parameter(parameter, of: nodes[index], in: self) != nil else { return }
        nodes[index].setPinnedOnCard(parameter, isPinned)
    }
```

In `CustomNodeEditing.swift`:
- In `groupNodes`, after the `for (index, macro) in definition.macros.enumerated()` loop, add:
  ```swift
        // A new custom node shows all its controls on its card (V2).
        for control in definition.interface.controls { instance.setPinnedOnCard(control.id, true) }
  ```
- In `addCustomNode`, inside `for control in found.interface.controls { … }`, add `node.setPinnedOnCard(control.id, true)`.

- [ ] **Step 4: Run the BakeGraph suite**

`swift test … --filter BakeGraphTests`: everything should pass. If an older test expected a new custom instance to have no pins, update it to the new rule: new custom nodes start pinned. Mention this in the commit message.

- [ ] **Step 5: Commit**: `infra(BakeGraph): pin controls to cards; new custom nodes start pinned`

---

### Task 2: `InspectorSections`, the card face, and manual scenes

**Files:**
- Create: `BakeCore/Sources/BakeCanvas/Model/InspectorSections.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/ParameterControls.swift` (`MacroPage`'s control `ForEach`)
- Modify: `BakeCore/Sources/BakeCanvas/Model/ManualScenes.swift` (`project(named:)`)
- Test: `BakeCore/Tests/BakeCanvasTests/InspectorSectionsTests.swift`

**Interfaces:**
- Consumes: `setPinned` (Task 1).
- Produces: `public struct InspectorSections: Equatable, Sendable`, which has:
  - `title: String`
  - `parameters: [Row]` and `settings: [Row]`
  - `struct Row { parameter: ParameterDefinition; isPinned: Bool }`
  - `init(node: Node, in project: ProjectFile)`
  - `static func cardControls(of node: Node, in project: ProjectFile) -> [ParameterDefinition]`

- [ ] **Step 1: Failing tests**

```swift
import BakeGraph
import Testing
@testable import BakeCanvas

struct InspectorSectionsTests {
    private func filters(_ change: (inout ProjectFile, NodeID) -> Void = { _, _ in }) -> (ProjectFile, Node) {
        var project = ProjectFile()
        let id = project.addNode(.filters, at: CanvasPoint(x: 0, y: 0))
        change(&project, id)
        return (project, project.node(id)!)
    }

    @Test func controlsSplitIntoParametersAndSettings() {
        let (project, node) = filters()
        let sections = InspectorSections(node: node, in: project)
        #expect(sections.title == "Filters")
        #expect(Array(sections.parameters.map(\.parameter.id).prefix(5)) == ["type", "cutoff", "q", "drive", "phase"])
        #expect(sections.settings.map(\.parameter.id).contains("slope"))
        #expect(!sections.settings.map(\.parameter.id).contains("firTaps"), "FIR Length only shows for linear phase")
        #expect(sections.parameters.allSatisfy { !$0.isPinned } && sections.settings.allSatisfy { !$0.isPinned })
    }

    @Test func aSettingCanBringAControlBack() {
        let (project, node) = filters { $0.setParameter("phase", of: $1, to: .choice("linear")) }
        #expect(InspectorSections(node: node, in: project).settings.map(\.parameter.id).contains("firTaps"))
    }

    @Test func pinsAreMarkedAndTheCardFollowsPinOrder() {
        let (project, node) = filters {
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
        #expect(node.pinnedParameters == pageOne)
    }
}
```

(`ManualScenes` only exists in DEBUG builds, and `swift test` builds DEBUG.)

- [ ] **Step 2: Run them and watch them fail** (`--filter InspectorSectionsTests`). They should fail to compile.

- [ ] **Step 3: Implement `InspectorSections.swift`**

```swift
import BakeGraph

/// What the Inspector shows for one node: its controls, split into Parameters and Settings, each with its pin.
public struct InspectorSections: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let isPinned: Bool
    }

    public let title: String
    public let parameters: [Row]
    public let settings: [Row]

    /// Controls a setting has switched off are left out, as on the card.
    public init(node: Node, in project: ProjectFile) {
        title = project.definition(of: node)?.name ?? node.kind.title
        let pinned = Set(node.pinnedParameters)
        let rows = NodeCatalog.visibleParameters(of: node, in: project).map { Row(parameter: $0, isPinned: pinned.contains($0.id)) }
        parameters = rows.filter { $0.parameter.role == .macro }
        settings = rows.filter { $0.parameter.role == .setting }
    }

    /// The card face's controls: the pinned ones, in pin order, skipping any the node doesn't have or a setting hides.
    public static func cardControls(of node: Node, in project: ProjectFile) -> [ParameterDefinition] {
        let visible = Dictionary(NodeCatalog.visibleParameters(of: node, in: project).map { ($0.id, $0) }) { first, _ in first }
        return node.pinnedParameters.compactMap { visible[$0] }
    }
}
```

- [ ] **Step 4: The card face.** In `MacroPage` (`ParameterControls.swift`), replace
`ForEach(NodeCatalog.visibleParameters(of: node, in: project).filter { $0.role == .macro }, id: \.id) { parameter in`
with
`ForEach(InspectorSections.cardControls(of: node, in: project), id: \.id) { parameter in`

- [ ] **Step 5: Manual scenes.** In `ManualScenes.swift`, change `project(named:)` to the following. The switch's cases don't change; only its result is stored and passed on:

```swift
    public static func project(named name: String) -> ProjectFile? {
        let scene: ProjectFile? = switch name {
        case "quickstart": quickstart()
        case "empty": ProjectFile()
        case "card": card()
        case "pins": pins()
        case "clock": clock()
        case "batch": batch()
        case "group": group()
        default: nil
        }
        return scene.map(pinningPageOneControls)
    }

    /// The manual's screenshots still show V1 cards: every node pins its Page 1 controls.
    private static func pinningPageOneControls(_ scene: ProjectFile) -> ProjectFile {
        var project = scene
        for node in scene.nodes where node.pinnedParameters.isEmpty {
            for parameter in NodeCatalog.parameters(of: node, in: scene) where parameter.role == .macro {
                project.setPinned(parameter.id, of: node.id, true)
            }
        }
        return project
    }
```

- [ ] **Step 6: Run the BakeCanvas and BakeGraph suites.** Everything should pass.
- [ ] **Step 7: Commit**: `feat(BakeCanvas): cards show pinned controls; InspectorSections`

---

### Task 3: `InspectorView`, attached to the canvas

**Files:**
- Create: `BakeCore/Sources/BakeCanvas/Views/InspectorView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/WorkspaceView.swift` (state, `.inspector`, toolbar button)

**Interfaces:**
- Consumes: `InspectorSections` (Task 2), and `ParameterControl`, `ControlModulation` and `CardInputs.summaries(feeding:in:from:outputs:)` (all existing).

- [ ] **Step 1: Create `InspectorView.swift`**

```swift
import BakeGraph
import SwiftUI

/// The right-hand Inspector (V2): every control of the selected node, each with a pin that also puts it on the card.
struct InspectorView: View {
    /// The selected node as shown (slider previews applied); nil when nothing, or several nodes, are selected.
    let node: Node?
    @Binding var project: ProjectFile
    let model: CanvasModel
    var inputSummaries: [PinID: NodeSummary] = [:]

    var body: some View {
        Group {
            if let node {
                let sections = InspectorSections(node: node, in: project)
                let values = NodeCatalog.resolvedParameters(of: node, in: project)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(sections.title).font(.headline)
                        section("Parameters", sections.parameters, node: node, values: values)
                        if !sections.settings.isEmpty {
                            Divider()
                            section("Settings", sections.settings, node: node, values: values)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView("No Selection", systemImage: "slider.horizontal.3",
                                       description: Text("Select a node to see its controls."))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inspector")
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [InspectorSections.Row], node: Node, values: [ParameterID: ParameterValue]) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary)
        if rows.isEmpty {
            Text("None").font(.caption).foregroundStyle(.tertiary)
        }
        ForEach(rows, id: \.parameter.id) { row in
            InspectorRow(row: row, value: values[row.parameter.id], node: node, project: $project, model: model,
                         inputSummaries: inputSummaries)
        }
    }
}

/// One control and its pin: hollow = Inspector only, filled = on the card too.
private struct InspectorRow: View {
    let row: InspectorSections.Row
    let value: ParameterValue?
    let node: Node
    @Binding var project: ProjectFile
    let model: CanvasModel
    let inputSummaries: [PinID: NodeSummary]

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ParameterControl(
                parameter: row.parameter, value: value, node: node.id, project: $project, model: model,
                modulation: ControlModulation.of(row.parameter.id, on: node, inputs: inputSummaries)
            )
            Button(row.isPinned ? "Unpin from Card" : "Pin to Card", systemImage: row.isPinned ? "pin.fill" : "pin") {
                $project.edit { $0.setPinned(row.parameter.id, of: node.id, !row.isPinned) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(row.isPinned ? Color.pink : Color.secondary)
            .help(row.isPinned ? "Take \(row.parameter.name) off the card" : "Show \(row.parameter.name) on the card")
            .accessibilityIdentifier("pinToCard.\(row.parameter.id)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("row.\(row.parameter.id)")
    }
}
```

- [ ] **Step 2: Attach it in `WorkspaceView.swift`**
- Add `@SceneStorage("inspectorShown") private var isInspectorShown = true` next to the other `@State`s.
- Immediately before the `.toolbar {` that holds Add Node, add:

```swift
        .inspector(isPresented: $isInspectorShown) {
            let selected = model.selection.count == 1 ? model.selection.first.flatMap { shown.node($0) } : nil
            InspectorView(
                node: selected, project: canvas, model: model,
                inputSummaries: selected.map { CardInputs.summaries(feeding: $0, in: shown, from: summaries, outputs: outputSummaries) } ?? [:]
            )
            .inspectorColumnWidth(min: 240, ideal: 280, max: 420)
        }
```

- As the first item inside that `.toolbar {`:

```swift
            ToolbarItem(placement: .primaryAction) {
                Button("Inspector", systemImage: "sidebar.trailing") { isInspectorShown.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show or hide the Inspector (⌥⌘I)")
                    .accessibilityIdentifier("toggleInspector")
            }
```

- [ ] **Step 3: Build.** Run `swift build --package-path BakeCore --scratch-path /tmp/bake-canvas-inspector`, then the app with `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-canvas-inspector build`. Both must succeed, with no new warnings in these files.
- [ ] **Step 4: Run the BakeCanvas suite.** It must stay green.
- [ ] **Step 5: Commit**: `feat(BakeCanvas): Inspector with pin-to-card`

---

### Task 4: UI tests

**Files:**
- Modify: `BAKE/BAKEUITests/CanvasUITests.swift`

These launch and drive the real app on screen. Tell the owner before running them.

- [ ] **Step 1: Add a selection helper and the new test** (put the helper next to `addNode`):

```swift
    /// Selects a card by clicking its title, so the Inspector shows it.
    @MainActor
    private func select(_ card: XCUIElement, titled title: String) {
        card.staticTexts[title].firstMatch.click()
    }

    /// V2: the Inspector's pin puts a control on the card, and undo takes it off again.
    @MainActor
    func testPinningAControlPutsItOnTheCard() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        XCTAssertFalse(card.sliders["Cutoff"].exists, "a new card shows no controls")
        select(card, titled: "Filters")
        let pin = app.descendants(matching: .any)["inspector"].firstMatch.buttons["pinToCard.cutoff"]
        XCTAssertTrue(pin.waitForExistence(timeout: 2), "the Inspector doesn't show Filters")
        pin.click()
        XCTAssertTrue(card.sliders["Cutoff"].waitForExistence(timeout: 2), "pinning didn't put Cutoff on the card")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card.sliders["Cutoff"].waitForNonExistence(timeout: 2), "undo didn't take Cutoff off the card")
    }
```

- [ ] **Step 2: Move the three affected tests to the Inspector.** Replace their bodies as follows.

`testFIRLengthAppearsOnlyForLinearPhase`:

```swift
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let phase = inspector.descendants(matching: .any)["row.phase"]
        let firLength = inspector.descendants(matching: .any)["row.firTaps"]
        XCTAssertTrue(phase.waitForExistence(timeout: 2))
        XCTAssertFalse(firLength.exists, "FIR Length shown for minimum phase")
        phase.popUpButtons.firstMatch.click()
        app.menuItems["Linear (FIR)"].firstMatch.click()
        XCTAssertTrue(firLength.waitForExistence(timeout: 2), "FIR Length missing for linear phase")
```

`testTypingAnExactValue`: after each `addNode` and `waitForExistence`, call `select(clock, titled: "Clock")` and `select(stepFX, titled: "Step FX")`. Then look up the fields in the Inspector: `app.descendants(matching: .any)["inspector"].firstMatch.textFields["value.bpm"]` and `…textFields["value.steps"]`. The rest of the test stays as it is.

`testTickingAParameterShowsItsModulationLane`: keep the Page 2 tick, since ticks move to the Inspector in 2b. Call `select(card, titled: "Filters")` first. After ticking, look for the lane in the Inspector:

```swift
        let lane = app.descendants(matching: .any)["inspector"].firstMatch.descendants(matching: .any)["modulation.cutoff"]
        XCTAssertTrue(lane.waitForExistence(timeout: 2), "no modulation lane under Cutoff")
        XCTAssertTrue(lane.label.contains("can reach"), "lane says \(lane.label)")
```

Keep the initial `XCTAssertFalse(card.descendants(matching: .any)["modulation.cutoff"].exists)`, and drop the second flip back to Page 1.

- [ ] **Step 3: Run**: `xcodebuild test -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-canvas-inspector -only-testing:BAKEUITests/CanvasUITests`. All tests must pass. If clicking a card title doesn't select the card, check `NodeCardView.header` for how selection is made (a tap gesture or the accessibility "Select" action), and use `card.perform(…)` or the header element instead. Don't change the app to suit the test without noting it in the report.
- [ ] **Step 4: Commit**: `test(BAKEUITests): the Inspector edits and pins controls`

---

### Task 5: Verify, push, report

- [ ] `./Tools/verify-branch.sh` must print GREEN.
- [ ] `git ls-remote --heads origin claude/canvas-inspector` must print nothing (the branch has never been pushed). Then push with `git push -u origin claude/canvas-inspector`, after the owner's OK.
- [ ] Write the report `reports/2026-12-20-claude-canvas-inspector.md` (gitignored) with:
  - a table of commits
  - the UI test results
  - the verify output
  - **Open Questions:** stale pins are skipped but stay in the document
  - **Next:** 2b (remove the flips, move ticks, Promote and trims into the Inspector, hide spawned pins that have no wire)
