import Foundation

public struct RecipeGenerator: Sendable {
    public static let maxCopies = 20

    private static let iphoneModels: [String] = [
        "iPhone 15 Pro",
        "iPhone 15 Pro Max",
        "iPhone 16 Pro",
        "iPhone 16 Pro Max",
        "iPhone 16"
    ]

    /// Computes minimum uniform scale/inset margin required on each axis so rotating a W x H
    /// frame by `absDegrees` never exposes black border triangles.
    public static func inscribedRotationMargin(
        width: Int,
        height: Int,
        degrees: Double
    ) -> (horizontal: Double, vertical: Double) {
        let theta = abs(degrees) * .pi / 180.0
        guard theta > 0.00001, width > 0, height > 0 else { return (0, 0) }
        let w = Double(width)
        let h = Double(height)
        let cosT = cos(theta)
        let sinT = sin(theta)
        // Required zoom factor so the rotated rectangle fully covers the cropped inner box
        let scaleW = cosT + (h / w) * sinT
        let scaleH = cosT + (w / h) * sinT
        let s = max(scaleW, scaleH)
        let margin = max(0, (1.0 - 1.0 / s) * 0.5) + 0.0015 // +0.15% safety buffer for bilinear edges
        return (margin, margin)
    }

    public static func generateRecipes(
        probe: MediaProbe,
        preset: UniquifyPreset,
        overrides: TransformOverrides = .default,
        count: Int = 1,
        baseSeed: UInt64 = UInt64.random(in: 1...UInt64.max),
        namingMode: OutputNamingMode = .indexed,
        now: Date = Date()
    ) throws -> [TransformRecipe] {
        guard (1...maxCopies).contains(count) else {
            throw RefractError.invalidCopyCount(count)
        }

        var masterRng = SeededGenerator(seed: baseSeed)
        // Stratified permutations across multiple orthogonal axes so N copies (up to 20)
        // never cluster tightly together.
        let cropStrata = masterRng.shuffledIndices(count: count)
        let speedStrata = masterRng.shuffledIndices(count: count)
        let colorStrata = masterRng.shuffledIndices(count: count)
        let pitchStrata = masterRng.shuffledIndices(count: count)
        let grainStrata = masterRng.shuffledIndices(count: count)

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]

        let scale = overrides.intensityScale
        let originalStem = probe.url.deletingPathExtension().lastPathComponent

