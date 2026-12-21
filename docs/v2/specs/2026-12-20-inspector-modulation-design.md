# Modulation from the Inspector — design (V2 Phase 2, slice 2c)

Branch: `claude/inspector-modulation`. Approved in conversation on 2026-12-20. Follows slices 2a (Inspector) and 2b (static cards).

The roadmap's modulation work (`BAKE_V2_ROADMAP.md`, Phase 2 items 2–3) is split into three slices:

| Slice | What |
|---|---|
| **2c (this spec)** | Assign, trim and unlink from the Inspector. **+ Mod** creates simple one-source modulators. Inspect, rename and delete a modulator in the Inspector. |
| 2d | Active Mods Dock: a diamond for every modulator; drag one onto a card or slider to assign it; click one to inspect it. |
| 2e | Modulation Studio: rigs of several nodes, audio taps ("Tap Audio From"), several outputs, the `.bakemod` library. |

Approving this spec is the scoped permission for the files it lists (AGENTS.md §4). The `BakeGraph` changes land first, in their own `infra:` commits with their own tests.

## Goal

You can modulate any control without drawing a wire. In its Inspector row, choose **+ Mod ▸ New LFO** (or any existing modulator), set the Trim, and the card stays clean: the modulator-driven pin is hidden by 2b's rule. The modulator's own controls, such as an LFO's Rate, are edited in the Inspector too.

## Model (`BakeGraph`, `infra:` commits)

### Quick modulators (`Editing/ModulatorEditing.swift`)

**`ProjectFile.quickModulatorKinds: [NodeKind]`** (static): every kind in `NodeCategory.modulation.kinds` that has at least one control output and no required input, in that group's order.
- The catalog decides, so a new source qualifies on its own.
- Envelope, the followers and others that need an input are left out until 2e adds taps.

**`addQuickModulator(_ kind: NodeKind) -> NodeID?`** returns `nil` for a kind not in that list. Otherwise it:
- Builds a `.modulation` `CustomNodeDefinition` named "<kind title> <n>", where `n` is 1 plus the number of existing modulator definitions that start with that title ("LFO 1", "LFO 2", …). It contains:
  - the source node, with default parameters. Every promotable, non-hidden parameter is promoted (`node.promoted`). A Macro can't be promoted: it's already the definition's `macro.1` control.
  - an Outputs card with one port, `out1` "Out", wired from the source's first control output
- Appends the definition to `customNodes` and the instance to `modulators` (through `addModulator`), and returns the instance's ID.
- It's one mutation, so with the assignment below it is one undo step.

**`renameModulator(_ id: NodeID, to name: String)`**: renames the modulator's own definition. Empty or whitespace-only names are ignored.

**`modulatorTargets(of id: NodeID) -> [(target: NodeID, parameter: ParameterID, output: PinID)]`**: the modulator's assignment edges in `modulationEdges` order. Taps aren't included.

**`modulator(driving target: NodeID, parameter: ParameterID) -> PinRef?`**: the modulator output feeding that control, if there is one.

### Editing a modulator's controls (`Editing/GraphEditing.swift`)

`setParameter(_:of:to:)` currently looks only in `nodes`, so it ignores modulators. When the ID isn't a canvas node, it now looks in `modulators` and resolves the value the same way. `normalizePins` runs only for canvas nodes. Slider previews (`CanvasModel.displayed`) and commits both go through `setParameter`, so both work for modulators.

### Stale renders (`Editing/UpstreamFingerprints.swift`)

`upstreamFingerprints()` treats modulators as nodes and `modulationEdges` as wires when it walks each canvas node's upstream cone. Their definitions are hashed as custom nodes' already are. Results are still only for canvas nodes.

Editing a modulator, its definition, a trim or an assignment changes the fingerprint of every control it drives, and of everything downstream. A document without modulators fingerprints exactly as before.

## Inspector (`BakeCanvas`)

### State (`Model/CanvasModel.swift`)

- `inspectedModulator: NodeID?`. When it's set, the Inspector shows that modulator instead of the selected node.
- It's cleared whenever the selection changes, or when the modulator is deleted.

### Modulation rows (`Model/InspectorSections.swift`, `Views/InspectorView.swift`)

`InspectorSections.ModulationRow` gains `source: ModulationSource`:

