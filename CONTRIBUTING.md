# Contributing to BAKE V2

Thank you for helping build BAKE. This guide covers licensing and sign-off, what BAKE is looking for, how to set up your environment, and the rules every node and bug fix follows.

*(If you are an automated coding agent—or running one—read [AGENTS.md](AGENTS.md) alongside this document.)*

---

## 1. Before Your First Pull Request: License & Sign-Off

BAKE is open source under the [MIT License](LICENSE). When you contribute, your work is released under that license along with the rest of BAKE. **You keep the copyright in your work.** There is no CLA and no copyright assignment.

* **Sign off every commit (DCO).** Add a `Signed-off-by: Your Name <you@example.com>` line using `git commit -s`. This certifies the [Developer Certificate of Origin](https://developercertificate.org/): you wrote the change, or you have the right to submit it under BAKE's license. Use your real name.
  * Forgot? `git commit --amend -s` fixes the last commit, and `git rebase --signoff main` fixes a branch. Pull requests with unsigned commits cannot be merged.
* **Employer or university.** If you work for a company, or study/research at a university, make sure they allow you to contribute this work.
* **Other people's code.** Write DSP yourself from published algorithms. If a contribution includes anyone else's code, data, or assets, state its source and license in the pull request. It **must** use a permissive license (MIT, BSD, ISC, zlib, Apache-2.0, Boost, CC0, or similar) and be added to `THIRD_PARTY_NOTICES.md`. **No GPL, LGPL, or AGPL code** (it would force the entire app under copyleft terms), and nothing without a license.
* **AI tools.** You may use them. If you do:
  1. Disclose it in the pull request and add a commit trailer such as `Assisted-by: <tool>`.
  2. Read and understand every line, and be able to explain it.
  3. Make the design decisions yourself and verify the output doesn't reproduce third-party code.
  4. Confirm the tool's terms allow contributing under MIT.
  5. **AI agents never add `Signed-off-by`**—the human submitting the PR signs off.

**Why MIT:** It is simple and asks almost nothing of anyone. Anyone may build on BAKE, including commercially, as long as the notice stays. The author also sells signed, ready-to-run builds of the same software; building it yourself from this repository is always allowed.

---

## 2. What BAKE Is Looking For (The RAW Bar)

BAKE is an offline **Resampling Audio Workstation (RAW)**. Nothing runs inside a live audio callback, so every node has an unbounded time budget and access to the entire input buffer.

**The best contributions exploit offline rendering:** whole-file analysis, global lookahead, multi-pass optimization solvers, extreme oversampling, massive FFTs, high-density Metal GPU compute shaders, and batch processing.

* **No ordinary real-time ports.** A straight port of a standard 64-sample live DAW plugin will be closed unless it does something only offline processing allows.
* **No real-time fallbacks.** Ship the offline-only implementation. BAKE has no live mode or latency-bounded path to fall back to.
* **Musical defaults, wild extremes.** Defaults should sound great on the first bake; parameter ranges should push far past what a real-time plugin would dare allow.

Not sure if an idea fits? Open an issue first and describe the sound and algorithm you're after.

---

## 3. Environment, Building & Testing

**Requirements:** Apple Silicon Mac, macOS 26+, and Xcode 27 with the **Metal Toolchain** component installed. (Linux is not supported due to Metal and AVFAudio.)

Always open or build `BAKE_WORKSPACE.xcworkspace` (not the `.xcodeproj`) so Xcode resolves the local `BakeCore` Swift package.

```sh
# Fast incremental package build
swift build --package-path BakeCore

# Full package test suite (Swift Testing)
swift test --package-path BakeCore

# Long tests (main-thread responsiveness & 10-min memory budget)
BAKE_LONG_TESTS=1 swift test --package-path BakeCore

# Full macOS app build (isolated DerivedData)
xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/bake-dd build
```

---

## 4. How to Contribute

1. **Branch** from current `main`: `node-<kind>` for a node, `fix-<slug>` for a bug fix. One node or one bug per branch.
2. **Work in small, green steps.** Compile and run tests frequently. Use conventional commit messages (`feat(BakeDSP):`, `test(BakeRender):`, `fix(BakeRender):`).
3. **Run the full test suite and app build** before opening a PR.
4. **Open a pull request** explaining what changed, why, and how you tested it (paste the `swift test` and `xcodebuild` summary lines). Every commit must be signed off (`git commit -s`). For a new node, include brief listening notes—what it sounds like at defaults and extremes.

### Fixing a Bug
1. **Reproduce first:** Write a failing test that demonstrates the bug.
2. **Find the root cause:** Explain *why* it happens in the PR, not just what broke.
3. **Make the smallest fix:** No drive-by refactors, renames, or unrelated formatting changes.
4. **Prove it:** Show the new test passing alongside the full green suite.

### Infrastructure & GPU Changes
Changes to core infrastructure (`BakeGraph` compiler/model/editing/document format, `BakeRender` engine/buffer pool, `BakeSession`, `BakeCanvas` framework, `BakeGPU` Metal engine, or `BAKE/` app target) require a design discussion first. **Open an issue** describing what you need and why before writing code. Any new Metal GPU node also requires maintainer sign-off before starting.

---

## 5. Adding a Node

The compiler's exhaustive `switch` statements will flag any registration point you miss.

1. **Kind (`BakeGraph`):** Add a lower-camel-case `case` to `BakeCore/Sources/BakeGraph/Catalog/NodeKind.swift`. Kind IDs are saved in `.bake` documents and **never change** once shipped.
2. **Definition (`BakeGraph`):** Add a `NodeDefinition` in `BakeCore/Sources/BakeGraph/Catalog/NodeCatalog.swift` with pins, parameters, and a `LengthRule`, and return it from `definition(for:)`.
   * **IDs vs. Names:** Parameter IDs are lower camel case and stable forever; names are user-facing. Never start a fixed pin ID with `mod.` (reserved for Page 2 modulation pins).
   * **Units & Scales:** Every number needs a unit and range. Wet/dry effects get a **Mix** parameter. Use `scale: .exponential` for frequencies/rates and `integer: true` for counts/steps.
   * **Modulatable by default:** Every sound-shaping number and choice gets `modulatable: true`. Only structural/length parameters stay fixed (length rules, pin counts, FFT/frame sizes, band counts, filter slopes, seeds, oversampling).
   * **Saved sound never changes:** Changing a default or adding a sound-affecting parameter to an already-shipped node requires a schema migration with a frozen default. Note this in your PR.
   * **Dual-surface layout:** Put the 2–5 primary controls on Page 1 (`role: .macro`) and everything else on Page 2 (`role: .setting`). Use `shownWhen: ParameterCondition(...)` for conditional controls.
3. **Kernel (`BakeDSP` — C++20):** Add `BakeCore/Sources/BakeDSP/include/BakeDSP/<Name>.h` and `BakeCore/Sources/BakeDSP/<Name>.cpp` under `namespace bake::dsp`.
   * **Add `#include "<Name>.h"` alphabetically to `BakeDSP.h`**—this is the module entry point required for Swift C++ interop visibility and module cache invalidation.
4. **Processor (`BakeRender` — Swift):** Add `BakeCore/Sources/BakeRender/<Name>Processor.swift` (`final class` conforming to `StepProcessor`).
   * Read parameters with `bake.dsp.ParameterSignal` and control inputs with `bake.dsp.ControlInput` (**never** index a control input's buffer directly—its source may be shorter than your node; `ControlInput.valueAt(absoluteFrame)` safely holds the last value).
   * Allocate all scratch buffers in `init`.
   * Register one `case .<kind>:` in `makeProcessor` in `RenderEngine.swift`.
5. **Presentation & Discovery:**
   * Display name in `BakeGraph/Catalog/NodeKindTitle.swift` (or `Presentation.swift` as structured).
   * Add Node group in `BakeGraph/Catalog/NodeCategory.swift` (`NodeCategoryTests` will fail until added).
   * Search keywords in `BakeCanvas/Model/NodeSearch.swift` and readable choice labels in `ParameterFormat.title(forChoice:of:)`.
   * *(Optional)* Add one pure-math card visual in `BakeCanvas/Views/MoreNodeVisuals.swift` and wire it in `NodeVisualView.swift` using `.style(.tint)`.
6. **Wiki Page:** Add a one-line description and optional "Try" tip to `Tools/wiki/node-descriptions.json` (pages are generated from the catalog via `Tools/wiki/node_pages.py`).

---

## 6. DSP & GPU Rules

These rules protect BAKE's core guarantees. Breaking any of them blocks merge:

* **Bit-identical determinism:** Same document + same inputs = bit-identical output. Never use `rand()`, system clocks, thread-dependent ordering, or uninitialized memory. Use a counter-based hash (e.g., SplitMix64) indexed by an absolute frame, grain, or block number, seeded by a non-modulatable `Seed` setting.
* **Chunk invariance:** `process(frames:)` may be called with arbitrary chunk sizes. Carry state in plain structs, index modulation by `frameOffset + i`, and align block updates to absolute frame boundaries.
* **Zero per-sample allocations or locks:** Never allocate, resize containers, take locks, or perform I/O in per-sample loops. Size scratch buffers once in `init`.
* **Zero-copy unified memory:** Buffers in `BufferPool` are shared `MTLBuffer`s (`.storageModeShared`). Never store Swift scoped pointers past the C++ call, and never pass owning C++ types by value across the Swift boundary.
* **Plain C++ boundary:** Expose `noexcept` free functions over `const float*` / `float*`, counts, enums, and small POD structs.
* **Stateful oversampling:** Shapers with internal memory must use `renderOversampledStateful`, never stateless `renderOversampled`.
* **Finite & bounded:** Treat non-finite inputs as silence. Never output `NaN` or `Inf`. Guard divisions and feedback paths, and include DC blockers where needed.
* **Exact when unmodulated:** Read formerly fixed values with `bake::dsp::modulatedOr` so unmodulated renders preserve exact bits.
* **Feedback causality:** Only causal nodes (no lookahead, no whole-input analysis) may be added to `NodeCatalog.isCausal`.

---

## 7. Required Tests

Write tests using Swift Testing (`import Testing`, `@Test`, `#expect`) in `BakeCore/Tests/BakeRenderTests/<Name>Tests.swift`, using helpers in `Tests/BakeRenderTests/Support/`. Every node must include:

1. **Known answer:** Proves the DSP performs its intended mathematical/audio function.
2. **Chunk invariance:** Rendering in chunks of `777` frames equals a single-chunk render, bit for bit.
3. **Determinism:** Two consecutive renders are bit-identical (and different seeds produce different output).
4. **Finite extremes:** Every parameter at its minimum and maximum produces finite output.
5. **Modulation moves it:** Every modulatable parameter (choices included) alters output when modulated, tested in `777`-frame chunks. *(When making a shipped node's control modulatable, add its default patch to `ModulationGoldenTests` first to prove unmodulated sound is unchanged.)*
6. **Every setting matters:** Two different values of every choice and Page 2 setting produce measurably different output.
7. **End-to-end:** Render through `RenderEngine.render` verifying planned length and channel count. If the node accepts a control input, also test with a shorter source on that input.

---

## 8. Code Style

* **Swift:** Swift 6 strict concurrency, Swift Testing, `@Observable` (no Combine), 4-space indentation.
* **C++:** C++20 in `bake::dsp`, `noexcept`, compiled with `-O2` even in Debug.
* **Comments:** Only where the *why* isn't obvious, matching surrounding code.