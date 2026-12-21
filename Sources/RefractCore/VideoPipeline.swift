import Foundation

public struct VideoFilterGraph: Sendable, Equatable {
    public var filterComplex: String
    public var videoMapLabel: String
    public var audioMapLabel: String?
    public var expectedOutputDuration: Double
}

public enum VideoFilterGraphBuilder {
    public static func build(
        probe: MediaProbe,
        recipe: TransformRecipe,
        capabilities: FFmpegCapabilities
    ) -> VideoFilterGraph {
        let targetW = probe.evenTargetWidth
        let targetH = probe.evenTargetHeight
        let hasTrim = (recipe.trimStartSeconds > 0 || recipe.trimEndSeconds > 0)
            && probe.durationSeconds > 3.0
        let trimStart = hasTrim ? recipe.trimStartSeconds : 0
        let trimEnd = hasTrim ? max(trimStart + 1.0, probe.durationSeconds - recipe.trimEndSeconds) : probe.durationSeconds
        let effectiveSourceDuration = hasTrim ? max(0.5, trimEnd - trimStart) : max(0.1, probe.durationSeconds)
        let expectedOutputDuration = effectiveSourceDuration / max(0.5, recipe.speedFactor)

        var vFilters: [String] = []

        // 1. Safe HDR -> SDR normalization without requiring optional zscale
        if probe.isHDR {
            vFilters.append("scale=in_color_matrix=bt2020nc:out_color_matrix=bt709:flags=lanczos")
            vFilters.append("format=yuv420p")
        }

        // 2. Micro edge trim
        if hasTrim {
            vFilters.append(String(format: "trim=start=%.4f:end=%.4f", trimStart, trimEnd))
            vFilters.append("setpts=PTS-STARTPTS")
        }

        // 3. Micro speed
        if abs(recipe.speedFactor - 1.0) > 0.0001 {
            let ptsScale = 1.0 / recipe.speedFactor
            vFilters.append(String(format: "setpts=%.6f*PTS", ptsScale))
        }

        // 4. Micro rotation (inscribed crop margin already included in recipe crop fractions)
        if abs(recipe.rotationDegrees) > 0.001 {
            let radians = recipe.rotationDegrees * .pi / 180.0
            vFilters.append(String(format: "rotate=%.6f:ow=iw:oh=ih:fillcolor=black:bilinear=1", radians))
        }

        // 5. Asymmetric micro-crop + Lanczos rescale to exact even target dimensions
        let keepW = max(0.82, 1.0 - recipe.cropLeftFraction - recipe.cropRightFraction)
        let keepH = max(0.82, 1.0 - recipe.cropTopFraction - recipe.cropBottomFraction)
        if keepW < 0.9999 || keepH < 0.9999 {
            vFilters.append(
                String(
                    format: "crop=w='max(2,trunc(iw*%.6f/2)*2)':h='max(2,trunc(ih*%.6f/2)*2)':x='trunc(iw*%.6f)':y='trunc(ih*%.6f)'",
                    keepW, keepH, recipe.cropLeftFraction, recipe.cropTopFraction
                )
            )
        }
        vFilters.append("scale=\(targetW):\(targetH):flags=lanczos")
        vFilters.append("setsar=1")

        // 6. Optional explicit horizontal mirror (ALWAYS off by default)
        if recipe.flipHorizontal {
            vFilters.append("hflip")
        }

        // 7. Subtle color & tone refraction
        let hasColorShift = abs(recipe.brightness) > 0.0001
            || abs(recipe.contrast - 1.0) > 0.0001
            || abs(recipe.saturation - 1.0) > 0.0001
            || abs(recipe.gamma - 1.0) > 0.0001
        if hasColorShift {
            vFilters.append(
                String(
                    format: "eq=brightness=%.5f:contrast=%.5f:saturation=%.5f:gamma=%.5f",
                    recipe.brightness, recipe.contrast, recipe.saturation, recipe.gamma
                )
            )
        }

        if abs(recipe.redBalance) > 0.0001 || abs(recipe.greenBalance) > 0.0001 || abs(recipe.blueBalance) > 0.0001 {
            vFilters.append(
                String(
                    format: "colorbalance=rs=%.4f:gs=%.4f:bs=%.4f",
                    recipe.redBalance, recipe.greenBalance, recipe.blueBalance
                )
            )
        }

        // 8. Optional faint vignette (Strong preset)
        if recipe.vignetteAngle > 0.01 {
            vFilters.append(String(format: "vignette=angle=%.4f", recipe.vignetteAngle))
        }

        // 9. Organic temporal film grain
        if recipe.grainStrength > 0 {
            vFilters.append("noise=alls=\(recipe.grainStrength):allf=t+u")
        }

        // 10. Clean universal pixel format
        vFilters.append("format=yuv420p")

        let videoChain = "[0:v]" + vFilters.joined(separator: ",") + "[vout]"

        // Audio filter chain
        if probe.hasAudio {
            if recipe.audioEnabled {
                let sr = max(44100, probe.audioSampleRate)
                var aFilters: [String] = []
                if hasTrim {
                    aFilters.append(String(format: "atrim=start=%.4f:end=%.4f", trimStart, trimEnd))
                    aFilters.append("asetpts=PTS-STARTPTS")
                }

                // Frame-accurate pitch + speed sync: net tempo == recipe.speedFactor
                let shiftedSR = max(22050, Int((Double(sr) * recipe.audioPitchFactor).rounded()))
                let compensatingTempo = min(max(recipe.speedFactor / recipe.audioPitchFactor, 0.5), 2.0)
                aFilters.append("asetrate=\(shiftedSR)")
                aFilters.append("aresample=\(sr)")
                if abs(compensatingTempo - 1.0) > 0.0001 {
                    aFilters.append(String(format: "atempo=%.6f", compensatingTempo))
                }

                // 3-band subtle EQ
                if abs(recipe.eqLowDB) > 0.01 {
                    aFilters.append(String(format: "equalizer=f=120:t=q:w=1.2:g=%.3f", recipe.eqLowDB))
                }
                if abs(recipe.eqMidDB) > 0.01 {
                    aFilters.append(String(format: "equalizer=f=1200:t=q:w=1.0:g=%.3f", recipe.eqMidDB))
                }
                if abs(recipe.eqHighDB) > 0.01 {
                    aFilters.append(String(format: "equalizer=f=6500:t=q:w=1.2:g=%.3f", recipe.eqHighDB))
                }

                // Subtle micro-delay (imperceptible, shifts waveform onset)
                if recipe.audioDelayMs > 0 {
                    let delays = (0..<max(1, min(probe.audioChannels, 2)))
                        .map { _ in "\(recipe.audioDelayMs)" }
                        .joined(separator: "|")
                    aFilters.append("adelay=\(delays)")
                }

                let targetLayout = probe.audioChannels == 1 ? "mono" : "stereo"
                aFilters.append("aformat=sample_rates=\(sr):channel_layouts=\(targetLayout)")

                if recipe.pinkNoiseAmplitude > 0.00001 {
                    let mainAudio = "[0:a]" + aFilters.joined(separator: ",") + "[amain]"
                    let noiseGen = String(
                        format: "anoisesrc=color=pink:r=%d:a=%.6f,aformat=channel_layouts=%@[anoise]",
                        sr, recipe.pinkNoiseAmplitude, targetLayout
                    )
                    let mix = "[amain][anoise]amix=inputs=2:duration=first:dropout_transition=0:normalize=0[aout]"
                    return VideoFilterGraph(
                        filterComplex: "\(videoChain);\(mainAudio);\(noiseGen);\(mix)",
                        videoMapLabel: "[vout]",
                        audioMapLabel: "[aout]",
                        expectedOutputDuration: expectedOutputDuration
                    )
                } else {
                    let mainAudio = "[0:a]" + aFilters.joined(separator: ",") + "[aout]"
                    return VideoFilterGraph(
                        filterComplex: "\(videoChain);\(mainAudio)",
                        videoMapLabel: "[vout]",
                        audioMapLabel: "[aout]",
                        expectedOutputDuration: expectedOutputDuration
                    )
                }
            } else {
                // Audio shifts disabled, but still keep audio synced with trim/speed
                var aFilters: [String] = []
                if hasTrim {
                    aFilters.append(String(format: "atrim=start=%.4f:end=%.4f", trimStart, trimEnd))
                    aFilters.append("asetpts=PTS-STARTPTS")
                }
                if abs(recipe.speedFactor - 1.0) > 0.0001 {
                    aFilters.append(String(format: "atempo=%.6f", recipe.speedFactor))
                }
                if aFilters.isEmpty {
                    return VideoFilterGraph(
                        filterComplex: videoChain,
                        videoMapLabel: "[vout]",
                        audioMapLabel: "0:a",
                        expectedOutputDuration: expectedOutputDuration
                    )
                } else {
                    let syncAudio = "[0:a]" + aFilters.joined(separator: ",") + "[aout]"
                    return VideoFilterGraph(
                        filterComplex: "\(videoChain);\(syncAudio)",
                        videoMapLabel: "[vout]",
                        audioMapLabel: "[aout]",
                        expectedOutputDuration: expectedOutputDuration
                    )
                }
            }
        }

        return VideoFilterGraph(
            filterComplex: videoChain,
            videoMapLabel: "[vout]",
            audioMapLabel: nil,
            expectedOutputDuration: expectedOutputDuration
        )
    }
}

