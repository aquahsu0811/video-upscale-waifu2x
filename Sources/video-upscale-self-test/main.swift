import Foundation
import VideoUpscaleKit

@main
struct VideoUpscaleSelfTest {
    static func main() throws {
        try testRejectsScaleAndTargetTogether()
        try testVideoProbeParsesTotalFrames()
        try testParsesDefaultEngineInvocation()
        try testParsesScaleInvocation()
        try testBuildsDecodeUpscaleEncodeSteps()
        try testExecutableCreatesOutputVideoThroughStubToolchain()
        try testProgressCallbacksFire()
        try testCommandRunnerDrainsBothOutputPipes()
        FileHandle.standardOutput.write(Data("All self-tests passed.\n".utf8))
    }

    private static func testRejectsScaleAndTargetTogether() throws {
        do {
            _ = try CLIOptions.parse([
                "sample.mp4", "--output", "out.mp4", "--scale", "2", "--target", "3840x2160"
            ])
            throw TestFailure("Expected CLIOptions.parse to reject --scale + --target")
        } catch CLIOptionsError.scaleAndTargetMutuallyExclusive {
            return
        } catch {
            throw TestFailure("Unexpected error for mutual exclusion: \(error)")
        }
    }

    private static func testVideoProbeParsesTotalFrames() throws {
        let json = #"{"streams":[{"codec_type":"video","width":1280,"height":720,"avg_frame_rate":"24/1","duration":"10.0"},{"codec_type":"audio"}]}"#
        let probe = try VideoProbe.parse(from: json)
        guard probe.totalFrames == 240 else {
            throw TestFailure("Expected totalFrames 240, got \(probe.totalFrames)")
        }
    }

    private static func testParsesDefaultEngineInvocation() throws {
        let options = try CLIOptions.parse([
            "input.mp4", "--output", "out.mp4"
        ])

        guard options.engine == .waifu2x,
              options.model == "models-cunet",
              options.resizeMode == .scale(2) else {
            throw TestFailure("Default engine invocation parsing assertions failed")
        }
    }

    private static func testParsesScaleInvocation() throws {
        let options = try CLIOptions.parse([
            "input.mp4", "--output", "out.mp4", "--engine", "realesrgan", "--model", "anime", "--scale", "2"
        ])

        guard options.inputPath == "input.mp4",
              options.outputPath == "out.mp4",
              options.engine == .realesrgan,
              options.model == "anime",
              options.resizeMode == .scale(2),
              options.fit == .contain,
              options.codec == .h264,
              options.audio == .copy,
              options.keepFrames == false else {
            throw TestFailure("Scale invocation parsing assertions failed")
        }
    }

