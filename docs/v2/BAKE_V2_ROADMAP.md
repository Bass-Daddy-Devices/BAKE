
# BAKE 1.0.0 → 2.0.0 Implementation Roadmap

Architectural Ground Rules (Preserved from v1.0.0)

Every v2.0 milestone adheres to BAKE’s core invariants:

- **100% Offline & Local:** Zero network calls inside `BakeCore<!--TgQPHd||||[]-->`; all CoreML (`.mlmodelc<!--TgQPHd||||[]-->`), `SoundAnalysis<!--TgQPHd||||[]-->`, and `mlx-swift<!--TgQPHd||||[]-->` inference runs locally on Apple Silicon (ANE / Metal / CPU).
    
- **Bit-Exact Determinism & Chunk Invariance (`chunkFrames = 777<!--TgQPHd||||[]-->`):** Randomness uses counter-based `hash(seed, index)<!--TgQPHd||||[]-->`; whole-file analyzers run once over the upstream `BufferPool<!--TgQPHd||||[]-->` buffer and slice `[frameOffset ..< frameOffset + count]<!--TgQPHd||||[]-->`.
    
- **Saved Sound Never Changes (`ProjectMigration<!--TgQPHd||||[]-->`):** Schema bumps (Schema 10 → 11+) use frozen defaults and `ModulationGoldenTests<!--TgQPHd||||[]-->` fingerprints so v1.0 `.bake<!--TgQPHd||||[]-->` files and embedded WAV patches open and render bit-identically.
    

---

Phase 1: Graph, Buffer & Schema Foundation (`BakeGraph<!--TgQPHd||||[]-->` & `BakeRender<!--TgQPHd||||[]-->`)

_Goal: Lay down the data model and buffer primitives needed before touching UI or adding v2.0 nodes._

NaN. **Schema 12 Migration & Visual-First Node Metadata (`BakeGraph<!--TgQPHd||||[]-->`):**
    

- Add `pinnedParameters: [ParameterID]<!--TgQPHd||||[]-->` to `Node<!--TgQPHd||||[]-->`. On v1.0 migration, auto-populate `pinnedParameters<!--TgQPHd||||[]-->` from legacy `role: .macro<!--TgQPHd||||[]-->` controls so old patches retain their layout while new v2.0 nodes start clean.
    
- Extend `CustomNodeDefinition<!--TgQPHd||||[]-->` with `kind: CustomNodeKind<!--TgQPHd||||[]-->` (`.audio<!--TgQPHd||||[]-->` vs. `.modulation<!--TgQPHd||||[]-->`) and add `project.modulators: [ModulatorInstance]<!--TgQPHd||||[]-->` + virtual control `Edge<!--TgQPHd||||[]-->` support (`isVirtual: Bool<!--TgQPHd||||[]-->`).
    
- Update `CustomNodeFlattener<!--TgQPHd||||[]-->` so active `ModulatorInstance<!--TgQPHd||||[]-->` rigs flatten into standard `BakeDSP<!--TgQPHd||||[]-->` / `BakeML<!--TgQPHd||||[]-->` control nodes wired into `mod.<param><!--TgQPHd||||[]-->` targets—requiring **zero changes** to `Scheduler<!--TgQPHd||||[]-->` or `ParameterSignal<!--TgQPHd||||[]-->`.
    

2. **Buffer-Pool Enhancements (`BakeRender<!--TgQPHd||||[]-->` / `BakeDSP<!--TgQPHd||||[]-->`):**
    

- **Zero-Copy Strided / Reversed Buffer Views (`BufferView.h<!--TgQPHd||||[]-->`):** Lightweight view metadata `(bufferID, startFrame, frameCount, stride, reverseFlag)<!--TgQPHd||||[]-->` so slicing/reversing nodes (`Audio Scrubber<!--TgQPHd||||[]-->`, `Buffer Sorter<!--TgQPHd||||[]-->`, `Breakbeat Chopper<!--TgQPHd||||[]-->`) avoid redundant `MTLBuffer<!--TgQPHd||||[]-->` copies.
    
