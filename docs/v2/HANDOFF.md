---
title: BAKE — handoff for agents without the Mac
description: "Summary of BAKE for cloud sessions: what it is, current state, the rules, how to verify C++ without a Mac, and how to deliver. Back in git under docs/v2 since 2026-12-19; state updated 2026-12-30."
tags:
  - handoff
  - agents
---
# BAKE — handoff for agents without the Mac (cloud sessions)

> This file lives in git at `docs/v2/HANDOFF.md` (the live V2 packet, promoted 2026-12-19); a cloud clone has it. The frozen V1 knowledge base is on the owner's Mac only and is reference, not current truth.

Read this, then `AGENTS.md`, then `.agents/skills/bake-contributor/SKILL.md` and its spec
(`references/node-development-spec.md`, the full contract). V2's current truth is `docs/v2/`
(decisions, strategy, architecture, roadmap, and the specs and plans for each slice) plus the code.

## What BAKE is

An offline, node-based audio workstation for macOS 26+ on Apple Silicon: a **Resampling Audio
Workstation** (RAW). You patch nodes on a canvas (Audio → effects → Bake) and *bake* the result to a
file. Nothing is real-time, so no node has a time budget.

A SwiftUI app sits over the Swift package `BakeCore`:

| Package | What it holds |
|---|---|
| `BakeGraph` | Model, catalog, editing, compiler, file formats |
| `BakeDSP` | C++20 kernels |
| `BakeGPU` | Metal |
| `BakeRender` | Engine and processors |
| `BakeCanvas` | SwiftUI canvas |
| `BakeSession` | Bakes, files, the library, the media cache |

## State (2026-12-30, `main` @ `f7c8118`)

- **V2 is under way.** Phase 1 (schema 12: `Node.pinnedParameters`, modulators as `.modulation` custom
  nodes, [D-083](./DECISIONS.md)) and Phase 2 slices 2a–2e-2 are merged: the Right Inspector with
  Pin-to-Card, static cards with no P1/P2 flips, modulation from the Inspector, the Active Mods Dock,
  the Modulation Studio, and Modulator Taps (Tap Audio From, loops refused at edit time). Next is 2e-3,
  the `.bakemod` library. The table is in [`BAKE_V2_ROADMAP.md`](./BAKE_V2_ROADMAP.md), Phase 2.
- **75 node kinds in Add Node**, plus `custom`, `customInput`, `customOutput` and `stepSwitchFanOut`
  (a legacy kind that keeps saved Switches working). `NodeCatalog.swift` and `NodeCategory.swift` are
  the source of truth.
- **Schema version 12.** Every default or behaviour change to a shipped node comes with a frozen
  default in `BakeGraph/Model/ProjectMigration.swift`, so saved documents never change sound.
  `ModulationGoldenTests` fingerprints the default patches.
- **Fractal Filter runs on the CPU** since 2026-12-29 ([D-084](./DECISIONS.md)): Metal's `sin`/`pow`
  gave different bits on different GPUs. Sound-affecting GPU math must be bit-identical across GPU
  families, or move to the CPU.
- **Known test gap:** on macOS 27.2 the XCUITests that drag (diamond drops, pin wiring, sliders) fail
  on every branch, because synthesized drags don't reach the app. Menu items are found by title,
  because SwiftUI menu identifiers aren't exposed there.

## Rules that never bend

- **Real-time policy.** BAKE rejects nodes that are basic real-time plugin ports (see
  `.agents/skills/bake-contributor/SKILL.md`). Use the `bake-node-auditor` skill to vet a node before
  review.
- **Deterministic, chunk-invariant renders.** A render in 777-frame chunks equals one whole render.
  Multicore work only splits pieces that write disjoint output and read finished input.
- **Saved documents never change sound:** frozen defaults, plus golden hashes in the tests.
- **Memory.** Nodes check scratch that grows with the file against memory first
  (`BakeRender/NodeMemory.swift`). No allocation in per-sample loops.
- **Random and periodic values** come from the absolute frame or a counter-based hash, never a
  generator that advances per call (D-024). Never rebuild a signal by integrating a shaped derivative
  open-loop (D-023).
- **Triggers:** a control rising above 0.5 is a bang. With nothing wired, timing nodes repeat on their
  own Every timer; they never just run once.
- **No Audio, Bake or Preview inside custom nodes.**
- New kernel headers are listed in `BakeDSP/include/BakeDSP/BakeDSP.h`.

## You can't build here — verify the C++ anyway

BAKE needs macOS, Xcode 27 and Metal, so `swift test` and `xcodebuild` won't run on Linux. Everything
you commit is **UNVERIFIED** until the owner's Mac runs it; say so at the top of your report. But the
DSP kernels are plain C++20 with no Apple dependencies, so **do check them**:

