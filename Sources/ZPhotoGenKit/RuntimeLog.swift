import Foundation
import CSDBridge

/// Severity as reported by stable-diffusion.cpp.
public enum RuntimeLogLevel: Sendable {
    case debug, info, warn, error

    init(_ raw: sd_log_level_t) {
        switch raw {
        case SD_LOG_DEBUG: self = .debug
        case SD_LOG_INFO: self = .info
        case SD_LOG_WARN: self = .warn
        default: self = .error
        }
    }
}

/// Routes the library's log output into Swift.
///
/// Worth having beyond debugging: load failures — a GGUF built for ComfyUI, a
/// VAE in an unexpected layout — surface here and nowhere else, so this is how
/// the app explains what went wrong instead of showing a bare failure.
public final class RuntimeLog: @unchecked Sendable {
    public static let shared = RuntimeLog()

    private let lock = NSLock()
    private var handler: (@Sendable (RuntimeLogLevel, String) -> Void)?

    private init() {}

    /// Starts forwarding library logs. Call once, early.
    public func start(_ handler: @escaping @Sendable (RuntimeLogLevel, String) -> Void) {
        lock.lock()
        self.handler = handler
        lock.unlock()

        sd_set_log_callback({ level, text, _ in
            guard let text else { return }
            let message = String(cString: text).trimmingCharacters(in: .newlines)
            guard !message.isEmpty else { return }
            RuntimeLog.shared.deliver(RuntimeLogLevel(level), message)
        }, nil)
    }

    public func stop() {
        lock.lock(); defer { lock.unlock() }
        handler = nil
    }

    func deliver(_ level: RuntimeLogLevel, _ message: String) {
        lock.lock()
        let handler = self.handler
        lock.unlock()
        handler?(level, message)
    }
}
