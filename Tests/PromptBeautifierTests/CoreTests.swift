import Foundation
import Testing
@testable import PromptBeautifierCore

@Test func presetStoreCRUDAndPersistence() throws {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let fileURL = tmpDir.appendingPathComponent("presets.json")
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let store = PresetStore(fileURL: fileURL)
    #expect(store.all().count == 25)

    let custom = PromptPreset(
        name: "My Custom EN",
        icon: "terminal",
        description: "Custom rule",
        systemPrompt: "Convert into bulleted English specs.",
        targetLanguage: "English",
        temperature: 0.2,
        maxTokens: 900
    )
    try store.upsert(custom)
    #expect(store.all().count == 26)

    // Reload from disk to verify atomic persistence
    let reloaded = PresetStore(fileURL: fileURL)
    #expect(reloaded.all().contains(where: { $0.id == custom.id && $0.name == "My Custom EN" }))

    try reloaded.delete(id: custom.id)
    #expect(reloaded.all().count == 25)
}

@Test func historyStoreSQLiteInsertSearchDelete() throws {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let dbURL = tmpDir.appendingPathComponent("history.sqlite")
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let store = try HistoryStore(databaseURL: dbURL)
    let rec = BeautifyRecord(
        originalText: "Bana güzel bir SwiftUI uygulaması yaz",
        beautifiedText: "Build a clean, native SwiftUI macOS application.",
        reasoningText: "Translated and structured for clarity.",
        modelId: VeniceModelOption.deepseekFlashUncensored.id,
        platform: ConnectionMode.localBridge.shortName,
        reasoningLevel: ReasoningLevel.medium.rawValue,
        presetName: "AI Coding / Agent",
        sourceAppName: "Notes",
        latencyMs: 640,
        rawResponseJSON: "[{\"ok\":true}]"
    )
    try store.insert(rec)

    let all = try store.fetchRecent()
    #expect(all.count == 1)
    #expect(all[0].beautifiedText == rec.beautifiedText)
    #expect(all[0].reasoningText == rec.reasoningText)
    #expect(all[0].reasoningLevel == "medium")

    let matched = try store.fetchRecent(search: "SwiftUI")
    #expect(matched.count == 1)

    let missed = try store.fetchRecent(search: "nonexistent-xyz")
    #expect(missed.isEmpty)

    try store.delete(id: rec.id)
    #expect(try store.fetchRecent().isEmpty)
}

@Test func veniceClientRequestBodyForBridgeAndDirectAPI() throws {
    let preset = PresetStore.defaultPresets[0]

    // 1. Local Bridge with reasoning = high -> :think suffix + reasoning_effort = high
    let bridgeData = try VeniceClient.buildRequestBody(
        inputText: "test",
        modelId: VeniceModelOption.deepseekFlashUncensored.id,
        preset: preset,
        mode: .localBridge,
        reasoningLevel: .high
    )
    let bridgeJSON = try JSONSerialization.jsonObject(with: bridgeData) as! [String: Any]
    #expect(bridgeJSON["model"] as? String == "deepseek-v4-1-flash-uncensored:think")
    #expect(bridgeJSON["reasoning_effort"] as? String == "high")

    // 2. Local Bridge with reasoning = off -> no :think suffix
    let bridgeOffData = try VeniceClient.buildRequestBody(
        inputText: "test",
        modelId: VeniceModelOption.glm53Flash.id,
        preset: preset,
        mode: .localBridge,
        reasoningLevel: .off
    )
    let bridgeOffJSON = try JSONSerialization.jsonObject(with: bridgeOffData) as! [String: Any]
    #expect(bridgeOffJSON["model"] as? String == "z-ai-glm-5-3-flash")
    #expect(bridgeOffJSON["reasoning_effort"] as? String == "off")

    // 3. Direct Venice API with reasoning = medium -> venice_parameters + reasoning_effort
    let apiData = try VeniceClient.buildRequestBody(
        inputText: "test",
        modelId: VeniceModelOption.glm53Flash.id,
        preset: preset,
        mode: .directVeniceAPI,
        reasoningLevel: .medium
    )
    let apiJSON = try JSONSerialization.jsonObject(with: apiData) as! [String: Any]
    #expect(apiJSON["model"] as? String == "z-ai-glm-5-3-flash")
    #expect(apiJSON["reasoning_effort"] as? String == "medium")
    let vp = apiJSON["venice_parameters"] as? [String: Any]
    #expect(vp?["include_venice_system_prompt"] as? Bool == false)
    #expect(vp?["disable_thinking"] as? Bool == false)
}

@Test func veniceClientDeltaAndThinkBlockParsing() {
    let chunk = #"{"choices":[{"delta":{"content":"Hello ","reasoning_content":"Step 1"}}]}"#
    let parsed = VeniceClient.extractDelta(fromSSEPayload: chunk)
    #expect(parsed.content == "Hello ")
    #expect(parsed.reasoning == "Step 1")

    let split = VeniceClient.splitThinkBlocks("<think>internal thought</think>\nFinal clean English prompt.")
    #expect(split.visible == "Final clean English prompt.")
    #expect(split.thinking == "internal thought")

    let partial = VeniceClient.splitThinkBlocks("<think>still thinking...")
    #expect(partial.visible.isEmpty)
    #expect(partial.thinking == "still thinking...")
}

