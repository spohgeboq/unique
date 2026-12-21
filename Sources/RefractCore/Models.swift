import Foundation

public enum MediaKind: String, Codable, Sendable, CaseIterable {
    case video
    case image

    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "webm", "avi", "mts", "m2ts", "ts"
    ]

    public static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "tiff", "tif"
    ]

    public static func detect(from url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if videoExtensions.contains(ext) { return .video }
        if imageExtensions.contains(ext) { return .image }
        return nil
    }
}

public enum UniquifyPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case soft
    case balanced
    case strong

    public var id: String { rawValue }

    public var expectedMinSSIM: Double {
        switch self {
        case .soft: return 0.93
        case .balanced: return 0.88
        case .strong: return 0.80
        }
    }
}

public enum MetadataMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case clean
    case iphoneDevice

    public var id: String { rawValue }
}

public enum EncoderPreference: String, Codable, Sendable, CaseIterable, Identifiable {
    case auto
    case software

    public var id: String { rawValue }
}

public enum OutputNamingMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case indexed
    case cameraStyle

    public var id: String { rawValue }
}

public struct TransformOverrides: Codable, Sendable, Equatable {
    public var enableCrop: Bool
    public var enableRotation: Bool
    public var enableColor: Bool
    public var enableGrain: Bool
    public var enableSpeed: Bool
    public var enableTrim: Bool
    public var enableAudio: Bool
    public var flipHorizontal: Bool
    public var metadataMode: MetadataMode
    public var encoderPreference: EncoderPreference
    public var intensityScale: Double // 0.5 ... 1.5 (1.0 = default preset strength)

    public init(
        enableCrop: Bool = true,
        enableRotation: Bool = true,
        enableColor: Bool = true,
        enableGrain: Bool = true,
        enableSpeed: Bool = true,
        enableTrim: Bool = true,
        enableAudio: Bool = true,
        flipHorizontal: Bool = false,
        metadataMode: MetadataMode = .clean,
        encoderPreference: EncoderPreference = .auto,
        intensityScale: Double = 1.0
    ) {
        self.enableCrop = enableCrop
        self.enableRotation = enableRotation
        self.enableColor = enableColor
        self.enableGrain = enableGrain
        self.enableSpeed = enableSpeed
        self.enableTrim = enableTrim
        self.enableAudio = enableAudio
        self.flipHorizontal = flipHorizontal
        self.metadataMode = metadataMode
        self.encoderPreference = encoderPreference
        self.intensityScale = min(max(intensityScale, 0.5), 1.5)
    }

    public static let `default` = TransformOverrides()
}

public struct CustomPreset: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var basePreset: UniquifyPreset
    public var overrides: TransformOverrides

    public init(
        id: UUID = UUID(),
        name: String,
        basePreset: UniquifyPreset,
        overrides: TransformOverrides
    ) {
        self.id = id
        self.name = name
        self.basePreset = basePreset
        self.overrides = overrides
    }
}

public struct MediaProbe: Codable, Sendable, Equatable {
    public var url: URL
    public var mediaKind: MediaKind
    public var width: Int
    public var height: Int
    public var displayWidth: Int
    public var displayHeight: Int
    public var rotationDegrees: Int
    public var durationSeconds: Double
    public var frameRate: Double
    public var bitrate: Int64
    public var hasAudio: Bool
    public var audioSampleRate: Int
    public var audioChannels: Int
    public var isHDR: Bool
    public var colorTransfer: String?
    public var pixelFormat: String?
    public var hasAlpha: Bool
    public var metadataTags: [String: String]
    public var fileSizeBytes: Int64

    public init(
        url: URL,
        mediaKind: MediaKind,
        width: Int,
        height: Int,
        displayWidth: Int? = nil,
        displayHeight: Int? = nil,
        rotationDegrees: Int = 0,
        durationSeconds: Double = 0,
        frameRate: Double = 30,
        bitrate: Int64 = 0,
        hasAudio: Bool = false,
        audioSampleRate: Int = 48000,
        audioChannels: Int = 2,
        isHDR: Bool = false,
        colorTransfer: String? = nil,
        pixelFormat: String? = nil,
        hasAlpha: Bool = false,
        metadataTags: [String: String] = [:],
        fileSizeBytes: Int64 = 0
    ) {
        self.url = url
        self.mediaKind = mediaKind
        self.width = width
        self.height = height
        self.displayWidth = displayWidth ?? width
        self.displayHeight = displayHeight ?? height
        self.rotationDegrees = rotationDegrees
        self.durationSeconds = durationSeconds
        self.frameRate = frameRate
        self.bitrate = bitrate
        self.hasAudio = hasAudio
        self.audioSampleRate = audioSampleRate
        self.audioChannels = audioChannels
        self.isHDR = isHDR
        self.colorTransfer = colorTransfer
        self.pixelFormat = pixelFormat
        self.hasAlpha = hasAlpha
        self.metadataTags = metadataTags
        self.fileSizeBytes = fileSizeBytes
    }

    public var evenTargetWidth: Int {
        max(2, (displayWidth / 2) * 2)
    }

    public var evenTargetHeight: Int {
        max(2, (displayHeight / 2) * 2)
    }
}

public struct TransformRecipe: Codable, Sendable, Equatable {
    public var seed: UInt64
    public var preset: UniquifyPreset
    public var copyIndex: Int
    public var totalCopies: Int

