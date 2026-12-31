# Modulator Taps Implementation Plan (V2 Phase 2, slice 2e-2)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A modulator listens to canvas audio through **Tap Audio From**, with no wire on the canvas. Loops are refused when you edit, not at compile time. New Modulator gains Envelope and the four followers.

**Architecture:**
- **Loop checks** treat modulators as nodes in one graph: canvas wires, taps (canvas → modulator) and assignments (modulator → canvas). They reuse `ProjectFile.reach` and `orderingEdges()` from `Compiler/FeedbackLoops.swift`, so Feedback return wires are left out exactly as the scheduler leaves them out.
- **The flattener** compiles only the modulators that have an assignment.
- **The canvas** gets a pure `ModulatorTaps` model, a Taps section in the modulator Inspector, and drops refused when they would loop. A drag in flight is tracked as `CanvasModel.draggedOutput`.

**Tech Stack:** Swift 6, SwiftUI (macOS 26), Swift Testing, XCUITest.

**Spec:** `docs/v2/specs/2026-12-23-modulator-taps-design.md` (main checkout, staged, not committed)

## Decisions made while planning (2026-12-24)

1. **+ Mod ▸ New Modulator ▸ a follower** (Inspector) creates the modulator, taps it and assigns it, all in one edit.
   - The tap is the audio source wired into the target card's first audio input. That source is upstream, so it can't loop.
   - With nothing wired there, the follower is left untapped. The patch then shows its missing-input error until a source is chosen, and the Taps row reads "Choose a source" in orange.
2. **Quick follower outputs are named with `NodeCatalog.label`:**
   - Pitch Follower → **Out, Confidence**
   - Transient Detector → **Out, Strength**
   - This replaces the spec's "Pitch", so the spec's test uses "Out".
3. **+ Mod's list of existing modulators greys out any that would loop**, labelled "(would loop)". This applies spec option A to the menu. Otherwise `try?` would fail silently.

## Global Constraints

- **Where things go:**
  - Worktree `.worktrees/modulator-taps`, branch `claude/modulator-taps`, cut from `main` at `61d1816`.
  - Commit code only. This plan, the spec and the report stay uncommitted in the main checkout.
- **Commits:**
  - List explicit paths in both `git add` and `git commit -F - <paths>`.
  - End each message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **BakeGraph:**
  - `Editing/*` and `Compiler/*` are protected infra. The spec is the scoped permission for `Editing/ModulatorEditing.swift` and `Compiler/CustomNodeFlattener.swift`, and nothing else in them.
  - Each BakeGraph change lands as its own `infra:` commit with its own tests, before any canvas code.
- **BakeCanvas:** depends on BakeGraph only.
- **Undo:** every user edit is one `$project.edit` (one undo step).
- **Builds and tests:** use `--scratch-path /tmp/bake-modtaps` for SwiftPM, and `-derivedDataPath /tmp/bake-dd-claude-modtaps` for xcodebuild.
- **Sound:** saved sound must not change. `ModulatorRenderTests` and `ModulationGoldenTests` must stay green.

Run all commands from `.worktrees/modulator-taps/BakeCore` unless a step says otherwise.

### Task 0: Worktree

- [ ] `git -C <main> worktree add .worktrees/modulator-taps -b claude/modulator-taps main`
- [ ] `git ls-remote --heads origin claude/modulator-taps` must print nothing. If it prints a branch, stop and ask.
- [ ] Baseline: `swift build --package-path . --scratch-path /tmp/bake-modtaps` succeeds.

---

### Task 1: Loop checks (`infra:`)

**Files:**
- Modify: `Sources/BakeGraph/Editing/ModulatorEditing.swift`
- Test: `Tests/BakeGraphTests/ModulatorEditingTests.swift`

**Interfaces:**
- Produces:
  - `public func wouldLoop(tapping source: PinRef, into port: PinRef) -> Bool`
  - `public func wouldLoop(assigning output: PinRef, to target: NodeID) -> Bool`
- Behaviour changes:
  - `setTap` throws `.cycle` for a looping source.
  - `assign` throws `.cycle`.
  - `replaceModulation` inherits the throw and is left unchanged on failure.

- [ ] **Step 1: Write the failing tests** (append inside `ModulatorEditingTests`):

