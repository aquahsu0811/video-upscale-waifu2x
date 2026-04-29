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
    func run(_ step: CommandStep, currentDirectory: URL?) throws -> CommandResult
}

public final class SystemCommandRunner: CommandRunning {
    public init() {}

    public func run(_ step: CommandStep, currentDirectory: URL?) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: step.tool)
        process.arguments = step.arguments
        process.currentDirectoryURL = currentDirectory

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw CommandRunnerError.failedToLaunch(step: step, underlyingMessage: error.localizedDescription)
        }
        process.waitUntilExit()

        let stdout = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw CommandRunnerError.nonZeroExit(step: step, result: .init(stdout: stdout, stderr: stderr, exitCode: process.terminationStatus))
        }

        return .init(stdout: stdout, stderr: stderr, exitCode: process.terminationStatus)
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
