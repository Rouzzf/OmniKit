import Foundation

public struct BrewPackageItem: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let fullName: String
    public let version: String
    public let isCask: Bool
    public let isLeaf: Bool
    public let isOutdated: Bool
    public let latestVersion: String?
    public let desc: String
    public let homepage: String?
    public let dependencies: [String]
    public let isPinned: Bool

    public init(
        id: String,
        name: String,
        fullName: String,
        version: String,
        isCask: Bool,
        isLeaf: Bool,
        isOutdated: Bool,
        latestVersion: String? = nil,
        desc: String,
        homepage: String? = nil,
        dependencies: [String] = [],
        isPinned: Bool = false
    ) {
        self.id = id
        self.name = name
        self.fullName = fullName
        self.version = version
        self.isCask = isCask
        self.isLeaf = isLeaf
        self.isOutdated = isOutdated
        self.latestVersion = latestVersion
        self.desc = desc
        self.homepage = homepage
        self.dependencies = dependencies
        self.isPinned = isPinned
    }
}

public struct BrewInventorySnapshot: Sendable, Equatable {
    public let packages: [BrewPackageItem]
    public let brewAvailable: Bool
    public let brewPath: String?
    public let errorMessage: String?

    public init(packages: [BrewPackageItem], brewAvailable: Bool, brewPath: String? = nil, errorMessage: String? = nil) {
        self.packages = packages
        self.brewAvailable = brewAvailable
        self.brewPath = brewPath
        self.errorMessage = errorMessage
    }
}

/// Native Homebrew package, cask, dependency, cleanup, doctor, and Brewfile manager (`brew --json=v2`).
public enum BrewManagerEngine {
    public static func parseLeavesOutput(_ output: String) -> Set<String> {
        Set(
            output
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { line in
                    // Normalize tap-qualified formulae such as homebrew/core/git -> git
                    (line as NSString).lastPathComponent
                }
        )
    }

    public static func parseOutdatedMap(_ data: Data) -> [String: String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var map: [String: String] = [:]
        if let formulae = json["formulae"] as? [[String: Any]] {
            for f in formulae {
                guard let name = f["name"] as? String else { continue }
                if let current = f["current_version"] as? String, !current.isEmpty {
                    map["formula:\(name)"] = current
                }
            }
        }
        if let casks = json["casks"] as? [[String: Any]] {
            for c in casks {
                guard let token = c["name"] as? String else { continue }
                if let current = c["current_version"] as? String, !current.isEmpty {
                    map["cask:\(token)"] = current
                }
            }
        }
        return map
    }

    public static func parseInstalledJSON(
        _ data: Data,
        leaves: Set<String> = [],
        outdatedMap: [String: String] = [:]
    ) -> [BrewPackageItem] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var items: [BrewPackageItem] = []

        if let formulae = json["formulae"] as? [[String: Any]] {
            for f in formulae {
                guard let name = f["name"] as? String else { continue }
                let fullName = (f["full_name"] as? String) ?? name
                let installedArr = f["installed"] as? [[String: Any]] ?? []
                let version = (installedArr.first?["version"] as? String)
                    ?? ((f["versions"] as? [String: Any])?["stable"] as? String)
                    ?? "—"
                let outdatedFlag = (f["outdated"] as? Bool) ?? false
                let latestFromMap = outdatedMap["formula:\(fullName)"] ?? outdatedMap["formula:\(name)"]
                let stableVersion = (f["versions"] as? [String: Any])?["stable"] as? String
                let latestVersion = latestFromMap ?? (outdatedFlag ? stableVersion : nil)
                let desc = (f["desc"] as? String) ?? ""
                let homepage = f["homepage"] as? String
                let deps = (f["dependencies"] as? [String]) ?? []
                let isPinned = (f["pinned"] as? Bool) ?? false
                let leaf = leaves.contains(name) || leaves.contains(fullName) || leaves.contains((fullName as NSString).lastPathComponent)

                items.append(BrewPackageItem(
                    id: "formula:\(fullName)",
                    name: name,
                    fullName: fullName,
                    version: version,
                    isCask: false,
                    isLeaf: leaf,
                    isOutdated: outdatedFlag || latestFromMap != nil,
                    latestVersion: latestVersion,
                    desc: desc,
                    homepage: homepage,
                    dependencies: deps,
                    isPinned: isPinned
                ))
            }
        }

        if let casks = json["casks"] as? [[String: Any]] {
            for c in casks {
                guard let token = c["token"] as? String else { continue }
                let fullToken = (c["full_token"] as? String) ?? token
                let displayName = (c["name"] as? [String])?.first ?? token
                let installedVer = (c["installed"] as? String) ?? (c["version"] as? String) ?? "—"
                let latestVer = (c["version"] as? String)
                let outdatedFlag = (c["outdated"] as? Bool) ?? false
                let latestFromMap = outdatedMap["cask:\(fullToken)"] ?? outdatedMap["cask:\(token)"]
                let desc = (c["desc"] as? String) ?? ""
                let homepage = c["homepage"] as? String

                items.append(BrewPackageItem(
                    id: "cask:\(fullToken)",
                    name: displayName,
                    fullName: fullToken,
                    version: installedVer,
                    isCask: true,
                    isLeaf: true,
                    isOutdated: outdatedFlag || latestFromMap != nil,
                    latestVersion: latestFromMap ?? (outdatedFlag ? latestVer : nil),
                    desc: desc,
                    homepage: homepage,
                    dependencies: [],
                    isPinned: false
                ))
            }
        }

