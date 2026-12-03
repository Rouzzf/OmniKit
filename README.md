<div align="center">

<img src="docs/images/onboarding-dark.png" width="660" alt="OmniKit Welcome & Role Presets" />

# OmniKit

**All-in-One Native macOS Power Suite — Built in Pure SwiftUI & AppKit with Zero External Dependencies**

[![CI](https://github.com/Rouzzf/OmniKit/actions/workflows/ci.yml/badge.svg)](https://github.com/Rouzzf/OmniKit/actions/workflows/ci.yml)
![macOS](https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon%20%26%20Intel)-blue)
![Swift](https://img.shields.io/badge/Swift-5.10-orange)
![Dependencies](https://img.shields.io/badge/Dependencies-0%20External%20Packages-brightgreen)
![License](https://img.shields.io/badge/License-MIT-green)

**English** | [简体中文](README_CN.md)

</div>

---

**OmniKit** brings **56 native macOS tools** into a single lightweight menu bar companion—replacing fragmented single-purpose apps with one cohesive, battery-friendly Swift binary. Whether you are a daily Mac user, full-stack developer, UI designer, or DevOps engineer, pick one of the **4 built-in role presets** and customize everything down to every sensor, shortcut, and tile.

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
      <img src="docs/images/hub-dark.png" alt="56-Tool Workspace Hub" /><br />
      <b>All-in-One Tools Hub (56 Native Capabilities)</b><br />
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
      <b>Streaming Screen Recorder (<code>⇧⌘G</code>)</b><br />
      H.264 MP4 with system audio + macOS 15+ mic, bounded GIF, countdown & KeyCastr HUD
    </td>
  </tr>
</table>

<details>
<summary>View Light Mode Settings & Presets Screenshot</summary>
<br />
<p align="center">
  <img src="docs/images/settings-light.png" width="760" alt="OmniKit Light Mode Settings & Role Presets" />
</p>
</details>

---

## Tailored for Every Audience (4 Curated Role Presets)

On first launch (or anytime in **Settings -> Modules & Presets**), choose a preset that keeps background CPU and menu bar footprint clean for your workflow:

| Preset | Designed For | What Gets Enabled |
| :--- | :--- | :--- |
| **Minimal Daily** | Everyday office, students & battery-first users | System Monitor, Screenshot & OCR, Quick Translator, Clipboard History, Window Snap, Keep Awake, Scratchpad, Focus Timer, Cleaner, Uninstaller, PDF Tools, LAN Share, Mini Calendar, Disk Lens |
| **Full-Stack Dev** | Backend, frontend, DevOps & QA engineers | Packet Proxy, API Client, Ports & Processes, Local Services (Brew/Docker), Hosts Switcher, SSH Tunnels & Cloudflare, Code Snippets, Finder Menu, App Updater, 20 Dev Micro-Tools |
| **Designer & Creator** | UI designers, educators & content creators | Screenshot & Pins, MP4/GIF Screen Recorder, KeyCastr Keystroke HUD, Color Picker + WCAG Lab, Pixel Screen Ruler, Image Compressor, PDF Toolkit, Batch Rename, Drop Shelf |
| **All-in-One Pro** | Power users who want the entire workbench | All **33 core modules**, **20 developer micro-tools**, plus Screen Ruler, AltTab Window Switcher & App Shortcut Cheatsheet (**56 total**) |

---

## Replacing Your Fragmented Utility Stack (56 Native Tools)

<details open>
<summary><b>Click to expand full capability matrix by category</b></summary>

### Monitor, Network & System Maintenance
- **System Telemetry & Process Inspector**: CPU load, smoothed Apple Silicon GPU utilization, memory breakdown, Disk I/O MB/s + IOPS curves, battery health/cycle/wattage, and sortable Top Processes with full-dimension drill-down.
- **Traffic & Network Diagnostics (`⇧⌘N`)**: Real-time upload/download throughput, exit & direct IP geo/ISP/ASN detection, per-process bandwidth, active TCP connections (with proxy/TUN route badges), TCP Ping, and DNS lookup.
- **Menu Bar Folding (Ice / Hidden Bar style)**: Collapsible `< |` separator with persisted fold state and configurable auto-rehide timer.
- **System Cache Cleaner & Deep Uninstaller**: Inspect and safely trash Xcode DerivedData, Homebrew/npm/SwiftPM caches, app bundle leftovers in `~/Library` containers/preferences, and orphaned remnants.
- **App & Brew Updater**: Outdated Homebrew formula/cask detection and local app Sparkle feed update checks.
- **USB / Thunderbolt & PD Inspector**: Identify USB-C / Thunderbolt negotiated link speeds (`480M` / `5G` / `10G` / `40G`) and USB-C PD charging wattage.
- **Mic & Camera Privacy Guard**: Live polling (auto-paused during display/system sleep) alerting you whenever background microphone or camera hardware activates.
- **Keep Awake (Caffeine)**: Prevent display/system sleep indefinitely or on preset countdown timers.

### Visual, Capture & Recording
- **Screenshot, Annotation & Floating Pins (`⇧⌘A` / `⇧⌘O`)**: Smart window highlight + pixel magnifier (`#HEX`, press `C` to pick color), 8 annotation tools (shapes, arrows, highlighter, numbered stamps `①②③`, pixel mosaic, inline text), wheel-zoomable desktop pins, and offline Apple Vision Chinese/English OCR.
- **Streaming Screen Recorder (`⇧⌘G`)**: Optional 3-2-1 countdown, real-time disk streaming to **H.264 MP4 with system internal audio** (no virtual audio driver needed) + **macOS 15+ microphone narration**, bounded **GIF** export, KeyCastr keystroke overlay, top floating control HUD, and CleanShot-style bottom-right thumbnail preview card.
- **Color Picker (`⇧⌘P`) & Pixel Screen Ruler (`⌥L`)**: Precision eyedropper + Tailwind shade/WCAG contrast lab and full-screen crosshair dimension ruler.

### Productivity, Calendar & Workspace
- **Smart Command Palette (`⌥Space`)**: Adaptive **Frecency** memory, smart clipboard parsing (JSON, timestamps, `0x` hex, JWT, Cron, colors, Base64, URLs, math), app launcher, Spotlight file search (`~ /` path & `f` file prefix), `:3000` port kill, user script runner, and split live preview.
- **Mini Calendar & Meeting Join (`⌥⌘C`)**: 6×7 month grid with week numbers, built-in **Chinese Lunar calendar & festivals**, EventKit agenda sync, menu bar countdown badge, **3-minute pre-meeting floating join card**, and 1-click links for Zoom, Google Meet, Teams, Tencent Meeting, Feishu, DingTalk, and Webex.
- **Quick Translator (`⌥D` / `⌥S`)**: Global selection translate, Option-hover word lookup, macOS offline dictionary, and snapshot OCR translate.
- **Clipboard History (`⇧⌘V`)**: Deduplication, privacy denylist (1Password, Bitwarden, Keychain, Apple Passwords), thumbnail previews, pinning, `⌘1~9` paste, and `⇧↩` plain-text paste.
- **Window Manager (`⌃⌥Arrows`), AltTab Switcher (`⌥W`) & Shortcut Cheatsheet (`⌥/`)**: Screen snapping, multi-app window workspaces, per-window switcher, and live menu-bar shortcut inspector for any foreground app.
- **Focus Timer (`⌥F`) & Floating Scratchpad (`⌥N`)**: Pomodoro countdown synced with menu bar + Keep Awake, plus Tot-style multi-color notes with inline math evaluator.
- **Input & Peripherals**: Per-app automatic input source switching, independent external mouse wheel direction/speed, and Chinese-IME-safe text expander snippets.

### Developer, DevOps & File Workflows
- **HTTP/HTTPS Packet Proxy (`⇧⌘X`)**: Loopback `Network.framework` proxy with automatic orphan-proxy cleanup on relaunch if interrupted unexpectedly, JSON inspect, replay, and cURL export.
- **API Client, Port Manager, Hosts Switcher, Local Services & SSH Tunnels (`⇧⌘T`)**: Edit/send requests, scan/kill TCP listeners, switch grouped `/etc/hosts`, control Brew Services & Docker/OrbStack containers, and manage SSH (`-L` / `-R` / `-D`) or Cloudflare quick tunnels.
- **20 Standalone Developer Micro-Tools**: JSON Formatter, JSONPath, Format Converter (`JSON ↔ YAML ↔ Properties`), JWT Decoder, Hash & File Checksum, UUID/NanoID/Password Generator, Unix `chmod`, Timestamp, Cron, Base Converter, IPv4 CIDR Subnet, SQL Formatter, Regex Lab, Text Diff, Encoders, Offline QR Generator & Decoder, WCAG Color Lab, Chinese Mock Data Generator, SSL/PEM Cert Inspector, and Text Inspector.
- **Files & Transfer**: Drop Shelf (`⇧⌘D`, shake-to-reveal), Image Optimizer (`PNG`/`JPG`/`HEIC`), PDF Merge/Split/Image-to-PDF, Batch Rename with conflict-safe undo, Code Snippets, Finder Right-Click Action Menu (`⌥R`), LAN QR Web Transfer, and Disk Lens treemap drill-down.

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

### Option 1: Download DMG (macOS 14.0+ Sonoma / Sequoia)

1. Download the latest `OmniKit-v*-universal.dmg` from [GitHub Releases](https://github.com/Rouzzf/OmniKit/releases).
2. Open the `.dmg` and drag **OmniKit.app** into **Applications**.
3. **Important (First Launch Gatekeeper Note)**: Because OmniKit is currently signed with an ad-hoc signature rather than a paid Apple Developer ID certificate, macOS Gatekeeper may warn that the app cannot be verified. Run once in Terminal after copying to Applications:

```bash
xattr -cr /Applications/OmniKit.app
open /Applications/OmniKit.app
```

> **Tip**: Because ad-hoc builds use a local signature, if you rebuild from source and replace the `.app`, macOS may ask you to re-grant Screen Recording or Accessibility permissions.

### Option 2: Build from Source

Requires **macOS 14.0+** and **Xcode / Swift 5.10+ Command Line Tools**:

```bash
git clone https://github.com/Rouzzf/OmniKit.git
cd OmniKit

# Run unit tests
swift test

# Build native .app bundle (add --universal for arm64 + x86_64 fat binary)
bash scripts/build_app.sh

# Optional: Package compressed .dmg installer in build/
bash scripts/build_dmg.sh --skip-build

# Launch
open build/OmniKit.app
```

---

## Architecture

```text
OmniKit/
├── Package.swift                 # Zero third-party SwiftPM dependencies
├── Sources/
│   ├── OmniKitCore/              # Pure headless engines, parsers & models (100% unit-testable)
│   │   ├── Engines/              # Telemetry, Calendar/Lunar, L10n, Frecency, Proxy, Backup v2, Updater...
│   │   └── Models/               # AppMetadata, ModuleID, RolePresets, Config schemas
│   └── OmniKit/                  # macOS SwiftUI + AppKit application layer
│       ├── App/                  # AppDelegate (single-instance), AppState (sleep/wake), Hotkeys, MenuBar
│       ├── Services/             # ScreenRecorder, MeetingReminder, Clipboard, Proxy, Tunnels, Privacy...
│       └── UI/                   # Popover, Command Palette, Onboarding, Mini Calendar, 56 Tool Views
├── Tests/OmniKitTests/           # XCTest unit suite covering OmniKitCore engines
└── scripts/                      # build_app.sh (--universal), build_dmg.sh, generate_icon.swift
```

---

## Roadmap

- [x] **v1.0.0**: 56 pure-native tools, 4 role presets, runtime ZH/EN UI, Frecency command palette, streaming MP4/GIF recorder, Lunar + 1-click meeting calendar, sleep low-power guards, Schema v2 backup/sync, GitHub CI & Universal DMG releases.
- [ ] **v1.1.0**:
  - [ ] Homebrew Cask distribution (`brew install --cask omnikit`)
  - [ ] Optional Apple Developer ID signing & notarization (preserve permissions seamlessly across updates)
  - [ ] Complete localization coverage inside every developer sub-tool body
  - [ ] Plugin/extension manifest format for community Command Palette workflows

---

## Contributing & License

Contributions, bug reports, and feature ideas are warmly welcomed! See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

Released under the [MIT License](LICENSE).
