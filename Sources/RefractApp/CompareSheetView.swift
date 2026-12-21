import SwiftUI
import AppKit
import AVFoundation
import AVKit
import RefractCore

public struct CompareSheetView: View {
    @Bindable var state: AppState
    let item: MediaQueueItem
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCopyIndex: Int = 0
    @State private var splitPosition: CGFloat = 0.5
    @State private var showOriginalVideo: Bool = false
    @State private var showTechnicalDetails: Bool = false

    @State private var originalPlayer: AVPlayer?
    @State private var refractedPlayer: AVPlayer?
    @State private var isPlaying: Bool = false
    @State private var isMuted: Bool = true

    private var activeResult: ProcessedCopyResult? {
        guard !item.results.isEmpty else { return nil }
        let safeIdx = min(max(selectedCopyIndex, 0), item.results.count - 1)
        return item.results[safeIdx]
    }

    public var body: some View {
        ZStack {
            LiquidGlassCanvas()

            VStack(spacing: 16) {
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
                                        setupPlayersIfNeeded()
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
                            imageSplitCompare(originalURL: item.url, refractedURL: res.outputURL)
                        } else {
                            videoCompareStage(originalURL: item.url, refractedURL: res.outputURL)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .refractGlassCard(cornerRadius: 22)

                    // Verification Metrics Strip
                    verificationStrip(res)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 820, minHeight: 620)
        .onAppear {
            setupPlayersIfNeeded()
        }
        .onDisappear {
            originalPlayer?.pause()
            refractedPlayer?.pause()
        }
    }

    // MARK: - Image Split-Curtain Comparison

    @ViewBuilder
    private func imageSplitCompare(originalURL: URL, refractedURL: URL) -> some View {
        let origNS = NSImage(contentsOf: originalURL)
        let outNS = NSImage(contentsOf: refractedURL)

        GeometryReader { geo in
            ZStack {
                if let outNS {
                    Image(nsImage: outNS)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                if let origNS {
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

                // Divider line & glass drag handle
                let xPos = geo.size.width * splitPosition
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 1.5, height: geo.size.height)
                    .shadow(color: .black.opacity(0.35), radius: 4)
                    .position(x: xPos, y: geo.size.height / 2)

                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Image(systemName: "arrow.left.and.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                    )
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1))
                    .frame(width: 34, height: 34)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                    .position(x: xPos, y: geo.size.height / 2)

                // Labels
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

    // MARK: - Synchronized Dual Video Compare

    @ViewBuilder
    private func videoCompareStage(originalURL: URL, refractedURL: URL) -> some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 2) {
                    ZStack(alignment: .topLeading) {
                        if let p = originalPlayer {
                            VideoPlayer(player: p)
                                .disabled(true)
                        }
                        Text(state.l10n.originalLabel)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .refractGlassPill(interactive: false)
                            .padding(12)
                    }

                    ZStack(alignment: .topTrailing) {
                        if let p = refractedPlayer {
                            VideoPlayer(player: p)
                                .disabled(true)
                        }
                        Text(state.l10n.refractedLabel)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .refractGlassPill(interactive: false)
                            .padding(12)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Unified Playback Transport Bar
            HStack(spacing: 14) {
                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.callout)
                        .frame(width: 28, height: 28)
                }
                .refractGlassButton()

                Button {
                    restartBoth()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.caption)
                        .frame(width: 28, height: 28)
                }
                .refractGlassButton()

                Button {
                    isMuted.toggle()
                    originalPlayer?.isMuted = true
                    refractedPlayer?.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption)
                        .frame(width: 28, height: 28)
                }
                .refractGlassButton()

                Spacer()

                Text("Synced Side-by-Side")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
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

    private func setupPlayersIfNeeded() {
        guard item.mediaKind == .video, let res = activeResult else { return }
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