```swift
    /// Audio → Filters → Delay → Bake, and a Follow (tap) modulator.
    private func tapRig() throws -> (project: ProjectFile, modulator: NodeID, audio: NodeID, filters: NodeID, delay: NodeID) {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let delay = graph.add(.delay, NodeCatalog.defaultParameters(for: .delay))
        let bake = graph.add(.print)
        graph.connect(audio, to: filters)
        graph.connect(filters, to: delay)
        graph.connect(delay, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.follower(in: &project))
        return (project, try #require(added), audio, filters, delay)
    }

    @Test func tappingDownstreamOfATargetWouldLoop() throws {
        var rig = try tapRig()
        let port = PinRef(node: rig.modulator, pin: "in1")
        try rig.project.assign(PinRef(node: rig.modulator, pin: "out1"), to: rig.filters, parameter: "cutoff")
        #expect(rig.project.wouldLoop(tapping: PinRef(node: rig.delay, pin: "out"), into: port))
        #expect(rig.project.wouldLoop(tapping: PinRef(node: rig.filters, pin: "out"), into: port))
        #expect(!rig.project.wouldLoop(tapping: PinRef(node: rig.audio, pin: "out"), into: port))
    }

    @Test func assigningUpstreamOfATapWouldLoop() throws {
        var rig = try tapRig()
        try rig.project.setTap(PinRef(node: rig.modulator, pin: "in1"), from: PinRef(node: rig.filters, pin: "out"))
        let output = PinRef(node: rig.modulator, pin: "out1")
        #expect(rig.project.wouldLoop(assigning: output, to: rig.filters), "the tapped card itself")
        #expect(rig.project.wouldLoop(assigning: output, to: rig.audio), "upstream of the tap")
        #expect(!rig.project.wouldLoop(assigning: output, to: rig.delay), "downstream of the tap")
    }
```

```swift
    @Test func unrelatedChainsDontLoop() throws {
        var rig = try tapRig()
        let otherAudio = rig.project.addNode(.audio, at: CanvasPoint(x: 0, y: 400))
        let otherFilters = rig.project.addNode(.filters, at: CanvasPoint(x: 300, y: 400))
        try rig.project.connect(from: PinRef(node: otherAudio, pin: "out"), to: PinRef(node: otherFilters, pin: "in"))
        try rig.project.setTap(PinRef(node: rig.modulator, pin: "in1"), from: PinRef(node: rig.delay, pin: "out"))
        #expect(!rig.project.wouldLoop(assigning: PinRef(node: rig.modulator, pin: "out1"), to: otherFilters))
    }

    /// Audio → Feedback → Filters → Bake, with Filters → Feedback.return closing the loop.
    @Test func aFeedbackReturnDoesntCount() throws {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let feedback = graph.add(.feedback, NodeCatalog.defaultParameters(for: .feedback))
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let bake = graph.add(.print)
        graph.connect(audio, to: feedback)
        graph.connect(feedback, to: filters)
        graph.connect(filters, to: feedback, "return")
        graph.connect(filters, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.follower(in: &project))
        let modulator = try #require(added)
        try project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: feedback, pin: "out"))
        // Filters reaches Feedback only through the return wire, which the scheduler doesn't order by.
        #expect(!project.wouldLoop(assigning: PinRef(node: modulator, pin: "out1"), to: filters))
    }

    @Test func loopingEditsThrowAndChangeNothing() throws {
        var rig = try tapRig()
        let output = PinRef(node: rig.modulator, pin: "out1")
        try rig.project.assign(output, to: rig.filters, parameter: "cutoff")
        let before = rig.project
        #expect(throws: ConnectionRejection.cycle) {
            try rig.project.setTap(PinRef(node: rig.modulator, pin: "in1"), from: PinRef(node: rig.delay, pin: "out"))
        }
        #expect(rig.project == before)

        rig.project.unlink(target: rig.filters, parameter: "cutoff")
        try rig.project.setTap(PinRef(node: rig.modulator, pin: "in1"), from: PinRef(node: rig.filters, pin: "out"))
        let tapped = rig.project
        #expect(throws: ConnectionRejection.cycle) { try rig.project.assign(output, to: rig.filters, parameter: "q") }
        #expect(rig.project == tapped)
        #expect(throws: ConnectionRejection.cycle) { try rig.project.replaceModulation(of: rig.filters, parameter: "cutoff", with: output) }
        #expect(rig.project == tapped)
    }
```

