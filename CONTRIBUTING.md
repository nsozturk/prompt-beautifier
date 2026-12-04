# Contributing to Prompt Beautifier

Contributions are welcome — especially new **Presets**, **Output Standards**, **LLM Provider adapters**, and macOS UX improvements!

## Requesting a New LLM Provider

Want native support for **OpenAI**, **Anthropic**, **Google Gemini**, **OpenRouter**, **Ollama**, **LM Studio**, or another provider?
1. Open a GitHub Issue describing the provider, base URL, and any model-specific reasoning parameters.
2. We prioritize provider requests and implement them promptly.

## Adding a Preset

1. Review [PRESET_AUTHORING_SPEC.md](PRESET_AUTHORING_SPEC.md) for the preset schema and quality rules.
2. Add your preset to `Sources/PromptBeautifierCore/PresetStore.swift` (ensure unique `UUID`, unique `name`, and `outputStandard != .plainClean` for technical presets).
3. Run `swift test` and verify `PresetLinter.analyze(...)` scores cleanly.

## Running Tests & Local Build

```bash
swift test
./scripts/build_app.sh release
```

Please make sure no personal data, API keys, local file paths, or `.sqlite` files are included in your PR.
