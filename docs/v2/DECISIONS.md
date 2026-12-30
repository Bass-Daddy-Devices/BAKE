---
title: Decision Log
description: Dated product and architecture decisions for BAKE. Newest first. Other docs cite entries here as their source.
tags:
  - decisions
  - governance
---
# Decision Log

One entry per decision. Each entry is the source of truth that [PRD](./PRD.md) and the [wiki](./wiki/OVERVIEW.md) cite. To reverse a decision, add a new entry that supersedes the old one — don't edit history.

## D-084 — Fractal Filter's mask moves to the CPU; its saved sound changes once (2026-12-29)

Decided with the owner. **Supersedes the "Fractal Filter on Metal" bullet of [D-025](#d-025--wave-2-opened-to-contributors-with-scoped-infrastructure-2026-10-24).** Branch `claude/fix-fractal-goldens`; report `reports/2026-12-29-claude-fix-fractal-goldens.md`.

- **Why.** The mask used Metal's `precise::sin` and `precise::pow`, which aren't bit-identical across GPU generations. On an M5 Ultra (macOS 27.2), about two thirds of mask bins differed from the old Mac's in the last bits, so a saved patch sounded slightly different from Mac to Mac, and the nine Fractal Filter goldens failed. That breaks bit-identical determinism ([AGENTS.md](../../AGENTS.md) §1). Neither the GPU nor the CPU reference could reproduce the old bits on the new Mac.
- **Now.** The mask is computed on the CPU by `fractalMaskRaw`, with BAKE's own `fractalSinPi` and `fractalPow`, which use only correctly rounded IEEE operations in double, with FMA contraction off. Randomized phase (`fractalSinTwoPi`/`fractalCosTwoPi`) and the bin positions (`fractalBinPosition`, its own log2) are built the same way, so Fractal Filter uses no libm transcendental function. A test freezes the raw mask's bits. The Metal kernel is removed.
- **Saved sound changes once.** Every Fractal Filter patch moves by about 1e-5 relative in its mask. The goldens were re-taken once (2026-12-29). Accepted because the old bits were never reproducible across Macs anyway. No migration and no frozen legacy path: there's no machine-independent way to recreate the old sound.
- **Rule for later GPU nodes.** Sound-affecting math on the GPU must not depend on transcendental functions whose bits vary by GPU, or must be proven bit-identical across GPU families. Otherwise compute that part on the CPU.

## D-083 — Modulators are custom nodes off the canvas; schema stays 12 (2026-12-19)

Decided with the owner; design in [specs](./specs/2026-12-19-modulators-design.md), plan in [plans](./plans/2026-12-19-modulators-plan.md).

- **Model.** A modulator is a `.custom` node in `ProjectFile.modulators`, using a `CustomNodeDefinition` with `kind: .modulation`. Its assignments (`outK → target.mod.<param>`) and audio taps (`canvas out → inK`) are ordinary `Edge`s in `ProjectFile.modulationEdges`, never drawn. Trims stay on the target node; a pin has one source, wire or modulator.
- **Compile.** `CustomNodeFlattener` adds modulators and their edges to the graph before flattening, so they render exactly as the same rig wired on the canvas (proven bit for bit). `Scheduler` and `ParameterSignal` are untouched.
- **Schema 12, no bump.** Nothing shipped at 12, and the new fields decode as empty; documents without modulators save byte-for-byte as before. v1.0.0 already refuses schema-12 files.

## D-082 — V1 ships as a Developer ID DMG with Sparkle updates (2026-11-18)

Decided with the owner; design and plan in [plans](./plans/2026-11-18-v1-installer-and-updates-design.md). Resolves the distribution question left open since [D-002](#d-002--design-as-if-sandboxed-2026-10-09).

- **Channel.** A signed, notarized DMG; no Mac App Store. The same file is a GitHub Release asset on `Bass-Daddy-Devices/BAKE` and the Gumroad product (bassdaddy.gumroad.com/l/syqlk). No licence check in the app.
- **Updates.** Sparkle 2.10.1, feed `https://bake.bass-daddy.com/appcast.xml` (GitHub Pages, repository `Bass-Daddy-Devices/bake-site`). BAKE keeps no network entitlement: Sparkle's Downloader and Installer XPC services do that work. Debug builds don't check on their own.
- **Releasing.** `scripts/release.sh <version>`: preconditions and tests, `notarize.sh`, EdDSA-signed feed, GitHub Release, download-back check, then the feed. Build number = commits on `main`. Notes in `release-notes/<version>.md`. The script stops before building if the tag or release already exists or the bake-site checkout has unpushed commits (no resume). Rehearsals use `--rehearsal` with a version below the project's and a separate `/rehearsal/` feed. The feed keeps every version (`--maximum-versions 0`).
- **Minimum macOS 26.0.** The app's deployment target was lowered from Xcode's default 26.6 to 26.0 (matches BakeCore and what BAKE advertises); a clean build showed no API needing a newer macOS.
- **Keys.** The Sparkle private key is in the owner's Keychain with a backup in their password manager; losing it would strand every installed copy. The owner confirmed the backup 2026-11-22.
- **Rehearsed** 2026-11-22: 0.9.0 installed from Safari (one standard Gatekeeper prompt), updated in-app to 0.9.1 (notes shown, save prompt, relaunch, document intact) through Sparkle's Downloader/Installer services; offline check showed an error and BAKE stayed responsive. Rehearsal releases and feed then deleted.

## D-081 — BAKE moves to the MIT License (2026-11-18)

Decided by the owner after talking to a lawyer. **Supersedes the license in [D-080](#d-080--bake-stays-gpl-no-cla-no-owner-exemption-contributors-sign-off-with-the-dco-2026-11-08) and [D-065](#d-065--bake-goes-open-source-under-gplv3-with-a-cla-and-the-owners-own-paid-build-2026-11-03).** The rest of D-080 stands: no CLA, inbound = outbound, DCO sign-off, AI disclosure, users own their work, the name isn't licensed, the owner sells signed builds.

- **Why.** Enforcing the GPL, or paying a lawyer to draft and check anything around it, costs more than the owner can spend. A permissive license needs no enforcement. The owner is fine with others making money from BAKE.
- **License.** MIT, `Copyright (c) 2026 Chris Connelly and BAKE contributors`. Apache-2.0 was the alternative (explicit patent grant) and wasn't chosen: more conditions for contributors and redistributors, for little gain to a desktop audio app.
- **Relicensing.** Every commit on the public `main` was the owner's, so no one else's consent was needed. Copies of the GPLv3 release (`bc55153`) stay available under the GPL to whoever has them.
- **Kept.** No GPL, LGPL or AGPL third-party code: it would pull BAKE under copyleft terms and break the MIT promise.
- **Reopened.** The Mac App Store is possible again.
- **Done with this entry.** `LICENSE` (MIT text), `README.md`, `CONTRIBUTING.md`, the app's copyright string; `CLA.md` removed from the repo (kept as `brainstorming/license/CLA draft (superseded).md`); the Licensing policy wiki page.
- **Still to do from D-080.** SPDX headers (`MIT`), a pull request template, an in-app Acknowledgements screen for the Signalsmith notices, terms of sale for the paid build, `TRADEMARKS.md`.

## D-080 — BAKE stays GPL: no CLA, no owner exemption; contributors sign off with the DCO (2026-11-08)

Decided with the owner after a dual-licensing review (project docs "BAKE licensing review 2026-11-08" and "BAKE lighter licensing plan 2026-11-08"). **Supersedes the CLA, the owner's non-GPL build and the "Ardour model" label in [D-065](#d-065--bake-goes-open-source-under-gplv3-with-a-cla-and-the-owners-own-paid-build-2026-11-03)**. D-065's GPL choice, Developer ID distribution and permissive-dependencies rule stand. The draft `CLA.md` from [D-079](#d-079--open-source-prep-the-public-repository-and-wiki-2026-11-08) is no longer the plan.

- **Why.** Money isn't the goal; if making money would hold the project back, the project wins. The owner is fine with others building on BAKE and profiting, as long as their changes stay open (the GPL's job). What he wants is a project people enjoy, learn from and contribute to. The dual-license machinery (CLA, corporate CLA, open-source promise, EULA) only existed to keep a non-GPL paid build, which isn't wanted.
- **License.** GNU GPL version 3 or (at the user's option) any later version, for everything in the public repository. "Or later" because without a CLA the project could otherwise never move to a future GPL version. AGPL was considered and not chosen: its extra reach is hosted services, which matters little for a Mac desktop app. Revisit if a headless engine or CLI is ever published.
- **Contributors.** They keep their copyright and license their work under the project's license (inbound = outbound). No CLA, no assignment. Every commit carries `Signed-off-by` (Developer Certificate of Origin 1.1). Contributors disclose AI assistance in the pull request and with a commit trailer, and agents never sign off. Contributors with an employer or university check that it allows the contribution.
- **The paid build.** A plain GPL build sold as a convenience (signed, notarized, updated, supported), the way Ardour sells its builds. Buyers hold the same rights as everyone else, including the right to share it.
- **What this closes (accepted).** A non-GPL, EULA-locked paid build; the Mac App Store, once outside GPL code is merged; relicensing outside the "or later" path; any legal bar on others selling GPL builds.
- **Kept.** No GPL, LGPL or AGPL third-party code: permissive dependencies only, listed in `THIRD_PARTY_NOTICES.md`. The reason is no longer "protect the paid build" but keeping the project simple and its options open; relax it only for a specific need.
- **The name.** The GPL covers the code, not the BAKE name or logo; modified versions should use their own name and icon. A written trademark policy comes later. "Bake" is also an audio term of art, so search before registering a mark, and prefer a composite mark such as "BAKE by Bass Daddy Devices".
- **Users' work.** Projects, rendered audio, wavetable exports and `.bakenode` files belong to the user.
- **Credit.** AI assistance on BAKE keeps being credited as it is.
- **Done with this entry.** `README.md` and `CONTRIBUTING.md` rewritten (not yet committed).
- **Still to do.** SPDX headers (`GPL-3.0-or-later`) and a REUSE config; remove the draft `CLA.md` from the public repo (copy it into `brainstorming/license/` first); a pull request template; the app's copyright string (empty today) and an in-app Acknowledgements screen for the Signalsmith notices; terms of sale and refund policy for the paid build; `LICENSING.md` and `TRADEMARKS.md`; update PRD section 3 and the Licensing policy wiki page (both still give the paid-build reason for the copyleft ban); mark the three notes in `brainstorming/license/` as superseded; resolve the Roadmap's distribution item (Developer ID, GPL build).
- **Optional lawyer review.** Terms of sale and consumer law, trademark clearance for "BAKE", documenting authorship of AI-assisted code, and whether to incorporate before selling.

## D-079 — Open-source prep: the public repository and wiki (2026-11-08)

Carries out D-065 (branch `feat/open-source`):

- **Public files:** `LICENSE` (the GPLv3 text from gnu.org), `README.md`, `CONTRIBUTING.md` (the CLA, what BAKE is looking for, the node contract, DSP rules, required tests) and `CLA.md` (a **draft** individual CLA: contributors keep their copyright and grant a license including relicensing and the signed builds, plus a patent license; to be checked by a lawyer before the first outside contribution). `AGENTS.md` now points at CONTRIBUTING.
- **Kept local:** the internal agent skills (`.agents/`) and the reports folder, now ignored; the knowledge base was already out of git.
- **The real-time policy, public wording:** offline-first; the best nodes use whole-file analysis, look-ahead, multi-pass solvers or Metal; ordinary real-time ports are unlikely to be accepted unless they do something only offline processing allows. The internal wording ("anything that runs in a 64-sample callback is closed") would reject shipped nodes such as Delay, Wavefolder and Gain, so it isn't used publicly.
- **The GitHub wiki** is exported by `Tools/wiki/export_github_wiki.py`: flat pages named by title, the Overview as Home, a sidebar, and links to unpublished documents (decisions, PRD, roadmap, plans, reports) reduced to their text. Left out: the wiki log, the old contributor contract and open specs, requirements coverage, and the node catalog's design record (its history and review notes); the generated node pages are the public catalog. The Licensing policy page no longer says BAKE is proprietary. Anything a page wraps in `<!-- internal -->` … `<!-- /internal -->` stays in the knowledge base (used on the Overview for links to unpublished pages). Published 2026-11-08: the code at github.com/bassDaddyDevices/BAKE as one fresh commit, and the wiki.
- **Knowledge base:** the owner is phasing out OpenKnowledge (2026-11-08); BAKE_DOCS is an Obsidian vault, edited directly.

## D-078 — Concatenate joins several inputs, with or without a batch (2026-11-05)

[Plan](./plans/2026-11-05-concatenate-inputs.md), approved by the owner, who wanted to join different chains end to end:

- **In 1, In 2, … up to 16**, growing as you wire, like the Mixer's. The inputs are joined in pin order with D-068's rules: Gap adds silence; with Gap 0, neighbours overlap by Crossfade (at most half of either) on the equal-power curve. The same `JoinPlan` places the clips for the length rule, the render and the batch join.
- **Without a batch** Concatenate is an ordinary node: its length is known before rendering (rule `joined`: the inputs' lengths added up, plus the gaps, less the crossfades), and what follows it renders in the same bake. The "connect a batch" issue is gone.
- **In a batch** it is still a gather. In every pass the node joins its own inputs and a hidden capture records what it makes; after the passes the captures are joined in Order. So each file's inputs stay together in pin order: a, á, b, b́, …
- **Saved patches:** schema 11 moves a saved Concatenate's wire from `in` to `in1`, so it bakes the same file, sample for sample.
- Card: "Joins 3 inputs end to end"; in a batch "Joins 2 inputs × 12 files = 24 clips", or "Joins 12 clips" with one input as before.

## D-077 — Spectral Painting parked; no nodes left for V1 (2026-11-05)

The owner parked Spectral Painting & Erasing: it was an early idea, and it isn't yet clear how, or whether, it fits the rest of BAKE. It moves from Planned for V1 to Planned later, with no spec. With the Batch family complete (D-066 to D-076), no nodes are left for V1: 75 in the Add Node menu, plus Pairwise Convolver as a patch. V1's remaining work is open-source prep and the app icon.

## D-076 — Ensemble Averager: Onset alignment; combine steps on the progress bar (2026-11-05)

From the owner's first test (200 snares, then 1 800 bass sounds):

- **Align: Start / Onset / Peak, default Onset.** Peak lined up each capture's loudest sample. A snare's peak trails its start by a few ms, differently in each file, so the starts spread out before the peak and the average swelled into the hit ("a reverse into a snare"). **Onset** lines up each capture's first sample within 20 dB of its peak. Peak stays, since the swell can be the point.
- **The lead-in every aligned capture shares is trimmed to 5 ms** (Onset and Peak): one capture with a late peak or a long quiet lead no longer pads them all. Start moves and trims nothing.
- **Progress:** each gather's combine (join, scatter, average) is now a step of the bar, and the averager reports as it analyses each capture. Before, it ran between the last pass and the final render with no share of the bar, so a large average sat at 99 %.
- Saved patches that left Align at its default now get Onset; the node shipped the same day.

## D-075 — Batch Conform: every file to one tempo and key (2026-11-05)

[Plan](./plans/2026-11-05-batch-conform.md), approved by the owner:

- **Measured per pass, like the Spectral Sorter.** Each pass first captures what reaches the Batch Conform, then renders with that pass's hidden `ratio` (output length over input) and `shift` (semitones) set. Its length rule is the input times the ratio, so every length is still settled before rendering.
- **The name first, then the ear.** `ConformName` reads a BPM (40–300, next to "bpm") and a key (A–G, ♯/#/♭/b, m/min/minor/maj; a lone lower-case letter is ignored) from the source file's name. Otherwise **tempo** comes from an onset envelope's autocorrelation, scored over fractional lags with four multiples (60–200 BPM, 0.05 steps), and **key** from a chromagram correlated with the Krumhansl–Kessler profiles. If either isn't confident, that part is left alone: a beat must repeat most of the onset energy, and the best key's correlation must be at least 0.6.
- **The chromagram counts only spectral peaks**, at their parabolically interpolated frequency. Below about 400 Hz a 4096-point window's main lobe is wider than a semitone, and counting every bin smeared each note into its neighbours: triads scored 0.62, a scale 0.36. Peaks score 0.83–0.89, with noise at 0.25.
- **Tempo folds** by ×2 or ÷2 to within √2 of the target, named or detected. **Keys move by the nearest interval** (−6 to +5) to the Target Key, keeping the mode. **Stretch Depth** gives ratio = (bpm / target)^depth. **Key Offset** (modulatable) adds on top; Target BPM and Depth set the length, so they aren't modulatable.
- **Formants default to Shift** (a plain pitch shift, as the Stretch node has always done). The plan said Preserve, but preservation needs a spectral envelope: it keeps a harmonic tone's envelope in place, while on a chord of pure tones it reweighted the notes enough that C major read as E minor. Preserve stays the choice for voices and solo instruments. It is the vendored Signalsmith library's `setFormantFactor(1, compensatePitch)`, exposed as `setStretchFormants`, so the Stretch node itself is unchanged.
- **Outside a batch**, with nothing to do (ratio 1, no shift, Key Offset 0 and unmodulated), it copies its input exactly.
- **`{bpm}` and `{key}`** in a Batch Bake's name are the Conform's targets (`groove_128_F#`).

## D-074 — Photo Booth: a batch source cut from a signal (2026-11-05)

[Plan](./plans/2026-11-05-photo-booth.md), approved by the owner:

- **A third batch source.** Before the passes, the patch up to each Photo Booth renders once into two hidden 32-bit float captures: its input, and its trigger. The compiler won't let a control signal feed a Bake, so while capturing, the Photo Booth node writes its trigger as audio on its own output. A chunk starts at each rising edge above 0.5, and the chunks are written as clips with Large Audio's writer (raised-cosine Fade, default 2 ms). In pass *n* the Photo Booth plays chunk *n* as Audio, with its input and trigger wires cut, so they aren't rendered again.
- **Trigger** is any control (Clock, LFO, Logic…). Unwired, it is a grid: **Every** 1/1–1/32 at its own **BPM** (default 1/4 at 120; a quarter note is a beat), or ms. Each grid bang is rounded on its own (`round(k · period)`), so a fractional period never drifts. A Clock at the same tempo cuts the same chunks.
- **Length:** Until Next (the chunks tile the input) or Fixed (a note value or ms). Chunks shorter than **Min Length** (10 ms) are skipped, and there are at most 10 000.
- **Names:** `<input file>-001`, `-002`… (the first Audio file feeding it, or `booth`).
- **Before a bake:** it passes its input through. With an unwired trigger the card counts its chunks ("8 chunks, every 1/4 at 120 BPM") and Batch Bake counts its files. With a wired trigger the card says "A chunk at each trigger." and Batch Bake says "Bake Files".
- **A batch into a Photo Booth is an issue.** Its settings decide the cuts, so they aren't modulatable; the trigger is where variation goes.

## D-073 — Merry-Go-Round; Pairwise Convolver is a patch (2026-11-05)

[Plan](./plans/2026-11-05-merry-go-round-pairwise-convolver.md), approved by the owner:

- **Merry-Go-Round** is the batch twin of Switch, on D-072's routing: each pass is dealt to one of 2–8 outputs by **Order**: Forward; Ping-Pong; Random (a counter hash of Seed and step, never the same output twice running); or Pattern (typed numbers in turn, wrapping above the output count, other text skipped, none at all meaning Forward). **Hold** (1–64) keeps that many consecutive passes on one output, which is the owner's "consecutive chunks". The deal for every pass is worked out when the batch starts. Forward with Hold 1 equals For Each Splitter's Round-Robin; both stay, because For Each is the everyday splitter and Merry-Go-Round is the sequencer.
- **Pairwise Convolver is not a node.** Audio (carrier) → Convolver `in`, Batch Audio (modulators) → Convolver `ir`, → Batch Bake already does §12. Mix is Depth, Gain nodes are the two gains, Normalize IR is the normalization, and the same wiring into Spectral Resynthesis or the Vocoder gives the cross-synthesis variants. It is documented as a recipe ([guide](./wiki/guides/pairwise-convolution.md)) and proved by a test.

## D-072 — For Each Splitter and Spectral Sorter: one clip, one branch (2026-11-05)

The Batch family's routing nodes ([plan](./plans/2026-11-05-for-each-splitter-spectral-sorter.md)), approved by the owner:

- **A branch can be off for a pass.** Both nodes render as pass-throughs (every output copies the input). In each pass `BatchRun` turns some outputs off, and everything reached from an off output and not from an on one sits the pass out. A Batch Bake behind an off output writes nothing that pass, so a folder sorted three ways gives three folders that add up to it. A single render (cards, Preview) has every branch on.
- **For Each Splitter:** 1–8 outputs; Broadcast, Round-Robin, Odd/Even, or Blocks (the first ⌈passes / outputs⌉ passes to output 1, and so on). The spec's Branch Isolation toggle is dropped, because each pass is its own render.
- **Spectral Sorter:** Low, Mid and High by Centroid (Hz), Loudness (RMS dBFS), Pitch (Hz, the median of the Pitch Follower's confident estimates) or Decay (ms to fall 20 dB, in 5 ms windows); Low below Low Cutoff, High at or above High Cutoff. A clip with no measure (silence, no clear pitch) goes where If Unmeasured says, or is dropped. The centroid reads only the STFT frames wholly inside the clip; frames reading silence past its ends made every clip's edges a click and pulled the centroid up by up to 10 %.
- **The sorter hears what reaches it.** Each pass first renders up to the sorters (a hidden 32-bit float capture, measured, then deleted), then renders again with only the chosen outputs on. The second render redoes what's before the sorter, rather than replaying the capture, so the patch is unchanged for the compiler; only patches with a sorter pay for it.
- **Numbers count each Batch Bake's own files:** `{n}` and Name + Number run 1, 2, 3… per Batch Bake, worked out from the Mode behind a splitter and counted as the bake goes behind a sorter.
- **Not modulatable:** routing is structural.

## D-071 — Combinatorial Matrix: a batch's passes as combinations (2026-11-05)

The Batch family's layering node ([plan](./plans/2026-11-05-combinatorial-matrix.md)), approved by the owner:

- **Not a gather.** The batch sources feeding inputs A, B and C are *axes*, and a batch with a Combinatorial Matrix has one pass per combination, A-major (C changes fastest). An axis is as long as its longest batch source; an input with none (a plain Audio, or unwired) counts once, so its sound is in every combination. Batch sources that don't feed the matrix play their pass index as before. Each pass is still an ordinary patch, so whatever follows the matrix (effects, a Batch Bake, even a gather) runs once per combination.
- **One matrix per batch**, and at most 10 000 combinations; both are issues on the card.
- **Layering:** Level A, B, C (dB, modulatable). Alignment: Start; Peak (each layer's loudest sample moved to where the latest one's is, by at most Align Range); Random Offset (each layer 0…Align Range later, a counter hash of Seed, combination and input). **Ceiling:** if the layered peak is above it, the whole sum is scaled down to it, which keeps the transients' shape. Offsets and scale come from the whole inputs, on the first chunk.
- **Length:** the longest wired input, plus Align Range unless Alignment is Start (new rule `longestInputPlus(byMilliseconds:)`), so a moved layer is never cut.
- **Names:** `{source}` after the matrix is the combination's files joined by `+` (`kick01+sub03+room02`). The card says "2 × 3 × 1 = 6 combinations".
- **CPU:** per pass it is a three-way sum, too small for a Metal launch to pay off.

## D-070 — Corpus Scatter and Ensemble Averager (2026-11-05)

Two more gathers on D-068's after stage ([plan](./plans/2026-11-05-corpus-scatter-ensemble-averager.md)), agreed with the owner. The session's after stage now combines each gather by its kind.

- **Corpus Scatter** places the captures along one stereo timeline, Total Duration long. Timing: **Poisson** (random gaps, Density per second on average), **Uniform** (every 1/Density, with Timing Jitter), **Euclidean** (Pulses spread evenly over Steps, each Step a set length, repeating). Pick: Random or In Order. Each grain gets Pitch Jitter (± semitones, by resampling), Pan Spread, a raised-cosine Grain Fade and Level. Every choice is a counter hash of Seed and grain number, so the same batch and settings give the same file. The schedule (`ScatterSchedule`, in BakeGraph) depends only on the settings, so the card draws the first 4 seconds of onsets as dots before a bake, and they are the onsets the bake will place. A grain still sounding at the end is cut, with a 5 ms fade.
- **Ensemble Averager** lines the captures up (Start, or Peak: every loudest sample where the latest one's is), takes their STFTs (Hann, hop = FFT Size / 4) and averages each bin's magnitude: **Mean** (Variance Trim leaves out that share of the values at each end, rounded down), **Median**, or **Geometric**. The phase comes from the most typical capture (the one closest to the average), refined by Griffin-Lim (Phase Accuracy 0–100 % = 0–32 rounds). The output is stereo if every capture is stereo, otherwise mono, and as long as the median aligned capture. Copies of one clip at different gains come back exactly as that clip at the averaged gain.
- **CPU first**, on the shared Accelerate FFT, like the other spectral nodes. It is the reference a Metal path for the averaging and Griffin-Lim would be tested against, if timings call for one.

## D-069 — Names on Batch Bake, Clean Up in the writer (2026-11-05)

The spec's Random Namer and Auto-Prune & Normalize ([plan](./plans/2026-11-05-names-and-clean-up.md)), agreed with the owner, are settings where files are written, not nodes in the chain:

- **Naming** on Batch Bake: Source Name (`{source}`, `{n}`, as before), **Name + Number** (`Kick` → `Kick_001.wav`; Digits 1–3), or **Random Words** (`Adjective_Prefix_Suffix.wav`, drawn by a counter hash of Seed and pass, never repeating within a batch). The card shows the first file's name.
- **Word lists:** BAKE ships its own original lists (300 adjectives, 154 prefixes, 60 `of_…` suffixes, `BuiltInWordLists.swift`), so no third-party list or licence is involved. Settings › Random Names can point at a folder of `adjectives.txt`, `prefixes.txt` and `suffixes.txt`; the owner's own lists stay on the owner's Mac and out of the public repository. Different lists change names, never sound.
- **Clean Up** on Bake and Batch Bake (off by default, so saved files are unchanged): Remove DC → trim to the first and last frame above the Noise Floor (−60 dBFS) → raised-cosine Micro-Fade (2 ms) → peak to Target Peak (−0.1 dBFS). It can't be a node: trimming makes a length depend on content, and every length in BAKE is settled before rendering. With it on, the render goes to a 32-bit float scratch file and one more streamed pass writes the real file at its bit depth. A file never above the floor is kept whole and unscaled. Card pictures still show the signal before Clean Up.

## D-068 — Concatenate, and the gather stage after a batch's passes (2026-11-04)

The Batch family's first gather ([plan](./plans/2026-11-04-concatenate.md)), agreed with the owner:

- **Three stages.** Single (the patch's own outputs that don't follow a gather), the passes, and **after**. In every pass a gather is swapped for a hidden 32-bit float Bake that captures its input; after the passes the captures are joined, and the patch after the gather renders once with the gather swapped for an Audio node playing the joined file. Each stage is an ordinary patch for the compiler and the engine. Ensemble Averager, Corpus Scatter and Combinatorial Matrix build on this stage.
- **Concatenate outputs a signal**, so the rest of the patch processes the joined result once (Reverb over everything). A plain Bake (or Preview) follows it; a Batch Bake after it is an error. Batch sources stop at a gather, so a Bake after one isn't "a plain Bake in a batch".
- **Join:** Gap adds silence; with Gap 0, Crossfade overlaps neighbours (at most half of either) with an equal-power curve `a·cos θ + b·sin θ`, `θ = π/2 · (i + ½) / L`. Order: Input Index, Shortest First, Longest First, Random (splitmix64 of seed and index). The most channels of any clip; mono fills every channel. Streamed a block at a time; captures are deleted when the bake ends.
- **A new Batch group** in Add Node: Batch Audio, Large Audio Processor, Concatenate, Batch Bake.
- Not yet: the spec's Page 2 modulation (the join happens after the passes). Before a bake, the cards after a Concatenate show no length.

## D-067 — Large Audio Processor: a long file sliced once, one clip per pass (2026-11-04)

The Batch family's second source ([plan](./plans/2026-11-04-large-audio-processor.md)), agreed with the owner:

- **A file on the card**, like Audio (Choose…, drop, Locate…, Collect Files). Slicing a processed signal is a later option.
- **Sliced once, played as clips.** The session streams the file in blocks of about a second (mono mix, one energy value per 256 frames), finds the cuts, and writes each slice as a 32-bit float clip `<recording> 001.wav` … with a raised-cosine Micro-Fade in and out. Clips sit in a cache folder named by a hash of the file's path, size and date and the slicing settings, so they are made once; the card's count and tick marks use the cached analysis without writing clips. Each pass plays one clip through the [D-066](#d-066--a-batch-renders-the-patch-once-per-file-2026-11-04) machinery, so loading a 2-hour file once per slice never happens.
- **Transient:** a hop louder than Threshold (dBFS) and Sensitivity (dB) over the 100 ms before it starts a slice (at most one every 30 ms); Back-track moves it to the quietest hop of the attack (up to 50 ms). What comes before the first hit, and slices never above Threshold, are left out. **Musical Time:** BPM and Length (¼ bar to 8 bars, 4/4; BAKE has no project tempo). **Seconds:** every N s.
- **Min / Max Length:** a short slice joins the next (the last joins the one before); a long one is cut. **Length Jitter** (0–100 %) with a **Seed** replaces the spec's Page 2 modulation, which can't reach slicing (it happens before anything renders). Every cut snaps to the nearest zero crossing within 5 ms.
- Determinism: the onsets, joins, cuts and jitter (a counter hash) depend only on the file and the settings.

## D-066 — A batch renders the patch once per file (2026-11-04)

The first slice of the Batch family ([plan](./plans/2026-11-04-batch-foundation.md)), agreed with the owner:

- **Batch Audio** (In & Out) plays the audio files of a folder (WAV, AIFF, CAF, FLAC; not its subfolders), filtered (All, WAV Only, Project Rate Only) and ordered (Name in Finder's order, Duration, File Size, or Random by seed). **Batch Bake** writes one file per input, named by `{source}` (default) and `{n}`, with New Version, Overwrite or Skip.
- **One render per file (a pass).** Before each pass `BatchRun.pass` turns the patch into an ordinary one: Batch Audio becomes Audio playing that pass's file, Batch Bake becomes Bake with that pass's name. The compiler, the engine and every node are unchanged, so everything that works on one file works on a folder, and a pass needs no more memory than a normal bake. Node IDs are kept, so wires and modulation line up.
- **Several Batch Audio nodes:** as many passes as the largest folder; a smaller one starts over. A plain Audio node is the same file every pass.
- **Bake All** renders the patch's own Bakes and Previews once (a Batch Audio plays its first file there), then every pass with only its Batch Bakes. A plain Bake fed by a Batch Audio is an error ("Use Batch Bake").
- **Every input file is read before the first is written**; one that can't be read stops the batch and is named on the Batch Audio card.
- **Preview, card waveforms and lengths use the first file.** Random nodes use the same seed every pass (determinism); a per-pass seed is a later feature.
- **Random order** is a SHA-256 of the seed and each file name, so it is the same on every Mac.
- Not yet: dragging a set of files, the two nodes' Page 2 handles, Sample Rate Match, AIFF output and subfolders by tag. The rest of the family maps onto passes (per-pass nodes, more sources, routing per pass, and a gather step after the passes for Concatenate, Ensemble Averager, Corpus Scatter and Combinatorial Matrix).

## D-065 — BAKE goes open source under GPLv3, with a CLA and the owner's own paid build (2026-11-03)

The owner decided to open-source BAKE. Chosen with the owner over MIT/Apache:

- **License: GPLv3** for the public repository. Anyone may read, use, change and share BAKE; anyone who distributes a modified version must publish its source under the GPL too, so closed, re-skinned copies can't be sold.
- **The owner's own signed, notarized build stays sellable** (the Ardour model): as the copyright holder, the owner isn't bound by the GPL. Sold from the owner's site with a Developer ID (`scripts/notarize.sh`), not the Mac App Store, whose terms conflict with the GPL.
- **A contributor license agreement (CLA) before the first outside contribution,** so contributed code can go into the paid build and the license can be changed later. Without one, the owner couldn't ship contributors' code in a non-GPL build.
- **No copyleft dependencies stay banned** (GPL, LGPL, AGPL): the owner can't relicense other people's GPL code into the paid build. Permissive dependencies only, listed in `THIRD_PARTY_NOTICES.md`.
- **Public vs internal:** only the wiki is public, as the GitHub wiki; the PRD, decisions, roadmap, plans and reports stay in the knowledge base, out of git. The public repository starts as a fresh copy, so old commits holding internal reports aren't published.
- **Supersedes** the permissive-license notes in `brainstorming/license/open_source/`, which contradicted the dual-license note.
- **Before publishing:** a short check with a lawyer; LICENSE, CONTRIBUTING (CLA, node contract, real-time policy) and the CLA text are drafted in the open-source step.

## D-064 — Reverb pass 2: early reflections, modulation, low/high decay, freeze (2026-10-31)

Seven new static settings on the Reverb, all `.setting` and non-modulatable, all defaulting to the old behaviour:

- **Early Reflections** (0–1, default 0): twelve discrete taps over (3 ms + 72 ms) × Size, hashed signs, normalised to unit energy and taken from the pre-delayed signal. They are added to the wet signal at the set level; the tail is untouched.
- **Modulation** (0–1 ms, default 0): each line's read point swings on its own slow sine (0.25–0.9 Hz), capped at a quarter of the line. A fixed loudness compensation keeps the level within about ±0.2 dB. Reads are Hermite, so nothing reads ahead of the write point. Reading between frames darkens every pass a little, so the highs decay slightly faster: an RT60 about 3.5% shorter (2.0 s → about 1.93 s) at any depth, under the ~5% anyone hears (measured 2026-11-03). Making it decay-neutral would change saved Reverbs that use Modulation, so it would need a frozen default.
- **Low Decay / High Decay / Crossover** (× of Decay, 0.1–4, default 1; 100–8000 Hz, default 800): a one-pole split per line gives each band its own RT60. Low ×2 and high ×0.5 at 2 s measured 3.91 s and 1.05 s by the original measurement. Re-measured on 2026-11-03 with a steep high-pass, the highs come out nearer 1.2 s, because the one-pole crossover inside each line still lets some low-band gain through at high frequencies. Loudness stays within ±0.7 dB.
- **Freeze** (off/on) and **Freeze Start**: from that frame the loop's gains go to 1 and the damping to 0 over 50 ms, and the input is shut out. The tail then holds its level (drift about 0.2 dB with everything on) and ignores later input bit for bit. Pitch-compounding feedback chains stop growing under Freeze.
- **Proof.** C++ defaults are bit-identical to the old code, checked against a saved copy of it. Output is identical at whole-file, 777-frame and 1-frame chunks with everything on. `ReverbPassTwoTests` covers the above.

## D-063 — Delay pass 2: reverse taps, pitch, freeze (2026-10-31)

- **Delay stays causal.** Reverse taps read a window of the past, played backwards, so nothing needs the future.
- **Reverse** is per tap and wet-only. **Pitch** (semitones) is a time-domain shifter in the feedback loop, so it has a slight warble. **Freeze** and **Freeze Start** stop the input and hold the loop; this also stops Pitch compounding.
- New defaults reproduce the old arithmetic exactly. 14 tests in `DelayPassTwoTests`.

## D-062 — Utility pass 2: the length can change (2026-10-31)

- **New length rule `.adjusted(PinID)`.** Utility can pad or trim, so its length now comes from `AdjustedPlan`, read by `SignalResolver` and the renderer alike. Utility's rule was `.sameAsInput("in")` before.
- Fade-in is measured from where the content starts (`contentStart`), DC removal and normalize run over the kept audio only, and pads are exact zeros. A mono sum is available (`utilityMonoSum`).
- Defaults leave the length and the bits alone. 10 engine tests in `UtilityTests`.

## D-061 — Compressor and Limiter pass 2 (2026-10-31)

- **Compressor:** Stereo (left/right or mid/side, each of mid and side with its own curve, tied by Link), and SC High-pass and SC Low-pass on the detector (RBJ Butterworth, 12 dB/oct; 0 leaves that side open).
- **Limiter:** Hold (ms) keeps the gain down for a time after a peak, and Link ties the channels' curves. `limiterSolve` is now a composition of per-channel peaks, link and curve.
- Defaults are bit-identical to before. Mid/side reconstruction has no Swift test of its own.
- **Convolver fix found on the way:** the task split could produce a backwards range, which crashed `ModulateMoreTests`. The lower bound is now clamped.

## D-060 — OTFT Compressor: a compressor per STFT bin, CPU reference and a GPU follower (2026-10-31)

Spectral group. Every STFT bin (or a log-spaced group of 8 to 1,024 bins) has its own envelope follower and a dual-threshold curve: downward compression above Down Threshold, upward below Up Threshold, capped by Max Boost. Agreed with the owner:

- **Sidechain is in.** When `sidechain` is wired the detector reads that spectrum and the gain is applied to `in` (spectral ducking). **Threshold Curve** is in too: text breakpoints (`100:-30 1000:-40 8000:-55`), relative to the curve's value at 1 kHz, offsetting both thresholds. Menu name stays **OTFT Compressor**. No hard cap on FFT Size or Bands; `NodeMemory.require` refuses what won't fit.
- **Stereo Link:** `independent`, `linked` (loudest channel per bin) or `midSide` (two channels only, otherwise independent).
- **Detector `anticipating` works on the gain, not the level.** Measured as how far each frame wants to sit under its most generous gain, that distance eases down backwards in time at the Attack rate and recovers forwards at the Release rate, so the gain is in place before a loud frame. (The first version followed the level and its ramp died within one frame.)
- **Mix and Output Gain are applied in the time domain,** so Mix 0 is the dry signal exactly. **Auto Makeup** renders the whole file once without Output Gain and matches its integrated loudness (BS.1770-4) to the input's, clamped to −24…+36 dB.
- **GPU is opt-in (Engine, default CPU), and only the follower and gain stage runs on Metal:** one thread per unit looping over frames (`otftEnvelope`, then `otftSmooth` for the time smoothing). The STFT and the render stay on the CPU (vDSP). Same arithmetic in floats as `otftGainColumns`, so parity is within 0.02 dB, not bit-identical ([D-055](#d-055--spectral-resynthesis-can-run-its-oscillator-bank-on-the-gpu-opt-in-2026-10-30)). `OtftGPUTests` checks the causal, anticipating and smoothed paths and skips on a machine without Metal.
- **Memory:** 4 bytes per bin per frame per gain set (twice with GPU smoothing). Ten minutes of stereo at FFT 16,384 with every bin separate is about 0.9 GB.
- **Not causal.** Not allowed inside a Feedback loop. Card pictures (the transfer curve; the gain-reduction spectrogram after a bake) are later UI work.

## D-059 — Dynamics: whole-file Compressor, an exact Limiter (2026-10-31)

Effects group. Chosen with the owner: Compressor first, Limiter as its own node; look-ahead over the whole file; Peak/RMS, sidechain, Auto Makeup, Hold and Hysteresis in pass 1.

- **Compressor** is compressor, expander and gate in one (Mode). The gain is computed over the whole file, so **Attack is true look-ahead** (the gain starts before the signal and arrives on it, nothing is delayed). Attack and Release are the time for a change to settle to 90%. In expander and gate modes the roles mirror those of a hardware gate: Attack is how early it opens, Release how it closes. `sidechain` drives the detector when wired. **Auto Makeup** matches whole-file integrated loudness to the input's. No feedback topology; **not causal**, so not allowed inside a Feedback loop.
- **Limiter** solves the whole file for the **pointwise-minimum** reduction curve that keeps every true peak at or under the Ceiling and moves no faster than Look-ahead and Release allow. It is the exact least solution of both constraints, found by a backwards and a forwards recursion. A 0.5 ms smoothing rounds each peak's corner and never drops under what is needed. True peaks are measured by band-limited oversampling (1 to 32×, the filter of the distortion nodes), so **the ceiling holds exactly at the chosen Oversampling factor**; measured at a higher factor than it was solved at, it can sit a few hundredths of a dB over. The curve is linked across channels.

## D-058 — Frequency Shifter: single-sideband, whole-file Hilbert, exact phase (2026-10-31)

Effects group. The Hilbert transform is a linear-phase FIR (4,097, 32,769 or 262,145 taps; default 32,769) run by FFT in independent blocks across the cores and centred so it lines up with the input. The shift's phase is checkpointed every 1,024 frames, so a modulated Shift is a true frequency modulation and any chunk size gives the same bits. `out` is the signed shift mixed with the dry signal; `up` and `down` are optional pure sidebands at +|Shift| and −|Shift|. The response falls to zero at DC and Nyquist, with transitions a few hertz wide at the default length. **Not causal.**

## D-057 — Time nodes own their tails; whole-file analysis nodes (2026-10-31)

Agreed with the owner while adding the Time and Modulation nodes:

- **Each of Delay, Convolver and Reverb owns its tail.** They don't share a tail response, because the tail is what gives each its flavour. Delay and Reverb use the length rule `.extendedInput("in", bySeconds: "tail")` with a fade over the last stretch of the tail; the Convolver has its own rule, `.convolved(in, ir:)`, length input + impulse − 1 (shared with the compiler through `ConvolverPlan`, so the compiler and the renderer agree).
- **Reverb** is a Householder feedback delay network of 8 to 256 lines (default 64), indexed by absolute frame so chunks need nothing but the buffers. Decay is the time to fall 60 dB and is exact; loudness is held within about −1.6…+2.8 dB across Decay, Damping and Size so Mix behaves the same everywhere. Early reflections, modulation, low/high decay and freeze are later passes.
- **Delay** is causal (listed for Feedback). **Convolver, Reverb, Utility's normalize, Transient Detector, Feature Follower, Compressor, Limiter, Frequency Shifter and OTFT Compressor are not causal.**
- **Whole-file analysis pattern:** the first `process` call analyses the file (a `prepared` flag), across the cores where the work is independent, and memory is checked first with `NodeMemory.require`. Every chunk after that is a stateless lookup, so output is identical at any chunk size and core count. Nodes added this way: Transient Detector (onsets with strongest-first Min Gap and back-tracking), Feature Follower (eight features, auto or manual range, zero-phase smoothing), Utility (DC and normalize), Convolver, Compressor, Limiter, Frequency Shifter, OTFT.

## D-056 — Switch selects between inputs; saved Switches keep their fan-out (2026-10-30)

The Switch was one input fanned to N outputs, which a node with N outputs already does for free. The owner wanted the opposite: several inputs, one output, switching between the inputs. Agreed:

- **The Switch flips in place.** `stepSwitch` now has inputs `in1…inN` (**Inputs**, 2–8) and one `out`. Advance, Reset, Order (forward, ping-pong, random, pattern), Pattern, Crossfade (modulatable) and Seed are unchanged and step over the inputs. It reuses the same step engine and the same equal-power crossfade, and sums each input times its gain (`mixSwitchInputs`). There is no direct Select control.
- **Length and channels.** The output is as long as the longest wired input and as wide as the widest. A shorter input is silent past its end; a mono input feeds every channel, as in the Mixer. An unwired input is a silent step.
- **Saved sound never changes ([D-019](#d-019--saved-sound-never-changes-the-bake-node-2026-10-10)).** Schema 10 migrates every saved Switch, including those inside embedded custom-node definitions, to a hidden `stepSwitchFanOut` kind. That kind keeps the old pins, wires, DSP and card picture. Node and pin IDs don't change, so no wire moves. The fan-out kind is out of the Add Node menu and is still listed as causal for Feedback. New Switches are the new kind.
- **Proof.** `SwitchGoldenTests` pinned the fan-out Switch's bits before any code changed and passes against the legacy kind, in any chunk size. `SwitchMixTests` covers the new node.

## D-055 — Spectral Resynthesis can run its oscillator bank on the GPU, opt-in (2026-10-30)

Following [D-024](#d-024--close-the-loop-when-rebuilding-a-signal-oversample-on-the-gpu-2026-10-23): Metal has no doubles, so the GPU path can't be bit-identical to the CPU's.

- **Engine is a per-node choice, default CPU.** Saved patches and new nodes render the recorded CPU bits. GPU is chosen explicitly.
- **Partials reach 16,384**, so the bank is worth putting on the GPU.
- **Parity, not equality.** GPU output must be within −90 dB peak error of the CPU's. The GPU gives the same bits at any chunk size and any core count.
- **Where the work splits.** The per-hop, per-active-slot parameters are computed on the CPU in double (phase in turns, frequency as hi/lo floats). One GPU thread per output sample sums the partials in slot order. The noise and mix stay on the CPU.

## D-054 — Vocoder and Spectral Resynthesis use every core, bit-identically (2026-10-30)

Both nodes now spread their analysis and render across the cores, under the same rule as the other multicore nodes. Stateless work (the STFT, band levels, the render) is split by frame range. Stateful work is split by channel. Because the split only changes who computes which disjoint output, **the output is identical at any core count and any chunk size**, and identical to the earlier single-core bits. Golden hashes were recorded on the owner's Mac before the change. Tests re-render at 1, 2 and 8 workers and at several chunk sizes and compare to the recorded hashes.


## D-026 — LFO Over Length; short modulation is flagged (2026-10-26)

From the owner's first wavetable patch: an LFO on a Filters cutoff after a Single Cycle "didn't work". Rate seemed to do nothing, and an Envelope from a Clock was "super fast". Both nodes were correct. A control source is as long as what it feeds ([D-005](#d-005--modulation-is-offline-sample-rate-control-buffers-2026-10-09)), and that was one 2048-frame cycle, 43 ms. Agreed with the owner:

- **LFO Sync › Over Length:** a third Sync option with a **Cycles** control (0.25–256, modulatable). The LFO runs exactly that many cycles across its whole length, however long it is. It reuses the kernel unchanged, with Cycles as the rate and the length in frames as the step. `overLength` is appended to the options, so saved Free and Clock values keep their index, and Free and Clock render bit-identically.
- **Short modulation is flagged:** a modulation source whose output is under 100 ms shows "Runs only 43 ms" in amber, with a hint (Over Length, or more Cycles on the Single Cycle). Lengths under a second now read in ms; before, a 43 ms cycle showed as "0.0 s".
- How to use it: for a table that evolves over its frames, give Single Cycle as many Cycles as the Factory has Frames, so the chain before the Factory spans the whole table.

## D-025 — Wave 2 opened to contributors with scoped infrastructure (2026-10-24)

The owner asked for the five remaining owner specs (Macro, Wavetable Generation, Fractal Filter, Feedback Group, Custom Nodes) to be made buildable by Alter while Claude is out of usage. Claude wrote full specs ([open-node specs §8–§12](./wiki/guides/open-node-specs.md#wave-2--opened-2026-10-24-owner--alter)). Agreed shape, each the owner's to overrule:

- **Scoped infrastructure.** For these specs only, a contributor may change the files listed under *Infrastructure (allowed)*. The change goes in a separate `infra:` commit with its own tests, which the owner reviews before the node commit. Everything else in the infrastructure rule stands.
- **Macro needs no infrastructure.** One output already fans out to many pins. `followsConsumers` spans every consumer of every output, and the Page 2 trim on Value is the owner's `mod_in` and Modulation Trim. Up to 8 outputs each carry their own depth, curve and min/max. It replaces "Macro Input".
- **Wavetable:** a new length rule `generated(frameSize:count:)` for sources with no input. Bake gains an optional `clm ` chunk (Wavetable Frames, default off, so no migration). The harmonic editor is a typed Partials list.
- **Fractal Filter on Metal** for the recursive mask, with FFT and inverse on the CPU `Stft.h` until the shared GPU STFT exists, plus a CPU reference and a parity test (Metal stays a peer engine, D-011/D-012). The owner kernel gains a floor, normalisation and a clamp so 16 generations stay bounded, on a log-frequency axis.
- **Feedback without nested documents.** A Feedback node's `return` pin is the only wire that may close a cycle. The scheduler skips it, and the engine renders the loop region in lockstep blocks no longer than the delay. That's exact because processors are chunk-invariant, as long as every region node is causal (an explicit list, proven by test). Tail length is fixed up front and replaces Decay Cutoff. The group box is drawn around the region.
- **Custom Nodes flatten first.** Definitions are embedded in the document (schema 5). Instances flatten into ordinary nodes with deterministic hashed IDs before validation, so the engine never sees them. Audio I/O goes through explicit Custom Input/Output nodes, and Macros auto-publish. Nesting is not in v1. They're built in three phases: format and flattener, canvas grouping, `.bakenode` files.

## D-024 — Close the loop when rebuilding a signal; oversample on the GPU (2026-10-23)

From the owner's first listen to roadmap #34 (Residual Explosion "very static when pushed"; Derivative Distortion "either VERY on or not on" and close to bottoming out a subwoofer even with Low Cut on):

- **Supersedes D-023's mean-blocker rule.** Rebuilding a waveform by integrating a shaped derivative *open-loop* is ill-conditioned: every shaping error is integrated, and curvature errors twice. Measured on a drum loop, Curve Drive 18 dB gave 50× the input's sub energy with peaks of 26, and Low Cut at 200 Hz still left 3× the input's peak. A mean blocker only fixes the steady state. Derivative Distortion is now a **closed loop**: the output chases the input, each step's slope is the remaining distance soft-limited, and the slope changes no faster than the curvature limit, braking relative to the input's own motion. With the shapers off it is the input exactly, and errors can't accumulate. Low Cut was removed.
- **Ranges follow the physics.** Honest slew limiting is gentler than the open-loop artefact, so Slope Drive reaches 72 dB (onset about 5 Hz) for the dramatic end. Curve Drive stops at 48 dB, because below a ~78 Hz curvature onset an acceleration-limited follower can't turn with a kick and rings in the sub. Regression tests check sub energy on drums and a saw chord at every drive, and that 6 dB knob steps never move the level by more than 6 dB.
- **GPU nodes oversample with the CPU's filter.** Residual Explosion's static was mostly aliasing (91–96% of the residual inharmonic at Severity 0.6), so it gained Oversampling (default 8×). The node runs `renderOversampled`'s algorithm on Metal in two passes: interpolate and shape each upsampled sample, then filter, decimate and mix. `BakeGPU/OversamplingFilter` ports `designTaps`, and a parity test keeps the two within 1e-7. The noise at low Severity is the residual itself and stays.

## D-023 — Stateful oversampling; rebuilt signals block their mean (2026-10-23)

From building Derivative Distortion and Residual Explosion (roadmap #34, [design](./plans/2026-10-21-distortion-family-design.md)):

- **Shapers with memory use `renderOversampledStateful`** (`BakeDSP/Oversampling.h`). The stateless `renderOversampled` recomputes about 32 upsampled samples on each side of a chunk edge, which is harmless for a memoryless curve but would run an integrator or filter twice. The stateful sibling sends every upsampled sample through the shaper exactly once, in order. It carries the decimator's history between chunks and keeps zero latency, because the whole input is already there. Chunks must arrive in order from frame 0, as the engine runs them. The stateless path and every shipped node's sound are unchanged.
- **Rebuilding by integration needs a mean blocker.** If a signal is rebuilt from a shaped derivative and the shaping is asymmetric (different rising and falling limits, or audio whose rises and falls differ), the shaped derivative has a mean. A leaky integrator turns it into `mean / (1 − leak)` of DC, measured at about 16 on a sine. Such nodes put a DC blocker on the shaped derivative before integrating.
- **GPU nodes take modulation as a per-frame table.** A stateless GPU kernel reads its settings from a small shared buffer. That's one entry when nothing is modulated, so knob values stay exact, and one per frame of a 4096-frame sub-chunk when something is, filled on the CPU from `ParameterSignal`. dB-to-linear and other mappings happen on the CPU, and shaders avoid fast-math division (multiply by a precomputed inverse) and use `precise::` transcendentals, so a Swift reference matches within 1e-6.

## D-022 — Time-map engine, modulate everything, patches inside bakes (2026-10-18 → 10-20)

Agreed with the product owner while building the time effects and the requested upgrades:

- **One time-map engine** (`BakeDSP/TimeMap.h`) for every node that plays its input from another time: 4-point Hermite reads anywhere in the whole input (even ahead, since a step renders after its input is complete), jumps that crossfade equal-power and carry their own gain, and WSOLA grains for pitch-kept playback. Half Time, Beat Repeat, Looper, Stutter and Step FX use it ([design](./plans/2026-10-18-time-map-engine-and-half-time-design.md)). Time nodes have their own **Time** group in Add Node.
- **No project tempo, still** (confirms 2026-10-15): Beat Repeat and Step FX carry their own Tempo, and any of them can follow Clock bangs instead.
- **New length rule `looped`**: the Looper's output grows by its extra passes, computed by `LooperPlan` in BakeGraph so compiler and kernel agree. Length parameters stay unmodulatable.
- **Modulate everything** (owner: resampling wants variation). New nodes make every sound-shaping control a modulation target, choices included (by option index, enums in catalog order). Older nodes were brought up to the rule on 2026-10-20 ([design](./plans/2026-10-20-modulate-more-design.md)), including the Resonator on Metal. Structural controls (pin counts, FFT sizes, bands, slopes, seeds, oversampling) stay fixed.
- **Unmodulated means bit-identical.** Kernels read former fixed values through `modulatedOr` / `choiceAt`, so a saved patch renders the same bits; golden fingerprint tests (`ModulationGoldenTests`, the Resynthesis fingerprint) guard it. This extends [D-019](#d-019--saved-sound-never-changes-the-bake-node-2026-10-10) without a schema bump.
- **Exact values.** Any control's value can be typed; `integer:` parameters land on whole numbers; `taper:` reshapes a slider without changing what is stored.
- **Modulation is visible.** A modulated control shows a lane: the reachable band before a bake, the swept range and a replaying dot after one (computed the way `ParameterSignal` does).
- **Baked files carry their patch** ([design](./plans/2026-10-19-workflow-in-baked-files-design.md)): each WAV gets a `bake` RIFF chunk with the whole project and the Bake node's ID; dropping it on the empty canvas opens the patch in a new window, and plain audio dropped there becomes an Audio node. On by default; Settings can turn it off.
- **Settings** (BAKE › Settings, ⌘,): output device for previews, animated card pictures, embedding patches, and the default Bake folder for new documents. Stored in UserDefaults (`AppPreferences`), never in documents, so a setting can't change a document's sound.

## D-021 — Repeated pins and per-output shapes; contributions fixed at merge (2026-10-11)

Built in M5d ([M5d plan](./plans/2026-10-10-m5d-pins-and-shapes.md)); product owner acceptance in progress:

- **Repeated pins** `<prefix>1…N` (IDs saved in documents). A count comes from a choice setting (Channel Splitter/Merger) or **grows as you wire** — one spare past the highest wired pin, kept in a `role: .hidden` parameter by the editing operations (Mixer, 2…16). Wires to pins that vanish are dropped in the same edit (undo restores them). Pins get readable labels (In 1, L/R, Out 3).
- **Per-output shapes**: frames stay per node; each output pin is `.node` or `.mono`; `.longestInput` length rule; `ChannelRule` (`.parameter`, `.fixed`); `needsAnyInput`. Resolver and planner key output shapes by pin. Existing nodes resolve exactly as before (regression check byte-identical).
- **`AudioInput`** reads inputs shorter or narrower than their node (0 past the end / for missing channels; `spread` feeds mono to every channel).
- **Bake files with more than two channels** now get a discrete, in-order channel layout — AVFAudio returns no format without one, so 3+ channel bakes had always failed.
- **Out of scope, recorded:** Chopper breakout (slice sizes come from analysis), Mixer per-input gain/crossfade (parameters that repeat with pins), Macro Input (several control outputs with their own consumers).
- **Contributions, wave 2:** with the product owner's go-ahead to bring finished effects in quickly, Claude applied the reviewed fixes at merge (Envelope timing, Flanger clamp, Chorus Detune, Phaser feedback + own Rate/Depth, Wavefolder Stages, Gain/VCA polarity + `ControlInput`) — each with a test that failed first. Contributors' reports must paste actual test runs (Envelope's report said passing; its known-answer test failed).

## D-020 — Preview node, waveforms, LFO drawing (2026-10-10)

Built in M5c ([M5c plan](./plans/2026-10-10-m5c-preview-and-waveforms.md)), accepted by the product owner:

- **Preview is an output, like Bake.** Stored kind `preview`; `NodeKind.isOutput` covers both, so the scheduler, engine and session treat outputs generically. **Bake All leaves previews out** (`withoutPreviews`); previewing or baking one node keeps only that output (`keepingOnlyOutput`).
- **Previews are scratch files.** Each renders its whole path into a per-session temporary folder (`BakeSession.previewFolder`) as `preview-<node id>.wav`, always replacing; no folder or versions to manage, and it works with no Bake folder set. **Play always re-renders**, so a preview can't be stale after a knob change (renders run ~25× real time).
- **Playback lives outside the cards.** The session ends a preview in `.previewReady`; the app hands the file to `PreviewPlayer`, which plays one preview at a time (starting another stops the first).
- **Waveforms are a value type.** `WaveformPeaks` (BakeGraph, 160 peaks of the loudest absolute sample per slice, 0…1) is read off the main actor by `WaveformReader` (BakeRender, 64k-frame chunks) and drawn by `WaveformView` (BakeCanvas). Audio cards show their source; Preview cards their last render.
- **The LFO card draws what bakes.** `LFOShape` uses the kernel's formulas, including sample & hold's seeded LCG step per cycle, and is tested against known kernel values.

## D-019 — Saved sound never changes; the Bake node (2026-10-10)

Built in M5b ([M5b plan](./plans/2026-10-10-m5b-bake-node.md)):

- **Explicit parameters + frozen defaults.** New nodes store every parameter value (`NodeCatalog.defaultParameters`), so changing a default later can't change a saved document. Documents from before that (schema 1) get the *old* defaults written in on open by `ProjectMigration.frozenDefaults` (Distortion drive 12 dB, Resonator Mix 1). **Rule for every future default change or new sound-affecting parameter, including contributors' nodes:** add a frozen-default entry for documents up to the current schema, and bump the schema. Verified on the product owner's own document: it re-bakes byte-identical (SHA-256 `38e5baad…`), kept as an opt-in regression test.
- **The rule protects sound, not file names.** "If the File Exists" (Save a New Version / Replace It) defaults to new versions for *every* document, old ones included — deliberately no frozen default, because the product owner was already keeping takes by hand.
- **Bake node conventions.** The kind stays `print` (saved in documents); only the title is "Bake". Each Bake node has its own folder (`Node.outputFolder`, nil = the project's default folder), a File Name on Page 1 (stored as `prefix`, saved as you type), and a Bake button that bakes only its path (`ProjectFile.keepingOnlyBake`). ⌘B and the toolbar button are **Bake All**. Names never come from processing order: the first node keeps `<name>.wav`, clashes and re-bakes take `-2`, `-3`, … (the old `-1/-2` by plan order could attach a number to the wrong branch). A missing folder is reported on the Bake node that needs it.
- **One file picker per window.** SwiftUI on macOS ignores a `fileImporter` nested inside another, so cards never present pickers: they ask through `NodeActions` (`chooseFolder`, `chooseAudio`) and the window presents its single picker. The pick target is stored apart from `isPresented`, which SwiftUI clears before the completion handler runs. Covered by a UI test that fails on the old code.
- **Output-length previews** on every card come from the compiler's own length rules (`GraphCompiler.previewShapes`), labelled "Length" (audio length, not bake time), amber at ≥ 10 minutes.
- **Debug DSP at `-O2`.** BakeDSP compiles optimised in Debug too; the regression check shows it doesn't change output bytes.
- **`BakeDSP.h` umbrella header.** Every kernel header is listed there. With an umbrella *directory*, a new header didn't invalidate Xcode's or SwiftPM's cached module, so new nodes were invisible to Swift until the cache was cleared.
- **`ControlInput`** for control input pins: a source may be shorter than the node (audio may drive a control input), so pins are read through `valueAt` (last value holds, non-finite reads 0, unwired default). Control nodes always use `followsConsumers`.

## D-018 — Bake loop conventions (2026-10-10)

Built in M5a ([M5a plan](./plans/2026-10-10-m5a-bake-loop.md)):

- **`BakeSession` package target** glues document and engine: resolves files, compiles, renders off the main actor (`@concurrent`), reports progress, cancels, and maps every failure to problems. The app hosts only the toolbar, status strip and pickers.
- **C++ interop reaches the app.** Any module that imports `BakeRender` must enable C++ interop (verified: a non-interop client fails parsing BakeDSP's headers as C, even via `internal import`). So `BakeSession`, the BAKE app and BAKETests set it (`SWIFT_OBJC_INTEROP_MODE = objcxx`); `BakeGraph` and `BakeCanvas` stay interop-free.
- **File access behind `FileAccess`:** app-scoped security-scoped bookmarks in the app (audio read-only, Print folder read/write), plain bookmarks in tests. The old `com.apple.security.files.bookmarks.app-scope` entitlement no longer exists in the SDK; a sandboxed round-trip test proves bookmarks work without it.
- **Resolution:** bookmark first (follows moves), then the last known path. Moved or stale references are re-created and written back into the document after the bake (one undo step). Unresolvable files are simply left out — the compiler reports them only if a scheduled node needs them, so a stray Audio node can't block a bake. Every started security scope is released when the bake ends.
- **Problems in plain language:** `GraphIssues` (in `BakeGraph`) maps compile errors to messages on nodes, pins, or the project; `BakeSession` maps render errors the same way. Cards show a red dot, border, message (below the pins) and pin ring; the status strip summarises. Problems clear when the graph changes — not when a bake writes refreshed bookmarks back.
- **Determinism holds end to end:** an automated test and the product owner's acceptance both show save → reopen → re-bake byte-identical.

## D-017 — Canvas conventions (2026-10-10)

Built in M4 ([M4 plan](./plans/2026-10-10-m4-canvas-ui.md)):

- **`BakeCanvas` package target** (SwiftUI, depends only on `BakeGraph`) holds the canvas: tested pure geometry (`Viewport`, `NodeLayout`, `WireCurve`, `CanvasHitTest`), the `@Observable` `CanvasModel`, and the views. The app only hosts `WorkspaceView` and `CanvasCommands`.
- **Editing operations live in `BakeGraph`** (`ProjectFile.addNode/connect/setModulated/…`) and mirror the compiler's structure rules, so a hand-built graph never fails structural validation. `checkConnection` reports why a wire is refused (`ConnectionRejection`).
- **Undo: `FileDocument`, one write per gesture.** The SwiftUI `Document` protocol needs macOS 27, so BAKE keeps `FileDocument`, whose binding gives automatic undo — one step per document write (verified by UI tests; no manual `UndoManager` needed). Node, slider, trim and wire drags keep in-progress state in `CanvasModel` and write once on release; `Binding<ProjectFile>.edit` skips writes that change nothing. Revisit when the floor moves to macOS 27.
- **Pins never move.** Cards have a fixed header and fixed 24 pt port rows (inputs left, then spawned `mod.*` pins; outputs right) above the body; only the body flips between Page 1 and Page 2. Pin anchors come from `NodeLayout` constants, not layout preferences.
- **Wiring:** drag from any pin (outputs look for inputs, free inputs look for outputs); valid targets are computed once at drag start and highlight live; dragging a wired input picks up that wire's end (drop elsewhere to move it, on empty space to disconnect, back where it was for no change).
- **Page 2** holds the modulation checklist, then the node's settings. Which face shows is UI state, not saved.
- **Pan/zoom:** drag empty canvas or two-finger scroll to pan (AppKit local scroll monitor — SwiftUI has no scroll-wheel gesture on macOS); pinch, ⌘-scroll, ⌘= / ⌘− / ⌘0 to zoom (0.25–3×). Cards are `.equatable()` on content, not position, so panning doesn't re-render them.
- **Performance (measured):** 100-node stress graph, Debug build, `-bakeBenchmark` pan/zoom sweep: 0 hitches, ~62 fps (display max). UI-test-driven panning is not a valid benchmark — XCTest's accessibility queries over 100 cards took 78% of the main thread; a large graph's accessibility tree is an M6 item.

## D-016 — Stretch: Signalsmith integration and a pitch-accuracy patch (2026-10-10)

Built in M3c ([M3c plan](./plans/2026-10-09-m3c-stretch.md)):

- **Vendored, pinned.** Signalsmith Stretch `a670068` and Signalsmith Linear `146b26f` (both MIT) live under `BakeDSP/Vendor/` — outside the public `include/`, so Swift never imports the templates. Only `signalsmith-stretch.h`, `stft.h`, `fft.h` are vendored; Linear's `platform/` SIMD-dispatch sources don't build in SwiftPM and aren't needed. Recorded in `THIRD_PARTY_NOTICES.md`.
- **Opaque session handle.** The stretcher owns heap memory, so it is the one C++ object that is not a plain struct: Swift holds an opaque `StretchSession*` (create / render-until / destroy) and frees it in `deinit`. The session copies the per-channel pointer arrays (not the audio).
- **Deterministic.** Always the seeded constructor (fixed seed): the default seeds from `std::random_device`, and the library randomises phases above a 2× stretch.
- **Chunk-invariant.** The session replays the library's own `exact()` sequence — `outputSeek` prime, `process` in fixed 1,024-frame output blocks on absolute positions, `flush` at the end — reading the whole input through a silence-padded view. Pitch (`pitchSemitones` + `pitchCents/100`) is read at each block's first frame. FFT size → `configure(channels, fft, fft/4)`.
- **Pitch-accuracy patch.** Measured on sines across 110 Hz–2.5 kHz and ±12 st, upstream pitch-shifting was off by a mean of 3.2 and up to 17.7 cents at its default block size (up to 50 cents at small FFTs). Cause: output bins read the input at fractional bins, linearly interpolating per-bin phase advances whose reference rotations differ by 90° at 4× overlap. BAKE's patch (marked `BAKE patch` in the header) phase-aligns both neighbours to the fractional bin before blending: mean 0.6 / worst 3.9 cents. Pure time-stretch is unchanged (fractional offset is 0). Residual error concentrates on octave-down shifts of low notes. Candidate for an upstream contribution.
- **Measured (NFR-3).** Full v1 chain on 10 minutes of 48 kHz stereo, stretched ×1.5: 141 s in a release build, 1.6 GB peak RSS.

## D-015 — Modulation and CPU kernel conventions (2026-10-09)

Built in M3b ([M3b plan](./plans/2026-10-09-m3b-modulation-cpu-kernels.md)):

- **Modulation scales.** Linear `clamp(base + trim·mod·(max−min))` by default; **exponential** `clamp(base·(max/min)^(trim·mod))` for frequencies (Filters cutoff, LFO rate), so modulation moves in octaves. Past the end of a modulation signal its last value holds.
- **Trims** live on the node (`modulationTrims`, −1…+1, missing = +1) and travel on each `RenderStep`. Files saved before trims still open.
- **`ParameterSignal`** (C++) carries knob value, range, trim, scale, and a borrowed pointer into the pool; every kernel asks it for the value at an absolute frame.
- **C++ kernel state is plain structs** passed by pointer to free functions. Nothing that owns memory crosses the Swift boundary, so implicit Swift copies can't double-free — this replaces the earlier "import owners as non-copyable" rule for kernels.
- **LFO:** sine/triangle/saw/square start at 0 (square at +1) and rise; S&H draws from a seeded LCG at each cycle wrap; phase/seed carried.
- **Filters:** RBJ cookbook LP/HP/BP (0 dB peak)/Notch, 1/2/4/8 identical sections for 12–96 dB/oct, TDF-II in double; modulated coefficients update every 32 frames on absolute boundaries; drive blends `tanh` in by `drive/24 dB`.
- **Distortion:** soft `c·tanh(g·x/c)`, hard `clamp(g·x, ±c)`, mix after. Oversampling 1–32× via centered Kaiser-windowed sinc (β 8, 64 taps per phase, cutoff 0.84 × Nyquist) up and down — zero latency, stateless over an input window (±64 frames), so chunking can't change output. No DC blocker: the curves are symmetric.

## D-014 — Resonator algorithm and GPU design (2026-10-09)

Built in M3a ([M3a plan](./plans/2026-10-09-m3a-resonator-metal.md), [GPU engine](./wiki/architecture/gpu-compute.md#resonator)):

- **Comb delay lines** (chosen by the product owner), one per (channel, band). Band n rings at `fₙ = f₀ · n · √(1 + B·n²)`, `f₀ = root · 2^(fine/1200)`, `B = inharmonicity × 0.001`. Bands above 0.45 × sample rate are silent.
- **Loop:** linear-interpolated fractional delay → one-pole low-pass (`damping`) → × per-trip feedback `g = 10^(−3·delay/(decay·rate))` (60 dB over `decay`) → **DC blocker** (pole 0.9995, ≈ 4 Hz) → soft-clip blend (`saturation`) → `y = x + feedback`.
- **Why the DC blocker:** a feedback comb resonates at 0 Hz as well as its pitch; without it, summed bands built a large decaying offset (caught by tests during M3a).
- **Output:** sum of band outputs × 1/active bands; length = input (tail cut — a tail option is future work).
- **GPU:** two passes per 4,096-frame sub-chunk — per-(channel, band) rows, then per-(frame, channel) sum; delay lines, write heads, and loop filter state persist across chunks, so chunking is bit-exact. A CPU reference in the tests checks the kernel within 1e-3.
- Resonator parameters are **not modulatable** yet. `StepProcessor.process` is `async` so GPU steps await their command buffers.

## D-013 — Render engine conventions (2026-10-09)

Settled while building M2 ([M2 plan](./plans/2026-10-09-m2-headless-render.md), [Render engine](./wiki/architecture/render-engine.md)):

- **Shared pool:** each planned slot is a `.storageModeShared` `MTLBuffer`; CPU kernels use `contents()` pointers, GPU kernels the buffer itself. Layout is planar (channel `c` at floats `[c × frames, (c+1) × frames)`).
- **One GPU context per app run:** pipelines compile once; GPU completion is awaited with a continuation, never by blocking a thread.
- **Execution:** node by node, each step in fixed-size chunks; progress, `Task.yield()`, and cancellation checks between chunks.
- **All-or-nothing output:** Print nodes stream into hidden `.…partial.wav` files beside the destination; they are moved into place only after every step succeeds and deleted on any error or cancel.
- **Print naming:** `<prefix>.wav` for one Print node, `<prefix>-<n>.wav` in plan order for several; `/ : \` → `_`; empty → `bake`.
- **Audio sources** are read whole (in a loop — a single `AVAudioFile.read(into:)` can return a partial buffer) and resampled with `AVAudioConverter`: `sinc` → Mastering / max quality, `hermite` → Normal / high, `linear` → Normal / min. Quality is set with `AVAudioQuality` raw values.
- Kinds without renderers yet and modulation inputs are rejected before any buffer or file is created, until M3.

## D-012 — v1 includes a GPU node: Resonator (2026-10-09)

Amends [D-003](#d-003--v1-is-a-thin-vertical-slice-2026-10-09). The v1 slice exists to prove every layer end to end, so it must include a Metal node. v1 nodes: **Audio, Stretch, Filters, Distortion, Resonator, Print, LFO**. Resonator was chosen because it is self-contained (audio in → audio out), verifiable against a CPU reference, and exercises chunked processing with carried feedback state. Two GPU nodes named by the product owner — **OTFT Compressor** and **Spectral Painting & Erasing** — are added to the catalog as placeholders; parameters get specified when their wave arrives. Chosen by the product owner.

## D-011 — Metal is a core execution layer, not an add-on (2026-10-09)

**Supersedes [D-004](#d-004--gpu-is-optional-per-node-v1-is-cpu-only-2026-10-09) and [D-008](#d-008--metal-lives-in-a-bakegpu-package-target-added-when-needed-2026-10-09).** BAKE's DSP runs on two peer engines from the foundation up:

- **Metal (GPU engine)** — high-density parallel and matrix math: whenever a node runs hundreds or thousands of operations concurrently across a file. Resonator (64–1024 parallel comb/physical-model lines), Spectral Resynthesis (up to 1024 partials + stochastic noise), OTFT Compressor (per-bin envelope followers and dual-threshold gain over 512/1024/2048 STFT bins), Spectral Painting & Erasing (2D mask textures on STFT matrices), and other STFT-domain work.
- **C++ (CPU engine)** — sequential time-domain DSP where parallelism doesn't pay: Signalsmith Stretch, filters, distortion, offline Audio Unit hosting.
- **Swift (control plane)** — canvas, graph compiler, scheduling, and orchestration of both engines.

Consequences:

1. **One shared memory pool.** Every render buffer is an `MTLBuffer` with `.storageModeShared` from the first render engine (M2), so Swift, C++, and Metal read and write the same Apple Silicon unified memory with no copies.
2. **`BakeGPU` exists from M2**, proven by a Swift → Metal test on the shared pool, the way M0 proved Swift → C++.
3. The kernel correctness rules (bounds-checked threads, one writer per output, chunking long files) stay — they are how Metal kernels are written correctly, not reasons to avoid Metal.
4. Development machines need Xcode's **Metal Toolchain** component (`xcodebuild -downloadComponent MetalToolchain`); since Xcode 26 it is a separate download.

**Why:** the original architecture always treated Metal as one of three equal tiers; D-004/D-008 wrongly demoted it after bugs were found in the archived kernels. Decided by the product owner.

## D-010 — Graph core conventions (2026-10-09)

Settled while building M1 ([M1 plan](./plans/2026-10-09-m1-graph-core.md)):

- **Pin IDs** are strings: `in`, `out`, and `mod.<parameter>` for pins spawned from Page 2.
- **Audio crop** is stored as 0–1 fractions of the source file, so crops survive sample-rate conversion and relinking.
- **Control generators** (LFO, …) span the longest *output* of the nodes they feed — an LFO on a ×2 Stretch covers the stretched result.
- **The compiler is pure**: callers pass `AssetInfo` (frames, channels, rate) per asset; the compiler never reads files.
- **Errors are collected per stage** (structure → scheduling → lengths) so the canvas can highlight every problem at once. A cycle error lists the loop and everything downstream of it.
- **Deferred to wave 2:** step fingerprints (incremental re-bake) and per-node `kindVersion`.
- **`schemaVersion` stays 1**: M1 fields are additive and decode with defaults, so M0 files still open.

## D-009 — Sandbox file access becomes read/write (2026-10-09)

The Xcode target's user-selected file access changes from read-only to read/write so Print can write to user-chosen folders under the sandbox. Done as the first setup task of the roadmap. Approved by the product owner.

## D-008 — Metal lives in a `BakeGPU` package target, added when needed (2026-10-09)

> **Superseded by [D-011](#d-011--metal-is-a-core-execution-layer-not-an-add-on-2026-10-09).** `BakeGPU` exists from M2, not the synthesis wave.

`.metal` kernels and their Swift host live in a `BakeGPU` target inside the `BakeCore` package; the package's compiled shader library is loaded from the target's bundle. `BakeRender` chooses CPU (`BakeDSP`) or GPU (`BakeGPU`) per node. The target is created in the synthesis wave, preceded by a throwaway CPU-vs-GPU resonator benchmark spike. Follows [D-004](#d-004--gpu-is-optional-per-node-v1-is-cpu-only-2026-10-09).

## D-007 — One Chopper node with modes; utility nodes for routing (2026-10-09)

Chopper and Audio Chopper merge into a single **Chopper** with Transient and Grid modes and an optional per-slice breakout. Routing is explicit through utility nodes: **Mixer** (sum), **Gain/VCA** (multiply; VCA or ring mod), **Channel Splitter/Merger** (channel breakout). An input pin takes one wire; outputs fan out freely. Chosen by the product owner.

## D-006 — Code samples live in Xcode, not in docs (2026-10-09)

Docs describe contracts, invariants, and rules. Implementation code lives only in the Xcode project. **Why:** the archived blueprints carried code that didn't compile on macOS and drifted between documents ([archived blueprint](./archive/architecture-blueprint.md), [archived strategy](./archive/system-integration-strategy.md)).

## D-005 — Modulation is offline, sample-rate control buffers (2026-10-09)

Control-plane nodes (LFO, Envelope, Math, …) render a full-length `Float` control buffer at the project sample rate. A spawned modulation pin reads that buffer, scaled by its trim. No real-time evaluation anywhere. Proposed during doc cleanup and approved with structure option A.

## D-004 — GPU is optional per node; v1 is CPU-only (2026-10-09)

> **Superseded by [D-011](#d-011--metal-is-a-core-execution-layer-not-an-add-on-2026-10-09) and [D-012](#d-012--v1-includes-a-gpu-node-resonator-2026-10-09).** Metal is a core layer and v1 includes the Resonator. The 7.4 GB figure below remains a valid reason to chunk long files.

v1 runs entirely on the CPU (C++ + Accelerate). Metal is introduced for Resonator and Spectral Resynthesis, with chunked processing for long files. **Why:** serial feedback filters gain little from GPU parallelism, and the archived resonator design needs ~7.4 GB of scratch for a 10-minute mono file (64 bands × 28.8 M samples × 4 bytes).

## D-003 — v1 is a thin vertical slice (2026-10-09)

> **Amended by [D-012](#d-012--v1-includes-a-gpu-node-resonator-2026-10-09):** Resonator joins the v1 node set.

v1 nodes: **Audio → Stretch → Filters → Distortion → Print**, plus **LFO** for modulation. All other catalog nodes ship in later waves. Chosen by the product owner.

## D-002 — Design as if sandboxed (2026-10-09)

Distribution (Mac App Store vs. Developer ID) is undecided. All designs assume the App Sandbox is on: security-scoped bookmarks for user files, container-relative scratch storage, out-of-process Audio Unit hosting. Chosen by the product owner.

## D-001 — BAKE is an offline audio RAW on macOS 26+ (2026-10-09)

BAKE is a node-based, non-real-time **Resampling Audio Workstation** for macOS **26.0+** on Apple Silicon. The earlier image-engine PRD is archived ([image-engine PRD](./archive/image-engine-prd.md)). Minimum OS matches the Xcode project's deployment target; newest SwiftUI / Observation / Metal APIs may be used without back-deployment shims. Chosen by the product owner.
