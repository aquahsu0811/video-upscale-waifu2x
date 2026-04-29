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
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) {
        self.onLine = onLine
    }

    func feed(_ chunk: String) {
        let completedLines = lock.withLock {
            full += chunk
            pending += chunk
            var parts = pending.components(separatedBy: CharacterSet(charactersIn: "\r\n"))
            pending = parts.removeLast()
            return parts
        }
        completedLines.forEach { onLine?($0) }
    }

    func finalize() {
        let last = lock.withLock {
            let l = pending
            pending = ""
            return l
        }
        if !last.isEmpty { onLine?(last) }
    }

    var text: String {
        lock.withLock { full }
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

        let stderrReader = StderrReader(onLine: stderrHandler)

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
