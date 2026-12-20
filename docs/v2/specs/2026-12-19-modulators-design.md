# Modulators — design (V2 Phase 1, slice 2)

Branch: `claude/infra-modulators`. Covers migration-map Phase 1 items 2 and 3
(`docs/architecture/V1_TO_V2_MIGRATION_MAP.md`). Item 4 (more golden tests) is a later slice.
Approved in conversation on 2026-12-19.

## Goal

A document can hold modulators that live off the main canvas. Each one drives parameters on
canvas nodes, and can tap a canvas node's audio, with no wires drawn on the canvas. This slice
covers the data model, editing operations and compilation only. There is no UI yet: the Dock,
the Inspector and the Studio come in Phases 2–4.

## Model: a modulator is a custom node that isn't on the canvas

| Change | Where | Detail |
|---|---|---|
| `CustomNodeKind` | `Model/CustomNodeDefinition.swift` | `enum CustomNodeKind: String, Codable { case audio, modulation }`. `CustomNodeDefinition.kind`, with a default of `.audio`. Files saved without it decode as `.audio`. |
| `ProjectFile.modulators: [Node]` | `Model/ProjectFile.swift` | Each one is a `.custom` `Node` whose `customDefinition` names a `.modulation` definition in `customNodes`. Its Macro dial values are stored in `parameters["macro.N"]`, just as on canvas custom nodes. Its `position` is unused. Files saved without it decode as `[]`. |
| `ProjectFile.modulationEdges: [Edge]` | same | Edges that aren't drawn, of two kinds. **Assignment:** `PinRef(modulator, outK) → PinRef(target, mod.<param>)`. **Tap:** `PinRef(canvasNode, audioOut) → PinRef(modulator, inK)`. Files saved without it decode as `[]`. |

Both new fields are only written when they aren't empty, and `kind` only when it is `.modulation`.
So a document or `.bakenode` file with no modulators saves byte-for-byte as it does today.

**The trim** stays in the target node's `modulationTrims[param]`, and `node.modulated` still
creates the `mod.<param>` pin. An input pin has one source at most: a canvas wire or a
modulator, never both.

**Name:** the Dock shows the definition's `name`. A modulator owns its definition, so when the
Studio edits it, no other modulator changes.

**Schema stays at 12.** Nothing has been released at 12, and the new fields decode as empty
from older files, so no migration is needed. DECISIONS.md records this.

## Editing (`Editing/ModulatorEditing.swift`, plus small changes to `GraphEditing.swift`)

- `addModulator(definition:) -> NodeID?` adds an instance, but only if the definition is `.modulation`.
- `removeModulator(_:)` removes the instance, and every modulation edge touching it. Target
  parameters stay ticked with no source, which is what deleting a canvas LFO does today.
- `assign(_ output: PinRef, to target: NodeID, parameter: ParameterID) throws(ConnectionRejection)`.
  The parameter must be modulatable (otherwise `.unknownPin`). It ticks `modulated` and adds the
  edge. If the pin already has a source, the result is `.inputOccupied`.
- `unlink(target: NodeID, parameter:)` removes the assignment edge, and leaves `modulated` and the trim as they are.
- `setTap(_ port: PinRef, from source: PinRef?)` sets or clears the audio feeding one of a modulator's inputs.
- Existing edits change in three places:
  - `removeNodes` also removes modulation edges touching the removed nodes.
  - `setModulated(false)` also removes a modulation edge into the spawned pin.
  - `checkConnection` treats a pin fed by a modulation edge as occupied, so a canvas wire can't double it up.

## Compile (`Compiler/CustomNodeFlattener.swift`)

When `flatten` runs with `only == nil` (compiling and previews), it first appends `modulators` to
`nodes` and `modulationEdges` to `edges`. After that it is the existing code: a modulator flattens
exactly like a custom node. `Scheduler` and `ParameterSignal` don't change. Ungrouping
(`only: id`) never sees modulators.

New `CompileError` cases, mapped like the others:
- `notAModulator(NodeID)`: a modulator whose definition is `.audio`, or a `.modulation`
  definition used as a canvas custom node.
- `audioFromModulator(NodeID)`: a `.modulation` definition whose output port carries audio.

Everything else is already caught downstream:
- duplicate IDs → `duplicateNode`
- a canvas wire and a modulator on the same pin → `multipleEdgesToInput`
- a modulator tapping the node it modulates → `cycle`
- a missing definition → `missingCustomDefinition`

Errors from inside a modulator are attributed to the modulator's ID. Showing them in the Dock comes later.

Baked WAV workflows carry the whole `ProjectFile`, so modulators go with them with no extra work.

## Tests (Swift Testing)

- **BakeGraphTests:**
  - The new fields decode as empty from old files.
  - Round trip through the file format.
  - Files with no modulators encode byte-for-byte as before.
  - Every editing operation, with its rejections.
  - Removing a node or unticking a parameter cleans up modulation edges.
  - Ungroup ignores modulators.
  - The two new compile errors.
- **BakeRenderTests, key proof:**
  - LFO-as-modulator → Filters `cutoff`, at a non-default trim, renders **bit-identical** to the same LFO
    wired on the canvas, in 777-frame chunks and whole.
  - A tap: an Envelope Follower modulator tapping Audio and driving Gain, compared bit-for-bit
    with the same patch wired on the canvas.
  - End to end through `RenderEngine.render`, checking planned length and channel count.

## Deferred (Infrastructure Requests in the report)

- `UpstreamFingerprints` has to include modulators and their edges, so editing a modulator marks
  its targets out of date. It only matters for the stale badge, which needs UI (Phase 3).
- `CompileFailure.Inside` for modulators: it needs the Studio (Phase 4).
