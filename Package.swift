// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "video-upscale",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "VideoUpscaleKit", targets: ["VideoUpscaleKit"]),
        .executable(name: "video-upscale", targets: ["video-upscale"]),
        .executable(name: "video-upscale-self-test", targets: ["video-upscale-self-test"]),
    ],
    targets: [
        .target(name: "VideoUpscaleKit"),
        .executableTarget(name: "video-upscale", dependencies: ["VideoUpscaleKit"]),
        .executableTarget(name: "video-upscale-self-test", dependencies: ["VideoUpscaleKit"]),
    ]
)
