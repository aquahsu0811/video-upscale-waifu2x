# CLI Progress Display Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a live per-step progress bar to the video-upscale CLI while fixing the pipe-buffer deadlock that suspends long-running subprocesses (`T` state).

**Architecture:** `StderrReader` streams stderr via `readabilityHandler` (fixes deadlock), `PipelineProgress` carries step/frame state, `UpscalePipeline.run()` adds an `onProgress` callback with per-step parsers, and `main.swift` renders a single overwritten terminal line.

**Tech Stack:** Swift 6, Foundation, VideoUpscaleKit, custom self-test executable (`swift run video-upscale-self-test`)

---

## File Map

| File | Change |
|------|--------|
| `Sources/VideoUpscaleKit/PipelineProgress.swift` | **Create** — progress data struct |
| `Sources/VideoUpscaleKit/VideoProbe.swift` | **Modify** — add `totalFrames`, parse ffprobe `duration`, make `parse(from:)` public |
| `Sources/VideoUpscaleKit/CommandRunner.swift` | **Modify** — `StderrReader` helper, async stderr via `readabilityHandler`, update protocol |
| `Sources/VideoUpscaleKit/UpscalePipeline.swift` | **Modify** — `onProgress` param, step labels, `parseFFmpegFrame`/`parseEngineFrame` |
| `Sources/video-upscale/main.swift` | **Modify** — `ProgressRenderer`, wire `onProgress` |
| `Sources/video-upscale-self-test/main.swift` | **Modify** — add two tests, update ffprobe stub |

---

### Task 1: Create `PipelineProgress`

**Files:**
- Create: `Sources/VideoUpscaleKit/PipelineProgress.swift`

- [ ] **Step 1: Create the file**

```swift
// Sources/VideoUpscaleKit/PipelineProgress.swift
import Foundation

public struct PipelineProgress {
    public let stepIndex: Int
    public let stepTotal: Int
    public let stepName: String
    public let framesCompleted: Int?
    public let framesTotal: Int?

    public init(
        stepIndex: Int,
        stepTotal: Int,
        stepName: String,
        framesCompleted: Int? = nil,
        framesTotal: Int? = nil
    ) {
        self.stepIndex = stepIndex
        self.stepTotal = stepTotal
        self.stepName = stepName
        self.framesCompleted = framesCompleted
        self.framesTotal = framesTotal
    }
}
```

- [ ] **Step 2: Verify it compiles**

Run: `swift build 2>&1`
Expected: build succeeds (no errors)

- [ ] **Step 3: Commit**

```bash
git add Sources/VideoUpscaleKit/PipelineProgress.swift
git commit -m "feat: add PipelineProgress struct"
```

---

### Task 2: Add `totalFrames` to `VideoProbe`

**Files:**
- Modify: `Sources/VideoUpscaleKit/VideoProbe.swift`
- Modify: `Sources/video-upscale-self-test/main.swift`

- [ ] **Step 1: Write the failing test**

In `Sources/video-upscale-self-test/main.swift`, add this method to `VideoUpscaleSelfTest`:

```swift
private static func testVideoProbeParsesTotalFrames() throws {
    let json = #"{"streams":[{"codec_type":"video","width":1280,"height":720,"avg_frame_rate":"24/1","duration":"10.0"},{"codec_type":"audio"}]}"#
    let probe = try VideoProbe.parse(from: json)
    guard probe.totalFrames == 240 else {
        throw TestFailure("Expected totalFrames 240, got \(probe.totalFrames)")
    }
}
```

And add a call in `main()`, after the existing `try testRejectsScaleAndTargetTogether()` line:

```swift
try testVideoProbeParsesTotalFrames()
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift run video-upscale-self-test 2>&1`
Expected: compile error — `VideoProbe` has no `totalFrames` property and `parse(from:)` is not `public`

- [ ] **Step 3: Update `VideoProbe.swift`**

Replace the entire file content with:

