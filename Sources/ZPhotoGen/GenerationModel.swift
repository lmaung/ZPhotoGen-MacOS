import Foundation
import AppKit
import SwiftUI
import Combine
import ImageIO
import UniformTypeIdentifiers
import ZPhotoGenKit

/// What the app is doing right now, as far as the UI is concerned.
enum EngineState: Equatable {
    case noFolder
    case incomplete(String)
    case ready
    case loading
    case generating
    case failed(String)

    var canGenerate: Bool {
        switch self {
        case .ready, .failed: return true
        default: return false
        }
    }

    var isBusy: Bool {
        self == .loading || self == .generating
    }
}

/// Uses `ObservableObject` rather than `@Observable` deliberately: SwiftUI's
/// `@State` and `@Bindable` are macro-backed, and `SwiftUIMacros` ships only
/// with Xcode, not Command Line Tools. `@StateObject` and `@ObservedObject` are
/// ordinary property wrappers and build anywhere.
@MainActor
final class GenerationModel: ObservableObject {
    // Folder and model resolution
    @Published var folderURL: URL?
    @Published var scan: ModelFolderScan?
    @Published var state: EngineState = .noFolder

    // Generation settings
    @Published var prompt: String = ""
    @Published var steps: Double = 9
    @Published var width: Int = 1024
    @Published var height: Int = 1024
    @Published var seedText: String = ""
    @Published var lockSeed: Bool = false

    // Live generation state
    @Published var progress: GenerationProgress?
    @Published var image: CGImage?
    @Published var lastSeed: Int64?
    @Published var lastDuration: TimeInterval?

    // Diagnostics. Silent capability fallbacks — a disabled Metal tensor API,
    // a GGUF in the wrong format — only ever appear in the library's own log.
    @Published var logLines: [String] = []
    @Published var showLog: Bool = false

    private var engine: GenerationEngine?
    private let store = ModelFolderStore()

    private static let maximumLogLines = 500

    init() {
        RuntimeLog.shared.start { [weak self] level, message in
            guard level != .debug else { return }
            Task { @MainActor in self?.append(log: message) }
        }

        // AppKit's terminate: calls exit() without deallocating Swift objects,
        // so the engine's context would never be freed. ggml asserts at static
        // destruction that every Metal resource has been released and aborts
        // the process, which surfaces to the user as a crash on quit.
        // Observers run synchronously, so this completes before exit.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { _ in
            RuntimeShutdown.releaseAllResources()
        }
    }

    private func append(log message: String) {
        logLines.append(message)
        if logLines.count > Self.maximumLogLines {
            logLines.removeFirst(logLines.count - Self.maximumLogLines)
        }
    }

    // MARK: - Folder

    func restoreSavedFolder() {
        guard let url = store.restore() else { return }
        select(folder: url, remember: false)
    }

    func select(folder url: URL, remember: Bool = true) {
        if remember { store.adopt(url) }
        folderURL = url
        engine = nil
        image = nil

        do {
            let scan = try ModelFolder.scan(url)
            self.scan = scan
            if scan.isComplete {
                state = .ready
                engine = try GenerationEngine(scan: scan)
            } else {
                state = .incomplete(scan.missingDescription ?? "The folder is incomplete.")
            }
        } catch {
            self.scan = nil
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - Generation

    func generate() {
        guard let engine, state.canGenerate else { return }

        let seed = Int64(seedText.trimmingCharacters(in: .whitespaces)) ?? -1
        // Snap before generating so the UI shows what will actually be made.
        let size = ImageSize(width: width, height: height)
        width = size.width
        height = size.height

        let settings = GenerationSettings(
            prompt: prompt,
            size: size,
            steps: Int(steps),
            seed: lockSeed ? seed : -1
        )

        progress = nil
        state = .loading

        Task {
            do {
                // Loading is separate so the first run can say "loading" rather
                // than appearing to stall for several seconds on "generating".
                try await engine.load()
                state = .generating

                let result = try await engine.generate(settings) { [weak self] update in
                    Task { @MainActor in self?.progress = update }
                }

                image = result.makeCGImage()
                lastSeed = result.seed
                lastDuration = result.duration
                seedText = String(result.seed)
                progress = nil
                state = .ready
            } catch {
                progress = nil
                state = .failed(error.localizedDescription)
            }
        }
    }

    func cancel() {
        engine?.cancel()
    }

    // MARK: - Size

    var size: ImageSize { ImageSize(width: width, height: height) }

    /// True when the typed values will be adjusted before use.
    var sizeWillSnap: Bool {
        !ImageSize.isAligned(width) || !ImageSize.isAligned(height)
            || width != size.width || height != size.height
    }

    var matchingPreset: SizePreset? { SizePreset.matching(size) }

    func apply(_ preset: SizePreset) {
        width = preset.size.width
        height = preset.size.height
    }

    func swapOrientation() {
        let w = width
        width = height
        height = w
    }

    /// Rough cost signal relative to the 1024x1024 baseline that was measured.
    var relativeCost: Double {
        size.megapixels / (1024.0 * 1024.0 / 1_000_000)
    }

    // MARK: - Saving

    func pngData() -> Data? {
        image?.pngData()
    }
}

extension CGImage {
    /// Encodes directly, so saving does not depend on retaining the raw buffer.
    func pngData() -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, self, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
