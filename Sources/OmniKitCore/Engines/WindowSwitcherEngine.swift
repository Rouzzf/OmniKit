import CoreGraphics
import Foundation

public struct SwitchableWindowItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let windowID: CGWindowID
    public let pid: Int32
    public let appName: String
    public let windowTitle: String
    public let width: Int
    public let height: Int
    public let isOnScreen: Bool

    public init(
        windowID: CGWindowID,
        pid: Int32,
        appName: String,
        windowTitle: String,
        width: Int,
        height: Int,
        isOnScreen: Bool
    ) {
        self.id = "\(pid)_\(windowID)"
        self.windowID = windowID
        self.pid = pid
        self.appName = appName
        self.windowTitle = windowTitle
        self.width = width
        self.height = height
        self.isOnScreen = isOnScreen
    }
}

/// Enumerates and fuzzy-filters windows across all running macOS apps (AltTab-style).
public enum WindowSwitcherEngine {
    public static func enumerateWindows(excludingPID: Int32? = nil) -> [SwitchableWindowItem] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var items: [SwitchableWindowItem] = []
        for info in list {
            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            let pid = (info[kCGWindowOwnerPID as String] as? Int32) ?? 0
            let wid = (info[kCGWindowNumber as String] as? CGWindowID) ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            let appName = (info[kCGWindowOwnerName as String] as? String) ?? ""
            let title = (info[kCGWindowName as String] as? String) ?? ""
            let onScreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false

            guard layer == 0, alpha > 0.05, !appName.isEmpty else { continue }
            if let excludingPID, pid == excludingPID { continue }
            if ["Dock", "Window Server", "Control Center", "Notification Center"].contains(appName) { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.width >= 100,
                  rect.height >= 80 else {
                continue
            }

            let displayTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if displayTitle.isEmpty && !onScreen { continue }

            items.append(SwitchableWindowItem(
                windowID: wid,
                pid: pid,
                appName: appName,
                windowTitle: displayTitle.isEmpty ? appName : displayTitle,
                width: Int(rect.width.rounded()),
                height: Int(rect.height.rounded()),
                isOnScreen: onScreen
            ))
        }
        return items
    }

    public static func filterWindows(_ items: [SwitchableWindowItem], query: String) -> [SwitchableWindowItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.compactMap { item -> (item: SwitchableWindowItem, score: Int)? in
            let s1 = FuzzySearch.score(query: q, candidate: item.windowTitle) ?? 0
            let s2 = FuzzySearch.score(query: q, candidate: item.appName) ?? 0
            let best = max(s1, s2)
            return best > 0 ? (item, best) : nil
        }
        .sorted { $0.score > $1.score }
        .map(\.item)
    }
}
