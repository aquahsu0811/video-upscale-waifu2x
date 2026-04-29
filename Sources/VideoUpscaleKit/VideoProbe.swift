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
