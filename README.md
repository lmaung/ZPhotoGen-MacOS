# ZPhotoGen for macOS

A native macOS app for generating images locally on Apple Silicon GPUs using
[Z-Image-Turbo](https://huggingface.co/Tongyi-MAI/Z-Image-Turbo).

ZPhotoGen is a Swift application that links
[stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) as a
library and runs inference through its Metal backend. There is no Python, no
virtual environment, and no setup script. You install the app, point it at a
folder of models, and generate.

## Status

Early development. No application code yet — but the runtime is validated. On an
M5 Max, `stable-diffusion.cpp` built native arm64 with Metal generates a correct
1024x1024 Z-Image-Turbo image in **44.9 s** at 9 steps with a **11.18 GB** peak
memory footprint, using the Q8_0 diffusion model and the Q4_K_M Qwen3-4B encoder.

## Requirements

- Apple Silicon Mac with **32 GB or more** of unified memory.
- **macOS 26 or later.** This is a performance requirement, not a whim: the
  deployment target decides which Metal language version ggml compiles its
  shaders against, and the tensor API — the hardware matmul path — needs Metal 4
  from macOS 26. Building against an older target silently disables it and costs
  about 1.8x. See [Validation](#validation).

Machines below 32 GB are out of scope. There is no way around this: the usual
memory mitigation, CPU offload, does not work on Apple Silicon — see
[Validation](#validation).

## How models work

ZPhotoGen ships no weights. You download them once and point the app at the
folder that contains them.

Z-Image-Turbo needs three separate artifacts:

| Component | What it is | Approximate size |
|---|---|---|
| Diffusion model | Z-Image-Turbo transformer, quantized to GGUF | 2.6 GB (Q2_K) – 6.6 GB (Q8_0) |
| Text encoder | Qwen3-4B-Instruct, quantized to GGUF | ~2.5 GB |
| VAE | Autoencoder, `ae.safetensors` | small |

Budget roughly 6-9 GB total depending on the quantization you pick.

### The folder contract is ours, not the library's

`stable-diffusion.cpp` accepts explicit file paths, not a directory:

```
--diffusion-model <transformer.gguf>
--llm <qwen3.gguf>
--vae <ae.safetensors>
```

Folder selection is therefore a ZPhotoGen responsibility. The app scans the
directory the user chooses, classifies each of the three components, validates
that the set is complete and mutually compatible, and passes the resolved paths
to the library. When something is missing or ambiguous, the app says which
component and why. The upstream
[server example](https://github.com/leejet/stable-diffusion.cpp/blob/master/examples/server/README.md)
demonstrates the same three-component model.

### Where to get them

Use the official `stable-diffusion.cpp` quantizations:

- **[leejet/Z-Image-Turbo-GGUF](https://huggingface.co/leejet/Z-Image-Turbo-GGUF)** — the supported default.

Other sources, and what they are:

- [wbruna/Z-Image-Turbo-sdcpp-GGUF](https://huggingface.co/wbruna/Z-Image-Turbo-sdcpp-GGUF)
  — the card describes these as "legacy, experimental quants" and points to
  leejet for the official set. Treat as legacy compatibility material only.
- [jayn7](https://huggingface.co/jayn7/Z-Image-Turbo-GGUF) and
  [unsloth](https://huggingface.co/unsloth/Z-Image-Turbo-GGUF) — produced for the
  ComfyUI-GGUF and Diffusers ecosystem through a different conversion path.
  Compatibility with `stable-diffusion.cpp` is **unverified**. It is not claimed
  to work and not claimed to fail; a shared `.gguf` extension proves nothing
  either way. If support matters, it gets settled by an actual load and
  generation test, not by assumption.

## Validation

The architecture rests on `stable-diffusion.cpp` running Z-Image correctly on
Metal. Upstream added Z-Image on 2025-12-01, which is established enough to
justify a prototype, but the project describes itself as actively developed with
frequently changing APIs, and Metal-specific problems are known — including
[issue #1367](https://github.com/leejet/stable-diffusion.cpp/issues/1367), where
`--offload-to-cpu` does not take effect for Z-Image and generation exhausts
memory on an M1 MacBook Air.

### Confirmed 2026-08-19

- Native arm64 release build with Metal — works, at sd.cpp HEAD `97d2990`.
- Correct, prompt-faithful output at a known seed, matching the Diffusers
  reference implementation's prompt and seed.
- 44.9 s generate, 11.18 GB peak. Backend buffers: diffusion 6272 MB, text
  encoder 3494 MB, VAE 95 MB.
- The ungated Tongyi-MAI VAE works, so the gated FLUX.1-schnell VAE that upstream
  documentation suggests is **not** required.

### Do not use `--offload-to-cpu` on Apple Silicon

Measured on the same machine, enabling it raised peak memory from **11.18 GB to
17.12 GB** with no change in speed. The flag is not ignored — buffers do move
from `VRAM` to `RAM` — but unified memory has no separate pool to evacuate, so
offload merely duplicates residency.

Upstream's "4GB VRAM" wiki guidance recommends this flag. That page is written
for CUDA and its advice is actively harmful here. It also explains
[issue #1367](https://github.com/leejet/stable-diffusion.cpp/issues/1367), where
an M1 MacBook Air OOMs *with* offload enabled.

### Library integration is proven

The Swift path via `ZPhotoGenKit` reproduces the sd-cli reference exactly at the
same seed, driving the library directly rather than spawning a subprocess:

| | sampling | total |
|---|---|---|
| `sd-cli` reference | 39.24 s | 43.83 s |
| `ZPhotoGenKit` | 40.37 s | 45.53 s |

Getting there surfaced a trap worth knowing about. With `platforms:
[.macOS(.v14)]` the identical code sampled in 69.85 s. Context and generation
parameters were byte-identical to the CLI's, and the same ggml backends were
linked; the only difference was the Mach-O minimum OS version, 14.0 versus the
CLI's 27.0. At the lower target ggml logs:

```
ggml_metal_device_init: testing tensor API for f16 support
ggml_metal_library_init_from_source: error compiling source
ggml_metal_device_init: - the tensor API is not supported in this environment - disabling
```

It then falls back silently. Nothing fails, nothing warns — generation is simply
1.8x slower. The only signal is that log line, which is why `RuntimeLog` exists
and why the app should surface library logs in a diagnostics view.

### Still unproven

- Cancellation under load: the API is wired but not yet exercised mid-generation.
- Repeated-generation stability across many runs in one process.
- Fully offline startup once models are installed.
- App sandbox file access via security-scoped bookmarks.
- Performance on 32 GB M1/M2 hardware, which is unavailable here.

## Output sizes

Width and height are independent, from 256 to 1920, snapping to multiples of 8 —
the VAE downscale factor. Presets cover 768/1024/1280 square, 720p, 1080p, their
portrait forms, and 1920×816 widescreen.

**1080p is genuine 1920×1080**, not a rounded approximation. The transformer's
patch size of 2 on top of the VAE's 8 suggests 16-pixel alignment, but the
runtime was measured rather than trusted: 1920×1080 renders exactly, with no
edge artifacts.

Cost scales with pixel count, measured on an M5 Max at 9 steps:

| Size | Time |
|---|---|
| 1024×1024 | ~45 s |
| 1920×1088 | 107.5 s |
| 1920×1080 | 123.1 s |

Roughly 2.5× the work for 2× the pixels, which is why the app shows a megapixel
count and a cost multiplier next to the size controls.

## Relationship to zImage-Turbo-QuickStart

[zImage-Turbo-QuickStart](https://github.com/amaung-us/zImage-Turbo-QuickStart)
is the Python reference implementation: setup scripts, a CLI, a local web UI,
and an OpenAI-compatible API across macOS/MPS and NVIDIA/CUDA. It remains the
place to go for server and cross-platform work.

ZPhotoGen is a separate, narrower thing: one native Mac app, one GPU backend,
no server. It shares the model family, not the code.

## License

TBD

## Building

```bash
git submodule update --init --recursive
./Scripts/build-sdcpp.sh     # builds stable-diffusion.cpp with Metal
swift build -c release
./Scripts/test.sh            # see the script for why it is not plain `swift test`
```

Then generate:

```bash
.build/release/zphotogen-cli \
  --models ~/Models/Z-Image-Turbo \
  --prompt "a cinematic portrait at night" \
  --seed 42 --out out.png --verbose
```
