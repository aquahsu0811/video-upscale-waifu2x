import Foundation

public enum UpscaleEngine: String, Equatable {
    case realesrgan
    case waifu2x

    var binaryName: String {
        switch self {
        case .realesrgan: return "realesrgan-ncnn-vulkan"
        case .waifu2x: return "waifu2x-ncnn-vulkan"
        }
    }
}

public enum FitMode: String, Equatable {
    case contain
    case cover
    case stretch
}

public enum VideoCodec: String, Equatable {
    case h264
    case hevc
    case prores

    var ffmpegName: String {
        switch self {
        case .h264: return "libx264"
        case .hevc: return "libx265"
        case .prores: return "prores_ks"
        }
    }
}

public enum AudioMode: String, Equatable {
    case copy
    case aac
    case none
}

public enum ResizeMode: Equatable {
    case scale(Int)
    case target(width: Int, height: Int)
}

public struct CLIOptions: Equatable {
    public let inputPath: String
    public let outputPath: String
    public let engine: UpscaleEngine
    public let model: String
    public let resizeMode: ResizeMode
    public let fit: FitMode
    public let codec: VideoCodec
    public let crf: Int
    public let audio: AudioMode
    public let tempDir: String?
    public let keepFrames: Bool

    public init(
        inputPath: String,
        outputPath: String,
        engine: UpscaleEngine,
        model: String,
        resizeMode: ResizeMode,
        fit: FitMode,
        codec: VideoCodec,
        crf: Int,
        audio: AudioMode,
        tempDir: String?,
        keepFrames: Bool
    ) {
        self.inputPath = inputPath
        self.outputPath = outputPath
        self.engine = engine
        self.model = model
        self.resizeMode = resizeMode
        self.fit = fit
        self.codec = codec
        self.crf = crf
        self.audio = audio
        self.tempDir = tempDir
        self.keepFrames = keepFrames
    }

    public static func parse(_ args: [String]) throws -> CLIOptions {
        guard let inputPath = args.first, !inputPath.hasPrefix("--") else {
            throw CLIOptionsError.missingInput
        }

        var outputPath: String?
        var engine: UpscaleEngine = .waifu2x
        var model: String?
        var scale: Int?
        var target: (Int, Int)?
        var fit: FitMode = .contain
        var codec: VideoCodec = .h264
        var crf = 18
        var audio: AudioMode = .copy
        var tempDir: String?
        var keepFrames = false

        var index = 1
        while index < args.count {
            let arg = args[index]
            switch arg {
            case "--output":
                outputPath = try value(after: &index, in: args, for: arg)
            case "--engine":
                let raw = try value(after: &index, in: args, for: arg)
                guard let parsed = UpscaleEngine(rawValue: raw) else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                engine = parsed
            case "--model":
                model = try value(after: &index, in: args, for: arg)
            case "--scale":
                let raw = try value(after: &index, in: args, for: arg)
                guard let parsed = Int(raw), parsed > 0 else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                scale = parsed
            case "--target":
                let raw = try value(after: &index, in: args, for: arg)
                let parts = raw.split(separator: "x")
                guard parts.count == 2,
                      let width = Int(parts[0]),
                      let height = Int(parts[1]),
                      width > 0,
                      height > 0 else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                target = (width, height)
            case "--fit":
                let raw = try value(after: &index, in: args, for: arg)
                guard let parsed = FitMode(rawValue: raw) else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                fit = parsed
            case "--codec":
                let raw = try value(after: &index, in: args, for: arg)
                guard let parsed = VideoCodec(rawValue: raw) else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                codec = parsed
            case "--crf":
                let raw = try value(after: &index, in: args, for: arg)
                guard let parsed = Int(raw) else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                crf = parsed
            case "--audio":
                let raw = try value(after: &index, in: args, for: arg)
                guard let parsed = AudioMode(rawValue: raw) else {
                    throw CLIOptionsError.invalidValue(flag: arg, value: raw)
                }
                audio = parsed
            case "--temp-dir":
                tempDir = try value(after: &index, in: args, for: arg)
            case "--keep-frames":
                keepFrames = true
            default:
                throw CLIOptionsError.unexpectedArgument(arg)
            }
            index += 1
        }

        guard let outputPath else {
            throw CLIOptionsError.missingRequiredFlag("--output")
        }

        guard !(scale != nil && target != nil) else {
            throw CLIOptionsError.scaleAndTargetMutuallyExclusive
        }

        let resizeMode: ResizeMode
        if let scale {
            resizeMode = .scale(scale)
        } else if let target {
            resizeMode = .target(width: target.0, height: target.1)
        } else {
            resizeMode = .scale(2)
        }

        return CLIOptions(
            inputPath: inputPath,
            outputPath: outputPath,
            engine: engine,
            model: model ?? defaultModel(for: engine),
            resizeMode: resizeMode,
            fit: fit,
            codec: codec,
            crf: crf,
            audio: audio,
            tempDir: tempDir,
            keepFrames: keepFrames
        )
    }

    private static func defaultModel(for engine: UpscaleEngine) -> String {
        switch engine {
        case .realesrgan: return "realesr-animevideov3"
        case .waifu2x: return "models-cunet"
        }
    }

    private static func value(after index: inout Int, in args: [String], for flag: String) throws -> String {
        let nextIndex = index + 1
        guard nextIndex < args.count else {
            throw CLIOptionsError.missingValue(flag)
        }
        index = nextIndex
        return args[nextIndex]
    }
}

public enum CLIOptionsError: LocalizedError, Equatable {
    case missingInput
    case missingRequiredFlag(String)
    case missingValue(String)
    case invalidValue(flag: String, value: String)
    case unexpectedArgument(String)
    case scaleAndTargetMutuallyExclusive

    public var errorDescription: String? {
        switch self {
        case .missingInput:
            return "Missing input video path."
        case let .missingRequiredFlag(flag):
            return "Missing required flag \(flag)."
        case let .missingValue(flag):
            return "Missing value for \(flag)."
        case let .invalidValue(flag, value):
            return "Invalid value '\(value)' for \(flag)."
        case let .unexpectedArgument(argument):
            return "Unexpected argument \(argument)."
        case .scaleAndTargetMutuallyExclusive:
            return "--scale and --target cannot be used together."
        }
    }
}
