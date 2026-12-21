import Foundation

public struct ProcessingProgress: Sendable {
    public var completedCopies: Int
    public var totalCopies: Int
    public var activeCopyIndex: Int
    public var fractionCompleted: Double
    public var phase: Phase

    public enum Phase: String, Sendable {
        case probing
        case processing
        case verifying
        case completed
    }
}

public actor RefractEngine {
    public static let shared = RefractEngine()

    public init() {}

    public func processFile(
        inputURL: URL,
        outputDirectory: URL,
        preset: UniquifyPreset = .balanced,
        overrides: TransformOverrides = .default,
        copies: Int = 1,
        namingMode: OutputNamingMode = .indexed,
        maxConcurrentVideoJobs: Int = 2,
        baseSeed: UInt64? = nil,
        onProgress: (@Sendable (ProcessingProgress) -> Void)? = nil
    ) async throws -> (probe: MediaProbe, results: [ProcessedCopyResult]) {
        guard (1...RecipeGenerator.maxCopies).contains(copies) else {
            throw RefractError.invalidCopyCount(copies)
        }
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            throw RefractError.fileNotFound(inputURL)
        }
        guard let mediaKind = MediaKind.detect(from: inputURL) else {
            throw RefractError.unsupportedMediaFormat(inputURL.pathExtension)
        }

        onProgress?(ProcessingProgress(
            completedCopies: 0,
            totalCopies: copies,
            activeCopyIndex: 1,
            fractionCompleted: 0.02,
            phase: .probing
        ))

        let capabilities: FFmpegCapabilities?
        switch mediaKind {
        case .video:
            capabilities = try await BinaryLocator.shared.resolveCapabilities()
        case .image:
            capabilities = try? await BinaryLocator.shared.resolveCapabilities()
        }

        let probe = try await MediaProber.probe(url: inputURL, capabilities: capabilities)
        let seed = baseSeed ?? UInt64.random(in: 1...UInt64.max)
        let recipes = try RecipeGenerator.generateRecipes(
            probe: probe,
            preset: preset,
            overrides: overrides,
            count: copies,
            baseSeed: seed,
            namingMode: namingMode
        )

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let concurrencyLimit = mediaKind == .video ? max(1, min(maxConcurrentVideoJobs, 4)) : 4
        let progressTracker = CopyProgressTracker(totalCopies: copies, onProgress: onProgress)

        var resultsByIndex: [Int: ProcessedCopyResult] = [:]

        try await withThrowingTaskGroup(of: ProcessedCopyResult.self) { group in
            var nextRecipeIndex = 0

            func enqueueNext() {
                guard nextRecipeIndex < recipes.count else { return }
                let recipe = recipes[nextRecipeIndex]
                nextRecipeIndex += 1
                group.addTask {
                    try Task.checkCancellation()
                    return try await Self.executeSingleCopy(
                        probe: probe,
                        recipe: recipe,
                        outputDirectory: outputDirectory,
                        capabilities: capabilities,
                        progressTracker: progressTracker
                    )
                }
            }

            for _ in 0..<min(concurrencyLimit, recipes.count) {
                enqueueNext()
            }

            while let result = try await group.next() {
                resultsByIndex[result.copyIndex] = result
                enqueueNext()
            }
        }

        let ordered = (1...copies).compactMap { resultsByIndex[$0] }
        onProgress?(ProcessingProgress(
            completedCopies: ordered.count,
            totalCopies: copies,
            activeCopyIndex: copies,
            fractionCompleted: 1.0,
            phase: .completed
        ))
        return (probe, ordered)
    }

    private static func executeSingleCopy(
        probe: MediaProbe,
        recipe: TransformRecipe,
        outputDirectory: URL,
        capabilities: FFmpegCapabilities?,
        progressTracker: CopyProgressTracker
    ) async throws -> ProcessedCopyResult {
        let startTime = Date()
        let copyIdx = recipe.copyIndex

        let outputURL: URL
        let mimeType: String

        switch probe.mediaKind {
        case .video:
            guard let caps = capabilities else {
                throw RefractError.ffmpegNotFound
            }
            let targetURL = uniqueAvailableURL(
                directory: outputDirectory,
                stem: recipe.outputFilenameStem,
                ext: "mp4"
            )
            try await VideoPipeline.process(
                probe: probe,
                recipe: recipe,
                outputURL: targetURL,
                capabilities: caps,
                onProgress: { frac in
                    progressTracker.update(copyIndex: copyIdx, fraction: frac * 0.88, phase: .processing)
                }
            )
            outputURL = targetURL
            mimeType = "video/mp4"

        case .image:
            progressTracker.update(copyIndex: copyIdx, fraction: 0.3, phase: .processing)
            let desc = try await ImagePipeline.process(
                probe: probe,
                recipe: recipe,
                outputDirectory: outputDirectory,
                capabilities: capabilities
            )
            outputURL = desc.url
            mimeType = desc.mimeType
            progressTracker.update(copyIndex: copyIdx, fraction: 0.85, phase: .processing)
        }

        try Task.checkCancellation()
        progressTracker.update(copyIndex: copyIdx, fraction: 0.90, phase: .verifying)

        let duration = Date().timeIntervalSince(startTime)
        let verification = try await UniqueVerifier.verify(
            originalProbe: probe,
            outputURL: outputURL,
            recipe: recipe,
            capabilities: capabilities,
            processingDurationSeconds: duration
        )

        let size = ((try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size]) as? NSNumber)?.int64Value ?? 0
        progressTracker.markCompleted(copyIndex: copyIdx)

        return ProcessedCopyResult(
            copyIndex: copyIdx,
            outputURL: outputURL,
            mimeType: mimeType,
            outputFileSizeBytes: size,
            recipe: recipe,
            verification: verification
        )
    }

    private static func uniqueAvailableURL(directory: URL, stem: String, ext: String) -> URL {
        let fm = FileManager.default
        let primary = directory.appendingPathComponent("\(stem).\(ext)")
        if !fm.fileExists(atPath: primary.path) {
            return primary
        }
        var attempt = 2
        while true {
            let candidate = directory.appendingPathComponent("\(stem)_\(attempt).\(ext)")
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            attempt += 1
        }
    }
}

