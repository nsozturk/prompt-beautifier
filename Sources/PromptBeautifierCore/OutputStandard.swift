import Foundation

public enum OutputStandard: String, Codable, CaseIterable, Sendable, Identifiable {
    case xmlTag = "xml_tag"
    case markerPrefix = "marker_prefix"
    case strictJSON = "strict_json"
    case markdownBlock = "markdown_block"
    case plainClean = "plain_clean"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .xmlTag: return "XML Tag (<final_prompt>) — Recommended"
        case .markerPrefix: return "Marker (FINAL_PROMPT:)"
        case .strictJSON: return "Strict JSON ({\"final_prompt\": ...})"
        case .markdownBlock: return "Markdown Block (```prompt)"
        case .plainClean: return "Plain Text (Auto-Clean)"
        }
    }

    public var shortName: String {
        switch self {
        case .xmlTag: return "XML Tag"
        case .markerPrefix: return "Marker"
        case .strictJSON: return "JSON"
        case .markdownBlock: return "Markdown"
        case .plainClean: return "Plain"
        }
    }

    public static let selectionHint =
        "Hint: Payload > ~400 chars or containing quotes/backticks → XML Tag. Short single-line → Strict JSON. Code/CLI → XML Tag or Marker. Avoid Plain for security presets."

    public var contractInstruction: String {
        switch self {
        case .xmlTag:
            return """
            CAPTURE
            Wrap the entire result in <final_prompt> and </final_prompt>. Nothing before, nothing after.
            The result must not itself contain the literal strings <final_prompt> or </final_prompt>.
            """
        case .markerPrefix:
            return """
            CAPTURE
            Output the final prompt only. Its first line is exactly: FINAL_PROMPT:
            Nothing before that line. Everything after it is the payload. If the payload itself
            contains the string FINAL_PROMPT:, it must not appear again as a standalone line.
            """
        case .strictJSON:
            return """
            CAPTURE
            Output one JSON object, nothing else: {"final_prompt":"..."}
            Escape newlines as \\n and double quotes as \\". No markdown fence.
            """
        case .markdownBlock:
            return """
            CAPTURE
            Return the final compiled prompt strictly inside a single fenced code block labeled `prompt`:
            ```prompt
            <final compiled prompt>
            ```
            Nothing outside the fence will be used.
            """
        case .plainClean:
            return """
            CAPTURE
            Return ONLY the final compiled prompt text. Do NOT include introductions (such as "Here is the prompt:"), explanations, surrounding quotation marks, or extra commentary.
            """
        }
    }
}

public struct ExtractionResult: Sendable, Equatable {
    public let text: String
    public let parsedOk: Bool

    public init(text: String, parsedOk: Bool) {
        self.text = text
        self.parsedOk = parsedOk
    }
}

public enum OutputStandardExtractor {
    public static func extract(
        from rawText: String,
        standard: OutputStandard,
        isStreaming: Bool = false
    ) -> String {
        extractWithStatus(from: rawText, standard: standard, isStreaming: isStreaming).text
    }

    public static func extractWithStatus(
        from rawText: String,
        standard: OutputStandard,
        isStreaming: Bool = false
    ) -> ExtractionResult {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ExtractionResult(text: "", parsedOk: false) }

