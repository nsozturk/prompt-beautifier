import AppKit
import PromptBeautifierCore
import SwiftUI

@MainActor
final class HUDPanelController {
    static let shared = HUDPanelController()

    private var panel: NSPanel?

    private init() {}

    func show(appState: AppState) {
        if panel == nil {
            let contentView = FloatingHUDView(appState: appState) { [weak self] in
                self?.close()
            }
            let hosting = NSHostingView(rootView: contentView)
            let p = KeyablePanel(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 420),
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel, .resizable],
                backing: .buffered,
                defer: false
            )
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isMovableByWindowBackground = true
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.contentView = hosting
            p.minSize = NSSize(width: 460, height: 300)
            self.panel = p
        }

        guard let panel else { return }
        positionPanelNearActiveScreen(panel)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func positionPanelNearActiveScreen(_ panel: NSPanel) {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let width = panel.frame.width
        let height = panel.frame.height
        let x = visible.midX - width / 2
        let y = visible.maxY - height - 90
        panel.setFrameOrigin(NSPoint(x: x, y: max(visible.minY + 40, y)))
    }
}

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct FloatingHUDView: View {
    @Bindable var appState: AppState
    let onClose: () -> Void

    @State private var showReasoning = false
    @State private var copiedToast = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if appState.showPresetPickerInHUD {
                presetPickerBody
            } else {
                resultBody
            }

            Divider()
            footerBar
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
        .onExitCommand {
            onClose()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "wand.and.stars")
                .foregroundStyle(.tint)
                .font(.system(size: 14, weight: .semibold))

            Text("Prompt Beautifier")
                .font(.system(size: 13, weight: .semibold))

            if !appState.hudSourceAppName.isEmpty {
                Text("• \(appState.hudSourceAppName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Picker("", selection: $appState.selectedModelId) {
                ForEach(appState.availableModels) { m in
                    Text(m.shortName).tag(m.id)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .frame(maxWidth: 130)
            .onChange(of: appState.selectedModelId) { _, _ in
                if !appState.showPresetPickerInHUD, !appState.hudOriginalText.isEmpty {
                    appState.runBeautify(inputText: appState.hudOriginalText, preset: appState.activePreset)
                }
            }

            Picker("", selection: $appState.reasoningLevel) {
                ForEach(ReasoningLevel.allCases) { lvl in
                    Text("R: \(lvl.displayName)").tag(lvl)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .frame(maxWidth: 92)
            .onChange(of: appState.reasoningLevel) { _, _ in
                if !appState.showPresetPickerInHUD, !appState.hudOriginalText.isEmpty {
                    appState.runBeautify(inputText: appState.hudOriginalText, preset: appState.activePreset)
                }
            }

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var presetPickerBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Choose Beautifier Preset")
                    .font(.headline)
                Spacer()
                Text(appState.connectionMode.shortName)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary)
                    .clipShape(Capsule())
            }

            Text(appState.hudOriginalText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(appState.presets) { preset in
                        Button {
                            appState.runBeautify(inputText: appState.hudOriginalText, preset: preset)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: preset.icon)
                                    .frame(width: 22)
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(preset.name)
                                            .font(.system(size: 13, weight: .semibold))
                                        if preset.id == appState.defaultPresetId {
                                            Text("Default")
                                                .font(.caption2)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(.tint.opacity(0.18))
                                                .foregroundStyle(.tint)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    if !preset.description.isEmpty {
                                        Text(preset.description)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Image(systemName: "arrow.right.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(.primary.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
    }

    private var resultBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Preset quick-switch strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(appState.presets) { preset in
                        let selected = appState.activePreset.id == preset.id
                        Button {
                            appState.runBeautify(inputText: appState.hudOriginalText, preset: preset)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: preset.icon)
                                    .font(.caption2)
                                Text(preset.name)
                                    .font(.caption)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                            .foregroundStyle(selected ? Color.accentColor : Color.primary)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !appState.hudOriginalText.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ORIGINAL")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(appState.hudOriginalText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if !appState.hudReasoningText.isEmpty {
                DisclosureGroup(isExpanded: $showReasoning) {
                    ScrollView {
                        Text(appState.hudReasoningText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 90)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "brain")
                            .font(.caption2)
                        Text("Reasoning (\(appState.reasoningLevel.displayName))")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            }

            if let err = appState.hudErrorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("BEAUTIFIED")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        if appState.isRunning {
                            ProgressView()
                                .controlSize(.mini)
                        } else if let ms = appState.hudLatencyMs {
                            Text("\(ms) ms")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(appState.connectionMode.shortName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    ScrollView {
                        Text(appState.hudBeautifiedText.isEmpty && appState.isRunning ? "Generating…" : appState.hudBeautifiedText)
                            .font(.system(size: 13.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(minHeight: 110, maxHeight: .infinity)
                    .padding(10)
                    .background(.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(14)
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                appState.onOpenStudio?()
                onClose()
            } label: {
                Label("Studio", systemImage: "macwindow")
            }
            .controlSize(.small)

            if !appState.hudOriginalText.isEmpty {
                Button {
                    let nextModel = appState.selectedModelId == VeniceModelOption.deepseekFlashUncensored.id
                        ? VeniceModelOption.glm53Flash.id
                        : VeniceModelOption.deepseekFlashUncensored.id
                    appState.selectedModelId = nextModel
                    appState.runBeautify(inputText: appState.hudOriginalText, preset: appState.activePreset, modelId: nextModel)
                } label: {
                    Label("Switch Model", systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.small)
                .keyboardShortcut("r", modifiers: .command)
            }

            Spacer()

            if appState.isRunning {
                Button("Stop") {
                    appState.cancelCurrentRun()
                }
                .controlSize(.small)
            } else if !appState.hudBeautifiedText.isEmpty {
                Button {
                    appState.copyToClipboard(appState.hudBeautifiedText)
                    copiedToast = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        copiedToast = false
                    }
                } label: {
                    Label(copiedToast ? "Copied!" : "Copy", systemImage: copiedToast ? "checkmark" : "doc.on.doc")
                }
                .controlSize(.small)
                .keyboardShortcut("c", modifiers: .command)

                Button {
                    appState.pasteHUDResultBack()
                } label: {
                    Label("Paste Back", systemImage: "return")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
