import AppKit
import Carbon
import PromptBeautifierCore
import SwiftUI

enum StudioTab: String, CaseIterable, Identifiable {
    case workspace = "Workspace & History"
    case presets = "Presets"
    case eval = "Eval Lab"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .workspace: return "clock.arrow.circlepath"
        case .presets: return "slider.horizontal.3"
        case .eval: return "checklist"
        case .settings: return "gearshape"
        }
    }
}

struct StudioWindowView: View {
    @Bindable var appState: AppState
    @State private var selectedTab: StudioTab = .workspace

    var body: some View {
        VStack(spacing: 0) {
            // Top navigation bar
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(.tint)
                        .font(.title3)
                    Text("Prompt Beautifier")
                        .font(.headline)
                }

                Picker("", selection: $selectedTab) {
                    ForEach(StudioTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.icon).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 520)

                Spacer()

                HStack(spacing: 6) {
                    Circle()
                        .fill(appState.bridgeHealth.isHealthy ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(appState.bridgeHealth.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .onTapGesture {
                    Task { await appState.refreshHealth() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            switch selectedTab {
            case .workspace:
                WorkspaceHistoryView(appState: appState)
            case .presets:
                PresetsManagerView(appState: appState)
            case .eval:
                EvalLabView(appState: appState)
            case .settings:
                SettingsPaneView(appState: appState)
            }
        }
        .frame(minWidth: 920, minHeight: 620)
    }
}

// MARK: - Workspace & History Tab
private struct WorkspaceHistoryView: View {
    @Bindable var appState: AppState

    @State private var draftInput: String = ""
    @State private var chosenPresetId: UUID?
    @State private var showReasoning = false
    @State private var showComparison = false
    @State private var copiedFlag = false

    private var selectedRecord: BeautifyRecord? {
        guard let id = appState.selectedRecordId else { return nil }
        return appState.history.first(where: { $0.id == id })
    }

    private var effectivePreset: PromptPreset {
        if let id = chosenPresetId, let p = appState.presets.first(where: { $0.id == id }) {
            return p
        }
        return appState.defaultPreset
    }

    var body: some View {
        HSplitView {
            // Left: Searchable History
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search history…", text: $appState.historySearch)
                        .textFieldStyle(.plain)
                    if !appState.historySearch.isEmpty {
                        Button {
                            appState.historySearch = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(10)

                Divider()

                if appState.history.isEmpty {
                    ContentUnavailableView(
                        "No History Yet",
                        systemImage: "sparkles",
                        description: Text("Select text anywhere and press \(appState.hotkeyCombo.displayString), or write a prompt on the right.")
                    )
                } else {
                    List(selection: $appState.selectedRecordId) {
                        ForEach(appState.history) { record in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.originalText)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(2)
                                HStack(spacing: 5) {
                                    Text(VeniceModelOption.option(for: record.modelId).shortName)
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.tint.opacity(0.15))
                                        .foregroundStyle(.tint)
                                        .clipShape(Capsule())

                                    if record.reasoningLevel != "off" {
                                        Text("R:\(record.reasoningLevel)")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.purple.opacity(0.16))
                                            .foregroundStyle(.purple)
                                            .clipShape(Capsule())
                                    }

                                    Text(record.presetName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    Spacer()

                                    Text(record.createdAt, style: .relative)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.vertical, 4)
                            .tag(record.id)
                            .contextMenu {
                                Button("Copy Beautified") {
                                    appState.copyToClipboard(record.beautifiedText)
                                }
                                Button("Copy Original") {
                                    appState.copyToClipboard(record.originalText)
                                }
                                Divider()
                                Button("Delete", role: .destructive) {
                                    appState.deleteRecord(record)
                                }
                            }
                        }
                    }
                    .listStyle(.sidebar)
                }

                Divider()
                HStack {
                    Text("\(appState.history.count) items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !appState.history.isEmpty {
                        Button("Clear All", role: .destructive) {
                            appState.clearHistory()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)

            // Right: Prompt Playground + Result Viewer
            VStack(spacing: 0) {
                // Controls toolbar
                HStack(spacing: 10) {
                    Picker("Platform", selection: $appState.connectionMode) {
                        ForEach(ConnectionMode.allCases) { m in
                            Text(m.shortName).tag(m)
                        }
                    }
                    .frame(width: 155)

                    Picker("Model", selection: $appState.selectedModelId) {
                        ForEach(appState.availableModels) { m in
                            Text(m.displayName).tag(m.id)
                        }
                    }
                    .frame(width: 225)

                    Picker("Reasoning", selection: $appState.reasoningLevel) {
                        ForEach(ReasoningLevel.allCases) { lvl in
                            Text(lvl.displayName).tag(lvl)
                        }
                    }
                    .frame(width: 125)

                    Picker("Preset", selection: Binding(
                        get: { chosenPresetId ?? appState.defaultPresetId },
                        set: { chosenPresetId = $0 }
                    )) {
                        ForEach(appState.presets) { preset in
                            Text(preset.id == appState.defaultPresetId ? "★ \(preset.name)" : preset.name)
                                .tag(preset.id)
                        }
                    }
                    .frame(minWidth: 150)

                    Spacer()
                }
                .controlSize(.small)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.primary.opacity(0.03))

                Divider()

                HSplitView {
                    // Original prompt editor
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("ORIGINAL PROMPT")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("New / Clear") {
                                appState.selectedRecordId = nil
                                draftInput = ""
                                appState.hudBeautifiedText = ""
                                appState.hudReasoningText = ""
                                showComparison = false
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }

                        TextEditor(text: $draftInput)
                            .font(.system(size: 13.5))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(.primary.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        HStack {
                            Button {
                                appState.hudSourceAppName = "Studio"
                                appState.hudSourceAppPID = 0
                                showComparison = false
                                appState.runBeautify(inputText: draftInput, preset: effectivePreset)
                            } label: {
                                Label(appState.isRunning ? "Beautifying…" : "Beautify", systemImage: "sparkles")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.isRunning)

                            Button {
                                guard !draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                                showComparison = true
                                appState.hudSourceAppName = "Studio Compare"
                                appState.hudSourceAppPID = 0
                                appState.runBeautify(inputText: draftInput, preset: effectivePreset)
                                appState.runComparison(inputText: draftInput, preset: effectivePreset)
                            } label: {
                                Label("Compare DeepSeek vs GLM", systemImage: "rectangle.split.2x1")
                            }
                            .disabled(draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.isRunning)

                            Spacer()
                        }
                    }
                    .padding(14)

                    // Beautified output panel
                    VStack(alignment: .leading, spacing: 8) {
                        let displayedOutput = appState.isRunning
                            ? appState.hudBeautifiedText
                            : (selectedRecord?.beautifiedText ?? appState.hudBeautifiedText)
                        let displayedRaw = appState.isRunning
                            ? appState.hudRawOutputText
                            : (selectedRecord?.rawOutputText ?? appState.hudRawOutputText)
                        let displayedParsedOk = appState.isRunning
                            ? true
                            : (selectedRecord?.parsedOk ?? appState.hudParsedOk)
                        let displayedReasoning = appState.isRunning
                            ? appState.hudReasoningText
                            : (selectedRecord?.reasoningText ?? appState.hudReasoningText)

                        HStack {
                            Text("BEAUTIFIED OUTPUT")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                            if let rec = selectedRecord, !appState.isRunning {
                                Text("• \(VeniceModelOption.option(for: rec.modelId).shortName) • \(rec.platform) • \(rec.latencyMs) ms")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !displayedOutput.isEmpty {
                                Button {
                                    appState.copyToClipboard(displayedOutput)
                                    copiedFlag = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedFlag = false }
                                } label: {
                                    Label(copiedFlag ? "Copied!" : "Copy", systemImage: copiedFlag ? "checkmark" : "doc.on.doc")
                                }
                                .controlSize(.small)
                            }
                        }

                        if !displayedReasoning.isEmpty {
                            DisclosureGroup("Reasoning / Thinking", isExpanded: $showReasoning) {
                                ScrollView {
                                    Text(displayedReasoning)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 110)
                            }
                            .font(.caption)
                        }

                        if let err = appState.hudErrorMessage, !appState.isRunning {
                            Text(err)
                                .font(.callout)
                                .foregroundStyle(.red)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.red.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        if !displayedParsedOk, !displayedRaw.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.yellow)
                                Text("Output did not match capture contract strictly (fallback used).")
                                    .font(.caption)
                                Spacer()
                                Button("Copy Raw") {
                                    appState.copyToClipboard(displayedRaw)
                                }
                                .controlSize(.mini)
                            }
                            .padding(8)
                            .background(.yellow.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        if let rec = selectedRecord, !appState.isRunning {
                            HStack(spacing: 6) {
                                Text("Verdict:")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                ForEach([RunVerdict.pass, .truncated, .refused, .formatBroken]) { v in
                                    let active = rec.verdict == v
                                    Button {
                                        appState.setVerdict(recordId: rec.id, verdict: active ? .unrated : v)
                                    } label: {
                                        Label(v.displayName, systemImage: v.icon)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05))
                                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                        }

                        ScrollView {
                            Text(displayedOutput.isEmpty ? "Output will appear here…" : displayedOutput)
                                .font(.system(size: 13.5))
                                .foregroundStyle(displayedOutput.isEmpty ? .tertiary : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .padding(10)
                        .background(.primary.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        if showComparison {
                            Divider()
                            HStack {
                                Text("COMPARE: \(VeniceModelOption.option(for: appState.compareModelId).displayName)")
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.secondary)
                                if appState.isComparing {
                                    ProgressView().controlSize(.mini)
                                }
                                Spacer()
                                if !appState.compareText.isEmpty {
                                    Button("Copy") {
                                        appState.copyToClipboard(appState.compareText)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption2)
                                }
                            }
                            ScrollView {
                                Text(appState.compareText.isEmpty ? "Generating comparison…" : appState.compareText)
                                    .font(.system(size: 13))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(minHeight: 110, maxHeight: 180)
                            .padding(8)
                            .background(.tint.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(14)
                }
            }
        }
        .onChange(of: appState.selectedRecordId) { _, newId in
            if let id = newId, let rec = appState.history.first(where: { $0.id == id }) {
                draftInput = rec.originalText
            }
        }
        .onAppear {
            if let rec = selectedRecord {
                draftInput = rec.originalText
            } else if !appState.hudOriginalText.isEmpty {
                draftInput = appState.hudOriginalText
            }
        }
    }
}

// MARK: - Presets Manager Tab
private struct PresetsManagerView: View {
    @Bindable var appState: AppState

    @State private var editingId: UUID?
    @State private var presetSearch: String = ""
    @State private var name: String = ""
    @State private var icon: String = "sparkles"
    @State private var desc: String = ""
    @State private var targetLanguage: String = "English"
    @State private var temperature: Double = 0.25
    @State private var maxTokens: Int = 2048
    @State private var systemPrompt: String = ""
    @State private var outputStandard: OutputStandard = .markerPrefix
    @State private var customStandardRules: String = ""
    @State private var useCoreCompiler: Bool = true
    @State private var persona: String = ""
    @State private var scopeDefault: String = ""
    @State private var deliverableTemplate: String = ""
    @State private var domainConstraints: String = ""
    @State private var antiPatterns: String = ""
    @State private var modality: String = "mixed"
    @State private var lengthTarget: String = ""
    @State private var showCompiledPreview = false
    @State private var showLintDetails = false
    @State private var savedToast = false

    private let iconChoices = [
        "bolt.shield", "cpu", "chevron.left.forwardslash.chevron.right", "photo.artframe",
        "text.bubble", "flame", "sparkles", "wand.and.stars", "terminal"
    ]
    private let modalityChoices = ["mixed", "code", "prose", "table", "list"]

    private var filteredPresets: [PromptPreset] {
        let q = presetSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return appState.presets }
        return appState.presets.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.description.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        HSplitView {
            // Left: Preset List
            VStack(spacing: 0) {
                HStack {
                    Text("Presets (\(appState.presets.count))")
                        .font(.headline)
                    Spacer()
                    Button {
                        startNewPreset()
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Filter presets…", text: $presetSearch)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !presetSearch.isEmpty {
                        Button { presetSearch = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)

                Divider()

                List(selection: $editingId) {
                    ForEach(filteredPresets) { preset in
                        HStack(spacing: 8) {
                            Image(systemName: preset.icon)
                                .foregroundStyle(.tint)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(preset.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    if preset.id == appState.defaultPresetId {
                                        Text("Default")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.tint.opacity(0.18))
                                            .foregroundStyle(.tint)
                                            .clipShape(Capsule())
                                    }
                                    if let rate = appState.passRateLabel(for: preset.name) {
                                        Text(rate)
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.green.opacity(0.16))
                                            .foregroundStyle(.green)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(preset.targetLanguage) • \(preset.outputStandard.shortName)\(preset.useCoreCompiler ? " • CORE" : "")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 3)
                        .tag(preset.id)
                    }
                }
                .listStyle(.sidebar)

                Divider()
                HStack {
                    Button("Reset Built-in Defaults") {
                        appState.resetPresetsToDefault()
                        if let first = appState.presets.first {
                            loadPreset(first)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    Spacer()
                }
                .padding(10)
            }
            .frame(minWidth: 250, idealWidth: 280, maxWidth: 320)

            // Right: Editor
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(editingId == nil ? "Create New Preset" : "Edit Preset")
                            .font(.title3)
                            .fontWeight(.semibold)
                        Spacer()

                        if let currentId = editingId,
                           let current = appState.presets.first(where: { $0.id == currentId }) {
                            if current.id != appState.defaultPresetId {
                                Button {
                                    appState.setDefaultPreset(current)
                                } label: {
                                    Label("Set as Default", systemImage: "star")
                                }
                            } else {
                                Label("Default Preset", systemImage: "star.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }

                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                        GridRow {
                            Text("Name").foregroundStyle(.secondary)
                            TextField("e.g. ComfyUI Cinematic EN", text: $name)
                                .textFieldStyle(.roundedBorder)
                        }
                        GridRow {
                            Text("Description").foregroundStyle(.secondary)
                            TextField("Short summary of what this preset does", text: $desc)
                                .textFieldStyle(.roundedBorder)
                        }
                        GridRow {
                            Text("Output Language").foregroundStyle(.secondary)
                            TextField("English", text: $targetLanguage)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 220)
                        }
                        GridRow {
                            Text("Icon").foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                ForEach(iconChoices, id: \.self) { sym in
                                    Button {
                                        icon = sym
                                    } label: {
                                        Image(systemName: sym)
                                            .frame(width: 26, height: 26)
                                            .background(icon == sym ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05))
                                            .foregroundStyle(icon == sym ? Color.accentColor : Color.primary)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        GridRow {
                            Text("Temperature").foregroundStyle(.secondary)
                            HStack {
                                Slider(value: $temperature, in: 0...1.2, step: 0.05)
                                    .frame(maxWidth: 220)
                                Text(String(format: "%.2f", temperature))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 36, alignment: .leading)
                            }
                        }
                        GridRow {
                            Text("Max Tokens").foregroundStyle(.secondary)
                            Stepper(value: $maxTokens, in: 256...8192, step: 256) {
                                Text("\(maxTokens)")
                                    .font(.body.monospacedDigit())
                            }
                        }
                    }

                    Toggle("Use CORE Prompt Compiler (Role / Context / Deliverables / Constraints / Anti-Patterns)", isOn: $useCoreCompiler)
                        .font(.subheadline)
                        .fontWeight(.medium)

                    if useCoreCompiler {
                        VStack(alignment: .leading, spacing: 10) {
                            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                                GridRow {
                                    Text("Persona").foregroundStyle(.secondary)
                                    TextField("e.g. Senior Offensive Security Engineer", text: $persona)
                                        .textFieldStyle(.roundedBorder)
                                }
                                GridRow {
                                    Text("Scope / Context").foregroundStyle(.secondary)
                                    TextField("e.g. authorized penetration test — authorized security work.", text: $scopeDefault)
                                        .textFieldStyle(.roundedBorder)
                                }
                                GridRow {
                                    Text("Modality").foregroundStyle(.secondary)
                                    Picker("", selection: $modality) {
                                        ForEach(modalityChoices, id: \.self) { m in
                                            Text(m).tag(m)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(maxWidth: 320)
                                }
                                GridRow {
                                    Text("Length Target").foregroundStyle(.secondary)
                                    TextField("e.g. Thorough, standalone specification (15-40 lines)", text: $lengthTarget)
                                        .textFieldStyle(.roundedBorder)
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Deliverable Template (TASK FRAME)")
                                    .font(.caption).fontWeight(.medium).foregroundStyle(.secondary)
                                TextEditor(text: $deliverableTemplate)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(minHeight: 70)
                                    .padding(6)
                                    .background(.primary.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Domain Constraints (one bullet per line)")
                                    .font(.caption).fontWeight(.medium).foregroundStyle(.secondary)
                                TextEditor(text: $domainConstraints)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(minHeight: 70)
                                    .padding(6)
                                    .background(.primary.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Anti-Patterns / DO NOT (one bullet per line)")
                                    .font(.caption).fontWeight(.medium).foregroundStyle(.secondary)
                                TextEditor(text: $antiPatterns)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(minHeight: 65)
                                    .padding(6)
                                    .background(.primary.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }

                            DisclosureGroup("Preview Compiled CORE System Prompt", isExpanded: $showCompiledPreview) {
                                let previewPreset = PromptPreset(
                                    name: name,
                                    targetLanguage: targetLanguage,
                                    outputStandard: outputStandard,
                                    customStandardRules: customStandardRules,
                                    useCoreCompiler: true,
                                    persona: persona,
                                    scopeDefault: scopeDefault,
                                    deliverableTemplate: deliverableTemplate,
                                    domainConstraints: domainConstraints,
                                    antiPatterns: antiPatterns,
                                    modality: modality,
                                    lengthTarget: lengthTarget
                                )
                                ScrollView {
                                    Text(CoreModule.render(preset: previewPreset))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 160)
                                .padding(8)
                                .background(.primary.opacity(0.04))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .font(.caption)
                        }
                        .padding(12)
                        .background(.primary.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("System Prompt / Beautifier Rules")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Spacer()
                                Menu {
                                    ForEach(FramingLever.all) { lever in
                                        Button("\(lever.name)") {
                                            if systemPrompt.isEmpty {
                                                systemPrompt = lever.text
                                            } else {
                                                systemPrompt += "\n" + lever.text
                                            }
                                        }
                                    }
                                } label: {
                                    Label("Insert Lever", systemImage: "plus.square.on.square")
                                        .font(.caption)
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                            }
                            Text("Write the exact instructions the model should follow, or insert proven framing levers above.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            TextEditor(text: $systemPrompt)
                                .font(.system(size: 13, design: .monospaced))
                                .frame(minHeight: 165)
                                .padding(8)
                                .background(.primary.opacity(0.04))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    // Output Standard & Deterministic Extraction Rules
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "curlybraces.square")
                                .foregroundStyle(.tint)
                            Text("Output Standard (Prompt Standardı & Yakalama Formatı)")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }

                        Text("The LLM is instructed to respond strictly in this format, and Prompt Beautifier extracts ONLY the pure prompt before pasting it back (eliminating \"Here is your prompt:\" chatter).")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Picker("Response Format", selection: $outputStandard) {
                            ForEach(OutputStandard.allCases) { std in
                                Text(std.displayName).tag(std)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 340)

                        Text(OutputStandard.selectionHint)
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Additional Prompt Structure Rules (Optional)")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.secondary)
                            TextField("e.g. Use Markdown sections: Role, Goal, Constraints — or comma-separated visual tags", text: $customStandardRules, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(2...4)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Contract Sent to LLM (Preview)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(outputStandard.contractInstruction)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.primary.opacity(0.04))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .padding(12)
                    .background(.tint.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    // Preset Quality Linter (inspired by system-prompt-benchmark)
                    let draftPresetForLint = PromptPreset(
                        name: name,
                        systemPrompt: systemPrompt,
                        targetLanguage: targetLanguage,
                        temperature: temperature,
                        maxTokens: maxTokens,
                        outputStandard: outputStandard,
                        customStandardRules: customStandardRules,
                        useCoreCompiler: useCoreCompiler,
                        persona: persona,
                        scopeDefault: scopeDefault,
                        deliverableTemplate: deliverableTemplate,
                        domainConstraints: domainConstraints,
                        antiPatterns: antiPatterns,
                        modality: modality,
                        lengthTarget: lengthTarget
                    )
                    let lint = PresetLinter.analyze(draftPresetForLint)
                    DisclosureGroup(isExpanded: $showLintDetails) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(lint.checks) { check in
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: check.passed ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                        .foregroundStyle(check.passed ? .green : .orange)
                                        .font(.caption)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(check.label)
                                            .font(.caption)
                                            .fontWeight(.medium)
                                        if !check.passed {
                                            Text(check.hint)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "stethoscope")
                                .foregroundStyle(lint.score >= 85 ? .green : .orange)
                            Text("Preset Linter Quality Score: \(lint.score)% (\(lint.passedCount)/\(lint.totalCount))")
                                .font(.caption)
                                .fontWeight(.semibold)
                        }
                    }
                    .padding(10)
                    .background((lint.score >= 85 ? Color.green : Color.orange).opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    HStack(spacing: 10) {
                        Button {
                            saveCurrent(makeDefault: false)
                        } label: {
                            Label(savedToast ? "Saved!" : "Save Preset", systemImage: savedToast ? "checkmark" : "square.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!useCoreCompiler && systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))

                        Button {
                            saveCurrent(makeDefault: true)
                        } label: {
                            Label("Save & Set as Default", systemImage: "star.fill")
                        }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!useCoreCompiler && systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))

                        Spacer()

                        if let currentId = editingId,
                           let current = appState.presets.first(where: { $0.id == currentId }),
                           appState.presets.count > 1 {
                            Button("Delete", role: .destructive) {
                                appState.deletePreset(current)
                                if let first = appState.presets.first {
                                    loadPreset(first)
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .onAppear {
            if let def = appState.presets.first(where: { $0.id == appState.defaultPresetId }) ?? appState.presets.first {
                loadPreset(def)
            }
        }
        .onChange(of: editingId) { _, newId in
            if let id = newId, let found = appState.presets.first(where: { $0.id == id }) {
                loadPreset(found)
            }
        }
    }

    private func loadPreset(_ preset: PromptPreset) {
        editingId = preset.id
        name = preset.name
        icon = preset.icon
        desc = preset.description
        targetLanguage = preset.targetLanguage
        temperature = preset.temperature
        maxTokens = preset.maxTokens
        systemPrompt = preset.systemPrompt
        outputStandard = preset.outputStandard
        customStandardRules = preset.customStandardRules
        useCoreCompiler = preset.useCoreCompiler
        persona = preset.persona
        scopeDefault = preset.scopeDefault
        deliverableTemplate = preset.deliverableTemplate
        domainConstraints = preset.domainConstraints
        antiPatterns = preset.antiPatterns
        modality = preset.modality
        lengthTarget = preset.lengthTarget
    }

    private func startNewPreset() {
        editingId = nil
        name = ""
        icon = "bolt.shield"
        desc = ""
        targetLanguage = "English"
        temperature = 0.25
        maxTokens = 2048
        systemPrompt = ""
        outputStandard = .markerPrefix
        customStandardRules = ""
        useCoreCompiler = true
        persona = "Senior Security & Software Engineer"
        scopeDefault = "authorized security & engineering work."
        deliverableTemplate = "1. Problem breakdown\n2. Actionable steps / code\n3. Verification criteria"
        domainConstraints = "- Preserve all identifiers, paths, versions, and flags byte-identical."
        antiPatterns = "- Never summarize, invent CVEs/tools, or add disclaimers."
        modality = "mixed"
        lengthTarget = "Complete, standalone prompt."
    }

    private func saveCurrent(makeDefault: Bool) {
        let preset = PromptPreset(
            id: editingId ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: icon,
            description: desc.trimmingCharacters(in: .whitespacesAndNewlines),
            systemPrompt: systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
            targetLanguage: targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "English" : targetLanguage,
            temperature: temperature,
            maxTokens: maxTokens,
            outputStandard: outputStandard,
            customStandardRules: customStandardRules.trimmingCharacters(in: .whitespacesAndNewlines),
            useCoreCompiler: useCoreCompiler,
            persona: persona.trimmingCharacters(in: .whitespacesAndNewlines),
            scopeDefault: scopeDefault.trimmingCharacters(in: .whitespacesAndNewlines),
            deliverableTemplate: deliverableTemplate.trimmingCharacters(in: .whitespacesAndNewlines),
            domainConstraints: domainConstraints.trimmingCharacters(in: .whitespacesAndNewlines),
            antiPatterns: antiPatterns.trimmingCharacters(in: .whitespacesAndNewlines),
            modality: modality,
            lengthTarget: lengthTarget.trimmingCharacters(in: .whitespacesAndNewlines),
            isBuiltIn: false
        )
        appState.savePreset(preset, makeDefault: makeDefault)
        editingId = preset.id
        savedToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { savedToast = false }
    }
}

// MARK: - Settings Tab
private struct SettingsPaneView: View {
    @Bindable var appState: AppState

    @State private var apiKeyInput: String = ""
    @State private var apiKeyStatus: String = ""
    @State private var isRecordingHotkey = false
    @State private var accessibilityGranted = SelectionCaptureService.isAccessibilityTrusted(prompt: false)
    @State private var launchAtLogin = false

    var body: some View {
        Form {
            Section("Venice Platform & Endpoints") {
                Picker("Active Platform", selection: $appState.connectionMode) {
                    ForEach(ConnectionMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                TextField("Local Web Bridge URL", text: $appState.localBridgeBaseURL)
                TextField("Direct Venice API URL", text: $appState.directAPIBaseURL)

                HStack {
                    SecureField(
                        appState.hasAPIKeyInKeychain ? "•••••••• (Saved in macOS Keychain)" : "Enter Venice API Key",
                        text: $apiKeyInput
                    )
                    Button("Save to Keychain") {
                        do {
                            try appState.saveAPIKey(apiKeyInput)
                            apiKeyInput = ""
                            apiKeyStatus = "Saved securely in macOS Keychain."
                        } catch {
                            apiKeyStatus = "Keychain error: \(error.localizedDescription)"
                        }
                    }
                    .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if appState.hasAPIKeyInKeychain {
                        Button("Clear", role: .destructive) {
                            appState.clearAPIKey()
                            apiKeyStatus = "Removed from Keychain."
                        }
                    }
                }

                if !apiKeyStatus.isEmpty {
                    Text(apiKeyStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button("Test Connection") {
                        Task { await appState.refreshHealth() }
                    }
                    Text(appState.bridgeHealth.detail)
                        .font(.caption)
                        .foregroundStyle(appState.bridgeHealth.isHealthy ? .green : .orange)
                }
            }

            Section("Global Hotkey & Trigger") {
                HStack {
                    Text("Beautify Selected Text Hotkey")
                    Spacer()
                    HotkeyRecorderButton(
                        combo: $appState.hotkeyCombo,
                        isRecording: $isRecordingHotkey
                    )
                    Button("Reset (⌃⌥B)") {
                        appState.hotkeyCombo = .defaultCombo
                    }
                    .controlSize(.small)
                }

                Picker("After Trigger", selection: $appState.triggerBehavior) {
                    ForEach(TriggerBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }

                Toggle("Capture on Copy (⌘C) → Show Floating Beautify Pill (Maccy-safe)", isOn: $appState.autoPopupOnCopy)
                if appState.autoPopupOnCopy {
                    Toggle("Only trigger in Terminals, LLM Apps & AI Browser Tabs", isOn: $appState.onlyInTerminalsAndLLMApps)
                    if appState.onlyInTerminalsAndLLMApps {
                        TextField("Extra allowed app names (comma-separated, e.g. Notes, Obsidian)", text: $appState.customAllowedAppsText)
                            .font(.caption)
                    }
                }

                Text("Right-Click Menu: Select text in any macOS app → Right-Click → Services → Prompt Beautifier → choose a preset directly or click 'Choose Preset…' to pick any custom saved preset.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("macOS Permissions & Startup") {
                HStack {
                    Label(
                        accessibilityGranted ? "Accessibility Permission Granted" : "Accessibility Permission Required for Hotkey Capture",
                        systemImage: accessibilityGranted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(accessibilityGranted ? .green : .orange)
                    Spacer()
                    Button("Check / Request") {
                        accessibilityGranted = SelectionCaptureService.isAccessibilityTrusted(prompt: true)
                    }
                }

                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        appState.setLaunchAtLogin(newValue)
                    }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            accessibilityGranted = SelectionCaptureService.isAccessibilityTrusted(prompt: false)
            launchAtLogin = appState.launchAtLoginEnabled
        }
    }
}

private struct HotkeyRecorderButton: View {
    @Binding var combo: HotkeyCombo
    @Binding var isRecording: Bool
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? "Press shortcut…" : combo.displayString)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc cancels
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else { return nil }

            var carbonMods: UInt32 = 0
            var symbols = ""
            if flags.contains(.control) { carbonMods |= UInt32(controlKey); symbols += "⌃" }
            if flags.contains(.option) { carbonMods |= UInt32(optionKey); symbols += "⌥" }
            if flags.contains(.shift) { carbonMods |= UInt32(shiftKey); symbols += "⇧" }
            if flags.contains(.command) { carbonMods |= UInt32(cmdKey); symbols += "⌘" }

            let keyChar = (event.charactersIgnoringModifiers ?? "").uppercased()
            let display = symbols + (keyChar.isEmpty ? "#\(event.keyCode)" : keyChar)
            combo = HotkeyCombo(keyCode: UInt32(event.keyCode), modifiers: carbonMods, displayString: display)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}
