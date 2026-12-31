
# BAKE 1.0.0 → 2.0.0 Implementation Roadmap

## Architectural Ground Rules (Preserved from v1.0.0)

Every v2.0 milestone adheres to BAKE’s core invariants:

- **100% Offline & Local:** Zero network calls inside `BakeCore`; all CoreML (`.mlmodelc`), `SoundAnalysis`, and `mlx-swift` inference runs locally on Apple Silicon (ANE / Metal / CPU).
- **Bit-Exact Determinism & Chunk Invariance (`chunkFrames = 777`):** Randomness uses counter-based `hash(seed, index)`; whole-file analyzers run once over the upstream `BufferPool` buffer and slice `[frameOffset ..< frameOffset + count]`.
- **Saved Sound Never Changes (`ProjectMigration`):** Schema bumps (v1.0.0 is schema 11; V2 is 12) use frozen defaults and `ModulationGoldenTests` fingerprints so v1.0 `.bake` files and embedded WAV patches open and render bit-identically.

---

## Phase 1: Graph, Buffer & Schema Foundation (`BakeGraph` & `BakeRender`)

_Goal: Lay down the data model and buffer primitives needed before touching UI or adding v2.0 nodes._

1. **Schema 12 Migration & Visual-First Node Metadata (`BakeGraph`):**

- Add `pinnedParameters: [ParameterID]` to `Node`. On v1.0 migration, auto-populate `pinnedParameters` from legacy `role: .macro` controls so old patches retain their layout while new v2.0 nodes start clean.
- Extend `CustomNodeDefinition` with `kind: CustomNodeKind` (`.audio` vs. `.modulation`) and add `project.modulators: [ModulatorInstance]` + virtual control `Edge` support (`isVirtual: Bool`).
- Update `CustomNodeFlattener` so active `ModulatorInstance` rigs flatten into standard `BakeDSP` / `BakeML` control nodes wired into `mod.<param>` targets—requiring **zero changes** to `Scheduler` or `ParameterSignal`.

2. **Buffer-Pool Enhancements (`BakeRender` / `BakeDSP`):**

- **Zero-Copy Strided / Reversed Buffer Views (`BufferView.h`):** Lightweight view metadata `(bufferID, startFrame, frameCount, stride, reverseFlag)` so slicing/reversing nodes (`Audio Scrubber`, `Buffer Sorter`, `Breakbeat Chopper`) avoid redundant `MTLBuffer` copies.
- **Shared Metal STFT Pipeline (`BakeGPU`):** Centralize forward/inverse STFT buffers on Metal so spectral GPU nodes (`Spectral Tear`, `Pitch-Locked Harmonic Scrambler`, `2D Spectral Image Masker`, `Modal Material Transfer`, `Spectral Freeze Scrubber`) share one phase-coherent GPU STFT pass.

---

## Phase 2: Visual-First Canvas, Right Inspector & Modulation Studio (`BakeCanvas`)

_Goal: Eliminate v1.0 card clutter and wire spaghetti while making modulation deeper and faster to patch._

**Progress (2026-12-30, `main` @ `f7c8118`).** Built in slices, each with a spec in [`specs/`](./specs/) and a plan in [`plans/`](./plans/):

| Slice | What | Status |
|---|---|---|
| Phase 1 | Schema 12 `pinnedParameters`, modulators as `.modulation` custom nodes ([D-083](./DECISIONS.md)) | Merged |
| 2a | Right Inspector with Pin-to-Card | Merged |
| 2b | Static cards: no P1/P2 flips; Page 2 lives in the Inspector | Merged |
| 2c | Modulation from the Inspector (`+ Mod`, Trim, lanes) | Merged |
| 2d | Active Mods Dock: diamonds, drag to assign, hover highlights targets | Merged |
| 2e-1 | Modulation Studio: edit a rig in place, several outputs | Merged |
| 2e-2 | Modulator Taps: Tap Audio From, loops refused at edit time; New Modulator lists all 13 modulation kinds | Merged |
| 2e-3 | `.bakemod` library and "From Library…" | Next |

1. **Minimal Visual-First `NodeCardView`:**

- Remove `P1/P2` card flips (`DualSurface`), spawned `mod.<param>` pins, and tiny trim knobs from the main canvas card face.
- Display only the node header, orange audio pins, live math curve / **Last Bake** spectrogram (with faint input-waveform ghost overlay), and user-pinned controls.
- Add **Option-click / `P` shortcut** on any node or wire for instant click-anywhere auditioning.

2. **Persistent Slide-Out Right `InspectorView`:**

