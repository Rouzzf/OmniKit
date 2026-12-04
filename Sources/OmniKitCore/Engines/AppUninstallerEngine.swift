import Foundation

public struct AssociatedAppFile: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let category: String
    public let sizeBytes: UInt64
    public let requiresAdmin: Bool
    public var isSelected: Bool

    public init(
        url: URL,
        category: String,
        sizeBytes: UInt64,
        requiresAdmin: Bool = false,
        isSelected: Bool = true
    ) {
        self.id = url.path
        self.url = url
        self.category = category
        self.sizeBytes = sizeBytes
        self.requiresAdmin = requiresAdmin
        self.isSelected = isSelected
    }
}

public struct OrphanedLeftoverItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let category: String
    public let sizeBytes: UInt64
    public var isSelected: Bool

    public init(
        name: String,
        url: URL,
        category: String,
        sizeBytes: UInt64,
        isSelected: Bool = false
    ) {
        self.id = url.path
        self.name = name
        self.url = url
        self.category = category
        self.sizeBytes = sizeBytes
        self.isSelected = isSelected
    }
}

public struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let version: String
    public let appURL: URL
    public let bundleSizeBytes: UInt64

    public init(
        name: String,
        bundleIdentifier: String?,
        version: String,
        appURL: URL,
        bundleSizeBytes: UInt64
    ) {
        self.id = appURL.path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.appURL = appURL
        self.bundleSizeBytes = bundleSizeBytes
    }
}

public enum AppUninstallerEngine {
    private static let genericBundleComponents: Set<String> = [
        "app", "macos", "mac", "client", "desktop", "helper", "agent", "daemon",
        "launcher", "updater", "service", "viewer", "player", "editor", "studio",
        "notes", "cloud", "mail", "music", "photos", "news", "files", "books",
        "home", "weather", "maps", "calendar", "contacts", "reminders", "finder",
        "safari", "messages", "podcasts", "shortcuts", "tips", "utility", "utilities",
        "manager", "monitor", "sync", "share", "extension", "widget", "pro", "lite",
        "free", "macapp", "local", "config", "cache", "trash"
    ]

    private static let protectedDotfileNames: Set<String> = [
        "local", "config", "cache", "trash", "ssh", "gnupg", "kube", "aws",
        "docker", "npm", "cargo", "rustup", "pyenv", "nvm", "rbenv", "sdkman",
        "go", "m2", "gradle", "vscode", "git", "zsh", "bash", "profile",
        "zshrc", "bashrc", "zprofile", "bash_profile", "gitconfig", "gitignore",
        "viminfo", "claude", "codex", "gemini", "cursor"
    ]

    private static let privilegedLibrarySubdirs: [String] = [
        "/Library/Application Support/",
        "/Library/Caches/",
        "/Library/Preferences/",
        "/Library/LaunchAgents/",
        "/Library/LaunchDaemons/",
        "/Library/Logs/",
        "/Library/Saved Application State/",
        "/Library/WebKit/",
        "/Library/HTTPStorages/",
        "/Library/Containers/",
        "/Library/Group Containers/",
        "/Library/PrivilegedHelperTools/",
        "/Library/Application Scripts/",
        "/Library/Frameworks/",
        "/Library/Extensions/",
        "/Library/Receipts/",
        "/Library/Java/JavaVirtualMachines/"
    ]

    private static let safeOrphanAllowlistPrefixes: [String] = [
        "com.apple.", "apple", "icloud", "cloudkit", "crashreporter", "geoservices",
        "knowledge", "metadata", "mobilesync", "syncservices", "addressbook", "callhistory",
        "dock", "finder", "launchpad", "mail", "messages", "notes", "safari", "spotlight",
        "systempreferences", "omnikit", "swift", "xcode", "coresimulator", "homebrew",
        "google", "microsoft", "adobe", "mozilla", "jetbrains",
        "fnm", "pnpm", "volta", "mise", "asdf", "uv", "pip", "cargo", "rustup", "pyenv", "nvm", "rbenv"
    ]

