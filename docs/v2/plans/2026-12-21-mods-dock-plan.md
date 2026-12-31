# Active Mods Dock Implementation Plan (V2 Phase 2, slice 2d)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A floating Dock shows every modulator as a teal diamond. Click a diamond to inspect it, hover to outline the cards it drives, drag it onto an Inspector row or a card to assign it, and use **+** to create a new modulator.

**Architecture:**
- **BakeGraph first, as one `infra:` commit:** an explicit list of quick modulator types, and `replaceModulation`.
- **BakeCanvas, a pure model file:** `ModulatorDrop` covers the drag payload, what a card's drop menu offers, and the set of cards to outline. It has unit tests.
- **BakeCanvas, the views:** the Dock (`ModsDockView`), a shared single-control drop modifier, and drop handlers on Inspector rows, on pinned controls and on the card itself.

**Tech Stack:** Swift 6, SwiftUI (macOS 26, `draggable`/`dropDestination` with `String` payloads), Swift Testing, XCUITest.

**Spec:** `docs/v2/specs/2026-12-21-mods-dock-design.md`, in the main checkout and uncommitted.

## Global Constraints

- **Where things go:**
  - Code goes on branch `claude/mods-dock`, in worktree `/Volumes/DEVELOPMENT/CODE/PROJECTS/AUDIO/BAKE/.worktrees/mods-dock`. Run every command from there.
  - **The spec, this plan and the report are uncommitted files in the main checkout** (`/Volumes/DEVELOPMENT/CODE/PROJECTS/AUDIO/BAKE`). Never `git add` them on the branch.
- **Scoped permission (from the approved spec):**
  - `BakeGraph/Editing/ModulatorEditing.swift`
  - `BakeCanvas/Model/CanvasModel.swift` and the new `BakeCanvas/Model/ModulatorDrop.swift`
  - `BakeCanvas/Views/ModsDockView.swift` (new), `InspectorView.swift`, `NodeCardView.swift`, `ParameterControls.swift` (the `MacroPage` pinned-control loop only) and `WorkspaceView.swift`
- **No changes** to the schema, the document format, the compiler or rendering.
- **Commands:**
  - SwiftPM: `--scratch-path /tmp/bake-mods-dock`
  - App: `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-mods-dock …`
- **Commits:** list explicit paths in both `git add` and `git commit`, and end the message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **One undo step:** every user action is one `$project.edit { … }`.
- **Payload:** `"bake-modulator:<uuid>"`, carried as plain text. Every drop handler ignores any other text.
- **Drops always use output `"out1"`.**
- **New identifiers:**
  - `modsDock`, `mod.<uuid>`
  - `addModulator`, `dockNewModulator.<kind>`
  - `dropChoice.<param>`
- **Hidden inside a custom node:** the Dock (`model.isEditingInside`).
- **UI tests:** they take over the owner's screen. Tell the owner before running them.

---

### Task 1: Quick types list and `replaceModulation` (`infra(BakeGraph)`)

**Files:**
- Modify: `BakeCore/Sources/BakeGraph/Editing/ModulatorEditing.swift`
- Modify: `BakeCore/Tests/BakeGraphTests/QuickModulatorTests.swift`

**Interfaces:**
- Produces:
  - `ProjectFile.quickModulatorKinds == [.lfo, .random, .macro, .clock]`
  - `mutating func replaceModulation(of target: NodeID, parameter: ParameterID, with output: PinRef) throws(ConnectionRejection)`

- [ ] **Step 1: Write the failing tests.**
  - In `QuickModulatorTests`, replace `onlySourcesThatNeedNoInputQualify` with:

```swift
    /// 2d: only sources that do something alone. Sample & Hold, Math, Logic, Quantizer, Envelope and the
    /// followers join in 2e, with inputs and taps.
    @Test func quickKindsAreTheRealSources() {
        #expect(ProjectFile.quickModulatorKinds == [.lfo, .random, .macro, .clock])
    }
```

  - Then append:

