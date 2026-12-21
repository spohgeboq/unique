import Foundation
import CoreFoundation
import RefractCore
import RefractBridge

/// Lightweight headless background service (`LaunchAgent: dev.refract.helper`).
/// Runs on macOS Efficiency cores (`ProcessType = Background`), keeps the local Chrome bridge
/// online 24/7 even after quitting Refract (`⌘Q`) or rebooting macOS.
@main
struct RefractHelperMain {
    static func main() async {
        // Sync any user-configured FFmpeg path on boot
        let initialCfg = SharedBridgeStore.loadConfig()
        if let customFF = initialCfg.customFFmpegPath, !customFF.isEmpty {
            await BinaryLocator.shared.setCustomFFmpegPath(customFF)
        }

        let server = BridgeServer(
            configProvider: {
                let cfg = SharedBridgeStore.loadConfig()
                if let customFF = cfg.customFFmpegPath {
                    await BinaryLocator.shared.setCustomFFmpegPath(customFF)
                }
                return cfg.snapshot
            },
            maxConcurrentVideoJobsProvider: {
                SharedBridgeStore.loadConfig().maxConcurrentVideoJobs
            },
            pairingApprover: { prompt in
                await presentNativePairingAlert(prompt: prompt)
            },
            activityObserver: { summaries in
                SharedBridgeStore.saveActivities(summaries)
            }
        )

        do {
            let port = try await server.start(preferredPort: BridgeServer.defaultPort)
            fputs("refract-helper listening on 127.0.0.1:\(port)\n", stderr)
        } catch {
            fputs("refract-helper failed to start: \(error.localizedDescription)\n", stderr)
            exit(1)
        }

        // Wait cleanly until SIGTERM/SIGINT from launchd
        let signalSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signal(SIGTERM, SIG_IGN)
        let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        signal(SIGINT, SIG_IGN)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let done = TerminationGuard(continuation: continuation)
            signalSource.setEventHandler { done.finish() }
            intSource.setEventHandler { done.finish() }
            signalSource.resume()
            intSource.resume()
        }

        await server.stop()
        exit(0)
    }

    /// Shows a native macOS system alert dialog directly from the background LaunchAgent
    /// (requires zero AppleScript permissions and works even when Refract.app is completely closed).
    private static func presentNativePairingAlert(prompt: PairingPrompt) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let isRu = (Locale.preferredLanguages.first?.lowercased() ?? "en").hasPrefix("ru")
                let header: CFString = (isRu ? "Подключение Refract для Chrome" : "Connect Refract for Chrome") as CFString
                let message: CFString = (
                    isRu
                        ? "Расширение «\(prompt.extensionName)» запрашивает доступ к локальному движку Refract на этом Mac.\n\nID: \(prompt.extensionId)"
                        : "Extension “\(prompt.extensionName)” is requesting access to your local Refract engine on this Mac.\n\nID: \(prompt.extensionId)"
                ) as CFString
                let allowBtn: CFString = (isRu ? "Разрешить" : "Allow") as CFString
                let denyBtn: CFString = (isRu ? "Отклонить" : "Deny") as CFString

                var responseFlags: CFOptionFlags = 0
                let status = CFUserNotificationDisplayAlert(
                    60.0,
                    kCFUserNotificationNoteAlertLevel,
                    nil,
                    nil,
                    nil,
                    header,
                    message,
                    allowBtn,
                    denyBtn,
                    nil,
                    &responseFlags
                )
                let approved = (status == 0) && ((responseFlags & 0x3) == kCFUserNotificationDefaultResponse)
                continuation.resume(returning: approved)
            }
        }
    }
}

private final class TerminationGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private let continuation: CheckedContinuation<Void, Never>

    init(continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        continuation.resume()
    }
}
