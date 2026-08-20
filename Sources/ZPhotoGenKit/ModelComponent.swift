import Foundation

/// One of the three artifacts Z-Image-Turbo needs.
///
/// stable-diffusion.cpp takes an explicit path per component rather than a
/// directory, so resolving a user-chosen folder into these three roles is our
/// job, not the library's.
public enum ModelComponent: String, CaseIterable, Sendable {
    /// The Z-Image-Turbo transformer, quantized to GGUF.
    case diffusionModel
    /// The Qwen3-4B-Instruct text encoder, quantized to GGUF.
    case textEncoder
    /// The autoencoder, as `ae.safetensors` or the Tongyi-MAI VAE.
    case vae

    public var displayName: String {
        switch self {
        case .diffusionModel: return "diffusion model"
        case .textEncoder: return "text encoder"
        case .vae: return "VAE"
        }
    }

    /// What the user should download when this component is missing.
    public var sourceHint: String {
        switch self {
        case .diffusionModel:
            return "a Z-Image-Turbo GGUF from leejet/Z-Image-Turbo-GGUF"
        case .textEncoder:
            return "Qwen3-4B-Instruct-2507 GGUF from unsloth/Qwen3-4B-Instruct-2507-GGUF"
        case .vae:
            return "the VAE from Tongyi-MAI/Z-Image-Turbo (vae/diffusion_pytorch_model.safetensors)"
        }
    }
}

/// A file in the model folder that matched a component's rules.
public struct ModelCandidate: Sendable, Equatable {
    public let url: URL
    public let byteSize: Int64
    /// Higher wins when several files match the same component.
    let rank: Int

    public var filename: String { url.lastPathComponent }

    /// Quantization label parsed from the filename, e.g. `Q8_0`, when present.
    public var quantization: String? {
        let name = url.deletingPathExtension().lastPathComponent
        for part in name.split(separator: "-").reversed() {
            let token = String(part).uppercased()
            if token.hasPrefix("Q"), token.dropFirst().first?.isNumber == true {
                return token
            }
        }
        return nil
    }
}
