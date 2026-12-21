import Foundation
import RefractCore

public struct BridgeHealthResponse: Codable, Sendable {
    public var app: String
    public var version: String
    public var status: String
    public var ffmpegAvailable: Bool
    public var paired: Bool
    public var port: UInt16

    public init(
        app: String = "Refract",
        version: String = "1.0.0",
        status: String = "ok",
        ffmpegAvailable: Bool,
        paired: Bool,
        port: UInt16
    ) {
        self.app = app
        self.version = version
        self.status = status
        self.ffmpegAvailable = ffmpegAvailable
        self.paired = paired
        self.port = port
    }
}

public struct BridgeConfigSnapshot: Codable, Sendable, Equatable {
    public var defaultPreset: UniquifyPreset
    public var metadataMode: MetadataMode
    public var encoderPreference: EncoderPreference
    public var customPresets: [CustomPreset]

    public init(
        defaultPreset: UniquifyPreset = .balanced,
        metadataMode: MetadataMode = .clean,
        encoderPreference: EncoderPreference = .auto,
        customPresets: [CustomPreset] = []
    ) {
        self.defaultPreset = defaultPreset
        self.metadataMode = metadataMode
        self.encoderPreference = encoderPreference
        self.customPresets = customPresets
    }
}

public struct PairingRequestPayload: Codable, Sendable {
    public var extensionId: String?
    public var extensionName: String?
}

public struct PairingPrompt: Sendable, Identifiable {
    public var id: UUID
    public var extensionId: String
    public var extensionName: String
    public var createdAt: Date

    public init(id: UUID = UUID(), extensionId: String, extensionName: String, createdAt: Date = Date()) {
        self.id = id
        self.extensionId = extensionId
        self.extensionName = extensionName
        self.createdAt = createdAt
    }
}

public struct BridgeCreateJobRequest: Codable, Sendable {
    public var filename: String
    public var mediaKind: MediaKind?
    public var preset: UniquifyPreset?
    public var copies: Int?
    public var totalBytes: Int64?
    public var customPresetId: UUID?
    public var overrides: TransformOverrides?
    public var namingMode: OutputNamingMode?
}

public struct BridgeCreateJobResponse: Codable, Sendable {
    public var jobId: String
    public var chunkSize: Int
}

public enum BridgeJobState: String, Codable, Sendable {
    case uploading
    case queued
    case processing
    case verifying
    case completed
    case failed
    case cancelled
}

public struct BridgeOutputFileInfo: Codable, Sendable {
    public var index: Int
    public var filename: String
    public var mimeType: String
    public var sizeBytes: Int64
    public var verification: VerificationReport
}

public struct BridgeJobStatusResponse: Codable, Sendable {
    public var jobId: String
    public var filename: String
    public var status: BridgeJobState
    public var progress: Double
    public var phase: String
    public var error: String?
    public var files: [BridgeOutputFileInfo]
}

public struct BridgeActivitySummary: Codable, Sendable, Identifiable {
    public var id: String
    public var filename: String
    public var status: BridgeJobState
    public var progress: Double
    public var createdAt: Date
    public var outputCount: Int

    public init(
        id: String,
        filename: String,
        status: BridgeJobState,
        progress: Double,
        createdAt: Date,
        outputCount: Int
    ) {
        self.id = id
        self.filename = filename
        self.status = status
        self.progress = progress
        self.createdAt = createdAt
        self.outputCount = outputCount
    }
}
