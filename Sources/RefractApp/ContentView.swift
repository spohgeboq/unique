import SwiftUI
import UniformTypeIdentifiers
import RefractCore

public struct ContentView: View {
    @Bindable var state: AppState
    @State private var isDropTargeted = false

    public var body: some View {
        ZStack {
            LiquidGlassCanvas()

            VStack(spacing: 0) {
                if state.items.isEmpty {
                    emptyDropStage
                        .padding(.horizontal, 28)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                } else {
                    queueStage
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                }

                bottomFloatingDock
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
            }
        }
        .frame(minWidth: 840, minHeight: 560)
        .navigationTitle("Refract")
        .toolbar {
            // Centered native Apple segmented preset picker (renders automatically in macOS 26+ Liquid Glass!)
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Picker("", selection: Binding(
                        get: { state.selectedPreset },
                        set: { newPreset in
                            withAnimation(.spring(response: 0.24, dampingFraction: 1.0)) {
                                state.applyPreset(newPreset)
                            }
                        }
                    )) {
                        Text(state.l10n.presetSoft).tag(UniquifyPreset.soft)
                        Text(state.l10n.presetBalanced).tag(UniquifyPreset.balanced)
                        Text(state.l10n.presetStrong).tag(UniquifyPreset.strong)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 248)

                    if let customID = state.selectedCustomPresetID,
                       let custom = state.customPresets.first(where: { $0.id == customID }) {
                        Text(custom.name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    state.showBridgePopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(state.bridgeRunning ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text("Chrome")
                    }
                }
                .popover(isPresented: $state.showBridgePopover, arrowEdge: .bottom) {
                    BridgeStatusPopover(state: state)
                }

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 1.0)) {
                        state.showInspector.toggle()
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .help(state.l10n.inspectorTitle)

                Button {
                    state.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .help(state.l10n.settingsTitle)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
            return true
        }
        .inspector(isPresented: $state.showInspector) {
            FineTuningInspectorView(state: state)
                .inspectorColumnWidth(min: 270, ideal: 292, max: 330)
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

    // MARK: - Calm Native Apple Drop Zone

    private var emptyDropStage: some View {
        VStack {
            Spacer(minLength: 12)

            VStack(spacing: 18) {
                Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "photo.on.rectangle.angled")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                    .scaleEffect(isDropTargeted ? 1.06 : 1.0)
                    .animation(.spring(response: 0.24, dampingFraction: 1.0), value: isDropTargeted)

                VStack(spacing: 5) {
                    Text(state.l10n.dropTitle)
                        .font(.system(size: 19, weight: .semibold))
                        .tracking(-0.2)

                    Text(presetSubtitle(state.selectedPreset))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                Button(state.l10n.chooseFiles) {
                    state.pickFilesPanel()
                }
                .refractGlassButton()
                .controlSize(.large)

                Text("MP4 · MOV · HDR · MKV · JPG · PNG · HEIC · WEBP")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            .frame(maxWidth: 520)
            .padding(.vertical, 52)
            .padding(.horizontal, 36)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.primary.opacity(isDropTargeted ? 0.055 : 0.025))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.12),
                                style: StrokeStyle(lineWidth: isDropTargeted ? 1.5 : 1.0, dash: isDropTargeted ? [] : [5, 5])
                            )
                    )
            }
            .animation(.spring(response: 0.24, dampingFraction: 1.0), value: isDropTargeted)

            Spacer(minLength: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Media Queue Stage

    private var queueStage: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text("\(state.items.count) \(state.l10n.isRussian ? "в очереди" : "in queue")")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                Button {
                    state.pickFilesPanel()
                } label: {
                    Label(state.l10n.addMore, systemImage: "plus")
                }
                .refractGlassButton()
                .controlSize(.small)

                if state.items.contains(where: { $0.status == .completed }) {
                    Button(state.l10n.clearCompleted) {
                        withAnimation(.spring(response: 0.24, dampingFraction: 1.0)) {
                            state.clearCompleted()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if !state.isProcessing {
                    Button(state.l10n.clearAll) {
                        withAnimation(.spring(response: 0.24, dampingFraction: 1.0)) {
                            state.clearAll()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(state.items) { item in
                        queueItemRow(item)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func queueItemRow(_ item: MediaQueueItem) -> some View {
        HStack(spacing: 13) {
            // Thumbnail
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                if let thumb = item.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: item.mediaKind == .video ? "film" : "photo")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

            // File Details & Status (calm Apple typography, no rainbow pill confetti)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.url.lastPathComponent)
                        .font(.system(size: 13.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let probe = item.probe {
                        Text(mediaMetaSummary(probe))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if probe.isHDR {
                            Text("HDR → SDR")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                    }
                }

                switch item.status {
                case .ready:
                    Text(state.l10n.isRussian ? "Готов к обработке" : "Ready")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                case .processing:
                    HStack(spacing: 10) {
                        ProgressView(value: item.progress)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 240)
                        Text("\(Int((item.progress * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                case .completed:
                    if let first = item.results.first {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                            Text(completedSummary(item: item, first: first))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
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

            // Actions
            HStack(spacing: 6) {
                if item.status == .completed && !item.results.isEmpty {
                    Button(state.l10n.compareButton) {
                        state.comparingItemID = item.id
                    }
                    .refractGlassButton()
                    .controlSize(.small)

                    Button {
                        state.revealOutputsInFinder(for: item)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .refractGlassButton()
                    .controlSize(.small)
                    .help(state.l10n.showInFinder)
                }

                if item.status != .processing {
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 1.0)) {
                            state.removeItem(item.id)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .refractGlassCard(cornerRadius: 16)
    }

    // MARK: - Bottom Native Apple Action Bar

    private var bottomFloatingDock: some View {
        RefractGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                // Output folder picker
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
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .refractGlassPill(interactive: true)

                // Copies stepper (1...20)
                HStack(spacing: 6) {
                    Text(state.l10n.copiesLabel)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)

                    Button {
                        if state.copiesCount > 1 { state.copiesCount -= 1 }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.copiesCount <= 1 || state.isProcessing)

                    Menu {
                        ForEach([1, 2, 3, 5, 10, 15, 20], id: \.self) { n in
                            Button("\(n)") { state.copiesCount = n }
                        }
                    } label: {
                        Text("\(state.copiesCount)")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .frame(minWidth: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Button {
                        if state.copiesCount < RecipeGenerator.maxCopies { state.copiesCount += 1 }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.copiesCount >= RecipeGenerator.maxCopies || state.isProcessing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .refractGlassPill(interactive: true)

                Spacer()

                // Primary Apple System Blue Button (zero custom neon gradients)
                if state.isProcessing {
                    Button(state.l10n.stopButton) {
                        state.stopProcessing()
                    }
                    .refractProminentGlassButton()
                    .tint(.red)
                    .controlSize(.large)
                } else {
                    Button(primaryButtonTitle) {
                        state.startProcessing()
                    }
                    .refractProminentGlassButton()
                    .controlSize(.large)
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
            return "\(dims) · \(String(format: "%d:%02d", secs / 60, secs % 60))"
        }
        return "\(dims) · \(probe.url.pathExtension.uppercased())"
    }

    private func completedSummary(item: MediaQueueItem, first: ProcessedCopyResult) -> String {
        let ssim = String(format: "%.0f%%", first.verification.visualSimilaritySSIM * 100)
        let shift = String(format: "+%.0f%%", first.verification.perceptualShiftPercent)
        let copiesPart = item.results.count > 1 ? " · ×\(item.results.count)" : ""
        if state.l10n.isRussian {
            return "Новый хеш · сходство \(ssim) · сдвиг \(shift)\(copiesPart)"
        }
        return "New hash · \(ssim) match · \(shift) shift\(copiesPart)"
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