```swift
import Foundation

public struct VideoProbe: Equatable {
    public let width: Int
    public let height: Int
    public let fps: Double
    public let hasAudio: Bool
    public let totalFrames: Int

    public init(width: Int, height: Int, fps: Double, hasAudio: Bool, totalFrames: Int = 0) {
        self.width = width
        self.height = height
        self.fps = fps
        self.hasAudio = hasAudio
        self.totalFrames = totalFrames
    }

    public static func parse(from json: String) throws -> VideoProbe {
        let data = Data(json.utf8)
        let decoded = try JSONDecoder().decode(FFprobePayload.self, from: data)
        guard let video = decoded.streams.first(where: { $0.codecType == "video" }),
              let width = video.width,
              let height = video.height else {
            throw VideoProbeError.missingVideoStream
        }
        let fps = parseFPS(video.avgFrameRate) ?? 24
        let hasAudio = decoded.streams.contains(where: { $0.codecType == "audio" })
        let duration = Double(video.duration ?? "0") ?? 0
        let totalFrames = Int(duration * fps)
        return .init(width: width, height: height, fps: fps, hasAudio: hasAudio, totalFrames: totalFrames)
    }

    private static func parseFPS(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let parts = raw.split(separator: "/")
        guard parts.count == 2,
              let numerator = Double(parts[0]),
              let denominator = Double(parts[1]),
              denominator != 0 else {
            return Double(raw)
        }
        return numerator / denominator
    }
}

private struct FFprobePayload: Decodable {
    let streams: [FFprobeStream]
}

private struct FFprobeStream: Decodable {
    let codecType: String
    let width: Int?
    let height: Int?
    let avgFrameRate: String?
    let duration: String?

    enum CodingKeys: String, CodingKey {
        case codecType = "codec_type"
        case width
        case height
        case avgFrameRate = "avg_frame_rate"
        case duration
    }
}

public enum VideoProbeError: Error {
    case missingVideoStream
}
```

- [ ] **Step 4: Run to verify the new test passes**

Run: `swift run video-upscale-self-test 2>&1`
Expected: `All self-tests passed.`

- [ ] **Step 5: Update the ffprobe stub to include `duration`**

In `Sources/video-upscale-self-test/main.swift`, replace `makeFFprobeStub`:

```swift
private static func makeFFprobeStub(at url: URL, logURL: URL) throws {
    try makeExecutable(at: url, contents: """
    #!/bin/zsh
    echo ffprobe >> \"\(logURL.path)\"
    echo '{"streams":[{"codec_type":"video","width":1280,"height":720,"avg_frame_rate":"24/1","duration":"10.0"},{"codec_type":"audio"}]}'
    """)
}
```

- [ ] **Step 6: Run all self-tests**

Run: `swift run video-upscale-self-test 2>&1`
Expected: `All self-tests passed.`

- [ ] **Step 7: Commit**

```bash
git add Sources/VideoUpscaleKit/VideoProbe.swift Sources/video-upscale-self-test/main.swift
git commit -m "feat: add totalFrames to VideoProbe, parse duration from ffprobe"
```

---

### Task 3: Update `CommandRunner` with async stderr streaming

**Files:**
- Modify: `Sources/VideoUpscaleKit/CommandRunner.swift`

- [ ] **Step 1: Replace the entire file**

