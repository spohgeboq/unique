import SwiftUI
import AppKit
import RefractCore
import RefractBridge

/// AirDrop-inspired Liquid Glass pairing approval sheet triggered when Chrome requests access.
public struct PairingApprovalSheet: View {
    @Bindable var state: AppState
    let prompt: PairingPrompt

    public var body: some View {
        ZStack {
            LiquidGlassCanvas()

            VStack(spacing: 20) {
                HStack(spacing: 14) {
                    RefractBrandMark(size: 40)
                    Image(systemName: "link")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                            .frame(width: 40, height: 40)
                        Image(systemName: "globe")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(.primary)
                    }
                }
                .padding(.top, 8)

                VStack(spacing: 6) {
                    Text(state.l10n.pairingTitle)
                        .font(.title3.weight(.semibold))
                    Text(prompt.extensionName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text(state.l10n.pairingBody)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)

                Text(prompt.extensionId)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .refractGlassPill(interactive: false)

                HStack(spacing: 12) {
                    Button {
                        state.resolvePairing(approved: false)
                    } label: {
                        Text(state.l10n.deny)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .refractGlassButton()

                    Button {
                        state.resolvePairing(approved: true)
                    } label: {
                        Text(state.l10n.allow)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .refractProminentGlassButton()
                }
            }
            .padding(26)
        }
        .frame(width: 410)
    }
}

/// Compact Liquid Glass popover opened from the Chrome Bridge status pill in the top bar.
public struct BridgeStatusPopover: View {
    @Bindable var state: AppState
    @State private var copiedToken = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Circle()
                    .fill(state.bridgeRunning ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(state.bridgeRunning ? state.l10n.bridgeOnline : state.l10n.bridgeOffline)
                    .font(.headline)
                Spacer()
                if state.bridgeRunning {
                    Text(state.bridgeManagedByHelper ? "\(state.l10n.backgroundBadge) · :\(state.bridgePort)" : "127.0.0.1:\(state.bridgePort)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(state.bridgeToken, forType: .string)
                    copiedToken = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedToken = false
                    }
                } label: {
                    Label(
                        copiedToken ? state.l10n.copied : state.l10n.copyToken,
                        systemImage: copiedToken ? "checkmark" : "key.fill"
                    )
                    .font(.caption.weight(.medium))
                }
                .refractGlassButton()

                Button {
                    Task { await state.regenerateBridgeToken() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                }
                .refractGlassButton()
                .help("Rotate pairing token")
            }

            Divider().opacity(0.4)

            Text(state.l10n.recentChromeJobs)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if state.bridgeActivities.isEmpty {
                Text(state.l10n.noChromeJobs)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(state.bridgeActivities.prefix(5)) { act in
                        HStack(spacing: 8) {
                            Image(systemName: act.status == .completed ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                                .foregroundStyle(act.status == .completed ? .green : .blue)
                                .font(.caption)
                            Text(act.filename)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if act.status == .processing || act.status == .uploading {
                                Text("\(Int((act.progress * 100).rounded()))%")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(act.status.rawValue)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            state.refreshBridgeActivity()
        }
    }
}

/// Clean Apple Settings sheet
public struct SettingsSheetView: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var copiedBrew = false

    public var body: some View {
        ZStack {
            LiquidGlassCanvas()

            VStack(spacing: 18) {
                HStack {
                    Text(state.l10n.settingsTitle)
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Button(state.l10n.done) { dismiss() }
                        .refractProminentGlassButton()
                }

                VStack(spacing: 14) {
                    // Language
                    HStack {
                        Text(state.l10n.languageLabel)
                            .font(.callout)
                        Spacer()
                        Picker("", selection: $state.language) {
                            Text("Auto").tag(AppLanguage.system)
                            Text("Русский").tag(AppLanguage.ru)
                            Text("English").tag(AppLanguage.en)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }

                    Divider().opacity(0.3)

                    // Concurrency
                    HStack {
                        Text(state.l10n.concurrencyLabel)
                            .font(.callout)
                        Spacer()
                        Stepper(value: $state.maxConcurrentVideoJobs, in: 1...4) {
                            Text("\(state.maxConcurrentVideoJobs)")
                                .font(.callout.monospacedDigit().weight(.medium))
                                .frame(minWidth: 20)
                        }
                    }

                    Divider().opacity(0.3)

                    // Background LaunchAgent Service for Chrome (works even after ⌘Q & reboot)
                    Toggle(isOn: $state.backgroundHelperEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.l10n.backgroundServiceTitle)
                                .font(.callout)
                            Text(state.l10n.backgroundServiceSub)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }
                .padding(16)
                .refractGlassCard(cornerRadius: 18)

                // FFmpeg Engine Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(state.l10n.ffmpegSection)
                            .font(.callout.weight(.semibold))
                        Spacer()
                        if let caps = state.ffmpegCapabilities {
                            Label(state.l10n.ffmpegReady, systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                                .help(caps.versionLine)
                        } else {
                            Label(state.l10n.ffmpegMissing, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.orange)
                        }
                    }

                    if let caps = state.ffmpegCapabilities {
                        Text(caps.ffmpegURL.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        HStack(spacing: 8) {
                            if caps.hasVideoToolboxH264 {
                                capabilityBadge("VideoToolbox GPU", color: .secondary)
                            }
                            if caps.hasAudioToolboxAAC {
                                capabilityBadge("AudioToolbox", color: .secondary)
                            }
                            if let sw = caps.preferredSoftwareH264Encoder {
                                capabilityBadge(sw, color: .secondary)
                            }
                        }
                    } else {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("brew install ffmpeg", forType: .string)
                            copiedBrew = true
                        } label: {
                            Label(copiedBrew ? state.l10n.copied : state.l10n.copyBrewCmd, systemImage: "terminal")
                                .font(.caption.weight(.medium))
                        }
                        .refractGlassButton()
                    }

                    TextField("Custom FFmpeg path (optional)", text: $state.customFFmpegPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                }
                .padding(16)
                .refractGlassCard(cornerRadius: 18)
            }
            .padding(22)
        }
        .frame(width: 480)
    }

    private func capabilityBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}