- [ ] **Step 2: Run them and see them fail:** `swift test --package-path . --scratch-path /tmp/bake-modtaps --filter ModulatorEditingTests`. They fail to compile because `wouldLoop` doesn't exist yet.
- [ ] **Step 3: Implement** in `ModulatorEditing.swift`:

```swift
    /// Canvas wires and modulation edges as one graph, without the Feedback back-edges (as the scheduler
    /// orders it): a modulator is a node, its taps feed it and its assignments leave it.
    private func modulationOrdering() -> [Edge] {
        var combined = self
        combined.edges += modulationEdges
        return combined.orderingEdges()
    }

    /// Whether feeding `port` from `source` would close a loop: `source` is downstream of something the modulator drives.
    public func wouldLoop(tapping source: PinRef, into port: PinRef) -> Bool {
        ProjectFile.reach(from: [port.node], along: modulationOrdering(), forward: true).contains(source.node)
    }

    /// Whether driving a control of `target` from `output` would close a loop: one of the modulator's tap
    /// sources is `target` or downstream of it.
    public func wouldLoop(assigning output: PinRef, to target: NodeID) -> Bool {
        ProjectFile.reach(from: [target], along: modulationOrdering(), forward: true).contains(output.node)
    }
```

  - In `assign`, after the `inputOccupied` check and before mutating: `if wouldLoop(assigning: output, to: target) { throw .cycle }`.
  - In `setTap`, after the type check: `if wouldLoop(tapping: source, into: port) { throw .cycle }`. When checking a replacement tap, run the check on a copy with the port's old tap removed, so an existing tap doesn't count against its own replacement.
  - `replaceModulation` needs no change.
- [ ] **Step 4: Run the tests again.** Expected: they pass, and the rest of BakeGraphTests stays green.
- [ ] **Step 5: Commit** (`infra: modulator taps and assignments refuse loops`), listing the two paths.

---

### Task 2: Unassigned modulators aren't compiled (`infra:`)

**Files:**
- Modify: `Sources/BakeGraph/Compiler/CustomNodeFlattener.swift` (`flatten`, the `only == nil` branch)
- Test: `Tests/BakeGraphTests/ModulatorCompileTests.swift`

- [ ] **Step 0: Check first (spec gate).** Run `grep -rn "modulators" Sources | grep -v Editing/ModulatorEditing`.
  - Expected hits: editing, `UpstreamFingerprints` (a fingerprint, not compiled output), `GraphIssues` text, `ProjectFile` coding, the flattener, and the Dock and Inspector views. None of these read a modulator's compiled output.
  - If anything else reads it, stop and report.
- [ ] **Step 1: Write the failing tests:**

```swift
    /// Audio → Filters → Bake with a quick Envelope Follower in the Dock.
    private func followerRig() throws -> (project: ProjectFile, modulator: NodeID, filters: NodeID) {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let filters = graph.add(.filters, NodeCatalog.defaultParameters(for: .filters))
        let bake = graph.add(.print)
        graph.connect(audio, to: filters)
        graph.connect(filters, to: bake)
        var project = graph.project
        let added = project.addModulator(definition: ModulatorFixture.follower(in: &project))
        return (project, try #require(added), filters)
    }

    @Test func anUnassignedUntappedFollowerCompiles() throws {
        let rig = try followerRig()
        #expect(CustomNodeFlattener.flatten(rig.project).errors.isEmpty)
        _ = try GraphCompiler.compile(rig.project, assets: oneSecondStereo)
    }

    @Test func anAssignedUntappedFollowerIsMissingItsInput() throws {
        var rig = try followerRig()
        try rig.project.assign(PinRef(node: rig.modulator, pin: "out1"), to: rig.filters, parameter: "cutoff")
        #expect(throws: (any Error).self) { try GraphCompiler.compile(rig.project, assets: oneSecondStereo) }
        // Tighten to the exact error after reading how GraphCompiler surfaces `missingInput`.
    }

    @Test func anUnassignedLFOLeavesTheCompiledGraphAlone() throws {
        var graph = TestGraph()
        let audio = graph.add(.audio)
        let bake = graph.add(.print)
        graph.connect(audio, to: bake)
        var with = graph.project
        with.addQuickModulator(.lfo)
        let plain = CustomNodeFlattener.flatten(graph.project).project
        let flat = CustomNodeFlattener.flatten(with).project
        #expect(flat.nodes == plain.nodes)
        #expect(flat.edges == plain.edges)
    }
```

