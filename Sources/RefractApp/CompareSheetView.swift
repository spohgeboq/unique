import SwiftUI
import AppKit
import AVFoundation
import RefractCore

/// Pure CoreAnimation AVPlayerLayer wrapper — avoids macOS 27 beta `_AVKit_SwiftUI` ABI crash,
/// renders edge-to-edge with hardware Metal compositing and zero redundant chrome.
private final class PlayerContainerNSView: NSView {
    let playerLayer = AVPlayerLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspect
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

private struct NativeVideoSurface: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> PlayerContainerNSView {
        let view = PlayerContainerNSView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ nsView: PlayerContainerNSView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
    }
}

public struct CompareSheetView: View {
    @Bindable var state: AppState
    let item: MediaQueueItem
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCopyIndex: Int = 0
    @State private var splitPosition: CGFloat = 0.5
    @State private var showTechnicalDetails: Bool = false

    @State private var originalPlayer: AVPlayer?
    @State private var refractedPlayer: AVPlayer?
    @State private var isPlaying: Bool = false
    @State private var isMuted: Bool = true
    @State private var origPreviewImage: NSImage?
    @State private var outPreviewImage: NSImage?

    private var activeResult: ProcessedCopyResult? {
        guard !item.results.isEmpty else { return nil }
        let safeIdx = min(max(selectedCopyIndex, 0), item.results.count - 1)
        return item.results[safeIdx]
    }

    public var body: some View {
        ZStack {
            LiquidGlassCanvas()

            VStack(spacing: 14) {
                // Header
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.url.lastPathComponent)
                            .font(.headline)
                            .lineLimit(1)
                        if let res = activeResult {
                            Text(res.outputURL.lastPathComponent)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if item.results.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(item.results.enumerated()), id: \.offset) { idx, _ in
                                    Button {
                                        selectedCopyIndex = idx
                                        loadPreviewAssets()
                                    } label: {
                                        Text("\(state.l10n.copyLabel) \(idx + 1)")
                                            .font(.caption.weight(.medium).monospacedDigit())
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(selectedCopyIndex == idx ? .white : .primary)
                                    .background(
                                        Capsule().fill(selectedCopyIndex == idx ? Color.accentColor : Color.primary.opacity(0.08))
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: 320)
                    }

                    if let res = activeResult {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([res.outputURL])
                        } label: {
                            Label(state.l10n.showInFinder, systemImage: "folder")
                                .font(.caption.weight(.medium))
                        }
                        .refractGlassButton()
                    }

                    Button(state.l10n.done) { dismiss() }
                        .refractProminentGlassButton()
                }

                // Visual Preview Stage
                if let res = activeResult {
                    Group {
                        if item.mediaKind == .image {
                            imageSplitCompare()
                        } else {
                            videoCompareStage()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .refractGlassCard(cornerRadius: 18)

                    verificationStrip(res)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 820, minHeight: 620)
        .onAppear {
            loadPreviewAssets()
        }
        .onDisappear {
            originalPlayer?.pause()
            refractedPlayer?.pause()
            originalPlayer = nil
            refractedPlayer = nil
        }
    }

    // MARK: - Image Split-Curtain Comparison

    @ViewBuilder
    private func imageSplitCompare() -> some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.06)

                if let outNS = outPreviewImage {
                    Image(nsImage: outNS)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                if let origNS = origPreviewImage {
                    Image(nsImage: origNS)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle()
                                    .frame(width: max(0, geo.size.width * splitPosition))
                                Spacer(minLength: 0)
                            }
                        )
                }