- Three clean tabs: **Parameters**, **Settings** (FFT size, oversampling, slope, seed, Clean Up), and **Modulation**.
- Inline parameter rows: pink value slider + live teal modulation lane, teal `+ Mod` target picker + inline `Trim (-1…+1)`, and a **Pin-to-Card** toggle circle.
- Left collapsible `NODES` category tree alongside the `⌘K` palette.

3. **Active Mods Dock & Pop-Out `ModulationStudioWindow`:**

- **Bottom-Right Active Mods Dock:** Diamond/pill slots for every active modulator in the patch; single-clicking opens its `Macro` dials and Target Trim list in the Right Inspector; dragging onto a DSP card assigns it immediately.
- **Pop-Out Modulation Studio:** Dedicated zoomable `WorkspaceView` for wiring small or massive control rigs (`Clock`, `LFO`, `Envelope`, `Math`, `Logic`, `Quantizer`, `Macro`, and AI followers) with a right-edge **Multi-Output Block** (`Out 1…N`), a left-edge **Audio Sidechain Tap Block** (selecting main-canvas audio via dropdown with zero main-canvas wires), and reusable `.bakemod` library persistence.

---

## Phase 3: New v2.0 Modulation & Buffer-Indexing Nodes (`BakeDSP`)

_Goal: Ship offline-only control generators and whole-buffer time-map nodes built for the new Modulation Studio._

|Node|Group|Key Offline Capability|
|---|---|---|
|**MSEG / Curve Shaper**|`Modulation`|Multi-breakpoint curve editor with per-segment tension curves (`Linear`, `Exp`, `S-Curve`, `Stairs`), `Trigger / Loop / Sync-to-Length`, and modulatable X/Y curve warp.|
|**Anticipating Pre-Swell**|`Modulation`|Whole-file lookahead follower that generates backward-looking `0 → 1` ramps _before_ every transient (`10–2000 ms` lookahead) for automatic reverse-suck build-ups.|
|**Physics & Chaos Suite**|`Modulation`|**Bouncing Ball** (gravity/elasticity accelerating ratchets) and **Chaotic Attractor** (`Lorenz`/`Rössler` deterministic 3D `X/Y/Z` control streams).|
|**Euclidean & Markov Sequencers**|`Modulation`|**Euclidean Rhythm/CV** (`Steps`, `Pulses`, `Rotation`, `Swing`) + **Markov Gate** (seeded weighted transition matrix routing bangs across `2–8` outputs).|
|**Control Wavefolder & Multi-Tap Delay**|`Modulation`|Audio-style wavefolding (`1–8` stages) and multi-tap feedback delay operating on control signals inside the Modulation Studio.|
|**Audio Scrubber / Pointer**|`Time`|Sample-accurate `0…1` normalized buffer indexing driven by any control or audio signal (`TimeMap.h` Hermite/sinc) for vinyl scratching and audio-rate waveshaping.|
|**Buffer Sorter**|`Time` / `Batch`|Slices whole buffer at transients/zero-crossings, sorts slices by **Pitch, Spectral Centroid, RMS, or Duration**, and reassembles with micro-crossfades.|

---

## Phase 4: Bass-Music & Hybrid-Trap DSP/Metal Suite (`BakeDSP` & `BakeGPU`)

_Goal: Deliver all 16 flagship sound-design nodes for dubstep, DnB, IDM, and hybrid trap resampling._

### Wave 4A — Low-End & Neuro-Bass Destruction

1. **Phase-Locked Sub Replacer (`Effects › Distortion` — CPU):** Extracts zero-phase fundamental pitch & amplitude contours via `Pitch Follower`, strips sub frequencies (`80–150 Hz`), and synthesizes a sample-accurate, zero-phase-drift sub (`Sine`/`Triangle`/`Saturated`) with `2nd`/`3rd` harmonic punch locked to 808 glides.
2. **All-Pass Disperser Bank (`Effects › Modulation FX` — GPU):** Metal-accelerated `4` to `512`-stage cascaded all-pass filter with modulatable `Frequency`, `Q/Spread`, and `Octave Tilt` for laser/liquid transient smearing.
3. **Cross-FM / Ring-Warp Matrix (`Effects › Distortion` — CPU):** Two-input (`Carrier`, `Modulator`) audio-rate phase/amplitude modulation running up to `256×` oversampling with post-tilt EQ.

### Wave 4B — Next-Gen Growl Engines