- [ ] **Step 2: Run them and see them fail.** The first fails with `missingInput`, and the third with an extra LFO node.
- [ ] **Step 3: Implement.** Replace the merge in `flatten`:

```swift
        if only == nil {
            let found = modulatorErrors(project)
            guard found.isEmpty else { return Result(project: project, origin: [:], outputs: [:], errors: found) }
            // Only modulators that drive something compile (2e-2). An unassigned one can't change the sound,
            // and an untapped follower would otherwise fail the whole patch.
            let assigned = Set(project.modulators.map(\.id).filter { id in
                project.modulationEdges.contains { $0.from.node == id }
            })
            project.nodes += project.modulators.filter { assigned.contains($0.id) }
            project.edges += project.modulationEdges.filter { assigned.contains($0.from.node) || assigned.contains($0.to.node) }
            project.modulators = []
            project.modulationEdges = []
        }
```

- [ ] **Step 4: Run** `--filter "ModulatorCompileTests|ModulatorEditingTests|QuickModulatorTests"`, then all of BakeGraphTests. Everything passes.
- [ ] **Step 5: Commit** (`infra: leave unassigned modulators out of the compile`).

---

### Task 3: New Modulator kinds and the quick follower (`infra:`)

**Files:**
- Modify: `Sources/BakeGraph/Editing/ModulatorEditing.swift`
- Test: `Tests/BakeGraphTests/QuickModulatorTests.swift`

**Interfaces:**
- Produces:
  - `quickModulatorKinds` (13 kinds)
  - `public static func needsTap(_ kind: NodeKind) -> Bool`
  - `addQuickModulator` builds the follower rig

- [ ] **Step 1: Update and add tests:**

```swift
    @Test func quickKindsAreEveryModulationKind() {
        #expect(ProjectFile.quickModulatorKinds == [
            .lfo, .random, .macro, .clock, .envelope, .sampleAndHold, .math, .logic, .quantizer,
            .envelopeFollower, .pitchFollower, .transientDetector, .featureFollower,
        ])
    }

    @Test func onlyTheFollowersNeedATap() {
        #expect(ProjectFile.quickModulatorKinds.filter(ProjectFile.needsTap) == [.envelopeFollower, .pitchFollower, .transientDetector, .featureFollower])
    }

    @Test func aQuickPitchFollowerHasATapAndBothOutputs() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.pitchFollower)
        let modulator = try #require(added)
        let definition = try #require(project.modulator(modulator).flatMap { project.definition(of: $0) })
        let inputs = try #require(definition.inputCard)
        let outputs = try #require(definition.outputCard)
        let follower = try #require(definition.nodes.first { $0.kind == .pitchFollower })
        #expect(definition.inputPorts.map(\.name) == ["Tap"])
        #expect(definition.edges.contains(Edge(from: PinRef(node: inputs.id, pin: "in1"), to: PinRef(node: follower.id, pin: "in"))))
        #expect(definition.outputPorts.map(\.id) == ["out1", "out2"])
        #expect(definition.outputPorts.map(\.name) == ["Out", "Confidence"])
        #expect(definition.edges.contains(Edge(from: PinRef(node: follower.id, pin: "out"), to: PinRef(node: outputs.id, pin: "out1"))))
        #expect(definition.edges.contains(Edge(from: PinRef(node: follower.id, pin: "confidence"), to: PinRef(node: outputs.id, pin: "out2"))))
    }

    @Test func aQuickTransientDetectorHasOutAndStrength() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.transientDetector)
        let definition = try #require(added.flatMap(project.modulator).flatMap { project.definition(of: $0) })
        #expect(definition.outputPorts.map(\.name) == ["Out", "Strength"])
    }

    @Test func aQuickEnvelopeIsASourceWithOneOutput() throws {
        var project = ProjectFile()
        let added = project.addQuickModulator(.envelope)
        let definition = try #require(added.flatMap(project.modulator).flatMap { project.definition(of: $0) })
        #expect(definition.inputCard == nil)
        #expect(definition.outputPorts.map(\.id) == ["out1"])
    }
```

  Delete the old `quickKindsAreTheSourcesAndProcessors`. Keep `onlyTheProcessorsNeedAnInput`; it's unchanged.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement:**
  - `quickModulatorKinds` returns the list above. Update its doc comment: every modulation kind is in it now, which meets the condition set for 2d.
  - `public static func needsTap(_ kind: NodeKind) -> Bool { [.envelopeFollower, .pitchFollower, .transientDetector, .featureFollower].contains(kind) }`
  - `addQuickModulator`: when `needsTap(kind)`:
    - `outputs` = every control output of `defaultPins(of: kind)`, in order.
    - The Outputs card gets `CustomPort(id: "out\(n)", name: NodeCatalog.label(of: pin.id, on: source))`, with one edge per output.
    - Add `Node(kind: .customInput, ports: [CustomPort(id: "in1", name: "Tap")])` to `nodes`, plus the edge `in1 → source.in`.
    - Other kinds keep today's single `out1` named "Out".