```swift
import Foundation

public struct CommandStep: Equatable, Sendable {
    public let tool: String
    public let arguments: [String]

    public init(tool: String, arguments: [String]) {
        self.tool = tool
        self.arguments = arguments
    }
}

public struct CommandResult: Equatable, Sendable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32

    public init(stdout: String, stderr: String, exitCode: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }
}

public protocol CommandRunning {
    func run(_ step: CommandStep, currentDirectory: URL?, stderrHandler: (@Sendable (String) -> Void)?) throws -> CommandResult
}

extension CommandRunning {
    public func run(_ step: CommandStep, currentDirectory: URL?) throws -> CommandResult {
        try run(step, currentDirectory: currentDirectory, stderrHandler: nil)
    }
}

// Thread-safe stderr accumulator and line dispatcher
private final class StderrReader: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = ""
    private var full = ""
    var onLine: (@Sendable (String) -> Void)?

    func feed(_ chunk: String) {
        var completedLines: [String]
        lock.lock()
        full += chunk
        pending += chunk
        var parts = pending.components(separatedBy: "\n")
        pending = parts.removeLast()
        completedLines = parts.filter { !$0.isEmpty }
        lock.unlock()
        completedLines.forEach { onLine?($0) }
    }

    func finalize() {
        lock.lock()
        let last = pending
        pending = ""
        lock.unlock()
        if !last.isEmpty { onLine?(last) }
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return full
    }
}

public final class SystemCommandRunner: CommandRunning {
    public init() {}

    public func run(_ step: CommandStep, currentDirectory: URL?, stderrHandler: (@Sendable (String) -> Void)?) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: step.tool)
        process.arguments = step.arguments
        process.currentDirectoryURL = currentDirectory

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stderrReader = StderrReader()
        stderrReader.onLine = stderrHandler

        stderrPipe.fileHandleForReading.readabilityHandler = { [stderrReader] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            if let chunk = String(data: data, encoding: .utf8) {
                stderrReader.feed(chunk)
            }
        }

        do {
            try process.run()
        } catch {
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            throw CommandRunnerError.failedToLaunch(step: step, underlyingMessage: error.localizedDescription)
        }

        process.waitUntilExit()
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        let remainingData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        if let chunk = String(data: remainingData, encoding: .utf8), !chunk.isEmpty {
            stderrReader.feed(chunk)
        }
        stderrReader.finalize()

        let stdout = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw CommandRunnerError.nonZeroExit(
                step: step,
                result: .init(stdout: stdout, stderr: stderrReader.text, exitCode: process.terminationStatus)
            )
        }

        return .init(stdout: stdout, stderr: stderrReader.text, exitCode: process.terminationStatus)
    }
}

public enum CommandRunnerError: LocalizedError {
    case failedToLaunch(step: CommandStep, underlyingMessage: String)
    case nonZeroExit(step: CommandStep, result: CommandResult)

    public var errorDescription: String? {
        switch self {
        case let .failedToLaunch(step, underlyingMessage):
            return "Failed to launch \(step.tool). Make sure it is installed and on PATH. Underlying error: \(underlyingMessage)"
        case let .nonZeroExit(step, result):
            let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if stderr.isEmpty {
                return "Command \(step.tool) exited with status \(result.exitCode)."
            }
            return "Command \(step.tool) exited with status \(result.exitCode): \(stderr)"
        }
    }
}
```

- [ ] **Step 2: Run all self-tests**

Run: `swift run video-upscale-self-test 2>&1`
Expected: `All self-tests passed.`

- [ ] **Step 3: Commit**

```bash
git add Sources/VideoUpscaleKit/CommandRunner.swift
git commit -m "fix: stream stderr async to prevent pipe-buffer deadlock"
```

---

### Task 4: Update `UpscalePipeline` with `onProgress`

**Files:**
- Modify: `Sources/VideoUpscaleKit/UpscalePipeline.swift`
- Modify: `Sources/video-upscale-self-test/main.swift`

- [ ] **Step 1: Write the failing test**

Add this method to `VideoUpscaleSelfTest` in `Sources/video-upscale-self-test/main.swift`:

```swift
private static func testProgressCallbacksFire() throws {
    final class MockRunner: CommandRunning, @unchecked Sendable {
        private let ffprobeJSON = #"{"streams":[{"codec_type":"video","width":1280,"height":720,"avg_frame_rate":"24/1","duration":"5.0"},{"codec_type":"audio"}]}"#

        func run(_ step: CommandStep, currentDirectory: URL?, stderrHandler: (@Sendable (String) -> Void)?) throws -> CommandResult {
            if step.tool.hasSuffix("ffprobe") || step.arguments.first == "ffprobe" {
                return .init(stdout: ffprobeJSON, stderr: "", exitCode: 0)
            }
            stderrHandler?("frame=  12")
            stderrHandler?("frame=  24")
            return .init(stdout: "", stderr: "", exitCode: 0)
        }
    }

    let workDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: workDir) }

    let options = try CLIOptions.parse([
        workDir.appendingPathComponent("input.mp4").path,
        "--output", workDir.appendingPathComponent("output.mp4").path,
        "--scale", "2"
    ])

    let pipeline = UpscalePipeline(
        toolchain: .init(
            ffprobe: "/usr/bin/ffprobe",
            ffmpeg: "/usr/bin/ffmpeg",
            realesrgan: "/usr/bin/realesrgan-ncnn-vulkan",
            waifu2x: "/usr/bin/waifu2x-ncnn-vulkan"
        ),
        runner: MockRunner()
    )

    final class EventCollector: @unchecked Sendable {
        var events: [PipelineProgress] = []
    }
    let collector = EventCollector()
    _ = try pipeline.run(options: options, workingDirectory: workDir) { progress in
        collector.events.append(progress)
    }

    let indices = Set(collector.events.map(\.stepIndex))
    guard indices == [1, 2, 3, 4] else {
        throw TestFailure("Expected progress events for steps 1-4, got \(indices.sorted())")
    }

    let frameEvents = collector.events.filter { ($0.framesCompleted ?? 0) > 0 }
    guard !frameEvents.isEmpty else {
        throw TestFailure("Expected at least one frame-count progress event, got none")
    }
}
```

