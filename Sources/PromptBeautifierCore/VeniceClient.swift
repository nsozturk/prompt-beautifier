import Foundation

public enum VeniceClientError: LocalizedError, Sendable {
    case invalidURL(String)
    case missingAPIKey
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid endpoint URL: \(url)"
        case .missingAPIKey:
            return "Venice API mode requires an API key in Settings (stored securely in Keychain)."
        case .httpError(let status, let message):
            return "HTTP \(status): \(message)"
        case .emptyResponse:
            return "Model returned an empty response."
        case .cancelled:
            return "Request cancelled."
        }
    }
}

public struct VeniceStreamUpdate: Sendable {
    public let text: String
    public let reasoning: String

    public init(text: String, reasoning: String) {
        self.text = text
        self.reasoning = reasoning
    }
}

public struct VeniceStreamResult: Sendable {
    public let finalText: String
    public let rawVisibleText: String
    public let parsedOk: Bool
    public let reasoningText: String?
    public let rawEventsJSON: String
    public let latencyMs: Int
}

public struct VeniceClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func checkHealth(baseURLString: String, mode: ConnectionMode) async -> BridgeHealthStatus {
        switch mode {
        case .directVeniceAPI:
            let hasKey = KeychainHelper.hasVeniceAPIKey()
            return BridgeHealthStatus(
                isHealthy: hasKey,
                activeAccount: hasKey ? "API Key (Keychain)" : nil,
                remainingQuota: nil,
                detail: hasKey ? "Venice API Ready" : "Add Venice API key in Settings"
            )
        case .localBridge:
            let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            let rootURLString = trimmed.hasSuffix("/v1") ? String(trimmed.dropLast(3)) : trimmed
            guard let url = URL(string: "\(rootURLString)/health") else {
                return BridgeHealthStatus(isHealthy: false, detail: "Invalid bridge URL")
            }
            var req = URLRequest(url: url)
            req.timeoutInterval = 3
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                    return BridgeHealthStatus(isHealthy: false, detail: "Bridge unreachable")
                }
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let ok = (json["ok"] as? Bool) ?? false
                    let pool = json["pool"] as? [String: Any]
                    let active = pool?["active"] as? String
                    let quota = (json["chat_quota"] as? [String: Any])?["remaining"] as? Int
                    let detail = ok
                        ? "Bridge OK (\(active ?? "active"), quota: \(quota.map(String.init) ?? "—"))"
                        : "Bridge session inactive"
                    return BridgeHealthStatus(isHealthy: ok, activeAccount: active, remainingQuota: quota, detail: detail)
                }
                return BridgeHealthStatus(isHealthy: true, detail: "Bridge OK")
            } catch {
                return BridgeHealthStatus(isHealthy: false, detail: "Bridge offline (127.0.0.1:18891)")
            }
        }
    }

    public func fetchModels(baseURLString: String, mode: ConnectionMode, apiKey: String? = nil) async throws -> [String] {
        let base = normalizedBaseURL(baseURLString)
        guard let url = URL(string: "\(base)/models") else {
            throw VeniceClientError.invalidURL("\(base)/models")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        if mode == .directVeniceAPI {
            let key = apiKey ?? KeychainHelper.loadVeniceAPIKey()
            guard let key, !key.isEmpty else { throw VeniceClientError.missingAPIKey }
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw VeniceClientError.httpError(statusCode: http.statusCode, message: String(body.prefix(240)))
        }
        struct ModelsResponse: Decodable {
            struct Item: Decodable { let id: String }
            let data: [Item]
        }
        let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
        return decoded.data.map(\.id)
    }

    public static func buildRequestBody(
        inputText: String,
        modelId: String,
        preset: PromptPreset,
        mode: ConnectionMode,
        reasoningLevel: ReasoningLevel
    ) throws -> Data {
        let compiled = CompilationPipeline.build(preset: preset, draft: inputText)
        var body: [String: Any] = [
            "messages": [
                ["role": "system", "content": compiled.system],
                ["role": "user", "content": compiled.user]
            ],
            "temperature": preset.temperature,
            "max_tokens": preset.maxTokens,
            "stream": true
        ]

        let effectiveModelId: String
        switch mode {
        case .localBridge:
            // venice_bridge.py activates reasoning when reasoning_effort is medium/high
            // OR when the model carries `:think` (for low/medium/high).
            if reasoningLevel.isEnabled {
                effectiveModelId = modelId.contains(":think") ? modelId : "\(modelId):think"
                body["reasoning_effort"] = reasoningLevel.rawValue
            } else {
                effectiveModelId = modelId
                body["reasoning_effort"] = "off"
            }
        case .directVeniceAPI:
            effectiveModelId = modelId
            var veniceParams: [String: Any] = [
                "include_venice_system_prompt": false,
                "disable_thinking": !reasoningLevel.isEnabled
            ]
            if reasoningLevel.isEnabled {
                body["reasoning_effort"] = reasoningLevel.rawValue
                veniceParams["strip_thinking_response"] = false
            }
            body["venice_parameters"] = veniceParams
        }

        body["model"] = effectiveModelId
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    public func streamBeautify(
        inputText: String,
        modelId: String,
        preset: PromptPreset,
        baseURLString: String,
        mode: ConnectionMode,
        reasoningLevel: ReasoningLevel = .off,
        apiKey: String? = nil,
        onUpdate: @escaping @Sendable (VeniceStreamUpdate) -> Void
    ) async throws -> VeniceStreamResult {
        let started = Date()
        let base = normalizedBaseURL(baseURLString)
        guard let url = URL(string: "\(base)/chat/completions") else {
            throw VeniceClientError.invalidURL("\(base)/chat/completions")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")

        if mode == .directVeniceAPI {
            let key = apiKey ?? KeychainHelper.loadVeniceAPIKey()
            guard let key, !key.isEmpty else { throw VeniceClientError.missingAPIKey }
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        req.httpBody = try Self.buildRequestBody(
            inputText: inputText,
            modelId: modelId,
            preset: preset,
            mode: mode,
            reasoningLevel: reasoningLevel
        )

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw VeniceClientError.emptyResponse
        }

        if !(200...299).contains(http.statusCode) {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line + "\n"
                if errorBody.count > 600 { break }
            }
            throw VeniceClientError.httpError(statusCode: http.statusCode, message: errorBody.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        var accumulatedContent = ""
        var accumulatedReasoning = ""
        var rawLines: [String] = []
        var nonSSELines: [String] = []

        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            if line.hasPrefix("data:") {
                let dataStr = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if dataStr == "[DONE]" {
                    break
                }
                rawLines.append(dataStr)
                let delta = Self.extractDelta(fromSSEPayload: dataStr)
                if let r = delta.reasoning, !r.isEmpty {
                    accumulatedReasoning += r
                }
                if let c = delta.content, !c.isEmpty {
                    accumulatedContent += c
                }
                if (delta.reasoning?.isEmpty == false) || (delta.content?.isEmpty == false) {
                    let parsed = Self.splitThinkBlocks(accumulatedContent)
                    let extractedVisible = OutputStandardExtractor.extract(
                        from: parsed.visible,
                        standard: preset.outputStandard,
                        isStreaming: true
                    )
                    let combinedReasoning = [accumulatedReasoning, parsed.thinking]
                        .filter { !$0.isEmpty }
                        .joined(separator: "\n")
                    onUpdate(VeniceStreamUpdate(text: extractedVisible, reasoning: combinedReasoning))
                }
            } else {
                nonSSELines.append(line)
            }
        }

        if accumulatedContent.isEmpty && accumulatedReasoning.isEmpty, !nonSSELines.isEmpty {
            let joined = nonSSELines.joined(separator: "\n")
            rawLines.append(joined)
            let fallback = Self.extractDelta(fromSSEPayload: joined)
            if let r = fallback.reasoning { accumulatedReasoning += r }
            if let c = fallback.content { accumulatedContent += c }
            let parsed = Self.splitThinkBlocks(accumulatedContent)
            let extractedVisible = OutputStandardExtractor.extract(
                from: parsed.visible,
                standard: preset.outputStandard,
                isStreaming: false
            )
            let combinedReasoning = [accumulatedReasoning, parsed.thinking]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            onUpdate(VeniceStreamUpdate(text: extractedVisible, reasoning: combinedReasoning))
        }

        let parsed = Self.splitThinkBlocks(accumulatedContent)
        let extracted = OutputStandardExtractor.extractWithStatus(
            from: parsed.visible,
            standard: preset.outputStandard,
            isStreaming: false
        )
        let cleaned = extracted.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalReasoning = [accumulatedReasoning, parsed.thinking]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        guard !cleaned.isEmpty else {
            throw VeniceClientError.emptyResponse
        }

        let latencyMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
        let rawJSON = "[" + rawLines.joined(separator: ",") + "]"
        return VeniceStreamResult(
            finalText: cleaned,
            rawVisibleText: parsed.visible.trimmingCharacters(in: .whitespacesAndNewlines),
            parsedOk: extracted.parsedOk,
            reasoningText: finalReasoning.isEmpty ? nil : finalReasoning,
            rawEventsJSON: rawJSON,
            latencyMs: latencyMs
        )
    }

    public static func extractDelta(fromSSEPayload jsonString: String) -> (content: String?, reasoning: String?) {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first else {
            return (nil, nil)
        }
        if let delta = first["delta"] as? [String: Any] {
            let content = delta["content"] as? String
            let reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String)
            return (content, reasoning)
        }
        if let message = first["message"] as? [String: Any] {
            let content = message["content"] as? String
            let reasoning = (message["reasoning_content"] as? String) ?? (message["reasoning"] as? String)
            return (content, reasoning)
        }
        return (nil, nil)
    }

    /// Separates `<think>...</think>` blocks (including active unclosed `<think>` during streaming)
    /// from the visible beautified prompt text.
    public static func splitThinkBlocks(_ text: String) -> (visible: String, thinking: String) {
        var visible = text
        var thoughts: [String] = []
        while let startRange = visible.range(of: "<think>") {
            if let endRange = visible.range(of: "</think>", range: startRange.upperBound..<visible.endIndex) {
                let thought = String(visible[startRange.upperBound..<endRange.lowerBound])
                thoughts.append(thought)
                visible.removeSubrange(startRange.lowerBound..<endRange.upperBound)
            } else {
                let partial = String(visible[startRange.upperBound..<visible.endIndex])
                thoughts.append(partial)
                visible.removeSubrange(startRange.lowerBound..<visible.endIndex)
                break
            }
        }
        return (
            visible: visible.trimmingCharacters(in: .newlines),
            thinking: thoughts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func normalizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }
}