- [ ] **Step 4: Run all of BakeGraphTests.** Everything passes.
- [ ] **Step 5: Commit** (`infra: New Modulator offers Envelope and the followers`).

---

### Task 4: A quick follower's tap renders like the wire

**Files:**
- Test: `Tests/BakeRenderTests/ModulatorRenderTests.swift`

- [ ] **Step 1: Add `aQuickFollowerTapRendersLikeTheWiredFollower`.** Copy `aFollowerTapRendersLikeTheWiredFollower`, but build the modulated patch like this:
  - `addQuickModulator(.envelopeFollower)`
  - `setTap(PinRef(node: m, pin: "in1"), from: audio.out)`
  - `assign(out1 → cutoff)`

  The quick rig's promoted controls stay at their defaults, so it matches the wired follower's defaults. Render both in 777-frame chunks: the output must be bit-identical, and different from the dry render.
- [ ] **Step 2: Add `unassignedModulatorsDontChangeTheSound`.** Add `addQuickModulator(.lfo)` and `addQuickModulator(.pitchFollower)` (untapped, unassigned) to `base`. The render must be bit-identical to the plain `base`.
- [ ] **Step 3: Run** `swift test --package-path . --scratch-path /tmp/bake-modtaps --filter "ModulatorRenderTests|ModulationGoldenTests"`. Everything passes.
- [ ] **Step 4: Commit** (`test(BakeRender): a quick follower's tap renders like the wire`).

---

### Task 5: `ModulatorTaps` and drop choices (BakeCanvas model)

**Files:**
- Create: `Sources/BakeCanvas/Model/ModulatorTaps.swift`
- Modify: `Sources/BakeCanvas/Model/ModulatorDrop.swift`
- Test: `Tests/BakeCanvasTests/ModulatorTapsTests.swift` (new), `Tests/BakeCanvasTests/ModulatorDropTests.swift`

**Interfaces:**

```swift
public enum ModulatorTaps {
    public struct Choice: Equatable, Sendable {
        public let source: PinRef
        public let name: String
        public let wouldLoop: Bool
    }
    /// The definition's input ports.
    public static func inputs(of modulator: NodeID, in project: ProjectFile) -> [CustomPort]
    /// Every audio output of every canvas node, in canvas order. Each is named after the card
    /// ("Audio 1"), or "Card › Output" when the card has more than one audio output.
    public static func choices(for port: PinRef, in project: ProjectFile) -> [Choice]
    public static func source(of port: PinRef, in project: ProjectFile) -> PinRef?
    /// What + Mod taps for a new follower on `target`: the source of the wire into its first audio input.
    public static func defaultTap(for target: NodeID, in project: ProjectFile) -> PinRef?
}
```

- The card name follows the existing Inspector convention: `project.definition(of: node)?.name ?? node.kind.title`. If the canvas numbers card titles ("Audio 1"), reuse that helper from `Presentation.swift`/`InspectorSections`. Don't add a new one.
- The output label uses `NodeCatalog.label(of:on:in:)`.
- `ModulatorDrop.choices(on:in:for output: PinRef? = nil)`: when `output` is given and `project.wouldLoop(assigning: output, to: node.id)`, return `[]`.

- [ ] **Step 1: Write the tests:**
  - canvas order and names, using Audio + Filters + Frequency Splitter (several audio outputs, so "Card › Low"-style names)
  - with the modulator assigned to Filters, Filters' output and everything after it are `wouldLoop`, and Audio's isn't
  - `source(of:)` follows `setTap`
  - `defaultTap` returns Audio's `out` for Filters, and nil for an unwired Filters
  - drop choices: with an output tapping Filters, `choices(on: filters, …, for: output)` is empty, and `choices(on: filters, …)` with no output is unchanged
