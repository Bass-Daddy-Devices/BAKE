Executive Summary & Core Philosophy

**BAKE v1.0.0** established the offline, deterministic, Apple Silicon Resampling Audio Workstation (`BakeGraph`, `BakeDSP` C++20, `BakeGPU` Metal, `BakeRender`, `BakeSession`, `BakeCanvas`) with 75 nodes, whole-file look-ahead processing, batch passes, `.bake` project packages, and baked WAVs with embedded patches.

**BAKE v2.0** evolves the workstation along two complementary pillars:

1. **A Visual-First, Two-World UI/UX Architecture:** Replacing cluttered dual-surface cards (`P1`/`P2` flips) and tangled control wires on the main graph with a clean **Main Audio Canvas**, a persistent **Slide-Out Right Inspector**, an **Active Mods Dock**, and an isolated **Pop-Out Modulation Studio**.
2. **100% Offline, Native Apple Silicon AI & ML Nodes (`BakeML`):** Treating neural inference—and bake-time micro-training—as first-class offline DSP primitives via **Metal 4 ML Passes (`MTLTensor`) / Core ML** and **MLX Swift** on Apple Silicon unified memory, backed by an on-demand **Model Registry**, **BYOM** loaders, and strict adherence to BAKE's RAW philosophy, determinism, and MIT licensing.

--------------------------------------------------------------------------------

Part I: UI/UX & Workspace Architecture

Workspace Spatial Layout

The v2.0 workspace divides the screen into four persistent, low-friction zones:

- **Left Sidebar — NODES Browser:**
    - Collapsible category tree (`IN & OUT`, `BATCH`, `EFFECTS`, `TIME`, `SPECTRAL`, `WAVETABLE`, `ROUTING`, `CUSTOM`, plus `ML / NEURAL`) for drag-and-drop or click-to-add discovery, working alongside the `⌘K` quick-search palette.
- **Center — Main Audio Canvas (`WorkspaceView`):**
    - Dedicated strictly to the audio signal path (orange wires).
    - Cards are compact and visual-first, leaving generous canvas space for complex resampling chains and `Feedback` loops.
- **Bottom-Right — Active Mods Dock:**
    - A floating dock containing teal diamond/pill slots (`◇ ◇ ◇ +`) representing every modulator instantiated in the current patch.
- **Right Drawer — Context-Sensitive INSPECTOR:**
    - Dynamically inspects whichever **Audio Node** is selected on the canvas or whichever **Modulator Slot** is selected in the Active Mods Dock (or displays global Patch Settings when nothing is selected).

--------------------------------------------------------------------------------

The Minimal "Visual-First" Node Card

Replacing v1.0.0's `DualSurface` card flips (`P1` ↔ `P2`), v2.0 node cards act as streamlined visual signal blocks:

- **Default Card Anatomy:**
    - **Header:** Node title, status dot, and compiler issue badge.
    - **Pins:** Audio `In` / `Out` ports (and fixed audio sidechains/returns). Spawned modulation pins and tiny trim knobs are removed from the main card face.
    - **Visual Body:** The node’s live mathematical plot (filter frequency response, waveshaper transfer curve, step grid) and/or its **Last Bake** waveform & spectrogram preview (with a faint ghost overlay of the input waveform for instant before/after comparison). For ML nodes whose weights are not yet cached locally, the card displays a download state (mirroring `Missing` / `Locate…` on `Audio` cards) showing model size, license, and SHA-256 verification status.
- **User-Curated "Pin to Card" Controls:**
    - By default, cards have **zero sliders** on their face.
    - Users toggle a **Pin circle** next to any parameter in the Right Inspector to expose only the 1–3 controls they actively tweak on that specific card.
    - For `CustomNode` instances, promoted parameters (`Node.promoted`) and `Macro` dials automatically act as the initial pinned controls.

--------------------------------------------------------------------------------

