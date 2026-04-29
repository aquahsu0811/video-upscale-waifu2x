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

    /// Runs the upscale pipeline, optionally reporting per-step progress.
    /// - Parameter onProgress: Called at each pipeline milestone. May be invoked from a
    ///   background thread during stderr streaming; implementations must be thread-safe.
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
    return Int((pct / 100.0 * Double(total)).rounded())
}
