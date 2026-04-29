# CLI Progress Display Design

**Date:** 2026-04-28
**Status:** Approved

## Problem

The CLI currently prints nothing while processing. Worse, `SystemCommandRunner` buffers all stderr into a `Pipe()` but only reads it after `waitUntilExit()`. ffmpeg writes continuous progress to stderr, which fills the ~65 KB pipe buffer and causes the subprocess to suspend (`T` state). The process appears hung.

## Goal

Show a live single-line progress bar per pipeline step:

```
[2/4] Decoding frames  [████████████░░░░░░░░]  60%  (634/1058)
```

Each step overwrites the previous line until done. Final output drops to a new line and prints the existing completion message.

## Architecture

Four layers, each with one job:

1. **`SystemCommandRunner`** — streams stderr via `readabilityHandler` on a background thread so the pipe never fills up. Fixes the T-state bug as a side effect. Surfaces lines via an optional `stderrHandler` callback.
2. **`UpscalePipeline.run(onProgress:)`** — owns step labels and per-step stderr parsers. Wires `stderrHandler` → parsed frame count → `onProgress` callback.
3. **`PipelineProgress`** — data-only struct carrying step progress state.
4. **`ProgressRenderer`** in `main.swift` — all ANSI rendering. Nothing display-related leaks into the kit.

## Data Structures

### `PipelineProgress` (new, in `VideoUpscaleKit`)

```swift
public struct PipelineProgress {
    public let stepIndex: Int        // 1-based
    public let stepTotal: Int        // always 4
    public let stepName: String
    public let framesCompleted: Int?
    public let framesTotal: Int?
}
```

### `VideoProbe` — add `totalFrames: Int`

Parsed from ffprobe's `duration` stream field: `Int(duration * fps)`, fallback `0`. Used as the frame total for the decode step.

### `CommandRunning` protocol — add `stderrHandler` parameter

```swift
public protocol CommandRunning {
    func run(_ step: CommandStep, currentDirectory: URL?, stderrHandler: ((String) -> Void)?) throws -> CommandResult
}

extension CommandRunning {
    public func run(_ step: CommandStep, currentDirectory: URL?) throws -> CommandResult {
        try run(step, currentDirectory: currentDirectory, stderrHandler: nil)
    }
}
```

`CommandStep` is unchanged.

## `SystemCommandRunner` Changes

Replace buffered stderr read with streaming. Lines are forwarded to `stderrHandler` **and** accumulated into a local buffer so `CommandResult.stderr` is still populated for error reporting:

```swift
var stderrBuffer = ""
let stderrLock = NSLock()

stderrPipe.fileHandleForReading.readabilityHandler = { handle in
    let chunk = String(data: handle.availableData, encoding: .utf8) ?? ""
    stderrLock.lock(); stderrBuffer += chunk; stderrLock.unlock()
    chunk.split(separator: "\n", omittingEmptySubsequences: false)
         .forEach { stderrHandler?(String($0)) }
}
process.waitUntilExit()
stderrPipe.fileHandleForReading.readabilityHandler = nil
let remaining = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
stderrBuffer += remaining
```

stdout stays buffered (ffprobe only, small payload).

## `UpscalePipeline` Changes

`run()` signature:

```swift
public func run(options: CLIOptions, workingDirectory: URL, onProgress: ((PipelineProgress) -> Void)? = nil) throws -> PipelineRunResult
```

Step labels: `["Probing video", "Decoding frames", "Upscaling (\(engine))", "Encoding output"]`

Per-step stderr parsers:
- **ffmpeg** (decode + encode): regex `frame= *(\d+)` → `framesCompleted`
- **engine** (waifu2x/realesrgan): regex `(\d+(?:\.\d+)?)%` → `Int(pct / 100 * total)`

Frame totals:
- Decode step: `probe.totalFrames`
- Upscale + encode steps: count of PNG files in `decodedFramesURL` after decode completes

Each step calls `onProgress` once at start (`framesCompleted: 0`) and on every parsed stderr line. After a step exits, calls `onProgress` with `framesCompleted == framesTotal`.

## `ProgressRenderer` in `main.swift`

```swift
struct ProgressRenderer {
    func render(_ p: PipelineProgress) {
        let bar: String
        if let done = p.framesCompleted, let total = p.framesTotal, total > 0 {
            let pct = Double(done) / Double(total)
            let filled = Int(pct * 20)
            let b = String(repeating: "█", count: filled)
                  + String(repeating: "░", count: 20 - filled)
            bar = " [\(b)] \(Int(pct * 100))%  (\(done)/\(total))"
        } else {
            bar = ""
        }
        print("\r[\(p.stepIndex)/\(p.stepTotal)] \(p.stepName)\(bar)", terminator: "")
        fflush(stdout)
    }

    func finish() { print("") }
}
```

Wired in `main.swift`:

```swift
let renderer = ProgressRenderer()
do {
    let result = try pipeline.run(options: options, workingDirectory: ..., onProgress: renderer.render)
    renderer.finish()
    // print completion message
} catch {
    renderer.finish()  // ensure cursor is on a new line before printing error
    // print error and exit(1)
}
```

## Files Changed

| File | Change |
|------|--------|
| `Sources/VideoUpscaleKit/VideoProbe.swift` | Add `totalFrames`, parse `duration` from ffprobe |
| `Sources/VideoUpscaleKit/CommandRunner.swift` | Stream stderr async; add `stderrHandler` to protocol |
| `Sources/VideoUpscaleKit/UpscalePipeline.swift` | Add `onProgress` param, step labels, parsers |
| `Sources/VideoUpscaleKit/PipelineProgress.swift` | New file |
| `Sources/video-upscale/main.swift` | Add `ProgressRenderer`, wire `onProgress` |

## Error Handling

- If a subprocess exits non-zero, the existing `CommandRunnerError.nonZeroExit` is thrown unchanged. The progress line stays on screen; the error prints below it on a new line (ensured by `renderer.finish()` in the error path too).
- If `framesTotal` is 0 or unavailable, the bar is omitted and only the step label shows.
