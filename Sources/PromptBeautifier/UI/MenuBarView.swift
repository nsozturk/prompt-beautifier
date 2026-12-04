import AppKit
import PromptBeautifierCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    @State private var quickInput: String = ""
    @State private var copiedRecent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + Live status
            HStack {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(.tint)
                Text("Prompt Beautifier")
                    .font(.headline)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(appState.bridgeHealth.isHealthy ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(appState.bridgeHealth.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .onTapGesture {
                    Task { await appState.refreshHealth() }
                }
            }

            Divider()

            // Platform selector (Web Bridge vs Venice API)
            VStack(alignment: .leading, spacing: 4) {
                Text("Platform")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $appState.connectionMode) {
                    ForEach(ConnectionMode.allCases) { mode in
                        Text(mode.shortName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Primary Uncensored Models + More dropdown
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Uncensored Model")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("More") {
                        ForEach(appState.availableModels) { model in
                            Button {
                                appState.selectedModelId = model.id
                            } label: {
                                if appState.selectedModelId == model.id {
                                    Label(model.displayName, systemImage: "checkmark")
                                } else {
                                    Text(model.displayName)
                                }
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .font(.caption2)
                    .fixedSize()
                }

                HStack(spacing: 6) {
                    ForEach(VeniceModelOption.primaryModels) { model in
                        let selected = appState.selectedModelId == model.id
                        Button {
                            appState.selectedModelId = model.id
                        } label: {
                            VStack(spacing: 2) {
                                Text(model.shortName)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(model.badge)
                                    .font(.system(size: 9))
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Reasoning Effort selector
            VStack(alignment: .leading, spacing: 4) {
                Text("Reasoning")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $appState.reasoningLevel) {
                    ForEach(ReasoningLevel.allCases) { lvl in
                        Text(lvl.displayName).tag(lvl)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Default Preset selector
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Default Preset")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Hotkey: \(appState.hotkeyCombo.displayString)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Picker("", selection: $appState.defaultPresetId) {
                    ForEach(appState.presets) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                .labelsHidden()
            }

            // Trigger behavior + Cmd+A Auto-Pill
            HStack {
                Text("Trigger Mode")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $appState.triggerBehavior) {
                    ForEach(TriggerBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .labelsHidden()
            }

            Toggle("Auto-show Pill on Copy (⌘C) • Maccy-safe", isOn: $appState.autoPopupOnCopy)
                .font(.caption)
                .toggleStyle(.switch)
                .controlSize(.mini)

            if appState.autoPopupOnCopy {
                Toggle("Only in Terminals & LLM Apps", isOn: $appState.onlyInTerminalsAndLLMApps)
                    .font(.caption)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .padding(.leading, 12)
            }

            Divider()

            // Quick Prompt Input
            VStack(alignment: .leading, spacing: 6) {
                TextField("Quick prompt to beautify…", text: $quickInput, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)

                HStack {
                    Button {
                        guard !quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        appState.hudSourceAppName = "Menu Bar"
                        appState.hudSourceAppPID = 0
                        appState.onOpenHUD?()
                        appState.runBeautify(inputText: quickInput, preset: appState.defaultPreset)
                    } label: {
                        Label(appState.isRunning ? "Running…" : "Beautify", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.isRunning)
                }
            }

            if let latest = appState.history.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Last Output • \(latest.presetName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(copiedRecent ? "Copied" : "Copy") {
                            appState.copyToClipboard(latest.beautifiedText)
                            copiedRecent = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                copiedRecent = false
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                    }
                    Text(latest.beautifiedText)
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }

            Divider()

            HStack {
                Button {
                    openWindow(id: "studio")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label("Open Studio & History", systemImage: "macwindow")
                }
                .controlSize(.small)

                Spacer()

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}
