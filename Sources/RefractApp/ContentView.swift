import SwiftUI
import UniformTypeIdentifiers
import RefractCore

public struct ContentView: View {
    @Bindable var state: AppState
    @State private var isDropTargeted = false
    @Namespace private var presetNamespace

    public var body: some View {
        ZStack {
            LiquidGlassCanvas()

            VStack(spacing: 0) {
                topLiquidGlassBar
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 12)

                if state.items.isEmpty {
                    emptyDropStage
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                } else {
                    queueStage
                        .padding(.horizontal, 20)
                }

                bottomFloatingDock
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 18)
            }
        }
        .frame(minWidth: 880, minHeight: 600)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
            return true
        }
        .inspector(isPresented: $state.showInspector) {
            FineTuningInspectorView(state: state)
                .inspectorColumnWidth(min: 270, ideal: 295, max: 340)
        }
        .sheet(isPresented: $state.showSettings) {
            SettingsSheetView(state: state)
        }
        .sheet(item: $state.pendingPairingPrompt) { prompt in
            PairingApprovalSheet(state: state, prompt: prompt)
        }
        .sheet(isPresented: Binding(
            get: { state.comparingItemID != nil },
            set: { if !$0 { state.comparingItemID = nil } }
        )) {
            if let item = state.comparingItem {
                CompareSheetView(state: state, item: item)
            }
        }
    }

    // MARK: - Top Floating Liquid Glass Bar

    private var topLiquidGlassBar: some View {
        RefractGlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                // Brand Mark (left, clears traffic lights nicely under hiddenTitleBar)
                HStack(spacing: 9) {
                    RefractBrandMark(size: 24)
                    Text("Refract")
                        .font(.system(size: 15, weight: .semibold, design: .default))
                        .tracking(-0.2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .refractGlassPill(interactive: false)
                .padding(.leading, 62)

                Spacer()

                // Segmented Liquid Glass Preset Control
                HStack(spacing: 4) {
                    ForEach(UniquifyPreset.allCases) { preset in
                        let isSelected = state.selectedPreset == preset && state.selectedCustomPresetID == nil
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                state.applyPreset(preset)
                            }
                        } label: {
                            Text(presetTitle(preset))
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background {
                                    if isSelected {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.11))
                                            .matchedGeometryEffect(id: "presetSelection", in: presetNamespace)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }

                    if let customID = state.selectedCustomPresetID,
                       let custom = state.customPresets.first(where: { $0.id == customID }) {
                        Text(custom.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.accentColor, in: Capsule())
                            .padding(.trailing, 2)
                    }
                }
                .padding(4)
                .refractGlassPill(interactive: true)

                Spacer()

                // Right Utility Glass Pills
                HStack(spacing: 8) {
                    Button {
                        state.showBridgePopover.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(state.bridgeRunning ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                                .shadow(color: (state.bridgeRunning ? Color.green : Color.orange).opacity(0.65), radius: 3)
                            Text("Chrome")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(TactileGlassPillButtonStyle())
                    .popover(isPresented: $state.showBridgePopover, arrowEdge: .bottom) {
                        BridgeStatusPopover(state: state)
                    }

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                            state.showInspector.toggle()
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(state.showInspector ? Color.accentColor : .primary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(TactileGlassPillButtonStyle(prominent: state.showInspector, tint: .accentColor))
                    .help(state.l10n.inspectorTitle)

                    Button {
                        state.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(TactileGlassPillButtonStyle())
                    .help(state.l10n.settingsTitle)
                }
            }
        }
    }

    // MARK: - Empty Drop Stage

    private var emptyDropStage: some View {
        VStack {
            Spacer(minLength: 8)

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(isDropTargeted ? 0.22 : 0.10))
                        .frame(width: 96, height: 96)
                        .blur(radius: 16)

                    RefractBrandMark(size: 62)
                        .scaleEffect(isDropTargeted ? 1.08 : 1.0)
                        .animation(.spring(response: 0.32, dampingFraction: 0.7), value: isDropTargeted)
                }

                VStack(spacing: 7) {
                    Text(state.l10n.dropTitle)
                        .font(.system(size: 23, weight: .semibold, design: .default))
                        .tracking(-0.3)

                    Text(state.l10n.dropSubtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)

                    Text(presetSubtitle(state.selectedPreset))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }

                Button {
                    state.pickFilesPanel()
                } label: {
                    Label(state.l10n.chooseFiles, systemImage: "plus")
                        .font(.system(size: 13.5, weight: .medium))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                }
                .buttonStyle(TactileGlassPillButtonStyle())

                HStack(spacing: 8) {
                    ForEach(["MP4", "MOV", "HDR", "MKV", "JPG", "PNG", "HEIC", "WEBP"], id: \.self) { fmt in
                        Text(fmt)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.055), in: Capsule())
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: 560)
            .padding(.vertical, 48)
            .padding(.horizontal, 36)
            .refractGlassCard(
                cornerRadius: 30,
                tint: isDropTargeted ? .accentColor : nil,
                interactive: false
            )
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.08),
                        style: StrokeStyle(lineWidth: isDropTargeted ? 1.8 : 1.0, dash: isDropTargeted ? [] : [6, 6])
                    )
                    .padding(10)
            )
            .scaleEffect(isDropTargeted ? 1.012 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isDropTargeted)

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Media Queue Stage

    private var queueStage: some View {
        VStack(spacing: 10) {
            HStack {
                Text("\(state.items.count) \(state.l10n.isRussian ? "в очереди" : "in queue")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                Button {
                    state.pickFilesPanel()
                } label: {
                    Label(state.l10n.addMore, systemImage: "plus")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                }
                .buttonStyle(TactileGlassPillButtonStyle())

                if state.items.contains(where: { $0.status == .completed }) {
                    Button(state.l10n.clearCompleted) {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                            state.clearCompleted()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                }

                if !state.isProcessing {
                    Button(state.l10n.clearAll) {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                            state.clearAll()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 6)

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(state.items) { item in
                        queueItemCard(item)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func queueItemCard(_ item: MediaQueueItem) -> some View {
        HStack(spacing: 14) {
            // Thumbnail
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                if let thumb = item.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: item.mediaKind == .video ? "film" : "photo")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7)
            )

            // File Details & Status
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.url.lastPathComponent)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let probe = item.probe {
                        if probe.isHDR {
                            tinyBadge("HDR→SDR", color: .orange)
                        }
                        Text(mediaMetaSummary(probe))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                switch item.status {
                case .ready:
                    Text(state.l10n.isRussian ? "Готов к обработке" : "Ready to refract")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                case .processing:
                    HStack(spacing: 10) {
                        ProgressView(value: item.progress)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 260)
                        Text("\(Int((item.progress * 100).rounded()))%")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                case .completed:
                    if let first = item.results.first {
                        HStack(spacing: 7) {
                            tinyBadge("SHA-256 ✓", color: .green)
                            tinyBadge(
                                String(format: "SSIM %.0f%%", first.verification.visualSimilaritySSIM * 100),
                                color: .blue
                            )
                            tinyBadge(
                                String(format: "pHash +%.0f%%", first.verification.perceptualShiftPercent),
                                color: first.verification.lowShiftWarning ? .orange : .purple
                            )
                            if item.results.count > 1 {
                                tinyBadge("×\(item.results.count)", color: .teal)
                            }
                        }
                    }

                case .failed:
                    Text(item.errorMessage ?? "Error")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // Trailing Actions
            HStack(spacing: 8) {
                if item.status == .completed && !item.results.isEmpty {
                    Button {
                        state.comparingItemID = item.id
                    } label: {
                        Label(state.l10n.compareButton, systemImage: "rectangle.split.2x1")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(TactileGlassPillButtonStyle())

                    Button {
                        state.revealOutputsInFinder(for: item)
                    } label: {
                        Image(systemName: "folder")
                            .font(.caption.weight(.medium))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(TactileGlassPillButtonStyle())
                    .help(state.l10n.showInFinder)
                }

                if item.status != .processing {
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            state.removeItem(item.id)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .refractGlassCard(cornerRadius: 18)
    }

    // MARK: - Bottom Floating Liquid Glass Action Dock

    private var bottomFloatingDock: some View {
        RefractGlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                // Output folder menu
                Menu {
                    Button(state.l10n.chooseOutputFolder) {
                        state.pickOutputDirectoryPanel()
                    }
                    if state.customOutputDirectory != nil {
                        Button(state.l10n.resetOutputFolder) {
                            state.customOutputDirectory = nil
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(state.customOutputDirectory?.lastPathComponent ?? state.l10n.outputSameFolder)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .refractGlassPill(interactive: true)

                // Copies stepper pill (1...20)
                HStack(spacing: 8) {
                    Text(state.l10n.copiesLabel)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    Button {
                        if state.copiesCount > 1 { state.copiesCount -= 1 }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.copiesCount <= 1 || state.isProcessing)

                    Menu {
                        ForEach([1, 2, 3, 5, 10, 15, 20], id: \.self) { n in
                            Button("\(n)") { state.copiesCount = n }
                        }
                    } label: {
                        Text("\(state.copiesCount)")
                            .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                            .frame(minWidth: 24)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Button {
                        if state.copiesCount < RecipeGenerator.maxCopies { state.copiesCount += 1 }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.copiesCount >= RecipeGenerator.maxCopies || state.isProcessing)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .refractGlassPill(interactive: true)

                Spacer()

                // Primary CTA Button
                if state.isProcessing {
                    Button {
                        state.stopProcessing()
                    } label: {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(state.l10n.stopButton)
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(TactileGlassPillButtonStyle(prominent: true, tint: .red))
                } else {
                    Button {
                        state.startProcessing()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 13, weight: .semibold))
                            Text(primaryButtonTitle)
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(state.items.isEmpty ? Color.secondary : Color.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(
                                    state.items.isEmpty
                                        ? AnyShapeStyle(Color.primary.opacity(0.07))
                                        : AnyShapeStyle(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 0.14, green: 0.52, blue: 1.0),
                                                    Color(red: 0.28, green: 0.42, blue: 0.98)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                )
                        )
                    }
                    .buttonStyle(TactileGlassPillButtonStyle(prominent: !state.items.isEmpty, tint: .blue))
                    .disabled(state.items.isEmpty)
                }
            }
        }
    }

    // MARK: - Helpers

    private var primaryButtonTitle: String {
        let totalOutputs = state.items.count * state.copiesCount
        if totalOutputs > 1 {
            return "\(state.l10n.startButton) (\(totalOutputs))"
        }
        return state.l10n.startButton
    }

    private func presetTitle(_ preset: UniquifyPreset) -> String {
        switch preset {
        case .soft: return state.l10n.presetSoft
        case .balanced: return state.l10n.presetBalanced
        case .strong: return state.l10n.presetStrong
        }
    }

    private func presetSubtitle(_ preset: UniquifyPreset) -> String {
        switch preset {
        case .soft: return state.l10n.presetSoftDesc
        case .balanced: return state.l10n.presetBalancedDesc
        case .strong: return state.l10n.presetStrongDesc
        }
    }

    private func mediaMetaSummary(_ probe: MediaProbe) -> String {
        let dims = "\(probe.displayWidth)×\(probe.displayHeight)"
        if probe.mediaKind == .video {
            let secs = Int(probe.durationSeconds.rounded())
            let dur = String(format: "%d:%02d", secs / 60, secs % 60)
            return "\(dims) · \(dur)"
        }
        return "\(dims) · \(probe.url.pathExtension.uppercased())"
    }

    private func tinyBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.13), in: Capsule())
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let direct = item as? URL {
                        url = direct
                    } else {
                        url = nil
                    }
                    if let url {
                        Task { @MainActor in
                            state.addFiles([url])
                        }
                    }
                }
            }
        }
    }
}
