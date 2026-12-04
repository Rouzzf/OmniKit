# Changelog

All notable changes to **OmniKit** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.0] - 2026-12-04

### Added
- **Full 6-Language Localization + System Auto (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es`)**:
  - Added standard Apple `.lproj` localization bundles (`Localizable.strings` + native macOS permission `InfoPlist.strings`) packaged into `OmniKit_OmniKitCore.bundle` and `OmniKit.app/Contents/Resources/` with 2,388 verified keys across all 6 languages.
  - Added instant hot-switching across Hub, Popover, Onboarding, Settings, Command Palette, Standalone Windows, and Menu Bar without restarting the app, plus a strict CI verification script (`scripts/check_i18n.py --strict`).
  - Decoupled core telemetry, network route badges (`ConnectionRouteKind`), cleaner safety levels (`CleanerSafetyLevel`), and LAN transfer logs from localized UI display strings.
- **Native AI Assistant (`⇧⌘I`, Command Palette `ai <prompt>` / `? <question>`, Screenshot OCR → AI)**:
  - Supports zero-cost local models via **Ollama** (`/api/tags` discovery + `/v1/chat/completions`) and **LM Studio**, plus BYOK **OpenAI**, **DeepSeek**, **OpenRouter**, and custom OpenAI-compatible SSE streaming endpoints with zero third-party SwiftPM packages.
  - Includes 6 built-in quick actions (`Free Q&A`, `Summarize`, `Debug Error`, `Polish Text`, `Command / SQL / Regex`, `Code Review`), screenshot OCR-to-AI shortcut (`ocrToAI`), persistent conversation history, and clipboard integration.
- **Community Extensions 2.0 (`outputMode: "list"` & Template Wizard)**:
  - Added interactive JSON array `list` output mode inside the `⌥ Space` Command Palette with inline filtering, keyboard selection (`↩` to copy/open URL), and subtitle/badge rows.
  - Added an in-app **Create Extension Template…** generator and one-click **Run** test button inside Settings → Modules → Community Extensions.
  - Added the 4th built-in example extension [`examples/extensions/dev-cheatsheet/`](examples/extensions/dev-cheatsheet/) (trigger `cheat`) alongside `git-repo-pulse`, `port-health-check`, and `url-slugify`.

## [1.1.0] - 2026-12-04

### Added
- **Homebrew Cask Distribution (`Casks/omnikit.rb`)**: Added local & release-ready Cask formula alongside `scripts/update_cask.sh`; GitHub Releases workflow now auto-computes universal DMG SHA-256 and attaches `omnikit.rb` cleanly.
- **Zero-Cost (`$0`) Persistent Local Code Signing (`scripts/setup_local_codesign.sh`)**: Generates a 10-year self-signed `"OmniKit Local Dev"` Code Signing certificate in the login keychain; `scripts/build_app.sh` automatically signs local builds with it (while CI cleanly uses ad-hoc signing with zero paid Apple Developer secrets) so macOS preserves Screen Recording and Accessibility permissions across local rebuilds.
- **Community Command Palette Extensions (`omnikit-extension.json`)**: Added `ExtensionManifestEngine`, 3 runnable example extensions (`git-repo-pulse` / `gpulse`, `port-health-check` / `probe`, `url-slugify` / `slug`) under `examples/extensions/`, developer guide [`docs/EXTENSIONS.md`](docs/EXTENSIONS.md), inline `trigger <arg>` execution in `⌥ Space`, floating result HUD (`ExtensionResultPanelController`), and a Settings Extension Manager with raw script inspection before enabling.
- **Expanded Bilingual UI Coverage (ZH / EN)**: Extended runtime Chinese/English switching across Hub, Menu Bar Popover, Settings (`Modules`, `Menu Bar`, `Shortcuts`, `General`, `Permissions`), Standalone Window Chrome, Mini Calendar countdowns, Screen Recorder, and primary workspace toolbars/tabs/empty states.

## [1.0.0] - 2026-12-03

### Added
- **Pure Native macOS Efficiency Suite (56 Tools)** built with Swift 5.10, SwiftUI, and AppKit with zero third-party dependencies.
- **4 Curated Role Presets & 2-Step Onboarding**: Minimal Daily, Full-Stack Dev, Designer & Creator, and All-in-One Pro presets paired with a quick permissions readiness checklist.
- **Bilingual Runtime Localization (ZH / EN)** across Hub, Popover, Command Palette, Onboarding, Settings, and Menu Bar context actions.
- **Adaptive Frecency Command Palette (`⌥Space`)** with smart clipboard intent detection, instant inline preview, pinyin/English fuzzy search, app launcher, local file search, and `:port` inspection.
- **Streaming Screen Recorder (`⇧⌘G`)**: Direct-to-disk H.264 MP4 recording with system audio (and microphone mix on macOS 15+), bounded GIF export, optional 3-2-1 countdown, top floating control HUD, and bottom-right thumbnail preview card.
- **Mini Calendar & Meeting Join (`⌥⌘C`)**: 6×7 month grid with week numbers, native Chinese lunar calendar dates & festivals, EventKit agenda sync, 1-click join for Zoom / Google Meet / Teams / Tencent Meeting / Feishu / DingTalk / Webex, and 3-minute pre-meeting floating banner.
- **7×24 Low-Power & Stability Guardrails**: Single-instance launch protection, orphan HTTP proxy self-healing on startup, system/display sleep pause for hardware/clipboard/privacy polling, and Chinese IME boundary protection for text expansion.
- **Schema v2 Portable Backup & Folder Sync**: JSON backup covering modules, shortcuts (including per-action disable states), text expansion snippets, Hosts, code snippets, notes, and Finder actions, plus one-click iCloud/local folder sync and GitHub Releases update check.
- **GitHub CI & Automated Universal Binary `.dmg` Releases**.
