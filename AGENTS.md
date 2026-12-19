# BAKE V2 — Instructions for Coding Agents

BAKE is an offline, node-based **Resampling Audio Workstation (RAW)** for macOS 26+ (Apple Silicon): a thin SwiftUI app backed by the `BakeCore` Swift package (graph compiler, C++20 DSP, Metal GPU compute engine, SwiftUI canvas, and bake session).

This document is the operational contract for all coding agents working on BAKE V2. Read it alongside [CONTRIBUTING.md](CONTRIBUTING.md) and the project wiki before writing code.

---

<<<<<<< HEAD
## 1. Core Philosophy & The RAW Bar

Nothing in BAKE runs in real time. Every node renders offline over contiguous whole-file buffers with an unbounded time budget.

* **No real-time plugin ports.** Do not submit basic algorithms designed to fit inside a 64-sample live DAW callback. BAKE exists for processing that breaks real-time limits: whole-file lookahead, multi-pass solvers, extreme oversampling, massive FFTs, and high-density Metal compute shaders.
* **No real-time fallbacks.** Ship the offline-only implementation. Never add a latency-bounded or "live" code path.
* **Bit-identical determinism.** Same document + same inputs must always produce bit-identical output.
* **Saved sound never changes.** Never alter the default sound of a shipped node. Any changed default or new sound-affecting parameter on a shipped node requires a schema/document migration or a frozen legacy default.

---

## 2. Architecture & Package Boundaries

The repository consists of the thin `BAKE/` app target and the `BakeCore` Swift package (six targets). Respect these strict dependency boundaries:

| Target | Language | Role | Allowed Dependencies |
| :--- | :--- | :--- | :--- |
| `BakeGraph` | Pure Swift | Document model, node catalog, editing, graph compiler, migrations, card plot math | **None** (no C++, no Metal) |
| `BakeDSP` | C++20 (`bake::dsp`) | CPU time-domain & spectral kernels, shared math/STFT/oversampling helpers | Accelerate (`vDSP`), MIT vendored libs |
| `BakeGPU` | Metal + Swift | Compute shaders (`Shaders/*.metal`), `GPUContext`, Swift kernel wrappers | Metal |
| `BakeRender` | Swift (C++ interop) | `RenderEngine`, `BufferPool`, `StepProcessor`s, `Parallel`, `NodeMemory`, `NodeAnalyzer` | `BakeGraph`, `BakeDSP`, `BakeGPU` |
| `BakeCanvas` | SwiftUI | Node editor, cards, wiring, accessibility | **`BakeGraph` only** (never renders or touches disk) |
| `BakeSession` | Swift | `@Observable` session, `@concurrent` bakes, bookmarks, `PreviewPlayer`, `.bakenode` library | `BakeGraph`, `BakeRender` |
| `BAKE/` | SwiftUI | `DocumentGroup`, window, single file picker, settings, `UTType` declarations | `BakeCore` |

### Threading & Memory Model
* **Main Actor:** UI and document state live on the main actor. Every user edit is one write to the document binding (one undo step).
* **Background Rendering:** Bakes run off the main actor (`@concurrent` in `BakeSession`) so the canvas never stalls for a frame.
* **Zero-Copy Unified Memory:** `BufferPool` allocates planned buffers as shared `MTLBuffer`s (`.storageModeShared`) in planar float layout (`[c * frames, (c+1) * frames)`). `BakeDSP` (CPU) and `BakeGPU` (Metal) operate on the exact same memory.

---

## 3. Environment, Build & Test Commands

* **Requirements:** macOS 26+, Apple Silicon, Xcode 27 with the **Metal Toolchain** component installed. (Linux builds are not supported due to Metal and AVFAudio.)
* **Always use the workspace**, not the `.xcodeproj`, so Xcode resolves the local `BakeCore` package.
* **Isolate Derived Data:** Always pass your own `-derivedDataPath` so builds never collide with the maintainer's Xcode session.

```bash
# 1. Fast incremental compile check (run after every small step)
swift build --package-path BakeCore

# 2. Full package test suite (Swift Testing)
swift test --package-path BakeCore

# 3. Long tests (main-thread responsiveness & 10-min memory budget)
BAKE_LONG_TESTS=1 swift test --package-path BakeCore

# 4. Full macOS app build (replace <agent> with your agent name)
xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/bake-dd-<agent> build
```

---

## 4. Infrastructure vs. Contribution Boundaries

Do **not** modify infrastructure without an approved issue or explicit scoped-infrastructure permission in a spec. If a task requires an infrastructure change, stop and document it under **Infrastructure Requests** in your PR/report.

