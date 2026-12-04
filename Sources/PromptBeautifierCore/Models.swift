import Foundation

public enum ConnectionMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case localBridge = "local_bridge"
    case directVeniceAPI = "direct_venice_api"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localBridge: return "Web Bridge (127.0.0.1:18891)"
        case .directVeniceAPI: return "Venice API (api.venice.ai)"
        }
    }

    public var shortName: String {
        switch self {
        case .localBridge: return "Web Bridge"
        case .directVeniceAPI: return "Venice API"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .localBridge: return "http://127.0.0.1:18891/v1"
        case .directVeniceAPI: return "https://api.venice.ai/api/v1"
        }
    }
}

public enum ReasoningLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case off = "off"
    case low = "low"
    case medium = "medium"
    case high = "high"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    public var isEnabled: Bool {
        self != .off
    }
}

public enum TriggerBehavior: String, Codable, CaseIterable, Sendable, Identifiable {
    case previewHUD = "preview_hud"
    case directReplace = "direct_replace"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .previewHUD: return "Preview HUD"
        case .directReplace: return "Direct Replace (Turbo)"
        }
    }
}

public struct VeniceModelOption: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let displayName: String
    public let shortName: String
    public let badge: String
    public let supportsReasoning: Bool
    public let isPrimary: Bool

    public init(
        id: String,
        displayName: String,
        shortName: String,
        badge: String,
        supportsReasoning: Bool = true,
        isPrimary: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.shortName = shortName
        self.badge = badge
        self.supportsReasoning = supportsReasoning
        self.isPrimary = isPrimary
    }

    public static let deepseekFlashUncensored = VeniceModelOption(
        id: "deepseek-v4-1-flash-uncensored",
        displayName: "DeepSeek V4.1 Flash (1017 Uncensored)",
        shortName: "DeepSeek 4.1",
        badge: "Uncensored",
        supportsReasoning: true,
        isPrimary: true
    )

    public static let glm53Flash = VeniceModelOption(
        id: "z-ai-glm-5-3-flash",
        displayName: "GLM 5.3 Flash (Uncensored)",
        shortName: "GLM 5.3",
        badge: "Uncensored",
        supportsReasoning: true,
        isPrimary: true
    )

    public static let glm47Heretic = VeniceModelOption(
        id: "olafangensan-glm-4.7-flash-heretic",
        displayName: "GLM 4.7 Flash Heretic",
        shortName: "GLM 4.7 Heretic",
        badge: "Uncensored",
        supportsReasoning: true,
        isPrimary: false
    )

    public static let veniceUncensored12 = VeniceModelOption(
        id: "venice-uncensored-1-2",
        displayName: "Venice Uncensored 1.2",
        shortName: "Venice 1.2",
        badge: "Uncensored",
        supportsReasoning: false,
        isPrimary: false
    )

    public static let veniceUncensoredRolePlay = VeniceModelOption(
        id: "venice-uncensored-role-play",
        displayName: "Venice Uncensored Role-Play",
        shortName: "Venice RP",
        badge: "Uncensored",
        supportsReasoning: false,
        isPrimary: false
    )

    /// Primary quick-switch models highlighted in the Menu Bar & HUD
    public static let primaryModels: [VeniceModelOption] = [
        .deepseekFlashUncensored,
        .glm53Flash
    ]

    /// All curated uncensored text models across Venice Web Bridge & Venice API
    public static let uncensoredTextModels: [VeniceModelOption] = [
        .deepseekFlashUncensored,
        .glm53Flash,
        .glm47Heretic,
        .veniceUncensored12,
        .veniceUncensoredRolePlay
    ]

    public static func option(for id: String) -> VeniceModelOption {
        if let found = uncensoredTextModels.first(where: { $0.id == id }) {
            return found
        }
        return VeniceModelOption(
            id: id,
            displayName: id,
            shortName: id.components(separatedBy: "/").last ?? id,
            badge: "Custom",
            supportsReasoning: true,
            isPrimary: false
        )
    }
}

