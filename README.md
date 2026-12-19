# BAKE

**NORMAL IS NOT ALLOWED**

**BAKE is an offline, node-based audio workstation for resampling on macOS.** Wire nodes into a patch, then bake it to a file. Nothing runs in real time, so every node can look at the whole sound, take as long as it needs, and use the GPU: whole-file analysis, look-ahead, heavy spectral work, batch processing of entire folders.Think of real-time audio like a stir-fry: you constantly watch it, taste-test it, and tweak it on the fly while trying not to burn the CPU. **BAKE is like a cake:** you meticulously wire your ingredients together, put it in the Metal GPU oven, and let it render something physically impossible to cook in real time.

- **75 nodes:** filters, distortion and dynamics; time effects (delay, reverb, granular, beat repeat, stutter, step FX, stretch); spectral nodes (vocoder, spectral resynthesis, fractal filter, OTFT compressor); wavetables for Serum and Vital; routing; and modulation (LFOs, envelopes, followers, clocks, logic).
- **Batch processing:** run a patch over a folder, slices of a long recording, or chunks caught at each trigger; sort, split, layer, average, scatter, conform to one tempo and key; one file per input.
- **Modulate anything:** almost every sound-shaping control takes a modulation signal.
- **Custom nodes:** save a group of nodes as your own node.
- **Deterministic:** the same patch and inputs always bake the same file, bit for bit.

The documentation, including a page for every node, is in the [wiki](../../wiki).

## Download

Get the signed, notarized app from [bake.bass-daddy.com](https://bake.bass-daddy.com): buy it on Gumroad to support development, or download the same build from [Releases](../../releases/latest). BAKE updates itself (Settings › Updates).

## Requirements

- macOS 26 or later on Apple Silicon
- Xcode 27 with the Metal Toolchain (Xcode › Settings › Components)

## Build and test

```sh
# The engine, compiler and tests (Swift package)
swift test --package-path BakeCore

# The app
xcodebuild -workspace BAKE_WORKSPACE.xcworkspace -scheme BAKE -destination 'platform=macOS' \
  -derivedDataPath /tmp/bake-dd build
```

Open `BAKE_WORKSPACE.xcworkspace` (not the project) in Xcode to run the app: the workspace brings in the local `BakeCore` package. The first build downloads [Sparkle](https://sparkle-project.org), the update framework, so it needs a network connection once. To sign it yourself, choose your own team in the BAKE target's Signing settings.

Releases are made by the maintainer with `scripts/release.sh` (it needs the project's signing and update keys).

## How it's built

| Part                           | What it does                                                      |
| ------------------------------ | ----------------------------------------------------------------- |
| `BakeCore/Sources/BakeGraph`   | The document model, node catalog, editing, and the graph compiler |
| `BakeCore/Sources/BakeDSP`     | C++20 DSP kernels                                                 |
| `BakeCore/Sources/BakeGPU`     | Metal compute kernels                                             |
| `BakeCore/Sources/BakeRender`  | The render engine: one processor per node kind                    |
| `BakeCore/Sources/BakeCanvas`  | The SwiftUI node editor                                           |
| `BakeCore/Sources/BakeSession` | Baking, previews, batches and file access                         |
| `BAKE/`                        | The app                                                           |

## License

BAKE is open source under the **MIT License** ([LICENSE](LICENSE)). You may use, copy, change, share and sell it, in open or closed products, as long as you keep the copyright and license notice. It comes with no warranty.

Copyright © 2026 Chris Connelly and BAKE contributors. Each contributor keeps the copyright in their own work.

- **Your work is yours.** Projects, rendered audio, wavetable exports and `.bakenode` files you make with BAKE belong to you. The license doesn't apply to them.
- **Signed builds.** Signed, ready-to-run builds of BAKE are sold by its author. Buying one supports development; building it yourself from this repository is always allowed.
- **The name.** The license covers the code, not the BAKE name or logo. If you distribute a modified version, please give it its own name and icon.
- **Earlier versions.** Code published before 2026-11-18 was released under GPLv3; those copies stay available under it. Everything from now on, including that code, is offered under MIT.
- **Third-party code** is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Only permissively licensed dependencies are used.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first. There is no CLA: you keep your copyright, your work is released under the same MIT License as the rest of BAKE, and you sign off each commit (`git commit -s`).

## FAQ

**Was this "vibe coded"?**  
**No.** Did I use an AI coding agent / assistant? **Absolutely.**

In 2026, if you are building ambitious, bare-metal tools like this—wiring up custom C++20 DSP, Metal compute shaders, unified memory buffers, and 256x oversampling without heavy third-party frameworks—and _not_ using an AI coding assistant as a force multiplier, you are insane.

You can’t "vibe code" phase-coherent spectral math or debug Metal synchronization hazards without knowing what you're doing under the hood, **and** I couldn't have built BAKE at this scale or speed without Claude in the passenger seat. I strongly believe in giving credit where credit is due, so I proudly rock the `Co-authored-by: Claude` attribution in my commits.

If certain purist communities or subreddits want to gatekeep open-source projects over that, so be it. BAKE is free, open source, and built for people who care about pushing audio math past normal limits—not arguing about how the keyboard got pressed.

**Why not ARA?**

ARA (Audio Random Access) is great for linear timeline pitch-correction like Melodyne, where a plugin reads a single audio clip inside a DAW track and writes it back in place. BAKE is built around non-linear, multi-input batch workflows: feeding entire folders of samples into one patch, slicing 10-minute "mud-pie" recordings into dozens of individual hits, conforming multiple files to a single key/tempo, and exporting .wt wavetables for Serum and Vital. Trying to cram whole-folder batch routing, multi-file outputs, and heavy Metal GPU compute pools inside a host DAW’s ARA sandbox creates massive host-specific bugs and artificial memory limits. Keeping BAKE standalone gives it full, unrestricted access to Apple Silicon’s unified memory and GPU without fighting DAW sandboxes.

**Are there any plans for a DAW-friendly (VST3 / AU) version?**

No—and that’s by design. Making a VST3 or AU version means obeying real-time audio buffer deadlines, which immediately breaks the #1 rule of BAKE: normal is not allowed. You simply cannot run a 16,000-band OTFT compressor, 256x oversampling, and heavy Metal GPU compute shaders inside a live 64-sample DAW mixer buffer without melting your CPU. Think of BAKE like a dedicated hardware sound-design lab sitting next to your DAW—you cook up your wildest resamples, slices, and Serum/Vital wavetables inside BAKE, and drag the finished files straight into your arrangement.
