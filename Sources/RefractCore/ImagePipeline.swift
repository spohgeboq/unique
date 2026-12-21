import Foundation
import CoreImage
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct ImageOutputDescriptor: Sendable {
    public var url: URL
    public var mimeType: String
}

public enum ImagePipeline {
    #if compiler(>=6.2)
    private static let sharedContext: CIContext = {
        CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
            .highQualityDownsample: true
        ])
    }()
    #else
    nonisolated(unsafe) private static let sharedContext: CIContext = {
        CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
            .highQualityDownsample: true
        ])
    }()
    #endif

    public static func process(
        probe: MediaProbe,
        recipe: TransformRecipe,
        outputDirectory: URL,
        capabilities: FFmpegCapabilities?
    ) async throws -> ImageOutputDescriptor {
        guard var image = CIImage(
            contentsOf: probe.url,
            options: [.applyOrientationProperty: true]
        ) else {
            throw RefractError.imageDecodeFailed("CoreImage could not decode \(probe.url.lastPathComponent)")
        }

        // Normalize origin to (0, 0)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        let origW = image.extent.width
        let origH = image.extent.height
        guard origW >= 2, origH >= 2 else {
            throw RefractError.imageDecodeFailed("Image too small")
        }

        // 1. Optional micro-rotation around image center
        if abs(recipe.rotationDegrees) > 0.001 {
            let rad = CGFloat(recipe.rotationDegrees * .pi / 180.0)
            let cx = origW / 2.0
            let cy = origH / 2.0
            let transform = CGAffineTransform(translationX: cx, y: cy)
                .rotated(by: rad)
                .translatedBy(x: -cx, y: -cy)
            image = image.transformed(by: transform)
        }

        // 2. Asymmetric micro-crop inside original coordinate box + Lanczos rescale to original dims
        let cropX = origW * CGFloat(recipe.cropLeftFraction)
        let cropY = origH * CGFloat(recipe.cropBottomFraction)
        let cropW = max(2.0, origW * CGFloat(1.0 - recipe.cropLeftFraction - recipe.cropRightFraction))
        let cropH = max(2.0, origH * CGFloat(1.0 - recipe.cropTopFraction - recipe.cropBottomFraction))
        let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        image = image.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))

        let scaleX = origW / image.extent.width
        let scaleY = origH / image.extent.height
        if abs(scaleX - 1.0) > 0.0001 || abs(scaleY - 1.0) > 0.0001 {
            if let lanczos = CIFilter(name: "CILanczosScaleTransform") {
                lanczos.setValue(image, forKey: kCIInputImageKey)
                lanczos.setValue(scaleY, forKey: kCIInputScaleKey)
                lanczos.setValue(scaleX / scaleY, forKey: kCIInputAspectRatioKey)
                if let out = lanczos.outputImage {
                    image = out
                }
            } else {
                image = image.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            }
        }
        let targetRect = CGRect(x: 0, y: 0, width: origW.rounded(), height: origH.rounded())
        image = image.cropped(to: targetRect)

        // 3. Optional horizontal mirror (off by default)
        if recipe.flipHorizontal {
            image = image.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -targetRect.width, y: 0))
        }

        // 4. Subtle color & tone refraction
        if let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(image, forKey: kCIInputImageKey)
            controls.setValue(recipe.brightness, forKey: kCIInputBrightnessKey)
            controls.setValue(recipe.contrast, forKey: kCIInputContrastKey)
            controls.setValue(recipe.saturation, forKey: kCIInputSaturationKey)
            if let out = controls.outputImage { image = out }
        }

        if abs(recipe.gamma - 1.0) > 0.0005, let gamma = CIFilter(name: "CIGammaAdjust") {
            gamma.setValue(image, forKey: kCIInputImageKey)
            gamma.setValue(recipe.gamma, forKey: "inputPower")
            if let out = gamma.outputImage { image = out }
        }

        if abs(recipe.redBalance) > 0.0001 || abs(recipe.greenBalance) > 0.0001 || abs(recipe.blueBalance) > 0.0001,
           let matrix = CIFilter(name: "CIColorMatrix") {
            matrix.setValue(image, forKey: kCIInputImageKey)
            matrix.setValue(CIVector(x: 1.0 + recipe.redBalance, y: 0, z: 0, w: 0), forKey: "inputRVector")
            matrix.setValue(CIVector(x: 0, y: 1.0 + recipe.greenBalance, z: 0, w: 0), forKey: "inputGVector")
            matrix.setValue(CIVector(x: 0, y: 0, z: 1.0 + recipe.blueBalance, w: 0), forKey: "inputBVector")
            matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            if let out = matrix.outputImage { image = out }
        }

        // 5. Subtle organic sensor grain
        if recipe.imageGrainOpacity > 0.0005,
           let noiseGen = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let offsetX = CGFloat(recipe.seed % 1024)
            let offsetY = CGFloat((recipe.seed >> 10) % 1024)
            let noiseCrop = noiseGen
                .transformed(by: CGAffineTransform(translationX: -offsetX, y: -offsetY))
                .cropped(to: targetRect)
            if let monoNoise = CIFilter(name: "CIColorMatrix") {
                monoNoise.setValue(noiseCrop, forKey: kCIInputImageKey)
                let w: CGFloat = 0.333
                monoNoise.setValue(CIVector(x: w, y: w, z: w, w: 0), forKey: "inputRVector")
                monoNoise.setValue(CIVector(x: w, y: w, z: w, w: 0), forKey: "inputGVector")
                monoNoise.setValue(CIVector(x: w, y: w, z: w, w: 0), forKey: "inputBVector")
                monoNoise.setValue(CIVector(x: 0, y: 0, z: 0, w: CGFloat(recipe.imageGrainOpacity)), forKey: "inputAVector")
                if let tintedNoise = monoNoise.outputImage,
                   let comp = CIFilter(name: "CISourceOverCompositing") {
                    comp.setValue(tintedNoise, forKey: kCIInputImageKey)
                    comp.setValue(image, forKey: kCIInputBackgroundImageKey)
                    if let blended = comp.outputImage {
                        image = blended.cropped(to: targetRect)
                    }
                }
            }
        }

        guard let cgImage = sharedContext.createCGImage(image, from: targetRect) else {
            throw RefractError.imageEncodeFailed("Failed to render CoreImage output")
        }

        // Choose output format cleanly (preserving native formats, handling WebP gracefully)
        let srcExt = probe.url.pathExtension.lowercased()
        let (targetExt, utType, mimeType, needsWebPConvert) = resolveOutputFormat(
            sourceExt: srcExt,
            hasAlpha: probe.hasAlpha,
            capabilities: capabilities
        )

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let finalURL = outputDirectory.appendingPathComponent("\(recipe.outputFilenameStem).\(targetExt)")

        if needsWebPConvert {
            let tempPNG = outputDirectory.appendingPathComponent(".\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tempPNG) }
            try writeCGImage(cgImage, to: tempPNG, utType: UTType.png, recipe: recipe)
            try await encodeWebP(fromPNG: tempPNG, to: finalURL, quality: recipe.imageQuality, capabilities: capabilities)
            return ImageOutputDescriptor(url: finalURL, mimeType: "image/webp")
        } else {
            try writeCGImage(cgImage, to: finalURL, utType: utType, recipe: recipe)
            return ImageOutputDescriptor(url: finalURL, mimeType: mimeType)
        }
    }

    private static func resolveOutputFormat(
        sourceExt: String,
        hasAlpha: Bool,
        capabilities: FFmpegCapabilities?
    ) -> (ext: String, utType: UTType, mimeType: String, needsWebPConvert: Bool) {
        switch sourceExt {
        case "png":
            return ("png", .png, "image/png", false)
        case "heic", "heif":
            return ("heic", .heic, "image/heic", false)
        case "tiff", "tif":
            return ("tiff", .tiff, "image/tiff", false)
        case "webp":
            if capabilities?.cwebpURL != nil || capabilities?.hasLibWebP == true {
                return ("webp", .png, "image/webp", true)
            }
            if hasAlpha {
                return ("png", .png, "image/png", false)
            }
            return ("jpg", .jpeg, "image/jpeg", false)
        default:
            return ("jpg", .jpeg, "image/jpeg", false)
        }
    }

    private static func writeCGImage(
        _ cgImage: CGImage,
        to url: URL,
        utType: UTType,
        recipe: TransformRecipe
    ) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, utType.identifier as CFString, 1, nil) else {
            throw RefractError.imageEncodeFailed("Could not create image destination for \(utType.identifier)")
        }

        // Start from an empty properties dict so zero EXIF/GPS/IPTC/XMP tags leak through.
        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: recipe.imageQuality
        ]

        if recipe.metadataMode == .iphoneDevice {
            let exifDate = formatExifDate(fromISO: recipe.creationDateISO8601)
            let model = recipe.deviceModel ?? "iPhone 16 Pro"
            props[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFMake: "Apple",
                kCGImagePropertyTIFFModel: model,
                kCGImagePropertyTIFFDateTime: exifDate
            ]
            props[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifDateTimeOriginal: exifDate,
                kCGImagePropertyExifDateTimeDigitized: exifDate
            ]
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw RefractError.imageEncodeFailed("Failed to finalize encoded image at \(url.lastPathComponent)")
        }
    }

    private static func encodeWebP(
        fromPNG pngURL: URL,
        to webpURL: URL,
        quality: Double,
        capabilities: FFmpegCapabilities?
    ) async throws {
        let q = Int((quality * 100.0).rounded())
        if let cwebp = capabilities?.cwebpURL {
            let res = try await ProcessRunner.runCapture(
                executable: cwebp,
                arguments: ["-q", "\(q)", "-metadata", "none", pngURL.path, "-o", webpURL.path]
            )
            guard res.exitCode == 0 else {
                throw RefractError.imageEncodeFailed("cwebp failed: \(res.stderr)")
            }
            return
        }
        if let caps = capabilities, caps.hasLibWebP {
            let res = try await ProcessRunner.runCapture(
                executable: caps.ffmpegURL,
                arguments: ["-y", "-i", pngURL.path, "-c:v", "libwebp", "-quality", "\(q)", "-map_metadata", "-1", webpURL.path]
            )
            guard res.exitCode == 0 else {
                throw RefractError.imageEncodeFailed("ffmpeg libwebp failed: \(res.stderr)")
            }
            return
        }
        throw RefractError.imageEncodeFailed("No WebP encoder available")
    }

    private static func formatExifDate(fromISO iso: String) -> String {
        let isoParser = ISO8601DateFormatter()
        let date = isoParser.date(from: iso) ?? Date()
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return df.string(from: date)
    }
}
