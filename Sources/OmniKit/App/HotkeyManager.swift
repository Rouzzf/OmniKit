import AppKit
import Carbon.HIToolbox
import Foundation
import Observation
import OmniKitCore

struct HotkeyCombo: Codable, Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    var displayLabel: String {
        var mod = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { mod += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { mod += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { mod += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { mod += "⌘" }
        return mod + Self.keySymbol(for: keyCode)
    }

    static func fromNSEvent(_ event: NSEvent) -> HotkeyCombo? {
        guard !event.isARepeat else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbonMods: UInt32 = 0
        if flags.contains(.control) { carbonMods |= UInt32(controlKey) }
        if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
        if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
        if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }
        // Require at least one of ⌘ / ⌥ / ⌃ so Shift-only cannot hijack normal uppercase typing
        let primaryMask = UInt32(controlKey | optionKey | cmdKey)
        guard (carbonMods & primaryMask) != 0 else { return nil }
        return HotkeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
    }

    static func keySymbol(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "Esc"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key(\(keyCode))"
        }
    }
}

enum HotkeyAction: UInt32, CaseIterable {
    case commandPalette = 1
    case screenshotInteractive = 2
    case screenshotOCR = 3
    case clipboardPicker = 4
    case colorPicker = 5
    case dropShelf = 6
    case trafficMonitor = 7
    case packetCapture = 8
    case windowLeftHalf = 10
    case windowRightHalf = 11
    case windowTopHalf = 12
    case windowBottomHalf = 13
    case windowMaximize = 14
    case windowCenter = 15
    case translateSelection = 16
    case rightClickMenu = 17
    case tunnelManager = 18
    case screenshotTranslate = 19
    case scratchpad = 20
    case focusTimer = 21
    case screenRuler = 22
    case windowSwitcher = 23
    case shortcutCheatsheet = 24
    case screenRecorder = 25
    case toggleKeystrokeHUD = 26
    case miniCalendar = 27
    case aiAssistant = 28
    case scrollingCapture = 29
    case regionWatchTranslate = 30
    case inPlaceTranslate = 31

    var requiredModule: ModuleID? {
        switch self {
        case .commandPalette, .shortcutCheatsheet: return nil
        case .screenRecorder, .toggleKeystrokeHUD: return .screenRecorder
        case .screenshotInteractive, .screenshotOCR, .screenRuler, .scrollingCapture: return .screenshot
        case .clipboardPicker: return .clipboard
        case .colorPicker: return .colorPicker
        case .dropShelf: return .dropShelf
        case .trafficMonitor: return .trafficMonitor
        case .packetCapture: return .packetCapture
        case .translateSelection, .screenshotTranslate, .regionWatchTranslate, .inPlaceTranslate: return .translator
        case .rightClickMenu: return .rightClickHelper
        case .tunnelManager: return .tunnelManager
        case .scratchpad: return .scratchpad
        case .focusTimer: return .focusTimer
        case .miniCalendar: return .miniCalendar
        case .aiAssistant: return .aiAssistant
        case .windowLeftHalf, .windowRightHalf, .windowTopHalf, .windowBottomHalf, .windowMaximize, .windowCenter, .windowSwitcher:
            return .windowManager
        }
    }