- **Shared Metal STFT Pipeline (`BakeGPU<!--TgQPHd||||[]-->`):** Centralize forward/inverse STFT buffers on Metal so spectral GPU nodes (`Spectral Tear<!--TgQPHd||||[]-->`, `Pitch-Locked Harmonic Scrambler<!--TgQPHd||||[]-->`, `2D Spectral Image Masker<!--TgQPHd||||[]-->`, `Modal Material Transfer<!--TgQPHd||||[]-->`, `Spectral Freeze Scrubber<!--TgQPHd||||[]-->`) share one phase-coherent GPU STFT pass.
    

---

Phase 2: Visual-First Canvas, Right Inspector & Modulation Studio (`BakeCanvas<!--TgQPHd||||[]-->`)

_Goal: Eliminate v1.0 card clutter and wire spaghetti while making modulation deeper and faster to patch._

NaN. **Minimal Visual-First `NodeCardView<!--TgQPHd||||[]-->`:**
    

- Remove `P1/P2<!--TgQPHd||||[]-->` card flips (`DualSurface<!--TgQPHd||||[]-->`), spawned `mod.<param><!--TgQPHd||||[]-->` pins, and tiny trim knobs from the main canvas card face.
    
- Display only the node header, orange audio pins, live math curve / **Last Bake** spectrogram (with faint input-waveform ghost overlay), and user-pinned controls.
    
- Add **Option-click / `P<!--TgQPHd||||[]-->` shortcut** on any node or wire for instant click-anywhere auditioning.
    

2. **Persistent Slide-Out Right `InspectorView<!--TgQPHd||||[]-->`:**
    

- Three clean tabs: **Parameters**, **Settings** (FFT size, oversampling, slope, seed, Clean Up), and **Modulation**.
    
- Inline parameter rows: pink value slider + live teal modulation lane, teal `+ Mod<!--TgQPHd||||[]-->` target picker + inline `Trim (-1…+1)<!--TgQPHd||||[]-->`, and a **Pin-to-Card** toggle circle.
    
- Left collapsible `NODES<!--TgQPHd||||[]-->` category tree alongside the `⌘K<!--TgQPHd||||[]-->` palette.
    

3. **Active Mods Dock & Pop-Out `ModulationStudioWindow<!--TgQPHd||||[]-->`:**
    

- **Bottom-Right Active Mods Dock:** Diamond/pill slots for every active modulator in the patch; single-clicking opens its `Macro<!--TgQPHd||||[]-->` dials and Target Trim list in the Right Inspector; dragging onto a DSP card assigns it immediately.
    
- **Pop-Out Modulation Studio:** Dedicated zoomable `WorkspaceView<!--TgQPHd||||[]-->` for wiring small or massive control rigs (`Clock<!--TgQPHd||||[]-->`, `LFO<!--TgQPHd||||[]-->`, `Envelope<!--TgQPHd||||[]-->`, `Math<!--TgQPHd||||[]-->`, `Logic<!--TgQPHd||||[]-->`, `Quantizer<!--TgQPHd||||[]-->`, `Macro<!--TgQPHd||||[]-->`, and AI followers) with a right-edge **Multi-Output Block** (`Out 1…N<!--TgQPHd||||[]-->`), a left-edge **Audio Sidechain Tap Block** (selecting main-canvas audio via dropdown with zero main-canvas wires), and reusable `.bakemod<!--TgQPHd||||[]-->` library persistence.
    

---

Phase 3: New v2.0 Modulation & Buffer-Indexing Nodes (`BakeDSP<!--TgQPHd||||[]-->`)

_Goal: Ship offline-only control generators and whole-buffer time-map nodes built for the new Modulation Studio._

