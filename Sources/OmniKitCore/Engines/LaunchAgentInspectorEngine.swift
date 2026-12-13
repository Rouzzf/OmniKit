import Foundation

public enum LaunchAgentScope: String, Codable, Sendable {
    case user
    case global
}

public struct LaunchAgentEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let plistPath: String
    public let executablePath: String?
    public let runAtLoad: Bool
    public let isDisabled: Bool
    public let isOrphaned: Bool
    public let scope: LaunchAgentScope

    public init(
        id: String,
        label: String,
        plistPath: String,
        executablePath: String?,
        runAtLoad: Bool,
        isDisabled: Bool,
        isOrphaned: Bool,
        scope: LaunchAgentScope
    ) {
        self.id = id
        self.label = label
        self.plistPath = plistPath
        self.executablePath = executablePath
        self.runAtLoad = runAtLoad
        self.isDisabled = isDisabled
        self.isOrphaned = isOrphaned
        self.scope = scope
    }
}

/// Read-only scanner and safe user-scope cleaner for third-party macOS LaunchAgents (never touches Apple system agents).
public enum LaunchAgentInspectorEngine {
    /// Validates that a LaunchAgent label is safe to unload via `launchctl` and never targets Apple system agents.
    public static func isValidUserAgentLabel(_ label: String) -> Bool {
        guard !label.isEmpty,
              label == label.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.lowercased().hasPrefix("com.apple."),
              !label.hasPrefix("-"),
              !label.contains("/") else {
            return false
        }
        return label.unicodeScalars.allSatisfy { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) }
    }

    private static func defaultPathExists(_ path: String) -> Bool {
        var st = stat()
        if stat(path, &st) == 0 {
            return true
        }
        // Only treat missing path/component as orphaned; permission errors keep the agent non-orphaned.
        return errno == EACCES || errno == EPERM
    }

    public static func parsePlist(
        data: Data,
        plistPath: String,
        scope: LaunchAgentScope,
        fileExists: ((String) -> Bool)? = nil
    ) -> LaunchAgentEntry? {
        guard let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = raw as? [String: Any] else {
            return nil
        }
        let fallbackLabel = ((plistPath as NSString).lastPathComponent as NSString).deletingPathExtension
        let label = (dict["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel = (label?.isEmpty == false) ? label! : fallbackLabel
        guard isValidUserAgentLabel(resolvedLabel) else { return nil }

        let execPath: String? = {
            if let prog = dict["Program"] as? String, !prog.isEmpty {
                return prog
            }
            if let args = dict["ProgramArguments"] as? [String], let first = args.first, !first.isEmpty {
                return first
            }
            return nil
        }()

        let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
        let isDisabled = (dict["Disabled"] as? Bool) ?? false
        let checkExists = fileExists ?? defaultPathExists
        let isOrphaned: Bool = {
            guard let execPath, execPath.hasPrefix("/") else { return false }
            return !checkExists(execPath)
        }()

        return LaunchAgentEntry(
            id: "\(scope.rawValue):\(plistPath)",
            label: resolvedLabel,
            plistPath: plistPath,
            executablePath: execPath,
            runAtLoad: runAtLoad,
            isDisabled: isDisabled,
            isOrphaned: isOrphaned,
            scope: scope
        )
    }

    public static func scanLaunchAgents(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [LaunchAgentEntry] {
        let fm = FileManager.default
        let userDir = homeDirectory.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let globalDir = URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true)

        var entries: [LaunchAgentEntry] = []
        let targets: [(URL, LaunchAgentScope)] = [(userDir, .user), (globalDir, .global)]
        for (dir, scope) in targets {
            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for fileURL in children where fileURL.pathExtension.lowercased() == "plist" {
                guard let data = try? Data(contentsOf: fileURL),
                      let parsed = parsePlist(data: data, plistPath: fileURL.path, scope: scope) else {
                    continue
                }
                entries.append(parsed)
            }
        }

        return entries.sorted {
            if $0.isOrphaned != $1.isOrphaned { return $0.isOrphaned && !$1.isOrphaned }
            if $0.scope != $1.scope { return $0.scope == .user && $1.scope == .global }
            return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
        }
    }

    /// Safely moves a user-scoped LaunchAgent plist to Trash (`~/Library/LaunchAgents` only).
    @discardableResult
    public static func trashUserAgent(
        _ entry: LaunchAgentEntry,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        guard entry.scope == .user else { return false }
        let allowedRoot = homeDirectory
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let rawTarget = URL(fileURLWithPath: entry.plistPath).standardizedFileURL
        let resolvedParent = rawTarget.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        guard resolvedParent == allowedRoot,
              rawTarget.pathExtension.lowercased() == "plist" else {
            return false
        }

        // Reject directories, bundles, and symlinks; require a regular plist file.
        guard let values = try? rawTarget.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              values.isDirectory != true else {
            return false
        }

        let effectiveLabel: String = {
            if let data = try? Data(contentsOf: rawTarget),
               let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
               let dict = raw as? [String: Any],
               let plistLabel = (dict["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !plistLabel.isEmpty {
                return plistLabel
            }
            return entry.label
        }()
        guard isValidUserAgentLabel(effectiveLabel) else { return false }

        // Best-effort bootout so launchd unloads cleanly before trashing
        let uid = getuid()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = ["bootout", "gui/\(uid)/\(effectiveLabel)"]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        if (try? proc.run()) != nil {
            proc.waitUntilExit()
        }

        do {
            try FileManager.default.trashItem(at: rawTarget, resultingItemURL: nil)
            return true
        } catch {
            return false
        }
    }
}
