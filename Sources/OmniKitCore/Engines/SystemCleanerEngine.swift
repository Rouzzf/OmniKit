import Foundation

public struct CleanableSubItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let sizeBytes: UInt64
    public var isSelected: Bool

    public init(url: URL, name: String? = nil, sizeBytes: UInt64, isSelected: Bool = true) {
        self.id = url.path
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.sizeBytes = sizeBytes
        self.isSelected = isSelected
    }
}

public enum CleanerSafetyLevel: String, Codable, Sendable, Equatable {
    case safe
    case caution
    case irreversible

    public static func infer(from safetyTag: String) -> CleanerSafetyLevel {
        switch safetyTag {
        case "不可恢复": return .irreversible
        case "需重编译", "需重下", "可重建": return .caution
        default: return .safe
        }
    }
}

public struct CleanableCategory: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let sfSymbol: String
    public let accentHex: String
    public let safetyTag: String
    public let safetyLevel: CleanerSafetyLevel
    public let paths: [URL]
    public var totalBytes: UInt64
    public var itemCount: Int
    public var subItems: [CleanableSubItem]
    public var isSelected: Bool

    public init(
        id: String,
        name: String,
        subtitle: String,
        sfSymbol: String,
        accentHex: String,
        safetyTag: String = "安全",
        safetyLevel: CleanerSafetyLevel? = nil,
        paths: [URL],
        totalBytes: UInt64 = 0,
        itemCount: Int = 0,
        subItems: [CleanableSubItem] = [],
        isSelected: Bool = true
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.sfSymbol = sfSymbol
        self.accentHex = accentHex
        self.safetyTag = safetyTag
        self.safetyLevel = safetyLevel ?? CleanerSafetyLevel.infer(from: safetyTag)
        self.paths = paths
        self.totalBytes = totalBytes
        self.itemCount = itemCount
        self.subItems = subItems
        self.isSelected = isSelected
    }
}

public enum SystemCleanerEngine {
    /// Top-level `~/Library/Caches` entries owned by `browser_caches` and `dev_pkg_caches`,
    /// excluded from `user_caches` so sizes aren't double-counted and unchecked categories are preserved.
    private static let excludedUserCacheNames: Set<String> = [
        "Google",
        "com.apple.Safari",
        "Microsoft Edge",
        "company.thebrowser.Browser",
        "BraveSoftware",
        "Firefox",
        "Homebrew",
        "org.swift.swiftpm",
        "CocoaPods",
        "Yarn",
        "pip",
        "uv"
    ]

