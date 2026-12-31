# Modulator Taps — design (V2 Phase 2, slice 2e-2)

Branch: `claude/modulator-taps`. The design was approved in conversation on 2026-12-23. It follows 2e-1 (the Modulation Studio, merged as `61d1816`).

Approving this spec gives scoped permission to change the files it lists (AGENTS.md §4). That includes one compiler file, `Compiler/CustomNodeFlattener.swift`. Each `BakeGraph` change lands first, in its own `infra:` commit with its own tests.

## Goal

A modulator can listen to audio on the patch without a wire on the canvas. Its Inspector view gets a **Tap Audio From** menu for each input. New Modulator gains Envelope and the followers. With this slice, every modulation kind is in New Modulator, which meets the condition set for 2d.

## Decisions made while brainstorming

- **Loops (option A):** a tap source or a drop target that would close a loop is **shown but disabled**: greyed out with "(would loop)" in the menu, and refused on drop. Saving a patch that doesn't compile becomes hard to do by accident.
- **Envelope is a source.** Its only input is a control trigger. Without one it plays across the file. It joins New Modulator like LFO: it opens in the Inspector and needs no tap.
- **Followers expose every control output.** Pitch Follower gets Pitch + Confidence, and Transient Detector gets Out + Strength. 2e-1's output choice handles them.

## What exists already

- **Taps:** `ProjectFile.setTap(_:from:)` feeds a modulator's input port from a canvas node's audio output, through `modulationEdges`.
- **Rendering:** `ModulatorRenderTests.aFollowerTapRendersLikeTheWiredFollower` shows a tap renders like the wire.
- **The Inputs card:** the Studio shows one. Wiring from its spare pin adds an audio input port.

## Model (`BakeGraph`, `infra:` commits)

### Loops (`Editing/ModulatorEditing.swift`)

