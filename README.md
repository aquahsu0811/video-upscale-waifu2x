# video-upscale

A macOS-first Swift CLI that orchestrates `ffprobe`, `ffmpeg`, and an external AI upscaler binary to turn an input video into an upscaled output video.

## What v1 does

- accepts an input video path
- inspects the source with `ffprobe`
- extracts frames with `ffmpeg`
- upscales frames with an external engine (`realesrgan-ncnn-vulkan` or `waifu2x-ncnn-vulkan`)
- re-encodes the frames into an output video
- optionally preserves audio

## Current scope

- CLI only
- macOS first
- external-binary inference only

## Build

```bash
swift build
```

## Self-test

Because the local Command Line Tools environment does not expose a working Swift test module (`XCTest` / `Testing`) to `swift test`, this repo uses a deterministic self-test executable instead:

```bash
swift run video-upscale-self-test
```

That self-test verifies:
- CLI argument validation
- pipeline command planning
- a full smoke run through the actual `video-upscale` executable using stub `ffprobe`, `ffmpeg`, and engine binaries

## Real usage requirements

For an actual upscaling run, the following tools must be available on `PATH`:

- `ffprobe`
- `ffmpeg`
- `realesrgan-ncnn-vulkan` or `waifu2x-ncnn-vulkan`

The CLI uses `/usr/bin/env` to resolve those tools from `PATH` at runtime.

## Usage

### Scale mode

```bash
swift run video-upscale input.mp4 \
  --output output.mp4 \
  --engine realesrgan \
  --model realesr-animevideov3 \
  --scale 2
```

### Target resolution mode

```bash
swift run video-upscale input.mp4 \
  --output output.mp4 \
  --engine realesrgan \
  --target 3840x2160 \
  --fit contain
```

## Flags

- positional `input`
- `--output <path>`
- `--engine realesrgan|waifu2x`
- `--model <name>`
- `--scale <int>`
- `--target <WIDTHxHEIGHT>`
- `--fit contain|cover|stretch`
- `--codec h264|hevc|prores`
- `--crf <int>`
- `--audio copy|aac|none`
- `--temp-dir <path>`
- `--keep-frames`

## Rules

- `--scale` and `--target` are mutually exclusive
- if neither is provided, the CLI defaults to `--scale 2`
- target mode preserves aspect unless `--fit stretch` is selected

## Quality validation for real binaries

The automated self-test only proves orchestration, not perceptual quality. For a real quality check:

1. install or place real `ffprobe`, `ffmpeg`, and your chosen engine binary on `PATH`
2. run the CLI on a short representative clip
3. compare source and output for:
   - expected output file creation
   - correct resolution change
   - retained audio behavior
   - visible detail improvement without unacceptable artifacts

## Known limitations

- no GUI
- no cross-platform packaging
- no native Core ML / Metal inference path
- “high quality” still requires a human visual review with real engine binaries
