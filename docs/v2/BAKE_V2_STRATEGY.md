Bringing machine learning into BAKE V2 means treating neural inference (and even on-the-fly training) as a first-class, offline DSP primitive—not a bolted-on Python bridge or a compromised real-time plugin port. Because BAKE already enforces strict guarantees around zero-copy unified memory, bit-exact determinism, chunk invariance, and MIT licensing, the execution plan needs to solve the infrastructure contract before a single ML node is wired into the canvas.

Add a dedicated **BakeML** target inside `BakeCore` as a peer to `BakeDSP` and `BakeGPU`. Keep `BakeGraph` and `BakeCanvas` completely ML-free; only `BakeRender` imports `BakeML`.

On macOS 26+ (Apple Silicon), you have two strong native runtimes that serve different ML node workloads, and both align with BAKE's `.storageModeShared` `MTLBuffer` pool:

|Runtime|Best Fit in BAKE V2|Zero-Copy & Memory|Determinism & Trade-offs|
|---|---|---|---|
|**Metal 4 ML Passes (****MTLTensor****) / Core ML**|Fixed-architecture inference: stem separation, denoising, neural codecs, pitch/feature extractors|Metal 4 dispatches Core ML–converted models directly on the GPU timeline using `MTLTensor`, sharing the same `MTLDevice` and unified memory pool as `BakeGPU`.|Avoid ANE (`all`) if you need cross-chip bit-exactness, as ANE float16/int8 paths can vary slightly by chip generation. Pinning GPU/Metal FP32 or deterministic Metal 4 passes gives the tightest reproducibility.|
|**MLX Swift**|Dynamic shapes, generative/diffusion nodes, and **bake-time micro-training** (gradient computation)|Built natively around Apple Silicon unified memory with zero-copy CPU/GPU arrays and lazy graph fusion; loads `.safetensors` directly without Core ML's `.mlmodelc` compilation tax.|Pure Swift 6 + Metal integration; requires explicit seeded RNG (`MLXRandom.seed`) and careful FP32 enforcement for golden-hash parity.|

**Recommended call:** Standardize on **MLX Swift** if you want dynamic audio lengths, `.safetensors` portability, and offline training-in-a-node—or pair **Metal 4 ML passes** for static encoder/decoder models with **MLX Swift** for dynamic/trainable nodes.

Protecting BAKE's Core Invariants

- **Whole-file vs. chunk invariance:** Most audio ML models have large receptive fields and cannot process arbitrary 777-frame chunks without boundary artifacts. Mirror how BAKE handles `Stretch` and `Convolver`: either run the ML node as a whole-buffer step (consuming the full input slot once) or enforce **fixed-stride overlap-add aligned strictly to absolute frame 0**, with carried overlap state so external chunk boundaries never alter the internal windowing.
- **Memory budget accounting:** `RenderEngine` currently refuses renders that exceed 75% of RAM. Extend the graph compiler's memory estimator so every ML step reports `weightBytes + peakActivationBytes(forFrameCount:)` before allocation begins.
- **Bit-exact determinism:** Pin execution precision (FP32 where feasible), forbid non-deterministic GPU atomic reductions, and route every stochastic operation (diffusion noise, latent sampling, dropout) through the node's explicit `Seed` parameter. If Apple Silicon chip generations introduce tiny floating-point ULP drift in third-party ML backends, document a formal **ML Determinism Policy** (same-machine bit-identical, cross-chip tolerance `<= 1e-5` RMS) rather than silently breaking V1's contract.

--------------------------------------------------------------------------------

2. Model Distribution, Versioning & Licensing

BAKE V1 ships as a ~6.5 MB DMG under the MIT License. Shipping raw model weights inside the app bundle would blow up the binary and create licensing landmines.

- **On-demand Model Registry (****BakeSession****):** Keep the app bundle lean. Store downloaded weights in `~/Library/Application Support/BAKE/Models/<model-id>/<sha256>/`. When a user drops an ML node onto the canvas for the first time, the card shows a download state (similar to missing audio files on the `Audio` card) with size, license, and SHA-256 verification.
- **Protecting "Saved Sound Never Changes":** Every ML node must serialize its exact `modelID` and `weightHash` in `project.json` (and in the embedded WAV workflow chunk). Never silently overwrite weights with a "v2" checkpoint—new checkpoints ship as new selectable model versions so old `.bake` files always reproduce their original sound.
- **MIT License hygiene:** Many popular audio ML models carry GPL, CC-BY-NC, or research-only weight licenses, which conflict with BAKE's MIT + commercial Gumroad distribution. Split models into two buckets:
    1. **Official BAKE Model Packs:** Strictly permissive weights (MIT, Apache-2.0, BSD, CC0) listed in `THIRD_PARTY_NOTICES.md`.
    2. **Bring-Your-Own-Model (BYOM) nodes:** Generic loader nodes (e.g., _Neural Audio Loader_ for local `.safetensors` / `.mlpackage` / ONNX files) that work like Audio Unit hosting—users supply their own local weights at runtime, keeping BAKE's codebase 100% MIT.

