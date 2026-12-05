import AppKit
import PromptBeautifierCore
import SwiftUI

@MainActor
final class QuickActionPillController {
    static let shared = QuickActionPillController()

    private var panel: NSPanel?
    private var autoHideTask: Task<Void, Never>?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var globalKeyMonitor: Any?

    private init() {}

    func show(near anchorRect: CGRect?, appState: AppState) {
        autoHideTask?.cancel()

        if panel == nil {
            let view = QuickActionPillView(appState: appState) { [weak self] in
                self?.hide()
            }
            let hosting = NSHostingView(rootView: view)
            let p = NonActivatingPillPanel(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 42),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.contentView = hosting
            self.panel = p
        }

        guard let panel else { return }
        if let hosting = panel.contentView as? NSHostingView<QuickActionPillView> {
            hosting.rootView = QuickActionPillView(appState: appState) { [weak self] in
                self?.hide()
            }
            let fitting = hosting.fittingSize
            panel.setContentSize(NSSize(width: max(260, fitting.width), height: max(40, fitting.height)))
        }

        position(panel: panel, anchorRect: anchorRect)
        panel.orderFrontRegardless()

        installDismissMonitors(appState: appState)
        scheduleAutoHide(appState: appState)
    }

    func hide() {
        autoHideTask?.cancel()
        removeDismissMonitors()
        panel?.orderOut(nil)
    }

    private func installDismissMonitors(appState: AppState) {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                if !appState.isRunning, !self.isPointInsidePillOrMenu(NSEvent.mouseLocation, panel: panel) {
                    self.hide()
                }
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            if !appState.isRunning, !self.isPointInsidePillOrMenu(NSEvent.mouseLocation, panel: panel) {
                self.hide()
            }
            return event
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return } // Esc
            Task { @MainActor in
                guard let self, let panel = self.panel, panel.isVisible, !appState.isRunning else { return }
                self.hide()
            }
        }
    }

    private func removeDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localClickMonitor {
            NSEvent.removeMonitor(m)
            localClickMonitor = nil
        }
        if let m = globalKeyMonitor {
            NSEvent.removeMonitor(m)
            globalKeyMonitor = nil
        }
    }

    private func isPointInsidePillOrMenu(_ screenPoint: NSPoint, panel: NSPanel) -> Bool {
        if panel.frame.insetBy(dx: -4, dy: -4).contains(screenPoint) {
            return true
        }
        // Keep pill alive if the user is clicking inside its own open Preset dropdown menu
        for win in NSApp.windows where win.isVisible && win !== panel {
            if win.level.rawValue >= NSWindow.Level.popUpMenu.rawValue,
               win.frame.contains(screenPoint) {
                return true
            }
        }
        return false
    }

    private func scheduleAutoHide(appState: AppState) {
        autoHideTask?.cancel()
        autoHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 7_500_000_000)
            guard !Task.isCancelled else { return }
            if !appState.isRunning {
                self.panel?.orderOut(nil)
            }
        }
    }

    private func position(panel: NSPanel, anchorRect: CGRect?) {
        let size = panel.frame.size
        let targetPoint: CGPoint

        if let rect = anchorRect {
            // Place cleanly just above the top-right edge of the focused TextField
            let preferredX = rect.maxX - size.width
            let preferredY = rect.maxY + 8
            targetPoint = CGPoint(x: preferredX, y: preferredY)
        } else {
            let mouse = NSEvent.mouseLocation
            targetPoint = CGPoint(x: mouse.x + 12, y: mouse.y + 18)
        }

        let screen = NSScreen.screens.first(where: { $0.frame.contains(targetPoint) }) ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let clampedX = min(max(targetPoint.x, visible.minX + 10), visible.maxX - size.width - 10)
            let clampedY = min(max(targetPoint.y, visible.minY + 10), visible.maxY - size.height - 10)
            panel.setFrameOrigin(NSPoint(x: clampedX, y: clampedY))
        } else {
            panel.setFrameOrigin(targetPoint)
        }
    }
}

private final class NonActivatingPillPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct QuickActionPillView: View {
    @Bindable var appState: AppState
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if appState.isRunning {
                ProgressView()
                    .controlSize(.small)
                Text("Beautifying (\(VeniceModelOption.option(for: appState.selectedModelId).shortName))…")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Button {
                    appState.cancelCurrentRun()
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } else {
                // Main action: Beautify & Replace directly in the TextField
                Button {
                    appState.triggerFromQuickPill(preset: appState.defaultPreset, forceHUD: false)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Beautify")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Beautify with default preset (\(appState.defaultPreset.name)) and paste back")

                // Preset Picker Menu right next to the TextField
                Menu {
                    ForEach(appState.presets) { preset in
                        Button {
                            appState.triggerFromQuickPill(preset: preset, forceHUD: false)
                        } label: {
                            if preset.id == appState.defaultPresetId {
                                Label("\(preset.name) (Default)", systemImage: "star.fill")
                            } else {
                                Label(preset.name, systemImage: preset.icon)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(appState.defaultPreset.name)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: 115)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(.primary.opacity(0.08))
                    .clipShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Quick Model switch button (DeepSeek 4.1 <-> GLM 5.3)
                Button {
                    appState.selectedModelId = appState.selectedModelId == VeniceModelOption.deepseekFlashUncensored.id
                        ? VeniceModelOption.glm53Flash.id
                        : VeniceModelOption.deepseekFlashUncensored.id
                } label: {
                    Text(VeniceModelOption.option(for: appState.selectedModelId).shortName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(.tint.opacity(0.16))
                        .foregroundStyle(.tint)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Click to switch model")

                // Preview in HUD button
                Button {
                    appState.triggerFromQuickPill(preset: appState.defaultPreset, forceHUD: true)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help("Preview in Floating HUD instead of direct replace")

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(.white.opacity(0.22), lineWidth: 1)
        )
    }
}
