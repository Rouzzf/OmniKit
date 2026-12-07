import Foundation

public struct DiscoveredApp: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let path: String
    public let displayName: String
    public let bundleName: String
    public let bundleIdentifier: String
    public let keywords: [String]

    public init(
        path: String,
        displayName: String,
        bundleName: String,
        bundleIdentifier: String,
        keywords: [String]
    ) {
        self.id = path
        self.path = path
        self.displayName = displayName
        self.bundleName = bundleName
        self.bundleIdentifier = bundleIdentifier
        self.keywords = keywords
    }
}

public struct LocalFileResult: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let path: String
    public let name: String
    public let parentDisplayPath: String
    public let isDirectory: Bool
    public let fileSizeBytes: UInt64
    public let modifiedAt: Date?

    public init(
        path: String,
        name: String,
        parentDisplayPath: String,
        isDirectory: Bool,
        fileSizeBytes: UInt64,
        modifiedAt: Date?
    ) {
        self.id = path
        self.path = path
        self.name = name
        self.parentDisplayPath = parentDisplayPath
        self.isDirectory = isDirectory
        self.fileSizeBytes = fileSizeBytes
        self.modifiedAt = modifiedAt
    }
}

public enum ParsedSearchMode: Equatable, Sendable {
    case mixed(String)
    case appsOnly(String)
    case filesOnly(String)
    case directPath(String)

    public var effectiveTerm: String {
        switch self {
        case .mixed(let s), .appsOnly(let s), .filesOnly(let s), .directPath(let s):
            return s
        }
    }
}

public enum LocalSearchEngine {
    private static let noisyPathComponents: [String] = [
        "/Library/",
        "/.Trash/",
        "/node_modules/",
        "/.git/",
        "/DerivedData/",
        "/.build/",
        "/.cache/",
        "/.npm/",
        "/.cargo/",
        "/.venv/"
    ]

    private static let developerAppAliases: [String: [String]] = [
        "visual studio code": ["vscode", "code", "vsc"],
        "sublime text": ["sublime", "subl", "st"],
        "terminal": ["term", "zhongduan", "shell"],
        "iterm": ["iterm2", "iterm", "term"],
        "activity monitor": ["activity", "monitor", "huodong", "jianshi"],
        "system settings": ["settings", "preferences", "shezhi"],
        "system preferences": ["settings", "preferences", "shezhi"],
        "finder": ["fangda", "finder"],
        "wechat": ["weixin", "wx", "wechat"],
        "google chrome": ["chrome", "browser", "liulanqi"],
        "antigravity ide": ["agy", "antigravity"],
        "antigravity": ["agy", "antigravity"],
        "xcode": ["xcode", "ios", "macos"],
        "cursor": ["cursor", "ai"],
        "warp": ["warp", "terminal"],
        "docker": ["docker", "container"]
    ]

    public static func parseQuery(_ raw: String) -> ParsedSearchMode {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .mixed("") }

        if trimmed.hasPrefix("~") || trimmed.hasPrefix("/") {
            return .directPath(trimmed)
        }

