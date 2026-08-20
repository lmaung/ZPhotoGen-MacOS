import Foundation
import CSDBridge

/// Owns a loaded stable-diffusion.cpp context and runs generations against it.
///
/// An actor because the library's progress callback is process-global rather
/// than per-context: two concurrent generations would interleave their progress
/// into each other. Serializing here keeps that correct without a lock at every
/// call site.
public actor GenerationEngine {
    /// Owns the C context so its lifetime is ARC's business.
    ///
    /// `OpaquePointer` is not Sendable, which correctly blocks passing the raw
    /// pointer into the work queue and blocks touching it from a nonisolated
    /// deinit. Boxing it puts the unsafety in one audited place: the pointer is
    /// only ever used from `workQueue`, and `free_sd_ctx` runs exactly once when
    /// the last reference goes.
    final class Context: @unchecked Sendable {
        let pointer: OpaquePointer
        private var freed = false
        private let lock = NSLock()

        init(_ pointer: OpaquePointer) {
            self.pointer = pointer
            ContextRegistry.shared.register(self)
        }

        /// Frees the underlying context exactly once, from deinit or from an
        /// explicit shutdown, whichever happens first.
        func release() {
            lock.lock()
            let alreadyFreed = freed
            freed = true
            lock.unlock()
            guard !alreadyFreed else { return }
            ContextRegistry.shared.unregister(self)
            free_sd_ctx(pointer)
        }

        func requestCancel() {
            lock.lock(); defer { lock.unlock() }
            guard !freed else { return }
            sd_cancel_generation(pointer, SD_CANCEL_ALL)
        }

        deinit { release() }
    }

    private var context: Context?
    private let paths: ResolvedPaths
    /// `generate_image` blocks for the whole run, so it cannot occupy the
    /// actor's executor or cancellation could never be delivered.
    private let workQueue = DispatchQueue(label: "com.zphotogen.generation", qos: .userInitiated)

    struct ResolvedPaths {
        let diffusionModel: String
        let textEncoder: String
        let vae: String
    }

    /// - Throws: `ZPhotoGenError.incompleteModelFolder` when the scan is missing
    ///   a component, naming which one and where to get it.
    public init(scan: ModelFolderScan) throws {
        guard scan.isComplete,
              let diffusion = scan.resolved[.diffusionModel],
              let encoder = scan.resolved[.textEncoder],
              let vae = scan.resolved[.vae]
        else {
            throw ZPhotoGenError.incompleteModelFolder(
                scan.missingDescription ?? "The model folder is incomplete."
            )
        }
        self.paths = ResolvedPaths(
            diffusionModel: diffusion.url.path,
            textEncoder: encoder.url.path,
            vae: vae.url.path
        )
    }

    /// Loads the models. Slow — several seconds and many gigabytes — so it is
    /// separate from `init` and can be driven from a loading state in the UI.
    public func load() throws {
        guard context == nil else { return }

        var params = sd_ctx_params_t()
        sd_ctx_params_init(&params)

        try paths.diffusionModel.withCStringPointer { diffusion in
            try paths.textEncoder.withCStringPointer { encoder in
                try paths.vae.withCStringPointer { vae in
                    params.diffusion_model_path = diffusion
                    params.llm_path = encoder
                    params.vae_path = vae
                    // n_threads is deliberately left at the library default.
                    // It uses hw.perflevel0.physicalcpu — performance cores only,
                    // 6 on an M5 Max — whereas activeProcessorCount reports all 18
                    // and drags the 12 efficiency cores into the pool. Overriding
                    // it cost roughly 50% throughput.
                    // Flash attention in the diffusion model only; measured as a
                    // win on Metal and matches the validated CLI configuration.
                    params.diffusion_flash_attn = true
                    // Deliberately leaving `max_vram` at its default. Parameter
                    // offload is a discrete-GPU optimization: on Apple Silicon's
                    // unified memory it duplicates residency, measured at 17.1GB
                    // peak versus 11.2GB without, for no speed gain.

                    if let dump = sd_ctx_params_to_str(&params) {
                        RuntimeLog.shared.deliver(.info, "ctx params: " + String(cString: dump))
                        free(dump)
                    }
                    guard let ctx = new_sd_ctx(&params) else {
                        throw ZPhotoGenError.contextCreationFailed
                    }
                    self.context = Context(ctx)
                }
            }
        }
    }

    /// Requests that an in-flight generation stop. Safe to call when idle.
    public nonisolated func cancel() {
        Task { await self.requestCancel() }
    }

    private func requestCancel() {
        guard let context else { return }
        sd_cancel_generation(context.pointer, SD_CANCEL_ALL)
    }

    /// Generates one image.
    ///
    /// - Parameter onProgress: called per sampling step, off the main actor.
    public func generate(
        _ settings: GenerationSettings,
        onProgress: (@Sendable (GenerationProgress) -> Void)? = nil
    ) async throws -> GeneratedImage {
        if context == nil { try load() }
        guard let context else { throw ZPhotoGenError.contextCreationFailed }

        // Resolve the seed here rather than letting the library pick, so the
        // caller can record and reproduce it.
        let seed = settings.seed >= 0 ? settings.seed : Int64.random(in: 0...Int64(UInt32.max))

        ProgressRelay.shared.install(onProgress)
        ContextRegistry.shared.beginGeneration()
        defer {
            ProgressRelay.shared.clear()
            ContextRegistry.shared.endGeneration()
        }

        let started = Date()

        return try await withCheckedThrowingContinuation { continuation in
            workQueue.async {
                do {
                    let result = try Self.runBlocking(
                        context: context.pointer,
                        settings: settings,
                        seed: seed,
                        started: started
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func runBlocking(
        context: OpaquePointer,
        settings: GenerationSettings,
        seed: Int64,
        started: Date
    ) throws -> GeneratedImage {
        var params = sd_img_gen_params_t()
        sd_img_gen_params_init(&params)

        var images: UnsafeMutablePointer<sd_image_t>?
        var count: Int32 = 0
        var ok = false

        settings.prompt.withCStringPointer { prompt in
            settings.negativePrompt.withCStringPointer { negative in
                params.prompt = prompt
                params.negative_prompt = negative
                params.width = Int32(settings.size.width)
                params.height = Int32(settings.size.height)
                params.seed = seed
                params.batch_count = 1
                params.sample_params.sample_steps = Int32(settings.steps)
                // `sd_img_gen_params_init` leaves these as sentinels for the
                // caller to resolve. The sampler and scheduler that suit a model
                // are model-specific, so ask the loaded context rather than
                // guessing — leaving the sentinels in place cost ~50% throughput
                // on Z-Image (6.9s/step versus 4.4s/step).
                if params.sample_params.sample_method == SAMPLE_METHOD_COUNT {
                    params.sample_params.sample_method = sd_get_default_sample_method(context)
                }
                if params.sample_params.scheduler == SCHEDULER_COUNT {
                    params.sample_params.scheduler = sd_get_default_scheduler(
                        context, params.sample_params.sample_method
                    )
                }
                // Z-Image-Turbo is distilled: text CFG stays at 1.0, which
                // disables classifier-free guidance rather than weakening it.
                params.sample_params.guidance.txt_cfg = settings.cfgScale
                if let dump = sd_img_gen_params_to_str(&params) {
                    RuntimeLog.shared.deliver(.info, "img_gen params: " + String(cString: dump))
                    free(dump)
                }
                ok = generate_image(context, &params, &images, &count)
            }
        }

        guard ok, let images, count > 0 else {
            throw ZPhotoGenError.generationFailed
        }
        defer { free_sd_images(images, count) }

        let first = images[0]
        guard let data = first.data else { throw ZPhotoGenError.generationFailed }

        let byteCount = Int(first.width) * Int(first.height) * Int(first.channel)
        return GeneratedImage(
            width: Int(first.width),
            height: Int(first.height),
            channels: Int(first.channel),
            pixels: Data(bytes: data, count: byteCount),
            seed: seed,
            duration: Date().timeIntervalSince(started)
        )
    }
}

// MARK: - Progress bridging

/// Bridges the library's global C progress callback to a Swift closure.
///
/// `sd_set_progress_callback` takes a bare C function pointer, which cannot
/// capture context, so the closure lives here and the trampoline reads it.
final class ProgressRelay: @unchecked Sendable {
    static let shared = ProgressRelay()

    private let lock = NSLock()
    private var handler: (@Sendable (GenerationProgress) -> Void)?

    private init() {
        sd_set_progress_callback({ step, steps, time, _ in
            ProgressRelay.shared.deliver(
                GenerationProgress(
                    step: Int(step),
                    totalSteps: Int(steps),
                    stepDuration: Double(time)
                )
            )
        }, nil)
    }

    func install(_ handler: (@Sendable (GenerationProgress) -> Void)?) {
        lock.lock(); defer { lock.unlock() }
        self.handler = handler
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        handler = nil
    }

    fileprivate func deliver(_ progress: GenerationProgress) {
        lock.lock()
        let handler = self.handler
        lock.unlock()
        handler?(progress)
    }
}

// MARK: - C string lifetime

extension String {
    /// Runs `body` with a C string valid for its duration.
    ///
    /// `withCString` alone nests badly across several strings that must all stay
    /// alive until one call; this keeps that readable.
    func withCStringPointer<R>(_ body: (UnsafePointer<CChar>) throws -> R) rethrows -> R {
        try withCString { try body($0) }
    }
}


// MARK: - Shutdown

/// Tracks live contexts so they can be released deterministically at exit.
///
/// ggml asserts in `ggml_metal_rsets_free` that every Metal resource has been
/// released before the process exits. AppKit's `terminate:` calls `exit()`
/// without deallocating Swift objects, so an app that simply holds an engine
/// never runs `free_sd_ctx` and aborts during static destruction. A command-line
/// tool escapes this only because its engine goes out of scope first.
final class ContextRegistry: @unchecked Sendable {
    static let shared = ContextRegistry()

    private let lock = NSLock()
    private var contexts: [ObjectIdentifier: GenerationEngine.Context] = [:]
    private var activeGenerations = 0

    private init() {}

    func register(_ context: GenerationEngine.Context) {
        lock.lock(); defer { lock.unlock() }
        contexts[ObjectIdentifier(context)] = context
    }

    func unregister(_ context: GenerationEngine.Context) {
        lock.lock(); defer { lock.unlock() }
        contexts.removeValue(forKey: ObjectIdentifier(context))
    }

    func beginGeneration() {
        lock.lock(); defer { lock.unlock() }
        activeGenerations += 1
    }

    func endGeneration() {
        lock.lock(); defer { lock.unlock() }
        activeGenerations = max(0, activeGenerations - 1)
    }

    private var hasActiveGeneration: Bool {
        lock.lock(); defer { lock.unlock() }
        return activeGenerations > 0
    }

    private var liveContexts: [GenerationEngine.Context] {
        lock.lock(); defer { lock.unlock() }
        return Array(contexts.values)
    }

    /// Cancels anything in flight and frees every live context.
    ///
    /// Blocking is intentional: it must finish before the process exits.
    /// `waitLimit` bounds the wait so a wedged generation delays quitting
    /// rather than preventing it.
    func shutdown(waitLimit: TimeInterval) {
        let contexts = liveContexts
        guard !contexts.isEmpty else { return }

        for context in contexts {
            context.requestCancel()
        }

        let deadline = Date().addingTimeInterval(waitLimit)
        while hasActiveGeneration && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }

        for context in contexts {
            context.release()
        }
    }
}

/// Releases every GPU resource the runtime holds.
///
/// Call this before the process exits. An AppKit application must do so
/// explicitly, because `terminate:` bypasses deinitialisation entirely.
public enum RuntimeShutdown {
    public static func releaseAllResources(waitLimit: TimeInterval = 5) {
        ContextRegistry.shared.shutdown(waitLimit: waitLimit)
    }
}