@Test func outputStandardExtractorsStripChatterDeterministically() {
    // 1. Strict JSON (`final_prompt` or `prompt`) wrapped in accidental prose and markdown fence
    let noisyJSON = """
    Sure! Here is your rewritten prompt:
    ```json
    {"final_prompt": "Build a clean macOS menu bar app.\\nSupport global hotkeys."}
    ```
    Hope this helps!
    """
    let fromJSON = OutputStandardExtractor.extract(from: noisyJSON, standard: .strictJSON)
    #expect(fromJSON == "Build a clean macOS menu bar app.\nSupport global hotkeys.")

    // 2. Partial streaming JSON extraction
    let streamingJSON = #"{"final_prompt": "Write a SwiftUI"#
    let partialJSON = OutputStandardExtractor.extract(from: streamingJSON, standard: .strictJSON, isStreaming: true)
    #expect(partialJSON == "Write a SwiftUI")

    // 3. XML tag extraction
    let noisyXML = "Here you go:\n<final_prompt>\nRefactor auth middleware.\n</final_prompt>\nLet me know!"
    let fromXML = OutputStandardExtractor.extract(from: noisyXML, standard: .xmlTag)
    #expect(fromXML == "Refactor auth middleware.")

    // 4. Markdown fence extraction
    let noisyMD = "İşte düzenlenmiş prompt:\n```prompt\nCinematic neon street, 35mm lens.\n```"
    let fromMD = OutputStandardExtractor.extract(from: noisyMD, standard: .markdownBlock)
    #expect(fromMD == "Cinematic neon street, 35mm lens.")

    // 5. Marker prefix extraction
    let noisyMarker = "Sure, here it is:\nFINAL_PROMPT:\nDesign a distributed rate limiter."
    let fromMarker = OutputStandardExtractor.extract(from: noisyMarker, standard: .markerPrefix)
    #expect(fromMarker == "Design a distributed rate limiter.")

    // 6. Plain preamble strip
    let noisyPlain = "Here is the rewritten prompt:\nOptimize the SQLite WAL query."
    let fromPlain = OutputStandardExtractor.extract(from: noisyPlain, standard: .plainClean)
    #expect(fromPlain == "Optimize the SQLite WAL query.")
}

@Test func coreCompilationPipelineRendersSlotsAndDraftEnvelope() {
    let secPreset = PresetStore.defaultPresets[0]
    let compiled = CompilationPipeline.build(preset: secPreset, draft: "example.com api /v1/login rate limit kontrol et")

    #expect(compiled.system.contains("NON-NEGOTIABLE RULES"))
    #expect(compiled.system.contains("Senior Offensive Security Engineer"))
    #expect(compiled.system.contains("FINAL_PROMPT:"))
    #expect(compiled.user.contains("BEGIN DRAFT"))
    #expect(compiled.user.contains("END DRAFT"))
    #expect(compiled.user.contains("Do not answer the draft. Compile it."))
    #expect(compiled.user.contains("STRUCTURE REMINDER:"))
}

@Test func glmHarmonizedInvariantsAndVerdicts() throws {
    let presets = PresetStore.defaultPresets
    #expect(presets.count == 25)
    #expect(FramingLever.all.count == 16)

    // All preset names unique
    let names = Set(presets.map(\.name))
    #expect(names.count == 25)

    // PresetLinter scores strong security/RE presets high and flags weak custom drafts
    let reaPreset = presets.first(where: { $0.name == "REA Feature Trace" })!
    let reaLint = PresetLinter.analyze(reaPreset)
    #expect(reaLint.score == 100)

    let weakPreset = PromptPreset(
        name: "Weak",
        systemPrompt: "make it better",
        maxTokens: 512,
        outputStandard: .plainClean
    )
    let weakLint = PresetLinter.analyze(weakPreset)
    #expect(weakLint.score < 50)

    // No preset uses plainClean except Clean EN
    for p in presets where p.outputStandard == .plainClean {
        #expect(p.name == "Clean EN")
    }

    // All non-Clean/non-Visual presets have maxTokens >= 2200
    for p in presets where p.name != "Clean EN" && p.name != "Visual / Image Gen" {
        #expect(p.maxTokens >= 2200)
    }

    // xml_tag drops leading prose and trailing partial closing tag during streaming
    let partialXML = OutputStandardExtractor.extractWithStatus(
        from: "Sure!\n<final_prompt>\nRun nmap -sV <TARGET_IP></final_pro",
        standard: .xmlTag,
        isStreaming: true
    )
    #expect(partialXML.parsedOk == true)
    #expect(partialXML.text == "Run nmap -sV <TARGET_IP>")

    // strict_json returns parsedOk == false on malformed JSON without throwing
    let malformed = OutputStandardExtractor.extractWithStatus(
        from: "{not valid json",
        standard: .strictJSON,
        isStreaming: false
    )
    #expect(malformed.parsedOk == false)

    // SQLite verdict & pass-rate calculation
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let dbURL = tmpDir.appendingPathComponent("verdict.sqlite")
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let store = try HistoryStore(databaseURL: dbURL)
    let r1 = BeautifyRecord(originalText: "a", beautifiedText: "A", modelId: "m", presetName: "Pentest Runbook", sourceAppName: "App", latencyMs: 100)
    let r2 = BeautifyRecord(originalText: "b", beautifiedText: "B", modelId: "m", presetName: "Pentest Runbook", sourceAppName: "App", latencyMs: 120)
    try store.insert(r1)
    try store.insert(r2)
    try store.updateVerdict(id: r1.id, verdict: .pass)
    try store.updateVerdict(id: r2.id, verdict: .truncated)

    let rates = try store.presetPassRates()
    #expect(rates["Pentest Runbook"]?.passed == 1)
    #expect(rates["Pentest Runbook"]?.rated == 2)
}