    var defaultCombo: HotkeyCombo {
        switch self {
        case .commandPalette:
            return HotkeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey))
        case .screenshotInteractive:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(controlKey | shiftKey))
        case .screenshotOCR:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_O), carbonModifiers: UInt32(controlKey | shiftKey))
        case .clipboardPicker:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(controlKey | shiftKey))
        case .colorPicker:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(controlKey | shiftKey))
        case .dropShelf:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: UInt32(controlKey | shiftKey))
        case .trafficMonitor:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_N), carbonModifiers: UInt32(controlKey | shiftKey))
        case .packetCapture:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_X), carbonModifiers: UInt32(controlKey | shiftKey))
        case .translateSelection:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: UInt32(controlKey | optionKey))
        case .screenshotTranslate:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: UInt32(controlKey | optionKey))
        case .rightClickMenu:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: UInt32(controlKey | optionKey))
        case .tunnelManager:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(controlKey | shiftKey))
        case .scratchpad:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_N), carbonModifiers: UInt32(controlKey | optionKey))
        case .focusTimer:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_F), carbonModifiers: UInt32(controlKey | optionKey))
        case .screenRuler:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_M), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowSwitcher:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_W), carbonModifiers: UInt32(controlKey | optionKey))
        case .shortcutCheatsheet:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_Slash), carbonModifiers: UInt32(controlKey | optionKey))
        case .screenRecorder:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: UInt32(controlKey | shiftKey))
        case .toggleKeystrokeHUD:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_K), carbonModifiers: UInt32(controlKey | optionKey))
        case .miniCalendar:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: UInt32(optionKey | cmdKey))
        case .aiAssistant:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_I), carbonModifiers: UInt32(controlKey | shiftKey))
        case .scrollingCapture:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_L), carbonModifiers: UInt32(controlKey | optionKey))
        case .regionWatchTranslate:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(controlKey | optionKey))
        case .inPlaceTranslate:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_E), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowLeftHalf:
            return HotkeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowRightHalf:
            return HotkeyCombo(keyCode: UInt32(kVK_RightArrow), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowTopHalf:
            return HotkeyCombo(keyCode: UInt32(kVK_UpArrow), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowBottomHalf:
            return HotkeyCombo(keyCode: UInt32(kVK_DownArrow), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowMaximize:
            return HotkeyCombo(keyCode: UInt32(kVK_Return), carbonModifiers: UInt32(controlKey | optionKey))
        case .windowCenter:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: UInt32(controlKey | optionKey))
        }
    }

    var title: String {
        switch self {
        case .commandPalette: return OmniL10n.loc("打开命令面板")
        case .screenshotInteractive: return OmniL10n.loc("区域截图与标注")
        case .screenshotOCR: return OmniL10n.loc("截屏文字识别 (OCR)")
        case .clipboardPicker: return OmniL10n.loc("剪贴板快速拾取")
        case .colorPicker: return OmniL10n.loc("屏幕取色")
        case .dropShelf: return OmniL10n.loc("文件拖拽中转站")
        case .trafficMonitor: return OmniL10n.loc("打开流量监控")
        case .packetCapture: return OmniL10n.loc("打开简易抓包")
        case .windowLeftHalf: return OmniL10n.loc("窗口左半屏")
        case .windowRightHalf: return OmniL10n.loc("窗口右半屏")
        case .windowTopHalf: return OmniL10n.loc("窗口上半屏")
        case .windowBottomHalf: return OmniL10n.loc("窗口下半屏")
        case .windowMaximize: return OmniL10n.loc("窗口最大化")
        case .windowCenter: return OmniL10n.loc("窗口居中")
        case .translateSelection: return OmniL10n.loc("划词翻译")
        case .screenshotTranslate: return OmniL10n.loc("一步截图直译")
        case .rightClickMenu: return OmniL10n.loc("访达超级右键菜单")
        case .tunnelManager: return OmniL10n.loc("打开内网穿透 & 隧道")
        case .scratchpad: return OmniL10n.loc("悬浮灵感便签")
        case .focusTimer: return OmniL10n.loc("番茄专注计时器")
        case .screenRuler: return OmniL10n.loc("屏幕像素标尺")
        case .windowSwitcher: return OmniL10n.loc("窗口级切换器 (AltTab)")
        case .shortcutCheatsheet: return OmniL10n.loc("当前 App 快捷键速查")
        case .screenRecorder: return OmniL10n.loc("区域录屏面板 (GIF / MP4)")
        case .toggleKeystrokeHUD: return OmniL10n.loc("屏幕按键回显开关 (KeyCastr)")
        case .miniCalendar: return OmniL10n.loc("极简日历 & 会议提醒")
        case .aiAssistant: return OmniL10n.loc("AI 智能助手")
        case .scrollingCapture: return OmniL10n.loc("滚动长截图")
        case .regionWatchTranslate: return OmniL10n.loc("区域持续翻译")
        case .inPlaceTranslate: return OmniL10n.loc("输入框内就地翻译")
        }
    }
}

private final class HotkeyStorage {
    var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    var eventHandlerRef: EventHandlerRef?

    deinit {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}

@Observable
@MainActor
final class HotkeyManager {
    @ObservationIgnored private let storage = HotkeyStorage()
    private let signature: OSType = 0x4F4D4E49 // 'OMNI'
    private let overridesKey = "omnikit.hotkeyOverrides"
    private let disabledKey = "omnikit.disabledHotkeys"

    private(set) var customOverrides: [UInt32: HotkeyCombo] = [:]
    private(set) var disabledActions: Set<UInt32> = []
    private(set) var failedActions: Set<UInt32> = []
    var onTrigger: ((HotkeyAction) -> Void)?

    init() {
        loadOverrides()
        loadDisabledActions()
        installEventHandler()
    }

    func combo(for action: HotkeyAction) -> HotkeyCombo {
        customOverrides[action.rawValue] ?? action.defaultCombo
    }

    func isDisabled(_ action: HotkeyAction) -> Bool {
        disabledActions.contains(action.rawValue)
    }

    func setDisabled(_ disabled: Bool, for action: HotkeyAction, isModuleEnabled: (ModuleID) -> Bool) {
        if disabled {
            disabledActions.insert(action.rawValue)
        } else {
            disabledActions.remove(action.rawValue)
        }
        saveDisabledActions()
        _ = syncRegistrations(isModuleEnabled: isModuleEnabled)
    }

    func displayLabel(for action: HotkeyAction) -> String {
        combo(for: action).displayLabel
    }

    func activeDisplayLabel(for action: HotkeyAction) -> String? {
        isDisabled(action) ? nil : combo(for: action).displayLabel
    }