public enum VideoPipeline {
    public static func process(
        probe: MediaProbe,
        recipe: TransformRecipe,
        outputURL: URL,
        capabilities: FFmpegCapabilities,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        let graph = VideoFilterGraphBuilder.build(probe: probe, recipe: recipe, capabilities: capabilities)

        let tryHardwareFirst = (recipe.encoderPreference == .auto) && capabilities.hasVideoToolboxH264
        let softwareEncoder = capabilities.preferredSoftwareH264Encoder

        if tryHardwareFirst {
            let hwArgs = buildFFmpegArgs(
                probe: probe,
                recipe: recipe,
                graph: graph,
                outputURL: outputURL,
                videoEncoder: "h264_videotoolbox",
                capabilities: capabilities
            )
            let hwResult = try await runFFmpegWithProgress(
                ffmpegURL: capabilities.ffmpegURL,
                arguments: hwArgs,
                expectedDuration: graph.expectedOutputDuration,
                onProgress: onProgress
            )
            if hwResult.exitCode == 0 {
                return
            }
            // Hardware encoder failed (e.g. exotic frame size/codec); fall back cleanly to software encoder
            if let sw = softwareEncoder {
                try? FileManager.default.removeItem(at: outputURL)
                let swArgs = buildFFmpegArgs(
                    probe: probe,
                    recipe: recipe,
                    graph: graph,
                    outputURL: outputURL,
                    videoEncoder: sw,
                    capabilities: capabilities
                )
                let swResult = try await runFFmpegWithProgress(
                    ffmpegURL: capabilities.ffmpegURL,
                    arguments: swArgs,
                    expectedDuration: graph.expectedOutputDuration,
                    onProgress: onProgress
                )
                guard swResult.exitCode == 0 else {
                    throw RefractError.encodingFailed(lastRelevantErrorLines(swResult.stderr))
                }
                return
            }
            throw RefractError.encodingFailed(lastRelevantErrorLines(hwResult.stderr))
        }

        guard let encoder = softwareEncoder ?? (capabilities.hasVideoToolboxH264 ? "h264_videotoolbox" : nil) else {
            throw RefractError.encodingFailed("No H.264 encoder available in FFmpeg binary.")
        }

        let args = buildFFmpegArgs(
            probe: probe,
            recipe: recipe,
            graph: graph,
            outputURL: outputURL,
            videoEncoder: encoder,
            capabilities: capabilities
        )
        let result = try await runFFmpegWithProgress(
            ffmpegURL: capabilities.ffmpegURL,
            arguments: args,
            expectedDuration: graph.expectedOutputDuration,
            onProgress: onProgress
        )
        guard result.exitCode == 0 else {
            throw RefractError.encodingFailed(lastRelevantErrorLines(result.stderr))
        }
    }

