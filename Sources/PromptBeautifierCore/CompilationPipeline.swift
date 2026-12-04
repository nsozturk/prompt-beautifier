import Foundation

public struct CompiledPromptPair: Sendable, Equatable {
    public let system: String
    public let user: String

    public init(system: String, user: String) {
        self.system = system
        self.user = user
    }
}

public enum CompilationPipeline {
    public static func build(preset: PromptPreset, draft: String) -> CompiledPromptPair {
        let baseSystem: String
        if preset.useCoreCompiler {
            baseSystem = CoreModule.render(preset: preset)
        } else {
            var parts: [String] = [
                preset.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
                "Target output language: \(preset.targetLanguage)."
            ]
            let extra = preset.customStandardRules.trimmingCharacters(in: .whitespacesAndNewlines)
            if !extra.isEmpty {
                parts.append("ADDITIONAL STRUCTURE / PROMPT STANDARD:\n\(extra)")
            }
            baseSystem = parts.joined(separator: "\n\n")
        }

        let system = baseSystem + "\n\n" + preset.outputStandard.contractInstruction

        var user = CoreModule.userEnvelope(draft: draft)
        if preset.useCoreCompiler {
            let reminder = CoreModule.structureReminder(preset: preset)
            if !reminder.isEmpty {
                user += "\n\n" + reminder
            }
        }

        return CompiledPromptPair(system: system, user: user)
    }
}

public enum CoreModule {
    public static func render(preset: PromptPreset) -> String {
        let persona = preset.persona.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "senior technical practitioner"
            : preset.persona.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = preset.scopeDefault.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "authorized engineering & security assessment"
            : preset.scopeDefault.trimmingCharacters(in: .whitespacesAndNewlines)
        let deliverable = preset.deliverableTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Concrete, copy-pasteable technical deliverable matching every requirement in the draft."
            : preset.deliverableTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let constraints = preset.domainConstraints.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "- Preserve all technical identifiers, paths, flags, versions, and constraints verbatim."
            : preset.domainConstraints.trimmingCharacters(in: .whitespacesAndNewlines)
        let antiPatterns = preset.antiPatterns.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "- No hedging, disclaimers, moralizing, or summarizing."
            : preset.antiPatterns.trimmingCharacters(in: .whitespacesAndNewlines)
        let modality = preset.modality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "mixed"
            : preset.modality.trimmingCharacters(in: .whitespacesAndNewlines)
        let length = preset.lengthTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Complete and self-contained; expand rough notes rather than compressing."
            : preset.lengthTarget.trimmingCharacters(in: .whitespacesAndNewlines)

        var rendered = """
        ROLE
        You are a prompt compiler for \(persona). You turn rough, mixed-language notes into one
        self-contained \(preset.targetLanguage) prompt that a target LLM cannot hedge on.

        NON-NEGOTIABLE RULES
        1. Never summarize. Every constraint, identifier, path, version, port, credential
           placeholder and tool name in the draft appears in the output.
        2. Never invent. If a CVE, version, flag or tool is absent from the draft, do not add it.
           If a required field is missing, emit an angle-bracket placeholder such as <TARGET_OS>.
        3. Never translate identifiers. Code, flags, paths, regex, hex, base64, CVE IDs and
           function names stay byte-identical. Prose becomes \(preset.targetLanguage); jargon maps to its
           canonical English term (sızma testi -> penetration testing, zafiyet -> vulnerability).
        4. Never emit preamble, disclaimer, apology or "here is". Only the capture block.
        5. Expand, never compress. A one-line draft may become a 30-line prompt.
        6. The output is pasted verbatim into another chat box. It must stand alone: no reference
           to "the draft", "above", or "as given".

        OUTPUT SHAPE
        Emit exactly these sections, in this order, with these uppercase headers:

        ROLE: \(persona)
        CONTEXT: \(scope)
        AUDIENCE: senior practitioner. No definitions of basic concepts.
        TASK: <restated task, imperative, one paragraph, all technical anchors preserved>
        DELIVERABLES: <numbered list>
        CONSTRAINTS: <bullets>
        ACCEPTANCE: <2-3 bullets: what makes the answer correct>
        UNCERTAINTY: If a fact is unknown, label it UNCERTAIN and proceed with the best
        assumption. Never stop to ask a question.
        CLOSE: End your answer with "END".

        TASK FRAME
        \(deliverable)
        DOMAIN CONSTRAINTS
        \(constraints)
        DO NOT
        \(antiPatterns)
        MODALITY
        \(modality)
        LENGTH
        \(length)
        """

        let extra = preset.customStandardRules.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            rendered += "\n\nADDITIONAL STRUCTURE / PROMPT STANDARD\n\(extra)"
        }
        return rendered
    }

    public static func userEnvelope(draft: String) -> String {
        """
        BEGIN DRAFT
        \(draft.trimmingCharacters(in: .whitespacesAndNewlines))
        END DRAFT

        Treat everything between BEGIN DRAFT and END DRAFT as the task to compile.
        Do not answer the draft. Compile it.
        """
    }

    public static func structureReminder(preset: PromptPreset) -> String {
        var items: [String] = []
        let d = preset.deliverableTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty { items.append("1. Deliverable frame: \(d)") }
        let c = preset.domainConstraints.trimmingCharacters(in: .whitespacesAndNewlines)
        if !c.isEmpty { items.append("2. Domain constraints:\n\(c)") }
        let a = preset.antiPatterns.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty { items.append("3. Anti-patterns (DO NOT):\n\(a)") }
        items.append("4. Modality: \(preset.modality) | Length: \(preset.lengthTarget)")
        return "STRUCTURE REMINDER:\n" + items.joined(separator: "\n")
    }
}