1. **Articulatory Vocal Tract Synth (`Effects` / `Spectral` — CPU):** 64-segment bidirectional Kelly-Lochbaum acoustic waveguide (`16×` oversampled) with modulatable `Tongue Position`, `Jaw Openness`, `Lip Rounding`, `Nasal Coupling`, `Glottal Tension`, and nonlinear wall saturation for wet, organic talking growls.
2. **Pitch-Locked Harmonic Scrambler / Formant Splicer (`Spectral` — GPU):** Tracks exact fundamental f₀(n) per sample, decomposes into integer partials (\(1f_0 \dots 256f_0\)), and warps harmonic spacing, folds upper harmonics down into mid-range growl formants, or FM-modulates partials without smearing the fundamental.
3. **Nonlinear Feedback Comb Matrix (`Effects` — GPU):** 16-tap parallel/series fractional-delay comb network with cross-modulating delay times, asymmetric wavefolder saturation, and sample-by-sample Newton-Raphson zero-delay feedback stability.
4. **Spectral Tear / Formant Ripper (`Spectral` — GPU):** High-resolution STFT (`4096–16384` bins) applying non-linear frequency-axis rubber-band warping around formant peaks plus **Spectral Void Gating** (zeroing mid-energy bins while boosting spectral dust and loud peaks).

### Wave 4C — Extreme Non-Causal & Z-Plane Filters

1. **Zero-Phase Forward-Backward Filter (`Effects › Filters` — CPU):** `filtfilt` bi-directional resonant ladder/SVF filter (`192 dB/oct` notches with zero sub-bass phase smear) plus an acausal pre-ringing resonant sweep mode.
2. **Z-Plane / Morphing Pole-Zero Constellation (`Effects › Filters` — CPU):** Models E-mu Morpheus Z-plane filters by placing up to 32 complex poles and zeros on the Z-plane and interpolating polar coordinates \((r, \theta)\) along 3D morph paths (`Vowel Morph`, `Liquid Metal`, `Hollow Void`) with oversampled stage saturation.
3. **2D Spectral Image Filter / Masker (`Spectral` — GPU):** Treats the whole STFT magnitude matrix `(time × frequency)` as a 2D image and applies directional Gabor sweeps, edge-detection, swirl warps, and morphological erosion/dilation on Metal.

### Wave 4D — Hybrid Trap "Corpus-On-Steroids" Physical Modeling

1. **2D Plate / Membrane / Tube Physical Exciter (`Effects` — GPU):** 2D finite-difference wave-equation solver (steel plate, stretched drum membrane, hollow PVC tube, bowed glass) excited by incoming foley transients at modulatable `Strike (X, Y)` and `Pickup (X, Y)` coordinates with pitch tracking.
2. **Transient-to-Resonance Impactor (`Effects` / `Time` — CPU):** Strips sustained body from any foley/vocal recording, keeps only micro-impulses at detected attacks, and fires them into a tuned, pitch-gliding bank of nonlinear resonators and sub-808 oscillators.
3. **Modal Material Transfer (`Spectral` — GPU):** Two-input (`Excitation`, `Material`) processor that extracts resonant decay modes (frequencies, Q factors, decay times) from a foley hit (`Material`) and imposes that exact physical decay structure onto another sound (`Excitation`).

### Wave 4E — Drum/Breakbeat Surgeons, Batch Forge & IDM Glitch

1. **Transient / Body / Air Splitter (`Routing` — CPU):** Look-ahead transient + STFT median-filter HPSS splitter dividing drums/breaks into three phase-coherent outputs: `Transient (Click)`, `Body (Tonal Punch)`, and `Tail / Noise (Sizzle & Room)`.
2. **Breakbeat Chopper & Re-Groover (`Time` — CPU):** Slices breaks at transients and applies deterministic per-slice reverse, pitch-envelope, micro-ratchets (`1/64–1/256`), and swing.
3. **Snare / Kick Forge (`Batch` — CPU):** Three-folder batch synthesizer (`Clicks`, `Bodies`, `Tails`) that pitch-aligns the body to a target note (e.g., G0 / 49 Hz), zero-crossing phase-aligns click and body, applies a shared envelope + `Adaptive Clipping`, and bakes hundreds of mix-ready hits.
4. **Spectral Freeze & Smear Scrubber (`Spectral` — CPU/GPU):** Computes whole-file STFT upfront and scrubs frames via a modulatable `Position (0…1)` with `Bin Time-Smear`, `Scale Pitch Quantize`, and `Phase Randomize`.
5. **Pitch-Envelope / Tape-Stop Sculptor (`Time` — CPU):** Multi-stage `-48…+48 st` pitch-dive and tape-stop rebound envelope (`TimeMap.h` sinc/Hermite) triggered by `Clock` bangs or `Transient Detector`.
6. **Databend / Buffer Corruptor (`Effects › Distortion` — CPU):** Deterministic byte-swap, bit-shift, sample-block shuffle, and zero-run dropout processor with DC blocker and brickwall ceiling.

