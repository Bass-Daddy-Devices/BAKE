# Inspector, and cards that show pinned controls — design (V2 Phase 2, slice 2a)

Branch: `claude/canvas-inspector`. Approved in conversation on 2026-12-20.

Phase 2 is three slices: **2a** (this spec) adds the Inspector; **2b** removes the card flips; **2c** adds modulation to the Inspector. Old canvas modulation wires keep working: from 2b on, a card shows a spawned `mod.<param>` pin only while a canvas wire uses it.

## Goal

Every control of the selected node can be edited in a persistent right-hand Inspector, and the user chooses which controls also appear on the card (pins). Nothing is removed from the card's Page 2 yet.

## Inspector (`BakeCanvas/Views/InspectorView.swift`, new)

- **Where it lives:** attached to the canvas in `WorkspaceView` with SwiftUI `.inspector(isPresented:)`.
- **Open or closed:** open by default. The state is kept per window with `@SceneStorage("inspectorShown")`, and a toolbar button (`sidebar.trailing`, ⌥⌘I, accessibility identifier `toggleInspector`) opens and closes it.
- **One node selected:** a title row (the custom definition's name, or `NodeKind.title`) followed by two sections:
  - **Parameters:** every visible parameter whose role is not `.setting` or `.hidden`, in catalog order. For a custom node, that means all of its controls.
  - **Settings:** every visible parameter whose role is `.setting`, in catalog order.
  - "Visible" means `NodeCatalog.visibleParameters(of:in:)`, so controls a setting switches off are left out, as on the card today.
- **Rows:** each row is the existing `ParameterControl` (slider, menu or text field). It keeps the preview-then-commit editing, the modulation lane while modulated, and the exact-value field. The row ends with a **pin button**, which is:
  - `pin` (hollow) when the parameter is only in the Inspector, and `pin.fill` when it's on the card
  - labelled "Pin to Card" or "Unpin from Card", with identifier `pinToCard.<parameter>` (`pin.<id>` is already used by wiring pins). Each row is a container with identifier `row.<parameter>`, and the panel's identifier is `inspector`
- **No node selected, or several:** a placeholder, "Select a node to see its controls."
- **Inside a custom node:** the Inspector edits the inner node, as the card does.
- **Left for later:**
  - modulation ticks and the Promote section stay on the card's Page 2 (they move to the Inspector in 2b)
  - assigning modulators (2c)
  - Patch Settings
  - opening the Inspector by double-clicking a node

`InspectorSections` (`BakeCanvas/Model/InspectorSections.swift`, new) is a pure value the view draws. It's built from a node and the project, and holds the title plus the `parameters` and `settings` rows. Each row has the `ParameterDefinition` and an `isPinned` flag. Unit tests cover it.

## Card face

- `MacroPage` lists the node's controls in `pinnedParameters` order, where it used to list its `.macro` controls. It shows each pin that:
  - names a parameter `NodeCatalog.parameters(of:in:)` knows (stale pins are skipped), and
  - is visible under `shownWhen`.
- **V1 documents** look the same as before: the schema-12 migration pinned exactly their Page 1 controls.
- **New nodes** start with no pins (`addNode` already does this), so their card face is just the visual.
- **Custom nodes start pinned:** `addCustomNode` and `groupNodes` set the new instance's `pinnedParameters` to all of its controls, in interface order.
- The text on an empty custom node, "Controls ticked there on Page 2 show here", stays as it is.

## Editing (`BakeGraph/Editing/GraphEditing.swift`, `CustomNodeEditing.swift`)

- `ProjectFile.setPinned(_ parameter: ParameterID, of node: NodeID, _ isPinned: Bool)` checks that the node has the parameter (`NodeCatalog.parameter(_:of:in:)`), then calls `Node.setPinnedOnCard`. It's one document write, so one undo step.
- `addCustomNode` and `groupNodes` pin every control of the new instance.

## Manual scenes

`ManualScenes` pins each node's `.macro` controls after `addNode`, so the manual's screenshots keep their V1 cards until the manual is redone for V2.

## Tests

- **BakeGraphTests:**
  - `setPinned` appends, removes, ignores unknown parameters, and changes the document.
  - A new custom node, whether grouped or added, pins all its controls in interface order.
- **BakeCanvasTests:**
  - `InspectorSections` splits Parameters and Settings, leaves out controls hidden by a setting, and reports `isPinned`.
  - The card's control list follows pin order and skips stale and hidden pins.
- **UI tests (`CanvasUITests`):**
  - **New:** add Filters, pin Cutoff in the Inspector, then check that a Cutoff slider appears on the card and that ⌘Z removes it.
  - `testFIRLengthAppearsOnlyForLinearPhase`, `testTypingAnExactValue` and `testTickingAParameterShowsItsModulationLane` use controls (or the lane) on Page 1 of a newly added node. They now find them in the Inspector.

## Out of scope

Removing the flips, hiding spawned pins, modulator assignment, `UpstreamFingerprints`, and pruning stale pins from the document (2a skips them when drawing).