    private static func testBuildsDecodeUpscaleEncodeSteps() throws {
        let workDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDir) }

        let inputURL = workDir.appendingPathComponent("input.mp4")
        try Data("video".utf8).write(to: inputURL)

        let options = try CLIOptions.parse([
            inputURL.path,
            "--output", workDir.appendingPathComponent("output.mp4").path,
            "--scale", "2",
            "--engine", "realesrgan",
            "--model", "realesr-animevideov3"
        ])

        let pipeline = UpscalePipeline(toolchain: .init(
            ffprobe: "/usr/local/bin/ffprobe",
            ffmpeg: "/usr/local/bin/ffmpeg",
            realesrgan: "/usr/local/bin/realesrgan-ncnn-vulkan",
            waifu2x: "/usr/local/bin/waifu2x-ncnn-vulkan"
        ))

        let plan = try pipeline.makePlan(
            options: options,
            probe: .init(width: 1920, height: 1080, fps: 24, hasAudio: true, totalFrames: 240),
            workingDirectory: workDir
        )

        let expectedTools = [
            "/usr/local/bin/ffprobe",
            "/usr/local/bin/ffmpeg",
            "/usr/local/bin/realesrgan-ncnn-vulkan",
            "/usr/local/bin/ffmpeg",
        ]
        guard plan.steps.map(\.tool) == expectedTools,
              plan.steps[1].arguments.contains(inputURL.path),
              plan.steps[2].arguments.contains("realesr-animevideov3"),
              plan.steps[3].arguments.contains(workDir.appendingPathComponent("output.mp4").path) else {
            throw TestFailure("Pipeline plan assertions failed")
        }
    }

    private static func testExecutableCreatesOutputVideoThroughStubToolchain() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inputURL = root.appendingPathComponent("input.mp4")
        let outputURL = root.appendingPathComponent("output.mp4")
        try Data("video".utf8).write(to: inputURL)

        let logURL = root.appendingPathComponent("command-log.txt")
        let binDir = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        try makeFFprobeStub(at: binDir.appendingPathComponent("ffprobe"), logURL: logURL)
        try makeFFmpegStub(at: binDir.appendingPathComponent("ffmpeg"), logURL: logURL)
        try makeEngineStub(at: binDir.appendingPathComponent("realesrgan-ncnn-vulkan"), logURL: logURL)
        try makeEngineStub(at: binDir.appendingPathComponent("waifu2x-ncnn-vulkan"), logURL: logURL)

        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent()
            .appendingPathComponent("video-upscale")

        let process = Process()
        process.executableURL = executable
        process.arguments = [
            inputURL.path,
            "--output", outputURL.path,
            "--scale", "2"
        ]
        process.currentDirectoryURL = root
        process.environment = mergedEnvironment(withPathPrefix: binDir.path)

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()
        process.waitUntilExit()

        let stderrText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw TestFailure("CLI exited with \(process.terminationStatus): \(stderrText)")
        }

        let log = try String(contentsOf: logURL)
        guard FileManager.default.fileExists(atPath: outputURL.path),
              log.contains("ffprobe"),
              log.contains("ffmpeg"),
              log.contains("waifu2x-ncnn-vulkan") else {
            throw TestFailure("Executable smoke assertions failed")
        }
    }

    private static func mergedEnvironment(withPathPrefix prefix: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? ""
        env["PATH"] = prefix + (existingPath.isEmpty ? "" : ":" + existingPath)
        return env
    }

    private static func makeFFprobeStub(at url: URL, logURL: URL) throws {
        try makeExecutable(at: url, contents: """
        #!/bin/zsh
        echo ffprobe >> \"\(logURL.path)\"
        echo '{"streams":[{"codec_type":"video","width":1280,"height":720,"avg_frame_rate":"24/1","duration":"10.0"},{"codec_type":"audio"}]}'
        """)
    }

    private static func makeFFmpegStub(at url: URL, logURL: URL) throws {
        try makeExecutable(at: url, contents: """
        #!/bin/zsh
        echo ffmpeg "$@" >> \"\(logURL.path)\"
        last="${@: -1}"
        if [[ "$last" == *"%08d.png" ]]; then
          mkdir -p "$(dirname "$last")"
          outfile=$(printf '%s' "$last" | sed 's/%08d/00000001/')
          touch "$outfile"
        else
          mkdir -p "$(dirname "$last")"
          echo video > "$last"
        fi
        """)
    }

    private static func makeEngineStub(at url: URL, logURL: URL) throws {
        try makeExecutable(at: url, contents: """
        #!/bin/zsh
        echo $(basename "$0") "$@" >> \"\(logURL.path)\"
        inDir=""
        outDir=""
        while [[ $# -gt 0 ]]; do
          case "$1" in
            -i) inDir="$2"; shift 2 ;;
            -o) outDir="$2"; shift 2 ;;
            *) shift ;;
          esac
        done
        mkdir -p "$outDir"
        for file in "$inDir"/*; do
          cp "$file" "$outDir/$(basename "$file")"
        done
        """)
    }

    private static func makeExecutable(at url: URL, contents: String) throws {
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private static func testProgressCallbacksFire() throws {
        final class MockRunner: CommandRunning, @unchecked Sendable {
            private let ffprobeJSON = #"{"streams":[{"codec_type":"video","width":1280,"height":720,"avg_frame_rate":"24/1","duration":"5.0"},{"codec_type":"audio"}]}"#

            func run(_ step: CommandStep, currentDirectory: URL?, stderrHandler: (@Sendable (String) -> Void)?) throws -> CommandResult {
                if step.tool.hasSuffix("ffprobe") || step.arguments.first == "ffprobe" {
                    return .init(stdout: ffprobeJSON, stderr: "", exitCode: 0)
                }
                if step.arguments.contains("-vsync") {
                    if let patternArg = step.arguments.last, patternArg.contains("frame_%08d.png") {
                        let framesDir = URL(fileURLWithPath: patternArg).deletingLastPathComponent()
                        try? FileManager.default.createDirectory(at: framesDir, withIntermediateDirectories: true)
                        try? Data().write(to: framesDir.appendingPathComponent("frame_00000001.png"))
                    }
                    stderrHandler?("frame=  12")
                    return .init(stdout: "", stderr: "", exitCode: 0)
                }
                if step.tool.hasSuffix("realesrgan-ncnn-vulkan") || step.tool.hasSuffix("waifu2x-ncnn-vulkan") {
                    stderrHandler?("50.00%")
                    stderrHandler?("100.00%")
                    return .init(stdout: "", stderr: "", exitCode: 0)
                }
                stderrHandler?("frame=  12")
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

        let ffmpegFrameEvents = collector.events.filter { ($0.stepIndex == 2 || $0.stepIndex == 4) && ($0.framesCompleted ?? 0) > 0 }
        guard !ffmpegFrameEvents.isEmpty else {
            throw TestFailure("Expected ffmpeg frame-count events for steps 2/4")
        }

        let engineFrameEvents = collector.events.filter { $0.stepIndex == 3 && ($0.framesCompleted ?? 0) > 0 }
        guard !engineFrameEvents.isEmpty else {
            throw TestFailure("Expected engine frame-count events for step 3")
        }
    }

    private static func testCommandRunnerDrainsBothOutputPipes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let scriptURL = root.appendingPathComponent("flood-output.zsh")
        try makeExecutable(at: scriptURL, contents: """
        #!/bin/zsh
        dd if=/dev/zero bs=131072 count=1 status=none | tr '\\0' 'O'
        dd if=/dev/zero bs=131072 count=1 status=none | tr '\\0' 'E' >&2
        """)

        let result = try SystemCommandRunner().run(
            .init(tool: scriptURL.path, arguments: []),
            currentDirectory: root,
            stderrHandler: nil
        )

        guard result.exitCode == 0,
              result.stdout.count == 131072,
              result.stderr.count == 131072 else {
            throw TestFailure(
                "Expected drained stdout/stderr payloads, got stdout=\(result.stdout.count) stderr=\(result.stderr.count) exit=\(result.exitCode)"
            )
        }
    }
}

struct TestFailure: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}