---

## Phase 5: Native Apple Silicon AI & ML (`BakeML` Target)

_Goal: Add a new `BakeML` target to `BakeCore/Package.swift` for 100% offline CoreML, Create ML, and `mlx-swift` nodes._

### Wave 5A — `BakeML` Infrastructure & Create ML Nodes (CoreML / `SoundAnalysis`)

1. **`BakeML` Target & `MLModelRegistry`:** Bundle pre-compiled `.mlmodelc` classifiers via `Bundle.module` with synchronous `SNAudioStreamAnalyzer` wrappers and deterministic `.cpuOnly` / `.cpuAndNeuralEngine` execution policies.
2. **Semantic Feature Follower (`Modulation` & Modulation Studio):** Runs pre-trained `SoundPrint` / audio-tagging embeddings across sliding windows to output zero-phase control curves (`Vocal`, `Percussive`, `Harmonic`, `Noisy`, `Sub`, `Aggression`), plus **Semantic Stem-Filtered Audio Taps** inside the Modulation Studio.
3. **Neural Corpus Cluster / AI Sample Sorter (`Batch`):** Upgrades `Spectral Sorter` using Create ML embeddings (with `First 250ms` attack focus) to route batch folders into semantic categories (`Kick`, `Snare`, `Hat`, `Perc`, `Bass`, `Other`) or auto-clustered folders—plus optional **in-app `CreateML` training** from user folders.
4. **AI Groove & Call-Response Phrase Assembler (`Batch`):** Classifies every clip in a batch folder by bass-music sonic role (`Sub/Root Hit`, `Mid Growl`, `High Screech/Laser`, `Transient Fill`, `Vocal Chop`) and sequences them onto an `N`-bar call-and-response grid with automatic pitch-glides, micro-fades, reverse-suck lead-ins, and tail ducking.

### Wave 5B — Neural Audio-to-Audio DSP (`mlx-swift` / ANE)

1. **Neural Stem / Residual Splitter (`Routing`):** Offline open-weight source separation (`Vocals`, `Drums`, `Bass`, `Other`) so users can mangle isolated stems with `Residual Explosion` or `Temporal Shatter` and recombine them.
2. **Neural Timbre / Style Transfer (`Spectral`):** DDSP / neural codec resynthesis transferring the pitch, loudness, and transient contour of `In` onto the timbral embedding of `Target Timbre`.
3. **Latent Audio Interpolator (`Spectral` / `Wavetable`):** Encodes `A` and `B` into a continuous neural latent space (RAVE / Music2Latent architecture) and morphs per-frame driven by a `Morph` control signal.
4. **Neural Acoustic Inpainter (`Time` / `Effects`):** Regenerates masked audio segments (`Mask > 0.5`) using whole-file context and seeded Gaussian tensors (`hash(seed, index)`).

---

## Summary Milestone Order

|Milestone|Focus|Key Deliverable|
|---|---|---|
|**v2.0-M1**|**Core Schema & Buffers**|Schema 12 (`pinnedParameters`, `.modulation` definitions), zero-copy `BufferView`, shared GPU STFT|
|**v2.0-M2**|**UI/UX Overhaul**|Minimal visual cards, Slide-Out Right Inspector, Active Mods Dock, Pop-Out Modulation Studio|
|**v2.0-M3**|**Modulation & Time-Map**|`MSEG`, `Anticipating Pre-Swell`, `Physics/Chaos`, `Euclidean/Markov`, `Audio Scrubber`, `Buffer Sorter`|
|**v2.0-M4**|**Bass Music & Trap Suite**|All 19 nodes across Low-End, Vocal Tract/Comb Growls, Z-Plane/Zero-Phase Filters, 2D Plate Exciter, Drum/Breakbeat Surgeons & Glitch|
|**v2.0-M5**|**Create ML & Batch AI**|`BakeML` target, `Semantic Feature Follower`, `AI Sample Sorter`, `AI Call-Response Phrase Assembler`|
|**v2.0-M6**|**MLX Neural Audio**|`Neural Stem Splitter`, `Neural Timbre Transfer`, `Latent Audio Interpolator`, `Acoustic Inpainter`|
