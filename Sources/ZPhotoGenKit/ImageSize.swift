import Foundation

/// A validated output size.
///
/// Dimensions snap to multiples of 8, the VAE downscale factor.
///
/// The transformer also uses a patch size of 2, which suggests 16, but that was
/// measured to be stricter than the runtime requires: 1920x1080 renders exactly,
/// at 1080 pixels, so true 1080p is available and the alignment stays at 8.
public struct ImageSize: Sendable, Equatable, Hashable {
    public let width: Int
    public let height: Int

    /// The VAE downscale factor. Verified against the runtime rather than
    /// inferred from the architecture.
    public static let alignment = 8
    public static let minimumDimension = 256
    public static let maximumDimension = 1920

    /// Creates a size, snapping each dimension to the nearest valid multiple.
    public init(width: Int, height: Int) {
        self.width = Self.align(width)
        self.height = Self.align(height)
    }

    public static func align(_ value: Int) -> Int {
        let clamped = min(max(value, minimumDimension), maximumDimension)
        let snapped = Int((Double(clamped) / Double(alignment)).rounded()) * alignment
        return min(max(snapped, minimumDimension), maximumDimension)
    }

    /// Whether a requested dimension survives alignment unchanged.
    public static func isAligned(_ value: Int) -> Bool {
        value % alignment == 0
    }

    public var megapixels: Double {
        Double(width * height) / 1_000_000
    }

    public var aspectDescription: String {
        let divisor = greatestCommonDivisor(width, height)
        return "\(width / divisor):\(height / divisor)"
    }

    private func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
        var (a, b) = (a, b)
        while b != 0 { (a, b) = (b, a % b) }
        return max(a, 1)
    }
}

/// Named sizes offered in the UI.
public struct SizePreset: Sendable, Identifiable, Hashable {
    public let name: String
    public let size: ImageSize
    /// Set when the familiar name does not survive 16-pixel alignment.
    public let note: String?

    public var id: String { name }

    public init(_ name: String, _ width: Int, _ height: Int, note: String? = nil) {
        self.name = name
        self.size = ImageSize(width: width, height: height)
        self.note = note
    }

    public static let all: [SizePreset] = [
        SizePreset("Square 768", 768, 768),
        SizePreset("Square 1024", 1024, 1024),
        SizePreset("Square 1280", 1280, 1280),
        SizePreset("720p", 1280, 720),
        SizePreset("1080p", 1920, 1080),
        SizePreset("Portrait 720p", 720, 1280),
        SizePreset("Portrait 1080p", 1080, 1920),
        SizePreset("Widescreen 1920", 1920, 816),
        SizePreset("Portrait 1440", 1080, 1440),
    ]

    /// The preset matching an exact size, if one does.
    public static func matching(_ size: ImageSize) -> SizePreset? {
        all.first { $0.size == size }
    }
}
