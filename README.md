<div align="center">

<img src="docs/images/onboarding-dark.png" width="660" alt="OmniKit Welcome & Role Presets" />

# OmniKit

**All-in-One Native macOS Power Suite — Built in Pure SwiftUI & AppKit with Zero External Dependencies**

[![Version](https://img.shields.io/github/v/release/Rouzzf/OmniKit?label=Version&color=purple)](https://github.com/Rouzzf/OmniKit/releases/latest)
[![Release](https://github.com/Rouzzf/OmniKit/actions/workflows/release.yml/badge.svg)](https://github.com/Rouzzf/OmniKit/actions/workflows/release.yml)
![macOS](https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon%20%26%20Intel)-blue)
![Swift](https://img.shields.io/badge/Swift-5.10-orange)
![i18n](https://img.shields.io/badge/i18n-6%20Languages-teal)
![Dependencies](https://img.shields.io/badge/Dependencies-0%20External%20Packages-brightgreen)
![License](https://img.shields.io/badge/License-MIT-green)

**English** | [简体中文](README_CN.md)

</div>

---

**OmniKit v3.0.0** brings **57+ native macOS tools** into one interconnected Apple-crafted productivity suite—built from a single, battery-friendly pure Swift binary with **live 6-language localization** (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es`), a **Cross-Tool Handoff Bus (`ToolHandoffBus`)**, and a **Unified AI Assistant** (local Ollama / LM Studio or BYOK DeepSeek / OpenAI / OpenRouter) that enhances tools across the entire suite once configured. Whether you are a daily Mac user, full-stack developer, UI designer, or DevOps engineer, pick one of the **4 built-in role presets** and customize everything down to every sensor, shortcut, and tile.

## What's New in v3.0.0

- **Workspace Scenes, Automation, Text Expander & `omnikit://` Deep Links**: Event-driven triggers (display, power, battery, mounted volumes, app focus, daily clock) with sleep/wake handling, unified global snippet expansion (`{{date}}`, `{{time}}`, `{{uuid}}`, `{{clipboard}}`, `{{cursor}}`), Apple Shortcuts `omnikit://` URL integration, and modular `AppState` extensions.
- **Studio Screen Recorder, Lossless History, Ghost Pin & AI Inline Diff**: Smooth click-zoom & gradient backdrop MP4 exports, 20-shot lossless screenshot history with async thumbnails, click-through Ghost Pin with recovery pill, and inline red/green Diff + 1-click Replace Selection in `AIQuickHUD`.
- **Ecosystem Governance & Full Security/HIG Audit**: Git dormancy zombie-project detection (worktree/submodule/monorepo aware), audited built-in Community Extension Catalog, pure-FS project task commands (`proj:`), comprehensive security/concurrency/HIG audit hardening, **3,482** verified 6-locale keys, and **215** passing unit tests.

## Screenshots

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/palette-dark.png" alt="Smart Command Palette" /><br />
      <b>Smart Command Palette (<code>⌥Space</code>)</b><br />
      Adaptive Frecency, clipboard intent detection & live syntax preview
    </td>
    <td align="center" width="50%">
      <img src="docs/images/popover-dark.png" alt="Menu Bar Bento Popover" /><br />
      <b>Menu Bar Bento Popover</b><br />
      Dual-row telemetry, network identity, customizable 8-tile grid & process drawer
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/hub-dark.png" alt="57-Tool Workspace Hub" /><br />
      <b>All-in-One Tools Hub (57 Native Capabilities)</b><br />
      Instant pinyin/English search, pinned favorites & enabled-module filter
    </td>
    <td align="center" width="50%">
      <img src="docs/images/monitor-dark.png" alt="System Telemetry & Process Inspector" /><br />
      <b>System Monitor & Process Inspector</b><br />
      CPU, Apple Silicon GPU, memory pressure, disk I/O & power gauges
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/calendar-dark.png" alt="Mini Calendar & 1-Click Meeting Join" /><br />
      <b>Mini Calendar & Meeting Join (<code>⌥⌘C</code>)</b><br />
      6×7 month grid, week numbers, lunar dates & Zoom/Meet/Teams/Feishu/Tencent join
    </td>
    <td align="center" width="50%">
      <img src="docs/images/recorder-dark.png" alt="Streaming Screen Recorder" /><br />
      <b>Streaming Screen Recorder (<code>⌃⇧R</code>)</b><br />
      H.264 MP4 (up to 60fps) with system audio + macOS 15+ mic, live trim preview, VFR GIF & KeyCastr HUD
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/ai-assistant-dark.png" alt="AI Workbench 2.0" /><br />
      <b>AI Workbench 2.0 (<code>⌃⇧I</code> & Inline <code>⌥Space</code>)</b><br />
      Multi-turn Markdown & code blocks, Vision capture, Keychain keys & Ollama/BYOK SSE
    </td>
    <td align="center" width="50%">
      <img src="docs/images/multilang-ja-dark.png" alt="6-Language Live Localization" /><br />
      <b>6-Language Live Hot-Switching (<code>EN / 简 / 繁 / 日本語 / 한국어 / ES</code>)</b><br />
      Instant restart-free switching across all 57 tools with native Apple `.lproj` catalogs
    </td>
  </tr>
</table>

<details>
<summary>View 30s Guided AI Setup, AI Service Settings &amp; Light Mode Presets Screenshots</summary>
<br />
<p align="center">
  <img src="docs/images/ai-setup-dark.png" width="760" alt="OmniKit 30s Guided AI Setup" /><br /><br />
  <img src="docs/images/settings-ai-dark.png" width="760" alt="OmniKit Unified AI Service Settings" /><br /><br />
  <img src="docs/images/settings-light.png" width="760" alt="OmniKit Light Mode Settings &amp; Role Presets" />
</p>
</details>

---

## Tailored for Every Audience (4 Curated Role Presets)

On first launch (or anytime in **Settings → Module Toggles**), choose a preset that keeps background CPU and menu bar footprint clean for your workflow:

| Preset | Designed For | What Gets Enabled |
| :--- | :--- | :--- |
| **Minimal Daily (15 modules)** | Everyday office, students & battery-first users | System Monitor, Screenshot & OCR, Quick Translator, Clipboard History, Window Snap, Keep Awake, Scratchpad, Focus Timer, Cleaner, Uninstaller, PDF Tools, LAN Share, Mini Calendar, Disk Lens & AI Assistant |
| **Full-Stack Dev (20 modules)** | Backend, frontend, DevOps & QA engineers | System Monitor, Traffic, Packet Proxy, Ports, Hosts Switcher, 20 Dev Micro-Tools, SSH Tunnels, API Client, Local Services (Brew/Docker), Screenshot, Clipboard, Window Snap, Snippets, Finder Menu, Translator, App Updater, Input Peripherals, Mini Calendar, USB Inspector & AI Assistant |
| **Designer & Creator (16 modules)** | UI designers, educators & content creators | System Monitor, Screenshot & Pins, MP4/GIF Screen Recorder, Color Picker + WCAG Lab, Image Compressor, PDF Toolkit, Batch Rename, Drop Shelf, Clipboard, Window Snap, Scratchpad, Translator, LAN Share, Mini Calendar, Disk Lens & AI Assistant (+ Pixel Screen Ruler) |
| **All-in-One Pro (34 modules)** | Power users who want the entire workbench | All **34 core modules**, **20 developer micro-tools**, plus Screen Ruler, AltTab Window Switcher & App Shortcut Cheatsheet (**57 total capabilities**) |

---

## Replacing Your Fragmented Utility Stack (57 Native Tools)

<details open>
<summary><b>Click to expand full capability matrix by category</b></summary>

### Monitor, Network & System Maintenance
- **System Telemetry & Process Inspector**: CPU load, smoothed Apple Silicon GPU utilization, CPU/GPU die temperatures (best-effort HID), memory breakdown, Disk I/O MB/s + IOPS curves, battery health/cycle/wattage, and sortable Top Processes with full-dimension drill-down.
- **Traffic & Network Diagnostics (`⌃⇧N`)**: Real-time upload/download throughput, exit & direct IP geo/ISP/ASN detection, per-process bandwidth, active TCP connections (with proxy/TUN route badges), TCP Ping, and DNS lookup.
- **Menu Bar Folding (Ice / Hidden Bar style)**: Collapsible `< |` separator with persisted fold state and configurable auto-rehide timer.
- **System Cache Cleaner & Deep Uninstaller**: Inspect and safely trash Xcode DerivedData, Homebrew/npm/SwiftPM caches, app bundle leftovers in `~/Library` containers/preferences, and orphaned remnants.
- **App & Brew Updater**: Outdated Homebrew formula/cask detection and local app Sparkle feed update checks.
- **USB / Thunderbolt & PD Inspector**: Identify USB-C / Thunderbolt negotiated link speeds (`480M` / `5G` / `10G` / `40G`) and USB-C PD charging wattage.
- **Mic & Camera Privacy Guard**: Live polling (auto-paused during display/system sleep) alerting you whenever background microphone or camera hardware activates.
- **Keep Awake (Caffeine)**: Prevent display/system sleep indefinitely or on preset countdown timers, with automatic `<20%` low-battery pause protection.

### Visual, Capture & Recording
- **Screenshot, Annotation, Long Capture & Floating Pins (`⌃⇧A` / `⌃⇧O` / `⌃⌥L`)**: Smart window highlight + pixel magnifier (`#HEX`, press `C` to pick color), 8 annotation tools, wheel-zoomable desktop pins, **Scrolling Long Capture v2** (coarse/fine SAD stitching, Auto/Manual scroll, zoomable result viewer), offline Apple Vision OCR, and one-key AI Vision / OCR analysis (`A`).
- **Streaming Screen Recorder (`⌃⇧R`)**: Optional 3-2-1 countdown (`Esc` cancel), real-time disk streaming to **H.264 MP4 (up to 60fps) with system internal audio** + **macOS 15+ microphone narration**, Pause/Resume & Discard, customizable **Camera PiP bubble** recorded into video, **live `AVKit` visual MP4 trim**, true **VFR GIF** export, KeyCastr keystroke overlay (`⌃⌥K`), and CleanShot-style thumbnail card.
- **Color Picker (`⌃⇧P`) & Pixel Screen Ruler (`⌃⌥M`)**: Precision eyedropper + Tailwind shade/WCAG contrast lab and full-screen crosshair dimension ruler.

### Productivity, Calendar, AI & Workspace
- **AI Workbench & Unified AI Service (`⌃⇧I`, Settings → AI Service, Inline `⌥Space` `ai `/`?`, OCR & Multimodal Vision)**: Zero-dependency SSE streaming client (with reasoning-process support and macOS Keychain storage) for local **Ollama** / **LM Studio** or BYOK **DeepSeek**, **OpenAI**, **OpenRouter**, and custom endpoints. Includes a 30s Guided Setup wizard, bidirectional Translator AI unification with free-engine fallback, multi-turn Markdown threads + interactive checklist/code copy, and strictly AI-ready-gated contextual triggers across **Screenshot OCR/Vision, Clipboard, Translator HUD, Mini Calendar, Scratchpad, Batch Rename, PDF Tools, Disk Lens, Cleaner/Uninstaller, System Monitor, USB/Traffic/Tunnels/Services, API Client/Packet Capture, and DevTools (JSON/JWT/Cert/Regex/Diff/Cron/SQL)**.
- **Smart Command Palette (`⌥Space`)**: Cached **Frecency** memory, per-keyword fuzzy scoring, smart clipboard parsing (JSON, timestamps, `0x` hex, JWT, Cron, colors, Base64, URLs, math), app launcher, Spotlight file search (`~ /` path & `f` file prefix), `:3000` port kill, inline streaming `ai ` / `?` answers, interactive `list` extensions, `⌘1~9` quick jump, focus restoration on `Esc`, and split live preview.
- **Mini Calendar & Meeting Join (`⌥⌘C`)**: 6×7 month grid with week numbers, built-in **Chinese Lunar calendar & festivals**, EventKit agenda sync, 30s live menu bar countdown badge, **3-minute pre-meeting floating join card**, and 1-click links for Zoom, Google Meet, Teams, Tencent Meeting, Feishu, DingTalk, and Webex.
- **Quick Translator (`⌃⌥D` / `⌃⌥S`) & Watch Region (`⌃⌥T`)**: 12 languages, opt-in selection translate & AXTextMarker/Vision Option-hover word lookup (`0.6s`), macOS offline dictionary, **batched In-Place Screenshot Translation**, live **Watch Region** video subtitle overlay, and optional Unified AI engine with automatic free-engine fallback.
- **Clipboard History (`⌃⇧V`)**: Text, `.url`, `.color`, `.image`, **`.file` references**, and **`.richText` RTF** support (`500` items), deduplication, editable privacy app denylist, thumbnail previews, pinning, `⌘1~9` / double-click paste, `⇧↩` plain-text paste, `⌥⌫` delete, stack-trace AI debug, and `⌘I` image Vision inspection.
- **Window Manager (`⌃⌥Arrows`), AltTab Switcher (`⌃⌥W`) & Shortcut Cheatsheet (`⌃⌥/`)**: Multi-monitor screen snapping + **Undo Last Snap**, opt-in **Drag-to-Edge Snapping** (bottom corners, shared-edge safe, background titlebars) with live preview, multi-display window workspaces, per-window switcher, and foreground app shortcut inspector.
- **Focus Timer (`⌃⌥F`) & Floating Scratchpad (`⌃⌥N`)**: Pomodoro countdown synced with menu bar + Keep Awake, plus Tot-style multi-color notes with `⌘E` inline math evaluation and interactive Markdown `- [ ]` checklists.
- **Input & Peripherals**: Per-app automatic input source switching, independent external mouse wheel direction/speed, and Chinese-IME-safe text expander snippets.

### Developer, DevOps & File Workflows
- **HTTP/HTTPS Packet Proxy (`⌃⇧X`)**: Loopback `Network.framework` proxy with automatic orphan-proxy cleanup on relaunch if interrupted unexpectedly, JSON inspect, replay, and cURL export.
- **API Client, Port Manager, Hosts Switcher, Local Services & SSH Tunnels (`⌃⇧T`)**: Edit/send requests, scan/kill TCP listeners, switch grouped `/etc/hosts`, control Brew Services & Docker/OrbStack containers, and manage SSH (`-L` / `-R` / `-D`) or Cloudflare quick tunnels.
- **20 Standalone Developer Micro-Tools**: JSON Formatter, JSONPath, Format Converter (`JSON ↔ YAML ↔ Properties`), JWT Decoder, Hash & File Checksum, UUID/NanoID/Password Generator, Unix `chmod`, Timestamp, Cron, Base Converter, IPv4 CIDR Subnet, SQL Formatter, Regex Lab, Text Diff, Encoders, Offline QR Generator & Decoder, WCAG Color Lab, Chinese Mock Data Generator, SSL/PEM Cert Inspector, and Text Inspector.
- **Files & Transfer**: Drop Shelf (`⌃⇧D`, shake-to-reveal), Image Optimizer (`PNG`/`JPG`/`HEIC`), PDF Merge/Split/Image-to-PDF, Batch Rename with conflict-safe undo, Code Snippets, Finder Right-Click Action Menu (`⌃⌥R`), 6-locale LAN QR Web Transfer (stable UUID links + HTTP copy fallback), and Disk Lens treemap drill-down.

</details>

---

## Privacy, Permissions & Power Efficiency

- **100% Local-First & Zero Telemetry**: No accounts, no analytics, no background uploads.
- **On-Demand System Permissions**: OmniKit never requests system permissions upfront unless you use the specific feature:
  - **Screen Recording**: Region screenshot, desktop pins, OCR, and screen recording.
  - **Accessibility**: Window snapping, clipboard auto-paste, and text expansion.
  - **Calendar Access**: Mini Calendar agenda and 1-click meeting reminders.
  - **Microphone**: Only active when you toggle microphone narration in Screen Recorder.
- **7×24 Battery & Sleep Discipline**: System telemetry, network polling, clipboard polling, camera/mic guard, and calendar polling automatically pause on display/system sleep and resume cleanly on wake.
- **Portable Backup & Folder Sync (Schema v2)**: Export/import everything (modules, presets, custom shortcuts + disabled toggles, text snippets, Hosts, code snippets, notes, Finder menu) to JSON or bind an iCloud Drive / local folder for seamless cross-Mac sync.

---

## Installation

### Option 1: Universal DMG or Homebrew Tap (macOS 14.0+ Sonoma / Sequoia, $0 Open-Source Builds)

Download `OmniKit-v2.6.0-universal.dmg` (built on `macos-15` for Apple Silicon & Intel) from [GitHub Releases](https://github.com/Rouzzf/OmniKit/releases), open it, and drag **OmniKit.app** into **Applications**.

Or install via Homebrew by tapping this repository directly:

```bash
brew tap rouzzf/omnikit https://github.com/Rouzzf/OmniKit
brew install --cask omnikit
```

**Important (First Launch Gatekeeper Note — No Paid Apple Developer ID Required)**: Because open-source release builds are ad-hoc signed ($0 cost), macOS Gatekeeper may warn on first launch. Run once in Terminal to clear the quarantine attribute:

```bash
xattr -cr /Applications/OmniKit.app
open /Applications/OmniKit.app
```

> **Preserve Permissions Across Local Source Rebuilds ($0 Cost)**: Run `bash scripts/setup_local_codesign.sh` once to create a self-signed `"OmniKit Local Dev"` certificate in your login keychain. Future runs of `bash scripts/build_app.sh` automatically sign with it so macOS keeps Screen Recording and Accessibility grants intact without a paid Apple Developer account.

### Option 2: Build from Source

Requires **macOS 14.0+** and **Xcode / Swift 5.10+ Command Line Tools**:

```bash
git clone https://github.com/Rouzzf/OmniKit.git
cd OmniKit

# Optional once: create a free local self-signed Code Signing cert to preserve TCC permissions
bash scripts/setup_local_codesign.sh

# Validate 6-language i18n catalogs & Homebrew Cask syntax
python3 scripts/check_i18n.py --strict
ruby -c Casks/omnikit.rb

# Run unit tests (215 tests)
swift test

# Build native .app bundle (add --universal for arm64 + x86_64 fat binary)
bash scripts/build_app.sh --universal

# Verify code signature & run smoke test
codesign --verify --deep --strict build/OmniKit.app
build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test

# Optional: Package compressed .dmg installer in build/
bash scripts/build_dmg.sh --skip-build

# Launch
open build/OmniKit.app
```

---

## Community Command Palette Extensions (`omnikit-extension.json`)

Extend `⌥ Space` with lightweight Bash or Python scripts placed in `~/Library/Application Support/OmniKit/Extensions/<id>/` — zero Xcode rebuilds required. Generate new templates directly from **Settings → General & Extensions → New Extension Template…** or inspect the four starter examples in [`examples/extensions/`](examples/extensions/):

- `dev-cheatsheet` (`cheat`) — interactive filterable `list` cheatsheet for Git, Docker, lsof & Swift (`outputMode: "list"`)
- `git-repo-pulse` (`gpulse`) — inspect branch, dirty file count, and recent commits
- `port-health-check` (`probe`) — probe `127.0.0.1:<port>` & inspect owning `lsof` process
- `url-slugify` (`slug`) — convert text to a clean kebab-case URL slug and copy to clipboard

See [**docs/EXTENSIONS.md**](docs/EXTENSIONS.md) for the full manifest schema and security rules.

---

## Architecture

```text
OmniKit/
├── .github/workflows/            # CI & Universal DMG Release workflows (macos-15)
├── Package.swift                 # Zero third-party SwiftPM dependencies
├── Casks/omnikit.rb              # Homebrew Cask formula (auto-updated in Releases)
├── Sources/
│   ├── OmniKitCore/              # Pure headless engines, parsers & models (100% unit-testable)
│   │   ├── Engines/              # Telemetry, AI, ToolHandoffBus, Calendar/Lunar, 6-Locale L10n, Proxy, Backup v2...
│   │   └── Models/               # AppMetadata, ModuleID, RolePresets, Config schemas
│   └── OmniKit/                  # macOS SwiftUI + AppKit application layer
│       ├── App/                  # AppDelegate (single-instance), AppState (sleep/wake), Hotkeys, MenuBar
│       ├── Services/             # Unified AI, ScreenRecorder, MeetingReminder, Clipboard, Proxy, Tunnels, Privacy...
│       └── UI/                   # Popover, Command Palette, Onboarding, Settings (6 tabs), Mini Calendar, 57 Tool Views
├── Tests/OmniKitTests/           # 215 unit tests covering OmniKitCore engines
├── examples/extensions/          # Community omnikit-extension.json starter extensions
├── docs/EXTENSIONS.md            # Community extension manifest specification
└── scripts/                      # build_app.sh (--universal), build_dmg.sh, check_i18n.py, setup_local_codesign.sh, update_cask.sh
```

---

## Roadmap

- [x] **v1.0.0**: 56 pure-native tools, 4 role presets, runtime ZH/EN UI, Frecency command palette, streaming MP4/GIF recorder, Lunar + 1-click meeting calendar, sleep low-power guards, Schema v2 backup/sync, GitHub CI & Universal DMG releases.
- [x] **v1.1.0**: Homebrew Cask formula (`Casks/omnikit.rb`), `$0` persistent local code-signing helper (`scripts/setup_local_codesign.sh`), expanded ZH/EN localization, and Community Extensions (`omnikit-extension.json` + 3 starter examples).
- [x] **v1.2.0**:
  - [x] Full 6-language runtime & native `.lproj` localization (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es` + System auto) with `scripts/check_i18n.py --strict` CI lint
  - [x] Native AI Assistant (`⇧⌘I`, `⌥Space` `ai `/`?`, Screenshot OCR → AI) supporting local Ollama / LM Studio & BYOK SSE endpoints
  - [x] Community Extensions 2.0 (`outputMode: "list"` interactive filtered Command Palette results, Settings template wizard + test runner, and `dev-cheatsheet` starter)
- [x] **v1.3.0**:
  - [x] **AI Workbench 2.0**: macOS Keychain secret storage, multi-turn chat threads, native Markdown & code-block copy, multimodal Vision screenshot capture, custom Prompt templates & live connection diagnostics
  - [x] **AI Everywhere Context Bus**: Inline streaming answers inside `⌥Space` (`ai ` / `?`), plus contextual AI actions across OCR Window, Clipboard Picker, Translation HUD, Packet Capture, API Client, Process Inspector & DevTools (`Regex`/`Diff`/`Cron`/`SQL`)
  - [x] **Multi-Language Popover & Window Polish**: Compact elastic layout for Spanish/Japanese/English, live `NSWindow` & Command Palette app cache hot-switching, Bash `list` templates, and argument runner in Settings
- [x] **v2.0.0**:
  - [x] **Unified AI Configuration Center & 30s Guided Setup**: Dedicated **Settings → AI Service** hub with real readiness probing (`isAIReady`), local Ollama/LM Studio discovery, and Translator AI unification + free-engine fallback
  - [x] **Deep Cross-Tool Synergy & `ToolHandoffBus`**: Click-through workflows bridging Disk Lens, Cleaner/Uninstaller, Drop Shelf, PDF Tools, Batch Rename, Calendar, Scratchpad, Process Inspector (`PPID`), Traffic/Services/Tunnels, API Client/Packet Capture, and DevTools
  - [x] **Safety, Concurrency & Polish Audit**: Off-main-thread PDF/Rename/Telemetry operations, irreversible cleaner & running-app uninstall safeguards, WCAG Light/Dark contrast audit, `sparkles` reserved strictly for AI, `macos-15` CI runners, and 2,701 verified 6-locale keys
- [x] **v2.1.0**:
  - [x] **Long Capture, Batch In-Place & Watch Region Translate**: Auto-scroll stitching screenshots, 12 translation languages, batched in-place OCR overlay + side-by-side drawer, and region-only `SCStreamConfiguration.sourceRect` subtitle watcher with global `Esc` stop
  - [x] **Recorder Trim, Camera PiP, Die Temps & Rich Clipboard**: Re-encoded frame-accurate MP4 trim, draggable camera PiP recorded into video, opt-in drag-to-edge snapping, CPU/GPU die temperatures, and File/RTF clipboard history (`500` items)
  - [x] **Security, Polish & Test Coverage**: Zero-URL-PIN `POST /auth` LAN Share cookies + 8-attempt lockout, extension `permissions` disclosure, matched character highlighting in `⌥Space`, **2,753** verified 6-locale keys, and **147** unit tests
- [x] **v2.2.0**:
  - [x] **Hover Translate v2, Long Capture v2 & Conflict-Free Hotkeys**: `AXEnhancedUserInterface` + `AXTextMarker` cursor resolution, Vision word-box fallback, two-stage SAD/MAD Long Capture + Auto/Manual scroll + zoomable preview viewer, editor-first smart `Esc`, and conflict-free `⌃⇧` / `⌃⌥` default shortcuts
  - [x] **Visual Recorder Trim, Multi-Monitor Snap & Rich Clipboard**: Live `AVKit` video trimmer, up to `60fps` MP4 & VFR GIF, Camera PiP context menu, Undo Last Snap + multi-display workspaces, editable Clipboard privacy denylist, and PNG+TIFF writes
  - [x] **Off-Main-Thread Telemetry, Cached Palette & Portal Polish**: Background `SystemMetricsSampler`, Desktop Mac chip temps, cached `⌥Space` ranking + focus restore, 6-locale LAN Share HTML + HTTP copy fallback + UUID downloads, pre-install extension review, **2,852** 6-locale keys, and **164** unit tests
- [x] **v2.3.0**:
  - [x] **Screenshot Beautifier Studio & Smart Auto-Redact**: 7 gradient presets, padding/corner-radius/shadow/aspect-ratio controls, Light/Dark window chrome, full-res Copy/Save/Pin (`B` / Long Capture / Pin), plus Vision `Smart Auto-Redact` (`M`, `SensitiveDataDetector` for secrets & PII) with single-`⌘Z` batch undo
  - [x] **Clipboard 3.0 Image OCR & Translator 3.0 Vocabulary**: Background Vision OCR indexing + `cb `/`sn ` Command Palette quick scopes, Star Vocabulary Book + CSV export, Finder image drag-drop OCR translate, and Focus Translation DND pause
  - [x] **AI Multi-Profile Switcher, Verified Updater & Modularization**: Keychain AI profile switcher (`aiprofile:` palette entries), SHA-256 `CryptoKit` GitHub Release DMG verification, modular `AppState` extensions, **2,914** 6-locale keys, and **172** unit tests
- [x] **v2.4.0**:
  - [x] **Apple Craft UI, OmniNotch Hub & Screenshot Quick Access**: `matchedGeometryEffect` gliding controls, specular `.ultraThinMaterial` HUDs, `OmniHaptics`, hover-expand Menu Bar collapse, adaptive **OmniNotch** + file drop tray, and CleanShot-style bottom-right **Screenshot Quick Access Card**
  - [x] **App-In-Place Translation, Action Pill & Personal Glossary**: Active-field text translation/replacement (`⌃⌥E`), multi-action selection pill (`Translate`/`AI Explain`/`AI Polish`/`Plain Copy`) with per-app exclusions, and persistent `TranslationGlossaryStore`
  - [x] **Power Telemetry, Full Brew GUI, Docker Resources & LaunchAgents**: Live System/PD-Adapter/SoC wattage + Menu Bar `PWR` + 80% Charge Alert, full Homebrew Manager (`leaves`/Casks/Pin/Doctor/Cleanup/`Brewfile`), Docker Images/Volumes/Stats/Prune/Shell, LaunchAgents ghost inspector, **3,008** 6-locale keys, and **179** unit tests
- [x] **v2.5.0**:
  - [x] **Dev Environment Hub & Composable Action Chains**: One-click `nvm`/`pyenv`/`rbenv`/`rustup` switching, `JAVA_HOME` copy, `PATH` doctor, `GitIdentityStore` multi-profile switcher, SSH Config quick-connect, plus multi-step `WorkflowPipelineEngine` chains runnable via `wf:` in `⌥Space`
  - [x] **Smart Command Palette, File Quick Actions & Focus Mode**: ZH/EN natural-language intent boosting, contextual top-3 recommendations, `⌘R`/`⌘Y`/`⌘D` file actions, and one-click **Focus Mode** with clean desktop & menu bar restore
  - [x] **Archive Peek, `.omnikitext` Sharing, Full Doc Translate & Diagnostics**: Non-extracting `.zip`/`.tar.gz`/`.omnikitext` 2-pane inspection (Zip-Slip/symlink/Zip-Bomb hardened, login-shell PATH capture, source-keyed Focus DND & crash recovery), `.pdf`/`.md`/`.txt` document translation preserving CommonMark code fences & Glossary, reviewable diagnostic export, **3,213** 6-locale keys, and **185** unit tests
- [x] **v2.5.1**:
  - [x] **Apple Fluid Interfaces, Materials & Accessibility**: Added `FluidPhysicsEngine` (1:1 rubber-band + momentum corner-snap Camera PiP), critically damped `OmniMotion` springs, `OmniFont` optical tracking, `matchedGeometryEffect` gliding pills, symmetric HUD enter/exit animations, system Reduce Motion / Reduce Transparency / Increase Contrast support, and **189** passing unit tests
- [x] **v2.6.0**:
  - [x] **Unified Capture, Manual Long Screenshot, Global AI HUD & Security Hardening**: Redesigned unified capture stage, passthrough manual-first long capture with post-capture handoff, unified Quick Access card, global `AIQuickHUDController` & 8-pane Settings IA, `SafeProcessRunner` & chunked LAN streaming, MP4 pause/resume A/V alignment, scoped `Esc` + IME/confirmation guards, **3,328** 6-locale keys, and **201** passing unit tests
- [x] **v3.0.0**:
  - [x] **Workspace Scenes, Studio Recorder, Ecosystem & Security/HIG Audit**: Event-driven automation & unified global Text Expander, `omnikit://` Shortcuts URLs, click-zoom Studio MP4 exports, 20-shot lossless screenshot history, Ghost Pin & AI Inline Diff, Git zombie-project cleanup, audited Community Extension Catalog, `proj:` project quick commands, comprehensive P0/P1 security/concurrency/HIG audit hardening, **3,482** 6-locale keys, and **215** passing unit tests

---

## Contributing & License

Contributions, bug reports, and feature ideas are warmly welcomed! See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

Released under the [MIT License](LICENSE).
