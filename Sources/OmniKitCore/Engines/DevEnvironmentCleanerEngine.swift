import Foundation

public enum DevEcosystem: String, CaseIterable, Codable, Sendable, Identifiable {
    case node = "Node.js"
    case java = "Java"
    case python = "Python"
    case go = "Go"
    case rust = "Rust"
    case ruby = "Ruby"
    case android = "Android"
    case xcode = "Xcode"
    case homebrew = "Homebrew"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .node: return "shippingbox.fill"
        case .java: return "cup.and.saucer.fill"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .go: return "bolt.horizontal.fill"
        case .rust: return "gearshape.2.fill"
        case .ruby: return "diamond.fill"
        case .android: return "smartphone"
        case .xcode: return "hammer.fill"
        case .homebrew: return "mug.fill"
        }
    }

    public var accentHex: String {
        switch self {
        case .node: return "#30D158"
        case .java: return "#FF9F0A"
        case .python: return "#0A84FF"
        case .go: return "#00C7BE"
        case .rust: return "#FF6B35"
        case .ruby: return "#FF453A"
        case .android: return "#34C759"
        case .xcode: return "#5E5CE6"
        case .homebrew: return "#F59E0B"
        }
    }
}

public struct DevRuntimeItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let ecosystem: DevEcosystem
    public let manager: String
    public let version: String
    public let displayName: String
    public let path: URL
    public let sizeBytes: UInt64
    public let isActiveOrDefault: Bool
    public let requiresAdmin: Bool
    public let uninstallHint: String
    public var isSelected: Bool

    public init(
        ecosystem: DevEcosystem,
        manager: String,
        version: String,
        displayName: String,
        path: URL,
        sizeBytes: UInt64,
        isActiveOrDefault: Bool = false,
        requiresAdmin: Bool = false,
        uninstallHint: String = "",
        isSelected: Bool = false
    ) {
        self.id = path.path
        self.ecosystem = ecosystem
        self.manager = manager
        self.version = version
        self.displayName = displayName
        self.path = path
        self.sizeBytes = sizeBytes
        self.isActiveOrDefault = isActiveOrDefault
        self.requiresAdmin = requiresAdmin
        self.uninstallHint = uninstallHint
        self.isSelected = isSelected
    }
}

public struct ProjectJunkItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let projectName: String
    public let artifactKind: String
    public let path: URL
    public let sizeBytes: UInt64
    public let daysSinceModified: Int
    public let gitDaysSinceCommit: Int?
    public var isSelected: Bool

    public var isZombieProject: Bool {
        (gitDaysSinceCommit ?? daysSinceModified) >= 30
    }

    public init(
        projectName: String,
        artifactKind: String,
        path: URL,
        sizeBytes: UInt64,
        daysSinceModified: Int,
        gitDaysSinceCommit: Int? = nil,
        isSelected: Bool = false
    ) {
        self.id = path.path
        self.projectName = projectName
        self.artifactKind = artifactKind
        self.path = path
        self.sizeBytes = sizeBytes
        self.daysSinceModified = daysSinceModified
        self.gitDaysSinceCommit = gitDaysSinceCommit
        self.isSelected = isSelected
    }
}

public struct LargeFileItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let fileExtension: String
    public let path: URL
    public let sizeBytes: UInt64
    public let modifiedAt: Date
    public var isSelected: Bool

    public init(
        name: String,
        fileExtension: String,
        path: URL,
        sizeBytes: UInt64,
        modifiedAt: Date,
        isSelected: Bool = false
    ) {
        self.id = path.path
        self.name = name
        self.fileExtension = fileExtension
        self.path = path
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.isSelected = isSelected
    }
}