Add the call in `main()`:

```swift
try testProgressCallbacksFire()
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift run video-upscale-self-test 2>&1`
Expected: compile error — `pipeline.run` does not accept `onProgress` parameter

- [ ] **Step 3: Replace `UpscalePipeline.swift` with the updated version**

```swift
import Foundation

public struct PipelinePlan: Equatable {
    public let workspaceURL: URL
    public let decodedFramesURL: URL
    public let upscaledFramesURL: URL
    public let outputURL: URL
    public let steps: [CommandStep]

    public init(workspaceURL: URL, decodedFramesURL: URL, upscaledFramesURL: URL, outputURL: URL, steps: [CommandStep]) {
        self.workspaceURL = workspaceURL
        self.decodedFramesURL = decodedFramesURL
        self.upscaledFramesURL = upscaledFramesURL
        self.outputURL = outputURL
        self.steps = steps
    }
}

public struct PipelineRunResult: Equatable {
    public let outputURL: URL
    public let workspaceURL: URL

    public init(outputURL: URL, workspaceURL: URL) {
        self.outputURL = outputURL
        self.workspaceURL = workspaceURL
    }
}

public final class UpscalePipeline {
    private let toolchain: Toolchain
    private let runner: CommandRunning
    private let fileManager: FileManager

    public init(toolchain: Toolchain, runner: CommandRunning = SystemCommandRunner(), fileManager: FileManager = .default) {
        self.toolchain = toolchain
        self.runner = runner
        self.fileManager = fileManager
    }

    public func makePlan(options: CLIOptions, probe: VideoProbe, workingDirectory: URL) throws -> PipelinePlan {
        let workspaceURL = options.tempDir.map(URL.init(fileURLWithPath:))
            ?? workingDirectory.appendingPathComponent(".video-upscale-temp-\(UUID().uuidString)")
        let decodedFramesURL = workspaceURL.appendingPathComponent("decoded-frames")
        let upscaledFramesURL = workspaceURL.appendingPathComponent("upscaled-frames")
        let outputURL = URL(fileURLWithPath: options.outputPath)
        let inputURL = URL(fileURLWithPath: options.inputPath)

        let decodePattern = decodedFramesURL.appendingPathComponent("frame_%08d.png").path
        let encodePattern = upscaledFramesURL.appendingPathComponent("frame_%08d.png").path

        let ffprobeStep = CommandStep(
            tool: toolchain.ffprobe,
            arguments: toolchain.ffprobeArgumentsPrefix + [
                "-v", "error",
                "-print_format", "json",
                "-show_streams",
                inputURL.path,
            ]
        )

        let decodeStep = CommandStep(
            tool: toolchain.ffmpeg,
            arguments: toolchain.ffmpegArgumentsPrefix + [
                "-y",
                "-i", inputURL.path,
                "-vsync", "0",
                decodePattern,
            ]
        )

        let engineScale = preferredEngineScale(for: options, probe: probe)
        let engineStep = buildEngineStep(options: options, scale: engineScale, inputDir: decodedFramesURL, outputDir: upscaledFramesURL)
        let encodeStep = buildEncodeStep(options: options, probe: probe, inputURL: inputURL, framePattern: encodePattern, outputURL: outputURL)

        return PipelinePlan(
            workspaceURL: workspaceURL,
            decodedFramesURL: decodedFramesURL,
            upscaledFramesURL: upscaledFramesURL,
            outputURL: outputURL,
            steps: [ffprobeStep, decodeStep, engineStep, encodeStep]
        )
    }

    public func run(
        options: CLIOptions,
        workingDirectory: URL,
        onProgress: (@Sendable (PipelineProgress) -> Void)? = nil
    ) throws -> PipelineRunResult {
        onProgress?(.init(stepIndex: 1, stepTotal: 4, stepName: "Probing video"))
        let probe = try probeVideo(inputPath: options.inputPath, currentDirectory: workingDirectory)
        let plan = try makePlan(options: options, probe: probe, workingDirectory: workingDirectory)

        try fileManager.createDirectory(at: plan.decodedFramesURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: plan.upscaledFramesURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: plan.outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let engineName = options.engine.rawValue
        let decodeTotal: Int? = probe.totalFrames > 0 ? probe.totalFrames : nil

        // Step 2: Decode frames
        onProgress?(.init(stepIndex: 2, stepTotal: 4, stepName: "Decoding frames", framesCompleted: 0, framesTotal: decodeTotal))
        _ = try runner.run(plan.steps[1], currentDirectory: workingDirectory) { line in
            if let n = parseFFmpegFrame(from: line) {
                onProgress?(.init(stepIndex: 2, stepTotal: 4, stepName: "Decoding frames", framesCompleted: n, framesTotal: decodeTotal))
            }
        }
        if let t = decodeTotal {
            onProgress?(.init(stepIndex: 2, stepTotal: 4, stepName: "Decoding frames", framesCompleted: t, framesTotal: t))
        }

        let decodedCount = (try? fileManager.contentsOfDirectory(atPath: plan.decodedFramesURL.path))?.count ?? 0
        let upscaleTotal: Int? = decodedCount > 0 ? decodedCount : nil

        // Step 3: Upscale frames
        onProgress?(.init(stepIndex: 3, stepTotal: 4, stepName: "Upscaling (\(engineName))", framesCompleted: 0, framesTotal: upscaleTotal))
        _ = try runner.run(plan.steps[2], currentDirectory: workingDirectory) { line in
            if let n = parseEngineFrame(from: line, total: upscaleTotal) {
                onProgress?(.init(stepIndex: 3, stepTotal: 4, stepName: "Upscaling (\(engineName))", framesCompleted: n, framesTotal: upscaleTotal))
            }
        }
        if let t = upscaleTotal {
            onProgress?(.init(stepIndex: 3, stepTotal: 4, stepName: "Upscaling (\(engineName))", framesCompleted: t, framesTotal: t))
        }

        // Step 4: Encode output
        onProgress?(.init(stepIndex: 4, stepTotal: 4, stepName: "Encoding output", framesCompleted: 0, framesTotal: upscaleTotal))
        _ = try runner.run(plan.steps[3], currentDirectory: workingDirectory) { line in
            if let n = parseFFmpegFrame(from: line) {
                onProgress?(.init(stepIndex: 4, stepTotal: 4, stepName: "Encoding output", framesCompleted: n, framesTotal: upscaleTotal))
            }
        }
        if let t = upscaleTotal {
            onProgress?(.init(stepIndex: 4, stepTotal: 4, stepName: "Encoding output", framesCompleted: t, framesTotal: t))
        }

        if !options.keepFrames {
            try? fileManager.removeItem(at: plan.workspaceURL)
        }

        return .init(outputURL: plan.outputURL, workspaceURL: plan.workspaceURL)
    }

    private func probeVideo(inputPath: String, currentDirectory: URL) throws -> VideoProbe {
        let step = CommandStep(
            tool: toolchain.ffprobe,
            arguments: toolchain.ffprobeArgumentsPrefix + [
                "-v", "error",
                "-print_format", "json",
                "-show_streams",
                inputPath,
            ]
        )
        let result = try runner.run(step, currentDirectory: currentDirectory)
        return try VideoProbe.parse(from: result.stdout)
    }

    private func buildEngineStep(options: CLIOptions, scale: Int, inputDir: URL, outputDir: URL) -> CommandStep {
        let tool = toolchain.command(for: options.engine)
        var arguments = toolchain.argumentsPrefix(for: options.engine)
        arguments += ["-i", inputDir.path, "-o", outputDir.path]

        switch options.engine {
        case .realesrgan:
            arguments += ["-n", options.model, "-s", String(scale)]
        case .waifu2x:
            arguments += ["-n", "2", "-s", String(scale)]
        }

        return CommandStep(tool: tool, arguments: arguments)
    }

    private func buildEncodeStep(options: CLIOptions, probe: VideoProbe, inputURL: URL, framePattern: String, outputURL: URL) -> CommandStep {
        var arguments = toolchain.ffmpegArgumentsPrefix + [
            "-y",
            "-framerate", String(format: "%.3f", probe.fps),
            "-i", framePattern,
        ]

        if options.audio != .none && probe.hasAudio {
            arguments += ["-i", inputURL.path, "-map", "0:v:0", "-map", "1:a?:0"]
        }

        if let filter = encodeFilter(for: options, probe: probe) {
            arguments += ["-vf", filter]
        }

        arguments += ["-c:v", options.codec.ffmpegName]
        if options.codec != .prores {
            arguments += ["-crf", String(options.crf)]
        }

        switch options.audio {
        case .copy where probe.hasAudio:
            arguments += ["-c:a", "copy"]
        case .aac where probe.hasAudio:
            arguments += ["-c:a", "aac"]
        case .none, .copy, .aac:
            break
        }

        arguments.append(outputURL.path)
        return CommandStep(tool: toolchain.ffmpeg, arguments: arguments)
    }

    private func preferredEngineScale(for options: CLIOptions, probe: VideoProbe) -> Int {
        switch options.resizeMode {
        case let .scale(value):
            return value
        case let .target(width, height):
            let widthRatio = Double(width) / Double(probe.width)
            let heightRatio = Double(height) / Double(probe.height)
            return max(widthRatio, heightRatio) <= 2.0 ? 2 : 4
        }
    }

    private func encodeFilter(for options: CLIOptions, probe: VideoProbe) -> String? {
        switch options.resizeMode {
        case .scale:
            return nil
        case let .target(width, height):
            switch options.fit {
            case .contain:
                return "scale=w=\(width):h=\(height):force_original_aspect_ratio=decrease,pad=\(width):\(height):(ow-iw)/2:(oh-ih)/2"
            case .cover:
                return "scale=w=\(width):h=\(height):force_original_aspect_ratio=increase,crop=\(width):\(height)"
            case .stretch:
                return "scale=\(width):\(height)"
            }
        }
    }
}

private func parseFFmpegFrame(from line: String) -> Int? {
    guard let range = line.range(of: #"frame= *\d+"#, options: .regularExpression) else { return nil }
    return Int(String(line[range]).filter(\.isNumber))
}

private func parseEngineFrame(from line: String, total: Int?) -> Int? {
    guard let total, total > 0,
          let range = line.range(of: #"\d+\.?\d*%"#, options: .regularExpression) else { return nil }
    let pctStr = String(line[range].dropLast())
    guard let pct = Double(pctStr) else { return nil }
    return Int(pct / 100.0 * Double(total))
}
```

