import SwiftUI
import AppKit

@main
struct RefractApplication: App {
    @State private var state = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView(state: state)
                .task {
                    await state.bootstrap()
                }
                .onOpenURL { url in
                    if url.scheme == "refract" {
                        NSApplication.shared.activate(ignoringOtherApps: true)
                    }
                }
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(state.l10n.chooseFiles) {
                    state.pickFilesPanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
        }

        // Menu Bar helper keeps Chrome Local Bridge alive even when main window is closed
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(state.bridgeRunning ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(state.bridgeRunning ? "Chrome Bridge :\(state.bridgePort)" : state.l10n.bridgeOffline)
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 6)

                Divider()

                Button(state.l10n.openWindow) {
                    openWindow(id: "main")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }

                Button(state.l10n.quitApp) {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: .command)
            }
            .padding(6)
        } label: {
            Image(systemName: state.isProcessing ? "square.stack.3d.up.fill" : "square.stack.3d.up")
        }
    }
}
