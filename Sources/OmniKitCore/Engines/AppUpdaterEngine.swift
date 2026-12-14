import Foundation

public enum UpdateSource: String, Codable, Sendable {
    case brewFormula
    case brewCask
    case sparkleApp

    public var badgeTitle: String {
        switch self {
        case .brewFormula: return "Homebrew Formula"
        case .brewCask: return "Homebrew Cask"
        case .sparkleApp: return OmniL10n.loc("Sparkle 应用")
        }
    }
}

public struct AppUpdateCandidate: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let currentVersion: String
    public let latestVersion: String
    public let source: UpdateSource
    public let appPath: String?
    public let homepageURL: String?
    public let downloadURL: String?
    public let releaseNotes: String?
    public let upgradeToken: String?

    public init(
        id: String,
        name: String,
        currentVersion: String,
        latestVersion: String,
        source: UpdateSource,
        appPath: String? = nil,
        homepageURL: String? = nil,
        downloadURL: String? = nil,
        releaseNotes: String? = nil,
        upgradeToken: String? = nil
    ) {
        self.id = id
        self.name = name
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.source = source
        self.appPath = appPath
        self.homepageURL = homepageURL
        self.downloadURL = downloadURL
        self.releaseNotes = releaseNotes
        self.upgradeToken = upgradeToken
    }
}

