# Autopilot Implementation Plan — macos-video-upscale-cli

1. Create a Swift package with a library target (`VideoUpscaleKit`) and executable target (`video-upscale`).
2. Write failing tests first for argument parsing and pipeline command planning.
3. Implement minimal CLI parsing and validation.
4. Add process orchestration for ffprobe/ffmpeg/engine commands with dependency injection for tests.
5. Add an end-to-end smoke test using stub shell scripts that emulate ffprobe, ffmpeg, and the engine.
6. Document real-world usage, installation assumptions, and manual quality validation.
7. Run `swift test` and `swift build`, then summarize remaining real-binary risks.