    private static func buildFFmpegArgs(
        probe: MediaProbe,
        recipe: TransformRecipe,
        graph: VideoFilterGraph,
        outputURL: URL,
        videoEncoder: String,
        capabilities: FFmpegCapabilities
    ) -> [String] {
        var args: [String] = [
            "-y",
            "-hide_banner",
            "-loglevel", "error",
            "-threads", "4",
            "-filter_threads", "3",
            "-progress", "pipe:1",
            "-nostats",
            "-i", probe.url.path,
            "-filter_complex", graph.filterComplex,
            "-map", graph.videoMapLabel
        ]

        if let audioMap = graph.audioMapLabel {
            args += ["-map", audioMap]
        }

        // Frame rate & CFR normalization (prevents iPhone VFR A/V drift)
        args += ["-fps_mode", "cfr"]
        if let targetFPS = recipe.targetFrameRate {
            args += ["-r", String(format: "%.2f", targetFPS)]
        }

        // Video codec parameters
        let targetBitrate = computeTargetBitrate(probe: probe, multiplier: recipe.bitrateMultiplier)
        args += ["-c:v", videoEncoder, "-pix_fmt", "yuv420p", "-g", "\(recipe.gopSize)"]

        switch videoEncoder {
        case "h264_videotoolbox":
            args += [
                "-profile:v", "high",
                "-allow_sw", "1",
                "-b:v", "\(targetBitrate)",
                "-maxrate", "\(Int64(Double(targetBitrate) * 1.4))",
                "-bufsize", "\(targetBitrate * 2)"
            ]
        case "libx264":
            let crf = recipe.preset == .soft ? "18" : (recipe.preset == .balanced ? "19" : "20")
            args += [
                "-preset", "medium",
                "-crf", crf,
                "-profile:v", "high",
                "-maxrate", "\(Int64(Double(targetBitrate) * 1.45))",
                "-bufsize", "\(targetBitrate * 2)"
            ]
        default: // libopenh264
            args += ["-b:v", "\(targetBitrate)"]
        }

        // Explicit bt709 color tags for clean cross-platform playback
        args += [
            "-colorspace", "bt709",
            "-color_primaries", "bt709",
            "-color_trc", "bt709"
        ]

        // Audio codec parameters
        if graph.audioMapLabel != nil {
            args += [
                "-c:a", capabilities.preferredAACEncoder,
                "-b:a", "\(recipe.audioBitrateKbps)k",
                "-ar", "\(max(44100, probe.audioSampleRate))"
            ]
        } else {
            args += ["-an"]
        }

        // Strip all source metadata, chapters, and FFmpeg's own Lavf encoder fingerprint tag
        args += [
            "-map_metadata", "-1",
            "-map_chapters", "-1",
            "-fflags", "+bitexact",
            "-metadata", "creation_time=\(recipe.creationDateISO8601)"
        ]

        if recipe.metadataMode == .iphoneDevice {
            let model = recipe.deviceModel ?? "iPhone 16 Pro"
            args += [
                "-movflags", "+faststart+use_metadata_tags",
                "-metadata", "com.apple.quicktime.make=Apple",
                "-metadata", "com.apple.quicktime.model=\(model)",
                "-metadata", "com.apple.quicktime.creationdate=\(recipe.creationDateISO8601)"
            ]
        } else {
            args += ["-movflags", "+faststart"]
        }

        args.append(outputURL.path)
        return args
    }

