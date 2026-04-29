# Deep Interview Spec — macos-video-upscale-cli

## Metadata
- Profile: standard
- Rounds: 4
- Final ambiguity: 0.07
- Threshold: 0.20
- Context type: greenfield
- Context snapshot: `.omx/context/macos-video-upscale-cli-20260428T081843Z.md`

## Prompt-safe initial-context summary
Not needed. The original task payload was already prompt-safe.

## Clarity breakdown
| Dimension | Score | Notes |
| --- | ---: | --- |
| Intent | 0.85 | Build a practical macOS-first equivalent to a Windows-style video upscaler without overcommitting to native inference. |
| Outcome | 0.93 | This session should produce an execution-ready spec and plan, not implementation yet. |
| Scope | 0.92 | First pass is CLI-only and macOS-first. |
| Constraints | 0.90 | External engine binaries are preferred for v1; OMX may choose language, default engine, v1 flag scope, and validation approach. |
| Success | 0.83 | Success means a future implementation can take a video input and produce a visibly higher-quality upscaled output video. |

## Intent (why)
Create a macOS-first, scriptable video upscaling CLI with architecture close to existing Windows video-upscaler tools, while avoiding the higher cost of a native inference rewrite in v1.

## Desired outcome
Produce an execution-ready product/technical plan for a first-pass CLI that:
- accepts a source video,
- upscales frames through an external AI engine pipeline,
- re-encodes the result into an output video,
- and is designed to achieve visibly higher-quality output.

## In scope
- macOS-first command-line tool
- ffmpeg/ffprobe-based video inspection, decode, and encode pipeline
- external AI upscaling engine integration for v1
- recommended CLI contract and reduced v1 flag surface
- recommended implementation language
- recommended default engine/model direction
- validation strategy strong enough to prove the planned CLI is actionable

## Out of scope / Non-goals
- GUI application for v1
- Cross-platform support in the first pass

## Decision boundaries (what OMX may decide without confirmation)
OMX may decide:
- implementation language
- default v1 engine
- reduced first-pass CLI flag scope
- validation/test approach

OMX should not silently expand scope into:
- GUI product work
- cross-platform packaging strategy as a release requirement

## Constraints
- v1 should use external binaries for inference rather than a custom Core ML/Metal rewrite
- pipeline should remain scriptable and automation-friendly
- `--scale` and `--target` are mutually exclusive modes
- default behavior should preserve aspect ratio unless a fit mode overrides it

## Recommended planning defaults (OMX inference)
These are recommendations inferred from the interview, not explicit user mandates:
- **Language:** Rust
  - Rationale: strong CLI ergonomics, straightforward process orchestration, good binary distribution story, and lower coupling to Apple-only APIs while still targeting macOS first
- **Default v1 engine:** `realesrgan-ncnn-vulkan`
  - Rationale: aligns with the user’s recommended architecture and is a clearer first default than supporting multiple engines equally on day one
- **Reduced v1 CLI surface:**
  - positional `input`
  - `--output`
  - `--scale` or `--target`
  - `--engine`
  - `--model`
  - `--fit`
  - `--codec`
  - `--crf`
  - `--audio`
  - `--temp-dir`
  - `--keep-frames`
  - defer `--fps` and `--jobs` unless planning shows they are low-cost and core to the first usable release
- **Validation approach:**
  - fixture-driven smoke test with a short sample clip
  - command-contract tests for argument validation and mutually exclusive flags
  - one end-to-end acceptance run proving input video -> output video with preserved or intentionally transformed media properties
  - visual/manual review gate for “high quality,” because the user’s success bar includes subjective perceptual improvement

## Testable acceptance criteria
A downstream implementation plan should make these criteria testable:
1. A user can run a documented CLI command on macOS with a supported input video and receive an output video file.
2. The planned pipeline explicitly covers: inspect, decode, upscale, encode, audio handling, and temp cleanup.
3. The CLI contract defines how `--scale` and `--target` interact and rejects invalid combinations.
4. The v1 plan names one default engine path rather than leaving engine strategy unresolved.
5. The plan includes at least one concrete validation path demonstrating that the tool is not only scaffolded but capable of producing an upscaled output video.
6. The plan includes a review method for “high quality,” even if the final metric is partly manual or perceptual.

## Assumptions exposed + resolutions
- Assumption: a spec/plan is preferable to immediate coding.
  - Resolution: confirmed explicitly in Round 1.
- Assumption: the first release should stay narrowly focused.
  - Resolution: user explicitly excluded GUI and cross-platform work in Round 2.
- Assumption: planning can safely choose language/engine/flag scope/validation details.
  - Resolution: user delegated those decisions in Round 3.
- Assumption: the plan must target a real user outcome rather than only architecture quality.
  - Resolution: pressure pass in Round 4 confirmed the actionable outcome is input video -> high-quality upscaled output video.

## Pressure-pass findings
The strongest clarified requirement is outcome realism: the work should be judged by whether it can lead to a usable upscaling CLI, not just by whether the architecture looks reasonable on paper.

## Brownfield evidence vs inference notes
- Evidence: the workspace currently contains `.omx` state only and no project implementation files.
- Inference: this should be treated as a greenfield planning target.

## Technical context findings
Known proposed pipeline from the initial task:
1. inspect source with ffprobe
2. decode frames with ffmpeg
3. upscale frames with chosen engine/model
4. optionally adjust fps
5. re-encode video
6. restore/copy audio
7. clean temp files unless `--keep-frames`

Known proposed CLI shape from the initial task:
- `video-upscale input.mp4 --output out.mp4 --engine realesrgan --model anime --scale 2`
- or `video-upscale input.mp4 --target 3840x2160 --fit contain`

## Condensed transcript
- User recommendation before interview: prefer external-binary architecture (`ffmpeg` + AI engine binaries) for macOS v1.
- Round 1: wants spec + plan, not implementation yet.
- Round 2: first pass excludes GUI and cross-platform support.
- Round 3: OMX may choose language, engine, flag scope, and validation approach.
- Round 4: success means a user can input a video and receive a high-quality upscaled video output.