- [ ] **Step 2: See them fail. Step 3: Implement. Step 4:** `swift test --filter "ModulatorTapsTests|ModulatorDropTests"` passes.
- [ ] **Step 5: Commit** (`feat(BakeCanvas): tap choices for a modulator's inputs`).

---

### Task 6: Taps in the modulator Inspector, and + Mod

**Files:**
- Modify: `Sources/BakeCanvas/Views/InspectorView.swift`

- [ ] **Step 1: The Taps section in `modulatorView`.** It goes after Edit Rig and before the Targets divider, and only when `ModulatorTaps.inputs(of:in:)` isn't empty:

```swift
        let ports = ModulatorTaps.inputs(of: modulator.id, in: shown)
        if !ports.isEmpty {
            Divider()
            Text("Taps").font(.caption).foregroundStyle(.secondary)
            ForEach(ports, id: \.id) { port in
                TapRow(port: PinRef(node: modulator.id, pin: port.id), name: port.name, project: $project)
            }
        }
```

  `TapRow` is a private struct:
  - `HStack { Text(name).font(.caption); Spacer(); Menu(label) { … } }`
  - The menu has `Button("None")`, `Divider()`, then a `Button` per choice. A looping choice is `.disabled(true)`, with "\(choice.name) (would loop)".
  - Each button runs `$project.edit { try? $0.setTap(port, from: source) }`.
  - The label is the current choice's name, or `Text("Choose a source").foregroundStyle(.orange)`.
  - Identifier: `tap.\(port.pin)`. The accessibility value is the label text, so the UI test can read "Filters".
- [ ] **Step 2: + Mod (`addModulationMenu`).**
  - For existing modulators, compute `let loops = project.wouldLoop(assigning: PinRef(node: modulator.id, pin: output.id), to: node.id)`. Then add `.disabled(loops)`, and append " (would loop)" to the label.
  - For New Modulator ▸ kind, inside the same edit closure:

```swift
                                guard let modulator = project.addQuickModulator(kind) else { return }
                                if ProjectFile.needsTap(kind), let source = ModulatorTaps.defaultTap(for: node.id, in: project) {
                                    try? project.setTap(PinRef(node: modulator, pin: "in1"), from: source)
                                }
                                try? project.assign(PinRef(node: modulator, pin: "out1"), to: node.id, parameter: parameter)
```

- [ ] **Step 3: Check it.** `XcodeRefreshCodeIssuesInFile` on `InspectorView.swift`, then `swift build`. Look at it in the app or a preview. A follower shows Taps with "Choose a source" in orange.
- [ ] **Step 4: Commit** (`feat(BakeCanvas): Tap Audio From in the modulator Inspector`).

---

### Task 7: The Dock's New Modulator, and refused drops

**Files:**
- Modify: `Sources/BakeCanvas/Views/ModsDockView.swift`, `Sources/BakeCanvas/Model/CanvasModel.swift`, `Sources/BakeCanvas/Views/NodeCardView.swift`, `Sources/BakeCanvas/Views/ParameterControls.swift` (line ~295), `Sources/BakeCanvas/Views/InspectorView.swift` (the `InspectorRow` drop, ~265)

- [ ] **Step 1: New Modulator's menu.**
  - `ForEach(ProjectFile.quickModulatorKinds.filter { !ProjectFile.needsTap($0) }) …`, then `Divider()`, then `ForEach(… .filter(ProjectFile.needsTap)) …`.
  - Identifiers stay `dockNewModulator.<kind>`.
- [ ] **Step 2: `add(_ kind:)`.** In the same edit:

```swift
        $project.edit { project in
            added = project.addQuickModulator(kind)
            guard let added, ProjectFile.needsTap(kind), model.selection.count == 1,
                  let card = model.selection.first.flatMap(project.node),
                  let pin = NodeCatalog.pins(of: card, in: project).first(where: { $0.direction == .output && $0.signal == .audio })
            else { return }
            let source = PinRef(node: card.id, pin: pin.id), port = PinRef(node: added, pin: "in1")
            if !project.wouldLoop(tapping: source, into: port) { try? project.setTap(port, from: source) }
        }
```

  Then `needsInput` opens the Studio, and everything else (followers and Envelope included) is inspected. Today's code already does that, so the branch is unchanged.
