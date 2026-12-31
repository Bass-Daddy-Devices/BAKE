# docs/v2 — live V2 reference packet

This folder is the only docs agents should treat as current truth for V2,
alongside shipped code. Everything else from V1 lives in the frozen archive
and is on-demand reference only.

## What's here

- `DECISIONS.md` — decisions with reasons, newest first (note D-081 MIT superseding D-080/D-065, and D-084 moving Fractal Filter's mask to the CPU).
- `BAKE_V2_STRATEGY.md` + `BAKE_V2_ARCHITECTURE.md` — what V2 is and how it fits together.
- `BAKE_V2_ROADMAP.md` — scope and phases, with the Phase 2 progress table.
- `specs/` and `plans/` — the approved design and the task plan for each slice, dated.
- `HANDOFF.md` — setup/verify handoff and current state, with the V1 node-status table appended.

## The frozen archive

The full V1 knowledge base (frozen at tag `bake-docs-v1-freeze` in
`../BAKE_DOCS-archive/`) stays available on disk with its git history intact.
(A second untagged backup copy may sit alongside it; the tagged archive is authoritative.)
but it is **not** current truth: it contains superseded plans, brainstorming,
old agent configs, and built manual outputs. Read it only when explicitly asked.
See `.agentsignore` and the pointer rule in `AGENTS.md`.