```bash
mkdir -p /tmp/k/BakeDSP && cp BakeCore/Sources/BakeDSP/include/BakeDSP/*.h /tmp/k/BakeDSP/
cp BakeCore/Sources/BakeDSP/<Name>.cpp /tmp/k/ && cd /tmp/k
# write main.cpp: call your render function on known inputs, print/assert the known answers,
# then render in 777-frame chunks and compare with one whole render.
clang++ -std=c++20 -O2 -I. main.cpp <Name>.cpp -o check && ./check
```

Paste that harness's output in your report, and don't commit the harness. Still write the Swift
Testing tests the spec requires; they run on the Mac later.

## Your tasks

V1 shipped (1.0.0), and V2 is built in slices, each specced and planned with the owner in `docs/v2/specs/`
and `docs/v2/plans/`. Don't start a slice, a node or an infrastructure change without a task from the
owner. Ask, or take the task you were given.

Kinds of work that fit a cloud session, when the owner asks:

- a node specified in a new section of `references/open-node-specs.md`, built exactly to that spec;
- a `bake-node-auditor` sweep (read-only), scoring nodes against the RAW bar into a backlog;
- known-answer and chunk-invariance tests for nodes whose tests are thin.

Past review failures to avoid:

- a ms-vs-seconds unit mix-up;
- a gain applied twice;
- tests that agreed with the code but not with the spec. Write known-answer tests from the spec's
  numbers, not from your output.

## How to deliver

- Branch from the current `main` (`claude/<topic>` or `<agent>/node-<kind>`). Never commit to or
  merge into `main`, and never force-push. The owner reviews and merges on the Mac (PR #4 is the
  model).
- Touch only the files your task lists.
  - **A node's files:** kind, catalog, `BakeDSP` .h/.cpp + `BakeDSP.h`, processor, the engine's one
    `case`, the title in `BakeGraph/Catalog/NodeKindTitle.swift`, its Add Node group in
    `NodeCategory.swift`, and tests.
  - **Infrastructure** (compiler, engine, migrations, schema) is Claude-on-the-Mac work unless your
    task says otherwise. Describe what you need instead.
- Commit the report on the branch at `reports/YYYY-MM-DD-cloud-<topic>.md` (template in the spec).
  The reviewer moves it into the knowledge base before merging.
  Start it with **UNVERIFIED — not built or tested on macOS**, and include the clang harness output.
- Paste `git log`, `git status` and `git ls-remote` in the report, and push the branch.

## Where things are explained

For V2: `docs/v2/` and the code. The V1 wiki in the frozen archive (`BAKE_DOCS/wiki/`) describes the
code as of `6d6a755` (2026-11-03) and is reference only.

---

## Node status (imported 2026-12-18 from frozen `BAKE_DOCS/Node Status.md`)

# Node status

What's done and what's left, in one place. Checked against the code on `main` (`a6d4068`, 2026-11-05). For pins, controls and settings, see the wiki's [node catalog](wiki/modules/node-catalog.md). For the V1 list, see [Items That Need To Be Addressed Before V1](Items%20That%20Need%20To%20Be%20Addressed%20Before%20V1.md).

| Status | Count |
|---|---|
| ✅ Done | 76 (75 nodes in the Add Node menu, plus Pairwise Convolver as a patch) |
| 🟠 Planned for V1 | 0 (the Batch family is complete; Spectral Painting is parked) |
| ⚪ Planned later | 5 |
| 💡 Idea (V1 or not: owner to decide) | 14 |

## ✅ Done (76)

The **Proposed sub-group** column is a suggestion for splitting the long Effects menu; nothing has moved yet.

