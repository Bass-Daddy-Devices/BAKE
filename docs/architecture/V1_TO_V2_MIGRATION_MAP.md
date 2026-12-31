# V1 → V2 Migration Map (UI / Canvas)

What a V1 view does, what its V2 replacement is, and which files change.
V2 truth is `docs/v2/` + shipped code; the frozen V1 archive is reference only.

## The one-line rule

Do not copy V1 Page 1 / Page 2 (`P1`/`P2`) card flips or card-face
`mod.<param>` pin spawning from legacy `BakeCanvas` views. V2 shows parameters
in the persistent Right Inspector and pins at most 1–3 controls per card.

## V1 patterns (current tree) → V2 replacements

| V1 (don't copy) | Where it lives | V2 (build this) |
|---|---|---|
| Card body flips P1 (macros) ↔ P2 (modulation + settings); `flip(_:)`, `page(of:)` | `BakeCanvas/Model/CanvasModel.swift`, `BakeCanvas/Views/NodeCardView.swift` (`pages(flipped:)`) | Static card: header + pins + pinned controls only. Strip flips from `NodeCardView`; all editing moves to the Inspector |
| `MacroPage`: lists `role: .macro` params as the card face | `BakeCanvas/Views/ParameterControls.swift` | Pin circle per Inspector row: hollow = Inspector only, filled = pinned on card. `Node.pinnedParameters: [ParameterID]` is the source of truth |
| `ModulationPage`: tick a param to spawn a `mod.<param>` pin, then settings below | `ParameterControls.swift` (`ModulationPage`) | Inspector **Modulation** section: assign modulator without spawning card pins; settings live in the Inspector **Settings** section, no flip needed |
| Control wires on the main canvas for modulation (e.g. Macro → `mod.q`) | Node graphs in `.bake` documents | Active Mods Dock (bottom-right): drag a Mod diamond onto a card or Inspector slider. Follower nodes listen through the `Tap Audio From` menu in the modulator's Inspector view (2e-2) — zero wires on the main canvas |
| Modulator sub-patches inline on the main graph | Node graphs | Modulation Studio pop-out: one focused `WorkspaceView` per modulator; `Macro` nodes inside surface as top-level Inspector dials |
| `role: .macro` = "shows on card" | `BakeGraph/Catalog/NodeDefinition.swift` (`ParameterRole`) | Migration populates `pinnedParameters` from legacy `.macro` roles once (Schema 12); newly created V2 nodes start clean |

## Data-model changes (Phase 1, before any canvas work)

1. `Node.pinnedParameters: [ParameterID]`; v1 migration fills it from `.macro` roles.
2. `CustomNodeDefinition` gains `kind: .modulation` with `.control` ports;
   `project.modulators` plus virtual control `Edge` support.
3. `CustomNodeFlattener` flattens active modulator rigs into control nodes wired
   to `mod.<param>` targets — zero changes to `Scheduler`/`ParameterSignal`.
4. Extend `ModulationGoldenTests` so unmodulated sound is proven unchanged.

Phases 2–3 then strip `NodeCardView` flips, build the Inspector, the NODES
sidebar tree, and the Active Mods Dock (see `docs/v2/BAKE_V2_ARCHITECTURE.md`
and `docs/v2/BAKE_V2_ROADMAP.md`).

## Guardrails

- Saved `.bake` documents must still render bit-identically after migration
  (frozen defaults + golden tests, per `AGENTS.md` §1).
- `BakeCanvas` keeps its `BakeGraph`-only dependency: no rendering, no disk.
- Seeds stay non-modulatable integer settings (`role: .setting`).