```swift
    /// Filters plus two quick LFOs; the first drives Cutoff.
    private func driven() throws -> (ProjectFile, filters: NodeID, first: NodeID, second: NodeID) {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: origin)
        let firstAdded = project.addQuickModulator(.lfo)
        let first = try #require(firstAdded)
        let secondAdded = project.addQuickModulator(.lfo)
        let second = try #require(secondAdded)
        try project.assign(PinRef(node: first, pin: "out1"), to: filters, parameter: "cutoff")
        return (project, filters, first, second)
    }

    @Test func replacingTakesOverFromAnotherModulator() throws {
        var (project, filters, _, second) = try driven()
        try project.replaceModulation(of: filters, parameter: "cutoff", with: PinRef(node: second, pin: "out1"))
        #expect(project.modulator(driving: filters, parameter: "cutoff") == PinRef(node: second, pin: "out1"))
        #expect(project.modulationEdges.count == 1)
    }

    @Test func replacingTakesOverFromACanvasWire() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: origin)
        let lfo = project.addNode(.lfo, at: origin)
        project.setModulated("q", of: filters, true)
        try project.connect(from: PinRef(node: lfo, pin: "out"), to: PinRef(node: filters, pin: "mod.q"))
        let added = project.addQuickModulator(.random)
        let modulator = try #require(added)
        try project.replaceModulation(of: filters, parameter: "q", with: PinRef(node: modulator, pin: "out1"))
        #expect(project.edge(into: PinRef(node: filters, pin: "mod.q")) == nil)
        #expect(project.modulator(driving: filters, parameter: "q") == PinRef(node: modulator, pin: "out1"))
    }

    @Test func replacingAFreeControlAssignsIt() throws {
        var (project, filters, _, second) = try driven()
        try project.replaceModulation(of: filters, parameter: "q", with: PinRef(node: second, pin: "out1"))
        #expect(project.modulator(driving: filters, parameter: "q") == PinRef(node: second, pin: "out1"))
        #expect(project.node(filters)?.modulated.contains("q") == true)
    }

    @Test func replacingWithTheSameSourceChangesNothing() throws {
        var (project, filters, first, _) = try driven()
        let before = project
        try project.replaceModulation(of: filters, parameter: "cutoff", with: PinRef(node: first, pin: "out1"))
        #expect(project == before)
    }

    @Test func aRejectedReplacementLeavesTheProjectAlone() throws {
        var (project, filters, _, second) = try driven()
        let before = project
        #expect(throws: ConnectionRejection.unknownPin) {
            try project.replaceModulation(of: filters, parameter: "nonsense", with: PinRef(node: second, pin: "out1"))
        }
        #expect(project == before)
    }
```

  - If `ProjectFile` isn't `Equatable`, compare `project.modulationEdges`, `project.edges` and `project.nodes` instead.
  - If `ConnectionRejection` isn't `Equatable`, use `#expect(throws: ConnectionRejection.self)`.

- [ ] **Step 2: Run them; they must fail.**
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-mods-dock --filter QuickModulatorTests`
  - Expected: compile error, "has no member 'replaceModulation'".

- [ ] **Step 3: Implement.**
  - In `ModulatorEditing.swift`, replace the body and comment of `quickModulatorKinds`:

```swift
    /// Modulation sources that work alone (2d). Sample & Hold, Math, Logic, Quantizer, Envelope and the
    /// followers join in 2e, when the Studio can wire their inputs and taps.
    public static var quickModulatorKinds: [NodeKind] { [.lfo, .random, .macro, .clock] }
```

  - Keep `defaultPins(of:)`, because `addQuickModulator` still uses it.
  - Append:

```swift
    /// Drives `parameter` of `target` from `output`, replacing whatever drives it now (a modulator or a
    /// canvas wire). Throws as `assign` does, leaving the project unchanged.
    public mutating func replaceModulation(of target: NodeID, parameter: ParameterID, with output: PinRef) throws(ConnectionRejection) {
        let input = PinRef(node: target, pin: NodeCatalog.modulationPinID(for: parameter))
        if modulationEdge(into: input)?.from == output { return }
        var changed = self
        changed.modulationEdges.removeAll { $0.to == input }
        changed.edges.removeAll { $0.to == input }
        try changed.assign(output, to: target, parameter: parameter)
        self = changed
    }
