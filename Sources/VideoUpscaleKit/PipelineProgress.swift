// Sources/VideoUpscaleKit/PipelineProgress.swift
import Foundation

public struct PipelineProgress: Equatable, Sendable {
    public let stepIndex: Int
    public let stepTotal: Int
    public let stepName: String
    public let framesCompleted: Int?
    public let framesTotal: Int?

    public init(
        stepIndex: Int,
        stepTotal: Int,
        stepName: String,
        framesCompleted: Int? = nil,
        framesTotal: Int? = nil
    ) {
        self.stepIndex = stepIndex
        self.stepTotal = stepTotal
        self.stepName = stepName
        self.framesCompleted = framesCompleted
        self.framesTotal = framesTotal
    }
}