- [ ] **Step 4: Run to verify the new test passes**

Run: `swift run video-upscale-self-test 2>&1`
Expected: `All self-tests passed.`

- [ ] **Step 5: Commit**

```bash
git add Sources/VideoUpscaleKit/UpscalePipeline.swift Sources/video-upscale-self-test/main.swift
git commit -m "feat: add onProgress callback to UpscalePipeline with per-step parsers"
```

---

### Task 5: Add `ProgressRenderer` to `main.swift`

**Files:**
- Modify: `Sources/video-upscale/main.swift`

- [ ] **Step 1: Replace the entire file**

```swift
import Foundation
import VideoUpscaleKit

@main
struct VideoUpscaleCommand {
    static func main() {
        let renderer = ProgressRenderer()
        do {
            let options = try CLIOptions.parse(Array(CommandLine.arguments.dropFirst()))
            let pipeline = UpscalePipeline(toolchain: .systemDefault())
            let result = try pipeline.run(
                options: options,
                workingDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
                onProgress: { progress in renderer.render(progress) }
            )
            renderer.finish()
            FileHandle.standardOutput.write(Data("Created upscaled video at \(result.outputURL.path)\n".utf8))
        } catch {
            renderer.finish()
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}

struct ProgressRenderer {
    func render(_ p: PipelineProgress) {
        let bar: String
        if let done = p.framesCompleted, let total = p.framesTotal, total > 0 {
            let pct = Double(done) / Double(total)
            let filled = Int(pct * 20)
            let b = String(repeating: "█", count: filled) + String(repeating: "░", count: 20 - filled)
            bar = " [\(b)] \(Int(pct * 100))%  (\(done)/\(total))"
        } else {
            bar = ""
        }
        print("\r[\(p.stepIndex)/\(p.stepTotal)] \(p.stepName)\(bar)", terminator: "")
        fflush(stdout)
    }

    func finish() {
        print("")
    }
}
```

- [ ] **Step 2: Run all self-tests**

Run: `swift run video-upscale-self-test 2>&1`
Expected: `All self-tests passed.`

- [ ] **Step 3: Build the CLI**

Run: `swift build -c release 2>&1`
Expected: build succeeds

- [ ] **Step 4: Commit**

```bash
git add Sources/video-upscale/main.swift
git commit -m "feat: add ProgressRenderer — live per-step progress bar in CLI"
```