```

- [ ] **Step 4: Run** `swift test --package-path BakeCore --scratch-path /tmp/bake-mods-dock --filter "BakeGraphTests"`. Expected: all pass.
- [ ] **Step 5: Commit.** `infra(BakeGraph): quick modulators are the real sources; replaceModulation`, with the two paths.

---

### Task 2: Drop logic and canvas state (`BakeCanvas` model)

**Files:**
- Create: `BakeCore/Sources/BakeCanvas/Model/ModulatorDrop.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Model/CanvasModel.swift`
- Create: `BakeCore/Tests/BakeCanvasTests/ModulatorDropTests.swift`

**Interfaces:**
- Produces:
  - `enum ModulatorDrop`:
    - `static func payload(for: NodeID) -> String`
    - `static func modulator(in: String) -> NodeID?`
    - `struct Choice: Equatable, Sendable { parameter: ParameterDefinition; source: InspectorSections.ModulationSource }`
    - `static func choices(on: Node, in: ProjectFile) -> [Choice]`
    - `static func targets(of: NodeID?, in: ProjectFile) -> Set<NodeID>`
  - On `CanvasModel`:
    - `hoveredModulator: NodeID?`
    - `isRenamingModulator: Bool`

- [ ] **Step 1: Write the failing tests** in `ModulatorDropTests.swift`:

```swift
import BakeGraph
import Foundation
import Testing
@testable import BakeCanvas

struct ModulatorDropTests {
    @Test func thePayloadRoundTripsAndOtherTextIsIgnored() {
        let id = NodeID()
        #expect(ModulatorDrop.modulator(in: ModulatorDrop.payload(for: id)) == id)
        #expect(ModulatorDrop.modulator(in: "hello") == nil)
        #expect(ModulatorDrop.modulator(in: "bake-modulator:not-a-uuid") == nil)
        #expect(ModulatorDrop.modulator(in: id.rawValue.uuidString) == nil)
    }

    @Test func aCardOffersFreeControlsFirstThenDrivenOnes() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint())
        let added = project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        let node = try #require(project.node(filters))
        let choices = ModulatorDrop.choices(on: node, in: project)
        let ids = choices.map(\.parameter.id)
        #expect(Array(ids.prefix(3)) == ["type", "q", "drive"], "free controls first, in catalog order")
        #expect(ids.last == "cutoff")
        #expect(choices.last?.source == .modulator(modulator, name: "LFO 1"))
        #expect(Set(ids) == Set(InspectorSections(node: node, in: project).modulation.map(\.parameter.id)))
    }

    @Test func aCardWithNothingToModulateOffersNothing() throws {
        var project = ProjectFile()
        let print = project.addNode(.print, at: CanvasPoint())
        let node = try #require(project.node(print))
        #expect(ModulatorDrop.choices(on: node, in: project).isEmpty)
    }

    @Test func hoveringOutlinesTheCardsAModulatorDrives() throws {
        var project = ProjectFile()
        let filters = project.addNode(.filters, at: CanvasPoint())
        let delay = project.addNode(.delay, at: CanvasPoint())
        _ = project.addNode(.reverb, at: CanvasPoint())
        let added = project.addQuickModulator(.random)
        let modulator = try #require(added)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "cutoff")
        try project.assign(PinRef(node: modulator, pin: "out1"), to: filters, parameter: "q")
        let delayControl = try #require(InspectorSections(node: try #require(project.node(delay)), in: project).modulation.first)
        try project.assign(PinRef(node: modulator, pin: "out1"), to: delay, parameter: delayControl.parameter.id)
        #expect(ModulatorDrop.targets(of: modulator, in: project) == [filters, delay])
        #expect(ModulatorDrop.targets(of: nil, in: project).isEmpty)
    }
}
```

  - If Print has controls that can be modulated, use `.audio` in `aCardWithNothingToModulateOffersNothing`. Check this with `InspectorSections(...).modulation.isEmpty` before relying on it.
  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-mods-dock --filter ModulatorDropTests`
  - Expected: compile error, "cannot find 'ModulatorDrop'".

- [ ] **Step 2: Implement `ModulatorDrop.swift`.**

