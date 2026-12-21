import Foundation
import RefractCore

@main
struct RefractCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.isEmpty || args.contains("--help") || args.contains("-h") {
            printUsage()
            return
        }

        var inputPath: String?
        var outputDirPath: String?
        var preset: UniquifyPreset = .balanced
        var copies = 1
        var metadataMode: MetadataMode = .clean
        var encoderPref: EncoderPreference = .auto
        var namingMode: OutputNamingMode = .indexed
        var flip = false
        var jsonOutput = false

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "-o", "--output":
                i += 1; if i < args.count { outputDirPath = args[i] }
            case "-p", "--preset":
                i += 1; if i < args.count, let p = UniquifyPreset(rawValue: args[i].lowercased()) { preset = p }
            case "-c", "--copies":
                i += 1; if i < args.count, let n = Int(args[i]) { copies = n }
            case "--metadata":
                i += 1
                if i < args.count {
                    metadataMode = args[i].lowercased() == "iphone" ? .iphoneDevice : .clean
                }
            case "--encoder":
                i += 1
                if i < args.count {
                    encoderPref = args[i].lowercased() == "software" ? .software : .auto
                }
            case "--naming":
                i += 1
                if i < args.count {
                    namingMode = args[i].lowercased() == "camera" ? .cameraStyle : .indexed
                }
            case "--flip":
                flip = true
            case "--json":
                jsonOutput = true
            default:
                if !arg.hasPrefix("-"), inputPath == nil {
                    inputPath = arg
                }
            }
            i += 1
        }

        guard let inputPath else {
            fputs("Error: Missing input media file.\n", stderr)
            printUsage()
            exit(1)
        }

        let inputURL = URL(fileURLWithPath: (inputPath as NSString).expandingTildeInPath)
        let outDir = outputDirPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            ?? inputURL.deletingLastPathComponent().appendingPathComponent("Refract Output", isDirectory: true)

        let overrides = TransformOverrides(
            flipHorizontal: flip,
            metadataMode: metadataMode,
            encoderPreference: encoderPref
        )

        let emitJSON = jsonOutput
        do {
            let (probe, results) = try await RefractEngine.shared.processFile(
                inputURL: inputURL,
                outputDirectory: outDir,
                preset: preset,
                overrides: overrides,
                copies: copies,
                namingMode: namingMode,
                onProgress: { prog in
                    if !emitJSON {
                        let pct = Int((prog.fractionCompleted * 100).rounded())
                        fputs("\r[\(prog.phase.rawValue)] \(pct)% (\(prog.completedCopies)/\(prog.totalCopies))   ", stderr)
                    }
                }
            )
            if !emitJSON { fputs("\n", stderr) }

            if emitJSON {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(results)
                print(String(data: data, encoding: .utf8) ?? "[]")
            } else {
                print("Refract complete — \(probe.mediaKind.rawValue.uppercased()) \(probe.displayWidth)x\(probe.displayHeight)")
                for item in results {
                    let v = item.verification
                    let ssimPct = String(format: "%.1f%%", v.visualSimilaritySSIM * 100.0)
                    let shiftPct = String(format: "%.1f%%", v.perceptualShiftPercent)
                    let sec = String(format: "%.2fs", v.processingDurationSeconds)
                    print("  #\(item.copyIndex) \(item.outputURL.lastPathComponent) | SHA256 unique: \(v.isBinaryUnique) | SSIM: \(ssimPct) | pHash shift: \(shiftPct) | \(sec)")
                }
            }
        } catch {
            fputs("\nError: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        refract-cli — Local Video & Image Uniquifier

        Usage:
          refract-cli <input-file> [options]

        Options:
          -o, --output <dir>       Output directory (default: ./Refract Output)
          -p, --preset <name>      soft | balanced | strong (default: balanced)
          -c, --copies <1-20>      Number of unique copies to generate (default: 1)
          --metadata <mode>        clean | iphone (default: clean)
          --encoder <mode>         auto | software (default: auto)
          --naming <mode>          indexed | camera (default: indexed)
          --flip                   Enable horizontal mirror (off by default)
          --json                   Print machine-readable JSON verification report
        """)
    }
}