**Protected Infrastructure:**
* `BakeGraph/Compiler/*`, `BakeGraph/Model/*`, `BakeGraph/Editing/*`, `ProjectPackage.swift`
* `BakeRender/RenderEngine.swift` (beyond adding a single `makeProcessor` case), `BufferPool.swift`, `StepProcessor.swift`, `PrintProcessor.swift`, `AudioSourceProcessor.swift`, `ParameterSignals.swift`
* `BakeDSP/include/BakeDSP/Modulation.h`, `TimeMap.*`, `BakeDSP/Vendor/*`, `Stretch.*`
* `BakeGPU/*` (any Metal/GPU node requires explicit sign-off before starting)
* `BakeSession/*`, `BakeCanvas/*` (beyond node titles, choice names, and a single pure-math card visual)
* `Package.swift`, Xcode project/workspace settings, entitlements, `BAKE/` app target
* `PRD.md`, `DECISIONS.md`, `ROADMAP.md`, and architecture/concept docs

*(If scoped infrastructure is explicitly permitted for a task, land it first in its own `infra:` commit with its own tests for review before building node code on top of it.)*

---

## 5. DSP, GPU & Zero-Copy Rules

Breaking any of these rules is grounds for immediate rejection:

1. **Deterministic & Counter-Based Randomness:** Never use `rand()`, system clocks, uninitialized memory, or stepped PRNGs that advance per call (which break chunk invariance). Use a counter-based hash `hash(seed, index)` (e.g., SplitMix64) indexed by an absolute frame, grain, or block number. Seeds must be non-modulatable integer settings (`.role: .setting`).
2. **Chunk Invariance:** `process(frames:)` may be called with arbitrary chunk sizes. Output must be bit-identical regardless of chunk boundaries. Carry state in plain structs, index modulation by `frameOffset + i`, and align block updates (e.g., 32-frame filter coefficient updates) to absolute frame boundaries.
3. **No Per-Sample Allocations or Locks:** Never allocate heap memory, resize containers, take locks, or perform I/O inside per-sample loops. Allocate scratch buffers in the processor's `init`, and validate large allocations against `NodeMemory` before allocating.
4. **Plain C++ Boundary:** Expose `noexcept` free functions over `const float*` / `float*`, counts, enums, and small POD structs in `namespace bake::dsp`. Never store Swift scoped pointers past the call. Never pass owning C++ types by value across the Swift boundary without explicit `SWIFT_NONCOPYABLE` / `SWIFT_SHARED_REFERENCE` ownership.
5. **Stateful Oversampling & Closed-Loop Rebuilding:** Shapers with internal memory (filters, integrators, envelopes) must use `renderOversampledStateful` with per-channel state—never stateless `renderOversampled`. Never rebuild a signal by integrating a shaped derivative open-loop; close the loop so each step tracks the input.
6. **Finite & Bounded:** Treat non-finite inputs as silence. Never output `NaN` or `Inf`. Guard all divisions and feedback paths, and include DC blockers where processes can introduce DC offset.
7. **Exact Units & Single Application:** Convert milliseconds via `ms * 0.001 * sampleRate` and decibels via `pow(10, dB / 20)`. Apply gain once. Apply wet/dry `Mix` once at the very end against the untouched dry input: `out = mix * wet + (1 - mix) * dry`.
8. **Feedback Causality:** Only causal nodes (no lookahead, no whole-input analysis) may be marked `NodeCatalog.isCausal` and participate in feedback loops.

---

## 6. Checklist: Adding a Node

1. **Catalog (`BakeGraph`):** Define the node in `NodeCatalog.swift` (pins, shape/length rule, parameters). Put the 2–5 primary controls on Page 1 (`role: .macro`) and everything else on Page 2 (`role: .setting`). Use `shownWhen: ParameterCondition(...)` for conditional controls.
2. **C++ Kernel (`BakeDSP`):** Add `include/BakeDSP/<Name>.h` and `<Name>.cpp` under `namespace bake::dsp`. **Add `#include "<Name>.h"` alphabetically to `BakeDSP.h`** (required for Swift C++ interop visibility and module cache invalidation).
3. **Processor (`BakeRender`):** Implement `<Name>Processor.swift` conforming to `StepProcessor`. Add **one** `case .<kind>:` in `RenderEngine.makeProcessor`.
4. **UI Presentation (`BakeCanvas` & `BakeGraph`):**
   * Add display name to `NodeKind.title` and any choice labels to `ParameterFormat.title(forChoice:of:)` in `Presentation.swift`.
   * Add the node to its Add Node group in `NodeCategory.swift` (`NodeCategoryTests` will fail until this is done).
   * *(Optional)* Add one pure-math card visual to `MoreNodeVisuals.swift` and wire it in `NodeVisualView.swift` using `.style(.tint)`.