    public static func defaultCategories(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [CleanableCategory] {
        let library = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        return [
            CleanableCategory(
                id: "user_caches",
                name: "用户应用缓存",
                subtitle: "~/Library/Caches 下的临时缓存文件",
                sfSymbol: "folder.badge.gearshape",
                accentHex: "#0A84FF",
                safetyTag: "安全",
                paths: [library.appendingPathComponent("Caches", isDirectory: true)],
                isSelected: true
            ),
            CleanableCategory(
                id: "browser_caches",
                name: "浏览器缓存",
                subtitle: "Chrome / Safari / Edge / Arc / Brave / Firefox 网页缓存",
                sfSymbol: "globe",
                accentHex: "#32ADE6",
                safetyTag: "安全",
                paths: [
                    library.appendingPathComponent("Caches/Google/Chrome", isDirectory: true),
                    library.appendingPathComponent("Caches/com.apple.Safari", isDirectory: true),
                    library.appendingPathComponent("Caches/Microsoft Edge", isDirectory: true),
                    library.appendingPathComponent("Caches/company.thebrowser.Browser", isDirectory: true),
                    library.appendingPathComponent("Caches/BraveSoftware/Brave-Browser", isDirectory: true),
                    library.appendingPathComponent("Caches/Firefox", isDirectory: true)
                ],
                isSelected: true
            ),
            CleanableCategory(
                id: "user_logs",
                name: "系统与应用日志",
                subtitle: "~/Library/Logs 与崩溃诊断日志",
                sfSymbol: "doc.text.magnifyingglass",
                accentHex: "#64D2FF",
                safetyTag: "安全",
                paths: [library.appendingPathComponent("Logs", isDirectory: true)],
                isSelected: true
            ),
            CleanableCategory(
                id: "xcode_derived",
                name: "Xcode 编译与模拟器缓存",
                subtitle: "DerivedData 与 CoreSimulator 缓存（不删除已安装运行时）",
                sfSymbol: "hammer.fill",
                accentHex: "#5E5CE6",
                safetyTag: "需重编译",
                paths: [
                    library.appendingPathComponent("Developer/Xcode/DerivedData", isDirectory: true),
                    library.appendingPathComponent("Developer/CoreSimulator/Caches", isDirectory: true)
                ],
                isSelected: true
            ),
            CleanableCategory(
                id: "xcode_device_support",
                name: "Xcode 设备符号与系统镜像",
                subtitle: "iOS / watchOS / tvOS DeviceSupport 调试符号（连接真机时按需重建）",
                sfSymbol: "iphone.gen3",
                accentHex: "#BF5AF2",
                safetyTag: "可重建",
                paths: [
                    library.appendingPathComponent("Developer/Xcode/iOS DeviceSupport", isDirectory: true),
                    library.appendingPathComponent("Developer/Xcode/watchOS DeviceSupport", isDirectory: true),
                    library.appendingPathComponent("Developer/Xcode/tvOS DeviceSupport", isDirectory: true)
                ],
                isSelected: false
            ),
            CleanableCategory(
                id: "dev_pkg_caches",
                name: "开发包管理器缓存",
                subtitle: "Homebrew / npm / Yarn / pnpm / bun / pip / uv / Go / Cargo / Gradle / Maven / CocoaPods",
                sfSymbol: "shippingbox.fill",
                accentHex: "#FF9F0A",
                safetyTag: "需重下",
                paths: [
                    library.appendingPathComponent("Caches/Homebrew", isDirectory: true),
                    library.appendingPathComponent("Caches/org.swift.swiftpm", isDirectory: true),
                    library.appendingPathComponent("Caches/CocoaPods", isDirectory: true),
                    library.appendingPathComponent("Caches/Yarn", isDirectory: true),
                    library.appendingPathComponent("pnpm/store", isDirectory: true),
                    homeDirectory.appendingPathComponent(".npm/_cacache", isDirectory: true),
                    homeDirectory.appendingPathComponent(".bun/install/cache", isDirectory: true),
                    homeDirectory.appendingPathComponent(".gradle/caches", isDirectory: true),
                    homeDirectory.appendingPathComponent(".m2/repository", isDirectory: true),
                    homeDirectory.appendingPathComponent(".cargo/registry/cache", isDirectory: true),
                    homeDirectory.appendingPathComponent("go/pkg/mod/cache", isDirectory: true),
                    library.appendingPathComponent("Caches/pip", isDirectory: true),
                    homeDirectory.appendingPathComponent(".cache/pip", isDirectory: true),
                    library.appendingPathComponent("Caches/uv", isDirectory: true),
                    homeDirectory.appendingPathComponent(".cache/uv", isDirectory: true)
                ],
                isSelected: true
            ),
            CleanableCategory(
                id: "trash",
                name: "废纸篓",
                subtitle: "~/.Trash 中等待彻底移除的文件",
                sfSymbol: "trash.fill",
                accentHex: "#FF453A",
                safetyTag: "不可恢复",
                paths: [homeDirectory.appendingPathComponent(".Trash", isDirectory: true)],
                isSelected: false
            )
        ]
    }

    public static func scanCategories(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [CleanableCategory] {
        let fm = FileManager.default
        return defaultCategories(homeDirectory: homeDirectory).map { category in
            var copy = category
            var bytes: UInt64 = 0
            var count = 0
            var subs: [CleanableSubItem] = []

            for rootURL in category.paths {
                guard let children = try? fm.contentsOfDirectory(
                    at: rootURL,
                    includingPropertiesForKeys: nil,
                    options: []
                ) else { continue }
                let parentLabel = rootLabel(for: rootURL, categoryID: category.id)
                for child in children {
                    if category.id == "user_caches" && excludedUserCacheNames.contains(child.lastPathComponent) {
                        continue
                    }
                    let size = AppUninstallerEngine.directorySize(at: child)
                    bytes += size
                    count += 1
                    let itemName = parentLabel.map { "\($0) / \(child.lastPathComponent)" } ?? child.lastPathComponent
                    subs.append(CleanableSubItem(
                        url: child,
                        name: itemName,
                        sizeBytes: size,
                        isSelected: category.isSelected
                    ))
                }
            }

            copy.totalBytes = bytes
            copy.itemCount = count
            copy.subItems = subs.sorted { $0.sizeBytes > $1.sizeBytes }
            return copy
        }
    }

    public static func cleanCategories(_ categories: [CleanableCategory]) -> (freedBytes: UInt64, removedItems: Int, skippedItems: Int) {
        let fm = FileManager.default
        var freed: UInt64 = 0
        var removed = 0
        var skipped = 0

        for category in categories where category.isSelected {
            if !category.subItems.isEmpty {
                for sub in category.subItems where sub.isSelected {
                    if category.id == "user_caches" && excludedUserCacheNames.contains(sub.url.lastPathComponent) {
                        continue
                    }
                    let size = AppUninstallerEngine.directorySize(at: sub.url)
                    if removeMakingWritable(at: sub.url, fileManager: fm) {
                        freed += size
                        removed += 1
                    } else {
                        skipped += 1
                    }
                }
            } else {
                for rootURL in category.paths {
                    guard let children = try? fm.contentsOfDirectory(
                        at: rootURL,
                        includingPropertiesForKeys: nil,
                        options: []
                    ) else { continue }

                    for child in children {
                        if category.id == "user_caches" && excludedUserCacheNames.contains(child.lastPathComponent) {
                            continue
                        }
                        let size = AppUninstallerEngine.directorySize(at: child)
                        if removeMakingWritable(at: child, fileManager: fm) {
                            freed += size
                            removed += 1
                        } else {
                            skipped += 1
                        }
                    }
                }
            }
        }

        return (freed, removed, skipped)
    }

    private static func rootLabel(for rootURL: URL, categoryID: String) -> String? {
        guard categoryID == "browser_caches"
            || categoryID == "dev_pkg_caches"
            || categoryID == "xcode_derived"
            || categoryID == "xcode_device_support" else {
            return nil
        }
        let path = rootURL.path
        if path.contains("Google/Chrome") { return "Chrome" }
        if path.contains("com.apple.Safari") { return "Safari" }
        if path.contains("Microsoft Edge") { return "Edge" }
        if path.contains("company.thebrowser.Browser") { return "Arc" }
        if path.contains("Brave-Browser") { return "Brave" }
        if path.contains("Firefox") { return "Firefox" }
        if path.contains("DerivedData") { return "DerivedData" }
        if path.contains("CoreSimulator/Caches") { return "CoreSimulator" }
        if path.contains("org.swift.swiftpm") { return "SwiftPM" }
        if path.contains(".npm/_cacache") { return "npm" }
        if path.contains(".bun/install/cache") { return "bun" }
        if path.contains(".gradle/caches") { return "Gradle" }
        if path.contains(".m2/repository") { return "Maven" }
        if path.contains(".cargo/registry/cache") { return "Cargo" }
        if path.contains("go/pkg/mod/cache") { return "Go Mod" }
        if path.contains("pnpm/store") { return "pnpm" }
        return rootURL.lastPathComponent
    }

    private static func removeMakingWritable(at url: URL, fileManager fm: FileManager) -> Bool {
        do {
            try fm.removeItem(at: url)
            return true
        } catch {
            // Go module cache uses read-only 0444/0555 permissions; make subtree user-writable and retry
            if url.path.contains("/go/pkg/mod/") {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
                if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
                    for case let child as URL in enumerator {
                        let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                        guard vals?.isSymbolicLink != true else { continue }
                        let mode = (vals?.isDirectory == true) ? 0o755 : 0o644
                        try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: child.path)
                    }
                }
                return (try? fm.removeItem(at: url)) != nil
            }
            return false
        }
    }
}
