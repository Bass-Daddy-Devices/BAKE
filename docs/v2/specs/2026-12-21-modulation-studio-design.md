# Modulation Studio — design (V2 Phase 2, slice 2e-1)

Branch: `claude/modulation-studio`. The design was approved in conversation on 2026-12-21. It follows 2d (the Active Mods Dock, merged as `d0ea15f`).

Approving this spec gives scoped permission to change the files it lists (AGENTS.md §4). The `BakeGraph` change lands first, in its own `infra:` commit with its own tests.

Slice 2e was split into three:
- **2e-1 Studio** (this slice)
- **2e-2 Taps:** the Inputs card, "Tap Audio From", and Envelope plus the followers in New Modulator
- **2e-3 Library:** saving and loading `.bakemod` files, and "From Library…" in the Dock

## Goal

A modulator's rig is edited in place, the same way Edit Inside works for a custom node. A rig can have more than one output, and the Dock lets you choose which output a drag carries. New Modulator gains Sample & Hold, Math, Logic and Quantizer.

## Decisions made while brainstorming

- **The Studio opens in place (option A).** It reuses Edit Inside's canvas swap; it is not a pop-out window. The migration map's "pop-out" wording is met by one focused canvas per modulator.
- **Choosing an output (the user's design):**
  1. Click a diamond.
  2. The labels of its outputs pop up.
  3. Pick one, and the diamond becomes that output's diamond for dragging.
- **New Modulator** gets S&H, Math, Logic and Quantizer now. Envelope and the followers wait for 2e-2, because they need taps.

## Model (`BakeGraph`, `infra:` commit)

### Pruning after a Studio edit (`Editing/CustomNodeEditing.swift`)

`storeInside(_:into:)` already drops canvas wires to pins that a custom node no longer has. It now also handles the **modulators** that use the definition:
- It drops every `modulationEdges` entry whose modulator end names a pin the modulator no longer has. That covers a removed output and, in 2e-2, a removed input.
- For each dropped *assignment*, it unticks the target control (`setModulated(parameter, false)`), so no empty `mod.<param>` pin is left on a card.
- Assignments from outputs that still exist are untouched.

Because this lives in `storeInside`, the Studio's Done, each live edit, and undo all go through the same path.

### New Modulator kinds (`Editing/ModulatorEditing.swift`)

- `quickModulatorKinds` becomes `[.lfo, .random, .macro, .clock, .sampleAndHold, .math, .logic, .quantizer]`. The 2d test changes to expect exactly this list, in this order.
- `addQuickModulator` handles the new kinds as it handles the old ones:
  - one inner node, with its controls promoted
  - its first control output wired to the Outputs card
  - named "<Title> <n>"
- The new kinds' control inputs are left unwired. Until the user wires something inside the Studio, they output what the node gives for silent inputs.
- **`needsInput(_ kind: NodeKind) -> Bool`** is true for the four new kinds. The Dock uses it to open the Studio straight after adding one of them.

## Canvas (`BakeCanvas`)

### Opening and leaving the Studio (`Views/WorkspaceView.swift`, `Views/ModsDockView.swift`, `Views/InspectorView.swift`)

- **Opening:**
  - Double-click a Dock diamond, or press **Edit Rig** (`editRig`) in the modulator's Inspector view.
  - Either one sets `editing` to the modulator's definition, so the canvas shows `project.inside(definition)`, exactly as Edit Inside does.
  - Edits are written back through `storeInside`, one undo step each.
- **The bar** (`InsideBar`) reads "<name> — Modulator" in the Studio, with **Done** (`leaveCustomNode()`). For a custom node it still reads as it does today.
- **The Dock** stays hidden inside, as in 2d.
- **Add Node** (`offeredCategories`) offers only the **Modulation** group while a `.modulation` definition is being edited. A plain custom node keeps today's filter (no In & Out, no Batch).
- **Dials:** the existing "On the Custom Node" promote checkboxes choose which inner controls become the modulator's dials. They then show under Controls in the modulator's Inspector view.
- **Shared definitions:** every modulator using the definition changes together, as custom nodes do. Quick modulators each get their own definition, so this only matters for rigs that share one.

### Outputs

- The Outputs card's **+** adds an output ("Out 2", …). Renaming and reordering work as they do for a custom node's ports. No new UI is needed.
- Removing an output drops its assignments and unticks their targets (see the Model section above).

### Choosing the output (`Model/CanvasModel.swift`, `Model/ModulatorDrop.swift`, `Views/ModsDockView.swift`)

- **`CanvasModel.armedOutputs: [NodeID: String]`** maps a modulator to the output pin its drags carry. It is view state, not saved in the document.
  - A missing entry means the first output.
  - **`armedOutput(of: NodeID, in: ProjectFile) -> String?`** returns the entry while that pin still exists on the modulator. Otherwise it returns the first output. So a deleted output falls back to Out 1.
- **Payload:** `ModulatorDrop.payload(for: NodeID, output: String?)` returns `"bake-modulator:<uuid>#<pin>"`, or the 2d form with no `#` when `output` is nil.
  - `ModulatorDrop.modulator(in:)` keeps returning the node.
  - The new `ModulatorDrop.output(in: String) -> PinRef?` returns the modulator and pin. No `#` means `out1`.
  - Every drop target (Inspector rows, pinned controls, the card menu) assigns that `PinRef` instead of the fixed `out1`.
- **A diamond with two or more outputs:**
  1. A click inspects it, as in 2d, and also shows a popover above it listing the output names (`modOutput.<pin>`).
  2. Choosing one sets `armedOutputs`.
  3. The caption then reads "<name> › <output name>", and drags (and their preview) carry that output.
- **A diamond with one output** behaves exactly as in 2d: no popover, and a plain caption.
- **The Inspector's link** for a driven control names the output when its modulator has more than one: "LFO 1 › Out 2".

## Out of scope

- taps, the Inputs card, "Tap Audio From", and Envelope plus the followers in New Modulator (2e-2)
- the `.bakemod` library (2e-3)
- a separate Studio window
- grouping that keeps modulator assignments (still open from 2d)

## Tests

- **BakeGraphTests:**
  - **Pruning:**
    - Removing an output inside `storeInside` drops its assignments, unticks their targets, and keeps the assignments from the remaining outputs.
    - A canvas custom node's wires are still pruned as before.
  - **Kinds:**
    - `quickModulatorKinds` is exactly the eight kinds, in order.
    - `addQuickModulator(.sampleAndHold)` gives a modulator with one output.
    - `needsInput` is true only for the four new kinds.
- **BakeCanvasTests:**
  - **Payload:** the `#out2` payload round-trips; no `#` means `out1`; any other text is rejected.
  - **Armed output:** `armedOutput` defaults to the first output and falls back to it when the armed pin is removed.
  - **Add Node:** the Studio's categories are only `.modulation`.
- **BakeRenderTests:** a Studio rig (LFO → S&H → output, assigned to a filter's Cutoff) renders bit-identical to the same chain wired on the canvas.
- **UI tests (`CanvasUITests`):**
  1. Double-clicking a diamond opens the Studio, the bar shows "— Modulator", and Done leaves.
  2. Inside, add Math and wire a second output.
  3. Back on the canvas, click the diamond, pick Out 2, and drag it onto an Inspector row. The row's link reads "LFO 1 › Out 2".