public enum DevEnvironmentCleanerEngine {
    public static func defaultProjectRoots(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        let candidates = ["Downloads", "Desktop", "Documents", "Projects", "Developer", "Workspace", "Code", "Work"]
            .map { homeDirectory.appendingPathComponent($0, isDirectory: true) }
        return candidates.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    public static func defaultLargeFileRoots(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        let candidates = ["Downloads", "Desktop", "Documents", "Movies"]
            .map { homeDirectory.appendingPathComponent($0, isDirectory: true) }
        return candidates.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: - Multi-Version Runtime Scanner

    public static func scanDevRuntimes(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        homebrewRoots: [URL]? = nil,
        systemJVMDirectories: [URL]? = nil
    ) -> [DevRuntimeItem] {
        let fm = FileManager.default
        var results: [DevRuntimeItem] = []

        func directoryChildren(_ url: URL) -> [URL] {
            let entries = (try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            return entries.filter { child in
                let vals = try? child.resourceValues(forKeys: [.isSymbolicLinkKey])
                return vals?.isSymbolicLink != true
            }
        }

        var seenRuntimePaths = Set<String>()
        func appendRuntime(_ item: DevRuntimeItem) {
            let key = item.path.resolvingSymlinksInPath().standardizedFileURL.path
            guard seenRuntimePaths.insert(key).inserted else { return }
            results.append(item)
        }

        // 1. Node.js: nvm, fnm, volta, mise, asdf
        let nvmResolvedDefault = resolveNVMAlias(name: "default", nvmDir: homeDirectory.appendingPathComponent(".nvm"))
        for url in directoryChildren(homeDirectory.appendingPathComponent(".nvm/versions/node")) {
            let ver = url.lastPathComponent
            let isDefault: Bool
            if let target = nvmResolvedDefault, !target.isEmpty {
                isDefault = ver == target
                    || ver == "v\(target)"
                    || ver.hasPrefix("v\(target).")
                    || ver.hasPrefix("\(target).")
            } else {
                isDefault = false
            }
            appendRuntime(DevRuntimeItem(
                ecosystem: .node, manager: "nvm", version: ver,
                displayName: "Node.js \(ver)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url),
                isActiveOrDefault: isDefault, uninstallHint: "nvm uninstall \(ver)"
            ))
        }

        for fnmBase in [
            homeDirectory.appendingPathComponent("Library/Application Support/fnm/node-versions"),
            homeDirectory.appendingPathComponent(".local/share/fnm/node-versions")
        ] {
            for url in directoryChildren(fnmBase) {
                let ver = url.lastPathComponent
                results.append(DevRuntimeItem(
                    ecosystem: .node, manager: "fnm", version: ver,
                    displayName: "Node.js \(ver)", path: url,
                    sizeBytes: AppUninstallerEngine.directorySize(at: url),
                    uninstallHint: "fnm uninstall \(ver)"
                ))
            }
        }

        for url in directoryChildren(homeDirectory.appendingPathComponent(".volta/tools/image/node")) {
            let ver = url.lastPathComponent
            results.append(DevRuntimeItem(
                ecosystem: .node, manager: "Volta", version: ver,
                displayName: "Node.js v\(ver)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }

        // 2. mise / asdf polyglot multi-versions
        for toolURL in directoryChildren(homeDirectory.appendingPathComponent(".local/share/mise/installs")) {
            let eco = mapToolNameToEcosystem(toolURL.lastPathComponent)
            for verURL in directoryChildren(toolURL) {
                let ver = verURL.lastPathComponent
                results.append(DevRuntimeItem(
                    ecosystem: eco, manager: "mise", version: ver,
                    displayName: "\(toolURL.lastPathComponent) \(ver)", path: verURL,
                    sizeBytes: AppUninstallerEngine.directorySize(at: verURL),
                    uninstallHint: "mise uninstall \(toolURL.lastPathComponent)@\(ver)"
                ))
            }
        }
        for toolURL in directoryChildren(homeDirectory.appendingPathComponent(".asdf/installs")) {
            let eco = mapToolNameToEcosystem(toolURL.lastPathComponent)
            for verURL in directoryChildren(toolURL) {
                let ver = verURL.lastPathComponent
                results.append(DevRuntimeItem(
                    ecosystem: eco, manager: "asdf", version: ver,
                    displayName: "\(toolURL.lastPathComponent) \(ver)", path: verURL,
                    sizeBytes: AppUninstallerEngine.directorySize(at: verURL),
                    uninstallHint: "asdf uninstall \(toolURL.lastPathComponent) \(ver)"
                ))
            }
        }

        // 3. Python: pyenv, uv, miniconda / anaconda / conda envs
        let pyenvGlobal = try? String(contentsOf: homeDirectory.appendingPathComponent(".pyenv/version"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for url in directoryChildren(homeDirectory.appendingPathComponent(".pyenv/versions")) {
            let ver = url.lastPathComponent
            let isActive = pyenvGlobal == ver
            results.append(DevRuntimeItem(
                ecosystem: .python, manager: "pyenv", version: ver,
                displayName: "Python \(ver)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url),
                isActiveOrDefault: isActive, uninstallHint: "pyenv uninstall \(ver)"
            ))
        }
        for url in directoryChildren(homeDirectory.appendingPathComponent(".local/share/uv/python")) {
            let ver = url.lastPathComponent
            results.append(DevRuntimeItem(
                ecosystem: .python, manager: "uv", version: ver,
                displayName: "Python \(ver)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }
        for condaName in ["miniconda3", "anaconda3", "miniforge3", "mambaforge"] {
            let envsDir = homeDirectory.appendingPathComponent("\(condaName)/envs")
            for url in directoryChildren(envsDir) {
                results.append(DevRuntimeItem(
                    ecosystem: .python, manager: "Conda", version: url.lastPathComponent,
                    displayName: "Conda env: \(url.lastPathComponent)", path: url,
                    sizeBytes: AppUninstallerEngine.directorySize(at: url),
                    uninstallHint: "conda env remove -n \(url.lastPathComponent)"
                ))
            }
        }

        // 4. Java: SDKMAN + User/System JVMs
        let sdkJavaCurrent = resolvedSymlinkTarget(at: homeDirectory.appendingPathComponent(".sdkman/candidates/java/current"))
        for url in directoryChildren(homeDirectory.appendingPathComponent(".sdkman/candidates/java")) {
            let name = url.lastPathComponent
            if name == "current" { continue }
            let isCurrent = sdkJavaCurrent != nil && sdkJavaCurrent == url.resolvingSymlinksInPath().standardizedFileURL.path
            appendRuntime(DevRuntimeItem(
                ecosystem: .java, manager: "SDKMAN", version: name,
                displayName: "JDK \(name)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url),
                isActiveOrDefault: isCurrent, uninstallHint: "sdk uninstall java \(name)"
            ))
        }
        let jvmDirs = systemJVMDirectories ?? [
            homeDirectory.appendingPathComponent("Library/Java/JavaVirtualMachines"),
            URL(fileURLWithPath: "/Library/Java/JavaVirtualMachines")
        ]
        for jvmDir in jvmDirs {
            let needsAdmin = jvmDir.path.hasPrefix("/Library/")
            for url in directoryChildren(jvmDir) where url.pathExtension.lowercased() == "jdk" {
                let ver = url.deletingPathExtension().lastPathComponent
                appendRuntime(DevRuntimeItem(
                    ecosystem: .java, manager: needsAdmin ? OmniL10n.loc("系统 JVM") : OmniL10n.loc("用户 JVM"), version: ver,
                    displayName: "JDK \(ver)", path: url,
                    sizeBytes: AppUninstallerEngine.directorySize(at: url),
                    requiresAdmin: needsAdmin
                ))
            }
        }

        // 5. Go SDKs (~/sdk/go*)
        for url in directoryChildren(homeDirectory.appendingPathComponent("sdk")) where url.lastPathComponent.hasPrefix("go") {
            let ver = url.lastPathComponent
            appendRuntime(DevRuntimeItem(
                ecosystem: .go, manager: "Go SDK", version: ver,
                displayName: ver, path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }

        // 6. Rust toolchains
        let rustDefault = readRustDefaultToolchain(homeDirectory: homeDirectory)
        for url in directoryChildren(homeDirectory.appendingPathComponent(".rustup/toolchains")) {
            let name = url.lastPathComponent
            let isDefault: Bool
            if let rustDefault {
                isDefault = name == rustDefault || name.hasPrefix(rustDefault + "-")
            } else {
                isDefault = name.hasPrefix("stable")
            }
            appendRuntime(DevRuntimeItem(
                ecosystem: .rust, manager: "rustup", version: name,
                displayName: "Rust \(name)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url),
                isActiveOrDefault: isDefault, uninstallHint: "rustup toolchain uninstall \(name)"
            ))
        }

        // 7. Ruby: rbenv / rvm
        let rbenvGlobal = try? String(contentsOf: homeDirectory.appendingPathComponent(".rbenv/version"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for url in directoryChildren(homeDirectory.appendingPathComponent(".rbenv/versions")) {
            let ver = url.lastPathComponent
            results.append(DevRuntimeItem(
                ecosystem: .ruby, manager: "rbenv", version: ver,
                displayName: "Ruby \(ver)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url),
                isActiveOrDefault: rbenvGlobal == ver
            ))
        }
        for url in directoryChildren(homeDirectory.appendingPathComponent(".rvm/rubies")) {
            let ver = url.lastPathComponent
            results.append(DevRuntimeItem(
                ecosystem: .ruby, manager: "rvm", version: ver,
                displayName: ver, path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }

        // 8. Android SDK NDK / Platforms / System Images
        let androidSDK = homeDirectory.appendingPathComponent("Library/Android/sdk")
        for sub in ["ndk", "platforms", "system-images", "build-tools"] {
            for url in directoryChildren(androidSDK.appendingPathComponent(sub)) {
                results.append(DevRuntimeItem(
                    ecosystem: .android, manager: "Android \(sub)", version: url.lastPathComponent,
                    displayName: "\(sub)/\(url.lastPathComponent)", path: url,
                    sizeBytes: AppUninstallerEngine.directorySize(at: url)
                ))
            }
        }

        // 9. Xcode Archives, iOS DeviceSupport, Simulators
        let devLib = homeDirectory.appendingPathComponent("Library/Developer")
        for url in directoryChildren(devLib.appendingPathComponent("Xcode/iOS DeviceSupport")) {
            results.append(DevRuntimeItem(
                ecosystem: .xcode, manager: "iOS DeviceSupport", version: url.lastPathComponent,
                displayName: "DeviceSupport \(url.lastPathComponent)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }
        for url in directoryChildren(devLib.appendingPathComponent("Xcode/Archives")) {
            results.append(DevRuntimeItem(
                ecosystem: .xcode, manager: "Xcode Archives", version: url.lastPathComponent,
                displayName: "Archive \(url.lastPathComponent)", path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }
        for url in directoryChildren(devLib.appendingPathComponent("CoreSimulator/Devices")) {
            let plistURL = url.appendingPathComponent("device.plist")
            let plist = NSDictionary(contentsOf: plistURL) as? [String: Any]
            let devName = (plist?["name"] as? String) ?? url.lastPathComponent
            let runtime = ((plist?["runtime"] as? String) ?? "")
                .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
            let label = runtime.isEmpty ? devName : "\(devName) (\(runtime))"
            results.append(DevRuntimeItem(
                ecosystem: .xcode, manager: "Simulator", version: runtime.isEmpty ? devName : runtime,
                displayName: label, path: url,
                sizeBytes: AppUninstallerEngine.directorySize(at: url)
            ))
        }

        // 10. Homebrew Multi-Version Cellar (only list formulas with >= 2 installed versions)
        let brewPrefixes = homebrewRoots ?? [
            URL(fileURLWithPath: "/opt/homebrew"),
            URL(fileURLWithPath: "/usr/local")
        ]
        for prefix in brewPrefixes {
            let cellar = prefix.appendingPathComponent("Cellar")
            let optDir = prefix.appendingPathComponent("opt")
            for formulaDir in directoryChildren(cellar) {
                let versions = directoryChildren(formulaDir)
                guard versions.count > 1 else { continue }
                let linkedTarget = resolvedSymlinkTarget(at: optDir.appendingPathComponent(formulaDir.lastPathComponent))
                for verURL in versions {
                    let isLinked = linkedTarget != nil && linkedTarget == verURL.resolvingSymlinksInPath().standardizedFileURL.path
                    let pkgName = formulaDir.lastPathComponent
                    let ver = verURL.lastPathComponent
                    appendRuntime(DevRuntimeItem(
                        ecosystem: .homebrew,
                        manager: "Brew Cellar",
                        version: ver,
                        displayName: "\(pkgName) \(ver)",
                        path: verURL,
                        sizeBytes: AppUninstallerEngine.directorySize(at: verURL),
                        isActiveOrDefault: isLinked,
                        uninstallHint: "brew cleanup \(pkgName)"
                    ))
                }
            }
        }

        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    // MARK: - Project Build Junk Scanner (node_modules / target / .build / Pods / .venv)

    /// Resolves the actual Git metadata directory for a repo, supporting both normal `.git/` folders
    /// and worktree/submodule `.git` files containing `gitdir: <path>`.
    private static func resolveGitDirectory(in dir: URL) -> URL? {
        let fm = FileManager.default
        let dotGit = dir.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dotGit.path, isDirectory: &isDir) else { return nil }
        if isDir.boolValue {
            return dotGit
        }
        guard let rawData = try? Data(contentsOf: dotGit),
              let firstLine = String(decoding: rawData, as: UTF8.self)
                .components(separatedBy: .newlines)
                .first?
                .trimmingCharacters(in: .whitespaces),
              firstLine.hasPrefix("gitdir:") else {
            return nil
        }
        let target = String(firstLine.dropFirst("gitdir:".count)).trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return nil }
        let resolved: URL
        if target.hasPrefix("/") {
            resolved = URL(fileURLWithPath: target, isDirectory: true)
        } else {
            resolved = dir.appendingPathComponent(target, isDirectory: true).standardizedFileURL
        }
        var targetIsDir: ObjCBool = false
        guard fm.fileExists(atPath: resolved.path, isDirectory: &targetIsDir), targetIsDir.boolValue else {
            return nil
        }
        return resolved
    }

    private static func isValidGitTimezoneToken(_ token: Substring) -> Bool {
        guard token.count == 5, let sign = token.first, sign == "+" || sign == "-" else {
            return false
        }
        return token.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Returns elapsed days since the last commit in a Git repository without spawning `git`.
    /// Checks `.git/logs/HEAD` reflog timestamps first (bounded tail read), then falls back to `.git/index` / `.git/HEAD` mtime.
    public static func readLastGitCommitDays(projectDir: URL, now: Date = Date()) -> Int? {
        let fm = FileManager.default
        guard let gitDir = resolveGitDirectory(in: projectDir) else {
            return nil
        }

        let headLogURL = gitDir.appendingPathComponent("logs/HEAD")
        if let fh = try? FileHandle(forReadingFrom: headLogURL) {
            defer { try? fh.close() }
            let fileSize = (try? fh.seekToEnd()) ?? 0
            let readBytes: UInt64 = 4096
            let startOffset = fileSize > readBytes ? fileSize - readBytes : 0
            try? fh.seek(toOffset: startOffset)
            if let data = try? fh.readToEnd(), !data.isEmpty {
                let content = String(decoding: data, as: UTF8.self)
                let lastLine = content
                    .components(separatedBy: .newlines)
                    .last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
                if let line = lastLine,
                   let tabIdx = line.firstIndex(of: "\t") {
                    let prefix = String(line[..<tabIdx])
                    let parts = prefix.split(separator: " ")
                    if parts.count >= 2,
                       isValidGitTimezoneToken(parts[parts.count - 1]),
                       let unixSeconds = TimeInterval(parts[parts.count - 2]),
                       unixSeconds.isFinite,
                       unixSeconds > 0,
                       unixSeconds <= now.timeIntervalSince1970 + 86_400 {
                        let commitDate = Date(timeIntervalSince1970: unixSeconds)
                        return max(0, Calendar.current.dateComponents([.day], from: commitDate, to: now).day ?? 0)
                    }
                }
            }
        }

        for fallback in ["index", "HEAD"] {
            let url = gitDir.appendingPathComponent(fallback)
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let mtime = attrs[.modificationDate] as? Date {
                return max(0, Calendar.current.dateComponents([.day], from: mtime, to: now).day ?? 0)
            }
        }
        return nil
    }

    public static func scanProjectJunk(in roots: [URL], maxDepth: Int = 4) -> [ProjectJunkItem] {
        let fm = FileManager.default
        var results: [ProjectJunkItem] = []
        var visited = Set<String>()
        var gitDaysCache: [String: Int?] = [:]

        func cachedGitDays(for dir: URL, scanRoot: URL) -> Int? {
            let rootPath = scanRoot.standardizedFileURL.path
            var current = dir.standardizedFileURL
            for _ in 0..<5 {
                let key = current.path
                if let cached = gitDaysCache[key] {
                    if let cached { return cached }
                } else {
                    let val = readLastGitCommitDays(projectDir: current)
                    gitDaysCache[key] = val
                    if let val { return val }
                }
                if key == rootPath || key == "/" { break }
                let parent = current.deletingLastPathComponent()
                if parent.path == key { break }
                current = parent
            }
            return nil
        }

        func walk(dir: URL, depth: Int, scanRoot: URL) {
            guard depth <= maxDepth else { return }
            let canonical = dir.resolvingSymlinksInPath().path
            guard visited.insert(canonical).inserted else { return }

            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey],
                options: [.skipsPackageDescendants]
            ) else { return }

            let childNames = Set(children.map(\.lastPathComponent))
            for child in children {
                guard let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey]),
                      vals.isSymbolicLink != true,
                      vals.isPackage != true,
                      vals.isDirectory == true else { continue }

                let name = child.lastPathComponent
                if name == ".git" || name == "Library" { continue }

                if let kind = matchedJunkKind(at: child, name: name, siblingNames: childNames) {
                    let size = AppUninstallerEngine.directorySize(at: child)
                    let days = max(0, Calendar.current.dateComponents([.day], from: vals.contentModificationDate ?? Date(), to: Date()).day ?? 0)
                    let gitDays = cachedGitDays(for: dir, scanRoot: scanRoot)
                    results.append(ProjectJunkItem(
                        projectName: dir.lastPathComponent,
                        artifactKind: kind,
                        path: child,
                        sizeBytes: size,
                        daysSinceModified: days,
                        gitDaysSinceCommit: gitDays,
                        isSelected: false
                    ))
                    continue // Never recurse inside matched build artifacts
                }

                if name.hasPrefix(".") { continue }
                walk(dir: child, depth: depth + 1, scanRoot: scanRoot)
            }
        }

        for root in roots where fm.fileExists(atPath: root.path) {
            walk(dir: root, depth: 0, scanRoot: root)
        }

        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    // MARK: - Large File Scanner

    public static func scanLargeFiles(
        in roots: [URL],
        minBytes: UInt64 = 100 * 1024 * 1024,
        maxResults: Int = 100
    ) -> [LargeFileItem] {
        let fm = FileManager.default
        var items: [LargeFileItem] = []
        var seenCanonicalPaths = Set<String>()

        for root in roots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let fileURL as URL in enumerator {
                guard let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]),
                      vals.isSymbolicLink != true,
                      vals.isRegularFile == true,
                      let fileSize = vals.fileSize else { continue }
                let size = UInt64(max(0, fileSize))
                guard size >= minBytes else { continue }

                let canonical = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
                guard seenCanonicalPaths.insert(canonical).inserted else { continue }

                items.append(LargeFileItem(
                    name: fileURL.lastPathComponent,
                    fileExtension: fileURL.pathExtension.uppercased(),
                    path: fileURL,
                    sizeBytes: size,
                    modifiedAt: vals.contentModificationDate ?? Date(),
                    isSelected: false
                ))
            }
        }

        return Array(items.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(maxResults))
    }

    public static func trashItems(urls: [URL]) -> (trashedCount: Int, freedBytes: UInt64, failedPaths: [String]) {
        AppUninstallerEngine.trashFilesOnly(urls)
    }

    private static func mapToolNameToEcosystem(_ name: String) -> DevEcosystem {
        switch name.lowercased() {
        case "node", "nodejs": return .node
        case "java": return .java
        case "python": return .python
        case "go", "golang": return .go
        case "rust": return .rust
        case "ruby": return .ruby
        default: return .homebrew
        }
    }

    private static func resolvedSymlinkTarget(at url: URL) -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func resolveNVMAlias(name: String, nvmDir: URL) -> String? {
        var current = name
        let aliasBase = nvmDir.appendingPathComponent("alias", isDirectory: true)
        for _ in 0..<6 {
            let aliasFile = aliasBase.appendingPathComponent(current)
            guard let raw = try? String(contentsOf: aliasFile, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else {
                break
            }
            if raw == current { break }
            current = raw
        }
        let targetFile = aliasBase.appendingPathComponent(current)
        if !FileManager.default.fileExists(atPath: targetFile.path) && current == name {
            return nil
        }
        return current
    }

    private static func readRustDefaultToolchain(homeDirectory: URL) -> String? {
        let settingsURL = homeDirectory.appendingPathComponent(".rustup/settings.toml")
        guard let content = try? String(contentsOf: settingsURL, encoding: .utf8) else {
            return nil
        }
        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("default_toolchain") else { continue }
            if let eq = trimmed.firstIndex(of: "=") {
                let rawVal = trimmed[trimmed.index(after: eq)...]
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !rawVal.isEmpty { return rawVal }
            }
        }
        return nil
    }

    private static func matchedJunkKind(at url: URL, name: String, siblingNames: Set<String>) -> String? {
        switch name {
        case "node_modules": return "Node (node_modules)"
        case ".next": return "Next.js (.next)"
        case ".nuxt": return "Nuxt (.nuxt)"
        case ".venv", "venv":
            return FileManager.default.fileExists(atPath: url.appendingPathComponent("pyvenv.cfg").path)
                ? "Python venv"
                : nil
        case "Pods": return siblingNames.contains("Podfile") ? "CocoaPods (Pods)" : nil
        case ".build": return siblingNames.contains("Package.swift") ? "SwiftPM (.build)" : nil
        case "target": return siblingNames.contains("Cargo.toml") ? "Rust (target)" : nil
        case ".gradle", "build":
            if siblingNames.contains("build.gradle") || siblingNames.contains("build.gradle.kts") {
                return "Gradle (\(name))"
            }
            return nil
        default:
            return nil
        }
    }
}
