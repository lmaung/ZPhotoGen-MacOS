import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

extension GeneratedImage {
    /// Wraps the raw samples in a `CGImage` without copying the pixel buffer.
    public func makeCGImage() -> CGImage? {
        guard channels == 3 || channels == 4 else { return nil }

        let bitmapInfo: CGBitmapInfo = channels == 4
            ? CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            : CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)

        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }

        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8 * channels,
            bytesPerRow: width * channels,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// PNG-encoded bytes, or nil if the samples cannot be interpreted.
    public func pngData() -> Data? {
        guard let cgImage = makeCGImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Writes a PNG to `url`.
    public func writePNG(to url: URL) throws {
        guard let data = pngData() else { throw ZPhotoGenError.imageEncodingFailed }
        try data.write(to: url)
    }
}
