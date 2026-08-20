import Foundation
import Testing
@testable import ZPhotoGenKit

/// Alignment is 8, the VAE downscale factor. The transformer's patch size of 2
/// suggests 16, but that was measured against the runtime and found stricter
/// than reality: 1920x1080 renders exactly. These tests pin that down so the
/// stricter rule does not creep back in.
struct ImageSizeTests {

    @Test func trueHDIsRepresentable() {
        let size = ImageSize(width: 1920, height: 1080)
        #expect(size.width == 1920)
        #expect(size.height == 1080)
    }

    @Test func sevenTwentyPIsRepresentable() {
        let size = ImageSize(width: 1280, height: 720)
        #expect(size.width == 1280)
        #expect(size.height == 720)
    }

    @Test func snapsToNearestMultipleOfEight() {
        #expect(ImageSize.align(1023) == 1024)
        #expect(ImageSize.align(1025) == 1024)
        #expect(ImageSize.align(1016) == 1016)   // already aligned, untouched
        #expect(ImageSize.align(1019) == 1016)   // rounds down
        #expect(ImageSize.align(1020) == 1024)   // exact half rounds up
        #expect(ImageSize(width: 1021, height: 999).width % 8 == 0)
    }

    @Test func clampsToSupportedRange() {
        #expect(ImageSize(width: 99, height: 40_000).width == ImageSize.minimumDimension)
        #expect(ImageSize(width: 99, height: 40_000).height == ImageSize.maximumDimension)
    }

    @Test func maximumIsNineteenTwenty() {
        #expect(ImageSize.maximumDimension == 1920)
        #expect(ImageSize(width: 4096, height: 4096).width == 1920)
    }

    @Test func reportsAspectAndMegapixels() {
        let hd = ImageSize(width: 1920, height: 1080)
        #expect(hd.aspectDescription == "16:9")
        #expect(abs(hd.megapixels - 2.0736) < 0.001)
    }

    @Test func everyPresetSurvivesAlignmentUnchanged() {
        for preset in SizePreset.all {
            let realigned = ImageSize(width: preset.size.width, height: preset.size.height)
            #expect(realigned == preset.size, "preset \(preset.name) does not survive alignment")
            #expect(preset.size.width <= ImageSize.maximumDimension)
            #expect(preset.size.height <= ImageSize.maximumDimension)
        }
    }

    @Test func presetsAreDiscoverableByExactSize() {
        let hd = ImageSize(width: 1920, height: 1080)
        #expect(SizePreset.matching(hd)?.name == "1080p")
        #expect(SizePreset.matching(ImageSize(width: 1016, height: 512)) == nil)
    }

    @Test func alignmentIsEightNotSixteen() {
        // 1080 is a multiple of 8 but not 16; it must survive.
        #expect(ImageSize.alignment == 8)
        #expect(ImageSize.isAligned(1080))
        #expect(ImageSize.align(1080) == 1080)
    }
}