                let xPos = geo.size.width * splitPosition
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 1.5, height: geo.size.height)
                    .shadow(color: .black.opacity(0.3), radius: 3)
                    .position(x: xPos, y: geo.size.height / 2)

                Circle()
                    .fill(.regularMaterial)
                    .overlay(
                        Image(systemName: "arrow.left.and.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    )
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 1))
                    .frame(width: 32, height: 32)
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                    .position(x: xPos, y: geo.size.height / 2)

                VStack {
                    HStack {
                        Text(state.l10n.originalLabel)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .refractGlassPill(interactive: false)
                        Spacer()
                        Text(state.l10n.refractedLabel)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .refractGlassPill(interactive: false)
                    }
                    .padding(14)
                    Spacer()
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        splitPosition = min(max(value.location.x / max(1, geo.size.width), 0.04), 0.96)
                    }
            )
        }
    }

    // MARK: - Synchronized Dual Video Compare (Pure AVPlayerLayer)

    @ViewBuilder
    private func videoCompareStage() -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ZStack(alignment: .topLeading) {
                    Color.black
                    NativeVideoSurface(player: originalPlayer)
                    Text(state.l10n.originalLabel)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .refractGlassPill(interactive: false)
                        .padding(12)
                }

                ZStack(alignment: .topTrailing) {
                    Color.black
                    NativeVideoSurface(player: refractedPlayer)
                    Text(state.l10n.refractedLabel)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .refractGlassPill(interactive: false)
                        .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 12) {
                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.callout)
                        .frame(width: 28, height: 26)
                }
                .refractGlassButton()

                Button {
                    restartBoth()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.caption)
                        .frame(width: 28, height: 26)
                }
                .refractGlassButton()

                Button {
                    isMuted.toggle()
                    originalPlayer?.isMuted = true
                    refractedPlayer?.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption)
                        .frame(width: 28, height: 26)
                }
                .refractGlassButton()

                Spacer()

                Text(state.l10n.isRussian ? "Синхронный просмотр" : "Synced Side-by-Side")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial)
        }
    }

    // MARK: - Verification Metrics Strip

    private func verificationStrip(_ res: ProcessedCopyResult) -> some View {
        let v = res.verification
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                metricTile(
                    icon: "checkmark.shield",
                    tint: .primary,
                    label: state.l10n.metricSHA,
                    value: v.isBinaryUnique ? state.l10n.metricSHANew : "Same"
                )
                metricTile(
                    icon: "tag.slash",
                    tint: .primary,
                    label: state.l10n.metricMetadata,
                    value: res.recipe.metadataMode == .iphoneDevice ? state.l10n.metricMetaIPhone : state.l10n.metricMetaClean
                )
                metricTile(
                    icon: "eye",
                    tint: .primary,
                    label: state.l10n.metricVisual,
                    value: String(format: "%.1f%%", v.visualSimilaritySSIM * 100.0)
                )
                metricTile(
                    icon: "waveform.path.ecg",
                    tint: v.lowShiftWarning ? .orange : .primary,
                    label: state.l10n.metricShift,
                    value: String(format: "+%.1f%%", v.perceptualShiftPercent)
                )
            }

            if v.lowShiftWarning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(state.l10n.lowShiftTip)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .refractGlassCard(cornerRadius: 12, tint: .orange)
            }

            DisclosureGroup(isExpanded: $showTechnicalDetails) {
                VStack(alignment: .leading, spacing: 6) {
                    detailLine("Original SHA-256", v.originalSHA256)
                    detailLine("Refract SHA-256", v.outputSHA256)
                    detailLine("Recipe Seed", "\(res.recipe.seed)")
                    detailLine(
                        "Transforms",
                        String(
                            format: "Crop %.1f%% · Rot %.2f° · Speed %.3fx · Grain %d · Pitch %.3fx",
                            (res.recipe.cropLeftFraction + res.recipe.cropRightFraction) * 100,
                            res.recipe.rotationDegrees,
                            res.recipe.speedFactor,
                            res.recipe.grainStrength,
                            res.recipe.audioPitchFactor
                        )
                    )
                }
                .padding(.top, 6)
            } label: {
                Text("SHA-256 & Recipe Telemetry")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .refractGlassCard(cornerRadius: 14)
        }
    }

    private func metricTile(icon: String, tint: Color, label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint == .primary ? Color.secondary : tint)
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.06), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .refractGlassCard(cornerRadius: 14)
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.caption2.monospaced())
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func loadPreviewAssets() {
        guard let res = activeResult else { return }
        if item.mediaKind == .image {
            origPreviewImage = NSImage(contentsOf: item.url)
            outPreviewImage = NSImage(contentsOf: res.outputURL)
        } else {
            originalPlayer?.pause()
            refractedPlayer?.pause()

            let orig = AVPlayer(url: item.url)
            orig.isMuted = true
            let out = AVPlayer(url: res.outputURL)
            out.isMuted = isMuted

            originalPlayer = orig
            refractedPlayer = out
            isPlaying = false
        }
    }

    private func togglePlayback() {
        if isPlaying {
            originalPlayer?.pause()
            refractedPlayer?.pause()
            isPlaying = false
        } else {
            originalPlayer?.play()
            refractedPlayer?.play()
            isPlaying = true
        }
    }

    private func restartBoth() {
        originalPlayer?.seek(to: .zero)
        refractedPlayer?.seek(to: .zero)
        originalPlayer?.play()
        refractedPlayer?.play()
        isPlaying = true
    }
}
