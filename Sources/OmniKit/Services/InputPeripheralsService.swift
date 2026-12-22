import AppKit
import Carbon.HIToolbox
import Foundation
import Observation
import OmniKitCore

private final class ScrollTapBox: @unchecked Sendable {
    let lock = NSLock()
    var config = MouseScrollConfig()
    var tap: CFMachPort?
    var runLoopSource: CFRunLoopSource?

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
    }
}

@Observable
@MainActor
final class InputPeripheralsService {
    private let supportDir: URL
    private let smokeTestMode: Bool
    private let inputRulesURL: URL
    private let textRulesURL: URL
    weak var clipboardMonitor: ClipboardMonitorService?

    var autoSwitchInputEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoSwitchInputEnabled, forKey: Keys.autoSwitchInput)
            syncAppObserver()
        }
    }
    var showSwitchToast: Bool {
        didSet {
            UserDefaults.standard.set(showSwitchToast, forKey: Keys.showSwitchToast)
        }
    }
    var inputRules: [AppInputSourceRule] = []
    private(set) var availableInputSources: [InputSourceDescriptor] = []

    var mouseScrollConfig: MouseScrollConfig {
        didSet {
            saveMouseConfig()
            syncScrollTap()
        }
    }

    var textExpanderEnabled: Bool {
        didSet {
            UserDefaults.standard.set(textExpanderEnabled, forKey: Keys.textExpanderEnabled)
            syncTextExpanderMonitor()
        }
    }
    var snippetExpansionEnabled: Bool {
        didSet {
            UserDefaults.standard.set(snippetExpansionEnabled, forKey: Keys.snippetExpansionEnabled)
            syncTextExpanderMonitor()
        }
    }
    var snippetTriggerPrefix: String {
        didSet {
            let trimmed = snippetTriggerPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolved = trimmed.isEmpty ? ";" : trimmed
            if snippetTriggerPrefix != resolved {
                snippetTriggerPrefix = resolved
                return
            }
            UserDefaults.standard.set(resolved, forKey: Keys.snippetTriggerPrefix)
        }
    }
    var textRules: [TextExpansionRule] = []
    private(set) var tapError: String?
    private var isModuleEnabled: Bool = true
    @ObservationIgnored var snippetsProvider: (() -> [SnippetItem])?

    var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    private static let passwordManagerBundleIDs: Set<String> = [
        "com.1password.1password",
        "com.apple.Passwords",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc"
    ]

    @ObservationIgnored private var appActivateObserver: NSObjectProtocol?
    @ObservationIgnored private var keyDownGlobalMonitor: Any?
    @ObservationIgnored private var typedBuffer = ""
    @ObservationIgnored private var lastFrontmostBundleID = ""
    @ObservationIgnored private var isApplyingExpansion = false
    @ObservationIgnored private let scrollTapBox = ScrollTapBox()

    private enum Keys {
        static let autoSwitchInput = "omnikit.input.autoSwitch"
        static let showSwitchToast = "omnikit.input.showToast"
        static let mouseScrollConfig = "omnikit.mouse.scrollConfig"
        static let textExpanderEnabled = "omnikit.textExpander.enabled"
        static let snippetExpansionEnabled = "omnikit.textExpander.snippetsEnabled"
        static let snippetTriggerPrefix = "omnikit.textExpander.snippetPrefix"
    }

    init(storageDirectory: URL, smokeTestMode: Bool = false) {
        self.supportDir = storageDirectory
        self.smokeTestMode = smokeTestMode
        self.inputRulesURL = storageDirectory.appendingPathComponent("input_source_rules.json")
        self.textRulesURL = storageDirectory.appendingPathComponent("text_expander_rules.json")

        let defaults = UserDefaults.standard
        self.autoSwitchInputEnabled = defaults.object(forKey: Keys.autoSwitchInput) as? Bool ?? false
        self.showSwitchToast = defaults.object(forKey: Keys.showSwitchToast) as? Bool ?? false
        self.textExpanderEnabled = defaults.object(forKey: Keys.textExpanderEnabled) as? Bool ?? false
        self.snippetExpansionEnabled = defaults.object(forKey: Keys.snippetExpansionEnabled) as? Bool ?? false
        self.snippetTriggerPrefix = defaults.string(forKey: Keys.snippetTriggerPrefix) ?? ";"

        if let raw = defaults.data(forKey: Keys.mouseScrollConfig),
           let decoded = try? JSONDecoder().decode(MouseScrollConfig.self, from: raw) {
            self.mouseScrollConfig = decoded
        } else {
            self.mouseScrollConfig = MouseScrollConfig()
        }

        if !smokeTestMode {
            refreshInputSources()
            loadInputRules()
            loadTextRules()
            syncAppObserver()
            syncScrollTap()
            syncTextExpanderMonitor()
        } else {
            textRules = TextExpanderEngine.defaultRules
        }
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if !enabled {
            if let appActivateObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(appActivateObserver)
                self.appActivateObserver = nil
            }
            teardownScrollTap()
            syncTextExpanderMonitor()
        } else {
            syncAppObserver()
            syncScrollTap()
            syncTextExpanderMonitor()
        }
    }

    func refreshMonitorsForCurrentPermissions() {
        syncScrollTap()
        syncTextExpanderMonitor()
    }

    func shutdown() {
        typedBuffer = ""
        if let appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivateObserver)
            self.appActivateObserver = nil
        }
        if let keyDownGlobalMonitor {
            NSEvent.removeMonitor(keyDownGlobalMonitor)
            self.keyDownGlobalMonitor = nil
        }
        teardownScrollTap()
    }

    // MARK: - Input Sources

    func refreshInputSources() {
        availableInputSources = InputSourceEngine.listSelectableInputSources()
    }

    func addInputRule(_ rule: AppInputSourceRule) {
        inputRules.removeAll { $0.bundleID == rule.bundleID }
        inputRules.insert(rule, at: 0)
        saveInputRules()
    }

    func removeInputRule(id: UUID) {
        inputRules.removeAll { $0.id == id }
        saveInputRules()
    }

    private func loadInputRules() {
        if let data = try? Data(contentsOf: inputRulesURL),
           let decoded = try? JSONDecoder().decode([AppInputSourceRule].self, from: data) {
            inputRules = decoded
            return
        }
        let ascii = availableInputSources.first { $0.isASCIICapable }
        inputRules = InputSourceEngine.defaultRules(asciiSource: ascii)
        saveInputRules()
    }

    private func saveInputRules() {
        if let data = try? JSONEncoder().encode(inputRules) {
            try? data.write(to: inputRulesURL, options: .atomic)
        }
    }

    private func syncAppObserver() {
        if let appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivateObserver)
            self.appActivateObserver = nil
        }
        guard isModuleEnabled && autoSwitchInputEnabled && !smokeTestMode else { return }

        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self, let bundleID else { return }
                if let rule = self.inputRules.first(where: { $0.bundleID == bundleID }) {
                    let current = InputSourceEngine.currentInputSource()?.id
                    if current != rule.inputSourceID {
                        if InputSourceEngine.selectInputSource(id: rule.inputSourceID), self.showSwitchToast {
                            ToastHUDController.shared.show(
                                message: OmniL10n.locf("输入法已切换为「%@」", "\(rule.inputSourceName)"),
                                symbol: "keyboard",
                                accent: .blue
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Mouse Wheel Enhancer

    private func saveMouseConfig() {
        if let data = try? JSONEncoder().encode(mouseScrollConfig) {
            UserDefaults.standard.set(data, forKey: Keys.mouseScrollConfig)
        }
    }

    private func syncScrollTap() {
        scrollTapBox.lock.lock()
        scrollTapBox.config = mouseScrollConfig
        scrollTapBox.lock.unlock()

        guard isModuleEnabled, !smokeTestMode, mouseScrollConfig.enabled else {
            teardownScrollTap()
            tapError = nil
            return
        }
        if scrollTapBox.tap != nil { return }

        guard AXIsProcessTrusted() else {
            tapError = OmniL10n.loc("需要「辅助功能」权限以接管外接鼠标滚轮事件")
            return
        }

        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(scrollTapBox).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let box = Unmanaged<ScrollTapBox>.fromOpaque(userInfo).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = box.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }

            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            box.lock.lock()
            let cfg = box.config
            box.lock.unlock()

            let dy = event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
            let dx = event.getDoubleValueField(.scrollWheelEventDeltaAxis2)
            let transformed = MouseScrollEngine.transformWheelDelta(
                deltaY: dy,
                deltaX: dx,
                isContinuous: isContinuous,
                config: cfg
            )
            if transformed.modified {
                event.setDoubleValueField(.scrollWheelEventDeltaAxis1, value: transformed.y)
                event.setDoubleValueField(.scrollWheelEventDeltaAxis2, value: transformed.x)
                let ptY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
                let ptX = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
                if ptY != 0 {
                    event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: cfg.reverseExternalWheelY ? -ptY * cfg.speedMultiplier : ptY * cfg.speedMultiplier)
                }
                if ptX != 0 {
                    event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: cfg.reverseExternalWheelX ? -ptX * cfg.speedMultiplier : ptX * cfg.speedMultiplier)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            tapError = OmniL10n.loc("创建鼠标滚轮监听器失败，请在系统设置确认「辅助功能」授权")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        scrollTapBox.tap = tap
        scrollTapBox.runLoopSource = source
        tapError = nil
    }

    private func teardownScrollTap() {
        if let source = scrollTapBox.runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            scrollTapBox.runLoopSource = nil
        }
        if let tap = scrollTapBox.tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            scrollTapBox.tap = nil
        }
    }

    // MARK: - Text Expander

    func addTextRule(_ rule: TextExpansionRule) {
        textRules.removeAll { $0.id == rule.id || $0.trigger == rule.trigger }
        textRules.insert(rule, at: 0)
        saveTextRules()
    }

    func updateTextRule(_ rule: TextExpansionRule) {
        if let idx = textRules.firstIndex(where: { $0.id == rule.id }) {
            textRules[idx] = rule
            saveTextRules()
        } else {
            addTextRule(rule)
        }
    }

    func toggleTextRule(id: UUID) {
        guard let idx = textRules.firstIndex(where: { $0.id == id }) else { return }
        textRules[idx].isEnabled.toggle()
        saveTextRules()
    }

    func removeTextRule(id: UUID) {
        textRules.removeAll { $0.id == id }
        saveTextRules()
    }

    func replaceTextRules(_ rules: [TextExpansionRule]) {
        textRules = rules
        saveTextRules()
    }

    private func loadTextRules() {
        if let data = try? Data(contentsOf: textRulesURL),
           let decoded = try? JSONDecoder().decode([TextExpansionRule].self, from: data) {
            textRules = decoded
            return
        }
        textRules = TextExpanderEngine.defaultRules
        saveTextRules()
    }

    private func saveTextRules() {
        if let data = try? JSONEncoder().encode(textRules) {
            try? data.write(to: textRulesURL, options: .atomic)
        }
    }

    private func syncTextExpanderMonitor() {
        if let keyDownGlobalMonitor {
            NSEvent.removeMonitor(keyDownGlobalMonitor)
            self.keyDownGlobalMonitor = nil
        }
        let shouldRun = (isModuleEnabled && textExpanderEnabled) || snippetExpansionEnabled
        guard !smokeTestMode, shouldRun, AXIsProcessTrusted() else { return }

        keyDownGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let chars = event.characters
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let keyCode = event.keyCode
            Task { @MainActor [weak self] in
                self?.handleGlobalKey(characters: chars, flags: flags, keyCode: keyCode)
            }
        }
    }

    private static func isFocusedElementSecureTextField() -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
              let focused = focusedObj,
              CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            return false
        }
        let axEl = focused as! AXUIElement
        var subroleObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axEl, kAXSubroleAttribute as CFString, &subroleObj) == .success,
              let subrole = subroleObj as? String else {
            return false
        }
        return subrole == (kAXSecureTextFieldSubrole as String)
    }

    private func handleGlobalKey(characters: String?, flags: NSEvent.ModifierFlags, keyCode: UInt16) {
        let shouldRun = (isModuleEnabled && textExpanderEnabled) || snippetExpansionEnabled
        guard shouldRun, !isApplyingExpansion else { return }
        guard !IsSecureEventInputEnabled() else {
            typedBuffer = ""
            return
        }
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if frontBundle != lastFrontmostBundleID {
            typedBuffer = ""
            lastFrontmostBundleID = frontBundle
        }
        if frontBundle == Bundle.main.bundleIdentifier || Self.passwordManagerBundleIDs.contains(frontBundle) {
            typedBuffer = ""
            return
        }
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            typedBuffer = ""
            return
        }
        if keyCode == 51 { // Backspace
            if !typedBuffer.isEmpty { typedBuffer.removeLast() }
            return
        }
        if [36, 76, 48, 53, 123, 124, 125, 126].contains(keyCode) { // Return, Enter, Tab, Esc, Arrows
            typedBuffer = ""
            return
        }
        guard let chars = characters, !chars.isEmpty,
              chars.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 0x20 && $0.value <= 0x7E }) else {
            return
        }
        typedBuffer.append(chars)
        if typedBuffer.count > 48 {
            typedBuffer = String(typedBuffer.suffix(48))
        }

        if isModuleEnabled && textExpanderEnabled,
           let rule = textRules.first(where: { $0.isEnabled && !$0.trigger.isEmpty && typedBuffer.hasSuffix($0.trigger) }) {
            guard !Self.isFocusedElementSecureTextField() else {
                typedBuffer = ""
                return
            }
            typedBuffer = ""
            let clipText = rule.expansion.contains("{{clipboard}}") ? (NSPasteboard.general.string(forType: .string) ?? "") : ""
            let rendered = TextExpanderEngine.expandTemplate(rule.expansion, clipboardText: clipText)
            performTextReplacement(
                triggerLength: rule.trigger.count,
                replacement: rendered.text,
                cursorOffsetFromEnd: rendered.cursorOffsetFromEnd ?? 0
            )
            return
        }
        if snippetExpansionEnabled,
           let snippetMatch = TextExpanderEngine.matchTrigger(
               in: typedBuffer,
               snippets: snippetsProvider?() ?? [],
               defaultPrefix: snippetTriggerPrefix
           ) {
            guard !Self.isFocusedElementSecureTextField() else {
                typedBuffer = ""
                return
            }
            typedBuffer = ""
            let clipText = snippetMatch.snippet.content.contains("{{clipboard}}") ? (NSPasteboard.general.string(forType: .string) ?? "") : ""
            let rendered = TextExpanderEngine.expandTemplate(snippetMatch.snippet.content, clipboardText: clipText)
            performTextReplacement(
                triggerLength: snippetMatch.triggerLength,
                replacement: rendered.text,
                cursorOffsetFromEnd: rendered.cursorOffsetFromEnd ?? 0
            )
        }
    }

    private func performTextReplacement(triggerLength: Int, replacement: String, cursorOffsetFromEnd: Int = 0) {
        isApplyingExpansion = true
        let pb = NSPasteboard.general
        let hadExistingItems = !(pb.pasteboardItems ?? []).isEmpty
        let savedItems = Self.snapshotPasteboardItems(pb)
        let clipMon = clipboardMonitor

        clipMon?.isSuppressed = true

        // Delete typed trigger characters with a clean private event source so held Shift doesn't leak
        let src = CGEventSource(stateID: .privateState)
        for _ in 0..<triggerLength {
            if let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Delete), keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Delete), keyDown: false) {
                down.flags = []
                up.flags = []
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }

        pb.clearContents()
        pb.setString(replacement, forType: .string)
        let swapChangeCount = pb.changeCount

        let leftSteps = min(256, max(0, cursorOffsetFromEnd))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self, weak clipMon] in
            let vDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            vDown?.flags = .maskCommand
            let vUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            vUp?.flags = .maskCommand
            vDown?.post(tap: .cghidEventTap)
            vUp?.post(tap: .cghidEventTap)

            if leftSteps > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    for _ in 0..<leftSteps {
                        if let lDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: true),
                           let lUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: false) {
                            lDown.flags = []
                            lUp.flags = []
                            lDown.post(tap: .cghidEventTap)
                            lUp.post(tap: .cghidEventTap)
                        }
                    }
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self, weak clipMon] in
                if pb.changeCount == swapChangeCount && (!savedItems.isEmpty || !hadExistingItems) {
                    Self.restorePasteboardItems(savedItems, to: pb)
                }
                clipMon?.syncChangeCount()
                clipMon?.isSuppressed = false
                self?.isApplyingExpansion = false
            }
        }
    }

    private static func snapshotPasteboardItems(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.compactMap { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict.isEmpty ? nil : dict
        }
    }

    private static func restorePasteboardItems(_ snapshot: [[NSPasteboard.PasteboardType: Data]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }
        let restored: [NSPasteboardItem] = snapshot.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restored)
    }
}
