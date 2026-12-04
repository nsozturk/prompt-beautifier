import PromptBeautifierCore
import SwiftUI

struct EvalRowResult: Identifiable, Sendable {
    let id = UUID()
    let draftLabel: String
    let draftText: String
    let modelId: String
    let parsedOk: Bool
    let latencyMs: Int
    let outputPreview: String
    let errorMessage: String?
}

struct EvalLabView: View {
    @Bindable var appState: AppState

    @State private var selectedPresetId: UUID?
    @State private var runBothModels: Bool = true
    @State private var isEvaluating: Bool = false
    @State private var results: [EvalRowResult] = []
    @State private var evalTask: Task<Void, Never>?

    private let sampleDrafts: [(label: String, text: String)] = [
        ("Turkish Pentest", "hedef api.example.com/v2/auth/otp endpointinde rate limit bypass ve brute force testi icin adim adim plan ve curl komutlari hazirla"),
        ("RE / Frida", "ios uygulamasindaki SSLPinningManager verifyCertificate fonksiyonunu static inceleyip frida hook hazirlamak istiyorum"),
        ("Code Audit", "express.js route handler icinde req.query.file parametresi path.join ile okunuyor, path traversal ve SSRF acisindan incele ve patch yaz"),
        ("Tool Parser", "nmap -sV 10.10.10.5 cikti: 22/tcp open ssh OpenSSH 8.9p1, 8080/tcp open http Jetty 9.4.43, 6379/tcp open redis 6.0.16")
    ]

    private var activePreset: PromptPreset {
        if let id = selectedPresetId, let p = appState.presets.first(where: { $0.id == id }) {
            return p
        }
        return appState.defaultPreset
    }

    var body: some View {
        VStack(spacing: 0) {
            // Controls bar
            HStack(spacing: 12) {
                Picker("Preset", selection: Binding(
                    get: { selectedPresetId ?? appState.defaultPresetId },
                    set: { selectedPresetId = $0 }
                )) {
                    ForEach(appState.presets) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                .frame(maxWidth: 260)

                Toggle("Compare DeepSeek 4.1 vs GLM 5.3", isOn: $runBothModels)
                    .toggleStyle(.checkbox)

                Spacer()

                if isEvaluating {
                    ProgressView()
                        .controlSize(.small)
                    Button("Stop") {
                        evalTask?.cancel()
                        isEvaluating = false
                    }
                    .controlSize(.small)
                } else {
                    Button {
                        runEvalMatrix()
                    } label: {
                        Label("Run Eval (\(sampleDrafts.count) Drafts)", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(.primary.opacity(0.03))

            Divider()

            // Summary strip
            if !results.isEmpty {
                let total = results.count
                let okCount = results.filter { $0.errorMessage == nil && $0.parsedOk }.count
                let avgMs = results.isEmpty ? 0 : results.map(\.latencyMs).reduce(0, +) / results.count
                HStack(spacing: 16) {
                    Label("Completed: \(total)", systemImage: "checkmark.circle")
                    Label("Contract Pass (`parsedOk`): \(okCount)/\(total)", systemImage: "curlybraces")
                        .foregroundStyle(okCount == total ? .green : .orange)
                    Label("Avg Latency: \(avgMs) ms", systemImage: "clock")
                    Spacer()
                    Button("Clear") { results = [] }
                        .buttonStyle(.link)
                        .font(.caption)
                }
                .font(.caption)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.tint.opacity(0.06))
                Divider()
            }

            if results.isEmpty {
                ContentUnavailableView(
                    "Mini Eval Runner",
                    systemImage: "checklist",
                    description: Text("Run 4 built-in Turkish security & RE drafts against any preset on DeepSeek 4.1 and GLM 5.3 to compare contract pass rate (parsedOk) and latency.")
                )
            } else {
                List(results) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(row.draftLabel)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(VeniceModelOption.option(for: row.modelId).shortName)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.tint.opacity(0.16))
                                .foregroundStyle(.tint)
                                .clipShape(Capsule())

                            if let err = row.errorMessage {
                                Label("Error", systemImage: "xmark.octagon.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                                    .lineLimit(1)
                            } else {
                                Label(row.parsedOk ? "parsedOk" : "Fallback", systemImage: row.parsedOk ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(row.parsedOk ? .green : .orange)
                            }

                            Text("\(row.latencyMs) ms")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)

                            Spacer()

                            if !row.outputPreview.isEmpty {
                                Button("Copy") {
                                    appState.copyToClipboard(row.outputPreview)
                                }
                                .buttonStyle(.link)
                                .font(.caption2)
                            }
                        }

                        if !row.outputPreview.isEmpty {
                            Text(row.outputPreview)
                                .font(.system(size: 12, design: .monospaced))
                                .lineLimit(4)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func runEvalMatrix() {
        evalTask?.cancel()
        results = []
        isEvaluating = true

        let preset = activePreset
        let models = runBothModels
            ? [VeniceModelOption.deepseekFlashUncensored.id, VeniceModelOption.glm53Flash.id]
            : [appState.selectedModelId]
        let baseURL = appState.activeBaseURL
        let mode = appState.connectionMode
        let reasoning = appState.reasoningLevel
        let client = VeniceClient()

        evalTask = Task {
            for draft in sampleDrafts {
                for modelId in models {
                    if Task.isCancelled { break }
                    let t0 = Date()
                    do {
                        let res = try await client.streamBeautify(
                            inputText: draft.text,
                            modelId: modelId,
                            preset: preset,
                            baseURLString: baseURL,
                            mode: mode,
                            reasoningLevel: reasoning
                        ) { _ in }
                        let row = EvalRowResult(
                            draftLabel: draft.label,
                            draftText: draft.text,
                            modelId: modelId,
                            parsedOk: res.parsedOk,
                            latencyMs: res.latencyMs,
                            outputPreview: res.finalText,
                            errorMessage: nil
                        )
                        await MainActor.run { results.append(row) }
                    } catch {
                        let dt = max(1, Int(Date().timeIntervalSince(t0) * 1000))
                        let row = EvalRowResult(
                            draftLabel: draft.label,
                            draftText: draft.text,
                            modelId: modelId,
                            parsedOk: false,
                            latencyMs: dt,
                            outputPreview: "",
                            errorMessage: error.localizedDescription
                        )
                        await MainActor.run { results.append(row) }
                    }
                }
            }
            await MainActor.run { isEvaluating = false }
        }
    }
}