    // Geometric
    public var cropLeftFraction: Double
    public var cropRightFraction: Double
    public var cropTopFraction: Double
    public var cropBottomFraction: Double
    public var rotationDegrees: Double
    public var flipHorizontal: Bool

    // Color & Tone
    public var brightness: Double          // -0.05 ... 0.05
    public var contrast: Double            // 0.94 ... 1.06
    public var saturation: Double          // 0.93 ... 1.07
    public var gamma: Double               // 0.96 ... 1.04
    public var redBalance: Double          // -0.03 ... 0.03
    public var greenBalance: Double        // -0.03 ... 0.03
    public var blueBalance: Double         // -0.03 ... 0.03
    public var vignetteAngle: Double       // 0 = off, else radians e.g. 0.14...0.22

    // Texture
    public var grainStrength: Int          // 0...8 (FFmpeg noise alls)
    public var imageGrainOpacity: Double   // 0...0.03 (CoreImage grain blend)

    // Temporal (Video)
    public var speedFactor: Double         // 0.965 ... 1.035
    public var trimStartSeconds: Double
    public var trimEndSeconds: Double
    public var gopSize: Int
    public var bitrateMultiplier: Double
    public var targetFrameRate: Double?

    // Audio
    public var audioEnabled: Bool
    public var audioPitchFactor: Double    // 0.982 ... 1.018
    public var eqLowDB: Double
    public var eqMidDB: Double
    public var eqHighDB: Double
    public var pinkNoiseAmplitude: Double  // linear amplitude e.g. 0.0018 (-55dB) ... 0.0063 (-44dB)
    public var audioDelayMs: Int
    public var audioBitrateKbps: Int

    // Image encoding
    public var imageQuality: Double        // 0.86 ... 0.95

    // Metadata & Container
    public var metadataMode: MetadataMode
    public var encoderPreference: EncoderPreference
    public var creationDateISO8601: String
    public var deviceModel: String?
    public var outputFilenameStem: String
}

public struct VerificationReport: Codable, Sendable, Equatable {
    public var originalSHA256: String
    public var outputSHA256: String
    public var isBinaryUnique: Bool
    public var originalMetadataCount: Int
    public var outputMetadataCount: Int
    public var strippedSensitiveTags: [String]
    public var metadataClean: Bool
    public var visualSimilaritySSIM: Double     // 0.0 ... 1.0 (recipe-aligned)
    public var perceptualShiftPercent: Double   // 0.0 ... 100.0 (unaligned pHash Hamming %)
    public var lowShiftWarning: Bool
    public var processingDurationSeconds: Double

    public init(
        originalSHA256: String,
        outputSHA256: String,
        isBinaryUnique: Bool,
        originalMetadataCount: Int,
        outputMetadataCount: Int,
        strippedSensitiveTags: [String],
        metadataClean: Bool,
        visualSimilaritySSIM: Double,
        perceptualShiftPercent: Double,
        lowShiftWarning: Bool,
        processingDurationSeconds: Double
    ) {
        self.originalSHA256 = originalSHA256
        self.outputSHA256 = outputSHA256
        self.isBinaryUnique = isBinaryUnique
        self.originalMetadataCount = originalMetadataCount
        self.outputMetadataCount = outputMetadataCount
        self.strippedSensitiveTags = strippedSensitiveTags
        self.metadataClean = metadataClean
        self.visualSimilaritySSIM = visualSimilaritySSIM
        self.perceptualShiftPercent = perceptualShiftPercent
        self.lowShiftWarning = lowShiftWarning
        self.processingDurationSeconds = processingDurationSeconds
    }
}

public struct ProcessedCopyResult: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(copyIndex)-\(outputURL.lastPathComponent)" }
    public var copyIndex: Int
    public var outputURL: URL
    public var mimeType: String
    public var outputFileSizeBytes: Int64
    public var recipe: TransformRecipe
    public var verification: VerificationReport

    public init(
        copyIndex: Int,
        outputURL: URL,
        mimeType: String,
        outputFileSizeBytes: Int64,
        recipe: TransformRecipe,
        verification: VerificationReport
    ) {
        self.copyIndex = copyIndex
        self.outputURL = outputURL
        self.mimeType = mimeType
        self.outputFileSizeBytes = outputFileSizeBytes
        self.recipe = recipe
        self.verification = verification
    }
}

public enum RefractError: Error, LocalizedError, Sendable {
    case unsupportedMediaFormat(String)
    case ffmpegNotFound
    case ffprobeFailed(String)
    case encodingFailed(String)
    case imageDecodeFailed(String)
    case imageEncodeFailed(String)
    case cancelled
    case invalidCopyCount(Int)
    case fileNotFound(URL)

    public var errorDescription: String? {
        switch self {
        case .unsupportedMediaFormat(let ext):
            return "Unsupported media format: .\(ext)"
        case .ffmpegNotFound:
            return "FFmpeg binary was not found. Install via Homebrew (brew install ffmpeg) or choose a binary path in Settings."
        case .ffprobeFailed(let details):
            return "Could not inspect media file: \(details)"
        case .encodingFailed(let details):
            return "Media processing failed: \(details)"
        case .imageDecodeFailed(let details):
            return "Could not decode image: \(details)"
        case .imageEncodeFailed(let details):
            return "Could not write processed image: \(details)"
        case .cancelled:
            return "Processing was cancelled."
        case .invalidCopyCount(let n):
            return "Copy count must be between 1 and 20 (received \(n))."
        case .fileNotFound(let url):
            return "File not found: \(url.path)"
        }
    }
}
