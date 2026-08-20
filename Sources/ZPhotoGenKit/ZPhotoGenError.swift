import Foundation

public enum ZPhotoGenError: Error, LocalizedError {
    case modelFolderUnreadable(URL)
    case incompleteModelFolder(String)
    case contextCreationFailed
    case generationFailed
    case cancelled
    case imageEncodingFailed

    public var errorDescription: String? {
        switch self {
        case .modelFolderUnreadable(let url):
            return "Cannot read the model folder at \(url.path)."
        case .incompleteModelFolder(let detail):
            return detail
        case .contextCreationFailed:
            return "stable-diffusion.cpp could not load the models. "
                + "Check that the files are stable-diffusion.cpp GGUF conversions "
                + "(leejet), not ComfyUI or Diffusers builds."
        case .generationFailed:
            return "Image generation failed."
        case .cancelled:
            return "Generation was cancelled."
        case .imageEncodingFailed:
            return "The generated image could not be encoded as PNG."
        }
    }
}