    public static func validatedPrivilegedPaths(_ paths: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for raw in paths {
            guard !raw.contains("\0"), !raw.contains("\n"), !raw.contains("\r") else { continue }
            let rawComponents = raw.split(separator: "/")
            guard !rawComponents.contains("..") else { continue }
            let url = URL(fileURLWithPath: raw).standardized
            let resolvedParent = url.deletingLastPathComponent().resolvingSymlinksInPath().path + "/"
            let standardized = url.path
            guard privilegedLibrarySubdirs.contains(where: { prefix in
                guard standardized.hasPrefix(prefix), resolvedParent.hasPrefix(prefix) else { return false }
                let remainder = standardized.dropFirst(prefix.count)
                return !remainder.isEmpty && remainder != "." && remainder != ".."
            }) else {
                continue
            }
            if seen.insert(standardized).inserted {
                result.append(standardized)
            }
        }
        return result
    }

    public static func scanInstalledApps(
        searchDirectories: [URL]? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        computeSizes: Bool = true
    ) -> [InstalledAppInfo] {
        let dirs = searchDirectories ?? [
            URL(fileURLWithPath: "/Applications"),
            homeDirectory.appendingPathComponent("Applications", isDirectory: true)
        ]

        let fm = FileManager.default
        var results: [InstalledAppInfo] = []
        var seenPaths = Set<String>()

        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in items where url.pathExtension.lowercased() == "app" {
                guard seenPaths.insert(url.path).inserted else { continue }
                let infoPlistURL = url.appendingPathComponent("Contents/Info.plist")
                let plist = NSDictionary(contentsOf: infoPlistURL) as? [String: Any]

                let displayName = (plist?["CFBundleDisplayName"] as? String)
                    ?? (plist?["CFBundleName"] as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let bundleId = plist?["CFBundleIdentifier"] as? String
                let version = (plist?["CFBundleShortVersionString"] as? String) ?? "1.0"
                let size = computeSizes ? directorySize(at: url) : 0

                results.append(InstalledAppInfo(
                    name: displayName,
                    bundleIdentifier: bundleId,
                    version: version,
                    appURL: url,
                    bundleSizeBytes: size
                ))
            }
        }

        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func findAssociatedFiles(
        for app: InstalledAppInfo,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeSystemLibrary: Bool = true
    ) -> [AssociatedAppFile] {
        let libraryURL = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        let userLocations: [(folder: String, category: String)] = [
            ("Application Support", OmniL10n.loc("应用支持")),
            ("Caches", OmniL10n.loc("应用缓存")),
            ("Preferences", OmniL10n.loc("偏好设置")),
            ("Preferences/ByHost", OmniL10n.loc("主机偏好")),
            ("Saved Application State", OmniL10n.loc("窗口状态")),
            ("Logs", OmniL10n.loc("运行日志")),
            ("Containers", OmniL10n.loc("沙盒容器")),
            ("Group Containers", "App Group"),
            ("Application Scripts", OmniL10n.loc("应用脚本")),
            ("HTTPStorages", OmniL10n.loc("网络存储")),
            ("WebKit", OmniL10n.loc("网页缓存")),
            ("Cookies", OmniL10n.loc("Cookie 存储")),
            ("LaunchAgents", OmniL10n.loc("登录启动项")),
            ("Services", OmniL10n.loc("系统服务")),
            ("QuickLook", OmniL10n.loc("快速预览插件")),
            ("Internet Plug-Ins", OmniL10n.loc("浏览器插件"))
        ]

        let bundleIdLower = app.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isAppleApp = bundleIdLower?.hasPrefix("com.apple.") ?? false
        let appNameLower = app.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fileStemLower = app.appURL.deletingPathExtension().lastPathComponent.lowercased()
        let compactNameLower = appNameLower.replacingOccurrences(of: " ", with: "")
        let compactStemLower = fileStemLower.replacingOccurrences(of: " ", with: "")
        let productToken = extractDistinctBundleProductToken(from: bundleIdLower)

        let fm = FileManager.default
        var found: [AssociatedAppFile] = []
        var seenPaths = Set<String>()

        func isBoundedTokenMatch(_ itemNameLower: String, token: String) -> Bool {
            if itemNameLower == token { return true }
            if itemNameLower.hasPrefix(token + ".") || itemNameLower.hasPrefix(token + "-") || itemNameLower.hasPrefix(token + "_") {
                return true
            }
            let suffixes = ["." + token, "-" + token, "_" + token]
            for s in suffixes {
                if itemNameLower.hasSuffix(s) { return true }
                for endSep in [".", "-", "_"] {
                    if itemNameLower.contains(s + endSep) { return true }
                }
            }
            return false
        }

        enum MatchStrength {
            case none
            case exact
            case heuristic
        }

        func matchStrength(_ itemNameLower: String, isGroupContainer: Bool = false) -> MatchStrength {
            if !isAppleApp && (itemNameLower.hasPrefix("com.apple.") || itemNameLower.contains(".com.apple.")) {
                return .none
            }
            if let bid = bundleIdLower, !bid.isEmpty {
                if itemNameLower == bid
                    || itemNameLower.hasPrefix(bid + ".")
                    || itemNameLower.hasPrefix(bid + "-")
                    || itemNameLower.hasPrefix(bid + "_") {
                    return .exact
                }
                if isGroupContainer, let stripped = stripTeamIDPrefix(from: itemNameLower),
                   (stripped == bid || stripped.hasPrefix(bid + ".")) {
                    return .exact
                }
            }
            for candidate in [appNameLower, fileStemLower, compactNameLower, compactStemLower]
            where candidate.count >= 4
                && !protectedDotfileNames.contains(candidate)
                && !genericBundleComponents.contains(candidate) {
                if itemNameLower == candidate
                    || itemNameLower.hasPrefix(candidate + ".")
                    || itemNameLower.hasPrefix(candidate + "-")
                    || itemNameLower.hasPrefix(candidate + "_") {
                    return .exact
                }
            }
            if let token = productToken, isBoundedTokenMatch(itemNameLower, token: token) {
                return .heuristic
            }
            return .none
        }

        // 1. User ~/Library locations
        for loc in userLocations {
            let folderURL = libraryURL.appendingPathComponent(loc.folder, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            let isGroup = loc.folder == "Group Containers"
            for item in children {
                let itemName = item.lastPathComponent.lowercased()
                let strength = matchStrength(itemName, isGroupContainer: isGroup)
                guard strength != .none else { continue }
                let key = item.standardizedFileURL.path
                guard seenPaths.insert(key).inserted else { continue }
                found.append(AssociatedAppFile(
                    url: item,
                    category: loc.category,
                    sizeBytes: directorySize(at: item),
                    requiresAdmin: false,
                    isSelected: strength == .exact
                ))
            }
        }

        // 2. User dotfiles (~/.config/<stem>, ~/.<stem>)
        for candidate in Set([fileStemLower, compactStemLower]).filter({ $0.count >= 4 && !protectedDotfileNames.contains($0) }) {
            let configSub = homeDirectory.appendingPathComponent(".config/\(candidate)", isDirectory: true)
            if fm.fileExists(atPath: configSub.path), seenPaths.insert(configSub.standardizedFileURL.path).inserted {
                found.append(AssociatedAppFile(url: configSub, category: OmniL10n.loc("CLI/配置目录"), sizeBytes: directorySize(at: configSub), requiresAdmin: false, isSelected: true))
            }
            let dotFolder = homeDirectory.appendingPathComponent(".\(candidate)", isDirectory: true)
            if fm.fileExists(atPath: dotFolder.path), seenPaths.insert(dotFolder.standardizedFileURL.path).inserted {
                found.append(AssociatedAppFile(url: dotFolder, category: OmniL10n.loc("隐藏配置目录"), sizeBytes: directorySize(at: dotFolder), requiresAdmin: false, isSelected: true))
            }
        }

        // 3. System-wide /Library locations (requires admin if deleted)
        if includeSystemLibrary {
            let sysLibrary = URL(fileURLWithPath: "/Library", isDirectory: true)
            let sysLocations: [(folder: String, category: String)] = [
                ("Application Support", OmniL10n.loc("系统级支持")),
                ("Caches", OmniL10n.loc("系统级缓存")),
                ("Preferences", OmniL10n.loc("系统级偏好")),
                ("LaunchAgents", OmniL10n.loc("全局启动 Agent")),
                ("LaunchDaemons", OmniL10n.loc("全局守护进程")),
                ("PrivilegedHelperTools", OmniL10n.loc("特权辅助工具")),
                ("Logs", OmniL10n.loc("系统级日志"))
            ]
            for loc in sysLocations {
                let folderURL = sysLibrary.appendingPathComponent(loc.folder, isDirectory: true)
                guard let children = try? fm.contentsOfDirectory(
                    at: folderURL,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) else { continue }
                for item in children {
                    let itemName = item.lastPathComponent.lowercased()
                    let strength = matchStrength(itemName)
                    guard strength != .none else { continue }
                    let key = item.standardizedFileURL.path
                    guard seenPaths.insert(key).inserted else { continue }
                    let matchedByBundleID: Bool = {
                        guard let bid = bundleIdLower, !bid.isEmpty else { return false }
                        return itemName == bid
                            || itemName.hasPrefix(bid + ".")
                            || itemName.hasPrefix(bid + "-")
                            || itemName.hasPrefix(bid + "_")
                    }()
                    found.append(AssociatedAppFile(
                        url: item,
                        category: loc.category,
                        sizeBytes: directorySize(at: item),
                        requiresAdmin: true,
                        isSelected: strength == .exact && matchedByBundleID
                    ))
                }
            }
        }

        return found.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    public static func scanOrphanedLeftovers(
        installedApps: [InstalledAppInfo],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeSystemApps: Bool = true
    ) -> [OrphanedLeftoverItem] {
        var knownApps = installedApps
        if includeSystemApps {
            let sysApps = scanInstalledApps(
                searchDirectories: [
                    URL(fileURLWithPath: "/System/Applications"),
                    URL(fileURLWithPath: "/System/Applications/Utilities"),
                    URL(fileURLWithPath: "/Applications/Utilities")
                ],
                homeDirectory: homeDirectory,
                computeSizes: false
            )
            knownApps.append(contentsOf: sysApps)
        }

        let knownBundleIDs = knownApps.compactMap { $0.bundleIdentifier?.lowercased() }.filter { !$0.isEmpty }
        let knownNames = Set(knownApps.flatMap { app -> [String] in
            let name = app.name.lowercased()
            let stem = app.appURL.deletingPathExtension().lastPathComponent.lowercased()
            return [name, stem, name.replacingOccurrences(of: " ", with: ""), stem.replacingOccurrences(of: " ", with: "")]
                .filter { $0.count >= 3 }
        })

        let libraryURL = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        let scanFolders: [(folder: String, category: String)] = [
            ("Application Support", OmniL10n.loc("已卸载残留支持")),
            ("Caches", OmniL10n.loc("已卸载残留缓存")),
            ("Containers", OmniL10n.loc("已卸载沙盒容器")),
            ("Saved Application State", OmniL10n.loc("已卸载窗口状态")),
            ("LaunchAgents", OmniL10n.loc("孤立启动项")),
            ("HTTPStorages", OmniL10n.loc("已卸载网络存储")),
            ("WebKit", OmniL10n.loc("已卸载网页缓存"))
        ]

        let fm = FileManager.default
        var results: [OrphanedLeftoverItem] = []

        for loc in scanFolders {
            let dir = libraryURL.appendingPathComponent(loc.folder, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for item in children {
                let rawName = item.lastPathComponent
                let lower = rawName.lowercased()

                // Strip known extensions like .savedState / .plist for matching
                let baseName = lower
                    .replacingOccurrences(of: ".savedstate", with: "")
                    .replacingOccurrences(of: ".plist", with: "")

                if isSafeAllowlistedOrphanCandidate(baseName) {
                    continue
                }

                let matchesInstalledBundle = knownBundleIDs.contains { bid in
                    baseName == bid || baseName.hasPrefix(bid) || bid.contains(baseName)
                }
                if matchesInstalledBundle { continue }

                let matchesInstalledName = knownNames.contains { token in
                    baseName == token || baseName.contains(".\(token)") || baseName.hasPrefix(token + ".")
                }
                if matchesInstalledName { continue }

                // Focus on clearly app-owned reverse-DNS entries or substantial leftovers (> 1 MB)
                let isReverseDNS = baseName.split(separator: ".").count >= 3
                let size = directorySize(at: item)
                guard isReverseDNS || size >= 1_048_576 else { continue }

                results.append(OrphanedLeftoverItem(
                    name: rawName,
                    url: item,
                    category: loc.category,
                    sizeBytes: size,
                    isSelected: false
                ))
            }
        }

        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    public static func bootoutLaunchAgents(urls: [URL]) {
        let uid = getuid()
        for url in urls where url.pathExtension.lowercased() == "plist" {
            let path = url.path
            guard path.contains("/LaunchAgents/") else { continue }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            proc.arguments = ["bootout", "gui/\(uid)", path]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                continue
            }
        }
    }

    public static func resetAppData(selectedFiles: [URL], moveToTrash: Bool = true) -> (trashedCount: Int, freedBytes: UInt64, failedPaths: [String]) {
        bootoutLaunchAgents(urls: selectedFiles)
        return trashFilesOnly(selectedFiles, moveToTrash: moveToTrash)
    }

    public static func uninstallToTrash(
        appURL: URL,
        selectedFiles: [URL],
        moveToTrash: Bool = true
    ) -> (trashedCount: Int, freedBytes: UInt64, failedPaths: [String]) {
        bootoutLaunchAgents(urls: selectedFiles)
        return trashFilesOnly([appURL] + selectedFiles, moveToTrash: moveToTrash)
    }

    public static func trashFilesOnly(_ targets: [URL], moveToTrash: Bool = true) -> (trashedCount: Int, freedBytes: UInt64, failedPaths: [String]) {
        let fm = FileManager.default
        var trashed = 0
        var freed: UInt64 = 0
        var failed: [String] = []

        for target in targets {
            let existsOrSymlink = fm.fileExists(atPath: target.path) || ((try? fm.attributesOfItem(atPath: target.path)) != nil)
            guard existsOrSymlink else { continue }
            let size = directorySize(at: target)
            do {
                if moveToTrash {
                    try fm.trashItem(at: target, resultingItemURL: nil)
                } else {
                    try fm.removeItem(at: target)
                }
                trashed += 1
                freed += size
            } catch {
                failed.append(target.path)
            }
        }

        return (trashed, freed, failed)
    }

    public static func removePrivilegedPaths(_ paths: [String]) async -> Bool {
        let cleanPaths = validatedPrivilegedPaths(paths)
        guard !cleanPaths.isEmpty else { return false }

        let appleScriptSource = """
        on run argv
            set cmd to "/bin/rm -rf"
            repeat with p in argv
                set cmd to cmd & " " & quoted form of p
            end repeat
            do shell script cmd with administrator privileges
        end run
        """

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", appleScriptSource, "--"] + cleanPaths
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    public static func directorySize(at url: URL) -> UInt64 {
        let fm = FileManager.default
        if let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
            return 0
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }

        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? UInt64) ?? 0
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return 0
        }

        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]),
               values.isSymbolicLink != true,
               values.isRegularFile == true,
               let fileSize = values.fileSize {
                total += UInt64(max(0, fileSize))
            }
        }
        return total
    }

    private static func extractDistinctBundleProductToken(from bundleId: String?) -> String? {
        guard let bundleId, !bundleId.isEmpty else { return nil }
        let parts = bundleId.split(separator: ".").map(String.init)
        guard let last = parts.last?.lowercased(), last.count >= 5, !genericBundleComponents.contains(last) else {
            return nil
        }
        return last
    }

    private static func stripTeamIDPrefix(from name: String) -> String? {
        let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0].count == 10 else { return nil }
        return parts[1]
    }

    private static func isSafeAllowlistedOrphanCandidate(_ baseLower: String) -> Bool {
        if baseLower.hasPrefix(".") { return true }
        return safeOrphanAllowlistPrefixes.contains { prefix in
            baseLower == prefix || baseLower.hasPrefix(prefix)
        }
    }
}