- **`wouldLoop(tapping source: PinRef, into port: PinRef) -> Bool`:** true when the canvas node `source.node` is downstream of any target the modulator drives. Downstream is followed along canvas wires and modulation edges together, using the ordering edges (a Feedback node's return wire is excluded, as in the scheduler).
- **`wouldLoop(assigning output: PinRef, to target: NodeID) -> Bool`:** true when any of the modulator's tap sources is downstream of `target`, or is `target` itself.
- **What throws:** `setTap` throws `.cycle` when `wouldLoop(tapping:into:)` is true. So do `assign` and `replaceModulation` when `wouldLoop(assigning:to:)` is true. When they throw, they leave the project unchanged.

This closes the 2d open question "cycles are caught only at compile time" for modulators.

### Unassigned modulators aren't compiled (`Compiler/CustomNodeFlattener.swift`)

- **The change:** `flatten` adds to the compiled graph only the modulators that have at least one assignment, along with their modulation edges. The others are left out: no error, no work.
- **Why:** without this, a follower with no tap would put a `missingInput` error on the whole patch as soon as it's added.
- **Sound:** an unassigned modulator can't change the sound, so saved documents render exactly as before. The existing render and golden tests must stay green.
- **Still an error:** an assigned modulator with no tap keeps its compile error, because it really is missing its audio.
- **Check first:** before changing `flatten`, check whether anything reads compiled modulator output when nothing is assigned (a summary or analyzer). If something does, stop and report it.

### New Modulator (`Editing/ModulatorEditing.swift`)

- **The list:** `quickModulatorKinds` becomes
  `[.lfo, .random, .macro, .clock, .envelope, .sampleAndHold, .math, .logic, .quantizer, .envelopeFollower, .pitchFollower, .transientDetector, .featureFollower]`.
- **`needsTap(_ kind: NodeKind) -> Bool`:** true for the four followers.
- **A follower** that `addQuickModulator` makes contains:
  1. an Inputs card with one port, `in1`, named "Tap"
  2. the follower, with its `in` wired from `in1`
  3. an Outputs card with one port for each control output of the follower, in catalog order (`out1`, `out2` …), each named after its pin (e.g. "Pitch", "Confidence")
- **Every other kind** keeps one output, as today.
- **Promoted controls:** as for the other kinds.

## Canvas (`BakeCanvas`)

### Tap choices (`Model/ModulatorTaps.swift`, new, pure)

- **`ModulatorTaps.inputs(of: NodeID, in: ProjectFile) -> [CustomPort]`:** the definition's input ports.
- **`ModulatorTaps.choices(for port: PinRef, in: ProjectFile) -> [Choice]`:** a `Choice` is `{ source: PinRef, name: String, wouldLoop: Bool }`.
  - It lists every audio output of every canvas node, in canvas order.
  - Each is named after the card ("Audio 1"), or "Card › Output" when the card has more than one audio output.
- **`ModulatorTaps.source(of port: PinRef, in:) -> PinRef?`:** the current tap.

### Inspector, modulator view (`Views/InspectorView.swift`)

- **The Taps section:** a section titled **Taps** goes between Controls and Targets. It's shown only when the modulator has input ports.
- **One row per input:** "<port name>", then a menu (`tap.<port>`).
  - The menu holds **None**, then the choices. Those that would loop are disabled, with "(would loop)".
  - Picking one calls `setTap` in one `$project.edit`. Picking None clears the tap.
- **No tap chosen:** the row shows "Choose a source" in orange.

### New Modulator (`Views/ModsDockView.swift`)

- New Modulator lists all thirteen kinds. The four followers come after the others, after a divider.
- **Adding a follower:**
  1. It's inspected, not opened in the Studio.
  2. If exactly one canvas card is selected and it has an audio output, `setTap` taps its first audio output, in the same edit, unless that would loop.
- **Envelope** is inspected, like LFO.
- The four processors still open in the Studio (2e-1).

### Drops (`Views/ModsDockView.swift`, `Views/NodeCardView.swift`, `Model/ModulatorDrop.swift`)

- **Refused drops:** a drop target whose control would loop takes no outline and refuses the drop. The check is `wouldLoop(assigning:to:)`.
- **The card menu:** `ModulatorDrop.choices(on:in:)` gains a `for output: PinRef?` argument. With an output, it leaves out controls on a card that would loop. A card left with no choices refuses the drop, as today.

## Out of scope

- the `.bakemod` library and "From Library…" (2e-3)
- taps from audio inside custom nodes (only top-level canvas nodes are offered)
- tapping control signals

## Tests

- **BakeGraphTests:**
  - **`wouldLoop` both ways:**
    - tapping a node downstream of a target
    - assigning a target upstream of a tap
    - unrelated nodes
    - a Feedback return doesn't count
  - **Throwing:** `setTap`, `assign` and `replaceModulation` throw `.cycle` and leave the project unchanged.
  - **Kinds:** the list is exactly the thirteen kinds, and `needsTap` holds for the four followers.
  - **The quick Pitch Follower:** an Inputs "Tap" port wired to `in`, and two outputs, Pitch and Confidence.
- **Compiler:**
  - An unassigned, untapped follower compiles with no errors.
  - Once assigned, it reports a missing input.
  - An unassigned LFO doesn't change the compiled graph's sound (the render test below).
- **BakeRenderTests:**
  - A quick Envelope Follower tapping Audio and assigned to Cutoff renders bit-identical to the same follower wired on the canvas.
  - The existing modulator and golden tests stay green.
- **BakeCanvasTests:**
  - tap choices in canvas order, with names, and loop sources marked
  - drop choices for an output leave out looping controls
- **UI tests:**
  1. Add Audio and Filters, wired. Select Filters, then New Modulator ▸ Envelope Follower. The Tap menu reads "Filters".
  2. Dragging the diamond onto Filters' Cutoff row is refused, because it would loop.
  3. Set the tap to the Audio node, then drag again. The Cutoff link appears.