        return (0..<count).map { idx in
            let copySeed = baseSeed ^ (UInt64(idx + 1) &* 0x9E3779B97F4A7C15) ^ masterRng.next()
            var rng = SeededGenerator(seed: copySeed)

            let stratumNorm: (Int) -> Double = { stratum in
                let bucket = (Double(stratum) + rng.nextUnit()) / Double(max(1, count))
                return min(max(bucket, 0.0), 1.0)
            }

            let cropU = stratumNorm(cropStrata[idx])
            let speedU = stratumNorm(speedStrata[idx])
            let colorU = stratumNorm(colorStrata[idx])
            let pitchU = stratumNorm(pitchStrata[idx])
            let grainU = stratumNorm(grainStrata[idx])

            // 1. Rotation
            let rotationDegrees: Double
            if overrides.enableRotation {
                let sign: Double = (idx % 2 == 0) ? 1.0 : -1.0
                switch preset {
                case .soft:
                    rotationDegrees = 0.0
                case .balanced:
                    rotationDegrees = sign * lerp(0.18, 0.42, cropU) * scale
                case .strong:
                    rotationDegrees = sign * lerp(0.42, 0.78, cropU) * scale
                }
            } else {
                rotationDegrees = 0.0
            }

            // 2. Asymmetric Micro-Crop (always >= inscribed rotation margin so zero black corners)
            let rotMargin = inscribedRotationMargin(
                width: probe.evenTargetWidth,
                height: probe.evenTargetHeight,
                degrees: rotationDegrees
            )

            let cropLeft: Double
            let cropRight: Double
            let cropTop: Double
            let cropBottom: Double

            if overrides.enableCrop || rotationDegrees != 0 {
                let extraTotal: Double
                if overrides.enableCrop {
                    switch preset {
                    case .soft:
                        extraTotal = lerp(0.007, 0.014, cropU) * scale
                    case .balanced:
                        extraTotal = lerp(0.015, 0.028, cropU) * scale
                    case .strong:
                        extraTotal = lerp(0.028, 0.044, cropU) * scale
                    }
                } else {
                    extraTotal = 0.0
                }
                let hSplit = rng.nextDouble(in: 0.25...0.75)
                let vSplit = rng.nextDouble(in: 0.25...0.75)
                cropLeft = min(0.08, rotMargin.horizontal + extraTotal * hSplit)
                cropRight = min(0.08, rotMargin.horizontal + extraTotal * (1.0 - hSplit))
                cropTop = min(0.08, rotMargin.vertical + extraTotal * vSplit)
                cropBottom = min(0.08, rotMargin.vertical + extraTotal * (1.0 - vSplit))
            } else {
                cropLeft = 0; cropRight = 0; cropTop = 0; cropBottom = 0
            }

            // 3. Color & Tone
            let brightness: Double
            let contrast: Double
            let saturation: Double
            let gamma: Double
            let redBal: Double
            let greenBal: Double
            let blueBal: Double
            let vignette: Double

            if overrides.enableColor {
                let bSign: Double = (colorU < 0.5) ? -1.0 : 1.0
                let cSign: Double = (rng.nextUnit() < 0.5) ? -1.0 : 1.0
                let sSign: Double = (colorStrata[idx] % 2 == 0) ? 1.0 : -1.0
                switch preset {
                case .soft:
                    brightness = bSign * rng.nextDouble(in: 0.006...0.013) * scale
                    contrast = 1.0 + cSign * rng.nextDouble(in: 0.008...0.016) * scale
                    saturation = 1.0 + sSign * rng.nextDouble(in: 0.010...0.022) * scale
                    gamma = 1.0 + rng.nextSigned(magnitude: 0.005...0.011) * scale
                    redBal = rng.nextSigned(magnitude: 0.003...0.008) * scale
                    greenBal = rng.nextSigned(magnitude: 0.002...0.006) * scale
                    blueBal = -redBal * rng.nextDouble(in: 0.6...1.1)
                    vignette = 0
                case .balanced:
                    brightness = bSign * rng.nextDouble(in: 0.010...0.022) * scale
                    contrast = 1.0 + cSign * rng.nextDouble(in: 0.015...0.032) * scale
                    saturation = 1.0 + sSign * rng.nextDouble(in: 0.018...0.042) * scale
                    gamma = 1.0 + rng.nextSigned(magnitude: 0.010...0.022) * scale
                    redBal = rng.nextSigned(magnitude: 0.006...0.015) * scale
                    greenBal = rng.nextSigned(magnitude: 0.004...0.010) * scale
                    blueBal = -redBal * rng.nextDouble(in: 0.6...1.15)
                    vignette = 0
                case .strong:
                    brightness = bSign * rng.nextDouble(in: 0.016...0.032) * scale
                    contrast = 1.0 + cSign * rng.nextDouble(in: 0.024...0.048) * scale
                    saturation = 1.0 + sSign * rng.nextDouble(in: 0.028...0.060) * scale
                    gamma = 1.0 + rng.nextSigned(magnitude: 0.015...0.030) * scale
                    redBal = rng.nextSigned(magnitude: 0.010...0.022) * scale
                    greenBal = rng.nextSigned(magnitude: 0.006...0.014) * scale
                    blueBal = -redBal * rng.nextDouble(in: 0.65...1.2)
                    vignette = rng.nextDouble(in: 0.14...0.21)
                }
            } else {
                brightness = 0; contrast = 1; saturation = 1; gamma = 1
                redBal = 0; greenBal = 0; blueBal = 0; vignette = 0
            }

            // 4. Grain
            let grainStrength: Int
            let imageGrainOpacity: Double
            if overrides.enableGrain {
                switch preset {
                case .soft:
                    grainStrength = max(1, Int((lerp(1.5, 2.5, grainU) * scale).rounded()))
                    imageGrainOpacity = lerp(0.007, 0.012, grainU) * scale
                case .balanced:
                    grainStrength = max(2, Int((lerp(2.5, 4.4, grainU) * scale).rounded()))
                    imageGrainOpacity = lerp(0.012, 0.020, grainU) * scale
                case .strong:
                    grainStrength = max(3, Int((lerp(4.4, 6.8, grainU) * scale).rounded()))
                    imageGrainOpacity = lerp(0.020, 0.030, grainU) * scale
                }
            } else {
                grainStrength = 0
                imageGrainOpacity = 0
            }

            // 5. Temporal Speed & Trim (Video)
            let speedFactor: Double
            if overrides.enableSpeed && probe.mediaKind == .video {
                let speedDelta: Double
                let sign: Double = (speedU < 0.5) ? -1.0 : 1.0
                let normalizedMag = abs(speedU - 0.5) * 2.0 // 0...1
                switch preset {
                case .soft:
                    speedDelta = lerp(0.003, 0.008, normalizedMag) * scale
                case .balanced:
                    speedDelta = lerp(0.008, 0.018, normalizedMag) * scale
                case .strong:
                    speedDelta = lerp(0.016, 0.034, normalizedMag) * scale
                }
                speedFactor = 1.0 + sign * speedDelta
            } else {
                speedFactor = 1.0
            }

            let trimStart: Double
            let trimEnd: Double
            if overrides.enableTrim && probe.mediaKind == .video && probe.durationSeconds > 3.0 {
                let maxTrim = min(0.25, probe.durationSeconds * 0.03)
                switch preset {
                case .soft:
                    trimStart = min(maxTrim, rng.nextDouble(in: 0.03...0.08))
                    trimEnd = min(maxTrim, rng.nextDouble(in: 0.03...0.08))
                case .balanced:
                    trimStart = min(maxTrim, rng.nextDouble(in: 0.05...0.14))
                    trimEnd = min(maxTrim, rng.nextDouble(in: 0.05...0.14))
                case .strong:
                    trimStart = min(maxTrim, rng.nextDouble(in: 0.08...0.22))
                    trimEnd = min(maxTrim, rng.nextDouble(in: 0.08...0.22))
                }
            } else {
                trimStart = 0
                trimEnd = 0
            }

            // 6. Encoding container parameters
            let gopSize: Int
            let bitrateMult: Double
            var targetFPS: Double? = nil
            switch preset {
            case .soft:
                gopSize = rng.nextInt(in: 48...72)
                bitrateMult = rng.nextDouble(in: 0.93...1.08)
            case .balanced:
                gopSize = rng.nextInt(in: 42...90)
                bitrateMult = rng.nextDouble(in: 0.89...1.12)
                if abs(probe.frameRate - 30.0) < 0.05 { targetFPS = 29.97 }
                else if abs(probe.frameRate - 29.97) < 0.05 { targetFPS = 30.0 }
                else if abs(probe.frameRate - 60.0) < 0.05 { targetFPS = 59.94 }
                else if abs(probe.frameRate - 59.94) < 0.05 { targetFPS = 60.0 }
            case .strong:
                gopSize = rng.nextInt(in: 36...100)
                bitrateMult = rng.nextDouble(in: 0.86...1.16)
                if abs(probe.frameRate - 30.0) < 0.05 { targetFPS = 29.97 }
                else if abs(probe.frameRate - 29.97) < 0.05 { targetFPS = 30.0 }
                else if abs(probe.frameRate - 60.0) < 0.05 { targetFPS = 59.94 }
                else if abs(probe.frameRate - 59.94) < 0.05 { targetFPS = 60.0 }
            }

            // 7. Audio fingerprint shift
            let audioEnabled = probe.hasAudio && overrides.enableAudio
            let pitchFactor: Double
            let eqLow: Double
            let eqMid: Double
            let eqHigh: Double
            let pinkNoiseAmp: Double
            let audioDelayMs: Int
            let audioBitrateKbps: Int

            if audioEnabled {
                let pSign: Double = (pitchU < 0.5) ? -1.0 : 1.0
                let pMag = abs(pitchU - 0.5) * 2.0
                switch preset {
                case .soft:
                    pitchFactor = 1.0 + pSign * lerp(0.002, 0.005, pMag) * scale
                    eqLow = rng.nextSigned(magnitude: 0.2...0.5) * scale
                    eqMid = rng.nextSigned(magnitude: 0.2...0.5) * scale
                    eqHigh = rng.nextSigned(magnitude: 0.2...0.5) * scale
                    pinkNoiseAmp = dbToLinear(rng.nextDouble(in: -56.0 ... -52.0))
                    audioDelayMs = 0
                    audioBitrateKbps = [160, 176, 192][rng.nextInt(in: 0...2)]
                case .balanced:
                    pitchFactor = 1.0 + pSign * lerp(0.005, 0.011, pMag) * scale
                    eqLow = rng.nextSigned(magnitude: 0.5...1.2) * scale
                    eqMid = rng.nextSigned(magnitude: 0.4...1.0) * scale
                    eqHigh = rng.nextSigned(magnitude: 0.5...1.3) * scale
                    pinkNoiseAmp = dbToLinear(rng.nextDouble(in: -50.0 ... -46.0))
                    audioDelayMs = rng.nextInt(in: 8...20)
                    audioBitrateKbps = [128, 144, 160, 192][rng.nextInt(in: 0...3)]
                case .strong:
                    pitchFactor = 1.0 + pSign * lerp(0.010, 0.017, pMag) * scale
                    eqLow = rng.nextSigned(magnitude: 0.9...2.0) * scale
                    eqMid = rng.nextSigned(magnitude: 0.8...1.6) * scale
                    eqHigh = rng.nextSigned(magnitude: 0.9...2.1) * scale
                    pinkNoiseAmp = dbToLinear(rng.nextDouble(in: -46.0 ... -43.0))
                    audioDelayMs = rng.nextInt(in: 12...28)
                    audioBitrateKbps = [128, 144, 160, 192][rng.nextInt(in: 0...3)]
                }
            } else {
                pitchFactor = 1.0
                eqLow = 0; eqMid = 0; eqHigh = 0
                pinkNoiseAmp = 0
                audioDelayMs = 0
                audioBitrateKbps = 160
            }

            // 8. Image quality & Metadata
            let imageQuality = rng.nextDouble(in: 0.87...0.94)
            let secondsAgo = rng.nextDouble(in: 1800...(72 * 3600))
            let creationDate = now.addingTimeInterval(-secondsAgo)
            let deviceModel: String? = overrides.metadataMode == .iphoneDevice
                ? iphoneModels[rng.nextInt(in: 0...(iphoneModels.count - 1))]
                : nil

            let stem: String
            switch namingMode {
            case .indexed:
                let suffix = String(format: "r%02d", idx + 1)
                stem = "\(originalStem)_\(suffix)"
            case .cameraStyle:
                let num = rng.nextInt(in: 1000...9999)
                stem = probe.mediaKind == .video ? "IMG_\(num)" : "IMG_\(num)"
            }

            return TransformRecipe(
                seed: copySeed,
                preset: preset,
                copyIndex: idx + 1,
                totalCopies: count,
                cropLeftFraction: cropLeft,
                cropRightFraction: cropRight,
                cropTopFraction: cropTop,
                cropBottomFraction: cropBottom,
                rotationDegrees: rotationDegrees,
                flipHorizontal: overrides.flipHorizontal,
                brightness: brightness,
                contrast: contrast,
                saturation: saturation,
                gamma: gamma,
                redBalance: redBal,
                greenBalance: greenBal,
                blueBalance: blueBal,
                vignetteAngle: vignette,
                grainStrength: grainStrength,
                imageGrainOpacity: imageGrainOpacity,
                speedFactor: speedFactor,
                trimStartSeconds: trimStart,
                trimEndSeconds: trimEnd,
                gopSize: gopSize,
                bitrateMultiplier: bitrateMult,
                targetFrameRate: targetFPS,
                audioEnabled: audioEnabled,
                audioPitchFactor: pitchFactor,
                eqLowDB: eqLow,
                eqMidDB: eqMid,
                eqHighDB: eqHigh,
                pinkNoiseAmplitude: pinkNoiseAmp,
                audioDelayMs: audioDelayMs,
                audioBitrateKbps: audioBitrateKbps,
                imageQuality: imageQuality,
                metadataMode: overrides.metadataMode,
                encoderPreference: overrides.encoderPreference,
                creationDateISO8601: isoFormatter.string(from: creationDate),
                deviceModel: deviceModel,
                outputFilenameStem: stem
            )
        }
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * min(max(t, 0.0), 1.0)
    }

    private static func dbToLinear(_ db: Double) -> Double {
        pow(10.0, db / 20.0)
    }
}