```swift
public enum ModulationSource: Equatable, Sendable {
    case none                    // not modulated, or ticked with nothing connected
    case modulator(NodeID, name: String)
    case canvasWire              // a V1 wire on the canvas
}
```

It's worked out from `modulator(driving:parameter:)` and `project.edge(into:)`.

Each row shows:

- **`none`:** the parameter name and a **+ Mod** menu (`addModulation.<param>`). The menu has:
  - every existing modulator's outputs ("LFO 1", or "LFO 1 › Out 2" when there are several). Choosing one calls `assign`.
  - **New Modulator ▸**, one item per `quickModulatorKinds` (`newModulator.<kind>`). Choosing one runs `addQuickModulator` and `assign` in one `$project.edit`, so it's one undo step.
  - **Wire on Canvas**: `setModulated(true)`, the 2b tick, so the pin appears for a manual wire. When the control is ticked with nothing connected, the row also shows a **Remove Pin** button, which calls `setModulated(false)`.
- **`modulator`:**
  - the parameter name
  - a button with the modulator's name (`modulator.<param>`) that sets `inspectedModulator`
  - a **Trim** slider, −1…+1 (`trim.<param>`), using `model.previewTrim` / `commitTrim` like the old knob
  - an **×** (`unlink.<param>`) that calls `unlink`, then `setModulated(false)` so no empty pin is left behind. One undo step.
- **`canvasWire`:** the parameter name, "From canvas wire", and the Trim slider. The wire is edited on the canvas, as before.

The control's modulation lane (`ControlModulation`) is unchanged. It still shows under the control in the Parameters and Settings sections.

### The modulator view (`Views/InspectorView.swift`)

When `inspectedModulator` is set, the Inspector shows:

1. **‹ Back** (`inspectorBack`): clears `inspectedModulator`.
2. The modulator's name in an editable field (`modulatorName`), committed with `renameModulator`.
3. Its controls: the Parameters rows from `InspectorSections(node: modulator, in: project)`. There are no pin buttons (a modulator has no card) and no Modulation or Settings sections in 2c.
4. **Targets:** one row per `modulatorTargets(of:)`, showing "<card title> › <parameter name>", its Trim slider and an unlink **×**.
5. **Delete Modulator** (`deleteModulator`): calls `removeModulator`, which leaves the targets ticked with no source. It then unticks every former target with `setModulated(false)`, so no empty pins appear on cards, and clears `inspectedModulator`. One undo step.

When the inspected modulator no longer exists (for example after undoing its creation), the Inspector falls back to the selected node.

## Out of scope

- the Dock (2d) and the Studio, taps and multi-output rigs (2e)
- editing a modulator's inner nodes, or its Settings-role controls
- grouping or ungrouping keeping modulator assignments (still an open gap)
- any change to the card. Hidden pins already follow 2b's rule.

## Tests

- **BakeGraphTests:**
  - `quickModulatorKinds` holds LFO and Random and leaves out Envelope Follower (which needs an input).
  - `addQuickModulator`:
    - builds a `.modulation` definition whose controls are the source's parameters (`macro.1` for Macro)
    - names "LFO 1" then "LFO 2"
    - returns `nil` for Filters
    - renders like the same LFO wired on the canvas: a render test in BakeRenderTests reuses `ModulatorRenderTests`' comparison
  - `renameModulator` ignores blank names.
  - `modulatorTargets` and `modulator(driving:)` match the assignments.
  - `setParameter` edits a modulator's control.
  - Fingerprints change for a target when a modulator's control, trim or assignment changes. A project with no modulators keeps its fingerprints.
- **BakeCanvasTests:**
  - `ModulationRow.source` for `none`, `modulator` and `canvasWire`.
  - `inspectedModulator` clears on selection change.
- **UI tests (`CanvasUITests`), new test:**
  1. Add Filters and select it.
  2. **+ Mod ▸ New Modulator ▸ LFO** on Cutoff. Check the row names "LFO 1", the card has no `mod.cutoff` pin, and the Trim slider is there.
  3. Click "LFO 1" and change Rate in the modulator view. **‹ Back**.
  4. **×** unlinks it. ⌘Z restores the assignment.
  - The existing tick test now uses **+ Mod ▸ Wire on Canvas** to spawn the pin.