The Slide-Out Right Inspector

Selecting a node (single-click updates an open inspector; double-click opens it if closed) reveals a full-height SwiftUI inspector organized into **Parameters**, **Settings**, and **Modulation**:

Parameter Row Anatomy

Each row in the Inspector delivers complete control in one horizontal line:

1. **Parameter Name & Readout:** Exact numeric entry or choice picker.
2. **Pink Value Slider:** Sets the base parameter value (`base`), with a teal range lane underneath showing live modulation excursion (possible range before bake; actual swept range with an animated replay dot after bake).
3. **Teal Modulation Circle (Target Button):**
    - Clicking opens a picker listing all active modulators in the patch and their outputs (e.g., `Wobble LFO › Out 1`), plus a **+ New Modulation…** shortcut.
    - Once assigned, the modulator's name (`MOD NAME`) appears underlined in teal directly beneath the slider.
    - Dragging or clicking the teal circle (or using an inline trim slider next to `MOD NAME`) adjusts the **Modulation Trim (-1.0 to +1.0)**.
4. **Pin Circle (Right Edge):**
    - **Hollow circle:** Parameter lives in the Inspector only.
    - **Filled pink circle:** Parameter is pinned directly onto the node’s canvas card.

Settings Section

All non-modulatable or structural/configuration parameters (`FFT Size`, `Oversampling`, `Slope`, `Seed`, `Bit Depth`, `Clean Up` toggles, ML `Model Version` / `Weight Hash`) live cleanly in the Inspector without needing a card flip.

--------------------------------------------------------------------------------

Wire-Free Modulation & The Modulation Studio

Rather than deleting node-based modulation or forcing teal wires onto the main audio graph, BAKE v2.0 gives modulation **its own dedicated pop-out environment**:

A. The Active Mods Dock (Bottom-Right Corner)

