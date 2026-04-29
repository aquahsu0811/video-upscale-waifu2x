# macOS Video Upscale CLI Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS-first CLI that upscales a video by orchestrating `ffprobe`, `ffmpeg`, and an external AI engine binary, then emits an output video file.

**Architecture:** Use a Swift Package with a small library target for parsing and pipeline orchestration plus an executable target for the CLI entrypoint. Keep the core process-driven so tests can replace the external binaries with deterministic stub scripts.

**Tech Stack:** Swift 6, Swift Package Manager, XCTest, system processes, external `ffprobe`/`ffmpeg`/AI engine binaries

---

## File structure

- Create: `Package.swift`
- Create: `Sources/VideoUpscaleKit/CLIOptions.swift`
- Create: `Sources/VideoUpscaleKit/CommandRunner.swift`
- Create: `Sources/VideoUpscaleKit/Toolchain.swift`
- Create: `Sources/VideoUpscaleKit/VideoProbe.swift`
- Create: `Sources/VideoUpscaleKit/UpscalePipeline.swift`
- Create: `Sources/video-upscale/main.swift`
- Create: `Tests/VideoUpscaleKitTests/CLIOptionsTests.swift`
- Create: `Tests/VideoUpscaleKitTests/UpscalePipelineTests.swift`
- Create: `Tests/VideoUpscaleKitTests/EndToEndSmokeTests.swift`
- Create: `README.md`

### Task 1: Package + argument parsing (TDD)

**Files:**
- Create: `Package.swift`
- Create: `Tests/VideoUpscaleKitTests/CLIOptionsTests.swift`
- Create: `Sources/VideoUpscaleKit/CLIOptions.swift`

- [ ] **Step 1: Write the failing test**

```swift
func testRejectsScaleAndTargetTogether() throws {
    XCTAssertThrowsError(
        try CLIOptions.parse([
            "sample.mp4", "--output", "out.mp4", "--scale", "2", "--target", "3840x2160"
        ])
    )
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter CLIOptionsTests/testRejectsScaleAndTargetTogether`
Expected: FAIL because `CLIOptions` does not exist yet.

- [ ] **Step 3: Write minimal implementation**

```swift
public struct CLIOptions {
    public static func parse(_ args: [String]) throws -> CLIOptions {
        fatalError("implement")
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter CLIOptionsTests/testRejectsScaleAndTargetTogether`
Expected: PASS after adding real validation.

### Task 2: Pipeline command planning (TDD)

**Files:**
- Create: `Tests/VideoUpscaleKitTests/UpscalePipelineTests.swift`
- Create: `Sources/VideoUpscaleKit/Toolchain.swift`
- Create: `Sources/VideoUpscaleKit/VideoProbe.swift`
- Create: `Sources/VideoUpscaleKit/UpscalePipeline.swift`

- [ ] **Step 1: Write the failing test**

```swift
func testBuildsDecodeUpscaleEncodeSteps() throws {
    let pipeline = UpscalePipeline(...)
    let plan = try pipeline.makePlan(for: ...)
    XCTAssertEqual(plan.steps.map(\.tool), ["ffprobe", "ffmpeg", "realesrgan-ncnn-vulkan", "ffmpeg"])
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter UpscalePipelineTests/testBuildsDecodeUpscaleEncodeSteps`
Expected: FAIL because `UpscalePipeline` does not exist yet.

- [ ] **Step 3: Write minimal implementation**

Create the smallest planning types needed to build the expected step list and validate decode/upscale/encode ordering.

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter UpscalePipelineTests/testBuildsDecodeUpscaleEncodeSteps`
Expected: PASS

### Task 3: Executable wiring + smoke test (TDD)

**Files:**
- Create: `Tests/VideoUpscaleKitTests/EndToEndSmokeTests.swift`
- Create: `Sources/VideoUpscaleKit/CommandRunner.swift`
- Create: `Sources/video-upscale/main.swift`

- [ ] **Step 1: Write the failing test**

```swift
func testRunCreatesOutputVideoThroughStubToolchain() throws {
    let result = try runCLIWithStubTools(...)
    XCTAssertTrue(FileManager.default.fileExists(atPath: result.output.path))
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter EndToEndSmokeTests/testRunCreatesOutputVideoThroughStubToolchain`
Expected: FAIL because the runner and executable wiring do not exist yet.

- [ ] **Step 3: Write minimal implementation**

Implement process launching, temp directory management, and final output creation against injected stub binaries.

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter EndToEndSmokeTests/testRunCreatesOutputVideoThroughStubToolchain`
Expected: PASS

### Task 4: Docs + final verification

**Files:**
- Create: `README.md`

- [ ] **Step 1: Document usage and installation assumptions**
- [ ] **Step 2: Document real-binary validation path for quality review**
- [ ] **Step 3: Run `swift test`**
- [ ] **Step 4: Run `swift build`**

## Self-review
- Spec coverage: covers CLI contract, orchestration pipeline, smoke validation, and real-run docs.
- Placeholder scan: no TODO/TBD placeholders remain.
- Type consistency: keep `CLIOptions`, `UpscalePipeline`, and `CommandRunner` naming consistent across tasks.
