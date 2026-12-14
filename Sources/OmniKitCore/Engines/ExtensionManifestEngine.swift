import Foundation

public enum ExtensionOutputMode: String, Codable, Sendable, CaseIterable {
    case clipboard
    case toast
    case preview
    case openURL
    case list
}

public struct ExtensionListItem: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let value: String?
    public let url: String?
    public let sfSymbol: String?
    public let badge: String?

    public init(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String = "",
        value: String? = nil,
        url: String? = nil,
        sfSymbol: String? = nil,
        badge: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.url = url
        self.sfSymbol = sfSymbol
        self.badge = badge
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, value, url, sfSymbol, badge
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let titleVal = try c.decode(String.self, forKey: .title)
        let subVal = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? "\(titleVal)-\(subVal)-\(UUID().uuidString.prefix(6))"
        self.title = titleVal
        self.subtitle = subVal
        self.value = try c.decodeIfPresent(String.self, forKey: .value)
        self.url = try c.decodeIfPresent(String.self, forKey: .url)
        self.sfSymbol = try c.decodeIfPresent(String.self, forKey: .sfSymbol)
        self.badge = try c.decodeIfPresent(String.self, forKey: .badge)
    }
}

public struct ExtensionArgumentSpec: Codable, Sendable, Equatable {
    public let name: String
    public let placeholder: String
    public let required: Bool

    public init(name: String, placeholder: String = "", required: Bool = false) {
        self.name = name
        self.placeholder = placeholder
        self.required = required
    }

    private enum CodingKeys: String, CodingKey {
        case name, placeholder, required
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decode(String.self, forKey: .name)
        self.placeholder = try c.decodeIfPresent(String.self, forKey: .placeholder) ?? ""
        self.required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
    }
}

public struct OmniExtensionManifest: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let version: String
    public let author: String
    public let description: String
    public let entryScript: String
    public let interpreter: String?
    public let trigger: String?
    public let keywords: [String]
    public let sfSymbol: String?
    public let outputMode: ExtensionOutputMode
    public let argument: ExtensionArgumentSpec?
    public let homepage: String?
    /// Capabilities the extension declares it uses (transparency only — scripts
    /// still run with the user's full privileges; see docs/EXTENSIONS.md).
    /// Vocabulary: "clipboard", "filesystem", "network", "shell", "applescript".
    public let permissions: [String]

    public init(
        id: String,
        name: String,
        version: String = "1.0.0",
        author: String = "OmniKit Community",
        description: String,
        entryScript: String,
        interpreter: String? = nil,
        trigger: String? = nil,
        keywords: [String] = [],
        sfSymbol: String? = nil,
        outputMode: ExtensionOutputMode = .preview,
        argument: ExtensionArgumentSpec? = nil,
        homepage: String? = nil,
        permissions: [String] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.author = author
        self.description = description
        self.entryScript = entryScript
        self.interpreter = interpreter
        self.trigger = trigger
        self.keywords = keywords
        self.sfSymbol = sfSymbol
        self.outputMode = outputMode
        self.argument = argument
        self.homepage = homepage
        self.permissions = permissions
    }

    /// Human-readable disclosure shown before an extension is enabled/run.
    public var permissionDisclosure: String {
        if permissions.isEmpty {
            return OmniL10n.loc("未声明权限：该脚本将以你的身份完整运行，请先查看源码再启用。")
        }
        return OmniL10n.locf("声明权限：%@（脚本仍以你的身份完整运行，声明仅用于透明披露）", permissions.joined(separator: ", "))
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, version, author, description, entryScript, interpreter, trigger, keywords, sfSymbol, outputMode, argument, homepage, permissions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1.0.0"
        self.author = try c.decodeIfPresent(String.self, forKey: .author) ?? "OmniKit Community"
        self.description = try c.decode(String.self, forKey: .description)
        self.entryScript = try c.decode(String.self, forKey: .entryScript)
        self.interpreter = try c.decodeIfPresent(String.self, forKey: .interpreter)
        self.trigger = try c.decodeIfPresent(String.self, forKey: .trigger)
        self.keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        self.sfSymbol = try c.decodeIfPresent(String.self, forKey: .sfSymbol)
        self.outputMode = try c.decodeIfPresent(ExtensionOutputMode.self, forKey: .outputMode) ?? .preview
        self.argument = try c.decodeIfPresent(ExtensionArgumentSpec.self, forKey: .argument)
        self.homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
        self.permissions = try c.decodeIfPresent([String].self, forKey: .permissions) ?? []
    }
}

