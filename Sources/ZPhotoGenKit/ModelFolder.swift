import Foundation

/// The outcome of scanning a user-chosen folder for model components.
public struct ModelFolderScan: Sendable {
    public let root: URL
    /// The file chosen for each component that resolved.
    public let resolved: [ModelComponent: ModelCandidate]
    /// Every match per component, so the UI can offer alternatives.
    public let candidates: [ModelComponent: [ModelCandidate]]

    public var missing: [ModelComponent] {
        ModelComponent.allCases.filter { resolved[$0] == nil }
    }

    public var isComplete: Bool { missing.isEmpty }

    /// Components where more than one file matched and a default was picked.
    public var ambiguous: [ModelComponent] {
        ModelComponent.allCases.filter { (candidates[$0]?.count ?? 0) > 1 }
    }

    /// A message naming precisely what is absent and where to get it.
    public var missingDescription: String? {
        guard !isComplete else { return nil }
        let lines = missing.map { "• \($0.displayName) — download \($0.sourceHint)" }
        let noun = missing.count == 1 ? "component is" : "components are"
        return "\(missing.count) required \(noun) missing from \(root.lastPathComponent):\n"
            + lines.joined(separator: "\n")
    }
}

/// Resolves a folder of downloaded files into the three components the runtime
/// needs.
///
/// Selection is deterministic: candidates are ranked by how specifically they
/// match, then by file size descending (larger quantization wins), then by name.
/// Equal inputs always produce the same choice.
public enum ModelFolder {
    /// Files this large or smaller are ignored as weights. Guards against
    /// picking up a config or index file that happens to match on name.
    private static let minimumWeightBytes: Int64 = 1_000_000

    public static func scan(_ root: URL) throws -> ModelFolderScan {
        let files = try weightFiles(in: root)

        var candidates: [ModelComponent: [ModelCandidate]] = [:]
        for component in ModelComponent.allCases {
            let matches = files.compactMap { file -> ModelCandidate? in
                guard let rank = rank(file.url, for: component) else { return nil }
                return ModelCandidate(url: file.url, byteSize: file.size, rank: rank)
            }
            if !matches.isEmpty {
                candidates[component] = matches.sorted(by: preferred)
            }
        }

        let resolved = candidates.compactMapValues(\.first)
        return ModelFolderScan(root: root, resolved: resolved, candidates: candidates)
    }

    /// Ordering that makes selection deterministic and predictable.
    private static func preferred(_ a: ModelCandidate, _ b: ModelCandidate) -> Bool {
        if a.rank != b.rank { return a.rank > b.rank }
        if a.byteSize != b.byteSize { return a.byteSize > b.byteSize }
        return a.filename < b.filename
    }

    private struct FoundFile {
        let url: URL
        let size: Int64
    }

    private static func weightFiles(in root: URL) throws -> [FoundFile] {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ZPhotoGenError.modelFolderUnreadable(root)
        }

        // Shallow plus one level: the Tongyi-MAI VAE arrives inside a `vae/`
        // subdirectory, so a flat scan would miss it.
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let walker = fm.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw ZPhotoGenError.modelFolderUnreadable(root)
        }

        var found: [FoundFile] = []
        for case let url as URL in walker {
            if walker.level > 2 { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            guard size > minimumWeightBytes else { continue }
            let ext = url.pathExtension.lowercased()
            guard ext == "gguf" || ext == "safetensors" else { continue }
            found.append(FoundFile(url: url, size: size))
        }
        return found
    }

    /// Returns how specifically `url` matches `component`, or nil for no match.
    /// Higher is more specific.
    private static func rank(_ url: URL, for component: ModelComponent) -> Int? {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        let parent = url.deletingLastPathComponent().lastPathComponent.lowercased()

        switch component {
        case .diffusionModel:
            guard ext == "gguf", !name.contains("qwen") else { return nil }
            if name.contains("z_image") || name.contains("z-image") { return 2 }
            return nil

        case .textEncoder:
            guard ext == "gguf", name.contains("qwen") else { return nil }
            return name.contains("instruct") ? 2 : 1

        case .vae:
            guard ext == "safetensors" else { return nil }
            if name == "ae.safetensors" { return 3 }
            if parent == "vae" { return 2 }
            if name.contains("vae") { return 1 }
            return nil
        }
    }
}