- Displays a teal diamond/pill slot for every active modulator in the project, plus a **+ button** (offering _Blank Mod_, _Quick LFO_, _Quick Envelope_, _Quick Follower_, or _From Mod Library…_).
- **Single-Click a Mod Slot:** Opens that modulator in the Right Inspector, displaying:
    - Top-level controls (any `Macro` dials inside the modulator, or the core controls if it's a 1-node modulator).
    - A **Targets List** showing every parameter on the main canvas currently driven by this modulator, complete with quick `Trim` sliders and `Unlink` buttons.
- **Drag-and-Drop Assignment:** Dragging a Mod diamond from the dock onto any DSP card on the canvas (or onto a specific slider in the Inspector) links it immediately.
- **Hover Highlighting:** Hovering over a Mod slot highlights all target DSP cards it drives on the main canvas.

B. The Modulation Studio (Pop-Out Window)

Double-clicking a Mod slot (or clicking **Edit Graph**) opens a dedicated, resizable pop-out window (`MOD NAME`) running a focused `WorkspaceView`:

- **Full Modular Patching:** Inside this window, users can build anything from a single 1-node LFO to a 20+ node control network using `Clock`, `LFO`, `Envelope`, `Random`, `Sample & Hold`, `Math`, `Logic`, `Quantizer`, `Macro`, and offline neural modulation nodes.
- **Mod Output Block (Right Edge):** Reuses v1's single-card `Outputs` boundary pattern (`Node.ports: [CustomPort]`) to expose one or more named control outputs (`Out 1`, `Out 2`, `+`) to the rest of the patch.
- **Audio Sidechain / Tap Block (Left Edge):** When a modulator uses audio-driven analysis (`Envelope Follower`, `Pitch Follower`, `Transient Detector`, `Feature Follower`, or neural followers), a left-edge tap block lets the user pick any audio node's output from the main canvas via a dropdown (`Tap Audio From: Filters 1 Out`) in the Inspector—requiring zero wires on the main canvas.
- **Reusable Library (.bakemod / .bakenode):** Named modulation rigs can be saved to `~/Library/Application Support/BAKE/Modulations/` and reused across any project.

--------------------------------------------------------------------------------

Part II: Native Apple Silicon AI & ML Architecture

Backend Strategy & Fitting BAKE’s Technical Constraints

All AI/ML features in BAKE v2.0 are engineered as offline, non-real-time RAW primitives on macOS 26+ (Apple Silicon), with zero external Python dependencies and zero real-time fallbacks.

1. Dual Native Runtime Strategy (`BakeML`)

Add a dedicated **BakeML** target inside `BakeCore` as a peer to `BakeDSP` and `BakeGPU`. **Strict dependency rule:** `BakeGraph` and `BakeCanvas` remain completely ML-free; only `BakeRender` imports `BakeML`. Both runtimes integrate with BAKE's `.storageModeShared` `MTLBuffer` unified memory pool:

|Runtime|Best Fit in BAKE v2.0|Zero-Copy & Memory|Determinism & Trade-offs|
|---|---|---|---|
|**Metal 4 ML Passes (`MTLTensor`) / Core ML**|Fixed-architecture inference: stem separation, denoising, neural codecs, pitch/feature extractors|Dispatches Core ML–converted models directly on the GPU timeline via `MTLTensor`, sharing `MTLDevice` and unified memory with `BakeGPU`.|**Avoid ANE (`all`)** when cross-chip bit-exactness is needed, as ANE FP16/INT8 paths vary across chip generations. Pin GPU/Metal FP32 or deterministic Metal 4 passes for tightest reproducibility.|
|**MLX Swift**|Dynamic audio lengths, generative/diffusion nodes, and **bake-time micro-training** (gradient computation)|Native Apple Silicon unified memory with zero-copy CPU/GPU arrays and lazy graph fusion; loads `.safetensors` directly without `.mlmodelc` compilation tax.|Pure Swift 6 + Metal integration; requires explicit seeded RNG (`MLXRandom.seed`) and FP32 enforcement for golden-hash parity.|

2. Protecting BAKE's Core Invariants

- **Whole-File & Chunk Invariance:** Because audio ML models have large receptive fields and cannot process arbitrary 777-frame chunks without boundary artifacts, ML processors mirror `Stretch` and `Convolver`: either execute as a whole-buffer step (consuming the full input slot once and slicing `[frameOffset ..< frameOffset + count]`) or enforce **fixed-stride overlap-add aligned strictly to absolute frame 0** with carried overlap state so external chunk boundaries never alter internal windowing.
- **Memory Budget Accounting:** `RenderEngine` refuses renders exceeding **75% of system RAM**. Extend `GraphCompiler`'s memory estimator so every ML step reports `weightBytes + peakActivationBytes(forFrameCount:)` before allocation begins.
- **Determinism & ML Determinism Policy:**
    - Pin execution precision (FP32 where feasible), forbid non-deterministic GPU atomic reductions, and route every stochastic operation (diffusion noise, latent sampling, dropout, micro-training init) through the node's explicit `Seed` parameter (`MLXRandom.seed` or BAKE's counter-based hash).
    - Where Apple Silicon chip generations introduce minor floating-point ULP drift in third-party ML backends, enforce a documented **ML Determinism Policy**: **same-machine bit-identical**, with **cross-chip tolerance** $\le 10^{-5}$ **RMS**, rather than silently breaking v1's determinism contract.

3. Model Distribution, Versioning & MIT Licensing

BAKE v1 ships as a ~6.5 MB DMG under the MIT License. Bundling raw model weights inside the app binary would bloat the download and introduce licensing conflicts:

- **On-Demand Model Registry (`BakeSession`):** Keep the app bundle lean. Downloaded weights live in `~/Library/Application Support/BAKE/Models/<model-id>/<sha256>/`. Dropping an ML node onto the canvas for the first time shows a card download state (with size, license, and SHA-256 verification).
- **Protecting Saved Sound Never Changes:** Every ML node serializes its exact `modelID` and `weightHash` in `project.json` and in the embedded WAV workflow chunk. Never silently overwrite weights with a newer checkpoint—new checkpoints ship as new selectable model versions so old `.bake` files always reproduce their original sound.
- **Two-Bucket MIT Licensing Hygiene:** No GPL, LGPL, AGPL, CC-BY-NC, or research-only weights may ship with BAKE. Models split into two buckets:
    1. **Official BAKE Model Packs:** Strictly permissive weights (MIT, Apache-2.0, BSD, CC0) documented in `THIRD_PARTY_NOTICES.md`.
    2. **Bring-Your-Own-Model (BYOM) Nodes:** Generic loader nodes (e.g., _Neural Audio Loader_ for local `.safetensors`, `.mlpackage`, or ONNX files) that work like Audio Unit hosting—users supply their own local weights at runtime, keeping BAKE's codebase 100% MIT.

--------------------------------------------------------------------------------

