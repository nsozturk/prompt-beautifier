import AppKit
import Foundation
import Observation
import PromptBeautifierCore
import ServiceManagement

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    // MARK: - Settings (persisted in UserDefaults)
    var connectionMode: ConnectionMode {
        didSet {
            UserDefaults.standard.set(connectionMode.rawValue, forKey: "connectionMode")
            Task { await refreshHealth() }
        }
    }

    var localBridgeBaseURL: String {
        didSet { UserDefaults.standard.set(localBridgeBaseURL, forKey: "localBridgeBaseURL") }
    }

    var directAPIBaseURL: String {
        didSet { UserDefaults.standard.set(directAPIBaseURL, forKey: "directAPIBaseURL") }
    }

    var selectedModelId: String {
        didSet { UserDefaults.standard.set(selectedModelId, forKey: "selectedModelId") }
    }

    var reasoningLevel: ReasoningLevel {
        didSet { UserDefaults.standard.set(reasoningLevel.rawValue, forKey: "reasoningLevel") }
    }

    var triggerBehavior: TriggerBehavior {
        didSet { UserDefaults.standard.set(triggerBehavior.rawValue, forKey: "triggerBehavior") }
    }

    var autoPopupOnCopy: Bool {
        didSet {
            UserDefaults.standard.set(autoPopupOnCopy, forKey: "autoPopupOnCopy")
            ClipboardWatcher.shared.setEnabled(autoPopupOnCopy)
        }
    }

    var onlyInTerminalsAndLLMApps: Bool {
        didSet {
            UserDefaults.standard.set(onlyInTerminalsAndLLMApps, forKey: "onlyInTerminalsAndLLMApps")
            ClipboardWatcher.shared.updateFilter(
                onlyInTerminalsAndLLMApps: onlyInTerminalsAndLLMApps,
                customAllowedKeywords: parsedCustomAllowedKeywords
            )
        }
    }

    var customAllowedAppsText: String {
        didSet {
            UserDefaults.standard.set(customAllowedAppsText, forKey: "customAllowedAppsText")
            ClipboardWatcher.shared.updateFilter(
                onlyInTerminalsAndLLMApps: onlyInTerminalsAndLLMApps,
                customAllowedKeywords: parsedCustomAllowedKeywords
            )
        }
    }

    private var parsedCustomAllowedKeywords: [String] {
        customAllowedAppsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    var defaultPresetId: UUID {
        didSet {
            UserDefaults.standard.set(defaultPresetId.uuidString, forKey: "defaultPresetId")
        }
    }

    var hotkeyCombo: HotkeyCombo {
        didSet {
            if let data = try? JSONEncoder().encode(hotkeyCombo) {
                UserDefaults.standard.set(data, forKey: "hotkeyCombo")
            }
            registerGlobalHotkey()
        }
    }

    // MARK: - Runtime State
    var presets: [PromptPreset] = []
    var history: [BeautifyRecord] = []
    var presetPassRates: [String: (passed: Int, rated: Int)] = [:]
    var historySearch: String = "" {
        didSet { reloadHistory() }
    }
    var selectedRecordId: UUID?

    var bridgeHealth = BridgeHealthStatus(isHealthy: false, detail: "Checking…")
    var availableModels: [VeniceModelOption] = VeniceModelOption.uncensoredTextModels
    var hasAPIKeyInKeychain: Bool = false

    // Active beautify job state (used by Floating HUD & Menu Bar)
    var isRunning: Bool = false
    var hudOriginalText: String = ""
    var hudBeautifiedText: String = ""
    var hudRawOutputText: String = ""
    var hudParsedOk: Bool = true
    var hudReasoningText: String = ""
    var hudErrorMessage: String?
    var hudSourceAppName: String = ""
    var hudSourceAppPID: pid_t = 0
    var hudActivePresetId: UUID?
    var hudLatencyMs: Int?
    var showPresetPickerInHUD: Bool = false

    // Studio compare state (optional second model run)
    var compareText: String = ""
    var compareReasoning: String = ""
    var compareModelId: String = ""
    var isComparing: Bool = false

    var activeBaseURL: String {
        connectionMode == .localBridge ? localBridgeBaseURL : directAPIBaseURL
    }

    var activePreset: PromptPreset {
        if let id = hudActivePresetId, let found = presets.first(where: { $0.id == id }) {
            return found
        }
        return presets.first(where: { $0.id == defaultPresetId }) ?? presets.first ?? PresetStore.defaultPresets[0]
    }

    var defaultPreset: PromptPreset {
        presets.first(where: { $0.id == defaultPresetId }) ?? presets.first ?? PresetStore.defaultPresets[0]
    }

    private let presetStore: PresetStore
    private let historyStore: HistoryStore?
    private let client = VeniceClient()
    private var currentTask: Task<Void, Never>?
    private var servicesProvider: ServicesProvider?

    var onOpenHUD: (() -> Void)?
    var onCloseHUD: (() -> Void)?
    var onOpenStudio: (() -> Void)?
    var onShowQuickPill: ((CGRect?) -> Void)?
    var onHideQuickPill: (() -> Void)?

    var pendingCopyContext: ClipboardCaptureContext?

    private init() {
        self.presetStore = PresetStore()
        self.historyStore = try? HistoryStore()

        let ud = UserDefaults.standard
        self.connectionMode = ud.string(forKey: "connectionMode").flatMap(ConnectionMode.init(rawValue:)) ?? .localBridge
        self.localBridgeBaseURL = ud.string(forKey: "localBridgeBaseURL") ?? ConnectionMode.localBridge.defaultBaseURL
        self.directAPIBaseURL = ud.string(forKey: "directAPIBaseURL") ?? ConnectionMode.directVeniceAPI.defaultBaseURL
        self.selectedModelId = ud.string(forKey: "selectedModelId") ?? VeniceModelOption.deepseekFlashUncensored.id
        self.reasoningLevel = ud.string(forKey: "reasoningLevel").flatMap(ReasoningLevel.init(rawValue:)) ?? .off
        self.triggerBehavior = ud.string(forKey: "triggerBehavior").flatMap(TriggerBehavior.init(rawValue:)) ?? .previewHUD
        self.autoPopupOnCopy = ud.object(forKey: "autoPopupOnCopy") == nil ? true : ud.bool(forKey: "autoPopupOnCopy")
        self.onlyInTerminalsAndLLMApps = ud.object(forKey: "onlyInTerminalsAndLLMApps") == nil ? true : ud.bool(forKey: "onlyInTerminalsAndLLMApps")
        self.customAllowedAppsText = ud.string(forKey: "customAllowedAppsText") ?? ""

        let loadedPresets = presetStore.all()
        self.presets = loadedPresets

        if let savedPresetStr = ud.string(forKey: "defaultPresetId"),
           let uuid = UUID(uuidString: savedPresetStr),
           loadedPresets.contains(where: { $0.id == uuid }) {
            self.defaultPresetId = uuid
        } else {
            self.defaultPresetId = loadedPresets.first?.id ?? PresetStore.defaultPresets[0].id
        }

        if let comboData = ud.data(forKey: "hotkeyCombo"),
           let decoded = try? JSONDecoder().decode(HotkeyCombo.self, from: comboData) {
            self.hotkeyCombo = decoded
        } else {
            self.hotkeyCombo = .defaultCombo
        }

        self.hasAPIKeyInKeychain = KeychainHelper.hasVeniceAPIKey()
        reloadHistory()
        Task { await refreshHealth() }
    }

    func bootstrapSystemHooks() {
        registerGlobalHotkey()
        let provider = ServicesProvider { [weak self] text, appName, pid, presetId, showPicker in
            guard let self else { return }
            self.handleIncomingSelection(
                text: text,
                sourceAppName: appName,
                sourceAppPID: pid,
                explicitPresetId: presetId,
                askPresetFirst: showPicker
            )
        }
        self.servicesProvider = provider
        NSApplication.shared.servicesProvider = provider
        NSUpdateDynamicServices()

        ClipboardWatcher.shared.start(
            enabled: autoPopupOnCopy,
            onlyInTerminalsAndLLMApps: onlyInTerminalsAndLLMApps,
            customAllowedKeywords: parsedCustomAllowedKeywords,
            onCopy: { [weak self] ctx in
                guard let self, !self.isRunning else { return }
                self.pendingCopyContext = ctx
                self.onShowQuickPill?(nil)
            }
        )
    }

    func triggerFromQuickPill(preset: PromptPreset, forceHUD: Bool) {
        let copyCtx = pendingCopyContext
        Task { @MainActor in
            var text = copyCtx?.text
            var appName = copyCtx?.sourceAppName ?? "Clipboard"
            var pid = copyCtx?.sourceAppPID ?? 0

            if text == nil || text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                if let captured = await SelectionCaptureService.captureSelectedText() {
                    text = captured.text
                    appName = captured.sourceAppName
                    pid = captured.sourceAppPID
                }
            }

            guard let finalInput = text, !finalInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.onHideQuickPill?()
                self.hudErrorMessage = "Could not read copied text."
                self.onOpenHUD?()
                return
            }

            self.hudSourceAppName = appName
            self.hudSourceAppPID = pid
            self.hudActivePresetId = preset.id

            if forceHUD {
                self.onHideQuickPill?()
                self.onOpenHUD?()
                self.runBeautify(inputText: finalInput, preset: preset, autoPasteWhenDone: false)
            } else {
                self.runBeautify(inputText: finalInput, preset: preset, autoPasteWhenDone: true)
            }
        }
    }

    func registerGlobalHotkey() {
        GlobalHotkeyManager.shared.register(combo: hotkeyCombo) { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                await self.triggerFromHotkey()
            }
        }
    }

    func refreshHealth() async {
        self.hasAPIKeyInKeychain = KeychainHelper.hasVeniceAPIKey()
        self.bridgeHealth = await client.checkHealth(baseURLString: activeBaseURL, mode: connectionMode)
    }

    // MARK: - Trigger Flows
    func triggerFromHotkey() async {
        if !SelectionCaptureService.isAccessibilityTrusted(prompt: true) {
            hudErrorMessage = "Accessibility permission required to capture selected text via hotkey. Grant permission in System Settings → Privacy & Security → Accessibility (or use Right-Click → Services)."
            hudOriginalText = ""
            hudBeautifiedText = ""
            onOpenHUD?()
            return
        }

        guard let selection = await SelectionCaptureService.captureSelectedText() else {
            hudErrorMessage = "No selected text detected. Highlight a prompt first, then press \(hotkeyCombo.displayString)."
            hudOriginalText = ""
            hudBeautifiedText = ""
            onOpenHUD?()
            return
        }

        handleIncomingSelection(
            text: selection.text,
            sourceAppName: selection.sourceAppName,
            sourceAppPID: selection.sourceAppPID,
            explicitPresetId: nil,
            askPresetFirst: false
        )
    }

    func handleIncomingSelection(
        text: String,
        sourceAppName: String,
        sourceAppPID: pid_t,
        explicitPresetId: UUID?,
        askPresetFirst: Bool
    ) {
        hudOriginalText = text
        hudSourceAppName = sourceAppName
        hudSourceAppPID = sourceAppPID
        hudErrorMessage = nil
        hudBeautifiedText = ""
        hudReasoningText = ""
        hudLatencyMs = nil

        if askPresetFirst {
            showPresetPickerInHUD = true
            hudActivePresetId = defaultPresetId
            onOpenHUD?()
            return
        }

        showPresetPickerInHUD = false
        let chosenPreset = explicitPresetId.flatMap { id in presets.first(where: { $0.id == id }) } ?? defaultPreset
        hudActivePresetId = chosenPreset.id

        if triggerBehavior == .previewHUD {
            onOpenHUD?()
        }
        runBeautify(inputText: text, preset: chosenPreset, autoPasteWhenDone: triggerBehavior == .directReplace)
    }

    func runBeautify(
        inputText: String,
        preset: PromptPreset? = nil,
        modelId: String? = nil,
        autoPasteWhenDone: Bool = false
    ) {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        currentTask?.cancel()
        let usedPreset = preset ?? activePreset
        let usedModel = modelId ?? selectedModelId
        let usedMode = connectionMode
        let usedBaseURL = activeBaseURL
        let usedReasoning = reasoningLevel
        let sourceApp = hudSourceAppName.isEmpty ? "Prompt Beautifier" : hudSourceAppName
        let targetPID = hudSourceAppPID

        showPresetPickerInHUD = false
        hudActivePresetId = usedPreset.id
        hudOriginalText = trimmed
        hudBeautifiedText = ""
        hudRawOutputText = ""
        hudParsedOk = true
        hudReasoningText = ""
        hudErrorMessage = nil
        hudLatencyMs = nil
        isRunning = true

        currentTask = Task {
            do {
                let result = try await client.streamBeautify(
                    inputText: trimmed,
                    modelId: usedModel,
                    preset: usedPreset,
                    baseURLString: usedBaseURL,
                    mode: usedMode,
                    reasoningLevel: usedReasoning
                ) { [weak self] update in
                    Task { @MainActor in
                        guard let self else { return }
                        self.hudBeautifiedText = update.text
                        self.hudReasoningText = update.reasoning
                    }
                }

                await MainActor.run {
                    self.hudBeautifiedText = result.finalText
                    self.hudRawOutputText = result.rawVisibleText
                    self.hudParsedOk = result.parsedOk
                    self.hudReasoningText = result.reasoningText ?? ""
                    self.hudLatencyMs = result.latencyMs
                    self.isRunning = false

                    let record = BeautifyRecord(
                        originalText: trimmed,
                        beautifiedText: result.finalText,
                        rawOutputText: result.rawVisibleText,
                        reasoningText: result.reasoningText,
                        modelId: usedModel,
                        platform: usedMode.shortName,
                        reasoningLevel: usedReasoning.rawValue,
                        presetName: usedPreset.name,
                        sourceAppName: sourceApp,
                        latencyMs: result.latencyMs,
                        parsedOk: result.parsedOk,
                        verdict: .unrated,
                        rawResponseJSON: result.rawEventsJSON
                    )
                    try? self.historyStore?.insert(record)
                    self.reloadHistory()
                    self.selectedRecordId = record.id
                }

                if autoPasteWhenDone {
                    await SelectionCaptureService.pasteBack(result.finalText, targetAppPID: targetPID)
                    await MainActor.run {
                        self.onHideQuickPill?()
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isRunning = false
                }
            } catch {
                await MainActor.run {
                    self.isRunning = false
                    self.hudErrorMessage = error.localizedDescription
                    if autoPasteWhenDone {
                        self.onOpenHUD?()
                    }
                }
            }
        }
    }

    func runComparison(inputText: String, preset: PromptPreset) {
        let otherModel = selectedModelId == VeniceModelOption.deepseekFlashUncensored.id
            ? VeniceModelOption.glm53Flash.id
            : VeniceModelOption.deepseekFlashUncensored.id

        compareModelId = otherModel
        compareText = ""
        compareReasoning = ""
        isComparing = true

        let usedMode = connectionMode
        let usedBaseURL = activeBaseURL
        let usedReasoning = reasoningLevel

        Task {
            do {
                let result = try await client.streamBeautify(
                    inputText: inputText,
                    modelId: otherModel,
                    preset: preset,
                    baseURLString: usedBaseURL,
                    mode: usedMode,
                    reasoningLevel: usedReasoning
                ) { [weak self] update in
                    Task { @MainActor in
                        self?.compareText = update.text
                        self?.compareReasoning = update.reasoning
                    }
                }
                await MainActor.run {
                    self.compareText = result.finalText
                    self.compareReasoning = result.reasoningText ?? ""
                    self.isComparing = false
                    let record = BeautifyRecord(
                        originalText: inputText,
                        beautifiedText: result.finalText,
                        reasoningText: result.reasoningText,
                        modelId: otherModel,
                        platform: usedMode.shortName,
                        reasoningLevel: usedReasoning.rawValue,
                        presetName: preset.name,
                        sourceAppName: "Studio Compare",
                        latencyMs: result.latencyMs,
                        rawResponseJSON: result.rawEventsJSON
                    )
                    try? self.historyStore?.insert(record)
                    self.reloadHistory()
                }
            } catch {
                await MainActor.run {
                    self.compareText = "Error: \(error.localizedDescription)"
                    self.isComparing = false
                }
            }
        }
    }

    func cancelCurrentRun() {
        currentTask?.cancel()
        isRunning = false
    }

    func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ClipboardWatcher.shared.markSelfWrite(text: text, suppressSeconds: 1.0)
    }

    func pasteHUDResultBack() {
        guard !hudBeautifiedText.isEmpty else { return }
        let text = hudBeautifiedText
        let pid = hudSourceAppPID
        onCloseHUD?()
        Task {
            await SelectionCaptureService.pasteBack(text, targetAppPID: pid)
        }
    }

    // MARK: - Presets CRUD
    func savePreset(_ preset: PromptPreset, makeDefault: Bool = false) {
        try? presetStore.upsert(preset)
        presets = presetStore.all()
        if makeDefault {
            defaultPresetId = preset.id
        }
    }

    func setDefaultPreset(_ preset: PromptPreset) {
        defaultPresetId = preset.id
    }

    func deletePreset(_ preset: PromptPreset) {
        try? presetStore.delete(id: preset.id)
        presets = presetStore.all()
        if !presets.contains(where: { $0.id == defaultPresetId }), let first = presets.first {
            defaultPresetId = first.id
        }
    }

    func resetPresetsToDefault() {
        try? presetStore.resetDefaults()
        presets = presetStore.all()
        if let first = presets.first {
            defaultPresetId = first.id
        }
    }

    // MARK: - History
    func reloadHistory() {
        history = (try? historyStore?.fetchRecent(limit: 200, search: historySearch)) ?? []
        presetPassRates = (try? historyStore?.presetPassRates()) ?? [:]
    }

    func setVerdict(recordId: UUID, verdict: RunVerdict) {
        try? historyStore?.updateVerdict(id: recordId, verdict: verdict)
        reloadHistory()
    }

    func passRateLabel(for presetName: String) -> String? {
        guard let stat = presetPassRates[presetName], stat.rated > 0 else { return nil }
        let pct = Int(round((Double(stat.passed) / Double(stat.rated)) * 100.0))
        return "\(pct)% (\(stat.passed)/\(stat.rated))"
    }

    func deleteRecord(_ record: BeautifyRecord) {
        try? historyStore?.delete(id: record.id)
        if selectedRecordId == record.id {
            selectedRecordId = nil
        }
        reloadHistory()
    }

    func clearHistory() {
        try? historyStore?.clearAll()
        selectedRecordId = nil
        reloadHistory()
    }

    // MARK: - API Key & Launch at Login
    func saveAPIKey(_ key: String) throws {
        try KeychainHelper.saveVeniceAPIKey(key)
        hasAPIKeyInKeychain = KeychainHelper.hasVeniceAPIKey()
        Task { await refreshHealth() }
    }

    func clearAPIKey() {
        KeychainHelper.deleteVeniceAPIKey()
        hasAPIKeyInKeychain = false
        Task { await refreshHealth() }
    }

    var launchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Ignored when running unbundled via `swift run`
        }
    }
}