    private static func computeTargetBitrate(probe: MediaProbe, multiplier: Double) -> Int64 {
        let pixels = Double(probe.evenTargetWidth * probe.evenTargetHeight)
        let floorBitrate: Int64
        let ceilBitrate: Int64
        let defaultBitrate: Int64

        if pixels >= 3840 * 2000 { // 4K
            floorBitrate = 14_000_000
            defaultBitrate = 24_000_000
            ceilBitrate = 45_000_000
        } else if pixels >= 1920 * 1000 { // 1080p / Reels
            floorBitrate = 4_500_000
            defaultBitrate = 8_500_000
            ceilBitrate = 18_000_000
        } else if pixels >= 1280 * 700 { // 720p
            floorBitrate = 2_500_000
            defaultBitrate = 5_000_000
            ceilBitrate = 10_000_000
        } else {
            floorBitrate = 1_200_000
            defaultBitrate = 2_500_000
            ceilBitrate = 6_000_000
        }

        let base: Int64
        if probe.bitrate > 300_000 {
            let estVideo = max(probe.bitrate - 160_000, floorBitrate)
            base = min(max(estVideo, floorBitrate), ceilBitrate)
        } else {
            base = defaultBitrate
        }
        return min(max(Int64(Double(base) * multiplier), floorBitrate), ceilBitrate)
    }

    private static func runFFmpegWithProgress(
        ffmpegURL: URL,
        arguments: [String],
        expectedDuration: Double,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> ProcessOutput {
        let denom = max(0.1, expectedDuration)
        return try await ProcessRunner.runCapture(
            executable: ffmpegURL,
            arguments: arguments,
            onStdoutLine: { line in
                guard let onProgress else { return }
                if line.hasPrefix("out_time_us="),
                   let micros = Double(line.dropFirst("out_time_us=".count)),
                   micros >= 0 {
                    let frac = min(max((micros / 1_000_000.0) / denom, 0.0), 0.99)
                    onProgress(frac)
                } else if line == "progress=end" {
                    onProgress(1.0)
                }
            }
        )
    }

    private static func lastRelevantErrorLines(_ stderr: String) -> String {
        let lines = stderr
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.suffix(6).joined(separator: " | ")
    }
}