```swift
import BakeGraph
import Foundation

/// Dragging a modulator from the Dock (V2): what the drag carries, and what a drop on a card offers.
public enum ModulatorDrop {
    private static let prefix = "bake-modulator:"

    /// Plain text, so the drag needs no custom type declared by the app.
    public static func payload(for modulator: NodeID) -> String {
        prefix + modulator.rawValue.uuidString
    }

    /// The modulator a dropped string names; nil for any other text.
    public static func modulator(in text: String) -> NodeID? {
        guard text.hasPrefix(prefix), let uuid = UUID(uuidString: String(text.dropFirst(prefix.count))) else { return nil }
        return NodeID(uuid)
    }

    /// One control a drop on a card can drive, and what drives it now.
    public struct Choice: Equatable, Sendable {
        public let parameter: ParameterDefinition
        public let source: InspectorSections.ModulationSource
    }

    /// The card's modulatable controls: free ones first, then driven ones, each in catalog order.
    public static func choices(on node: Node, in project: ProjectFile) -> [Choice] {
        let all = InspectorSections(node: node, in: project).modulation.map { Choice(parameter: $0.parameter, source: $0.source) }
        return all.filter { $0.source == .none } + all.filter { $0.source != .none }
    }

    /// The cards a modulator drives: outlined while the pointer is over its diamond.
    public static func targets(of modulator: NodeID?, in project: ProjectFile) -> Set<NodeID> {
        guard let modulator else { return [] }
        return Set(project.modulatorTargets(of: modulator).map(\.target))
    }
}
```

- [ ] **Step 3: Add to `CanvasModel`**, next to `inspectedModulator`:

```swift
    /// The Dock diamond under the pointer (V2): the cards it drives are outlined.
    public var hoveredModulator: NodeID?
    /// Set by the Dock's Rename…: the modulator view focuses its name field, then clears it.
    public var isRenamingModulator = false
```

- [ ] **Step 4: Run** `swift test --package-path BakeCore --scratch-path /tmp/bake-mods-dock --filter BakeCanvasTests`. Expected: all pass.
- [ ] **Step 5: Commit.** `feat(BakeCanvas): modulator drop payload, card choices and highlight set`, with the three paths.

---

### Task 3: The Dock, hover outline and rename focus

**Files:**
- Create: `BakeCore/Sources/BakeCanvas/Views/ModsDockView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/WorkspaceView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/NodeCardView.swift`
- Modify: `BakeCore/Sources/BakeCanvas/Views/InspectorView.swift` (`ModulatorNameField` only)
- Modify: `BakeCore/Tests/BakeCanvasTests/NodeCardEqualityTests.swift`

**Interfaces:**
- Consumes: `ModulatorDrop.payload/targets`, `model.hoveredModulator`, `model.isRenamingModulator`, `model.inspectedModulator`, `ProjectFile.quickModulatorKinds`, `addQuickModulator`, `modulatorTargets`, `removeModulator`.
- Produces:
  - `ModsDockView(project:model:showInspector:)`
  - `NodeCardView.isModulationHighlighted: Bool`, compared in `==`

- [ ] **Step 1: Write the failing test.** In `NodeCardEqualityTests`:
  - Add a `highlighted: Bool = false` parameter to `card(...)`, passed as `isModulationHighlighted: highlighted` after `hiddenPins:`.
  - Add the test:

```swift
    @Test func hoveringAModulatorRedrawsTheCardsItDrives() {
        let model = CanvasModel()
        let node = Node(kind: .filters, parameters: NodeCatalog.defaultParameters(for: .filters))
        #expect(card(node, model: model) != card(node, model: model, highlighted: true))
    }
```

  - Run: `swift test --package-path BakeCore --scratch-path /tmp/bake-mods-dock --filter NodeCardEqualityTests`
  - Expected: compile error, "extra argument 'isModulationHighlighted'".

- [ ] **Step 2: Highlight on the card** (`NodeCardView.swift`).
  - Add after `hiddenPins`:
    ```swift
    /// The Dock diamond under the pointer drives this card (V2): a teal outline.
    var isModulationHighlighted = false
    ```
  - Append to `==`: `&& lhs.isModulationHighlighted == rhs.isModulationHighlighted`.
  - After the existing border `.overlay(...)`, add:

```swift
        .overlay {
            if isModulationHighlighted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(SignalType.control.color, lineWidth: 3)
                    .padding(-4)
                    .allowsHitTesting(false)
            }
        }
```

- [ ] **Step 3: The Dock** (`ModsDockView.swift`).

```swift
import BakeGraph
import SwiftUI

/// The Active Mods Dock (V2): one diamond per modulator, and + for a new one. Click to inspect, hover to
/// outline what it drives, drag onto a control to assign it.
struct ModsDockView: View {
    @Binding var project: ProjectFile
    let model: CanvasModel
    /// Opens the Inspector when a diamond is clicked while it's hidden.
    let showInspector: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(project.modulators, id: \.id) { modulator in
                diamond(modulator)
            }
            Menu("Add Modulator", systemImage: "plus") {
                Menu("New Modulator") {
                    ForEach(ProjectFile.quickModulatorKinds, id: \.self) { kind in
                        Button(kind.title) {
                            var added: NodeID?
                            $project.edit { added = $0.addQuickModulator(kind) }
                            if let added { inspect(added) }
                        }
                        .accessibilityIdentifier("dockNewModulator.\(kind.rawValue)")
                    }
                }
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Add a modulator")
            .accessibilityIdentifier("addModulator")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Modulators")
        .accessibilityIdentifier("modsDock")
    }

    private func diamond(_ modulator: Node) -> some View {
        let name = project.definition(of: modulator)?.name ?? "Modulator"
        let isInspected = model.inspectedModulator == modulator.id
        return Button { inspect(modulator.id) } label: {
            VStack(spacing: 2) {
                Image(systemName: isInspected ? "diamond.fill" : "diamond")
                    .font(.title3)
                    .foregroundStyle(SignalType.control.color)
                Text(name).font(.caption2).lineLimit(1)
            }
            .frame(minWidth: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { model.hoveredModulator = modulator.id }
            else if model.hoveredModulator == modulator.id { model.hoveredModulator = nil }
        }
        .draggable(ModulatorDrop.payload(for: modulator.id)) {
            Label(name, systemImage: "diamond.fill").foregroundStyle(SignalType.control.color).padding(4)
        }
        .contextMenu {
            Button("Inspect") { inspect(modulator.id) }
            Button("Rename…") {
                inspect(modulator.id)
                model.isRenamingModulator = true
            }
            Divider()
            Button("Delete Modulator", role: .destructive) { delete(modulator.id) }
        }
        .help("\(name): click to inspect, drag onto a control to modulate it")
        .accessibilityLabel(name)
        .accessibilityAddTraits(isInspected ? .isSelected : [])
        .accessibilityIdentifier("mod.\(modulator.id.rawValue.uuidString)")
    }

    private func inspect(_ id: NodeID) {
        model.inspectedModulator = id
        showInspector()
    }

    /// As the Inspector's Delete Modulator: untick its targets so no empty pins are left. One undo step.
    private func delete(_ id: NodeID) {
        $project.edit { project in
            for target in project.modulatorTargets(of: id) {
                project.setModulated(target.parameter, of: target.target, false)
            }
            project.removeModulator(id)
        }
        if model.inspectedModulator == id { model.inspectedModulator = nil }
        if model.hoveredModulator == id { model.hoveredModulator = nil }
    }
}
```

  - If `$project.edit`'s closure can't capture and set the outer `var added` because it's non-escaping, that's fine. It runs synchronously, so `added` is set by the time it returns.
  - If the compiler disagrees anyway, read the new ID after the edit with `project.modulators.last?.id`.

- [ ] **Step 4: Wire the Dock into `WorkspaceView`.**
  - After `.overlay(alignment: .top) { … InsideBar … }`, add:

```swift
        .overlay(alignment: .bottomTrailing) {
            // Modulators belong to the patch: the Dock hides while editing inside a custom node.
            if editing == nil {
                ModsDockView(project: $project, model: model, showInspector: { isInspectorShown = true })
                    .padding(16)
            }
        }
```

  - In the card's `NodeCardView(...)` call, add after `hiddenPins:`:
    ```swift
    isModulationHighlighted: highlighted.contains(node.id),
    ```
  - Then, before the `ZStack`, next to the other `let`s:
    ```swift
    let highlighted = ModulatorDrop.targets(of: model.hoveredModulator, in: project)
    ```