- [ ] **Step 3: `CanvasModel.draggedOutput: PinRef?`.** This is view state, and the doc comment says so.
  - On the diamond, set it from `.onDragSessionUpdated { session in … }`: the armed output while the drag is in progress, nil when it ends.
  - Look up the `DragSession.Phase` cases with DocumentationSearch before writing the switch (`initial`, `active`, `ending`, `ended`, `dataTransferCompleted`).
- [ ] **Step 4: `ModulatorDropTarget` takes `model: CanvasModel`.**
  - Compute `refused = model.draggedOutput.map { project.wouldLoop(assigning: $0, to: node) } ?? false`.
  - Draw the outline only when `isTargeted && !refused`.
  - In the action, return false when the dropped output would loop. That's checked again from the payload, so it doesn't depend on `draggedOutput`.
  - `.modulatorDrop(onto:of:project:model:)` adds the argument at both call sites.
- [ ] **Step 5: The card drop (`NodeCardView` ~143) and `ModulatorDropMenu`.** Both use `ModulatorDrop.choices(on: node, in: project, for: output)`, so a card left with no choices refuses the drop.
- [ ] **Step 6: Build and look at it.** If `onDragSessionUpdated` doesn't fire for `.draggable(String)` on macOS, leave `draggedOutput` nil. Drops are still refused, but the outline isn't suppressed. Write that up under Open Questions rather than work around it.
- [ ] **Step 7: Run** `swift test --package-path . --scratch-path /tmp/bake-modtaps --filter BakeCanvasTests`. Everything passes.
- [ ] **Step 8: Commit** (`feat(BakeCanvas): followers in New Modulator; looping drops are refused`).

---

### Task 8: UI tests

**Files:**
- Modify: `BAKE/BAKEUITests/CanvasUITests.swift`

- [ ] **Step 1: Add `testATapRefusesALoopUntilItIsMoved`,** using the helpers the 2d and 2e-1 tests already use (adding nodes, wiring, the Dock, dragging diamonds onto Inspector rows):
  1. Add Audio and Filters and wire them. Select Filters, then `addModulator` ▸ New Modulator ▸ `dockNewModulator.envelopeFollower`. `tap.in1`'s value reads "Filters".
  2. Select Filters and drag the diamond onto `row.cutoff`. No `target.cutoff` appears in the modulator view (refused: it would loop).
  3. Inspect the modulator and set `tap.in1` to "Audio 1" (or Audio's title). Drag again. `target.cutoff` appears.
- [ ] **Step 2: Build the app** (from the worktree root):
  `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-claude-modtaps build`
  Expected: `** BUILD SUCCEEDED **`.
- [ ] **Step 3: Run the UI tests in the background:**
  `(xcodebuild … test -only-testing:BAKEUITests/CanvasUITests > /tmp/modtaps-ui.log 2>&1 &)`, then poll `grep -E "Executed|error:|failed" /tmp/modtaps-ui.log`.
  Expected: all CanvasUITests pass, including the 2d and 2e-1 ones.
  If XCUITest can't drive the drag reliably, keep step 1's check (the tap menu reads "Filters"). Loop refusal is then covered only by Tasks 1, 5 and 7, and the report says so.
- [ ] **Step 4: Commit** (`test(BAKEUITests): modulator taps and refused loops`).

---

### Task 9: Report and verification

- [ ] Run `swift test --package-path . --scratch-path /tmp/bake-modtaps`. All targets must be green.
- [ ] Run `git ls-remote --heads origin claude/modulator-taps`. It should show nothing, or match. Then `git push -u origin claude/modulator-taps`. Do not merge to `main`.
- [ ] Run `./Tools/verify-branch.sh` from the worktree.
- [ ] Write `reports/2026-12-24-claude-modulator-taps.md` (uncommitted), in the format of `reports/2026-12-22-claude-modulation-studio.md`:
  - **What changed:** a summary of the work.
  - **Infrastructure Requests:** only the three scoped `infra:` commits.
  - **Open Questions:**
    - the three planning decisions above
    - the `onDragSessionUpdated` outcome
    - the 2d item "cycles are caught only at compile time", closed for modulators
    - what's still open from 2d: grouping drops assignments, + Mod inside a custom node, a quick Random's Seed
    - next: 2e-3 (`.bakemod` and "From Library…")
  - **Proof:** the complete `verify-branch.sh` output, pasted verbatim.