        let lower = trimmed.lowercased()
        for prefix in ["f ", "file ", "文件 "] {
            if lower.hasPrefix(prefix) {
                let rest = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return .filesOnly(rest)
            }
        }
        for prefix in ["app ", "应用 "] {
            if lower.hasPrefix(prefix) {
                let rest = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return .appsOnly(rest)
            }
        }
        return .mixed(trimmed)
    }

    public static func escapeMdfindValue(_ value: String) -> String {
        var cleaned = value.replacingOccurrences(of: "\0", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\n", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "\r", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "\\", with: "\\\\")
        cleaned = cleaned.replacingOccurrences(of: "\"", with: "\\\"")
        cleaned = cleaned.replacingOccurrences(of: "'", with: "\\'")
        cleaned = cleaned.replacingOccurrences(of: "*", with: "\\*")
        return cleaned
    }

    public static func scanInstalledApplications(additionalRoots: [URL] = []) -> [DiscoveredApp] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser

        var roots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications", isDirectory: true)
        ] + additionalRoots

        // Retain deduplicated root list
        var uniqueRoots: [URL] = []
        var rootSeen = Set<String>()
        for r in roots {
            let std = r.standardizedFileURL.path
            if rootSeen.insert(std).inserted {
                uniqueRoots.append(r)
            }
        }
        roots = uniqueRoots

        var seenPaths = Set<String>()
        var results: [DiscoveredApp] = []

        func collectApp(at url: URL) {
            let canonical = url.standardizedFileURL.path
            guard seenPaths.insert(canonical).inserted else { return }

            let stem = url.deletingPathExtension().lastPathComponent
            let localized = fm.displayName(atPath: canonical)
                .replacingOccurrences(of: ".app", with: "", options: [.caseInsensitive, .anchored, .backwards])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let infoURL = url.appendingPathComponent("Contents/Info.plist")
            let plist = NSDictionary(contentsOf: infoURL) as? [String: Any]
            let cfDisplay = (plist?["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cfName = (plist?["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let bundleID = (plist?["CFBundleIdentifier"] as? String) ?? ""

            let primaryName: String
            if !localized.isEmpty {
                primaryName = localized
            } else if let cfDisplay, !cfDisplay.isEmpty {
                primaryName = cfDisplay
            } else if let cfName, !cfName.isEmpty {
                primaryName = cfName
            } else {
                primaryName = stem
            }

            var kwSet: [String] = []
            var seenKW = Set<String>()
            func appendKW(_ token: String?) {
                guard let t = token?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return }
                if seenKW.insert(t.lowercased()).inserted {
                    kwSet.append(t)
                }
            }
            appendKW(primaryName)
            appendKW(stem)
            appendKW(cfDisplay)
            appendKW(cfName)
            appendKW(bundleID)
            for key in [stem.lowercased(), primaryName.lowercased(), (cfName ?? "").lowercased()] {
                if let aliases = developerAppAliases[key] {
                    aliases.forEach { appendKW($0) }
                }
            }

            results.append(DiscoveredApp(
                path: canonical,
                displayName: primaryName,
                bundleName: stem,
                bundleIdentifier: bundleID,
                keywords: kwSet
            ))
        }

        for root in roots {
            guard let topItems = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for item in topItems {
                if item.pathExtension.lowercased() == "app" {
                    collectApp(at: item)
                    continue
                }
                let rv = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                if rv?.isDirectory == true, rv?.isPackage != true {
                    if let subItems = try? fm.contentsOfDirectory(
                        at: item,
                        includingPropertiesForKeys: [.isPackageKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        for sub in subItems where sub.pathExtension.lowercased() == "app" {
                            collectApp(at: sub)
                        }
                    }
                }
            }
        }

        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        if fm.fileExists(atPath: finderURL.path) {
            collectApp(at: finderURL)
        }

        return results.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    public static func displayParentPath(_ path: String, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let homePath = homeDirectory.standardizedFileURL.path
        if parent == homePath { return "~" }
        if parent.hasPrefix(homePath + "/") {
            return "~" + String(parent.dropFirst(homePath.count))
        }
        return parent
    }

    public static func recentUserFiles(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        limit: Int = 12
    ) -> [LocalFileResult] {
        let fm = FileManager.default
        let roots = ["Desktop", "Downloads", "Documents"]
            .map { homeDirectory.appendingPathComponent($0, isDirectory: true) }
        var collected: [LocalFileResult] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]

        for dir in roots {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in entries where url.pathExtension.lowercased() != "app" {
                if let res = buildFileResult(for: url, homeDirectory: homeDirectory) {
                    collected.append(res)
                }
            }
        }

        collected.sort { ($0.modifiedAt ?? .distantPast) > ($1.modifiedAt ?? .distantPast) }
        return Array(collected.prefix(max(1, limit)))
    }

    public static func searchLocalFiles(
        query: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        limit: Int = 15,
        enableSpotlight: Bool = true
    ) -> [LocalFileResult] {
        let parsed = parseQuery(query)
        let effective = parsed.effectiveTerm
        guard !effective.isEmpty else { return [] }

        if case .directPath(let pathQuery) = parsed {
            return searchDirectPath(pathQuery, homeDirectory: homeDirectory, limit: limit)
        }

        guard effective.count >= 2 else { return [] }

        var candidates: [URL] = []
        var seen = Set<String>()

        if enableSpotlight {
            let escaped = escapeMdfindValue(effective)
            let predicate = "kMDItemFSName == \"*\(escaped)*\"cdw || kMDItemDisplayName == \"*\(escaped)*\"cdw"
            let rawPaths = runMdfind(onlyIn: homeDirectory.path, predicate: predicate, timeout: 1.2)
            for p in rawPaths {
                guard !isNoisyPath(p), URL(fileURLWithPath: p).pathExtension.lowercased() != "app" else { continue }
                let std = URL(fileURLWithPath: p).standardizedFileURL.path
                if seen.insert(std).inserted {
                    candidates.append(URL(fileURLWithPath: std))
                    if candidates.count >= 80 { break }
                }
            }
        }

        if candidates.isEmpty {
            let fallbackURLs = boundedLocalScan(query: effective, homeDirectory: homeDirectory, maxVisited: 1500, limit: 60)
            for u in fallbackURLs {
                let std = u.standardizedFileURL.path
                if seen.insert(std).inserted {
                    candidates.append(u)
                }
            }
        }

        let now = Date()
        let homePath = homeDirectory.standardizedFileURL.path
        let scored: [(result: LocalFileResult, rankScore: Int)] = candidates.compactMap { url in
            guard let item = buildFileResult(for: url, homeDirectory: homeDirectory) else { return nil }
            guard let baseScore = FuzzySearch.score(query: effective, candidate: item.name) else { return nil }
            var total = baseScore
            if let mod = item.modifiedAt {
                let ageDays = now.timeIntervalSince(mod) / 86_400.0
                if ageDays >= 0 && ageDays < 7 { total += 350 }
                else if ageDays >= 0 && ageDays < 30 { total += 150 }
            }
            for folder in ["Desktop", "Downloads", "Documents"] {
                if item.path.hasPrefix("\(homePath)/\(folder)/") {
                    total += 200
                    break
                }
            }
            return (item, total)
        }

        return scored
            .sorted {
                if $0.rankScore != $1.rankScore { return $0.rankScore > $1.rankScore }
                return ($0.result.modifiedAt ?? .distantPast) > ($1.result.modifiedAt ?? .distantPast)
            }
            .prefix(max(1, limit))
            .map(\.result)
    }

    // MARK: - Private Helpers

    private static func searchDirectPath(_ rawPath: String, homeDirectory: URL, limit: Int) -> [LocalFileResult] {
        let fm = FileManager.default
        let expanded: String
        if rawPath == "~" {
            expanded = homeDirectory.path
        } else if rawPath.hasPrefix("~/") {
            expanded = homeDirectory.path + "/" + String(rawPath.dropFirst(2))
        } else {
            expanded = (rawPath as NSString).expandingTildeInPath
        }

        var isDir: ObjCBool = false
        let exactExists = fm.fileExists(atPath: expanded, isDirectory: &isDir)

        var results: [LocalFileResult] = []
        if exactExists {
            let targetURL = URL(fileURLWithPath: expanded)
            if isDir.boolValue {
                if let children = try? fm.contentsOfDirectory(
                    at: targetURL,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                    options: [.skipsHiddenFiles]
                ) {
                    let sorted = children.sorted {
                        $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
                    }
                    for child in sorted.prefix(limit) {
                        if let res = buildFileResult(for: child, homeDirectory: homeDirectory) {
                            results.append(res)
                        }
                    }
                }
                if results.isEmpty, let selfItem = buildFileResult(for: targetURL, homeDirectory: homeDirectory) {
                    results.append(selfItem)
                }
                return results
            } else if let fileItem = buildFileResult(for: targetURL, homeDirectory: homeDirectory) {
                return [fileItem]
            }
        }

        // Partial path prefix/fuzzy matching inside parent directory
        let targetURL = URL(fileURLWithPath: expanded)
        let parentURL = expanded.hasSuffix("/") ? targetURL : targetURL.deletingLastPathComponent()
        let leafPrefix = expanded.hasSuffix("/") ? "" : targetURL.lastPathComponent

        guard fm.fileExists(atPath: parentURL.path, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        let options: FileManager.DirectoryEnumerationOptions = leafPrefix.hasPrefix(".") ? [] : [.skipsHiddenFiles]
        guard let siblings = try? fm.contentsOfDirectory(
            at: parentURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: options
        ) else {
            return []
        }

        let built = siblings.compactMap { buildFileResult(for: $0, homeDirectory: homeDirectory) }
        if leafPrefix.isEmpty {
            return Array(built.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }.prefix(limit))
        }
        return FuzzySearch.filterAndRank(built, query: leafPrefix) { [$0.name] }.prefix(limit).map { $0 }
    }

    private static func boundedLocalScan(
        query: String,
        homeDirectory: URL,
        maxVisited: Int,
        limit: Int
    ) -> [URL] {
        let fm = FileManager.default
        let searchRoots = ["Desktop", "Documents", "Downloads", "Developer", "Projects", "Workspace"]
            .map { homeDirectory.appendingPathComponent($0, isDirectory: true) }
            .filter { fm.fileExists(atPath: $0.path) }

        var matched: [URL] = []
        var visited = 0

        for root in searchRoots {
            guard visited < maxVisited, matched.count < limit else { break }
            guard let topEntries = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for entry in topEntries {
                visited += 1
                if visited >= maxVisited || matched.count >= limit { break }
                let path = entry.standardizedFileURL.path
                guard !isNoisyPath(path), entry.pathExtension.lowercased() != "app" else { continue }

                if FuzzySearch.score(query: query, candidate: entry.lastPathComponent) != nil {
                    matched.append(entry)
                }

                let rv = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                if rv?.isDirectory == true, rv?.isPackage != true,
                   let subEntries = try? fm.contentsOfDirectory(
                       at: entry,
                       includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                       options: [.skipsHiddenFiles]
                   ) {
                    for sub in subEntries {
                        visited += 1
                        if visited >= maxVisited || matched.count >= limit { break }
                        let subPath = sub.standardizedFileURL.path
                        guard !isNoisyPath(subPath), sub.pathExtension.lowercased() != "app" else { continue }
                        if FuzzySearch.score(query: query, candidate: sub.lastPathComponent) != nil {
                            matched.append(sub)
                        }
                    }
                }
            }
        }
        return matched
    }

    private static func isNoisyPath(_ path: String) -> Bool {
        noisyPathComponents.contains { path.contains($0) }
    }

    private static func buildFileResult(for url: URL, homeDirectory: URL) -> LocalFileResult? {
        let std = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: std.path) else { return nil }
        let rv = try? std.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey])
        let isDir = (rv?.isDirectory == true) && (rv?.isPackage != true)
        let size = UInt64(max(0, rv?.fileSize ?? 0))
        return LocalFileResult(
            path: std.path,
            name: std.lastPathComponent,
            parentDisplayPath: displayParentPath(std.path, homeDirectory: homeDirectory),
            isDirectory: isDir,
            fileSizeBytes: size,
            modifiedAt: rv?.contentModificationDate
        )
    }

    private static func runMdfind(onlyIn rootPath: String, predicate: String, timeout: TimeInterval) -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["-onlyin", rootPath, predicate]
        let outPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice

        let sema = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in sema.signal() }

        do {
            try p.run()
        } catch {
            return []
        }

        let readLock = NSLock()
        var readData = Data()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let captured = outPipe.fileHandleForReading.readDataToEndOfFile()
            readLock.lock()
            readData = captured
            readLock.unlock()
            readGroup.leave()
        }

        if sema.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            _ = readGroup.wait(timeout: .now() + 0.3)
            try? outPipe.fileHandleForReading.close()
            return []
        }
        guard readGroup.wait(timeout: .now() + 1.0) == .success else {
            try? outPipe.fileHandleForReading.close()
            return []
        }

        readLock.lock()
        let snapshot = readData
        readLock.unlock()

        guard let output = String(data: snapshot, encoding: .utf8), !output.isEmpty else {
            return []
        }
        return output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