public struct InstalledOmniExtension: Identifiable, Sendable, Equatable {
    public var id: String { manifest.id }
    public let manifest: OmniExtensionManifest
    public let directoryPath: String
    public let scriptPath: String
    public let isEnabled: Bool
    public let scriptSourcePreview: String

    public init(
        manifest: OmniExtensionManifest,
        directoryPath: String,
        scriptPath: String,
        isEnabled: Bool,
        scriptSourcePreview: String
    ) {
        self.manifest = manifest
        self.directoryPath = directoryPath
        self.scriptPath = scriptPath
        self.isEnabled = isEnabled
        self.scriptSourcePreview = scriptSourcePreview
    }
}

public struct ExtensionRunResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let outputMode: ExtensionOutputMode

    public init(exitCode: Int32, stdout: String, stderr: String, outputMode: ExtensionOutputMode) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.outputMode = outputMode
    }
}

public enum ExtensionManifestError: LocalizedError, Equatable {
    case invalidManifest(String)
    case unsafeEntryScript(String)
    case missingEntryScript(String)
    case extensionNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .invalidManifest(let msg): return OmniL10n.locf("扩展清单无效：%@", "\(msg)")
        case .unsafeEntryScript(let path): return OmniL10n.locf("不安全的入口脚本路径：%@", "\(path)")
        case .missingEntryScript(let path): return OmniL10n.locf("找不到入口脚本文件：%@", "\(path)")
        case .extensionNotFound(let id): return OmniL10n.locf("未找到扩展：%@", "\(id)")
        }
    }
}

/// Discovers, validates, installs, and executes community extensions (`omnikit-extension.json`).
public enum ExtensionManifestEngine {
    public static let manifestFileName = "omnikit-extension.json"