|Node|Group|Key Offline Capability|
|---|---|---|
|**MSEG / Curve Shaper**|`Modulation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|Multi-breakpoint curve editor with per-segment tension curves (`Linear<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Exp<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `S-Curve<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Stairs<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`), `Trigger / Loop / Sync-to-Length<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, and modulatable X/Y curve warp.|
|**Anticipating Pre-Swell**|`Modulation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|Whole-file lookahead follower that generates backward-looking `0 → 1<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` ramps _before_ every transient (`10–2000 ms<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` lookahead) for automatic reverse-suck build-ups.|
|**Physics & Chaos Suite**|`Modulation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|**Bouncing Ball** (gravity/elasticity accelerating ratchets) and **Chaotic Attractor** (`Lorenz<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`/`Rössler<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` deterministic 3D `X/Y/Z<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` control streams).|
|**Euclidean & Markov Sequencers**|`Modulation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|**Euclidean Rhythm/CV** (`Steps<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Pulses<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Rotation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Swing<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`) + **Markov Gate** (seeded weighted transition matrix routing bangs across `2–8<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` outputs).|
|**Control Wavefolder & Multi-Tap Delay**|`Modulation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|Audio-style wavefolding (`1–8<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` stages) and multi-tap feedback delay operating on control signals inside the Modulation Studio.|
|**Audio Scrubber / Pointer**|`Time<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|Sample-accurate `0…1<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` normalized buffer indexing driven by any control or audio signal (`TimeMap.h<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` Hermite/sinc) for vinyl scratching and audio-rate waveshaping.|
|**Buffer Sorter**|`Time<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` / `Batch<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|Slices whole buffer at transients/zero-crossings, sorts slices by **Pitch, Spectral Centroid, RMS, or Duration**, and reassembles with micro-crossfades.|

---

Phase 4: Bass-Music & Hybrid-Trap DSP/Metal Suite (`BakeDSP<!--TgQPHd||||[]-->` & `BakeGPU<!--TgQPHd||||[]-->`)

_Goal: Deliver all 16 flagship sound-design nodes for dubstep, DnB, IDM, and hybrid trap resampling._

Wave 4A — Low-End & Neuro-Bass Destruction

NaN. **Phase-Locked Sub Replacer (`Effects › Distortion<!--TgQPHd||||[]-->` — CPU):** Extracts zero-phase fundamental pitch & amplitude contours via `Pitch Follower<!--TgQPHd||||[]-->`, strips sub frequencies (`80–150 Hz<!--TgQPHd||||[]-->`), and synthesizes a sample-accurate, zero-phase-drift sub (`Sine<!--TgQPHd||||[]-->`/`Triangle<!--TgQPHd||||[]-->`/`Saturated<!--TgQPHd||||[]-->`) with `2nd<!--TgQPHd||||[]-->`/`3rd<!--TgQPHd||||[]-->` harmonic punch locked to 808 glides.
    
NaN. **All-Pass Disperser Bank (`Effects › Modulation FX<!--TgQPHd||||[]-->` — GPU):** Metal-accelerated `4<!--TgQPHd||||[]-->` to `512<!--TgQPHd||||[]-->`-stage cascaded all-pass filter with modulatable `Frequency<!--TgQPHd||||[]-->`, `Q/Spread<!--TgQPHd||||[]-->`, and `Octave Tilt<!--TgQPHd||||[]-->` for laser/liquid transient smearing.
    
NaN. **Cross-FM / Ring-Warp Matrix (`Effects › Distortion<!--TgQPHd||||[]-->` — CPU):** Two-input (`Carrier<!--TgQPHd||||[]-->`, `Modulator<!--TgQPHd||||[]-->`) audio-rate phase/amplitude modulation running up to `256×<!--TgQPHd||||[]-->` oversampling with post-tilt EQ.
    

Wave 4B — Next-Gen Growl Engines

NaN. **Articulatory Vocal Tract Synth (`Effects<!--TgQPHd||||[]-->` / `Spectral<!--TgQPHd||||[]-->` — CPU):** 64-segment bidirectional Kelly-Lochbaum acoustic waveguide (`16×<!--TgQPHd||||[]-->` oversampled) with modulatable `Tongue Position<!--TgQPHd||||[]-->`, `Jaw Openness<!--TgQPHd||||[]-->`, `Lip Rounding<!--TgQPHd||||[]-->`, `Nasal Coupling<!--TgQPHd||||[]-->`, `Glottal Tension<!--TgQPHd||||[]-->`, and nonlinear wall saturation for wet, organic talking growls.
    
NaN. **Pitch-Locked Harmonic Scrambler / Formant Splicer (`Spectral<!--TgQPHd||||[]-->` — GPU):** Tracks exact fundamental f₀(n) per sample, decomposes into integer partials (\(1f_0 \dots 256f_0\)), and warps harmonic spacing, folds upper harmonics down into mid-range growl formants, or FM-modulates partials without smearing the fundamental.
    
NaN. **Nonlinear Feedback Comb Matrix (`Effects<!--TgQPHd||||[]-->` — GPU):** 16-tap parallel/series fractional-delay comb network with cross-modulating delay times, asymmetric wavefolder saturation, and sample-by-sample Newton-Raphson zero-delay feedback stability.
    
NaN. **Spectral Tear / Formant Ripper (`Spectral<!--TgQPHd||||[]-->` — GPU):** High-resolution STFT (`4096–16384<!--TgQPHd||||[]-->` bins) applying non-linear frequency-axis rubber-band warping around formant peaks plus **Spectral Void Gating** (zeroing mid-energy bins while boosting spectral dust and loud peaks).
    

Wave 4C — Extreme Non-Causal & Z-Plane Filters

NaN. **Zero-Phase Forward-Backward Filter (`Effects › Filters<!--TgQPHd||||[]-->` — CPU):** `filtfilt<!--TgQPHd||||[]-->` bi-directional resonant ladder/SVF filter (`192 dB/oct<!--TgQPHd||||[]-->` notches with zero sub-bass phase smear) plus an acausal pre-ringing resonant sweep mode.
    
NaN. **Z-Plane / Morphing Pole-Zero Constellation (`Effects › Filters<!--TgQPHd||||[]-->` — CPU):** Models E-mu Morpheus Z-plane filters by placing up to 32 complex poles and zeros on the Z-plane and interpolating polar coordinates \((r, \theta)\) along 3D morph paths (`Vowel Morph<!--TgQPHd||||[]-->`, `Liquid Metal<!--TgQPHd||||[]-->`, `Hollow Void<!--TgQPHd||||[]-->`) with oversampled stage saturation.
    
NaN. **2D Spectral Image Filter / Masker (`Spectral<!--TgQPHd||||[]-->` — GPU):** Treats the whole STFT magnitude matrix `(time × frequency)<!--TgQPHd||||[]-->` as a 2D image and applies directional Gabor sweeps, edge-detection, swirl warps, and morphological erosion/dilation on Metal.
    

Wave 4D — Hybrid Trap "Corpus-On-Steroids" Physical Modeling

NaN. **2D Plate / Membrane / Tube Physical Exciter (`Effects<!--TgQPHd||||[]-->` — GPU):** 2D finite-difference wave-equation solver (steel plate, stretched drum membrane, hollow PVC tube, bowed glass) excited by incoming foley transients at modulatable `Strike (X, Y)<!--TgQPHd||||[]-->` and `Pickup (X, Y)<!--TgQPHd||||[]-->` coordinates with pitch tracking.
    
NaN. **Transient-to-Resonance Impactor (`Effects<!--TgQPHd||||[]-->` / `Time<!--TgQPHd||||[]-->` — CPU):** Strips sustained body from any foley/vocal recording, keeps only micro-impulses at detected attacks, and fires them into a tuned, pitch-gliding bank of nonlinear resonators and sub-808 oscillators.
    
NaN. **Modal Material Transfer (`Spectral<!--TgQPHd||||[]-->` — GPU):** Two-input (`Excitation<!--TgQPHd||||[]-->`, `Material<!--TgQPHd||||[]-->`) processor that extracts resonant decay modes (frequencies, Q factors, decay times) from a foley hit (`Material<!--TgQPHd||||[]-->`) and imposes that exact physical decay structure onto another sound (`Excitation<!--TgQPHd||||[]-->`).
    

Wave 4E — Drum/Breakbeat Surgeons, Batch Forge & IDM Glitch

NaN. **Transient / Body / Air Splitter (`Routing<!--TgQPHd||||[]-->` — CPU):** Look-ahead transient + STFT median-filter HPSS splitter dividing drums/breaks into three phase-coherent outputs: `Transient (Click)<!--TgQPHd||||[]-->`, `Body (Tonal Punch)<!--TgQPHd||||[]-->`, and `Tail / Noise (Sizzle & Room)<!--TgQPHd||||[]-->`.
    
NaN. **Breakbeat Chopper & Re-Groover (`Time<!--TgQPHd||||[]-->` — CPU):** Slices breaks at transients and applies deterministic per-slice reverse, pitch-envelope, micro-ratchets (`1/64–1/256<!--TgQPHd||||[]-->`), and swing.
    
NaN. **Snare / Kick Forge (`Batch<!--TgQPHd||||[]-->` — CPU):** Three-folder batch synthesizer (`Clicks<!--TgQPHd||||[]-->`, `Bodies<!--TgQPHd||||[]-->`, `Tails<!--TgQPHd||||[]-->`) that pitch-aligns the body to a target note (e.g., G0 / 49 Hz), zero-crossing phase-aligns click and body, applies a shared envelope + `Adaptive Clipping<!--TgQPHd||||[]-->`, and bakes hundreds of mix-ready hits.
    
NaN. **Spectral Freeze & Smear Scrubber (`Spectral<!--TgQPHd||||[]-->` — CPU/GPU):** Computes whole-file STFT upfront and scrubs frames via a modulatable `Position (0…1)<!--TgQPHd||||[]-->` with `Bin Time-Smear<!--TgQPHd||||[]-->`, `Scale Pitch Quantize<!--TgQPHd||||[]-->`, and `Phase Randomize<!--TgQPHd||||[]-->`.
    
NaN. **Pitch-Envelope / Tape-Stop Sculptor (`Time<!--TgQPHd||||[]-->` — CPU):** Multi-stage `-48…+48 st<!--TgQPHd||||[]-->` pitch-dive and tape-stop rebound envelope (`TimeMap.h<!--TgQPHd||||[]-->` sinc/Hermite) triggered by `Clock<!--TgQPHd||||[]-->` bangs or `Transient Detector<!--TgQPHd||||[]-->`.
    
NaN. **Databend / Buffer Corruptor (`Effects › Distortion<!--TgQPHd||||[]-->` — CPU):** Deterministic byte-swap, bit-shift, sample-block shuffle, and zero-run dropout processor with DC blocker and brickwall ceiling.
    

---

Phase 5: Native Apple Silicon AI & ML (`BakeML<!--TgQPHd||||[]-->` Target)

_Goal: Add a new `BakeML<!--TgQPHd||||[]-->` target to `BakeCore/Package.swift<!--TgQPHd||||[]-->` for 100% offline CoreML, Create ML, and `mlx-swift<!--TgQPHd||||[]-->` nodes._

Wave 5A — `BakeML<!--TgQPHd||||[]-->` Infrastructure & Create ML Nodes (CoreML / `SoundAnalysis<!--TgQPHd||||[]-->`)

NaN. **`BakeML<!--TgQPHd||||[]-->` Target & `MLModelRegistry<!--TgQPHd||||[]-->`:** Bundle pre-compiled `.mlmodelc<!--TgQPHd||||[]-->` classifiers via `Bundle.module<!--TgQPHd||||[]-->` with synchronous `SNAudioStreamAnalyzer<!--TgQPHd||||[]-->` wrappers and deterministic `.cpuOnly<!--TgQPHd||||[]-->` / `.cpuAndNeuralEngine<!--TgQPHd||||[]-->` execution policies.
    
NaN. **Semantic Feature Follower (`Modulation<!--TgQPHd||||[]-->` & Modulation Studio):** Runs pre-trained `SoundPrint<!--TgQPHd||||[]-->` / audio-tagging embeddings across sliding windows to output zero-phase control curves (`Vocal<!--TgQPHd||||[]-->`, `Percussive<!--TgQPHd||||[]-->`, `Harmonic<!--TgQPHd||||[]-->`, `Noisy<!--TgQPHd||||[]-->`, `Sub<!--TgQPHd||||[]-->`, `Aggression<!--TgQPHd||||[]-->`), plus **Semantic Stem-Filtered Audio Taps** inside the Modulation Studio.
    
NaN. **Neural Corpus Cluster / AI Sample Sorter (`Batch<!--TgQPHd||||[]-->`):** Upgrades `Spectral Sorter<!--TgQPHd||||[]-->` using Create ML embeddings (with `First 250ms<!--TgQPHd||||[]-->` attack focus) to route batch folders into semantic categories (`Kick<!--TgQPHd||||[]-->`, `Snare<!--TgQPHd||||[]-->`, `Hat<!--TgQPHd||||[]-->`, `Perc<!--TgQPHd||||[]-->`, `Bass<!--TgQPHd||||[]-->`, `Other<!--TgQPHd||||[]-->`) or auto-clustered folders—plus optional **in-app `CreateML<!--TgQPHd||||[]-->` training** from user folders.
    
NaN. **AI Groove & Call-Response Phrase Assembler (`Batch<!--TgQPHd||||[]-->`):** Classifies every clip in a batch folder by bass-music sonic role (`Sub/Root Hit<!--TgQPHd||||[]-->`, `Mid Growl<!--TgQPHd||||[]-->`, `High Screech/Laser<!--TgQPHd||||[]-->`, `Transient Fill<!--TgQPHd||||[]-->`, `Vocal Chop<!--TgQPHd||||[]-->`) and sequences them onto an `N<!--TgQPHd||||[]-->`-bar call-and-response grid with automatic pitch-glides, micro-fades, reverse-suck lead-ins, and tail ducking.
    

Wave 5B — Neural Audio-to-Audio DSP (`mlx-swift<!--TgQPHd||||[]-->` / ANE)

NaN. **Neural Stem / Residual Splitter (`Routing<!--TgQPHd||||[]-->`):** Offline open-weight source separation (`Vocals<!--TgQPHd||||[]-->`, `Drums<!--TgQPHd||||[]-->`, `Bass<!--TgQPHd||||[]-->`, `Other<!--TgQPHd||||[]-->`) so users can mangle isolated stems with `Residual Explosion<!--TgQPHd||||[]-->` or `Temporal Shatter<!--TgQPHd||||[]-->` and recombine them.
    
NaN. **Neural Timbre / Style Transfer (`Spectral<!--TgQPHd||||[]-->`):** DDSP / neural codec resynthesis transferring the pitch, loudness, and transient contour of `In<!--TgQPHd||||[]-->` onto the timbral embedding of `Target Timbre<!--TgQPHd||||[]-->`.
    
NaN. **Latent Audio Interpolator (`Spectral<!--TgQPHd||||[]-->` / `Wavetable<!--TgQPHd||||[]-->`):** Encodes `A<!--TgQPHd||||[]-->` and `B<!--TgQPHd||||[]-->` into a continuous neural latent space (RAVE / Music2Latent architecture) and morphs per-frame driven by a `Morph<!--TgQPHd||||[]-->` control signal.
    
NaN. **Neural Acoustic Inpainter (`Time<!--TgQPHd||||[]-->` / `Effects<!--TgQPHd||||[]-->`):** Regenerates masked audio segments (`Mask > 0.5<!--TgQPHd||||[]-->`) using whole-file context and seeded Gaussian tensors (`hash(seed, index)<!--TgQPHd||||[]-->`).
    

---

Summary Milestone Order

|Milestone|Focus|Key Deliverable|
|---|---|---|
|**v2.0-M1**|**Core Schema & Buffers**|Schema 12 (`pinnedParameters<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `.modulation<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` definitions), zero-copy `BufferView<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, shared GPU STFT|
|**v2.0-M2**|**UI/UX Overhaul**|Minimal visual cards, Slide-Out Right Inspector, Active Mods Dock, Pop-Out Modulation Studio|
|**v2.0-M3**|**Modulation & Time-Map**|`MSEG<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Anticipating Pre-Swell<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Physics/Chaos<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Euclidean/Markov<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Audio Scrubber<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Buffer Sorter<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|
|**v2.0-M4**|**Bass Music & Trap Suite**|All 19 nodes across Low-End, Vocal Tract/Comb Growls, Z-Plane/Zero-Phase Filters, 2D Plate Exciter, Drum/Breakbeat Surgeons & Glitch|
|**v2.0-M5**|**Create ML & Batch AI**|`BakeML<!--TgQPHd&#124;&#124;&#124;&#124;[]-->` target, `Semantic Feature Follower<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `AI Sample Sorter<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `AI Call-Response Phrase Assembler<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|
|**v2.0-M6**|**MLX Neural Audio**|`Neural Stem Splitter<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Neural Timbre Transfer<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Latent Audio Interpolator<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`, `Acoustic Inpainter<!--TgQPHd&#124;&#124;&#124;&#124;[]-->`|

Ready to jump into **v2.0-M4 (Bass-Music & Hybrid-Trap DSP/Metal Suite)** next, or would you like to review any of the M4 wave groupings first?