ML Node Archetypes (Clearing BAKE's RAW Bar)

Every ML node must exploit offline look-ahead, multi-pass iteration, sample-accurate modulation, or batch awareness—no real-time plugin ports:

1. Whole-File Analysis, Separation & Control Extraction

- **Neural Stem / Residual Splitter (`Routing`):**
    - **Pins:** `In` (Audio) → `Vocals`, `Drums`, `Bass`, `Other` (Audio).
    - **RAW Edge:** Runs multi-pass iterative separation (4–8× shifted-window ensembling) with **residual subtraction** so stems sum to the exact original with zero-phase alignment. Users can isolate transient-heavy drums, destroy them with `Residual Explosion` or `Temporal Shatter`, and recombine them cleanly.
- **Semantic / Neural Feature Follower (Modulation & Modulation Studio):**
    - **Pins:** `In` (Audio Tap) → `Vocal`, `Percussive`, `Harmonic`, `Noisy`, `Sub` / pitch contour, voicing probability, and timbral embedding curves (Control).
    - **RAW Edge:** Runs whole-file sliding-window analysis with zero-phase smoothing, letting parameters respond to high-level musical concepts.
- **Neural Beat / Downbeat & Structure Tracker (Modulation & Modulation Studio):**
    - **Pins:** `In` (Audio Tap) → `Beat Bangs`, `Downbeat Bangs`, `Section Change` (Control).
    - **RAW Edge:** Whole-file look-ahead rhythm and phrase tracking (`Build-up`, `Drop`, `Breakdown`) outputting sample-accurate `Clock`-compatible triggers for unquantized live recordings or shifting time signatures.
- **Semantic & Stem-Filtered Audio Taps (Modulation Studio):**
    - Allows the left-edge Audio Tap block to pre-filter tapped signals into stems (`Full Mix`, `Drums/Transients`, `Vocals`, `Bass`) before feeding `Pitch Follower` or `Envelope Follower` without cluttering the main canvas.

2. Latent-Space Resynthesis, Cross-Synthesis & Batch Corpus Tools

- **Latent Audio Interpolator / Codec Mangler (Spectral / Wavetable):**
    - **Pins:** `A` (Audio), `B` (Audio), `Morph` (Control, `0..1`), `Out` (Audio).
    - **RAW Edge:** Encodes `A` and `B` into a neural audio codec or RAVE latent space via MLX Swift / Metal 4, letting BAKE's LFOs and Envelopes modulate latent dimensions, quantization noise, or per-frame `A`→`B` interpolation before decoding.
- **Neural Timbre / Style Transfer (Spectral / Effects):**
    - **Pins:** `In` (Audio), `Target Timbre` (Audio), `Out` (Audio).
    - **RAW Edge:** Extracts pitch, loudness, and transient envelope from `In` and resynthesizes through the timbral embedding of `Target Timbre` using DDSP or neural codec transfer.
- **Ensemble Latent Averager (Batch Gather):**
    - **Pins:** `In` (Batch Audio) → `Out` (Audio).
    - **RAW Edge:** Computes the mean or median latent trajectory across an entire `Batch Audio` folder (e.g., 100 kicks) and decodes a brand-new composite sound.
- **Neural Corpus Cluster / Auto-Tagger (Batch Router):**
    - **Pins:** `In` (Batch Audio) → `Cluster 1` … `Cluster N` (Batch Audio) / semantic routes (`Kick`, `Snare`, `Hat`, `Perc`, `Bass`, `Other`).
    - **RAW Edge:** The AI sibling to `Spectral Sorter`; uses whole-clip or attack-window (`First 250ms`) neural embeddings to route perceptually similar sounds into separate `Batch Bake` folders without manual frequency thresholds.

3. Bake-Time Micro-Training (The Ultimate RAW Flex)

- **Neural Texture Cloner / Neural Waveshaper Capture (Spectral / Effects):**
    - **Pins:** `In` (Audio or Batch Audio), optional `Target` (Audio) → `Out` (Audio).
    - **RAW Edge:** Uses MLX Swift's native gradient/training support to train a tiny, seeded network _from scratch during the bake_ on the input file (or entire batch folder) for $N$ steps (`Epochs` / `Overfit` parameter), then generates variations, infinite extensions, or applies the learned transfer function to a second input. Requires **zero bundled pre-trained weights** (100% MIT-clean) and turns offline render time into a creative parameter.

4. Deterministic Generative Resampling & BYOM

- **Spectral Inpainter / Extender & Neural Super-Res (Time / Effects):**
    - **Pins:** `In` (Audio), `Mask` (Control), `Out` (Audio).
    - **RAW Edge:** Reconstructs missing high frequencies or regenerates masked regions (when `Mask > 0.5`) using whole-file context before and after the gap. Exposes `Steps` (10–200), `Guidance`, and `Seed` as first-class parameters so `Clock`, `Random`, or `Transient Detector` triggers can punch holes and hallucinate new fills or transients.
- **Neural Audio Loader (Custom / ML — BYOM):**
    - Generic offline host for user-supplied local `.safetensors`, `.mlpackage`, or ONNX models.

--------------------------------------------------------------------------------

Part III: Engine Integration, Testing Contract & Phased Roadmap

Data Model & Engine Compatibility (`BakeCore`)

- **Schema & Migrations (`ProjectFile.currentSchemaVersion`):** v1.0.0 ships at **schema 11**; V2 is at **schema 12**. V2 bumps the schema via `ProjectMigration` with frozen defaults so saved v1 `.bake` files never change sound:
    - **Node.pinnedParameters: [ParameterID]:** Populated from legacy `role: .macro` controls when migrating v1 `.bake` files; newly created v2 nodes start clean.
    - **ML Provenance Fields:** ML nodes serialize `modelID` and `weightHash` in `project.json` and embedded WAV workflow chunks.
- **Custom Modulators as CustomNodeDefinition:** Saved and active modulators reuse `CustomNodeDefinition` (flagged `kind: .modulation` with `.control` ports). `Macro` nodes inside the pop-out automatically surface as top-level dials in the Right Inspector.
- **Zero-Rewrite Compilation (`CustomNodeFlattener`):** Before `GraphCompiler` schedules a render, `CustomNodeFlattener` expands every active modulator instance into standard `BakeDSP` / `BakeML` control nodes and virtual `Edge` links targeting parameters with `trim`. Chunk-invariance, bit-exact determinism, and embedded WAV patch restoration continue to work identically.
- **Package Boundaries & Render Integration:**
    - **BakeML** (peer to `BakeDSP` and `BakeGPU` in `BakeCore/Package.swift`): Hosts Metal 4 `MTLTensor` / Core ML and `mlx-swift` kernels. Imported **only** by `BakeRender`.
    - **BakeSession:** Hosts `ModelRegistry` (on-demand download, SHA-256 verification, local cache in `~/Library/Application Support/BAKE/Models/<model-id>/<sha256>/`).
    - **RenderEngine:** Accounts for `weightBytes + peakActivationBytes(forFrameCount:)` against the 75% RAM ceiling, reports progress in 1% increments during multi-pass inference/training, and honors cancellation (`⌘.`).

Verification & ML Testing Contract

All changes follow BAKE's contributor workflow (`infra:` commits reviewed first, one node per branch, DCO sign-off, and full build/test summaries on macOS 26+ / Xcode 27 with the Metal Toolchain):

- `swift test --package-path BakeCore`
- `xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' -derivedDataPath /tmp/bake-dd build`

All **7 required node tests** (known answer, 777-frame chunk invariance, determinism/seed sensitivity, finite extremes, modulation response, every setting matters, end-to-end `RenderEngine.render`) remain mandatory for ML nodes using a two-tier pattern:

1. **Fast Offline Unit Tests (`swift test`):** Run against a tiny deterministic synthetic fixture model (~50 KB) committed to `Tests/Fixtures/` so CI runs in seconds with zero network calls.
2. **Golden / Integration Tests:** Tagged for local/release verification on real downloaded weights to lock output fingerprints per `weightHash`.

--------------------------------------------------------------------------------

Phased Implementation Roadmap

Phase 1 — Data Model & Migration (`BakeGraph`)

Bump `ProjectFile` schema past v10, add `pinnedParameters` to `Node`, extend `CustomNodeDefinition` / `ProjectFile` for `.modulation` definitions and virtual control edges, and verify `CustomNodeFlattener` + `ModulationGoldenTests`.

Phase 2 — Visual-First `NodeCardView` & Right `InspectorView` (`BakeCanvas`)

Strip `P1`/`P2` flips and unpinned sliders from `NodeCardView`; build the persistent Right Inspector with inline modulation assignment, live teal excursion lanes, trim adjustment, and pin toggles.

Phase 3 — Left `NODES` Tree & Bottom-Right Active Mods Dock

Add the collapsible category sidebar and the floating Active Mods Dock with drag-to-assign, target lists, and hover-highlighting.

Phase 4 — `ModulationStudioWindow` & Library

Build the pop-out modulation graph window, single-card multi-output and audio-tap boundary blocks, and `.bakemod` library persistence.

Phase 5 — `BakeML` Infrastructure RFC & Testing Harness (`BakeCore` / `BakeSession`)

Add the `BakeML` target (peer to `BakeDSP`/`BakeGPU`), `BakeSession`'s on-demand `ModelRegistry` (download, SHA-256 verification, local cache), `modelID`/`weightHash` serialization, `RenderEngine` 75% RAM budget hooks (`weightBytes + peakActivationBytes`), and the ~50 KB synthetic test model in `Tests/Fixtures/`.

Phase 6 — Flagship Static Inference Nodes

Ship end-to-end static inference nodes (**Neural Stem Splitter** with residual subtraction & 4–8× ensembling, **Semantic / Neural Feature Follower**, and **Neural Corpus Cluster / Auto-Tagger**) to battle-test 1% progress reporting, `⌘.` cancellation, unified-memory handoffs, and the two-tier ML test suite.

Phase 7 — Dynamic, Generative, Micro-Training & BYOM Nodes (`MLX Swift`)

Roll out MLX-backed dynamic and generative processors (**Latent Audio Interpolator / Codec Mangler**, **Ensemble Latent Averager**, **Neural Timbre Transfer**, **Spectral Inpainter / Extender & Neural Super-Res**), **Bake-Time Micro-Training** nodes (**Neural Texture Cloner**, **Neural Waveshaper Capture**), and **BYOM** loaders (_Neural Audio Loader_).