private final class CopyProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let totalCopies: Int
    private var perCopyProgress: [Int: Double] = [:]
    private var completedCount: Int = 0
    private let onProgress: (@Sendable (ProcessingProgress) -> Void)?

    init(totalCopies: Int, onProgress: (@Sendable (ProcessingProgress) -> Void)?) {
        self.totalCopies = totalCopies
        self.onProgress = onProgress
    }

    func update(copyIndex: Int, fraction: Double, phase: ProcessingProgress.Phase) {
        lock.lock()
        perCopyProgress[copyIndex] = max(perCopyProgress[copyIndex] ?? 0, fraction)
        let sum = perCopyProgress.values.reduce(0, +)
        let overall = min(max(sum / Double(max(1, totalCopies)), 0.0), 0.99)
        let completed = completedCount
        lock.unlock()

        onProgress?(ProcessingProgress(
            completedCopies: completed,
            totalCopies: totalCopies,
            activeCopyIndex: copyIndex,
            fractionCompleted: overall,
            phase: phase
        ))
    }

    func markCompleted(copyIndex: Int) {
        lock.lock()
        perCopyProgress[copyIndex] = 1.0
        completedCount += 1
        let sum = perCopyProgress.values.reduce(0, +)
        let overall = min(max(sum / Double(max(1, totalCopies)), 0.0), 0.99)
        let completed = completedCount
        lock.unlock()

        onProgress?(ProcessingProgress(
            completedCopies: completed,
            totalCopies: totalCopies,
            activeCopyIndex: copyIndex,
            fractionCompleted: overall,
            phase: completed >= totalCopies ? .completed : .processing
        ))
    }
}
