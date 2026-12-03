import ApplicationServices
import AppKit
import Carbon.HIToolbox
import Foundation

public struct AppMenuShortcutItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let shortcut: String
    public let menuPath: String

    public init(title: String, shortcut: String, menuPath: String) {
        self.id = "\(menuPath)::\(title)::\(shortcut)"
        self.title = title
        self.shortcut = shortcut
        self.menuPath = menuPath
    }
}

public struct AppMenuShortcutGroup: Identifiable, Sendable, Equatable {
    public let id: String
    public let menuTitle: String
    public let items: [AppMenuShortcutItem]

    public init(menuTitle: String, items: [AppMenuShortcutItem]) {
        self.id = menuTitle
        self.menuTitle = menuTitle
        self.items = items
    }
}

/// Scans an application's Accessibility menu bar hierarchy for keyboard shortcuts (KeyClu / CheatSheet-style).
public enum ShortcutCheatsheetEngine {
    /// Converts AXMenuItemCmdChar + kAXMenuItemCmdModifiers bitmask into `⌃⌥⇧⌘K`.
    /// Note: macOS AX bit 3 (`1 << 3 == 8`) means "NO Command modifier" (`kMenuNoCommandModifier`).
    public static func formatMenuShortcut(cmdChar: String?, modifiers: Int, virtualKey: Int? = nil) -> String? {
        let keyLabel: String
        if let ch = cmdChar?.trimmingCharacters(in: .whitespacesAndNewlines), !ch.isEmpty {
            keyLabel = ch.uppercased()
        } else if let vk = virtualKey, let sym = virtualKeySymbol(vk) {
            keyLabel = sym
        } else {
            return nil
        }

        let hasShift = (modifiers & (1 << 0)) != 0
        let hasOption = (modifiers & (1 << 1)) != 0
        let hasControl = (modifiers & (1 << 2)) != 0
        let hasCommand = (modifiers & (1 << 3)) == 0

        var out = ""
        if hasControl { out += "⌃" }
        if hasOption { out += "⌥" }
        if hasShift { out += "⇧" }
        if hasCommand { out += "⌘" }
        guard !out.isEmpty || keyLabel.count > 1 else { return nil }
        return out + keyLabel
    }

    public static func extractMenuShortcuts(for pid: pid_t, maxItems: Int = 280) -> [AppMenuShortcutGroup] {
        let appElem = AXUIElementCreateApplication(pid)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef else {
            return []
        }

        var topChildrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &topChildrenRef) == .success,
              let topItems = topChildrenRef as? [AXUIElement] else {
            return []
        }

        var totalCount = 0
        var groups: [AppMenuShortcutGroup] = []

        for topItem in topItems {
            let menuTitle = stringAttribute(topItem, kAXTitleAttribute as String) ?? ""
            if menuTitle.isEmpty || menuTitle == "Apple" { continue }

            var collected: [AppMenuShortcutItem] = []
            walkMenuElement(topItem, prefix: menuTitle, depth: 0, maxDepth: 4, totalCount: &totalCount, maxItems: maxItems, into: &collected)
            if !collected.isEmpty {
                groups.append(AppMenuShortcutGroup(menuTitle: menuTitle, items: collected))
            }
            if totalCount >= maxItems { break }
        }
        return groups
    }

    private static func walkMenuElement(
        _ element: AXUIElement,
        prefix: String,
        depth: Int,
        maxDepth: Int,
        totalCount: inout Int,
        maxItems: Int,
        into items: inout [AppMenuShortcutItem]
    ) {
        guard depth <= maxDepth, totalCount < maxItems else { return }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return
        }

        for child in children {
            if totalCount >= maxItems { return }
            let role = stringAttribute(child, kAXRoleAttribute as String) ?? ""
            if role == kAXMenuItemRole as String {
                let title = stringAttribute(child, kAXTitleAttribute as String) ?? ""
                let cmdChar = stringAttribute(child, "AXMenuItemCmdChar")
                let mods = intAttribute(child, "AXMenuItemCmdModifiers") ?? 0
                let vk = intAttribute(child, "AXMenuItemCmdVirtualKey")

                if !title.isEmpty, let shortcut = formatMenuShortcut(cmdChar: cmdChar, modifiers: mods, virtualKey: vk) {
                    items.append(AppMenuShortcutItem(title: title, shortcut: shortcut, menuPath: prefix))
                    totalCount += 1
                }

                let nextPrefix = title.isEmpty ? prefix : "\(prefix) › \(title)"
                walkMenuElement(child, prefix: nextPrefix, depth: depth + 1, maxDepth: maxDepth, totalCount: &totalCount, maxItems: maxItems, into: &items)
            } else {
                walkMenuElement(child, prefix: prefix, depth: depth + 1, maxDepth: maxDepth, totalCount: &totalCount, maxItems: maxItems, into: &items)
            }
        }
    }

    private static func stringAttribute(_ el: AXUIElement, _ key: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, key as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func intAttribute(_ el: AXUIElement, _ key: String) -> Int? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, key as CFString, &ref) == .success else { return nil }
        return (ref as? NSNumber)?.intValue
    }

    private static func virtualKeySymbol(_ vk: Int) -> String? {
        switch vk {
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Space: return "Space"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Escape: return "Esc"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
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
        default: return nil
        }
    }
}
