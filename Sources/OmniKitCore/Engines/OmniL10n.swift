import Foundation
import Observation

public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case zhHans
    case zhHant
    case en
    case ja
    case ko
    case es

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return OmniL10n.tr("跟随系统", "Follow System", lang: OmniL10n.activeLanguage) + " / System"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        }
    }

    public var lprojCode: String {
        switch self {
        case .system: return OmniL10n.resolvedLanguage(for: .system).lprojCode
        case .zhHans: return "zh-Hans"
        case .zhHant: return "zh-Hant"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        case .es: return "es"
        }
    }

    public static let supportedLanguages: [AppLanguage] = [.zhHans, .zhHant, .en, .ja, .ko, .es]
}

private final class OmniCoreBundleAnchor: NSObject {}

@Observable
public final class OmniL10nObserver: @unchecked Sendable {
    public static let shared = OmniL10nObserver()
    public var revision: Int = 0
    private init() {}
}

/// Multi-language localization engine (zh-Hans, zh-Hant, en, ja, ko, es) backed by `.lproj` string catalogs with zero external dependencies.
public enum OmniL10n {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var _activeLanguage: AppLanguage = .system
    private nonisolated(unsafe) static var cachedResourceBundle: Bundle?
    private nonisolated(unsafe) static var cachedLprojBundles: [String: Bundle] = [:]
    private nonisolated(unsafe) static var cachedStringsTables: [String: [String: String]] = [:]

    public static var allSupportedLanguages: [AppLanguage] {
        AppLanguage.supportedLanguages
    }

    public static var activeLanguage: AppLanguage {
        if Thread.isMainThread {
            _ = OmniL10nObserver.shared.revision
        }
        lock.lock()
        defer { lock.unlock() }
        return _activeLanguage
    }

    public static func setActiveLanguage(_ language: AppLanguage) {
        lock.lock()
        _activeLanguage = language
        lock.unlock()
        if Thread.isMainThread {
            OmniL10nObserver.shared.revision &+= 1
        } else {
            DispatchQueue.main.async {
                OmniL10nObserver.shared.revision &+= 1
            }
        }
    }

    public static func resolvedLanguage(
        for preference: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        switch preference {
        case .zhHans, .zhHant, .en, .ja, .ko, .es:
            return preference
        case .system:
            for raw in preferredLanguages {
                let lower = raw.lowercased()
                if lower.hasPrefix("zh-hant")
                    || lower.hasPrefix("zh-tw")
                    || lower.hasPrefix("zh-hk")
                    || lower.hasPrefix("zh-mo") {
                    return .zhHant
                }
                if lower.hasPrefix("zh") {
                    return .zhHans
                }
                if lower.hasPrefix("ja") {
                    return .ja
                }
                if lower.hasPrefix("ko") {
                    return .ko
                }
                if lower.hasPrefix("es") {
                    return .es
                }
                if lower.hasPrefix("en") {
                    return .en
                }
            }
            return .en
        }
    }

    /// Safely resolves OmniKitCore's resource bundle across `.app` bundles, `swift build`, and `swift test` without crashing if relocated.
    public static func coreResourceBundle() -> Bundle? {
        lock.lock()
        if let existing = cachedResourceBundle {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let bundleName = "OmniKit_OmniKitCore.bundle"
        let anchorBundle = Bundle(for: OmniCoreBundleAnchor.self)
        let candidateURLs: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(bundleName, isDirectory: true),
            Bundle.main.bundleURL.appendingPathComponent(bundleName, isDirectory: true),
            anchorBundle.resourceURL?.appendingPathComponent(bundleName, isDirectory: true),
            anchorBundle.bundleURL.appendingPathComponent(bundleName, isDirectory: true),
            anchorBundle.bundleURL.deletingLastPathComponent().appendingPathComponent(bundleName, isDirectory: true),
            URL(fileURLWithPath: ProcessInfo.processInfo.arguments.first ?? "")
                .deletingLastPathComponent()
                .appendingPathComponent(bundleName, isDirectory: true)
        ]

        var found: Bundle?
        for urlOpt in candidateURLs {
            if let url = urlOpt, let b = Bundle(url: url),
               b.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "en") != nil
               || FileManager.default.fileExists(atPath: url.appendingPathComponent("en.lproj/Localizable.strings").path) {
                found = b
                break
            }
        }

        if found == nil {
            for b in Bundle.allBundles {
                if b.bundleURL.lastPathComponent == bundleName {
                    found = b
                    break
                }
                if let sub = b.url(forResource: "OmniKit_OmniKitCore", withExtension: "bundle"),
                   let subBundle = Bundle(url: sub) {
                    found = subBundle
                    break
                }
            }
        }

