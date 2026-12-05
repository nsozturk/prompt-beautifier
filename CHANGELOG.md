# Changelog

## v1.0.1 — 2026-12-05

### Improved
- **Instant Outside-Click & `Esc` Dismiss for Copy Pill:** Clicking anywhere outside the floating `⌘C` Quick-Action Pill (left or right click) or pressing `Esc` now immediately dismisses the pill while keeping its open Preset dropdown menu interactive.

## v1.0.0 — 2026-12-05

Initial open-source release of **Prompt Beautifier** for macOS (Swift 6 + SwiftUI, macOS 14+).

### Added
- Native macOS Menu Bar popover, Floating HUD panel, and **Quick-Action Pill** triggered on Copy (`⌘C`, Maccy-safe) with **Only in Terminals & LLM Apps** smart filter switch (including browser AI-tab title detection).
- Global Hotkey (`⌃⌥B`, customizable) and macOS Right-Click **Services → Prompt Beautifier** submenu (`Default`, `Choose Preset…`, and quick presets).
- Dual Venice backend support: local [`venice-bridge`](https://github.com/nsozturk/venice-bridge) (`127.0.0.1:18891/v1`) and Direct Venice API (`api.venice.ai/api/v1` with macOS Keychain storage).
- Uncensored text model switcher (`deepseek-v4-1-flash-uncensored`, `z-ai-glm-5-3-flash`, `olafangensan-glm-4.7-flash-heretic`, `venice-uncensored-1-2`, `venice-uncensored-role-play`) with `Off / Low / Medium / High` reasoning control and `<think>` separation.
- **CORE Prompt Compiler** (`BEGIN DRAFT / END DRAFT` envelope) + **25 built-in presets** + **16 Framing Levers** + **5 deterministic Output Standards** (`xml_tag`, `marker_prefix`, `strict_json`, `markdown_block`, `plain_clean`) with `parsedOk` validation.
- **Studio Window** with searchable SQLite WAL history, side-by-side DeepSeek vs GLM comparison, per-run Verdict chips & Pass-Rate % badges, **Preset Linter**, and **Eval Lab** batch runner.
