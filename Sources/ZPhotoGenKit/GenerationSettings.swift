import Foundation

/// Parameters for one image generation.
///
/// Defaults are the validated Z-Image-Turbo configuration: a turbo model wants
/// few steps and no classifier-free guidance, which is why `cfgScale` is 1.0
/// rather than the library default of 7.0.
public struct GenerationSettings: Sendable, Equatable {
    public var prompt: String
    public var negativePrompt: String
    /// Snapped to valid dimensions on assignment; see `ImageSize`.
    public var size: ImageSize
    public var steps: Int
    public var cfgScale: Float
    /// A negative seed asks the engine to choose one randomly.
    public var seed: Int64
    /// Flash attention in the diffusion model. Measured as a clear win on Metal.
    public var useFlashAttention: Bool

    public init(
        prompt: String,
        negativePrompt: String = "",
        size: ImageSize = ImageSize(width: 1024, height: 1024),
        steps: Int = 9,
        cfgScale: Float = 1.0,
        seed: Int64 = -1,
        useFlashAttention: Bool = true
    ) {
        self.prompt = prompt
        self.negativePrompt = negativePrompt
        self.size = size
        self.steps = steps
        self.cfgScale = cfgScale
        self.seed = seed
        self.useFlashAttention = useFlashAttention
    }
}

/// Progress for a generation in flight.
public struct GenerationProgress: Sendable, Equatable {
    public let step: Int
    public let totalSteps: Int
    /// Seconds spent on the most recent step.
    public let stepDuration: Double

    public var fraction: Double {
        totalSteps > 0 ? Double(step) / Double(totalSteps) : 0
    }
}

/// A finished image plus what it cost to make.
public struct GeneratedImage: Sendable {
    public let width: Int
    public let height: Int
    public let channels: Int
    /// Raw interleaved 8-bit samples, `width * height * channels` bytes.
    public let pixels: Data
    public let seed: Int64
    public let duration: TimeInterval
}
