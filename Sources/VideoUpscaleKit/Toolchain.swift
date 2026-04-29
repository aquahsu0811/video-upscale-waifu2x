import Foundation

public struct Toolchain: Equatable {
    public let ffprobe: String
    public let ffmpeg: String
    public let realesrgan: String
    public let waifu2x: String

    public init(ffprobe: String, ffmpeg: String, realesrgan: String, waifu2x: String) {
        self.ffprobe = ffprobe
        self.ffmpeg = ffmpeg
        self.realesrgan = realesrgan
        self.waifu2x = waifu2x
    }

    public static func systemDefault() -> Toolchain {
        Toolchain(
            ffprobe: "/usr/bin/env",
            ffmpeg: "/usr/bin/env",
            realesrgan: "/usr/bin/env",
            waifu2x: "/usr/bin/env"
        )
    }

    public func command(for engine: UpscaleEngine) -> String {
        switch engine {
        case .realesrgan: return realesrgan
        case .waifu2x: return waifu2x
        }
    }

    public func argumentsPrefix(for engine: UpscaleEngine) -> [String] {
        let tool = command(for: engine)
        guard tool == "/usr/bin/env" else { return [] }
        return [engine.binaryName]
    }

    public var ffmpegArgumentsPrefix: [String] {
        ffmpeg == "/usr/bin/env" ? ["ffmpeg"] : []
    }

    public var ffprobeArgumentsPrefix: [String] {
        ffprobe == "/usr/bin/env" ? ["ffprobe"] : []
    }
}
