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
            let filled = min(Int(pct * 20), 20)
            let b = String(repeating: "█", count: filled) + String(repeating: "░", count: 20 - filled)
            bar = " [\(b)] \(min(Int(pct * 100), 100))%  (\(done)/\(total))"
        } else {
            bar = ""
        }
        print("\r[\(p.stepIndex)/\(p.stepTotal)] \(p.stepName)\(bar)", terminator: "")
        fflush(stdout)
    }

    func finish() {
        print("")
        fflush(stdout)
    }
}
