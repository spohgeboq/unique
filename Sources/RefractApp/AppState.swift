import Foundation
import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import RefractCore
import RefractBridge

@MainActor
public struct MediaQueueItem: Identifiable {
    public let id: UUID
    public let url: URL
    public let mediaKind: MediaKind
    public var thumbnail: NSImage?
    public var probe: MediaProbe?
    public var status: ItemStatus = .ready
    public var progress: Double = 0
    public var phaseLabel: String = ""
    public var results: [ProcessedCopyResult] = []
    public var errorMessage: String?

    public enum ItemStatus: Equatable {
        case ready
        case processing
        case completed
        case failed
    }

    public init(id: UUID = UUID(), url: URL, mediaKind: MediaKind) {
        self.id = id
        self.url = url
        self.mediaKind = mediaKind
    }
}

@MainActor
@Observable
public final class AppState {
    // Queue & processing state
    public var items: [MediaQueueItem] = []
    public var selectedPreset: UniquifyPreset = .balanced {
        didSet { syncSharedBridgeConfig() }
    }
    public var selectedCustomPresetID: UUID? = nil
    public var copiesCount: Int = 1 {
        didSet {
            let clamped = min(max(copiesCount, 1), RecipeGenerator.maxCopies)
            if copiesCount != clamped {
                copiesCount = clamped
            }
        }
    }
    public var overrides: TransformOverrides = .default {
        didSet { syncSharedBridgeConfig() }
    }
    public var namingMode: OutputNamingMode = .indexed
    public var customOutputDirectory: URL? = nil
    public var isProcessing: Bool = false

    // UI Panels & Sheets
    public var showInspector: Bool = false
    public var showSettings: Bool = false
    public var showBridgePopover: Bool = false
    public var comparingItemID: UUID? = nil

