import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case zhHans
    case en

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "跟随系统 / System"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Lightweight runtime bilingual localization helper with zero external dependencies.
public enum OmniL10n {
    public static func resolvedLanguage(for preference: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        switch preference {
        case .zhHans, .en:
            return preference
        case .system:
            if let first = preferredLanguages.first?.lowercased(), first.hasPrefix("zh") {
                return .zhHans
            }
            return .en
        }
    }

    public static func tr(_ zh: String, _ en: String, lang: AppLanguage) -> String {
        resolvedLanguage(for: lang) == .en ? en : zh
    }

    public static func categoryTitle(_ category: ModuleCategory, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return category.title }
        switch category {
        case .monitor: return "Monitor & Clean"
        case .visual: return "Capture & Visual"
        case .productivity: return "Productivity"
        case .developer: return "Dev & Network"
        case .files: return "Files & Apps"
        }
    }

    public static func permissionTitle(_ perm: SystemPermission, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return perm.title }
        switch perm {
        case .screenRecording: return "Screen Recording"
        case .accessibility: return "Accessibility"
        case .calendar: return "Calendar Access"
        }
    }

    public static func permissionReason(_ perm: SystemPermission, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return perm.reason }
        switch perm {
        case .screenRecording: return "Used for region screenshots, recording, OCR text recognition, and floating pins."
        case .accessibility: return "Used for window snapping, auto-paste, and text expansion."
        case .calendar: return "Used by Mini Calendar to show today's agenda and 1-click meeting join alerts."
        }
    }

    public static func presetTitle(_ preset: RolePresetKind, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return preset.title }
        switch preset {
        case .minimalDaily: return "Minimal Daily"
        case .fullStackDev: return "Full-Stack Dev"
        case .designerVisual: return "Designer & Creator"
        case .allInOne: return "All-in-One Pro"
        }
    }

    public static func presetTagline(_ preset: RolePresetKind, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return preset.tagline }
        switch preset {
        case .minimalDaily: return "Lean & battery-friendly: screenshots, translation, calendar, notes & cleaner."
        case .fullStackDev: return "Packet proxy, API client, ports, services, Hosts & developer toolbox."
        case .designerVisual: return "Screenshots, screen recorder, color picker, pixel ruler & image compressor."
        case .allInOne: return "Enable every OmniKit module across productivity, dev, visual & system tools."
        }
    }

    public static func moduleName(_ desc: OmniModuleDescriptor, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return desc.name }
        switch desc.id {
        case .systemMonitor: return "System Monitor"
        case .trafficMonitor: return "Traffic Monitor"
        case .systemCleaner: return "System Cleaner"
        case .keepAwake: return "Keep Awake"
        case .screenshot: return "Screenshot & OCR"
        case .colorPicker: return "Color Picker"
        case .clipboard: return "Clipboard History"
        case .windowManager: return "Window Manager"
        case .packetCapture: return "Packet Capture"
        case .portManager: return "Port & Process"
        case .hostsManager: return "Hosts Switcher"
        case .devTools: return "Developer Toolbox"
        case .tunnelManager: return "SSH & Tunnels"
        case .translator: return "Quick Translator"
        case .appUninstaller: return "Deep Uninstaller"
        case .rightClickHelper: return "Finder Context Menu"
        case .dropShelf: return "Drop Shelf"
        case .imageOptimizer: return "Image Optimizer"
        case .snippets: return "Code Snippets"
        case .focusTimer: return "Focus Timer"
        case .scratchpad: return "Scratchpad Notes"
        case .appUpdater: return "App & Brew Updater"
        case .apiClient: return "API Client"
        case .localServices: return "Local Services"
        case .pdfTools: return "PDF Toolkit"
        case .batchRename: return "Batch Rename"
        case .lanShare: return "LAN QR Share"
        case .screenRecorder: return "Screen Recorder"
        case .inputPeripherals: return "Input & Text Expander"
        case .usbInspector: return "USB / Thunderbolt"
        case .diskLens: return "Disk Lens"
        case .privacyGuard: return "Mic & Cam Guard"
        case .miniCalendar: return "Mini Calendar & Meet"
        }
    }

    public static func moduleSubtitle(_ desc: OmniModuleDescriptor, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return desc.subtitle }
        switch desc.id {
        case .systemMonitor: return "Live CPU, Apple Silicon GPU, memory, disk I/O & battery gauges."
        case .trafficMonitor: return "Interface throughput, session peaks, process bandwidth & TCP connections."
        case .systemCleaner: return "Scan and clean Xcode, Homebrew, npm, user caches & Trash."
        case .keepAwake: return "Prevent Mac display or system sleep indefinitely or on a timer."
        case .screenshot: return "Freeze screen, annotate, pin floating images & offline Vision OCR."
        case .colorPicker: return "Pixel magnifier, HEX/RGB/HSL/SwiftUI copy & WCAG contrast check."
        case .clipboard: return "Deduplicated clipboard history, privacy filters, search & pinned items."
        case .windowManager: return "Halves, thirds, quarters, centering & multi-display window moves."
        case .packetCapture: return "Local HTTP/HTTPS proxy capture, JSON inspect, replay & cURL export."
        case .portManager: return "Inspect listening TCP ports, preview local endpoints & kill processes."
        case .hostsManager: return "Environment /etc/hosts profiles with live preview & 1-click apply."
        case .devTools: return "JSON, Base64, JWT, Timestamp, UUID, Hash, Regex, Diff, Cron & more."
        case .tunnelManager: return "SSH reverse/local port forwarding, SOCKS5 & Cloudflare Quick Tunnels."
        case .translator: return "Instant selection/Option-hover lookup, macOS dictionary & OCR translate."
        case .appUninstaller: return "Find leftovers in ~/Library containers/caches & move safely to Trash."
        case .rightClickHelper: return "Cursor-anchored Finder action menu: new file, terminal & IDE launch."
        case .dropShelf: return "Floating file shelf with shake-to-show gesture & path copying."
        case .imageOptimizer: return "Batch resize, compress & convert PNG / JPEG / HEIC images."
        case .snippets: return "Searchable Git / Docker / Shell command templates with 1-click copy."
        case .focusTimer: return "Pomodoro & deep-work countdown synced to menu bar & Keep Awake."
        case .scratchpad: return "Tot-style quick notes with Markdown preview & inline math evaluator."
        case .appUpdater: return "Scan outdated Homebrew formulas/casks & Sparkle-enabled apps."
        case .apiClient: return "Import cURL, edit headers/body, inspect JSON & export client snippets."
        case .localServices: return "Start/stop Homebrew services & Docker/OrbStack containers in one view."
        case .pdfTools: return "Native zero-dep PDF merge, split by pages & image-to-PDF conversion."
        case .batchRename: return "Regex replace, counters, case conversion & conflict-safe undo."
        case .lanShare: return "Spin up a local QR web portal to transfer files/text with mobile devices."
        case .screenRecorder: return "Stream area/display recordings to MP4 (system audio) or GIF with HUD."
        case .inputPeripherals: return "Per-app input source switching, independent mouse scroll & snippets."
        case .usbInspector: return "Inspect USB / Thunderbolt link speed & USB-C PD wattage."
        case .diskLens: return "Interactive sunburst/bar breakdown to uncover large files & folders."
        case .privacyGuard: return "Monitor live microphone & camera activation and alert on stealth access."
        case .miniCalendar: return "Month grid with week numbers, lunar dates & 1-click meeting join."
        }
    }

    public static func tileTitle(_ tile: PopoverTileID, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return tile.title }
        switch tile {
        case .screenshot: return "Screenshot"
        case .screenshotOCR: return "OCR Text"
        case .screenshotTranslate: return "Snap Translate"
        case .translateSelection: return "Translate"
        case .tunnelManager: return "SSH Tunnel"
        case .rightClickMenu: return "Finder Menu"
        case .colorPicker: return "Color Picker"
        case .clipboard: return "Clipboard"
        case .devJSON: return "JSON Tool"
        case .devTimestamp: return "Timestamp"
        case .portManager: return "Ports"
        case .packetCapture: return "Proxy"
        case .trafficMonitor: return "Traffic"
        case .appUninstaller: return "Uninstaller"
        case .systemCleaner: return "Cleaner"
        case .dropShelf: return "Drop Shelf"
        case .focusTimer: return "Focus"
        case .scratchpad: return "Scratchpad"
        case .appUpdater: return "Updater"
        case .screenRuler: return "Ruler"
        case .apiClient: return "API Client"
        case .pdfTools: return "PDF Tools"
        case .batchRename: return "Rename"
        case .lanShare: return "LAN Share"
        case .localServices: return "Services"
        case .screenRecorder: return "Recorder"
        case .windowSwitcher: return "Windows"
        case .shortcutCheatsheet: return "Shortcuts"
        case .inputPeripherals: return "Input"
        case .usbInspector: return "USB / PD"
        case .diskLens: return "Disk Lens"
        case .miniCalendar: return "Calendar"
        }
    }

    public static func appearanceTitle(_ rawValue: String, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else {
            switch rawValue {
            case "dark": return "深色"
            case "light": return "浅色"
            default: return "跟随系统"
            }
        }
        switch rawValue {
        case "dark": return "Dark"
        case "light": return "Light"
        default: return "System"
        }
    }

    public static func recordingFormatTitle(_ format: ScreenRecordingFormat, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return format.title }
        switch format {
        case .gif: return "GIF"
        case .mp4: return "MP4 Video"
        }
    }

    public static func standaloneTitle(key: String, fallbackZh: String, lang: AppLanguage) -> String {
        guard resolvedLanguage(for: lang) == .en else { return fallbackZh }
        switch key {
        case "systemMonitor": return "System Monitor"
        case "trafficMonitor": return "Traffic & Diagnostics"
        case "systemCleaner": return "System Cleaner"
        case "keepAwake": return "Keep Awake"
        case "colorPicker": return "Color Picker"
        case "clipboard": return "Clipboard History"
        case "windowManager": return "Window Manager"
        case "packetCapture": return "Packet Capture Proxy"
        case "portManager": return "Port & Process Manager"
        case "hostsManager": return "Hosts Switcher"
        case "tunnelManager": return "SSH & Cloudflare Tunnels"
        case "translator": return "Quick Translator"
        case "appUninstaller": return "Deep Uninstaller"
        case "rightClickHelper": return "Finder Action Menu"
        case "imageOptimizer": return "Image Optimizer"
        case "snippets": return "Code Snippets"
        case "focusTimer": return "Focus Timer"
        case "scratchpad": return "Scratchpad Notes"
        case "appUpdater": return "App & Brew Updater"
        case "apiClient": return "API Client"
        case "pdfTools": return "PDF Toolkit"
        case "batchRename": return "Batch Rename"
        case "lanShare": return "LAN QR Share"
        case "localServices": return "Local Services"
        case "screenRecorder": return "Screen Recorder"
        case "inputPeripherals": return "Input & Text Expander"
        case "usbInspector": return "USB / Thunderbolt"
        case "diskLens": return "Disk Lens"
        case "privacyGuard": return "Privacy Guard"
        case "miniCalendar": return "Mini Calendar & Meet"
        case "settings": return "OmniKit Settings"
        case "devJSON": return "JSON Formatter"
        case "devEncoder": return "Encoders"
        case "devJWT": return "JWT Decoder"
        case "devTimestamp": return "Timestamp Converter"
        case "devGenerator": return "UUID / NanoID / Passwords"
        case "devHash": return "Hash & Checksum"
        case "devRegex": return "Regex Tester"
        case "devDiff": return "Text Diff"
        case "devCron": return "Cron Parser"
        case "devNumberBase": return "Base Converter"
        case "devFormatConvert": return "Format Converter"
        case "devQRCode": return "QR Code Studio"
        case "devColorLab": return "Color Lab & WCAG"
        case "devTextInspector": return "Text & Case Inspector"
        case "devMockData": return "Mock Data Generator"
        case "devSubnet": return "IPv4 CIDR Subnet"
        case "devChmod": return "Unix chmod Calculator"
        case "devSQL": return "SQL Formatter"
        case "devJSONPath": return "JSONPath Query"
        case "devCertInspector": return "SSL / PEM Inspector"
        default: return fallbackZh
        }
    }
}
