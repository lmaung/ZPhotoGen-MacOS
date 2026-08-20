import Foundation
import Testing
@testable import ZPhotoGenKit

/// These cover folder resolution only, which is pure Swift — no models, no GPU,
/// no library calls. Component selection is the part most likely to silently
/// pick the wrong file, so it is the part worth pinning down.
struct ModelFolderTests {

    /// Files must clear the weight-size floor to be considered, so fixtures are
    /// padded rather than empty.
    private func makeFolder(_ files: [String: Int]) throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("zphotogen-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (relative, megabytes) in files {
            let url = root.appendingPathComponent(relative)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(count: megabytes * 1_000_000).write(to: url)
        }
        return root
    }

    @Test func resolvesTheThreeComponents() throws {
        let root = try makeFolder([
            "z_image_turbo-Q8_0.gguf": 7,
            "Qwen3-4B-Instruct-2507-Q4_K_M.gguf": 3,
            "vae/diffusion_pytorch_model.safetensors": 2,
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(scan.isComplete)
        #expect(scan.missing.isEmpty)
        #expect(scan.resolved[.diffusionModel]?.filename == "z_image_turbo-Q8_0.gguf")
        #expect(scan.resolved[.textEncoder]?.filename == "Qwen3-4B-Instruct-2507-Q4_K_M.gguf")
        #expect(scan.resolved[.vae]?.filename == "diffusion_pytorch_model.safetensors")
    }

    /// The encoder is also a .gguf; matching on extension alone would let it be
    /// chosen as the diffusion model.
    @Test func doesNotMistakeTheEncoderForTheDiffusionModel() throws {
        let root = try makeFolder(["Qwen3-4B-Instruct-2507-Q4_K_M.gguf": 3])
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(scan.resolved[.diffusionModel] == nil)
        #expect(scan.resolved[.textEncoder] != nil)
    }

    @Test func prefersLargerQuantizationWhenSeveralMatch() throws {
        let root = try makeFolder([
            "z_image_turbo-Q2_K.gguf": 3,
            "z_image_turbo-Q8_0.gguf": 7,
            "z_image_turbo-Q4_0.gguf": 4,
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(scan.resolved[.diffusionModel]?.filename == "z_image_turbo-Q8_0.gguf")
        #expect(scan.candidates[.diffusionModel]?.count == 3)
        #expect(scan.ambiguous.contains(.diffusionModel))
    }

    @Test func selectionIsStableAcrossRepeatedScans() throws {
        let root = try makeFolder([
            "z_image_turbo-Q6_K.gguf": 6,
            "z_image_turbo-Q5_0.gguf": 6,
            "Qwen3-4B-Instruct-2507-Q4_K_M.gguf": 3,
            "vae/diffusion_pytorch_model.safetensors": 2,
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try ModelFolder.scan(root)
        for _ in 0..<5 {
            let again = try ModelFolder.scan(root)
            #expect(again.resolved[.diffusionModel] == first.resolved[.diffusionModel])
            #expect(again.resolved[.vae] == first.resolved[.vae])
        }
    }

    @Test func aeSafetensorsOutranksTheSubdirectoryVAE() throws {
        let root = try makeFolder([
            "ae.safetensors": 2,
            "vae/diffusion_pytorch_model.safetensors": 2,
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(scan.resolved[.vae]?.filename == "ae.safetensors")
    }

    @Test func reportsWhatIsMissingAndWhereToGetIt() throws {
        let root = try makeFolder(["z_image_turbo-Q8_0.gguf": 7])
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(!scan.isComplete)
        #expect(scan.missing.count == 2)
        let description = try #require(scan.missingDescription)
        #expect(description.contains("text encoder"))
        #expect(description.contains("VAE"))
        #expect(description.contains("unsloth"))
    }

    /// Config and index files sit beside the weights and match on name.
    @Test func ignoresSmallNonWeightFiles() throws {
        let root = try makeFolder([
            "z_image_turbo-Q8_0.gguf": 7,
            "vae/diffusion_pytorch_model.safetensors": 2,
        ])
        try Data("{}".utf8).write(to: root.appendingPathComponent("vae/config.json"))
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(scan.candidates[.vae]?.count == 1)
    }

    @Test func rejectsAMissingFolder() throws {
        let missing = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("zphotogen-does-not-exist-\(UUID().uuidString)")

        #expect(throws: ZPhotoGenError.self) {
            _ = try ModelFolder.scan(missing)
        }
    }

    @Test func parsesQuantizationLabels() throws {
        let root = try makeFolder(["z_image_turbo-Q4_K.gguf": 4])
        defer { try? FileManager.default.removeItem(at: root) }

        let scan = try ModelFolder.scan(root)

        #expect(scan.resolved[.diffusionModel]?.quantization == "Q4_K")
    }
}