    // Persisted preferences
    public var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Keys.language) }
    }
    public var maxConcurrentVideoJobs: Int {
        didSet {
            let clamped = min(max(maxConcurrentVideoJobs, 1), 4)
            if maxConcurrentVideoJobs != clamped { maxConcurrentVideoJobs = clamped }
            UserDefaults.standard.set(clamped, forKey: Keys.maxConcurrency)
            syncSharedBridgeConfig()
        }
    }
    public var backgroundHelperEnabled: Bool {
        didSet {
            UserDefaults.standard.set(backgroundHelperEnabled, forKey: Keys.backgroundHelper)
            let enabled = backgroundHelperEnabled
            Task {
                await self.applyBackgroundHelperPreference(enabled: enabled)
            }
        }
    }
    public var customFFmpegPath: String {
        didSet {
            UserDefaults.standard.set(customFFmpegPath, forKey: Keys.ffmpegPath)
            syncSharedBridgeConfig()
            let path = customFFmpegPath
            Task {
                await BinaryLocator.shared.setCustomFFmpegPath(path)
                await self.refreshCapabilities()
            }
        }
    }
    public var customPresets: [CustomPreset] = [] {
        didSet {
            saveCustomPresets()
            syncSharedBridgeConfig()
        }
    }

    // Capabilities & Chrome Bridge
    public var ffmpegCapabilities: FFmpegCapabilities? = nil
    public var bridgeRunning: Bool = false
    public var bridgeManagedByHelper: Bool = false
    public var bridgePort: UInt16 = BridgeServer.defaultPort
    public var bridgeToken: String = ""
    public var bridgeActivities: [BridgeActivitySummary] = []
    public var pendingPairingPrompt: PairingPrompt? = nil

    private let bridgeServer = BridgeServer()
    private var pairingContinuation: CheckedContinuation<Bool, Never>?
    private var processingTask: Task<Void, Never>?

    public var l10n: L10n { L10n(language: language) }

    public var comparingItem: MediaQueueItem? {
        guard let id = comparingItemID else { return nil }
        return items.first { $0.id == id }
    }

    private enum Keys {
        static let language = "dev.refract.language"
        static let maxConcurrency = "dev.refract.maxConcurrency"
        static let backgroundHelper = "dev.refract.backgroundHelper"
        static let ffmpegPath = "dev.refract.ffmpegPath"
        static let customPresets = "dev.refract.customPresets"
    }

    public init() {
        let savedLang = UserDefaults.standard.string(forKey: Keys.language) ?? AppLanguage.system.rawValue
        self.language = AppLanguage(rawValue: savedLang) ?? .system
        let savedConc = UserDefaults.standard.integer(forKey: Keys.maxConcurrency)
        self.maxConcurrentVideoJobs = savedConc > 0 ? min(max(savedConc, 1), 4) : 1
        if UserDefaults.standard.object(forKey: Keys.backgroundHelper) == nil {
            self.backgroundHelperEnabled = true
        } else {
            self.backgroundHelperEnabled = UserDefaults.standard.bool(forKey: Keys.backgroundHelper)
        }
        self.customFFmpegPath = UserDefaults.standard.string(forKey: Keys.ffmpegPath) ?? ""
        self.customPresets = Self.loadCustomPresets()
    }

    public func bootstrap() async {
        syncSharedBridgeConfig()
        if !customFFmpegPath.isEmpty {
            await BinaryLocator.shared.setCustomFFmpegPath(customFFmpegPath)
        }
        await refreshCapabilities()
        await startBridge()
    }

    public func refreshCapabilities() async {
        ffmpegCapabilities = try? await BinaryLocator.shared.resolveCapabilities()
    }

    public func syncSharedBridgeConfig() {
        let snapshot = BridgeConfigSnapshot(
            defaultPreset: selectedPreset,
            metadataMode: overrides.metadataMode,
            encoderPreference: overrides.encoderPreference,
            customPresets: customPresets
        )
        let persisted = PersistedBridgeConfig(
            snapshot: snapshot,
            customFFmpegPath: customFFmpegPath.isEmpty ? nil : customFFmpegPath,
            maxConcurrentVideoJobs: maxConcurrentVideoJobs
        )
        SharedBridgeStore.saveConfig(persisted)
    }

    public func refreshBridgeActivity() {
        if bridgeManagedByHelper {
            bridgeActivities = SharedBridgeStore.loadActivities()
        }
    }

    // MARK: - Chrome Local Bridge

    public func startBridge() async {
        bridgeToken = SharedBridgeStore.loadOrCreateToken()

        // Preferred mode: standalone LaunchAgent (`refract-helper`) so Chrome keeps working even after ⌘Q & reboot
        if backgroundHelperEnabled && LaunchAgentManager.helperExecutableURL() != nil {
            if let existing = await LaunchAgentManager.checkLiveHealth() {
                bridgeManagedByHelper = true
                bridgeRunning = true
                bridgePort = existing.port
                bridgeActivities = SharedBridgeStore.loadActivities()
                return
            }
            if await LaunchAgentManager.installAndStart(),
               let live = await LaunchAgentManager.checkLiveHealth() {
                bridgeManagedByHelper = true
                bridgeRunning = true
                bridgePort = live.port
                bridgeActivities = SharedBridgeStore.loadActivities()
                return
            }
        }

        // Fallback: in-process bridge (when background service is disabled or running via `swift run`)
        bridgeManagedByHelper = false
        await startInProcessBridge()
    }

    private func startInProcessBridge() async {
        await bridgeServer.setConfigProvider { [weak self] in
            guard let self else { return BridgeConfigSnapshot() }
            return await MainActor.run {
                BridgeConfigSnapshot(
                    defaultPreset: self.selectedPreset,
                    metadataMode: self.overrides.metadataMode,
                    encoderPreference: self.overrides.encoderPreference,
                    customPresets: self.customPresets
                )
            }
        }

        await bridgeServer.setPairingApprover { [weak self] prompt in
            guard let self else { return false }
            return await self.requestUserPairingApproval(prompt)
        }

        await bridgeServer.setActivityObserver { [weak self] summaries in
            SharedBridgeStore.saveActivities(summaries)
            Task { @MainActor [weak self] in
                self?.bridgeActivities = summaries
            }
        }

        do {
            let port = try await bridgeServer.start(preferredPort: BridgeServer.defaultPort)
            bridgePort = port
            bridgeRunning = true
            bridgeToken = await bridgeServer.currentToken()
        } catch {
            bridgeRunning = false
        }
    }

    private func applyBackgroundHelperPreference(enabled: Bool) async {
        if enabled {
            await bridgeServer.stop()
            if await LaunchAgentManager.installAndStart(),
               let live = await LaunchAgentManager.checkLiveHealth() {
                bridgeManagedByHelper = true
                bridgeRunning = true
                bridgePort = live.port
                bridgeActivities = SharedBridgeStore.loadActivities()
                return
            }
            bridgeManagedByHelper = false
            await startInProcessBridge()
        } else {
            await LaunchAgentManager.stopAndUninstall()
            bridgeManagedByHelper = false
            await startInProcessBridge()
        }
    }

    public func regenerateBridgeToken() async {
        bridgeToken = SharedBridgeStore.regenerateToken()
        if !bridgeManagedByHelper {
            _ = await bridgeServer.currentToken()
        }
    }

    private func requestUserPairingApproval(_ prompt: PairingPrompt) async -> Bool {
        // Bring Refract to the foreground so the user immediately sees the AirDrop-style pairing sheet
        NSApplication.shared.activate(ignoringOtherApps: true)
        return await withCheckedContinuation { continuation in
            self.pairingContinuation?.resume(returning: false)
            self.pairingContinuation = continuation
            self.pendingPairingPrompt = prompt
        }
    }

    public func resolvePairing(approved: Bool) {
        pendingPairingPrompt = nil
        pairingContinuation?.resume(returning: approved)
        pairingContinuation = nil
    }

    // MARK: - File Management

    public func addFiles(_ urls: [URL]) {
        for url in urls {
            guard let kind = MediaKind.detect(from: url) else { continue }
            if items.contains(where: { $0.url == url && $0.status != .failed }) { continue }
            let item = MediaQueueItem(url: url, mediaKind: kind)
            items.append(item)
            let itemID = item.id
            Task {
                await self.loadMetadataAndThumbnail(for: itemID, url: url, kind: kind)
            }
        }
    }

    public func pickFilesPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .video, .image, .jpeg, .png, .heic, .webP, .tiff]
        if panel.runModal() == .OK {
            addFiles(panel.urls)
        }
    }

    public func pickOutputDirectoryPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let folder = panel.url {
            customOutputDirectory = folder
        }
    }

    public func removeItem(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    public func clearCompleted() {
        items.removeAll { $0.status == .completed }
    }

    public func clearAll() {
        guard !isProcessing else { return }
        items.removeAll()
    }

    public func applyPreset(_ preset: UniquifyPreset) {
        selectedPreset = preset
        selectedCustomPresetID = nil
    }

    public func applyCustomPreset(_ preset: CustomPreset) {
        selectedPreset = preset.basePreset
        overrides = preset.overrides
        selectedCustomPresetID = preset.id
    }

    public func saveCurrentAsCustomPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = CustomPreset(name: trimmed, basePreset: selectedPreset, overrides: overrides)
        customPresets.append(preset)
        selectedCustomPresetID = preset.id
    }

    public func deleteCustomPreset(_ id: UUID) {
        customPresets.removeAll { $0.id == id }
        if selectedCustomPresetID == id {
            selectedCustomPresetID = nil
        }
    }

    public func resetOverrides() {
        overrides = .default
        selectedCustomPresetID = nil
    }

    // MARK: - Processing Orchestration

    public func startProcessing() {
        guard !isProcessing else { return }
        let pendingIDs = items
            .filter { $0.status == .ready || $0.status == .failed || $0.status == .completed }
            .map(\.id)
        guard !pendingIDs.isEmpty else { return }

        isProcessing = true
        let preset = selectedPreset
        let activeOverrides = overrides
        let copies = copiesCount
        let naming = namingMode
        let outDirOverride = customOutputDirectory
        let maxConc = maxConcurrentVideoJobs

        processingTask = Task { [weak self] in
            guard let self else { return }
            for itemID in pendingIDs {
                if Task.isCancelled { break }
                guard let idx = self.items.firstIndex(where: { $0.id == itemID }) else { continue }
                let inputURL = self.items[idx].url
                let targetDir = outDirOverride ?? inputURL
                    .deletingLastPathComponent()
                    .appendingPathComponent("Refract Output", isDirectory: true)

                self.items[idx].status = .processing
                self.items[idx].progress = 0.02
                self.items[idx].errorMessage = nil
                self.items[idx].results = []

                do {
                    let (probe, results) = try await RefractEngine.shared.processFile(
                        inputURL: inputURL,
                        outputDirectory: targetDir,
                        preset: preset,
                        overrides: activeOverrides,
                        copies: copies,
                        namingMode: naming,
                        maxConcurrentVideoJobs: maxConc,
                        onProgress: { [weak self] prog in
                            Task { @MainActor [weak self] in
                                guard let self, let i = self.items.firstIndex(where: { $0.id == itemID }) else { return }
                                self.items[i].progress = prog.fractionCompleted
                                self.items[i].phaseLabel = prog.phase.rawValue
                            }
                        }
                    )
                    if let i = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[i].probe = probe
                        self.items[i].results = results
                        self.items[i].progress = 1.0
                        self.items[i].status = .completed
                    }
                } catch is CancellationError {
                    if let i = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[i].status = .ready
                        self.items[i].progress = 0
                    }
                    break
                } catch {
                    if let i = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[i].status = .failed
                        self.items[i].errorMessage = error.localizedDescription
                    }
                }
            }
            self.isProcessing = false
            self.processingTask = nil
        }
    }

    public func stopProcessing() {
        processingTask?.cancel()
        processingTask = nil
        isProcessing = false
    }

    public func revealOutputsInFinder(for item: MediaQueueItem) {
        let urls = item.results.map(\.outputURL).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    // MARK: - Thumbnails & Probing

    private func loadMetadataAndThumbnail(for id: UUID, url: URL, kind: MediaKind) async {
        async let probeTask = try? MediaProber.probe(url: url, capabilities: ffmpegCapabilities)
        async let thumbTask = Self.generateThumbnailCG(url: url, kind: kind)

        let probe = await probeTask
        let thumbCG = await thumbTask
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items[idx].probe = probe
            if let cg = thumbCG {
                items[idx].thumbnail = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }

    private nonisolated static func generateThumbnailCG(url: URL, kind: MediaKind) async -> CGImage? {
        switch kind {
        case .image:
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 220
            ]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        case .video:
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 240)
            let time = CMTime(seconds: 0.4, preferredTimescale: 600)
            if let cg = try? await gen.image(at: time).image {
                return cg
            }
            if let cg = try? await gen.image(at: .zero).image {
                return cg
            }
            return nil
        }
    }

    // MARK: - Persistence Helpers

    private func saveCustomPresets() {
        if let data = try? JSONEncoder().encode(customPresets) {
            UserDefaults.standard.set(data, forKey: Keys.customPresets)
        }
    }

    private static func loadCustomPresets() -> [CustomPreset] {
        guard let data = UserDefaults.standard.data(forKey: Keys.customPresets),
              let decoded = try? JSONDecoder().decode([CustomPreset].self, from: data) else {
            return []
        }
        return decoded
    }
}