    public static func isValidExtensionID(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else { return false }
        guard !trimmed.contains("/"), !trimmed.contains("\\"), !trimmed.contains("\0"), !trimmed.contains("..") else {
            return false
        }
        guard let first = trimmed.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first) else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    public static func parseManifest(from data: Data) throws -> OmniExtensionManifest {
        let decoded: OmniExtensionManifest
        do {
            decoded = try JSONDecoder().decode(OmniExtensionManifest.self, from: data)
        } catch {
            throw ExtensionManifestError.invalidManifest(error.localizedDescription)
        }

        let cleanID = decoded.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = decoded.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEntry = decoded.entryScript.trimmingCharacters(in: .whitespacesAndNewlines)

        guard isValidExtensionID(cleanID) else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("id 不能为空且不能包含路径分隔符"))
        }
        guard !cleanName.isEmpty else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("name 不能为空"))
        }
        guard isSafeRelativeEntryScript(cleanEntry) else {
            throw ExtensionManifestError.unsafeEntryScript(cleanEntry)
        }

        return OmniExtensionManifest(
            id: cleanID,
            name: cleanName,
            version: decoded.version,
            author: decoded.author,
            description: decoded.description,
            entryScript: cleanEntry,
            interpreter: decoded.interpreter,
            trigger: decoded.trigger,
            keywords: decoded.keywords,
            sfSymbol: decoded.sfSymbol,
            outputMode: decoded.outputMode,
            argument: decoded.argument,
            homepage: decoded.homepage,
            permissions: decoded.permissions
        )
    }

    public static func isSafeRelativeEntryScript(_ entryScript: String) -> Bool {
        let trimmed = entryScript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") || trimmed.contains("\\") {
            return false
        }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        if parts.contains(where: { $0 == ".." || $0.isEmpty }) {
            return false
        }
        return true
    }

    public static func discoverExtensions(
        in rootDirectory: URL,
        disabledIDs: Set<String> = [],
        seedExamplesIfEmpty: Bool = true
    ) -> [InstalledOmniExtension] {
        let fm = FileManager.default
        try? fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)

        if seedExamplesIfEmpty {
            let entries = (try? fm.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: nil)) ?? []
            if entries.isEmpty {
                seedBuiltInExamples(in: rootDirectory)
            }
        }

        guard let subdirs = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var loaded: [InstalledOmniExtension] = []
        for dirURL in subdirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let manifestURL = dirURL.appendingPathComponent(manifestFileName)
            guard fm.fileExists(atPath: manifestURL.path),
                  let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? parseManifest(from: data) else {
                continue
            }
            let scriptURL = dirURL.appendingPathComponent(manifest.entryScript)
            guard fm.fileExists(atPath: scriptURL.path) else {
                continue
            }
            let sourcePreview = (try? String(contentsOf: scriptURL, encoding: .utf8)) ?? ""
            loaded.append(InstalledOmniExtension(
                manifest: manifest,
                directoryPath: dirURL.path,
                scriptPath: scriptURL.path,
                isEnabled: !disabledIDs.contains(manifest.id),
                scriptSourcePreview: sourcePreview
            ))
        }
        return loaded
    }

    /// Validates an extension folder and reads its script source preview without copying or installing it.
    public static func inspectExtensionFolder(at sourceDirectory: URL) throws -> InstalledOmniExtension {
        let fm = FileManager.default
        let stdSource = sourceDirectory.standardizedFileURL
        let manifestURL = stdSource.appendingPathComponent(manifestFileName)
        guard fm.fileExists(atPath: manifestURL.path) else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.locf("目录中缺少 %@", "\(manifestFileName)"))
        }
        let data = try Data(contentsOf: manifestURL)
        let manifest = try parseManifest(from: data)

        let sourceScriptURL = stdSource.appendingPathComponent(manifest.entryScript)
        guard fm.fileExists(atPath: sourceScriptURL.path) else {
            throw ExtensionManifestError.missingEntryScript(manifest.entryScript)
        }
        let resolvedRoot = stdSource.resolvingSymlinksInPath().path
        let resolvedScript = sourceScriptURL.resolvingSymlinksInPath().path
        guard resolvedScript.hasPrefix(resolvedRoot + "/") else {
            throw ExtensionManifestError.unsafeEntryScript(manifest.entryScript)
        }

        let preview = (try? String(contentsOf: sourceScriptURL, encoding: .utf8)) ?? ""
        return InstalledOmniExtension(
            manifest: manifest,
            directoryPath: stdSource.path,
            scriptPath: sourceScriptURL.path,
            isEnabled: true,
            scriptSourcePreview: preview
        )
    }

    @discardableResult
    public static func installExtension(from sourceDirectory: URL, into rootDirectory: URL) throws -> InstalledOmniExtension {
        let fm = FileManager.default
        let manifestURL = sourceDirectory.appendingPathComponent(manifestFileName)
        guard fm.fileExists(atPath: manifestURL.path) else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.locf("目录中缺少 %@", "\(manifestFileName)"))
        }
        let data = try Data(contentsOf: manifestURL)
        let manifest = try parseManifest(from: data)

        let sourceScriptURL = sourceDirectory.appendingPathComponent(manifest.entryScript)
        guard fm.fileExists(atPath: sourceScriptURL.path) else {
            throw ExtensionManifestError.missingEntryScript(manifest.entryScript)
        }

        try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let cleanID = manifest.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidExtensionID(cleanID) else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("id 不能为空且不能包含路径分隔符"))
        }
        let stdRoot = rootDirectory.standardizedFileURL
        let destDir = stdRoot.appendingPathComponent(cleanID, isDirectory: true).standardizedFileURL
        guard destDir.deletingLastPathComponent() == stdRoot else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("id 不能为空且不能包含路径分隔符"))
        }
        if let enumerator = fm.enumerator(
            at: sourceDirectory,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) {
            for case let url as URL in enumerator {
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                    throw ExtensionManifestError.unsafeEntryScript(url.lastPathComponent)
                }
            }
        }
        if fm.fileExists(atPath: destDir.path) {
            try fm.removeItem(at: destDir)
        }
        try fm.copyItem(at: sourceDirectory, to: destDir)

        let destScriptURL = destDir.appendingPathComponent(manifest.entryScript)
        let resolvedRoot = destDir.resolvingSymlinksInPath().path
        let resolvedScript = destScriptURL.resolvingSymlinksInPath().path
        guard resolvedScript.hasPrefix(resolvedRoot + "/") else {
            try? fm.removeItem(at: destDir)
            throw ExtensionManifestError.unsafeEntryScript(manifest.entryScript)
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destScriptURL.path)
        let preview = (try? String(contentsOf: destScriptURL, encoding: .utf8)) ?? ""

        return InstalledOmniExtension(
            manifest: manifest,
            directoryPath: destDir.path,
            scriptPath: destScriptURL.path,
            isEnabled: true,
            scriptSourcePreview: preview
        )
    }

    public static func uninstallExtension(id: String, in rootDirectory: URL) throws {
        let fm = FileManager.default
        let cleanID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidExtensionID(cleanID) else {
            throw ExtensionManifestError.extensionNotFound(id)
        }
        let stdRoot = rootDirectory.standardizedFileURL
        let directURL = stdRoot.appendingPathComponent(cleanID, isDirectory: true).standardizedFileURL
        guard directURL.deletingLastPathComponent() == stdRoot else {
            throw ExtensionManifestError.extensionNotFound(id)
        }
        if fm.fileExists(atPath: directURL.path) {
            try fm.removeItem(at: directURL)
            return
        }
        let discovered = discoverExtensions(in: rootDirectory, seedExamplesIfEmpty: false)
        if let match = discovered.first(where: { $0.id == cleanID }) {
            let matchURL = URL(fileURLWithPath: match.directoryPath).standardizedFileURL
            if matchURL.deletingLastPathComponent() == stdRoot {
                try fm.removeItem(at: matchURL)
                return
            }
        }
        throw ExtensionManifestError.extensionNotFound(id)
    }

    public static func parseListOutput(from stdout: String) -> [ExtensionListItem] {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return [] }
        if let direct = try? JSONDecoder().decode([ExtensionListItem].self, from: data) {
            return direct
        }
        let lines = trimmed.components(separatedBy: .newlines)
        if !lines.isEmpty {
            return lines.compactMap { line in
                let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { return nil }
                return ExtensionListItem(title: clean, subtitle: OmniL10n.loc("回车复制"), value: clean, sfSymbol: "terminal")
            }
        }
        return []
    }

    @discardableResult
    public static func createExtensionTemplate(
        id rawID: String,
        name rawName: String,
        trigger rawTrigger: String,
        outputMode: ExtensionOutputMode,
        usePython: Bool,
        in rootDirectory: URL
    ) throws -> InstalledOmniExtension {
        let cleanID = rawID
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        guard isValidExtensionID(cleanID) else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("扩展 ID 不能为空且不能包含路径分隔符"))
        }
        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("扩展名称不能为空"))
        }
        let cleanTrigger = rawTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let scriptName = usePython ? "run.py" : "run.sh"

        let manifest = OmniExtensionManifest(
            id: cleanID,
            name: cleanName,
            version: "1.0.0",
            author: "Local User",
            description: "Custom OmniKit Command Palette extension",
            entryScript: scriptName,
            interpreter: usePython ? "/usr/bin/python3" : "/bin/bash",
            trigger: cleanTrigger.isEmpty ? nil : cleanTrigger,
            keywords: [cleanID, cleanName, cleanTrigger].filter { !$0.isEmpty },
            sfSymbol: outputMode == .list ? "list.bullet.rectangle" : "puzzlepiece.extension.fill",
            outputMode: outputMode,
            argument: ExtensionArgumentSpec(name: "query", placeholder: "Optional argument", required: false)
        )

        let pySafeName: String = {
            if let d = try? JSONSerialization.data(withJSONObject: [cleanName], options: []),
               let arr = String(data: d, encoding: .utf8),
               arr.count >= 2 {
                return String(arr.dropFirst().dropLast())
            }
            return "\"Extension\""
        }()
        let bashSafeName = RightClickHelperEngine.shellSingleQuote(cleanName)

        let scriptBody: String
        if usePython {
            if outputMode == .list {
                scriptBody = """
                #!/usr/bin/env python3
                import json, os

                arg = os.environ.get("OMNIKIT_ARG", "").strip() or "hello"
                items = [
                    {
                        "title": f"Upper: {arg.upper()}",
                        "subtitle": "Press Enter to copy",
                        "value": arg.upper(),
                        "sfSymbol": "textformat",
                        "badge": "sample"
                    },
                    {
                        "title": f"Lower: {arg.lower()}",
                        "subtitle": "Press Enter to copy",
                        "value": arg.lower(),
                        "sfSymbol": "textformat.abc",
                        "badge": "sample"
                    }
                ]
                print(json.dumps(items, ensure_ascii=False))
                """
            } else {
                scriptBody = """
                #!/usr/bin/env python3
                import os

                ext_name = \(pySafeName)
                arg = os.environ.get("OMNIKIT_ARG", "").strip() or "OmniKit"
                print(f"Hello from {ext_name}: {arg}")
                """
            }
        } else {
            if outputMode == .list {
                scriptBody = #"""
                #!/usr/bin/env bash
                set -euo pipefail
                ARG="${OMNIKIT_ARG:-hello}"
                SAFE_ARG="${ARG//\\/\\\\}"
                SAFE_ARG="${SAFE_ARG//\"/\\\"}"
                UPPER_ARG="$(printf '%s' "$SAFE_ARG" | tr '[:lower:]' '[:upper:]')"
                LOWER_ARG="$(printf '%s' "$SAFE_ARG" | tr '[:upper:]' '[:lower:]')"
                cat <<JSON
                [
                  {
                    "title": "Upper: ${UPPER_ARG}",
                    "subtitle": "Press Enter to copy",
                    "value": "${UPPER_ARG}",
                    "sfSymbol": "textformat",
                    "badge": "sample"
                  },
                  {
                    "title": "Lower: ${LOWER_ARG}",
                    "subtitle": "Press Enter to copy",
                    "value": "${LOWER_ARG}",
                    "sfSymbol": "textformat.abc",
                    "badge": "sample"
                  }
                ]
                JSON
                """#
            } else {
                scriptBody = """
                #!/usr/bin/env bash
                set -euo pipefail
                EXT_NAME=\(bashSafeName)
                ARG="${OMNIKIT_ARG:-OmniKit}"
                printf 'Hello from %s: %s\\n' "$EXT_NAME" "$ARG"
                """
            }
        }

        let fm = FileManager.default
        let dir = rootDirectory.appendingPathComponent(cleanID, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: dir.appendingPathComponent(manifestFileName), options: .atomic)

        let scriptURL = dir.appendingPathComponent(scriptName)
        try scriptBody.write(to: scriptURL, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        return InstalledOmniExtension(
            manifest: manifest,
            directoryPath: dir.path,
            scriptPath: scriptURL.path,
            isEnabled: true,
            scriptSourcePreview: scriptBody
        )
    }

    public static func runExtension(_ ext: InstalledOmniExtension, argument: String = "", timeoutSeconds: TimeInterval = 10.0) -> ExtensionRunResult {
        let interpreterPath = resolvedInterpreter(for: ext.manifest)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: interpreterPath)
        proc.currentDirectoryURL = URL(fileURLWithPath: ext.directoryPath, isDirectory: true)

        var args = [ext.scriptPath]
        let cleanArg = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanArg.isEmpty {
            args.append(cleanArg)
        }
        proc.arguments = args

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:\(env["PATH"] ?? "")"
        env["OMNIKIT_ARG"] = cleanArg
        env["OMNIKIT_EXT_ID"] = ext.manifest.id
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let doneSem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in
            doneSem.signal()
        }

        do {
            try proc.run()

            var outData = Data()
            var errData = Data()
            let readGroup = DispatchGroup()
            readGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                readGroup.leave()
            }
            readGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                readGroup.leave()
            }

            if doneSem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
                proc.terminate()
                if doneSem.wait(timeout: .now() + 0.5) == .timedOut {
                    kill(proc.processIdentifier, SIGKILL)
                }
                _ = readGroup.wait(timeout: .now() + 0.5)
                try? outPipe.fileHandleForReading.close()
                try? errPipe.fileHandleForReading.close()
                return ExtensionRunResult(
                    exitCode: -1,
                    stdout: "",
                    stderr: "Execution timed out after \(Int(timeoutSeconds))s",
                    outputMode: ext.manifest.outputMode
                )
            }
            _ = readGroup.wait(timeout: .now() + 1.0)
            let stdout = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let stderr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return ExtensionRunResult(
                exitCode: proc.terminationStatus,
                stdout: stdout,
                stderr: stderr,
                outputMode: ext.manifest.outputMode
            )
        } catch {
            return ExtensionRunResult(
                exitCode: -1,
                stdout: "",
                stderr: error.localizedDescription,
                outputMode: ext.manifest.outputMode
            )
        }
    }

    private static func resolvedInterpreter(for manifest: OmniExtensionManifest) -> String {
        if let custom = manifest.interpreter?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        let ext = URL(fileURLWithPath: manifest.entryScript).pathExtension.lowercased()
        switch ext {
        case "py": return "/usr/bin/python3"
        case "rb": return "/usr/bin/ruby"
        case "sh": return "/bin/sh"
        default: return "/bin/zsh"
        }
    }

    public static func seedBuiltInExamples(in rootDirectory: URL) {
        let fm = FileManager.default
        let examples: [(manifest: OmniExtensionManifest, script: String)] = [
            (
                OmniExtensionManifest(
                    id: "git-repo-pulse",
                    name: "Git Repo Pulse",
                    version: "1.0.0",
                    author: "OmniKit",
                    description: "Inspect git branch, status & recent commits for a repository path",
                    entryScript: "run.sh",
                    trigger: "gpulse",
                    keywords: ["git", "branch", "commit", "status", OmniL10n.loc("仓库")],
                    sfSymbol: "arrow.triangle.branch",
                    outputMode: .preview,
                    argument: ExtensionArgumentSpec(name: "repo_path", placeholder: "~/Projects/MyApp", required: false)
                ),
                """
                #!/usr/bin/env zsh
                TARGET="${OMNIKIT_ARG:-$HOME}"
                TARGET="${TARGET/#\\~/$HOME}"
                if [[ ! -d "$TARGET" ]]; then
                  echo "Directory not found: $TARGET"
                  exit 1
                fi
                cd "$TARGET" || exit 1
                if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
                  echo "Not a git repository: $TARGET"
                  echo "Files inside:"
                  ls -la | head -n 15
                  exit 0
                fi
                echo "Repository: $(basename "$(git rev-parse --show-toplevel)")"
                echo "Branch:     $(git branch --show-current)"
                echo ""
                echo "--- Working Tree ---"
                git status -sb
                echo ""
                echo "--- Recent Commits ---"
                git log -n 5 --oneline --decorate
                """
            ),
            (
                OmniExtensionManifest(
                    id: "port-health-check",
                    name: "TCP Port Probe",
                    version: "1.0.0",
                    author: "OmniKit",
                    description: "Test TCP reachability & latency for host:port targets",
                    entryScript: "run.py",
                    trigger: "probe",
                    keywords: ["tcp", "port", "ping", "health", OmniL10n.loc("端口探测")],
                    sfSymbol: "bolt.horizontal.circle",
                    outputMode: .preview,
                    argument: ExtensionArgumentSpec(name: "host:port", placeholder: "127.0.0.1:8080", required: false)
                ),
                """
                #!/usr/bin/env python3
                import os, socket, time

                raw = os.environ.get("OMNIKIT_ARG", "").strip() or "github.com:443"
                host, _, port_str = raw.partition(":")
                port = int(port_str) if port_str.isdigit() else 443

                start = time.perf_counter()
                try:
                    with socket.create_connection((host, port), timeout=3.0):
                        elapsed = (time.perf_counter() - start) * 1000
                        print(f"REACHABLE  {host}:{port}  ({elapsed:.1f} ms)")
                except Exception as exc:
                    print(f"UNREACHABLE {host}:{port}  ({exc})")
                """
            ),
            (
                OmniExtensionManifest(
                    id: "url-slugify",
                    name: "Text to URL Slug",
                    version: "1.0.0",
                    author: "OmniKit",
                    description: "Convert any title or phrase into a clean lowercase kebab-case slug",
                    entryScript: "run.py",
                    trigger: "slug",
                    keywords: ["slug", "kebab", "url", "format", OmniL10n.loc("短链格式")],
                    sfSymbol: "link",
                    outputMode: .clipboard,
                    argument: ExtensionArgumentSpec(name: "text", placeholder: "OmniKit Release Notes", required: false)
                ),
                """
                #!/usr/bin/env python3
                import os, re, unicodedata

                text = os.environ.get("OMNIKIT_ARG", "").strip() or "omnikit-sample-title"
                norm = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii")
                slug = re.sub(r"[^a-zA-Z0-9]+", "-", norm).strip("-").lower() or "item"
                print(slug)
                """
            ),
            (
                OmniExtensionManifest(
                    id: "dev-cheatsheet",
                    name: "Dev Cheatsheet (List)",
                    version: "1.2.0",
                    author: "OmniKit",
                    description: "Interactive Command Palette list of Git, Docker, Swift & macOS commands",
                    entryScript: "run.py",
                    interpreter: "/usr/bin/python3",
                    trigger: "cheat",
                    keywords: ["cheat", "git", "docker", "swift", "commands"],
                    sfSymbol: "list.bullet.rectangle.portrait",
                    outputMode: .list,
                    argument: ExtensionArgumentSpec(name: "filter", placeholder: "git / docker / port", required: false)
                ),
                """
                #!/usr/bin/env python3
                import json, os

                items = [
                    {"title": "Git: Undo last commit (keep staged)", "subtitle": "git reset --soft HEAD~1", "value": "git reset --soft HEAD~1", "sfSymbol": "arrow.uturn.backward", "badge": "git"},
                    {"title": "Docker: Prune stopped containers", "subtitle": "docker system prune -f", "value": "docker system prune -f", "sfSymbol": "shippingbox", "badge": "docker"},
                    {"title": "macOS: Check listening port 3000", "subtitle": "lsof -nP -iTCP:3000 -sTCP:LISTEN", "value": "lsof -nP -iTCP:3000 -sTCP:LISTEN", "sfSymbol": "network", "badge": "port"}
                ]
                q = os.environ.get("OMNIKIT_ARG", "").strip().lower()
                if q:
                    items = [i for i in items if q in i["title"].lower() or q in i["subtitle"].lower() or q in i["badge"].lower()]
                print(json.dumps(items, ensure_ascii=False))
                """
            )
        ]

        for item in examples {
            let dir = rootDirectory.appendingPathComponent(item.manifest.id, isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(item.manifest) {
                try? data.write(to: dir.appendingPathComponent(manifestFileName), options: .atomic)
            }
            let scriptURL = dir.appendingPathComponent(item.manifest.entryScript)
            try? item.script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        }
    }

    // MARK: - Single-File .omnikitext Export & Verified Import

    /// Packages an inspected extension folder into a shareable `.omnikitext` zip archive.
    public static func exportExtensionArchive(extensionDirectory: URL, to destinationURL: URL) throws {
        _ = try inspectExtensionFolder(at: extensionDirectory)
        let fm = FileManager.default
        let resolvedSrcRoot = extensionDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        let resolvedDest = destinationURL.standardizedFileURL.resolvingSymlinksInPath().path
        guard resolvedDest != resolvedSrcRoot, !resolvedDest.hasPrefix(resolvedSrcRoot + "/") else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("导出路径不能位于扩展目录内部"))
        }
        if let enumerator = fm.enumerator(
            at: extensionDirectory,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) {
            for case let url as URL in enumerator {
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                    throw ExtensionManifestError.unsafeEntryScript(url.lastPathComponent)
                }
            }
        }

        let tempZip = fm.temporaryDirectory.appendingPathComponent("omnikit-ext-export-\(UUID().uuidString).zip")
        defer { try? fm.removeItem(at: tempZip) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-c", "-k", "--norsrc", "--keepParent", extensionDirectory.path, tempZip.path]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        guard (try? proc.run()) != nil else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("无法启动打包工具"))
        }
        var stderrData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        _ = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let msg = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw ExtensionManifestError.invalidManifest(msg.isEmpty ? OmniL10n.loc("导出扩展归档失败") : msg)
        }
        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempZip)
        } else {
            try fm.moveItem(at: tempZip, to: destinationURL)
        }
    }

    /// Inspects a `.omnikitext` / `.zip` extension package safely (rejecting Zip-Slip, symlinks, and Zip Bombs) in a temporary folder.
    /// Caller is responsible for deleting `tempRoot` once installation completes or is cancelled.
    public static func inspectExtensionArchive(
        at archiveURL: URL
    ) throws -> (extensionInfo: InstalledOmniExtension, extractedFolder: URL, tempRoot: URL) {
        guard ArchiveFormat.detectFormat(for: archiveURL) == .zip else {
            throw ArchivePeekError.unsupportedFormat(archiveURL.lastPathComponent)
        }
        let listed = try ArchivePeekEngine.listEntriesStrict(archiveURL: archiveURL).get()
        guard !listed.isEmpty else {
            throw ExtensionManifestError.invalidManifest(OmniL10n.loc("扩展归档为空"))
        }
        let maxEntries = 500
        let maxTotalUncompressedBytes: UInt64 = 50 * 1024 * 1024
        guard listed.count <= maxEntries else {
            throw ArchivePeekError.entryTooLarge(UInt64(listed.count))
        }
        var totalUncompressed: UInt64 = 0
        for entry in listed {
            guard ArchivePeekEngine.isSafeEntryPath(entry.path), !entry.isSymbolicLink else {
                throw ArchivePeekError.unsafeEntryPath(entry.path)
            }
            let (added, overflow) = totalUncompressed.addingReportingOverflow(entry.sizeBytes)
            if overflow || added > maxTotalUncompressedBytes {
                throw ArchivePeekError.entryTooLarge(maxTotalUncompressedBytes)
            }
            totalUncompressed = added
        }

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("omnikit-ext-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        do {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            proc.arguments = ["-x", "-k", "--norsrc", archiveURL.path, tempRoot.path]
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = stdoutPipe
            proc.standardError = stderrPipe
            guard (try? proc.run()) != nil else {
                throw ExtensionManifestError.invalidManifest(OmniL10n.loc("无法解包扩展文件"))
            }
            var stderrData = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            _ = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                let msg = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw ExtensionManifestError.invalidManifest(msg.isEmpty ? OmniL10n.loc("解压扩展归档失败") : msg)
            }

            // Verify zero symbolic links exist anywhere inside tempRoot before inspecting/installing
            if let enumerator = fm.enumerator(
                at: tempRoot,
                includingPropertiesForKeys: [.isSymbolicLinkKey],
                options: []
            ) {
                for case let url as URL in enumerator {
                    if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                        throw ExtensionManifestError.unsafeEntryScript(url.lastPathComponent)
                    }
                }
            }

            let rootManifest = tempRoot.appendingPathComponent(manifestFileName)
            let candidateFolder: URL
            if fm.fileExists(atPath: rootManifest.path) {
                candidateFolder = tempRoot
            } else {
                let children = (try? fm.contentsOfDirectory(
                    at: tempRoot,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )) ?? []
                if let dir = children.first(where: {
                    (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                        && fm.fileExists(atPath: $0.appendingPathComponent(manifestFileName).path)
                }) {
                    candidateFolder = dir
                } else {
                    throw ExtensionManifestError.invalidManifest(OmniL10n.locf("归档内缺少 %@", "\(manifestFileName)"))
                }
            }

            let inspected = try inspectExtensionFolder(at: candidateFolder)
            return (inspected, candidateFolder, tempRoot)
        } catch {
            try? fm.removeItem(at: tempRoot)
            throw error
        }
    }
}