--------------------------------------------------------------------------------

3. Execution Blueprints by Node Archetype

To clear BAKE's RAW bar ("no real-time ports"), every ML node should exploit offline look-ahead, multi-pass iteration, sample-accurate modulation, or batch awareness:

1. **Whole-File Analysis & Control Extraction (Lowest Risk, Highest Utility)**
    - _Examples:_ **Neural Stem Splitter** (multi-output audio node: Vocals / Drums / Bass / Other, plus residual subtraction so stems sum to the exact original), **Neural Feature Follower** (extracts pitch contour, voicing probability, or timbral embeddings as teal control signals).
    - _RAW edge:_ Run multi-pass iterative separation (e.g., 4–8× shifted-window ensembling) that would be impossible live, giving cleaner isolation and zero-phase alignment.
2. **Latent-Space Resynthesis & Cross-Synthesis**
    - _Examples:_ **Latent Morph / Codec Mangler** (encodes Audio A and Audio B into a neural audio codec or RAVE latent space, then lets BAKE's LFOs/Envelopes modulate latent dimensions, quantization noise, or A→B interpolation per frame before decoding).
    - _RAW edge:_ Wire a `Batch Audio` folder into an **Ensemble Latent Averager** to compute the mean/median latent trajectory of 100 kicks, then decode a brand-new composite sound.
3. **Bake-Time Micro-Training (The Ultimate RAW Flex)**
    - _Examples:_ **Neural Texture Cloner** or **Neural Waveshaper Capture**. Using MLX Swift's native gradient/training support, the node trains a tiny, seeded network _from scratch during the bake_ on the input file (or an entire `Batch Audio` folder) for $N$ steps (Page 1 control: `Epochs` / `Overfit`), then generates new variations, infinite extensions, or applies that learned transfer function to a second audio input.
    - _RAW edge:_ Literally no real-time plugin can do this, it requires zero bundled pre-trained weights (100% MIT-clean), and it turns BAKE's offline render time into a creative parameter.
4. **Deterministic Generative Resampling**
    - _Examples:_ **Spectral Inpainter / Extender** or **Neural Super-Res** (reconstructs missing high frequencies or fills masked regions from a control-signal trigger).
    - _RAW edge:_ Expose `Steps` (10–200), `Guidance`, and `Seed` as first-class parameters, plus a `Mask` control pin so a `Clock` or `Transient Detector` can punch holes in a sound and let the model hallucinate new transients in place.

--------------------------------------------------------------------------------

4. Phased Rollout & Testing Contract

Follow BAKE's existing contributor workflow (`infra:` commit first, then one node per branch):

1. **Phase 0 —** **BakeML** **Infrastructure RFC:** Add the `BakeML` target, `ModelRegistry` (download, SHA-256 verify, local cache), `RenderEngine` memory-budget hooks, and a tiny synthetic test model (~50 KB) committed to `Tests/Fixtures/` so `swift test --package-path BakeCore` runs fast and offline in CI with zero network calls.
2. **Phase 1 — Ship One Flagship Static Node:** Build a **Neural Stem Splitter** or **Neural Feature Follower** end-to-end. Use it to shake out progress reporting (1% steps during multi-pass inference), cancellation (`⌘.`), and unified-memory buffer handoffs back into `BakeDSP`/`BakeGPU`.
3. **Phase 2 — Adapt the 7 Required Tests for ML:** Keep all 7 tests mandatory, with two ML-specific patterns:
    - **Unit tests (****swift test****)** run against the tiny deterministic fixture model to verify chunk invariance, finite extremes, modulation response, and graph wiring in seconds.
    - **Integration/Golden tests** run on real downloaded weights (tagged for local/release verification) to lock output fingerprints per model hash.
4. **Phase 3 — Unlock Dynamic & Trainable Nodes:** Introduce MLX-backed latent resynthesis and bake-time micro-training nodes once the model cache, memory budgeting, and cancellation paths are battle-tested.