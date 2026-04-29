# Autopilot Spec — macos-video-upscale-cli

## Goal
Build a macOS-first CLI that orchestrates ffprobe, ffmpeg, and an external AI upscaler binary so a user can input a video and receive an upscaled output video.

## Chosen technical direction
- Language: Swift 6 via Swift Package Manager
- Runtime style: shell/process orchestration around external binaries
- Default engine path: Real-ESRGAN ncnn Vulkan first, waifu2x as a supported alternative
- Validation style: deterministic tests with stub binaries, plus a manual real-binary path documented for later verification

## Why Swift instead of Rust
- Swift is already available in the environment; Rust tooling is not.
- Swift Package Manager and XCTest ship as part of the platform.
- This keeps the first pass dependency-free and macOS-native while still producing a single CLI binary.

## v1 scope
- Positional input path
- Required `--output`
- `--scale` or `--target WIDTHxHEIGHT` (mutually exclusive)
- `--engine realesrgan|waifu2x`
- `--model <name>`
- `--fit contain|cover|stretch`
- `--codec h264|hevc|prores`
- `--crf <n>`
- `--audio copy|aac|none`
- `--temp-dir <path>`
- `--keep-frames`

## Non-goals
- No GUI app
- No cross-platform support in this first pass
- No custom Core ML/Metal inference implementation

## External tool assumptions
- `ffmpeg` and `ffprobe` are expected on PATH for real runs.
- The selected engine binary is expected on PATH or injected by the caller/test harness.
- Real-ESRGAN command shape is based on the upstream README usage for `realesrgan-ncnn-vulkan -i ... -o ... -n ... -s ...`.
- waifu2x command shape is based on the upstream README usage for `waifu2x-ncnn-vulkan -i ... -o ... -n ... -s ...`.

## Architecture
- `VideoUpscaleKit` library target for parsing, planning, and running the pipeline
- `video-upscale` executable target for the CLI entrypoint
- Pure process-orchestration core so tests can replace binaries with stub scripts

## Acceptance criteria
- `swift test` passes in this repo without requiring real ffmpeg or real engine binaries
- The CLI rejects invalid argument combinations like `--scale` with `--target`
- The pipeline invokes inspect -> decode -> upscale -> encode -> audio handling in order
- A smoke test can prove input file in -> output file created via stub tools
- README documents how to run with real binaries and how quality should be manually validated
