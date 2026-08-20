// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The linker needs absolute paths: SwiftPM runs build commands with a working
// directory above the package root, so relative paths silently miss. #filePath
// gives the manifest's own location, which is the package root by definition.
let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let sdBuild = "\(packageRoot)/vendor/stable-diffusion.cpp/build"

let staticLibraries = [
    "\(sdBuild)/libstable-diffusion.a",
    "\(sdBuild)/ggml/src/libggml.a",
    "\(sdBuild)/ggml/src/libggml-base.a",
    "\(sdBuild)/ggml/src/libggml-cpu.a",
    "\(sdBuild)/ggml/src/ggml-blas/libggml-blas.a",
    "\(sdBuild)/ggml/src/ggml-metal/libggml-metal.a",
    "\(sdBuild)/thirdparty/libwebp/libwebp.a",
    "\(sdBuild)/thirdparty/libwebp/libwebpmux.a",
    "\(sdBuild)/thirdparty/libwebp/libsharpyuv.a",
    "\(sdBuild)/thirdparty/libwebm/libwebm.a",
]

let package = Package(
    name: "ZPhotoGen",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "ZPhotoGenKit", targets: ["ZPhotoGenKit"]),
        .executable(name: "ZPhotoGen", targets: ["ZPhotoGen"]),
        .executable(name: "zphotogen-cli", targets: ["zphotogen-cli"]),
    ],
    targets: [
        .systemLibrary(name: "CSDBridge", path: "Sources/CSDBridge"),

        .target(
            name: "ZPhotoGenKit",
            dependencies: ["CSDBridge"],
            linkerSettings: [
                .unsafeFlags(staticLibraries),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("Foundation"),
                .linkedFramework("Accelerate"),
                .linkedLibrary("c++"),
            ]
        ),

        .executableTarget(name: "ZPhotoGen", dependencies: ["ZPhotoGenKit"]),

        .executableTarget(name: "zphotogen-cli", dependencies: ["ZPhotoGenKit"]),

        .testTarget(name: "ZPhotoGenKitTests", dependencies: ["ZPhotoGenKit"]),
    ]
)
