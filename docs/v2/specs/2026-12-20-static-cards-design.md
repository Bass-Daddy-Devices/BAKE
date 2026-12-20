# Static cards; modulation and Promote in the Inspector — design (V2 Phase 2, slice 2b)

Branch: `claude/canvas-static-cards`. Approved in conversation on 2026-12-20. Follows slice 2a (`2026-12-20-inspector-design.md`); slice 2c adds modulator assignment to the Inspector.

## Goal

Cards stop flipping. A card is its header, its pins, and its face (the node's picture and its pinned controls). Everything that was on Page 2 is edited in the Inspector. Approving this spec is the scoped permission to change these `BakeCanvas` files (AGENTS.md §4).

## Card (`Views/NodeCardView.swift`)

- The body is `MacroPage` only. It keeps its name in this slice.
- **Removed:**
  - the header's `P1`/`P2` button (identifier `flip`)
  - the "Show Controls Page" / "Show Modulation Page" accessibility action
  - `pages(flipped:)`, the `FlipFace` modifier and the `.flipFace` transition
- **Unchanged:** the header (select, drag, double-click to edit inside), the pins, the issue list, the boundary hints, and the output length row.

## Canvas model and keys (`Model/CanvasModel.swift`, `Views/WorkspaceView.swift`)

- Removed: `NodePage`, the `pages` dictionary, `page(of:)`, `flip(_:)` and `flipSelection()`.
- Space no longer does anything on the canvas: its `onKeyPress(.space)` handler is removed, and the keyboard comment is updated.

## Inspector (`Model/InspectorSections.swift`, `Views/InspectorView.swift`)

The sections, in this order:

1. **Parameters**, as in 2a.
2. **Modulation (new):** one checkbox per visible, modulatable control, in catalog order. It's labelled with the parameter's name and calls `setModulated`, as Page 2's ticks did: ticking adds the `mod.<param>` pin, and unticking removes the wire on it. When nothing can be modulated, the section reads "Nothing to modulate".
   - `InspectorSections` gains `modulation: [ModulationRow]`. Each `ModulationRow` holds a `ParameterDefinition` and an `isModulated` flag.
3. **Settings**, as in 2a.
4. **On the Custom Node (moved):** the Promote checkboxes, unchanged. They show only when editing inside a custom node and `ProjectFile.canPromote(node.kind)` is true. `PromoteSection` moves from `ParameterControls.swift` to `InspectorView.swift`.

`ModulationPage` is deleted.

## Spawned `mod.<param>` pins (`Geometry/NodeLayout.swift`)

**Rule:** a ticked control's `mod.<param>` pin is hidden only while a modulator drives it, that is, while `project.modulationEdge(into:)` finds an edge into it.

- A pin wired on the canvas is always shown. The model already rejects a pin that has both a canvas wire and a modulator.
- A ticked pin with nothing connected stays shown, so it can still be wired.
- In 2c, controls assigned to modulators therefore get no pin on the card.

**Where the rule lives:**
- `NodeLayout.ports(of:in:)` applies it, and `portRows(of:in:)` counts from `ports`. Hidden pins take no row, so the pins below a hidden one move up.
- Drawing (`PortRows`), anchors (`anchor(of:on:in:)`) and hit-testing (`CanvasHitTest`) already read `ports`.
- `CanvasModel`'s wire-drag candidates (around line 228) switch from `NodeCatalog.pins(of:in:)` to `NodeLayout.ports(of:in:)`, so a hidden pin is never a drop target.

**Redrawing:** whether a pin is hidden depends on `project.modulationEdges`, which `NodeCardView.==` doesn't see. `NodeCardView` therefore gains `hiddenPins: Set<PinID>`, computed by `WorkspaceView` from the same rule (exposed as `NodeLayout.hiddenPins(of:in:)`), and `==` compares it. Without this, unlinking a modulator would leave the card without the pin until something else redrew it.

No `BakeGraph` or document changes.

## Tests

- **BakeCanvasTests:**
  - `NodeLayout`:
    - a ticked, unwired `mod.cutoff` is shown
    - a canvas-wired one is shown
    - a modulator-driven one is hidden, and the input pins below it move up a row
    - `hiddenPins` reports it
  - Wire drag: a hidden pin isn't among `PendingWire.candidates`.
  - `InspectorSections`: the modulation rows follow catalog order, leave out hidden and non-modulatable controls, and report `isModulated`.
  - `NodeCardEqualityTests`: cards that differ only in `hiddenPins` aren't equal.
  - `CanvasModelTests`: the flip tests are deleted, along with the `flipSelection` assertions in the keyboard test.
- **UI tests:**
  - `CanvasUITests`:
    - `testTickingAParameterSpawnsAPinAndUndoRemovesIt`, `testTickingAParameterShowsItsModulationLane` and `testPageTwoSettingsChange` tick or set values in the Inspector instead of flipping.
    - New `testCardsDoNotFlip`: an added Filters card has no `flip` button, and pressing Space with it selected changes nothing.
  - `ManualScreenshotTests`: the "card-page2" screenshot is removed. The manual will be redone for V2.

## Out of scope

- modulator assignment, trims and the Active Mods Dock (2c)
- renaming `MacroPage`
- updating the user manual's text about P1/P2
- pruning stale pins