5. **Tests (`BakeRenderTests`):** Add `<Name>Tests.swift` covering all required test categories below.

---

## 7. Required Tests (Swift Testing)

Write tests using Swift Testing (`import Testing`, `@Test`, `#expect`) in `BakeCore/Tests/BakeRenderTests/<Name>Tests.swift`, using helpers in `Tests/BakeRenderTests/Support/`.

Every node must include:
1. **Known Answer:** Proves the DSP performs its intended mathematical/audio function.
2. **Chunk Invariance:** Rendering in chunks of `777` frames equals a single-chunk render, bit for bit.
3. **Determinism:** Two consecutive renders are bit-identical (and different seeds produce different output).
4. **Extremes Are Finite:** Every parameter at its minimum and maximum produces finite output.
5. **Modulation Moves It:** Every modulatable parameter (including choices) alters output when modulated, tested in `777`-frame chunks. *(When making a shipped node's control modulatable, add its default patch to `ModulationGoldenTests` first to prove unmodulated sound is unchanged.)*
6. **Every Setting Matters:** Every choice and Page 2 setting produces measurably different output for two different values.
7. **End-to-End:** Render through `RenderEngine.render` (Audio → Node → Print, or LFO → Control Node → Filters → Print) verifying planned length and channel count. If the node takes a control input, also test with a shorter source on that input.

---

## 8. Bug Fixing Workflow

1. **Reproduce first:** Write a failing test that demonstrates the bug (or exact repro steps if UI-only). No fix without a reproduction.
2. **Root cause:** Explain *why* it happens, not just *what* broke. If the root cause is in protected infrastructure, stop and report it instead of editing infrastructure.
3. **Smallest fix:** Change only what is required. No drive-by refactors, renames, or unrelated formatting changes.
4. **Prove it:** The new test passes and all existing suites remain green.

---

## 9. Git, Branching & Verification Rules (Hard Rules)

* **Your own checkout only:** Never switch branches, reset, stash, commit, or build inside the maintainer's primary checkout.
* **Branching:** Always branch from current `main`: `<agent>/node-<kind>` or `<agent>/fix-<slug>`. One node or one bug per branch. Never commit to `main`, force-push, or rewrite shared history.
* **Never resurrect deleted branches:** Before pushing, run `git ls-remote --heads origin <branch>`. If a previously pushed branch is gone from origin, it was deleted intentionally—do not push it back; ask first.
* **Small, green steps:** Edit one logical step or file group at a time, run `swift build --package-path BakeCore`, and commit with conventional messages (`feat(BakeDSP):`, `test(BakeRender):`, `fix(BakeRender):`, `infra:`). Never edit dozens of files and compile once at the end.
* **Stop on spec gaps:** If a step cannot be completed as specified (missing dependency, disallowed infra file, impossible test), stop, push what is green, and document the gap under **Open Questions**. Do not improvise workarounds.

### Proof, Not Claims
Every pull request or handoff report **must** paste the verbatim output of these commands, run *after* your final commit:
1. `git log --oneline origin/main..HEAD`
2. `git status --short` (must be clean)
3. `git ls-remote --heads origin <your-branch>` (remote SHA must match `HEAD`)
4. Summary lines from `swift test --package-path BakeCore` (all targets green)
5. Build result from `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd-<agent> build`

If you cannot run builds or tests in your environment, the very first line of your report/PR must state **`UNVERIFIED — not built or tested`**.

---

## 10. Code Style & Licensing

* **Swift:** Swift 6 strict concurrency, Swift Testing (`@Test`, `#expect`), `@Observable` (no Combine), 4-space indentation. Match surrounding code; add comments only where the *why* isn't obvious.
* **C++:** C++20 in `bake::dsp`, `noexcept`, zero per-sample allocations, compiled with `-O2` even in Debug.
* **Licensing (MIT):** BAKE is MIT-licensed. **Zero code from GPL, LGPL, or AGPL projects.** Write DSP from published algorithms; any vendored permissive code requires maintainer approval and an entry in `THIRD_PARTY_NOTICES.md`.
=======
**Style:** Swift 6, Swift Testing, `@Observable` (no Combine), 4-space indentation, comments only where the code isn't obvious, matching the surrounding code. C++20 kernels in `bake::dsp`, `noexcept`, no allocation in per-sample loops.

**Docs:** V2 truth is `docs/v2/` + shipped code. The frozen V1 archive (`BAKE_DOCS/` or `../BAKE_DOCS-archive/`) is on-demand reference only — read it only when explicitly asked, never as current truth.
>>>>>>> muse/fix-bake-docs-v2-freeze
