import Foundation

public struct FFmpegCapabilities: Sendable, Equatable {
    public var ffmpegURL: URL
    public var ffprobeURL: URL
    public var cwebpURL: URL?
    public var hasVideoToolboxH264: Bool
    public var hasLibx264: Bool
    public var hasLibOpenH264: Bool
    public var hasAudioToolboxAAC: Bool
    public var hasLibWebP: Bool
    public var hasColorspaceFilter: Bool
    public var hasTonemapFilter: Bool
    public var versionLine: String

    public var preferredSoftwareH264Encoder: String? {
        if hasLibx264 { return "libx264" }
        if hasLibOpenH264 { return "libopenh264" }
        return nil
    }

    public var preferredAACEncoder: String {
        hasAudioToolboxAAC ? "aac_at" : "aac"
    }
}

public actor BinaryLocator {
    public static let shared = BinaryLocator()

    private var cachedCapabilities: FFmpegCapabilities?
    private var customFFmpegPath: String?

    public init() {}

    public func setCustomFFmpegPath(_ path: String?) {
        let normalized = path?.trimmingCharacters(in: .whitespacesAndNewlines)
        let newValue = (normalized?.isEmpty == false) ? normalized : nil
        if customFFmpegPath != newValue {
            customFFmpegPath = newValue
            cachedCapabilities = nil
        }
    }

    public func invalidateCache() {
        cachedCapabilities = nil
    }

    public func resolveCapabilities() async throws -> FFmpegCapabilities {
        if let cached = cachedCapabilities {
            return cached
        }

        guard let ffmpegURL = findBinary(named: "ffmpeg", customPath: customFFmpegPath) else {
            throw RefractError.ffmpegNotFound
        }

        let ffprobeCandidateSameDir = ffmpegURL.deletingLastPathComponent().appendingPathComponent("ffprobe")
        let ffprobeURL: URL
        if FileManager.default.isExecutableFile(atPath: ffprobeCandidateSameDir.path) {
            ffprobeURL = ffprobeCandidateSameDir
        } else if let found = findBinary(named: "ffprobe", customPath: nil) {
            ffprobeURL = found
        } else {
            throw RefractError.ffmpegNotFound
        }

        let cwebpURL = findBinary(named: "cwebp", customPath: nil)

        async let versionOut = ProcessRunner.runCapture(executable: ffmpegURL, arguments: ["-version"])
        async let encodersOut = ProcessRunner.runCapture(executable: ffmpegURL, arguments: ["-hide_banner", "-encoders"])
        async let filtersOut = ProcessRunner.runCapture(executable: ffmpegURL, arguments: ["-hide_banner", "-filters"])

        let versionResult = try await versionOut
        let encodersResult = try await encodersOut
        let filtersResult = try await filtersOut

        let encodersText = encodersResult.stdout
        let filtersText = filtersResult.stdout
        let firstLine = versionResult.stdout.split(separator: "\n").first.map(String.init) ?? "ffmpeg"

        let caps = FFmpegCapabilities(
            ffmpegURL: ffmpegURL,
            ffprobeURL: ffprobeURL,
            cwebpURL: cwebpURL,
            hasVideoToolboxH264: encodersText.contains("h264_videotoolbox"),
            hasLibx264: encodersText.contains("libx264"),
            hasLibOpenH264: encodersText.contains("libopenh264"),
            hasAudioToolboxAAC: encodersText.contains("aac_at"),
            hasLibWebP: encodersText.contains("libwebp"),
            hasColorspaceFilter: filtersText.contains(" colorspace "),
            hasTonemapFilter: filtersText.contains(" tonemap "),
            versionLine: firstLine
        )
        cachedCapabilities = caps
        return caps
    }

    public nonisolated func findBinary(named name: String, customPath: String?) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let customPath, !customPath.isEmpty {
            let customURL = URL(fileURLWithPath: customPath)
            candidates.append(customURL)
        }

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("bin/\(name)"))
        }

        if let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(executableDir.appendingPathComponent(name))
            candidates.append(executableDir.deletingLastPathComponent().appendingPathComponent("Resources/bin/\(name)"))
        }

        let standardPaths = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        for path in standardPaths {
            candidates.append(URL(fileURLWithPath: path))
        }

        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                candidates.append(URL(fileURLWithPath: String(dir)).appendingPathComponent(name))
            }
        }

        for url in candidates where fm.isExecutableFile(atPath: url.path) {
            return url
        }
        return nil
    }
}
