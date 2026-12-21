import Foundation
import ImageIO
import CoreGraphics

public enum MediaProber {
    public static func probe(url: URL, capabilities: FFmpegCapabilities? = nil) async throws -> MediaProbe {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RefractError.fileNotFound(url)
        }
        guard let kind = MediaKind.detect(from: url) else {
            throw RefractError.unsupportedMediaFormat(url.pathExtension)
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        switch kind {
        case .image:
            return try probeImage(url: url, fileSize: fileSize)
        case .video:
            let caps: FFmpegCapabilities
            if let capabilities {
                caps = capabilities
            } else {
                caps = try await BinaryLocator.shared.resolveCapabilities()
            }
            return try await probeVideo(url: url, fileSize: fileSize, ffprobeURL: caps.ffprobeURL)
        }
    }

    public static func probeImage(url: URL, fileSize: Int64) throws -> MediaProbe {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw RefractError.imageDecodeFailed("Unable to open image source at \(url.lastPathComponent)")
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            throw RefractError.imageDecodeFailed("Unable to read image properties")
        }

        let rawWidth = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
        let rawHeight = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
        guard rawWidth > 0, rawHeight > 0 else {
            throw RefractError.imageDecodeFailed("Invalid image dimensions")
        }

        let orientation = (props[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
        let isRotated90 = (5...8).contains(orientation)
        let displayW = isRotated90 ? rawHeight : rawWidth
        let displayH = isRotated90 ? rawWidth : rawHeight
        let hasAlpha = (props[kCGImagePropertyHasAlpha as String] as? NSNumber)?.boolValue ?? false

        var flatTags: [String: String] = [:]
        flattenMetadataDictionary(props, prefix: "", into: &flatTags)

        return MediaProbe(
            url: url,
            mediaKind: .image,
            width: rawWidth,
            height: rawHeight,
            displayWidth: displayW,
            displayHeight: displayH,
            rotationDegrees: isRotated90 ? 90 : 0,
            durationSeconds: 0,
            frameRate: 0,
            bitrate: 0,
            hasAudio: false,
            audioSampleRate: 0,
            audioChannels: 0,
            isHDR: false,
            colorTransfer: nil,
            pixelFormat: nil,
            hasAlpha: hasAlpha,
            metadataTags: flatTags,
            fileSizeBytes: fileSize
        )
    }

    private static func flattenMetadataDictionary(
        _ dict: [String: Any],
        prefix: String,
        into out: inout [String: String]
    ) {
        let ignoredTopKeys: Set<String> = [
            kCGImagePropertyPixelWidth as String,
            kCGImagePropertyPixelHeight as String,
            kCGImagePropertyDepth as String,
            kCGImagePropertyColorModel as String,
            kCGImagePropertyHasAlpha as String,
            kCGImagePropertyProfileName as String,
            kCGImagePropertyDPIWidth as String,
            kCGImagePropertyDPIHeight as String,
            kCGImagePropertyOrientation as String
        ]

        for (key, value) in dict {
            if prefix.isEmpty && ignoredTopKeys.contains(key) { continue }
            let fullKey = prefix.isEmpty ? key : "\(prefix).\(key)"
            if let nested = value as? [String: Any] {
                flattenMetadataDictionary(nested, prefix: fullKey, into: &out)
            } else if let str = value as? String, !str.isEmpty {
                out[fullKey] = str
            } else if let num = value as? NSNumber {
                out[fullKey] = num.stringValue
            }
        }
    }

    public static func probeVideo(url: URL, fileSize: Int64, ffprobeURL: URL) async throws -> MediaProbe {
        let output = try await ProcessRunner.runCapture(
            executable: ffprobeURL,
            arguments: [
                "-v", "quiet",
                "-print_format", "json",
                "-show_format",
                "-show_streams",
                url.path
            ]
        )
        guard output.exitCode == 0, let data = output.stdout.data(using: .utf8) else {
            throw RefractError.ffprobeFailed(output.stderr.isEmpty ? "exit \(output.exitCode)" : output.stderr)
        }

        let decoded: FFProbeJSON
        do {
            decoded = try JSONDecoder().decode(FFProbeJSON.self, from: data)
        } catch {
            throw RefractError.ffprobeFailed("JSON parse error: \(error.localizedDescription)")
        }

        guard let videoStream = decoded.streams?.first(where: { $0.codec_type == "video" }) else {
            throw RefractError.ffprobeFailed("No video stream found in \(url.lastPathComponent)")
        }

        let audioStream = decoded.streams?.first(where: { $0.codec_type == "audio" })

        let width = videoStream.width ?? 0
        let height = videoStream.height ?? 0
        guard width > 0, height > 0 else {
            throw RefractError.ffprobeFailed("Invalid video dimensions \(width)x\(height)")
        }

        let rotation = extractRotationDegrees(from: videoStream)
        let swapDims = (abs(rotation) % 180) == 90
        let displayWidth = swapDims ? height : width
        let displayHeight = swapDims ? width : height

        let duration = parseDouble(decoded.format?.duration)
            ?? parseDouble(videoStream.duration)
            ?? 0

        let fps = parseFraction(videoStream.avg_frame_rate)
            ?? parseFraction(videoStream.r_frame_rate)
            ?? 30.0

        let bitrate = Int64(decoded.format?.bit_rate ?? "")
            ?? Int64(videoStream.bit_rate ?? "")
            ?? 0

        let transfer = videoStream.color_transfer?.lowercased()
        let pixFmt = videoStream.pix_fmt?.lowercased()
        let isHDR = (transfer == "arib-std-b67" || transfer == "smpte2084")
            || (pixFmt?.contains("10le") == true)
            || (pixFmt?.contains("10be") == true)
            || (pixFmt?.contains("p010") == true)

        var tags: [String: String] = [:]
        if let formatTags = decoded.format?.tags {
            for (k, v) in formatTags { tags["format.\(k)"] = v }
        }
        if let vTags = videoStream.tags {
            for (k, v) in vTags { tags["video.\(k)"] = v }
        }
        if let aTags = audioStream?.tags {
            for (k, v) in aTags { tags["audio.\(k)"] = v }
        }

        return MediaProbe(
            url: url,
            mediaKind: .video,
            width: width,
            height: height,
            displayWidth: displayWidth,
            displayHeight: displayHeight,
            rotationDegrees: rotation,
            durationSeconds: duration,
            frameRate: (fps > 1 && fps <= 240) ? fps : 30.0,
            bitrate: bitrate,
            hasAudio: audioStream != nil,
            audioSampleRate: Int(audioStream?.sample_rate ?? "") ?? 48000,
            audioChannels: audioStream?.channels ?? 2,
            isHDR: isHDR,
            colorTransfer: videoStream.color_transfer,
            pixelFormat: videoStream.pix_fmt,
            hasAlpha: false,
            metadataTags: tags,
            fileSizeBytes: fileSize
        )
    }

    private static func extractRotationDegrees(from stream: FFProbeStream) -> Int {
        if let tagRotate = stream.tags?["rotate"], let deg = Int(tagRotate) {
            return deg
        }
        if let sideData = stream.side_data_list {
            for item in sideData {
                if let rot = item.rotation {
                    return Int(rot.rounded())
                }
            }
        }
        return 0
    }

    private static func parseDouble(_ value: String?) -> Double? {
        guard let value, let d = Double(value), d.isFinite, d > 0 else { return nil }
        return d
    }

    private static func parseFraction(_ value: String?) -> Double? {
        guard let value, !value.isEmpty else { return nil }
        let parts = value.split(separator: "/")
        if parts.count == 2,
           let num = Double(parts[0]),
           let den = Double(parts[1]),
           den > 0 {
            let result = num / den
            return result.isFinite && result > 0 ? result : nil
        }
        return parseDouble(value)
    }
}

private struct FFProbeJSON: Decodable {
    var streams: [FFProbeStream]?
    var format: FFProbeFormat?
}

private struct FFProbeStream: Decodable {
    var codec_type: String?
    var width: Int?
    var height: Int?
    var duration: String?
    var r_frame_rate: String?
    var avg_frame_rate: String?
    var bit_rate: String?
    var pix_fmt: String?
    var color_transfer: String?
    var sample_rate: String?
    var channels: Int?
    var tags: [String: String]?
    var side_data_list: [FFProbeSideData]?
}

private struct FFProbeSideData: Decodable {
    var rotation: Double?
}

private struct FFProbeFormat: Decodable {
    var duration: String?
    var bit_rate: String?
    var tags: [String: String]?
}
