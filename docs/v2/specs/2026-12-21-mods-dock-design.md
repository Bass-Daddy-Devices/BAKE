# Active Mods Dock — design (V2 Phase 2, slice 2d)

Branch: `claude/mods-dock`. Approved in conversation on 2026-12-21. Follows 2c (modulation from the Inspector, merged as `cb10fc3`). Approving this spec is the scoped permission for the files it lists (AGENTS.md §4). The `BakeGraph` change lands first, in its own `infra:` commit with its own tests.

## Goal

Every modulator in the project is visible and can be handled directly. A floating Dock shows a teal diamond for each one:
- Click a diamond to inspect it.
- Hover a diamond to see which cards it drives.
- Drag a diamond onto a card or an Inspector row to assign it.
- **+** creates a new modulator.

## Decisions made while brainstorming

- **Dropping on a card (option C):**
  - Dropping onto a control pinned on the card face assigns that control.
  - Dropping anywhere else on the card opens a menu, at the drop point, of the card's controls that can be modulated.
- **New Modulator offers only real sources: LFO, Random, Macro, Clock.** Sample & Hold, Math, Logic and Quantizer need inputs. Envelope and the followers need audio taps. **All of them are added in 2e**, once the Studio can wire inputs and taps. The Dock's + and the Inspector's + Mod share this one list.

## Model (`BakeGraph`, `infra:` commit)

`Editing/ModulatorEditing.swift`:

- **`quickModulatorKinds` becomes an explicit list:** `[.lfo, .random, .macro, .clock]`. The 2c rule ("a control output and no required input") also let in sources that output a constant without inputs.
  - 2e replaces the list with that rule plus taps and inputs.
  - The 2c test `onlySourcesThatNeedNoInputQualify` changes to expect exactly these four, in this order.
- **`replaceModulation(of target: NodeID, parameter: ParameterID, with output: PinRef) throws(ConnectionRejection)`:** assigns `output` to the control, first removing whatever drives it now (a modulator edge or a canvas wire into `mod.<param>`).
  - It throws exactly as `assign` does for an unknown modulator, output, target or control. When it throws, it leaves the project unchanged.
  - Dropping a modulator onto the control that same modulator output already drives changes nothing.

## Canvas (`BakeCanvas`)

### Drop logic (`Model/ModulatorDrop.swift`, new, pure)

- **`ModulatorDrop.payload(for: NodeID) -> String`** gives `"bake-modulator:<uuid>"`. **`ModulatorDrop.modulator(in: String) -> NodeID?`** parses it, and returns nil for any other text.
- **`ModulatorDrop.choices(on node: Node, in project: ProjectFile) -> [Choice]`** lists the controls a card menu offers. Each `Choice` holds a parameter definition and its current `InspectorSections.ModulationSource`.
  - The list holds every visible, modulatable control: first the ones with source `.none`, then the driven ones, each group in catalog order.
  - It's empty for a card with nothing to modulate, and for a project with no such node.

### State (`Model/CanvasModel.swift`)

- **`hoveredModulator: NodeID?`**, set while the pointer is over a diamond. Cards whose controls it drives draw a teal outline.

### The Dock (`Views/ModsDockView.swift`, new)

- **Position and contents:** a rounded material panel overlaid at the bottom-trailing corner of the canvas (`modsDock`). It holds one diamond per `project.modulators` (`mod.<uuid>`), labelled with the modulator's definition name, then a **+** menu (`addModulator`).
- **The diamond being inspected** is filled; the others are outlined.
- **Click a diamond:** sets `model.inspectedModulator`, and shows the Inspector if it's hidden.
- **Hover a diamond:** sets and clears `model.hoveredModulator`.
- **Right-click a diamond:** offers **Inspect**, **Rename…** and **Delete Modulator**.
  - Rename… opens the Inspector's modulator view and focuses its name field.
  - Delete unticks every target, then removes the modulator, in one `$project.edit` (as 2c's Delete). It clears `inspectedModulator` when that was the deleted one.
- **Drag a diamond:** it is `draggable` with its payload string (plain text). A custom drag type would need an exported UTType in the app's Info.plist, which is protected infrastructure.
- **+ ▸ New Modulator ▸ (LFO / Random / Macro / Clock)** (`dockNewModulator.<kind>`): calls `addQuickModulator` and leaves it unassigned. It then inspects the new modulator, so its controls can be set before it's dragged anywhere.
- **Visibility:** hidden while `model.isEditingInside`, because modulators belong to the top-level project. With no modulators, it shows only **+**.

### Drop targets

All drops accept `String`, ignore anything `ModulatorDrop.modulator(in:)` rejects, and write through `replaceModulation` in one `$project.edit` (one undo step).

- **Inspector rows** (`Views/InspectorView.swift`): every Parameters and Settings row of a canvas node (not the modulator view) assigns its own control, when that control can be modulated.
- **Pinned controls on a card** (`Views/NodeCardView.swift`): each pinned control that can be modulated assigns itself.
- **The rest of a card** opens a menu (a popover anchored at the drop point) listing `ModulatorDrop.choices`. Driven controls show their source's name ("Cutoff — LFO 2"). Choosing one assigns it.
  - A card with no choices refuses the drop.
  - The card's existing audio-file drop is unchanged.
- **Hover outline:** `NodeCardView` gets an `isModulationHighlighted` input, set by `WorkspaceView` from `hoveredModulator`'s targets. It's compared in `==`, so cards redraw when it changes.

### WorkspaceView

- Overlays the Dock bottom-trailing over the canvas.
- Passes the highlight to each card.
- Shows the Inspector when a diamond is clicked.

## Out of scope (2e)

- the Modulation Studio and double-click-to-open
- taps, inputs and multi-output rigs; drops always use output `out1`, since every 2d modulator has one
- the extra kinds in New Modulator
- the `.bakemod` library
- reordering diamonds

## Tests

- **BakeGraphTests:**
  - `quickModulatorKinds` is exactly LFO, Random, Macro, Clock.
  - `replaceModulation`:
    - replaces a modulator edge
    - replaces a canvas wire into `mod.<param>`
    - assigns a free control
    - does nothing when the same output already drives the control
    - throws and leaves the project unchanged for an unknown control
- **BakeCanvasTests (`ModulatorDropTests`):**
  - payload round trip, and other text rejected
  - choices: free first, then driven, in catalog order; empty for a node with nothing to modulate
  - the highlight set: the cards a modulator drives
- **UI tests (`CanvasUITests`):**
  - **+ ▸ New Modulator ▸ LFO** puts an "LFO 1" diamond in the Dock and opens the modulator view.
  - Clicking a diamond after selecting a card brings the modulator view back.
  - The Dock is hidden inside a custom node.
  - Dragging a diamond onto an Inspector row (`press(forDuration:thenDragTo:)`) assigns it.
    - If XCUITest can't drive SwiftUI drags reliably, this test is left out and the report says so. The drop logic stays covered by the unit tests.