- [ ] **Step 5: Rename focus** (`InspectorView.swift`, `ModulatorNameField`).
  - Give it `let model: CanvasModel` and `@FocusState private var isFocused: Bool`.
  - Add `.focused($isFocused)`, and:

```swift
            .onAppear { draft = name; takeRenameRequest() }
            .onChange(of: model.isRenamingModulator) { takeRenameRequest() }
```

```swift
    /// The Dock's Rename… asks for the name field once.
    private func takeRenameRequest() {
        guard model.isRenamingModulator else { return }
        model.isRenamingModulator = false
        isFocused = true
    }
```

  - Update the one call site in `modulatorView` to pass `model: model`.
  - Remove the `.onAppear { draft = name }` it replaces.

- [ ] **Step 6: Build and test.**
  - Run `swift test --package-path BakeCore --scratch-path /tmp/bake-mods-dock --filter "BakeCanvasTests"`. Expected: all pass.
  - Build the app with `xcodebuild … build`. Expected: BUILD SUCCEEDED.
- [ ] **Step 7: Commit.** `feat(BakeCanvas): the Active Mods Dock`, with the five paths.

---

### Task 4: Drop targets

**Files:**
- Modify: `BakeCore/Sources/BakeCanvas/Views/ModsDockView.swift` (add the shared modifier)
- Modify: `BakeCore/Sources/BakeCanvas/Views/InspectorView.swift` (`InspectorRow`)
- Modify: `BakeCore/Sources/BakeCanvas/Views/ParameterControls.swift` (`MacroPage`'s pinned-control `ForEach`)
- Modify: `BakeCore/Sources/BakeCanvas/Views/NodeCardView.swift` (card drop and menu)

**Interfaces:**
- Consumes: `ModulatorDrop.modulator(in:)`, `ModulatorDrop.choices(on:in:)`, `replaceModulation(of:parameter:with:)`.
- Produces: `View.modulatorDrop(onto parameter: ParameterDefinition, of node: NodeID, project: Binding<ProjectFile>)`.

- [ ] **Step 1: The single-control drop modifier.** Append to `ModsDockView.swift`:

```swift
extension View {
    /// Dropping a Dock diamond here drives this control (replacing what drove it). Controls that can't be
    /// modulated, and any other dropped text, are left to the views around them.
    func modulatorDrop(onto parameter: ParameterDefinition, of node: NodeID, project: Binding<ProjectFile>) -> some View {
        modifier(ModulatorDropTarget(parameter: parameter, node: node, project: project))
    }
}

private struct ModulatorDropTarget: ViewModifier {
    let parameter: ParameterDefinition
    let node: NodeID
    @Binding var project: ProjectFile
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if parameter.isModulatable {
            content
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(SignalType.control.color, lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }
                .dropDestination(for: String.self) { texts, _ in
                    guard let modulator = texts.lazy.compactMap(ModulatorDrop.modulator(in:)).first else { return false }
                    var accepted = false
                    $project.edit { project in
                        accepted = (try? project.replaceModulation(of: node, parameter: parameter.id,
                                                                   with: PinRef(node: modulator, pin: "out1"))) != nil
                    }
                    return accepted
                } isTargeted: { isTargeted = $0 }
        } else {
            content
        }
    }
}
```

- [ ] **Step 2: Inspector rows.**
  - In `InspectorRow.body`, add `.modulatorDrop(onto: row.parameter, of: node.id, project: $project)` after `.accessibilityIdentifier("row.\(row.parameter.id)")`.
  - The modulator view's own rows don't use `InspectorRow`, so they don't accept drops.

- [ ] **Step 3: Pinned controls on the card.**
  - In `MacroPage` (`ParameterControls.swift`), on the `ParameterControl(...)` inside `ForEach(InspectorSections.cardControls…)`, add `.modulatorDrop(onto: parameter, of: node.id, project: $project)`.

- [ ] **Step 4: The rest of the card** (`NodeCardView.swift`).
  - Add state:

```swift
    /// A Dock diamond dropped on the card away from a pinned control: which modulator, and where.
    @State private var pendingDrop: PendingModulatorDrop?
```

  - Add a private type at file scope:

```swift
private struct PendingModulatorDrop: Identifiable {
    let id = UUID()
    let modulator: NodeID
    let location: CGPoint
}
```

  - After the existing `.dropDestination(for: URL.self) { … }`, add:

```swift
        .dropDestination(for: String.self) { texts, location in
            guard let modulator = texts.lazy.compactMap(ModulatorDrop.modulator(in:)).first,
                  !ModulatorDrop.choices(on: node, in: project).isEmpty else { return false }
            pendingDrop = PendingModulatorDrop(modulator: modulator, location: location)
            return true
        }
        .popover(item: $pendingDrop, attachmentAnchor: .rect(.rect(CGRect(origin: pendingDrop?.location ?? .zero, size: .zero)))) { drop in
            ModulatorDropMenu(node: node, modulator: drop.modulator, project: $project) { pendingDrop = nil }
        }
```

  - Add `ModulatorDropMenu` at file scope:

```swift
/// Which of the card's controls a dropped modulator drives: free ones first, then driven ones with their source.
private struct ModulatorDropMenu: View {
    let node: Node
    let modulator: NodeID
    @Binding var project: ProjectFile
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Modulate").font(.caption).foregroundStyle(.secondary).padding(.bottom, 2)
            ForEach(ModulatorDrop.choices(on: node, in: project), id: \.parameter.id) { choice in
                Button {
                    $project.edit { try? $0.replaceModulation(of: node.id, parameter: choice.parameter.id,
                                                              with: PinRef(node: modulator, pin: "out1")) }
                    dismiss()
                } label: {
                    Text(label(for: choice)).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("dropChoice.\(choice.parameter.id)")
            }
        }
        .padding(10)
        .frame(minWidth: 180)
    }

    private func label(for choice: ModulatorDrop.Choice) -> String {
        switch choice.source {
        case .none: choice.parameter.name
        case .modulator(_, let name): "\(choice.parameter.name) — \(name)"
        case .canvasWire: "\(choice.parameter.name) — canvas wire"
        }
    }
}
```

- [ ] **Step 5: Build and test.**
  - Run `swift build --package-path BakeCore --scratch-path /tmp/bake-mods-dock`. Expected: no errors.
  - Run `swift test … --filter "BakeCanvasTests|BakeGraphTests"`. Expected: all pass.
  - Build the app. Expected: BUILD SUCCEEDED.
- [ ] **Step 6: Commit.** `feat(BakeCanvas): drop Dock diamonds on controls and cards`, with the four paths.

---

### Task 5: UI tests

**Files:**
- Modify: `BAKE/BAKEUITests/CanvasUITests.swift`

- [ ] **Step 1: Add the tests.**

```swift
    /// V2 (2d): + in the Dock adds an unassigned modulator and inspects it; clicking its diamond comes back to it.
    @MainActor
    func testTheDockAddsAndInspectsModulators() {
        let app = launchWithNewDocument()
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 2), "no Dock")
        dock.descendants(matching: .any)["addModulator"].firstMatch.click()
        app.menuItems["New Modulator"].firstMatch.hover()
        let lfo = app.menuItems["dockNewModulator.lfo"].firstMatch
        XCTAssertTrue(lfo.waitForExistence(timeout: 2))
        lfo.click()

        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let name = inspector.textFields["modulatorName"]
        XCTAssertTrue(name.waitForExistence(timeout: 2), "the new modulator isn't inspected")
        XCTAssertEqual(name.value as? String, "LFO 1")
        let diamond = dock.buttons["LFO 1"].firstMatch
        XCTAssertTrue(diamond.exists, "no LFO 1 diamond")

        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        XCTAssertTrue(name.waitForNonExistence(timeout: 2), "selecting a card should leave the modulator view")
        diamond.click()
        XCTAssertTrue(name.waitForExistence(timeout: 2), "clicking the diamond didn't inspect it")
    }

    /// V2 (2d): drag a diamond onto Cutoff's Inspector row to assign it.
    @MainActor
    func testDraggingADiamondOntoARowAssignsIt() {
        let app = launchWithNewDocument()
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        dock.descendants(matching: .any)["addModulator"].firstMatch.click()
        app.menuItems["New Modulator"].firstMatch.hover()
        app.menuItems["dockNewModulator.random"].firstMatch.click()
        select(card, titled: "Filters")

        let inspector = app.descendants(matching: .any)["inspector"].firstMatch
        let row = inspector.descendants(matching: .any)["row.cutoff"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        dock.buttons["Random 1"].firstMatch.press(forDuration: 0.5, thenDragTo: row)
        let source = inspector.descendants(matching: .any)["modulator.cutoff"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 3), "the drop didn't assign Random 1 to Cutoff")
        XCTAssertEqual(source.label, "Random 1")
    }

    /// V2 (2d): modulators belong to the patch; the Dock hides inside a custom node.
    @MainActor
    func testTheDockHidesInsideACustomNode() {
        let app = launchWithNewDocument()
        let dock = app.descendants(matching: .any)["modsDock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 2))
        addNode("Filters", from: "Effects", in: app)
        let card = app.descendants(matching: .any)["node.filters"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 2))
        select(card, titled: "Filters")
        app.typeKey("g", modifierFlags: [.command])
        let custom = app.descendants(matching: .any)["node.custom"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 2), "grouping didn't make a custom node")
        custom.staticTexts.firstMatch.doubleClick()
        XCTAssertTrue(dock.waitForNonExistence(timeout: 2), "the Dock shows inside a custom node")
    }
```

  - **Before Step 2, check the grouping shortcut.** Search for `"g"` in `CanvasCommands.swift`. If grouping isn't ⌘G, use its real shortcut, or its menu item via `app.menuBars.menuItems[...]`.

- [ ] **Step 2: Run.**
  - Tell the owner first: these tests take over the screen.
  - Run: `xcodebuild test … -derivedDataPath /tmp/bake-dd-claude-mods-dock -only-testing:BAKEUITests/CanvasUITests > /tmp/mods-dock-ui.log 2>&1`
  - Use a 600 s timeout. The 2c run hung finalising after all its tests had reported, so read the per-test results from the log.
  - Expected: 17 tests, 0 failures.
  - **If only the drag test fails**, and the failure is that the drag never starts or never lands:
    - Try `press(forDuration: 1.0, thenDragTo:)` once.
    - If that also fails, delete that test and record it in the report: XCUITest can't drive this SwiftUI drag, the logic is covered by `ModulatorDropTests` and the replace tests, and the owner checked it by hand.
    - Never weaken the app to make a test pass.
- [ ] **Step 3: Commit.** `test(BAKEUITests): the Active Mods Dock`, with the one path.

---

### Task 6: Verify, push, report, merge

- [ ] Run `git fetch origin`, then `git ls-remote --heads origin claude/mods-dock`. It must be empty.
- [ ] Ask the owner, then `git push -u origin claude/mods-dock`.
- [ ] Run `./Tools/verify-branch.sh > /tmp/mods-dock-verify.log 2>&1`. It must print GREEN.
- [ ] **Report:** `reports/2026-12-21-claude-mods-dock.md` in the main checkout, uncommitted.
  - Same format as the 2c report, with the complete verify output.
  - Spec and plan paths point to the main checkout's uncommitted files.
  - **Open Questions:**
    - the 2e list of types to add (Sample & Hold, Math, Logic, Quantizer, Envelope, followers)
    - choosing between multiple outputs on a drop (2e)
    - grouping still drops modulator assignments
- [ ] **Merge,** with the owner's OK:
  1. Temporary worktree from `origin/main`.
  2. `git merge --no-ff` with the Co-Authored-By line.
  3. Check that the merge tree equals the branch tree.
  4. `git push origin HEAD:main`.
  5. Fast-forward the main checkout with `--ff-only`. The untracked spec, plan and `docs/` folders are left alone; none of them exist on the branch, so the fast-forward can't collide with them.
  6. Remove the temporary worktree.
