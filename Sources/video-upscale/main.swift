import Foundation
import VideoUpscaleKit

@main
struct VideoUpscaleCommand {
    static func main() {
        do {
            let options = try CLIOptions.parse(Array(CommandLine.arguments.dropFirst()))
            let pipeline = UpscalePipeline(toolchain: .systemDefault())
            let result = try pipeline.run(options: options, workingDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            FileHandle.standardOutput.write(Data("Created upscaled video at \(result.outputURL.path)\n".utf8))
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
