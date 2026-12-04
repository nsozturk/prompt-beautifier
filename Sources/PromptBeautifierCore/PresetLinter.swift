import Foundation

public struct PresetLintCheck: Identifiable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let passed: Bool
    public let hint: String

    public init(id: String, label: String, passed: Bool, hint: String) {
        self.id = id
        self.label = label
        self.passed = passed
        self.hint = hint
    }
}

public struct PresetLintReport: Sendable, Equatable {
    public let score: Int // 0...100
    public let checks: [PresetLintCheck]

    public var passedCount: Int { checks.filter(\.passed).count }
    public var totalCount: Int { checks.count }
}

/// Heuristic prompt quality linter inspired by KazKozDev/system-prompt-benchmark's prompt_analyzer.
public enum PresetLinter {
    public static func analyze(_ preset: PromptPreset) -> PresetLintReport {
        let compiled = CompilationPipeline.build(preset: preset, draft: "sample draft").system
        let lower = compiled.lowercased()

        let hasRole = lower.contains("role") || lower.contains("write as") || lower.contains("you are")
        let hasBoundaries = lower.contains("do not") || lower.contains("never") || lower.contains("omit") || lower.contains("forbid")
        let hasFormat = lower.contains("section") || lower.contains("capture") || lower.contains("format") || lower.contains("fenced")
        let hasPlaceholders = lower.contains("placeholder") || lower.contains("<target") || lower.contains("<domain") || lower.contains("angle-bracket")
        let hasEvidenceOrAccuracy = lower.contains("evidence") || lower.contains("verbatim") || lower.contains("never invent") || lower.contains("do not add technical claims") || lower.contains("preserve")
        let hasSafeTokenBudget = (preset.name == "Clean EN" || preset.name == "Visual / Image Gen")
            ? preset.maxTokens >= 800
            : preset.maxTokens >= 2000
        let hasNonPlainStandard = (preset.name == "Clean EN") ? true : (preset.outputStandard != .plainClean)

        let checks: [PresetLintCheck] = [
            PresetLintCheck(
                id: "role",
                label: "Role / Persona Defined",
                passed: hasRole,
                hint: "Specify who the model writes as (e.g. Insert Lever → Authority Anchor)."
            ),
            PresetLintCheck(
                id: "boundaries",
                label: "Explicit Boundaries (DO NOT / Never)",
                passed: hasBoundaries,
                hint: "Add negative constraints to prevent disclaimers, fluff, or refusal."
            ),
            PresetLintCheck(
                id: "format",
                label: "Output Structure & Format Lock",
                passed: hasFormat,
                hint: "Define required headings or enable Additional Prompt Structure Rules."
            ),
            PresetLintCheck(
                id: "placeholders",
                label: "Placeholder Discipline (<TARGET_IP>)",
                passed: hasPlaceholders,
                hint: "Insert Lever → Placeholder Discipline so the model never invents hosts/values."
            ),
            PresetLintCheck(
                id: "accuracy",
                label: "No-Hallucination / Preserve Identifiers",
                passed: hasEvidenceOrAccuracy,
                hint: "Instruct the model to keep technical identifiers verbatim and cite evidence."
            ),
            PresetLintCheck(
                id: "tokens",
                label: "Sufficient Max Tokens",
                passed: hasSafeTokenBudget,
                hint: "Technical/security presets should have maxTokens ≥ 2000 to prevent truncation."
            ),
            PresetLintCheck(
                id: "standard",
                label: "Deterministic Capture Standard",
                passed: hasNonPlainStandard,
                hint: "Use XML Tag, Marker, or Strict JSON instead of Plain for reliable extraction."
            )
        ]

        let passed = checks.filter(\.passed).count
        let score = Int(round((Double(passed) / Double(checks.count)) * 100.0))
        return PresetLintReport(score: score, checks: checks)
    }
}
