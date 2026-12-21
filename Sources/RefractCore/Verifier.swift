import Foundation
import CryptoKit
import CoreGraphics
import CoreImage
import ImageIO

public enum UniqueVerifier {
    private static let sensitiveTagFragments: [String] = [
        "encoder", "software", "handler", "gps", "location", "make", "model",
        "serial", "artist", "comment", "copyright", "com.apple.quicktime",
        "exif", "xmp", "iptc", "creation_time", "date"
    ]

    public static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1_048_576) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 64-bit DCT perceptual hash (pHash) computed on a 32x32 grayscale downsample.
    public static func computePHash(cgImage: CGImage) -> UInt64 {
        let size = 32
        var pixels = [UInt8](repeating: 0, count: size * size)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 0
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Compute 8x8 top-left 2D DCT coefficients
        let kMax = 8
        var cosTable = [[Double]](repeating: [Double](repeating: 0, count: size), count: kMax)
        for u in 0..<kMax {
            for x in 0..<size {
                cosTable[u][x] = cos(((2.0 * Double(x) + 1.0) * Double(u) * .pi) / (2.0 * Double(size)))
            }
        }

        // Row DCT into temp [size][kMax]
        var rowDCT = [[Double]](repeating: [Double](repeating: 0, count: kMax), count: size)
        for y in 0..<size {
            let rowOffset = y * size
            for u in 0..<kMax {
                var sum = 0.0
                for x in 0..<size {
                    sum += Double(pixels[rowOffset + x]) * cosTable[u][x]
                }
                rowDCT[y][u] = sum
            }
        }

        // Column DCT into 8x8 matrix (skip DC [0,0] when computing median)
        var dctValues = [Double]()
        dctValues.reserveCapacity(64)
        for v in 0..<kMax {
            for u in 0..<kMax {
                var sum = 0.0
                for y in 0..<size {
                    sum += rowDCT[y][u] * cosTable[v][y]
                }
                dctValues.append(sum)
            }
        }

        let acValues = Array(dctValues.dropFirst()).sorted()
        let median = acValues[acValues.count / 2]

        var hash: UInt64 = 0
        for i in 0..<64 {
            if dctValues[i] > median {
                hash |= (1 << UInt64(i))
            }
        }
        return hash
    }

    public static func hammingPercent(_ a: UInt64, _ b: UInt64) -> Double {
        let diff = (a ^ b).nonzeroBitCount
        return (Double(diff) / 64.0) * 100.0
    }

    /// Computes windowed luminance SSIM on two aligned images downsampled to a consistent grid.
    public static func computeLuminanceSSIM(_ imgA: CGImage, _ imgB: CGImage) -> Double {
        let w = 256
        let h = 256
        guard let lumA = grayscalePixels(from: imgA, width: w, height: h),
              let lumB = grayscalePixels(from: imgB, width: w, height: h) else {
            return 0.0
        }

        let blockSize = 8
        let c1 = (0.01 * 255.0) * (0.01 * 255.0)
        let c2 = (0.03 * 255.0) * (0.03 * 255.0)
        var ssimSum = 0.0
        var blockCount = 0

        for by in stride(from: 0, to: h, by: blockSize) {
            for bx in stride(from: 0, to: w, by: blockSize) {
                let n = Double(blockSize * blockSize)
                var meanA = 0.0
                var meanB = 0.0
                for dy in 0..<blockSize {
                    let row = (by + dy) * w + bx
                    for dx in 0..<blockSize {
                        meanA += Double(lumA[row + dx])
                        meanB += Double(lumB[row + dx])
                    }
                }
                meanA /= n
                meanB /= n

                var varA = 0.0
                var varB = 0.0
                var covAB = 0.0
                for dy in 0..<blockSize {
                    let row = (by + dy) * w + bx
                    for dx in 0..<blockSize {
                        let da = Double(lumA[row + dx]) - meanA
                        let db = Double(lumB[row + dx]) - meanB
                        varA += da * da
                        varB += db * db
                        covAB += da * db
                    }
                }
                varA /= n
                varB /= n
                covAB /= n

                let numerator = (2.0 * meanA * meanB + c1) * (2.0 * covAB + c2)
                let denominator = (meanA * meanA + meanB * meanB + c1) * (varA + varB + c2)
                if denominator > 0 {
                    ssimSum += numerator / denominator
                    blockCount += 1
                }
            }
        }
        guard blockCount > 0 else { return 0.0 }
        return min(max(ssimSum / Double(blockCount), 0.0), 1.0)
    }

    /// Applies ONLY the recipe's geometric transforms (rotation, crop, flip) to a reference CGImage
    /// so SSIM measures true human-perceived visual fidelity (color, grain, compression) without
    /// pixel-shift false penalties.
    public static func applyGeometricAlignment(
        to cgImage: CGImage,
        recipe: TransformRecipe,
        isFFmpegVideo: Bool = false
    ) -> CGImage {
        let ciCtx = CIContext(options: [.useSoftwareRenderer: false])
        var img = CIImage(cgImage: cgImage)
        let origW = img.extent.width
        let origH = img.extent.height

        if abs(recipe.rotationDegrees) > 0.001 {
            // FFmpeg rotate uses clockwise positive angles (Y-down), whereas CoreImage uses CCW positive (Y-up).
            let signedDeg = isFFmpegVideo ? -recipe.rotationDegrees : recipe.rotationDegrees
            let rad = CGFloat(signedDeg * .pi / 180.0)
            let cx = origW / 2.0
            let cy = origH / 2.0
            img = img.transformed(
                by: CGAffineTransform(translationX: cx, y: cy)
                    .rotated(by: rad)
                    .translatedBy(x: -cx, y: -cy)
            )
        }

        let cropX = origW * CGFloat(recipe.cropLeftFraction)
        let cropY = origH * CGFloat(recipe.cropBottomFraction)
        let cropW = max(2.0, origW * CGFloat(1.0 - recipe.cropLeftFraction - recipe.cropRightFraction))
        let cropH = max(2.0, origH * CGFloat(1.0 - recipe.cropTopFraction - recipe.cropBottomFraction))
        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        img = img.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))

        let sx = origW / max(1, img.extent.width)
        let sy = origH / max(1, img.extent.height)
        img = img.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        let targetRect = CGRect(x: 0, y: 0, width: origW, height: origH)
        img = img.cropped(to: targetRect)

        if recipe.flipHorizontal {
            img = img.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -origW, y: 0))
        }

        return ciCtx.createCGImage(img, from: targetRect) ?? cgImage
    }

    public static func verify(
        originalProbe: MediaProbe,
        outputURL: URL,
        recipe: TransformRecipe,
        capabilities: FFmpegCapabilities?,
        processingDurationSeconds: Double
    ) async throws -> VerificationReport {
        let originalHash = try sha256Hex(of: originalProbe.url)
        let outputHash = try sha256Hex(of: outputURL)
        let outputProbe = try await MediaProber.probe(url: outputURL, capabilities: capabilities)

        // Identify original sensitive metadata tags that were stripped or replaced
        let strippedTags = originalProbe.metadataTags.keys.filter { key in
            let lower = key.lowercased()
            let isSensitive = sensitiveTagFragments.contains { lower.contains($0) }
            guard isSensitive else { return false }
            let origVal = originalProbe.metadataTags[key]
            let newVal = outputProbe.metadataTags[key]
            return newVal == nil || newVal != origVal
        }.sorted()

        let metadataClean = outputProbe.metadataTags["format.encoder"] == nil
            || outputProbe.metadataTags["format.encoder"] != originalProbe.metadataTags["format.encoder"]

        let ssim: Double
        let shiftPercent: Double

        switch originalProbe.mediaKind {
        case .image:
            let origCG = loadOrientedCGImage(from: originalProbe.url)
            let outCG = loadOrientedCGImage(from: outputURL)
            if let origCG, let outCG {
                // Unaligned pHash (what deduplication algorithms see)
                shiftPercent = hammingPercent(computePHash(cgImage: origCG), computePHash(cgImage: outCG))
                // Recipe-aligned SSIM (what the human eye perceives)
                let alignedOrig = applyGeometricAlignment(to: origCG, recipe: recipe)
                ssim = computeLuminanceSSIM(alignedOrig, outCG)
            } else {
                shiftPercent = 0
                ssim = 0
            }

        case .video:
            if let caps = capabilities {
                let metrics = await verifyVideoSamples(
                    originalProbe: originalProbe,
                    outputProbe: outputProbe,
                    recipe: recipe,
                    ffmpegURL: caps.ffmpegURL
                )
                ssim = metrics.ssim
                shiftPercent = metrics.pHashShift
            } else {
                ssim = 0
                shiftPercent = 0
            }
        }

        return VerificationReport(
            originalSHA256: originalHash,
            outputSHA256: outputHash,
            isBinaryUnique: originalHash != outputHash,
            originalMetadataCount: originalProbe.metadataTags.count,
            outputMetadataCount: outputProbe.metadataTags.count,
            strippedSensitiveTags: strippedTags,
            metadataClean: metadataClean,
            visualSimilaritySSIM: ssim,
            perceptualShiftPercent: shiftPercent,
            lowShiftWarning: shiftPercent < 8.0,
            processingDurationSeconds: processingDurationSeconds
        )
    }

    private static func verifyVideoSamples(
        originalProbe: MediaProbe,
        outputProbe: MediaProbe,
        recipe: TransformRecipe,
        ffmpegURL: URL
    ) async -> (ssim: Double, pHashShift: Double) {
        let outDuration = max(0.2, outputProbe.durationSeconds)
        let fractions: [Double] = outDuration < 1.5 ? [0.5] : [0.15, 0.35, 0.50, 0.65, 0.85]
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("refract-verify-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var ssimValues: [Double] = []
        var shiftValues: [Double] = []

        for (i, frac) in fractions.enumerated() {
            let tOut = max(0.05, min(outDuration - 0.05, outDuration * frac))
            // Unaligned timestamp at same relative position for pHash comparison
            let tOrigUnaligned = max(0.05, min(originalProbe.durationSeconds - 0.05, originalProbe.durationSeconds * frac))
            // Recipe-compensated timestamp for aligned SSIM visual fidelity
            let tOrigAligned = max(0.05, min(originalProbe.durationSeconds - 0.05, recipe.trimStartSeconds + tOut * recipe.speedFactor))

            let outFrameURL = tempDir.appendingPathComponent("out_\(i).png")
            let origUnalignedURL = tempDir.appendingPathComponent("orig_u_\(i).png")
            let origAlignedURL = tempDir.appendingPathComponent("orig_a_\(i).png")

            async let okOut = extractFrame(ffmpegURL: ffmpegURL, videoURL: outputProbe.url, timestamp: tOut, to: outFrameURL)
            async let okOrigU = extractFrame(ffmpegURL: ffmpegURL, videoURL: originalProbe.url, timestamp: tOrigUnaligned, to: origUnalignedURL)
            async let okOrigA = extractFrame(ffmpegURL: ffmpegURL, videoURL: originalProbe.url, timestamp: tOrigAligned, to: origAlignedURL)

            guard await okOut, let outCG = loadOrientedCGImage(from: outFrameURL) else { continue }
            if await okOrigU, let origUCG = loadOrientedCGImage(from: origUnalignedURL) {
                shiftValues.append(hammingPercent(computePHash(cgImage: origUCG), computePHash(cgImage: outCG)))
            }
            if await okOrigA, let origACG = loadOrientedCGImage(from: origAlignedURL) {
                let aligned = applyGeometricAlignment(to: origACG, recipe: recipe, isFFmpegVideo: true)
                ssimValues.append(computeLuminanceSSIM(aligned, outCG))
            }
        }

        let avgSSIM = ssimValues.isEmpty ? 0.0 : ssimValues.reduce(0, +) / Double(ssimValues.count)
        let avgShift = shiftValues.isEmpty ? 0.0 : shiftValues.reduce(0, +) / Double(shiftValues.count)
        return (avgSSIM, avgShift)
    }

    private static func extractFrame(
        ffmpegURL: URL,
        videoURL: URL,
        timestamp: Double,
        to pngURL: URL
    ) async -> Bool {
        do {
            // Hybrid fast + frame-accurate seek (stays fast on multi-hour 4K while exact to the frame)
            var args: [String] = ["-y", "-hide_banner", "-loglevel", "error"]
            if timestamp > 1.5 {
                let coarse = timestamp - 1.0
                args += ["-ss", String(format: "%.3f", coarse), "-i", videoURL.path, "-ss", "1.000"]
            } else {
                args += ["-i", videoURL.path, "-ss", String(format: "%.3f", timestamp)]
            }
            args += [
                "-frames:v", "1",
                "-vf", "scale=320:-2",
                pngURL.path
            ]
            let res = try await ProcessRunner.runCapture(
                executable: ffmpegURL,
                arguments: args
            )
            return res.exitCode == 0 && FileManager.default.fileExists(atPath: pngURL.path)
        } catch {
            return false
        }
    }

    private static func loadOrientedCGImage(from url: URL) -> CGImage? {
        guard let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
        let ctx = CIContext(options: nil)
        return ctx.createCGImage(ci, from: ci.extent)
    }

    private static func grayscalePixels(from cgImage: CGImage, width: Int, height: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: width * height)
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
