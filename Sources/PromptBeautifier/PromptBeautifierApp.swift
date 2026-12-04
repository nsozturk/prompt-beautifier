import AppKit
import PromptBeautifierCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            let state = AppState.shared
            state.onOpenHUD = {
                HUDPanelController.shared.show(appState: state)
            }
            state.onCloseHUD = {
                HUDPanelController.shared.close()
            }
            state.onShowQuickPill = { anchorRect in
                QuickActionPillController.shared.show(near: anchorRect, appState: state)
            }
            state.onHideQuickPill = {
                QuickActionPillController.shared.hide()
            }
            state.bootstrapSystemHooks()
        }
    }
}

@main
struct PromptBeautifierApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(appState: appState)
                .onAppear {
                    appState.onOpenStudio = {
                        openWindow(id: "studio")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
        } label: {
            Image(systemName: appState.isRunning ? "sparkles" : "wand.and.stars")
                .symbolEffect(.pulse, isActive: appState.isRunning)
        }
        .menuBarExtraStyle(.window)

        Window("Prompt Beautifier Studio", id: "studio") {
            StudioWindowView(appState: appState)
        }
        .defaultSize(width: 980, height: 660)
    }
}
