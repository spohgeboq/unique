import SwiftUI
import RefractCore

public struct FineTuningInspectorView: View {
    @Bindable var state: AppState
    @State private var newPresetName: String = ""

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(state.l10n.inspectorTitle)
                        .font(.headline)
                    Spacer()
                    Button(state.l10n.resetDefaults) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            state.resetOverrides()
                        }
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }

                // Intensity Slider
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(state.l10n.intensity)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(Int((state.overrides.intensityScale * 100).rounded()))%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.overrides.intensityScale, in: 0.5...1.5, step: 0.05)
                }
                .padding(14)
                .refractGlassCard(cornerRadius: 16)

                // Individual Transform Toggles
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.l10n.transformsSection)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    toggleRow(state.l10n.toggleCrop, icon: "crop", isOn: $state.overrides.enableCrop)
                    toggleRow(state.l10n.toggleRotation, icon: "rotate.right", isOn: $state.overrides.enableRotation)
                    toggleRow(state.l10n.toggleColor, icon: "paintpalette", isOn: $state.overrides.enableColor)
                    toggleRow(state.l10n.toggleGrain, icon: "camera.filters", isOn: $state.overrides.enableGrain)
                    toggleRow(state.l10n.toggleSpeed, icon: "gauge.with.dots.needle.67percent", isOn: $state.overrides.enableSpeed)
                    toggleRow(state.l10n.toggleTrim, icon: "scissors", isOn: $state.overrides.enableTrim)
                    toggleRow(state.l10n.toggleAudio, icon: "waveform", isOn: $state.overrides.enableAudio)

                    Divider().opacity(0.3)

                    VStack(alignment: .leading, spacing: 4) {
                        toggleRow(state.l10n.toggleFlip, icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", isOn: $state.overrides.flipHorizontal)
                        Text(state.l10n.flipWarning)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .refractGlassCard(cornerRadius: 16)

                // Container & Export
                VStack(alignment: .leading, spacing: 12) {
                    Text(state.l10n.containerSection)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.l10n.metadataLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $state.overrides.metadataMode) {
                            Text(state.l10n.metadataClean).tag(MetadataMode.clean)
                            Text(state.l10n.metadataIPhone).tag(MetadataMode.iphoneDevice)
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.l10n.namingLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $state.namingMode) {
                            Text(state.l10n.namingIndexed).tag(OutputNamingMode.indexed)
                            Text(state.l10n.namingCamera).tag(OutputNamingMode.cameraStyle)
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.l10n.encoderLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $state.overrides.encoderPreference) {
                            Text(state.l10n.encoderAuto).tag(EncoderPreference.auto)
                            Text(state.l10n.encoderSoftware).tag(EncoderPreference.software)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .padding(14)
                .refractGlassCard(cornerRadius: 16)

                // Saved Custom Presets (synced with Chrome Extension)
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.l10n.customPresetsSection)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        TextField(state.l10n.savePresetPlaceholder, text: $newPresetName)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button(state.l10n.savePresetButton) {
                            state.saveCurrentAsCustomPreset(name: newPresetName)
                            newPresetName = ""
                        }
                        .disabled(newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
                        .refractGlassButton()
                        .controlSize(.small)
                    }

                    if !state.customPresets.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(state.customPresets) { preset in
                                HStack {
                                    Button {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                            state.applyCustomPreset(preset)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: state.selectedCustomPresetID == preset.id ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(state.selectedCustomPresetID == preset.id ? Color.accentColor : Color.secondary)
                                                .font(.caption)
                                            Text(preset.name)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button {
                                        state.deleteCustomPreset(preset.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(state.selectedCustomPresetID == preset.id ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
                                )
                            }
                        }
                    }
                }
                .padding(14)
                .refractGlassCard(cornerRadius: 16)
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
    }

    private func toggleRow(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
    }
}