        switch standard {
        case .xmlTag:
            if let extracted = extractXMLTag(trimmed, isStreaming: isStreaming) {
                return ExtractionResult(text: extracted, parsedOk: true)
            }
            if isStreaming {
                // Hold output until opening tag arrives (unless buffer already looks like raw fallback > 120 chars without '<')
                if trimmed.count < 120 || trimmed.contains("<") {
                    return ExtractionResult(text: "", parsedOk: false)
                }
            }
            return ExtractionResult(text: stripCommonPreamble(trimmed), parsedOk: false)

        case .markerPrefix:
            if let extracted = extractAfterMarkerLine(trimmed) {
                return ExtractionResult(text: extracted, parsedOk: true)
            }
            return ExtractionResult(text: stripCommonPreamble(trimmed), parsedOk: false)

        case .strictJSON:
            if let extracted = extractFromStrictJSON(trimmed, isStreaming: isStreaming) {
                return ExtractionResult(text: extracted, parsedOk: true)
            }
            return ExtractionResult(text: stripCommonPreamble(trimmed), parsedOk: false)

        case .markdownBlock:
            if let extracted = extractMarkdownFence(trimmed, allowUnclosed: isStreaming) {
                return ExtractionResult(text: extracted.trimmingCharacters(in: .whitespacesAndNewlines), parsedOk: true)
            }
            return ExtractionResult(text: stripCommonPreamble(trimmed), parsedOk: false)

        case .plainClean:
            return ExtractionResult(text: stripCommonPreamble(trimmed), parsedOk: true)
        }
    }

    private static func extractXMLTag(_ text: String, isStreaming: Bool) -> String? {
        let openTag = "<final_prompt>"
        let closeTag = "</final_prompt>"
        guard let startRange = text.range(of: openTag, options: [.caseInsensitive]) else { return nil }

        // Use the LAST closing tag so inner mentions won't prematurely truncate
        if let endRange = text.range(of: closeTag, options: [.caseInsensitive, .backwards], range: startRange.upperBound..<text.endIndex) {
            return String(text[startRange.upperBound..<endRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard isStreaming else { return nil }
        var partial = String(text[startRange.upperBound...])
        // Drop any trailing partial closing tag prefix like "<", "</", "</f", "</final_prompt"
        partial = dropTrailingPartialTag(partial, tag: closeTag)
        return partial.trimmingCharacters(in: .newlines)
    }

    private static func dropTrailingPartialTag(_ text: String, tag: String) -> String {
        let lowerText = text.lowercased()
        let lowerTag = tag.lowercased()
        let maxLen = min(lowerText.count, lowerTag.count - 1)
        if maxLen <= 0 { return text }
        for len in stride(from: maxLen, through: 1, by: -1) {
            let prefix = String(lowerTag.prefix(len))
            if lowerText.hasSuffix(prefix) {
                return String(text.dropLast(len))
            }
        }
        return text
    }

    private static func extractAfterMarkerLine(_ text: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
        for (idx, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.caseInsensitiveCompare("FINAL_PROMPT:") == .orderedSame {
                let tail = lines.dropFirst(idx + 1).joined(separator: "\n")
                return tail.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if t.uppercased().hasPrefix("FINAL_PROMPT:") {
                let firstPart = String(t.dropFirst("FINAL_PROMPT:".count)).trimmingCharacters(in: .whitespaces)
                let rest = lines.dropFirst(idx + 1).joined(separator: "\n")
                let combined = [firstPart, rest].filter { !$0.isEmpty }.joined(separator: "\n")
                return combined.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func extractFromStrictJSON(_ text: String, isStreaming: Bool) -> String? {
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            let candidate = String(text[start...end])
            if let data = candidate.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let prompt = (obj["final_prompt"] as? String) ?? (obj["prompt"] as? String) ?? (obj["rewritten_prompt"] as? String) {
                return prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if isStreaming, let keyRange = text.range(of: #""(?:final_prompt|prompt)"\s*:\s*""#, options: .regularExpression) {
            let remainder = String(text[keyRange.upperBound...])
            return decodePartialJSONString(remainder)
        }
        return nil
    }

    private static func decodePartialJSONString(_ partial: String) -> String {
        var out = ""
        var escaping = false
        for ch in partial {
            if escaping {
                switch ch {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "r": out.append("\r")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                default: out.append(ch)
                }
                escaping = false
                continue
            }
            if ch == "\\" {
                escaping = true
                continue
            }
            if ch == "\"" {
                break
            }
            out.append(ch)
        }
        return out
    }

    private static func extractMarkdownFence(_ text: String, allowUnclosed: Bool) -> String? {
        let patterns = ["```prompt", "```text", "```markdown", "```"]
        for open in patterns {
            guard let startRange = text.range(of: open, options: [.caseInsensitive]) else { continue }
            var contentStart = startRange.upperBound
            if let newline = text[contentStart...].firstIndex(of: "\n") {
                contentStart = text.index(after: newline)
            }
            if let closeRange = text.range(of: "```", range: contentStart..<text.endIndex) {
                return String(text[contentStart..<closeRange.lowerBound])
            }
            if allowUnclosed {
                return String(text[contentStart...])
            }
        }
        return nil
    }

    public static func stripCommonPreamble(_ text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.hasPrefix("```"), cleaned.hasSuffix("```") {
            if let firstNL = cleaned.firstIndex(of: "\n") {
                let innerStart = cleaned.index(after: firstNL)
                let innerEnd = cleaned.index(cleaned.endIndex, offsetBy: -3)
                if innerStart < innerEnd {
                    cleaned = String(cleaned[innerStart..<innerEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        let lines = cleaned.components(separatedBy: .newlines)
        if lines.count >= 2 {
            let first = lines[0].trimmingCharacters(in: .whitespaces).lowercased()
            let preambleHints = [
                "here is", "here's", "sure", "certainly", "rewritten prompt",
                "improved prompt", "beautified prompt", "final prompt", "english prompt",
                "işte", "düzenlenmiş prompt", "çevrilmiş prompt", "prompt:"
            ]
            if first.hasSuffix(":"), first.count < 110, preambleHints.contains(where: { first.contains($0) }) {
                cleaned = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if cleaned.count >= 2, cleaned.hasPrefix("\""), cleaned.hasSuffix("\"") {
            let inner = String(cleaned.dropFirst().dropLast())
            if !inner.contains("\"") {
                cleaned = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        return cleaned
    }
}