        #if SWIFT_PACKAGE
        if found == nil {
            // Only consult Bundle.module if running out of SwiftPM build tree where SPM bundle exists next to binary
            let spmExpected = Bundle.main.bundleURL.appendingPathComponent(bundleName).path
            let execExpected = anchorBundle.bundleURL.deletingLastPathComponent().appendingPathComponent(bundleName).path
            if FileManager.default.fileExists(atPath: spmExpected) || FileManager.default.fileExists(atPath: execExpected) {
                found = Bundle.module
            }
        }
        #endif

        if let found {
            lock.lock()
            cachedResourceBundle = found
            lock.unlock()
        }
        return found
    }

    public static func lprojBundle(for lang: AppLanguage) -> Bundle? {
        let code = resolvedLanguage(for: lang).lprojCode
        lock.lock()
        if let cached = cachedLprojBundles[code] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let roots: [Bundle?] = [coreResourceBundle(), Bundle.main]
        for root in roots {
            guard let root else { continue }
            if let path = root.path(forResource: code, ofType: "lproj"),
               let b = Bundle(path: path) {
                lock.lock()
                cachedLprojBundles[code] = b
                lock.unlock()
                return b
            }
            if let url = root.resourceURL?.appendingPathComponent("\(code).lproj", isDirectory: true),
               let b = Bundle(url: url) {
                lock.lock()
                cachedLprojBundles[code] = b
                lock.unlock()
                return b
            }
        }
        return nil
    }

    public static func stringsDictionary(for lang: AppLanguage) -> [String: String] {
        let code = resolvedLanguage(for: lang).lprojCode
        lock.lock()
        if let cached = cachedStringsTables[code] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var dict: [String: String] = [:]
        if let lproj = lprojBundle(for: lang),
           let url = lproj.url(forResource: "Localizable", withExtension: "strings"),
           let loaded = NSDictionary(contentsOf: url) as? [String: String] {
            dict = loaded
        }

        lock.lock()
        cachedStringsTables[code] = dict
        lock.unlock()
        return dict
    }

    /// Look up a Simplified-Chinese source phrase in all 6 languages (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es`).
    public static func loc(_ zhSource: String, lang: AppLanguage? = nil) -> String {
        if Thread.isMainThread {
            _ = OmniL10nObserver.shared.revision
        }
        let resolved = resolvedLanguage(for: lang ?? activeLanguage)
        if resolved == .zhHans {
            return zhSource
        }
        let table = stringsDictionary(for: resolved)
        if let hit = table[zhSource], !hit.isEmpty {
            return hit
        }
        if resolved != .en {
            let enTable = stringsDictionary(for: .en)
            if let enHit = enTable[zhSource], !enHit.isEmpty {
                return enHit
            }
        }
        return zhSource
    }

    /// Format a localized string safely in the active or explicitly specified language.
    public static func locf(_ zhFormat: String, lang: AppLanguage? = nil, _ args: CVarArg...) -> String {
        let template = loc(zhFormat, lang: lang)
        return String(format: template, locale: Locale(identifier: resolvedLanguage(for: lang ?? activeLanguage).lprojCode), arguments: args)
    }

    /// Bilingual helper that also consults `.lproj` catalogs for `zh-Hant`, `ja`, `ko`, and `es`.
    public static func tr(_ zh: String, _ en: String, lang: AppLanguage? = nil) -> String {
        if Thread.isMainThread {
            _ = OmniL10nObserver.shared.revision
        }
        let resolved = resolvedLanguage(for: lang ?? activeLanguage)
        switch resolved {
        case .zhHans:
            return zh
        case .en:
            return en
        case .zhHant, .ja, .ko, .es:
            let table = stringsDictionary(for: resolved)
            if let hit = table[zh], !hit.isEmpty {
                return hit
            }
            if let hitEn = table[en], !hitEn.isEmpty {
                return hitEn
            }
            return en
        case .system:
            return en
        }
    }

    public static func trf(_ zhFormat: String, _ enFormat: String, lang: AppLanguage? = nil, _ args: CVarArg...) -> String {
        let template = tr(zhFormat, enFormat, lang: lang)
        return String(format: template, locale: Locale(identifier: resolvedLanguage(for: lang ?? activeLanguage).lprojCode), arguments: args)
    }

    public static func categoryTitle(_ category: ModuleCategory, lang: AppLanguage? = nil) -> String {
        let en: String
        switch category {
        case .monitor: en = "Monitor & Clean"
        case .visual: en = "Capture & Visual"
        case .productivity: en = "Productivity"
        case .developer: en = "Dev & Network"
        case .files: en = "Files & Apps"
        }
        return tr(category.title, en, lang: lang)
    }

    public static func permissionTitle(_ perm: SystemPermission, lang: AppLanguage? = nil) -> String {
        let en: String
        switch perm {
        case .screenRecording: en = "Screen Recording"
        case .accessibility: en = "Accessibility"
        case .calendar: en = "Calendar Access"
        case .microphone: en = "Microphone"
        }
        return tr(perm.title, en, lang: lang)
    }

    public static func permissionReason(_ perm: SystemPermission, lang: AppLanguage? = nil) -> String {
        let en: String
        switch perm {
        case .screenRecording: en = "Used for region screenshots, recording, OCR text recognition, and floating pins."
        case .accessibility: en = "Used for window snapping, auto-paste, and text expansion."
        case .calendar: en = "Used by Mini Calendar to show today's agenda and 1-click meeting join alerts."
        case .microphone: en = "Used to record microphone narration while screen recording; silent recording works without it."
        }
        return tr(perm.reason, en, lang: lang)
    }

    public static func presetTitle(_ preset: RolePresetKind, lang: AppLanguage? = nil) -> String {
        let en: String
        switch preset {
        case .minimalDaily: en = "Minimal Daily"
        case .fullStackDev: en = "Full-Stack Dev"
        case .designerVisual: en = "Designer & Creator"
        case .allInOne: en = "All-in-One Pro"
        }
        return tr(preset.title, en, lang: lang)
    }

    public static func presetTagline(_ preset: RolePresetKind, lang: AppLanguage? = nil) -> String {
        let en: String
        switch preset {
        case .minimalDaily: en = "Lean & battery-friendly: screenshots, translation, calendar, notes & cleaner."
        case .fullStackDev: en = "Packet proxy, API client, ports, services, Hosts & developer toolbox."
        case .designerVisual: en = "Screenshots, screen recorder, color picker, pixel ruler & image compressor."
        case .allInOne: en = "Enable every OmniKit module across productivity, dev, visual & system tools."
        }
        return tr(preset.tagline, en, lang: lang)
    }

    public static func moduleName(_ desc: OmniModuleDescriptor, lang: AppLanguage? = nil) -> String {
        let en: String
        switch desc.id {
        case .systemMonitor: en = "System Monitor"
        case .trafficMonitor: en = "Traffic Monitor"
        case .systemCleaner: en = "System Cleaner"
        case .keepAwake: en = "Keep Awake"
        case .screenshot: en = "Screenshot & OCR"
        case .colorPicker: en = "Color Picker"
        case .clipboard: en = "Clipboard History"
        case .windowManager: en = "Window Manager"
        case .packetCapture: en = "Packet Capture"
        case .portManager: en = "Port & Process"
        case .hostsManager: en = "Hosts Switcher"
        case .devTools: en = "Developer Toolbox"
        case .tunnelManager: en = "SSH & Tunnels"
        case .translator: en = "Quick Translator"
        case .appUninstaller: en = "Deep Uninstaller"
        case .rightClickHelper: en = "Finder Context Menu"
        case .dropShelf: en = "Drop Shelf"
        case .imageOptimizer: en = "Image Optimizer"
        case .snippets: en = "Code Snippets"
        case .focusTimer: en = "Focus Timer"
        case .scratchpad: en = "Scratchpad Notes"
        case .appUpdater: en = "App & Brew Updater"
        case .apiClient: en = "API Client"
        case .localServices: en = "Local Services"
        case .pdfTools: en = "PDF Toolkit"
        case .batchRename: en = "Batch Rename"
        case .lanShare: en = "LAN QR Share"
        case .screenRecorder: en = "Screen Recorder"
        case .inputPeripherals: en = "Input & Text Expander"
        case .usbInspector: en = "USB / Thunderbolt"
        case .diskLens: en = "Disk Lens"
        case .privacyGuard: en = "Mic & Cam Guard"
        case .miniCalendar: en = "Mini Calendar & Meet"
        case .aiAssistant: en = "AI Assistant"
        }
        return tr(desc.name, en, lang: lang)
    }

    public static func moduleSubtitle(_ desc: OmniModuleDescriptor, lang: AppLanguage? = nil) -> String {
        let en: String
        switch desc.id {
        case .systemMonitor: en = "Live CPU, Apple Silicon GPU, memory, disk I/O & battery gauges."
        case .trafficMonitor: en = "Interface throughput, session peaks, process bandwidth & TCP connections."
        case .systemCleaner: en = "Scan and clean Xcode, Homebrew, npm, user caches & Trash."
        case .keepAwake: en = "Prevent Mac display or system sleep indefinitely or on a timer."
        case .screenshot: en = "Freeze screen, annotate, pin floating images & offline Vision OCR."
        case .colorPicker: en = "Pixel magnifier, HEX/RGB/HSL/SwiftUI copy & WCAG contrast check."
        case .clipboard: en = "Deduplicated clipboard history, privacy filters, search & pinned items."
        case .windowManager: en = "Halves, thirds, quarters, centering & multi-display window moves."
        case .packetCapture: en = "Local HTTP/HTTPS proxy capture, JSON inspect, replay & cURL export."
        case .portManager: en = "Inspect listening TCP ports, preview local endpoints & kill processes."
        case .hostsManager: en = "Environment /etc/hosts profiles with live preview & 1-click apply."
        case .devTools: en = "JSON, Base64, JWT, Timestamp, UUID, Hash, Regex, Diff, Cron & more."
        case .tunnelManager: en = "SSH reverse/local port forwarding, SOCKS5 & Cloudflare Quick Tunnels."
        case .translator: en = "Instant selection/Option-hover lookup, macOS dictionary & OCR translate."
        case .appUninstaller: en = "Find leftovers in ~/Library containers/caches & move safely to Trash."
        case .rightClickHelper: en = "Cursor-anchored Finder action menu: new file, terminal & IDE launch."
        case .dropShelf: en = "Floating file shelf with shake-to-show gesture & path copying."
        case .imageOptimizer: en = "Batch resize, compress & convert PNG / JPEG / HEIC images."
        case .snippets: en = "Searchable Git / Docker / Shell command templates with 1-click copy."
        case .focusTimer: en = "Pomodoro & deep-work countdown synced to menu bar & Keep Awake."
        case .scratchpad: en = "Tot-style quick notes with Markdown preview & inline math evaluator."
        case .appUpdater: en = "Scan outdated Homebrew formulas/casks & Sparkle-enabled apps."
        case .apiClient: en = "Import cURL, edit headers/body, inspect JSON & export client snippets."
        case .localServices: en = "Start/stop Homebrew services & Docker/OrbStack containers in one view."
        case .pdfTools: en = "Native zero-dep PDF merge, split by pages & image-to-PDF conversion."
        case .batchRename: en = "Regex replace, counters, case conversion & conflict-safe undo."
        case .lanShare: en = "Spin up a local QR web portal to transfer files/text with mobile devices."
        case .screenRecorder: en = "Stream area/display recordings to MP4 (system audio) or GIF with HUD."
        case .inputPeripherals: en = "Per-app input source switching, independent mouse scroll & snippets."
        case .usbInspector: en = "Inspect USB / Thunderbolt link speed & USB-C PD wattage."
        case .diskLens: en = "Interactive sunburst/bar breakdown to uncover large files & folders."
        case .privacyGuard: en = "Monitor live microphone & camera activation and alert on stealth access."
        case .miniCalendar: en = "Month grid with week numbers, lunar dates & 1-click meeting join."
        case .aiAssistant: en = "Local Ollama / LM Studio or BYOK OpenAI assistant for text, code & OCR."
        }
        return tr(desc.subtitle, en, lang: lang)
    }

    public static func tileTitle(_ tile: PopoverTileID, lang: AppLanguage? = nil) -> String {
        let en: String
        switch tile {
        case .screenshot: en = "Screenshot"
        case .screenshotOCR: en = "OCR Text"
        case .screenshotTranslate: en = "Snap Translate"
        case .translateSelection: en = "Translate"
        case .tunnelManager: en = "SSH Tunnel"
        case .rightClickMenu: en = "Finder Menu"
        case .colorPicker: en = "Color Picker"
        case .clipboard: en = "Clipboard"
        case .devJSON: en = "JSON Tool"
        case .devTimestamp: en = "Timestamp"
        case .portManager: en = "Ports"
        case .packetCapture: en = "Proxy"
        case .trafficMonitor: en = "Traffic"
        case .appUninstaller: en = "Uninstaller"
        case .systemCleaner: en = "Cleaner"
        case .dropShelf: en = "Drop Shelf"
        case .focusTimer: en = "Focus"
        case .scratchpad: en = "Scratchpad"
        case .appUpdater: en = "Updater"
        case .screenRuler: en = "Ruler"
        case .apiClient: en = "API Client"
        case .pdfTools: en = "PDF Tools"
        case .batchRename: en = "Rename"
        case .lanShare: en = "LAN Share"
        case .localServices: en = "Services"
        case .screenRecorder: en = "Recorder"
        case .windowSwitcher: en = "Windows"
        case .shortcutCheatsheet: en = "Shortcuts"
        case .inputPeripherals: en = "Input"
        case .usbInspector: en = "USB / PD"
        case .diskLens: en = "Disk Lens"
        case .miniCalendar: en = "Calendar"
        case .aiAssistant: en = "AI Assist"
        case .scrollingCapture: en = "Long Capture"
        case .regionWatchTranslate: en = "Live Subtitle"
        }
        return tr(tile.title, en, lang: lang)
    }

    public static func appearanceTitle(_ rawValue: String, lang: AppLanguage? = nil) -> String {
        switch rawValue {
        case "dark": return tr("深色", "Dark", lang: lang)
        case "light": return tr("浅色", "Light", lang: lang)
        default: return tr("跟随系统", "System", lang: lang)
        }
    }

    public static func recordingFormatTitle(_ format: ScreenRecordingFormat, lang: AppLanguage? = nil) -> String {
        switch format {
        case .gif: return tr("GIF 动图", "GIF", lang: lang)
        case .mp4: return tr("MP4 视频", "MP4 Video", lang: lang)
        }
    }

    public static func standaloneTitle(key: String, fallbackZh: String, lang: AppLanguage? = nil) -> String {
        let en: String
        switch key {
        case "systemMonitor": en = "System Monitor"
        case "trafficMonitor": en = "Traffic & Diagnostics"
        case "systemCleaner": en = "System Cleaner"
        case "keepAwake": en = "Keep Awake"
        case "colorPicker": en = "Color Picker"
        case "clipboard": en = "Clipboard History"
        case "windowManager": en = "Window Manager"
        case "packetCapture": en = "Packet Capture Proxy"
        case "portManager": en = "Port & Process Manager"
        case "hostsManager": en = "Hosts Switcher"
        case "tunnelManager": en = "SSH & Cloudflare Tunnels"
        case "translator": en = "Quick Translator"
        case "appUninstaller": en = "Deep Uninstaller"
        case "rightClickHelper": en = "Finder Action Menu"
        case "imageOptimizer": en = "Image Optimizer"
        case "snippets": en = "Code Snippets"
        case "focusTimer": en = "Focus Timer"
        case "scratchpad": en = "Scratchpad Notes"
        case "appUpdater": en = "App & Brew Updater"
        case "apiClient": en = "API Client"
        case "pdfTools": en = "PDF Toolkit"
        case "batchRename": en = "Batch Rename"
        case "lanShare": en = "LAN QR Share"
        case "localServices": en = "Local Services"
        case "screenRecorder": en = "Screen Recorder"
        case "inputPeripherals": en = "Input & Text Expander"
        case "usbInspector": en = "USB / Thunderbolt"
        case "diskLens": en = "Disk Lens"
        case "privacyGuard": en = "Privacy Guard"
        case "miniCalendar": en = "Mini Calendar & Meet"
        case "aiAssistant": en = "AI Assistant"
        case "settings": en = "OmniKit Settings"
        case "devJSON": en = "JSON Formatter"
        case "devEncoder": en = "Encoders"
        case "devJWT": en = "JWT Decoder"
        case "devTimestamp": en = "Timestamp Converter"
        case "devGenerator": en = "UUID / NanoID / Passwords"
        case "devHash": en = "Hash & Checksum"
        case "devRegex": en = "Regex Tester"
        case "devDiff": en = "Text Diff"
        case "devCron": en = "Cron Parser"
        case "devNumberBase": en = "Base Converter"
        case "devFormatConvert": en = "Format Converter"
        case "devQRCode": en = "QR Code Studio"
        case "devColorLab": en = "Color Lab & WCAG"
        case "devTextInspector": en = "Text & Case Inspector"
        case "devMockData": en = "Mock Data Generator"
        case "devSubnet": en = "IPv4 CIDR Subnet"
        case "devChmod": en = "Unix chmod Calculator"
        case "devSQL": en = "SQL Formatter"
        case "devJSONPath": en = "JSONPath Query"
        case "devCertInspector": en = "SSL / PEM Inspector"
        default: en = fallbackZh
        }
        return tr(fallbackZh, en, lang: lang)
    }
}