public struct PromptPreset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var description: String
    public var systemPrompt: String
    public var targetLanguage: String
    public var temperature: Double
    public var maxTokens: Int
    public var outputStandard: OutputStandard
    public var customStandardRules: String
    public var useCoreCompiler: Bool
    public var persona: String
    public var scopeDefault: String
    public var deliverableTemplate: String
    public var domainConstraints: String
    public var antiPatterns: String
    public var modality: String
    public var lengthTarget: String
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String = "sparkles",
        description: String = "",
        systemPrompt: String = "",
        targetLanguage: String = "English",
        temperature: Double = 0.25,
        maxTokens: Int = 2048,
        outputStandard: OutputStandard = .markerPrefix,
        customStandardRules: String = "",
        useCoreCompiler: Bool = false,
        persona: String = "",
        scopeDefault: String = "",
        deliverableTemplate: String = "",
        domainConstraints: String = "",
        antiPatterns: String = "",
        modality: String = "mixed",
        lengthTarget: String = "Complete, self-contained; expand rather than compress",
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.description = description
        self.systemPrompt = systemPrompt
        self.targetLanguage = targetLanguage
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.outputStandard = outputStandard
        self.customStandardRules = customStandardRules
        self.useCoreCompiler = useCoreCompiler
        self.persona = persona
        self.scopeDefault = scopeDefault
        self.deliverableTemplate = deliverableTemplate
        self.domainConstraints = domainConstraints
        self.antiPatterns = antiPatterns
        self.modality = modality
        self.lengthTarget = lengthTarget
        self.isBuiltIn = isBuiltIn
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, icon, description, systemPrompt, targetLanguage, temperature, maxTokens
        case outputStandard, customStandardRules, useCoreCompiler, persona, scopeDefault
        case deliverableTemplate, domainConstraints, antiPatterns, modality, lengthTarget, isBuiltIn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "sparkles"
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt) ?? ""
        targetLanguage = try c.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "English"
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.25
        maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens) ?? 2048
        outputStandard = try c.decodeIfPresent(OutputStandard.self, forKey: .outputStandard) ?? .markerPrefix
        customStandardRules = try c.decodeIfPresent(String.self, forKey: .customStandardRules) ?? ""
        useCoreCompiler = try c.decodeIfPresent(Bool.self, forKey: .useCoreCompiler) ?? false
        persona = try c.decodeIfPresent(String.self, forKey: .persona) ?? ""
        scopeDefault = try c.decodeIfPresent(String.self, forKey: .scopeDefault) ?? ""
        deliverableTemplate = try c.decodeIfPresent(String.self, forKey: .deliverableTemplate) ?? ""
        domainConstraints = try c.decodeIfPresent(String.self, forKey: .domainConstraints) ?? ""
        antiPatterns = try c.decodeIfPresent(String.self, forKey: .antiPatterns) ?? ""
        modality = try c.decodeIfPresent(String.self, forKey: .modality) ?? "mixed"
        lengthTarget = try c.decodeIfPresent(String.self, forKey: .lengthTarget) ?? "Complete, self-contained"
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
    }

    public func effectiveSystemPrompt() -> String {
        CompilationPipeline.build(preset: self, draft: "").system
    }
}

public enum RunVerdict: String, Codable, CaseIterable, Sendable, Identifiable {
    case unrated = "unrated"
    case pass = "pass"
    case truncated = "truncated"
    case refused = "refused"
    case formatBroken = "format_broken"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .unrated: return "Unrated"
        case .pass: return "Pass"
        case .truncated: return "Truncated"
        case .refused: return "Refused"
        case .formatBroken: return "Format Broken"
        }
    }

    public var icon: String {
        switch self {
        case .unrated: return "circle"
        case .pass: return "checkmark.circle.fill"
        case .truncated: return "scissors"
        case .refused: return "hand.raised.fill"
        case .formatBroken: return "exclamationmark.triangle.fill"
        }
    }
}

public struct BeautifyRecord: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let createdAt: Date
    public let originalText: String
    public let beautifiedText: String
    public let rawOutputText: String?
    public let reasoningText: String?
    public let modelId: String
    public let platform: String
    public let reasoningLevel: String
    public let presetName: String
    public let sourceAppName: String
    public let latencyMs: Int
    public let parsedOk: Bool
    public let verdict: RunVerdict
    public let rawResponseJSON: String?

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        originalText: String,
        beautifiedText: String,
        rawOutputText: String? = nil,
        reasoningText: String? = nil,
        modelId: String,
        platform: String = ConnectionMode.localBridge.shortName,
        reasoningLevel: String = ReasoningLevel.off.rawValue,
        presetName: String,
        sourceAppName: String,
        latencyMs: Int,
        parsedOk: Bool = true,
        verdict: RunVerdict = .unrated,
        rawResponseJSON: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.originalText = originalText
        self.beautifiedText = beautifiedText
        self.rawOutputText = rawOutputText
        self.reasoningText = reasoningText
        self.modelId = modelId
        self.platform = platform
        self.reasoningLevel = reasoningLevel
        self.presetName = presetName
        self.sourceAppName = sourceAppName
        self.latencyMs = latencyMs
        self.parsedOk = parsedOk
        self.verdict = verdict
        self.rawResponseJSON = rawResponseJSON
    }
}

public struct BridgeHealthStatus: Sendable, Equatable {
    public let isHealthy: Bool
    public let activeAccount: String?
    public let remainingQuota: Int?
    public let detail: String

    public init(isHealthy: Bool, activeAccount: String? = nil, remainingQuota: Int? = nil, detail: String) {
        self.isHealthy = isHealthy
        self.activeAccount = activeAccount
        self.remainingQuota = remainingQuota
        self.detail = detail
    }
}

public struct HotkeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var displayString: String

    public init(keyCode: UInt32, modifiers: UInt32, displayString: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.displayString = displayString
    }

    // Default: Control + Option + B (Carbon keyCode 11 = 'B', controlKey | optionKey = 4096 | 2048)
    public static let defaultCombo = HotkeyCombo(
        keyCode: 11,
        modifiers: 4096 | 2048,
        displayString: "⌃⌥B"
    )
}