public enum AppUpdaterEngine {
    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 8
        return URLSession(configuration: cfg)
    }()

    public static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func splitCoreAndPre(_ raw: String) -> (core: [Int], prerelease: [String]?) {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.lowercased().hasPrefix("v") && s.count > 1 {
                let second = s[s.index(after: s.startIndex)]
                if second.isNumber {
                    s = String(s.dropFirst())
                }
            }
            if let buildIdx = s.firstIndex(of: "+") {
                s = String(s[..<buildIdx])
            }
            let dashParts = s.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            let coreRaw = String(dashParts[0])
            let coreNums = coreRaw.split { $0 == "." || $0 == "_" }.map { Int($0) ?? 0 }
            let preTokens: [String]? = dashParts.count > 1
                ? String(dashParts[1]).split { $0 == "." || $0 == "-" || $0 == "_" }.map(String.init)
                : nil
            return (coreNums, preTokens)
        }

        let a = splitCoreAndPre(lhs)
        let b = splitCoreAndPre(rhs)
        let coreCount = max(a.core.count, b.core.count)
        for i in 0..<coreCount {
            let aNum = i < a.core.count ? a.core[i] : 0
            let bNum = i < b.core.count ? b.core[i] : 0
            if aNum != bNum {
                return aNum < bNum ? .orderedAscending : .orderedDescending
            }
        }

        switch (a.prerelease, b.prerelease) {
        case (nil, nil):
            return .orderedSame
        case (nil, .some):
            return .orderedDescending // Stable release > prerelease
        case (.some, nil):
            return .orderedAscending // Prerelease < stable release
        case (.some(let aPre), .some(let bPre)):
            let preCount = max(aPre.count, bPre.count)
            for i in 0..<preCount {
                if i >= aPre.count { return .orderedAscending }
                if i >= bPre.count { return .orderedDescending }
                let aSeg = aPre[i]
                let bSeg = bPre[i]
                if let aNum = Int(aSeg), let bNum = Int(bSeg) {
                    if aNum != bNum {
                        return aNum < bNum ? .orderedAscending : .orderedDescending
                    }
                } else {
                    let cmp = aSeg.localizedStandardCompare(bSeg)
                    if cmp != .orderedSame {
                        return cmp
                    }
                }
            }
            return .orderedSame
        }
    }

    public static func findBrewExecutable() -> String? {
        for candidate in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func parseBrewOutdatedJSON(_ data: Data) -> [AppUpdateCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var results: [AppUpdateCandidate] = []

        if let formulae = root["formulae"] as? [[String: Any]] {
            for item in formulae {
                guard let name = item["name"] as? String else { continue }
                let installed = (item["installed_versions"] as? [String])?.joined(separator: ", ") ?? "?"
                let current = item["current_version"] as? String ?? "?"
                results.append(AppUpdateCandidate(
                    id: "brew.formula.\(name)",
                    name: name,
                    currentVersion: installed,
                    latestVersion: current,
                    source: .brewFormula,
                    upgradeToken: name
                ))
            }
        }

        if let casks = root["casks"] as? [[String: Any]] {
            for item in casks {
                guard let token = item["name"] as? String else { continue }
                let installed = (item["installed_versions"] as? [String])?.joined(separator: ", ") ?? "?"
                let current = item["current_version"] as? String ?? "?"
                let appCandidatePath = findMatchingAppPath(forBrewToken: token)
                results.append(AppUpdateCandidate(
                    id: "brew.cask.\(token)",
                    name: token,
                    currentVersion: installed,
                    latestVersion: current,
                    source: .brewCask,
                    appPath: appCandidatePath,
                    upgradeToken: token
                ))
            }
        }

        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func findMatchingAppPath(forBrewToken token: String) -> String? {
        let normalized = token.replacingOccurrences(of: "-", with: "").lowercased()
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: "/Applications"),
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for url in contents where url.pathExtension.lowercased() == "app" {
            let stem = url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "-", with: "")
                .lowercased()
            if stem == normalized {
                return url.path
            }
        }
        return nil
    }

    public static func discoverSparkleApps(
        apps: [DiscoveredApp] = LocalSearchEngine.scanInstalledApplications()
    ) -> [(app: DiscoveredApp, feedURL: URL, shortVersion: String, buildVersion: String)] {
        var found: [(DiscoveredApp, URL, String, String)] = []
        for app in apps {
            let infoURL = URL(fileURLWithPath: app.path).appendingPathComponent("Contents/Info.plist")
            guard let plist = NSDictionary(contentsOf: infoURL) as? [String: Any],
                  let feedStr = (plist["SUFeedURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let feedURL = URL(string: feedStr),
                  let scheme = feedURL.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else {
                continue
            }
            let shortVer = (plist["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let buildVer = (plist["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            found.append((app, feedURL, shortVer, buildVer))
        }
        return found
    }

    public static func parseSparkleAppcastXML(
        _ data: Data
    ) -> (shortVersion: String, buildVersion: String, downloadURL: String?, releaseNotes: String?)? {
        final class AppcastParserDelegate: NSObject, XMLParserDelegate {
            struct ParsedItem {
                var shortVersion: String = ""
                var buildVersion: String = ""
                var downloadURL: String?
                var descriptionText: String = ""
            }

            var items: [ParsedItem] = []
            private var currentItem: ParsedItem?
            private var currentElement: String = ""
            private var elementText: String = ""

            func parser(
                _ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]
            ) {
                let name = (qName ?? elementName).lowercased()
                currentElement = name
                elementText = ""

                if name == "item" {
                    currentItem = ParsedItem()
                } else if name == "enclosure", currentItem != nil {
                    if let url = attributeDict["url"], currentItem?.downloadURL == nil {
                        currentItem?.downloadURL = url
                    }
                    if let short = attributeDict["sparkle:shortVersionString"] ?? attributeDict["shortVersionString"],
                       !short.isEmpty {
                        currentItem?.shortVersion = short
                    }
                    if let ver = attributeDict["sparkle:version"] ?? attributeDict["version"],
                       !ver.isEmpty {
                        currentItem?.buildVersion = ver
                    }
                }
            }

            func parser(_ parser: XMLParser, foundCharacters string: String) {
                elementText += string
            }

            func parser(
                _ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?
            ) {
                let name = (qName ?? elementName).lowercased()
                let trimmed = elementText.trimmingCharacters(in: .whitespacesAndNewlines)

                if var item = currentItem {
                    if (name == "sparkle:shortversionstring" || name == "shortversionstring"), !trimmed.isEmpty {
                        item.shortVersion = trimmed
                    } else if (name == "sparkle:version" || name == "version"), !trimmed.isEmpty {
                        item.buildVersion = trimmed
                    } else if name == "link", item.downloadURL == nil, !trimmed.isEmpty {
                        item.downloadURL = trimmed
                    } else if name == "description", item.descriptionText.isEmpty, !trimmed.isEmpty {
                        item.descriptionText = trimmed
                    }
                    currentItem = item
                }

                if name == "item", let finished = currentItem {
                    if !finished.shortVersion.isEmpty || !finished.buildVersion.isEmpty {
                        items.append(finished)
                    }
                    currentItem = nil
                }
                currentElement = ""
                elementText = ""
            }
        }

        let delegate = AppcastParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), !delegate.items.isEmpty else {
            return nil
        }

        let sorted = delegate.items.sorted { a, b in
            let vA = a.shortVersion.isEmpty ? a.buildVersion : a.shortVersion
            let vB = b.shortVersion.isEmpty ? b.buildVersion : b.shortVersion
            let cmp = compareVersions(vA, vB)
            if cmp != .orderedSame {
                return cmp == .orderedDescending
            }
            return compareVersions(a.buildVersion, b.buildVersion) == .orderedDescending
        }
        guard let newest = sorted.first else { return nil }
        return (
            newest.shortVersion.isEmpty ? newest.buildVersion : newest.shortVersion,
            newest.buildVersion,
            newest.downloadURL,
            newest.descriptionText.isEmpty ? nil : newest.descriptionText
        )
    }

    public static func checkBrewUpdates() async -> (candidates: [AppUpdateCandidate], brewAvailable: Bool, error: String?) {
        guard let brewPath = findBrewExecutable() else {
            return ([], false, nil)
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: brewPath)
                p.arguments = ["outdated", "--json=v2"]
                var env = ProcessInfo.processInfo.environment
                env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
                p.environment = env
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice

                let sema = DispatchSemaphore(value: 0)
                p.terminationHandler = { _ in sema.signal() }

                do {
                    try p.run()
                } catch {
                    continuation.resume(returning: ([], true, OmniL10n.locf("运行 brew 失败：%@", "\(error.localizedDescription)")))
                    return
                }

                let readLock = NSLock()
                var data = Data()
                let readGroup = DispatchGroup()
                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let captured = pipe.fileHandleForReading.readDataToEndOfFile()
                    readLock.lock()
                    data = captured
                    readLock.unlock()
                    readGroup.leave()
                }

                if sema.wait(timeout: .now() + 18) == .timedOut {
                    p.terminate()
                    _ = readGroup.wait(timeout: .now() + 0.3)
                    try? pipe.fileHandleForReading.close()
                    continuation.resume(returning: ([], true, OmniL10n.loc("brew outdated 检查超时")))
                    return
                }
                guard readGroup.wait(timeout: .now() + 1.5) == .success else {
                    try? pipe.fileHandleForReading.close()
                    continuation.resume(returning: ([], true, OmniL10n.loc("brew outdated 检查超时")))
                    return
                }

                readLock.lock()
                let snapshot = data
                readLock.unlock()

                let candidates = parseBrewOutdatedJSON(snapshot)
                continuation.resume(returning: (candidates, true, nil))
            }
        }
    }

    public static func checkSparkleUpdates(
        apps: [DiscoveredApp] = LocalSearchEngine.scanInstalledApplications()
    ) async -> [AppUpdateCandidate] {
        let sparkleApps = discoverSparkleApps(apps: apps)
        guard !sparkleApps.isEmpty else { return [] }

        return await withTaskGroup(of: AppUpdateCandidate?.self, returning: [AppUpdateCandidate].self) { group in
            for entry in sparkleApps {
                group.addTask {
                    var req = URLRequest(url: entry.feedURL)
                    req.timeoutInterval = 6
                    req.setValue("OmniKit/1.0 SparkleChecker", forHTTPHeaderField: "User-Agent")
                    guard let (data, response) = try? await sharedSession.data(for: req),
                          let http = response as? HTTPURLResponse,
                          (200...299).contains(http.statusCode),
                          let parsed = parseSparkleAppcastXML(data) else {
                        return nil
                    }

                    let localVer = entry.shortVersion.isEmpty ? entry.buildVersion : entry.shortVersion
                    let remoteVer = parsed.shortVersion.isEmpty ? parsed.buildVersion : parsed.shortVersion
                    guard !localVer.isEmpty, !remoteVer.isEmpty else { return nil }

                    var hasNewer = compareVersions(localVer, remoteVer) == .orderedAscending
                    if !hasNewer && localVer == remoteVer && !entry.buildVersion.isEmpty && !parsed.buildVersion.isEmpty {
                        hasNewer = compareVersions(entry.buildVersion, parsed.buildVersion) == .orderedAscending
                    }
                    guard hasNewer else { return nil }

                    return AppUpdateCandidate(
                        id: "sparkle.\(entry.app.path)",
                        name: entry.app.displayName,
                        currentVersion: localVer,
                        latestVersion: remoteVer,
                        source: .sparkleApp,
                        appPath: entry.app.path,
                        homepageURL: entry.feedURL.absoluteString,
                        downloadURL: parsed.downloadURL,
                        releaseNotes: parsed.releaseNotes
                    )
                }
            }

            var results: [AppUpdateCandidate] = []
            for await item in group {
                if let item {
                    results.append(item)
                }
            }
            return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}
