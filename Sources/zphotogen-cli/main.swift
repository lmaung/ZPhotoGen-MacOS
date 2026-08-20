import Foundation
import ZPhotoGenKit

// A headless harness for ZPhotoGenKit. It exists to exercise the library path
// end to end — folder scan, load, generate, cancel — without a UI in the way.

struct Options {
    var modelFolder: URL
    var prompt: String
    var output: URL
    var steps: Int = 9
    var width: Int = 1024
    var height: Int = 1024
    var seed: Int64 = -1
    var verbose = false
}

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    usage: zphotogen-cli --models <folder> --prompt <text> [options]

      --models <folder>   folder holding the diffusion GGUF, Qwen3 encoder, and VAE
      --prompt <text>     what to generate
      --out <file.png>    output PNG path (default: ./zphotogen-out.png)
      --steps <n>         sampling steps (default: 9)
      --width <n>         width in pixels (default: 1024)
      --height <n>        height in pixels (default: 1024)
      --seed <n>          seed; omit or use -1 for random
      --verbose           forward stable-diffusion.cpp logs to stderr

    """.utf8))
    exit(2)
}

func parseArguments() -> Options {
    var args = Array(CommandLine.arguments.dropFirst())
    var models: URL?
    var prompt: String?
    var output = URL(fileURLWithPath: "zphotogen-out.png")
    var steps = 9, width = 1024, height = 1024
    var seed: Int64 = -1
    var verbose = false

    while let flag = args.first {
        args.removeFirst()
        func value() -> String {
            guard let v = args.first else { usage() }
            args.removeFirst()
            return v
        }
        switch flag {
        case "--models": models = URL(fileURLWithPath: value())
        case "--prompt": prompt = value()
        case "--out": output = URL(fileURLWithPath: value())
        case "--steps": steps = Int(value()) ?? 9
        case "--width": width = Int(value()) ?? 1024
        case "--height": height = Int(value()) ?? 1024
        case "--seed": seed = Int64(value()) ?? -1
        case "--verbose": verbose = true
        case "-h", "--help": usage()
        default:
            FileHandle.standardError.write(Data("unknown option: \(flag)\n".utf8))
            usage()
        }
    }

    guard let models, let prompt else { usage() }
    return Options(
        modelFolder: models, prompt: prompt, output: output,
        steps: steps, width: width, height: height, seed: seed, verbose: verbose
    )
}

let options = parseArguments()

if options.verbose {
    RuntimeLog.shared.start { level, message in
        guard level != .debug else { return }
        FileHandle.standardError.write(Data("[sd] \(message)\n".utf8))
    }
}

do {
    let scan = try ModelFolder.scan(options.modelFolder)

    print("model folder: \(scan.root.path)")
    for component in ModelComponent.allCases {
        if let picked = scan.resolved[component] {
            let quant = picked.quantization.map { " [\($0)]" } ?? ""
            let alternatives = (scan.candidates[component]?.count ?? 1) - 1
            let note = alternatives > 0 ? " (\(alternatives) other candidate(s))" : ""
            print("  \(component.displayName): \(picked.filename)\(quant)\(note)")
        } else {
            print("  \(component.displayName): MISSING")
        }
    }

    guard scan.isComplete else {
        FileHandle.standardError.write(Data("\n\(scan.missingDescription ?? "")\n".utf8))
        exit(1)
    }

    let engine = try GenerationEngine(scan: scan)

    print("\nloading models…")
    let loadStart = Date()
    try await engine.load()
    print(String(format: "loaded in %.1fs", Date().timeIntervalSince(loadStart)))

    let settings = GenerationSettings(
        prompt: options.prompt,
        width: options.width,
        height: options.height,
        steps: options.steps,
        seed: options.seed
    )

    print("generating…")
    let image = try await engine.generate(settings) { progress in
        let line = String(
            format: "\r  step %d/%d (%.2fs)",
            progress.step, progress.totalSteps, progress.stepDuration
        )
        FileHandle.standardOutput.write(Data(line.utf8))
    }
    print("")

    try image.writePNG(to: options.output)
    print(String(
        format: "done in %.1fs — %dx%d, %d channels, seed %d",
        image.duration, image.width, image.height, image.channels, image.seed
    ))
    print("wrote \(options.output.path)")
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