| Node | Add Node group | Proposed sub-group |
|---|---|---|
| Audio | In & Out | |
| Batch Audio | Batch | (2026-11-04: a folder, one file per pass) |
| Large Audio Processor | Batch | (2026-11-04: one long file, one slice per pass) |
| Photo Booth | Batch | (2026-11-05: a chunk of its input at each trigger, one per pass) |
| Concatenate | Batch | (2026-11-04: every pass joined into one signal) |
| Corpus Scatter | Batch | (2026-11-05: every pass scattered along one timeline) |
| Ensemble Averager | Batch | (2026-11-05: the spectral average of every pass) |
| Combinatorial Matrix | Batch | (2026-11-05: every A × B × C layering, one file each) |
| For Each Splitter | Batch | (2026-11-05: each file down chosen outputs by Mode) |
| Spectral Sorter | Batch | (2026-11-05: each clip to Low, Mid or High by a measure) |
| Merry-Go-Round | Batch | (2026-11-05: each pass dealt to an output by Order, Hold at a time) |
| Batch Conform | Batch | (2026-11-05: each file stretched and repitched to a target tempo and key) |
| Pairwise Convolver | Batch | (2026-11-05: a patch, not a node: Audio → Convolver ← Batch Audio; see the wiki's pairwise convolution guide) |
| Generator | In & Out | |
| Preview | In & Out | |
| Bake | In & Out | |
| Batch Bake | Batch | (2026-11-04: one file per pass; 2026-11-05: Naming — Name + Number, Random Words — and Clean Up, which are the spec's Random Namer and Auto-Prune & Normalize) |
| Filters | Effects | Filters |
| Dual Filter | Effects | Filters |
| Resonator | Effects | Filters |
| Compressor | Effects | Dynamics |
| Limiter | Effects | Dynamics |
| Distortion | Effects | Distortion |
| Redux | Effects | Distortion |
| Waveshaper | Effects | Distortion |
| Wavefolder | Effects | Distortion |
| Derivative Distortion | Effects | Distortion |
| Residual Explosion | Effects | Distortion |
| Sub-Harmonic Synth | Effects | Distortion |
| Tape Degrade | Effects | Distortion |
| Adaptive Clipping | Effects | Distortion |
| Phaser | Effects | Modulation FX |
| Flanger | Effects | Modulation FX |
| Chorus / Ensemble | Effects | Modulation FX |
| Frequency Shifter | Effects | Modulation FX |
| Delay | Time | |
| Convolver | Time | |
| Reverb | Time | |
| Granular Cloud | Time | |
| Temporal Shatter | Time | |
| Half Time | Time | |
| Beat Repeat | Time | |
| Looper | Time | |
| Stutter | Time | |
| Step FX | Time | |
| Stretch | Time | |
| Reverse | Time | |
| Vocoder | Spectral | |
| Spectral Resynthesis | Spectral | |
| Fractal Filter | Spectral | |
| OTFT Compressor | Spectral | Dynamics too? |
| Single Cycle | Wavetable | |
| Wavetable Factory | Wavetable | |
| Mixer | Routing | |
| Gain / VCA | Routing | |
| Utility | Routing | |
| Switch | Routing | |
| Channel Splitter | Routing | |
| Channel Merger | Routing | |
| Frequency Splitter | Routing | |
| Mid/Side Encoder | Routing | |
| Mid/Side Decoder | Routing | |
| Feedback | Routing | |
| LFO | Modulation | |
| Random | Modulation | |
| Sample & Hold | Modulation | |
| Macro | Modulation | |
| Envelope | Modulation | |
| Envelope Follower | Modulation | |
| Pitch Follower | Modulation | |
| Transient Detector | Modulation | |
| Feature Follower | Modulation | |
| Clock | Modulation | |
| Math | Modulation | |
| Logic | Modulation | |
| Quantizer | Modulation | |

Also built, but not in the Add Node menu as nodes of their own: **Custom** nodes (with their Inputs and Outputs cards, under Add Node › Custom) and **Switch (fan-out)**, the legacy kind that keeps Switches saved before schema 10 sounding the same.

## 🟠 Planned for V1 (0)

**Batch family:** complete (2026-11-05). Every node of the [Batch Node Family](Batch%20Node%20Family.md) spec and the owner's Group D ideas is built, as a node, as a setting where files are written (Random Namer, Auto-Prune & Normalize), or as a patch (Pairwise Convolver). Decisions D-066 to D-075.

No nodes are left for V1. Spectral Painting was parked by the owner (2026-11-05, [D-077](DECISIONS.md)); it is under Planned later.

## ⚪ Planned later (5)

| Node           | Where it's planned    | Notes                                                                    |
| -------------- | --------------------- | ------------------------------------------------------------------------ |
| AU Host        | Roadmap Wave 5        | Offline Audio Unit hosting, out of process                               |
| Render (cache) | Roadmap Wave 2        | Caches a branch's result by fingerprint so unchanged steps don't re-bake |
| Chopper        | Roadmap Wave 3        | Slices by transient or grid, with an output per slice                    |
| Crossfader     | Roadmap Wave 2 (open) |                                                                          |
| Spectral Painting & Erasing | Parked (D-077) | The owner's early idea: any effect, or several, painted onto the spectrum, possibly a group node. Parked until it's clear how or whether it fits; no spec. |

## 💡 Ideas (14)

From `brainstorming/nodes/`. The owner liked these; whether any go into V1 is the owner's call.

| Idea | From | Needs |
|---|---|---|
| Spectral Denoise | Offline-Native Ideas | Spectral framework (exists) |
| Audio Mosaic | Offline-Native Ideas | The Batch family |
| Time Warp To | Offline-Native Ideas | |
| Phase Reconstruction | Offline-Native Ideas | Spectral framework (exists) |
| Codec Generations | Offline-Native Ideas | |
| Sigma-Delta Crusher | Offline-Native Ideas | |
| Variation Sweeps | Offline-Native Ideas | Batch Bake (a Bake feature, not a node) |
| Match Target | Moonshots | Inverse patching; research |
| Structure Shuffle | Moonshots | |
| Mask Inverter | Moonshots | Spectral framework (exists) |
| Neural family | Moonshots | Core ML |
| Markov Gate | Node Ideas 2 | |
| Spectral Morph | Node Ideas 2 | Spectral framework (exists) |
| Binaural HRTF Panner | Node Ideas 2 | HRTF data with a permissive license |