    @discardableResult
    func setCustomCombo(_ combo: HotkeyCombo, for action: HotkeyAction, isModuleEnabled: (ModuleID) -> Bool) -> String? {
        for other in HotkeyAction.allCases where other != action {
            if isDisabled(other) { continue }
            if let mod = other.requiredModule, !isModuleEnabled(mod) { continue }
            if self.combo(for: other) == combo {
                return OmniL10n.locf("快捷键 %@ 已被「%@」占用", "\(combo.displayLabel)", "\(other.title)")
            }
        }

        let previousOverride = customOverrides[action.rawValue]
        let wasDisabled = disabledActions.contains(action.rawValue)
        disabledActions.remove(action.rawValue)
        saveDisabledActions()
        customOverrides[action.rawValue] = combo
        let failed = syncRegistrations(isModuleEnabled: isModuleEnabled)
        if failed.contains(action) {
            if let previousOverride {
                customOverrides[action.rawValue] = previousOverride
            } else {
                customOverrides.removeValue(forKey: action.rawValue)
            }
            if wasDisabled {
                disabledActions.insert(action.rawValue)
                saveDisabledActions()
            }
            _ = syncRegistrations(isModuleEnabled: isModuleEnabled)
            return OmniL10n.locf("快捷键 %@ 已被系统或其他应用占用，注册失败", "\(combo.displayLabel)")
        }

        saveOverrides()
        return nil
    }

    func resetAllToDefaults(isModuleEnabled: (ModuleID) -> Bool) {
        customOverrides.removeAll()
        disabledActions.removeAll()
        UserDefaults.standard.removeObject(forKey: overridesKey)
        UserDefaults.standard.removeObject(forKey: disabledKey)
        _ = syncRegistrations(isModuleEnabled: isModuleEnabled)
    }

    @discardableResult
    func syncRegistrations(isModuleEnabled: (ModuleID) -> Bool) -> [HotkeyAction] {
        unregisterAll()
        var failed: [HotkeyAction] = []
        for action in HotkeyAction.allCases {
            if disabledActions.contains(action.rawValue) {
                continue
            }
            if let module = action.requiredModule, !isModuleEnabled(module) {
                continue
            }
            if !register(action) {
                failed.append(action)
            }
        }
        failedActions = Set(failed.map(\.rawValue))
        return failed
    }

    func exportBackupEntries() -> ([HotkeyBackupEntry], [UInt32]) {
        let entries = customOverrides.map {
            HotkeyBackupEntry(actionRawValue: $0.key, keyCode: $0.value.keyCode, carbonModifiers: $0.value.carbonModifiers)
        }.sorted { $0.actionRawValue < $1.actionRawValue }
        return (entries, Array(disabledActions).sorted())
    }

    func applyBackupEntries(_ entries: [HotkeyBackupEntry]?, disabled: [UInt32]?, isModuleEnabled: (ModuleID) -> Bool) {
        if let entries {
            var map: [UInt32: HotkeyCombo] = [:]
            for item in entries {
                map[item.actionRawValue] = HotkeyCombo(keyCode: item.keyCode, carbonModifiers: item.carbonModifiers)
            }
            customOverrides = map
            saveOverrides()
        }
        if let disabled {
            disabledActions = Set(disabled)
            saveDisabledActions()
        }
        _ = syncRegistrations(isModuleEnabled: isModuleEnabled)
    }

    func unregisterAll() {
        for (_, ref) in storage.hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        storage.hotKeyRefs.removeAll()
    }

    @discardableResult
    private func register(_ action: HotkeyAction) -> Bool {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
        let activeCombo = combo(for: action)
        let status = RegisterEventHotKey(
            activeCombo.keyCode,
            activeCombo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let ref = hotKeyRef {
            storage.hotKeyRefs[action.rawValue] = ref
            return true
        }
        return false
    }

    private func loadOverrides() {
        guard let data = UserDefaults.standard.data(forKey: overridesKey),
              let decoded = try? JSONDecoder().decode([String: HotkeyCombo].self, from: data) else {
            return
        }
        var map: [UInt32: HotkeyCombo] = [:]
        for (k, v) in decoded {
            if let raw = UInt32(k) {
                map[raw] = v
            }
        }
        customOverrides = map
    }

    private func loadDisabledActions() {
        if let saved = UserDefaults.standard.array(forKey: disabledKey) as? [NSNumber] {
            disabledActions = Set(saved.map { $0.uint32Value })
        }
    }

    private func saveDisabledActions() {
        UserDefaults.standard.set(disabledActions.map { NSNumber(value: $0) }, forKey: disabledKey)
    }

    private func saveOverrides() {
        var encodedMap: [String: HotkeyCombo] = [:]
        for (k, v) in customOverrides {
            encodedMap[String(k)] = v
        }
        if let data = try? JSONEncoder().encode(encodedMap) {
            UserDefaults.standard.set(data, forKey: overridesKey)
        }
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData in
                guard let eventRef, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr else { return err }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                guard hotKeyID.signature == manager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let rawId = hotKeyID.id
                Task { @MainActor in
                    if let action = HotkeyAction(rawValue: rawId) {
                        manager.onTrigger?(action)
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &storage.eventHandlerRef
        )
    }
}