        return items.sorted {
            if $0.isOutdated != $1.isOutdated { return $0.isOutdated && !$1.isOutdated }
            if $0.isLeaf != $1.isLeaf { return $0.isLeaf && !$1.isLeaf }
            return $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending
        }
    }

    public static func loadInstalled() async -> BrewInventorySnapshot {
        await Task.detached(priority: .userInitiated) {
            guard let brew = LocalServicesEngine.discoverBrewExecutable() else {
                return BrewInventorySnapshot(packages: [], brewAvailable: false, brewPath: nil, errorMessage: nil)
            }
            let leavesRes = runCommand(executable: brew, arguments: ["leaves"])
            let leaves = leavesRes.exitCode == 0 ? parseLeavesOutput(leavesRes.stdout) : []

            let outdatedRes = runCommand(executable: brew, arguments: ["outdated", "--json=v2"])
            let outdatedMap = outdatedRes.exitCode == 0 ? parseOutdatedMap(outdatedRes.stdoutData) : [:]

            let infoRes = runCommand(executable: brew, arguments: ["info", "--json=v2", "--installed"])
            guard infoRes.exitCode == 0 else {
                let errText = [infoRes.stdout, infoRes.stderr]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                return BrewInventorySnapshot(
                    packages: [],
                    brewAvailable: true,
                    brewPath: brew,
                    errorMessage: errText
                )
            }
            let items = parseInstalledJSON(infoRes.stdoutData, leaves: leaves, outdatedMap: outdatedMap)
            return BrewInventorySnapshot(packages: items, brewAvailable: true, brewPath: brew, errorMessage: nil)
        }.value
    }

    public static func isValidPackageIdentifier(_ name: String) -> Bool {
        guard !name.isEmpty,
              !name.hasPrefix("-"),
              !name.contains("..") else {
            return false
        }
        return name.unicodeScalars.allSatisfy { s in
            (s.value >= 48 && s.value <= 57) // 0-9
                || (s.value >= 65 && s.value <= 90) // A-Z
                || (s.value >= 97 && s.value <= 122) // a-z
                || s == "@" || s == "." || s == "_" || s == "+" || s == "/" || s == "-"
        }
    }

    public static func upgrade(item: BrewPackageItem) async -> (ok: Bool, output: String) {
        guard isValidPackageIdentifier(item.fullName) else { return (false, item.fullName) }
        return await runBrewCommand(item.isCask ? ["upgrade", "--cask", "--", item.fullName] : ["upgrade", "--", item.fullName])
    }

    public static func upgradeAllOutdated() async -> (ok: Bool, output: String) {
        await runBrewCommand(["upgrade"])
    }

    public static func uninstall(item: BrewPackageItem) async -> (ok: Bool, output: String) {
        guard isValidPackageIdentifier(item.fullName) else { return (false, item.fullName) }
        return await runBrewCommand(item.isCask ? ["uninstall", "--cask", "--", item.fullName] : ["uninstall", "--", item.fullName])
    }

    public static func togglePin(item: BrewPackageItem) async -> (ok: Bool, output: String) {
        guard !item.isCask, isValidPackageIdentifier(item.fullName) else { return (false, "") }
        let verb = item.isPinned ? "unpin" : "pin"
        return await runBrewCommand([verb, "--", item.fullName])
    }

    public static func runCleanup(dryRun: Bool = false) async -> (ok: Bool, output: String) {
        await runBrewCommand(dryRun ? ["cleanup", "-n"] : ["cleanup", "--prune=all"])
    }

    public static func runDoctor() async -> (ok: Bool, output: String) {
        await runBrewCommand(["doctor"])
    }

    public static func exportBrewfile() async -> (ok: Bool, content: String) {
        await Task.detached(priority: .userInitiated) {
            guard let brew = LocalServicesEngine.discoverBrewExecutable() else {
                return (false, OmniL10n.loc("未找到 brew 可执行文件"))
            }
            let res = runCommand(executable: brew, arguments: ["bundle", "dump", "--file=-", "--force"])
            if res.exitCode == 0 {
                return (true, res.stdout)
            }
            let err = [res.stdout, res.stderr]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            return (false, err)
        }.value
    }

    private static func runBrewCommand(_ arguments: [String]) async -> (ok: Bool, output: String) {
        await Task.detached(priority: .userInitiated) {
            guard let brew = LocalServicesEngine.discoverBrewExecutable() else {
                return (false, OmniL10n.loc("未找到 brew 可执行文件"))
            }
            let res = runCommand(executable: brew, arguments: arguments)
            let combined = [res.stdout, res.stderr]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            return (res.exitCode == 0, combined.isEmpty ? "brew \(arguments.joined(separator: " "))" : combined)
        }.value
    }

    private static func runCommand(executable: String, arguments: [String]) -> (exitCode: Int32, stdoutData: Data, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:\(env["PATH"] ?? "")"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_COLOR"] = "1"
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        do {
            try proc.run()
            var stderrData = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            proc.waitUntilExit()
            return (
                proc.terminationStatus,
                stdoutData,
                String(data: stdoutData, encoding: .utf8) ?? "",
                String(data: stderrData, encoding: .utf8) ?? ""
            )
        } catch {
            let msg = error.localizedDescription
            return (-1, Data(), "", msg)
        }
    }
}
