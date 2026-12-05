import Foundation

public enum NewFileTemplate: String, CaseIterable, Sendable, Identifiable {
    case markdown
    case plainText
    case json
    case shell
    case python
    case swift

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: return "新建 Markdown (.md)"
        case .plainText: return "新建纯文本 (.txt)"
        case .json: return "新建 JSON (.json)"
        case .shell: return "新建 Shell 脚本 (.sh)"
        case .python: return "新建 Python 脚本 (.py)"
        case .swift: return "新建 Swift 文件 (.swift)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        case .json: return "json"
        case .shell: return "sh"
        case .python: return "py"
        case .swift: return "swift"
        }
    }

    public var defaultStem: String {
        switch self {
        case .markdown: return "Untitled"
        case .plainText: return "Untitled"
        case .json: return "config"
        case .shell: return "script"
        case .python: return "main"
        case .swift: return "Snippet"
        }
    }

    public var defaultContent: String {
        switch self {
        case .markdown: return "# 标题\n\n"
        case .plainText: return ""
        case .json: return "{\n  \n}\n"
        case .shell: return "#!/usr/bin/env bash\nset -euo pipefail\n\n"
        case .python: return "#!/usr/bin/env python3\n\n"
        case .swift: return "import Foundation\n\n"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .markdown: return "doc.richtext"
        case .plainText: return "doc.text"
        case .json: return "curlybraces"
        case .shell: return "terminal"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .swift: return "swift"
        }
    }
}

public struct FinderQuickAction: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let sfSymbol: String
    public let accentHex: String
    public let workflowFilename: String
    public let shellScript: String
    public let acceptsFoldersOnly: Bool

    public init(
        id: String,
        name: String,
        subtitle: String,
        sfSymbol: String,
        accentHex: String,
        workflowFilename: String,
        shellScript: String,
        acceptsFoldersOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.sfSymbol = sfSymbol
        self.accentHex = accentHex
        self.workflowFilename = workflowFilename
        self.shellScript = shellScript
        self.acceptsFoldersOnly = acceptsFoldersOnly
    }
}

public enum RightClickHelperEngine {
    public static var userServicesDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Services", isDirectory: true)
    }

    public static let allActions: [FinderQuickAction] = [
        FinderQuickAction(
            id: "new_markdown",
            name: "新建 Markdown 文件",
            subtitle: "在访达当前选定文件夹内一键创建 .md 文档",
            sfSymbol: "doc.richtext",
            accentHex: "#0A84FF",
            workflowFilename: "OmniKit - 新建 Markdown.workflow",
            shellScript: newFileScript(stem: "Untitled", ext: "md", body: "# 标题\\n"),
            acceptsFoldersOnly: true
        ),
        FinderQuickAction(
            id: "new_txt",
            name: "新建纯文本文件",
            subtitle: "像 Windows 右键一样在访达快速创建 .txt 文件",
            sfSymbol: "doc.text",
            accentHex: "#30D158",
            workflowFilename: "OmniKit - 新建文本文件.workflow",
            shellScript: newFileScript(stem: "Untitled", ext: "txt", body: ""),
            acceptsFoldersOnly: true
        ),
        FinderQuickAction(
            id: "new_json",
            name: "新建 JSON 文件",
            subtitle: "在当前目录生成标准空 JSON 配置文件",
            sfSymbol: "curlybraces",
            accentHex: "#00C7BE",
            workflowFilename: "OmniKit - 新建 JSON.workflow",
            shellScript: newFileScript(stem: "config", ext: "json", body: "{\\n  \\n}\\n"),
            acceptsFoldersOnly: true
        ),
        FinderQuickAction(
            id: "new_shell",
            name: "新建可执行 Shell 脚本",
            subtitle: "生成带 #!/usr/bin/env bash 与可执行权限的 .sh",
            sfSymbol: "terminal",
            accentHex: "#FF9F0A",
            workflowFilename: "OmniKit - 新建脚本.sh.workflow",
            shellScript: newFileScript(stem: "script", ext: "sh", body: "#!/usr/bin/env bash\\nset -euo pipefail\\n", chmodExec: true),
            acceptsFoldersOnly: true
        ),
        FinderQuickAction(
            id: "open_terminal",
            name: "在此处打开系统终端",
            subtitle: "右键任意文件夹直接打开 Terminal 并切换至该路径",
            sfSymbol: "apple.terminal.fill",
            accentHex: "#5E5CE6",
            workflowFilename: "OmniKit - 在此打开终端.workflow",
            shellScript: """
            for f in "$@"; do
                DIR="$f"
                [ -f "$f" ] && DIR="$(dirname "$f")"
                open -a Terminal "$DIR"
                break
            done
            """
        ),
        FinderQuickAction(
            id: "open_iterm2",
            name: "在此处打开 iTerm2",
            subtitle: "右键文件夹快速呼出 iTerm2 工作目录",
            sfSymbol: "rectangle.and.text.magnifyingglass",
            accentHex: "#34C759",
            workflowFilename: "OmniKit - 在此打开 iTerm2.workflow",
            shellScript: """
            for f in "$@"; do
                DIR="$f"
                [ -f "$f" ] && DIR="$(dirname "$f")"
                if [ -d "/Applications/iTerm.app" ]; then
                    open -a iTerm "$DIR"
                else
                    open -a Terminal "$DIR"
                fi
                break
            done
            """
        ),
        FinderQuickAction(
            id: "open_vscode",
            name: "用 VS Code 打开",
            subtitle: "右键文件夹或代码文件一键使用 Visual Studio Code 打开",
            sfSymbol: "chevron.left.forwardslash.chevron.right",
            accentHex: "#32ADE6",
            workflowFilename: "OmniKit - 用 VS Code 打开.workflow",
            shellScript: """
            open -a "Visual Studio Code" "$@"
            """
        ),
        FinderQuickAction(
            id: "open_cursor",
            name: "用 Cursor 打开",
            subtitle: "右键项目目录或文件直接拉起 Cursor AI 编辑器",
            sfSymbol: "cursorarrow.rays",
            accentHex: "#AF52DE",
            workflowFilename: "OmniKit - 用 Cursor 打开.workflow",
            shellScript: """
            open -a "Cursor" "$@"
            """
        ),
        FinderQuickAction(
            id: "copy_posix_path",
            name: "复制完整路径",
            subtitle: "将选中文件或文件夹的标准 POSIX 路径写入剪贴板",
            sfSymbol: "doc.on.clipboard",
            accentHex: "#64D2FF",
            workflowFilename: "OmniKit - 复制完整路径.workflow",
            shellScript: """
            printf "%s\\n" "$@" | pbcopy
            """
        ),
        FinderQuickAction(
            id: "file_sha256",
            name: "计算文件 SHA256 并复制",
            subtitle: "计算选中文件 SHA256 校验值复制到剪贴板并弹窗提示",
            sfSymbol: "number.square.fill",
            accentHex: "#FF6B35",
            workflowFilename: "OmniKit - 计算 SHA256.workflow",
            shellScript: """
            for f in "$@"; do
                if [ -f "$f" ]; then
                    HASH="$(/usr/bin/shasum -a 256 "$f" | /usr/bin/awk '{print $1}')"
                    printf "%s" "$HASH" | pbcopy
                    /usr/bin/osascript -e "display notification \\"SHA256: $HASH\\" with title \\"OmniKit 已复制校验值\\""
                    break
                fi
            done
            """
        )
    ]

    private static func newFileScript(stem: String, ext: String, body: String, chmodExec: Bool = false) -> String {
        let chmodLine = chmodExec ? "\nchmod +x \"$TARGET\"" : ""
        return """
        for f in "$@"; do
            DIR="$f"
            [ -f "$f" ] && DIR="$(dirname "$f")"
            TARGET="$DIR/\(stem).\(ext)"
            IDX=2
            while [ -e "$TARGET" ]; do
                TARGET="$DIR/\(stem) $IDX.\(ext)"
                IDX=$((IDX + 1))
            done
            printf "%b" "\(body)" > "$TARGET"\(chmodLine)
            break
        done
        """
    }

    public enum RightClickError: LocalizedError {
        case plistSerializationFailed

        public var errorDescription: String? {
            switch self {
            case .plistSerializationFailed: return "生成访达快速操作配置文件失败"
            }
        }
    }

    public static func generateInfoPlist(for action: FinderQuickAction) throws -> Data {
        let sendFileTypes: [String] = action.acceptsFoldersOnly
            ? ["public.folder"]
            : ["public.item"]
        let plist: [String: Any] = [
            "NSServices": [
                [
                    "NSMenuItem": ["default": action.workflowFilename.replacingOccurrences(of: ".workflow", with: "")],
                    "NSMessage": "runWorkflowAsService",
                    "NSRequiredContext": [
                        "NSApplicationIdentifier": "com.apple.finder"
                    ],
                    "NSSendFileTypes": sendFileTypes
                ]
            ]
        ]
        do {
            return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        } catch {
            throw RightClickError.plistSerializationFailed
        }
    }

    public static func generateDocumentWflow(for action: FinderQuickAction) throws -> Data {
        let inputUUID = UUID().uuidString.uppercased()
        let outputUUID = UUID().uuidString.uppercased()
        let actionUUID = UUID().uuidString.uppercased()

        let wflow: [String: Any] = [
            "AMApplicationBuild": "523",
            "AMApplicationVersion": "2.10",
            "AMDocumentVersion": "2",
            "actions": [
                [
                    "action": [
                        "AMAccepts": [
                            "Container": "List",
                            "Optional": true,
                            "Types": ["com.apple.cocoa.path"]
                        ],
                        "AMActionVersion": "2.0.3",
                        "AMApplication": ["Automator"],
                        "AMParameterProperties": [
                            "COMMAND_STRING": [:],
                            "CheckedForUserDefaultShell": [:],
                            "inputMethod": [:],
                            "shell": [:],
                            "source": [:]
                        ],
                        "AMProvides": [
                            "Container": "List",
                            "Types": ["com.apple.cocoa.string"]
                        ],
                        "ActionBundlePath": "/System/Library/Automator/Run Shell Script.action",
                        "ActionName": "Run Shell Script",
                        "ActionParameters": [
                            "COMMAND_STRING": action.shellScript,
                            "CheckedForUserDefaultShell": true,
                            "inputMethod": 1,
                            "shell": "/bin/zsh",
                            "source": ""
                        ],
                        "BundleIdentifier": "com.apple.RunShellScript",
                        "CFBundleVersion": "2.0.3",
                        "CanShowSelectedItemsWhenRun": false,
                        "CanShowWhenRun": false,
                        "Category": ["AMCategoryUtilities"],
                        "Class Name": "RunShellScriptAction",
                        "InputUUID": inputUUID,
                        "OutputUUID": outputUUID,
                        "UUID": actionUUID
                    ],
                    "isViewVisible": true
                ]
            ],
            "connectors": [:],
            "workflowMetaData": [
                "applicationBundleID": "com.apple.finder",
                "applicationBundleIDsByPath": [
                    "/System/Library/CoreServices/Finder.app": "com.apple.finder"
                ],
                "applicationPath": "/System/Library/CoreServices/Finder.app",
                "applicationPaths": ["/System/Library/CoreServices/Finder.app"],
                "inputTypeIdentifier": "com.apple.Automator.fileSystemObject",
                "outputTypeIdentifier": "com.apple.Automator.nothing",
                "presentationMode": 15,
                "serviceApplicationBundleID": "com.apple.finder",
                "serviceApplicationPath": "/System/Library/CoreServices/Finder.app",
                "serviceInputTypeIdentifier": "com.apple.Automator.fileSystemObject",
                "serviceOutputTypeIdentifier": "com.apple.Automator.nothing",
                "workflowTypeIdentifier": "com.apple.Automator.servicesMenu"
            ]
        ]
        do {
            return try PropertyListSerialization.data(fromPropertyList: wflow, format: .xml, options: 0)
        } catch {
            throw RightClickError.plistSerializationFailed
        }
    }

    public static func workflowURL(for action: FinderQuickAction, servicesDirectory: URL = userServicesDirectory) -> URL {
        servicesDirectory.appendingPathComponent(action.workflowFilename, isDirectory: true)
    }

    public static func isInstalled(_ action: FinderQuickAction, servicesDirectory: URL = userServicesDirectory) -> Bool {
        let base = workflowURL(for: action, servicesDirectory: servicesDirectory)
        let infoURL = base.appendingPathComponent("Contents/Info.plist")
        let wflowURL = base.appendingPathComponent("Contents/document.wflow")
        return FileManager.default.fileExists(atPath: infoURL.path) && FileManager.default.fileExists(atPath: wflowURL.path)
    }

    @discardableResult
    public static func installAction(_ action: FinderQuickAction, servicesDirectory: URL = userServicesDirectory) throws -> URL {
        let fm = FileManager.default
        let workflowDir = workflowURL(for: action, servicesDirectory: servicesDirectory)
        let contentsDir = workflowDir.appendingPathComponent("Contents", isDirectory: true)
        if fm.fileExists(atPath: workflowDir.path) {
            try fm.removeItem(at: workflowDir)
        }
        try fm.createDirectory(at: contentsDir, withIntermediateDirectories: true)

        let infoData = try generateInfoPlist(for: action)
        let wflowData = try generateDocumentWflow(for: action)
        try infoData.write(to: contentsDir.appendingPathComponent("Info.plist"), options: .atomic)
        try wflowData.write(to: contentsDir.appendingPathComponent("document.wflow"), options: .atomic)
        return workflowDir
    }

    public static func uninstallAction(_ action: FinderQuickAction, servicesDirectory: URL = userServicesDirectory) throws {
        let fm = FileManager.default
        let workflowDir = workflowURL(for: action, servicesDirectory: servicesDirectory)
        if fm.fileExists(atPath: workflowDir.path) {
            try fm.removeItem(at: workflowDir)
        }
    }

    public static func refreshServicesRegistry() {
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/System/Library/CoreServices/pbs")
            p.arguments = ["-update"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
            } catch {
                // Ignore if pbs is unavailable
            }
        }
    }

    public static func createNewFile(in directory: URL, template: NewFileTemplate) throws -> URL {
        try createNewFile(in: directory, customTemplate: CustomNewFileTemplate(
            id: "builtin_\(template.rawValue)",
            title: template.title,
            stem: template.defaultStem,
            fileExtension: template.fileExtension,
            defaultContent: template.defaultContent,
            isExecutable: template == .shell,
            isEnabled: true,
            sfSymbol: template.sfSymbol
        ))
    }

    // MARK: - User-Configurable Right-Click Actions & Templates

    public static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func sanitizedWorkflowName(_ raw: String) -> String {
        var cleaned = raw
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ":", with: " ")
            .replacingOccurrences(of: "..", with: "")
        cleaned = cleaned
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return cleaned.isEmpty ? "自定义操作" : cleaned
    }

    public static func launchArguments(
        for appPath: String,
        mode: RightClickActionMode,
        targetPaths: [String]
    ) -> (executable: String, arguments: [String]) {
        let lowerName = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent.lowercased()
        let firstDir: String = {
            guard let first = targetPaths.first else { return FileManager.default.homeDirectoryForCurrentUser.path }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: first, isDirectory: &isDir), !isDir.boolValue {
                return URL(fileURLWithPath: first).deletingLastPathComponent().path
            }
            return first
        }()

        switch mode {
        case .openSelectedFiles:
            let targets = targetPaths.isEmpty ? [firstDir] : targetPaths
            return ("/usr/bin/open", ["-a", appPath] + targets)
        case .openCurrentDirectory:
            return ("/usr/bin/open", ["-a", appPath, firstDir])
        case .enterDirectoryInTerminal:
            if lowerName.contains("alacritty") {
                return ("/usr/bin/open", ["-na", appPath, "--args", "--working-directory", firstDir])
            } else if lowerName.contains("wezterm") {
                return ("/usr/bin/open", ["-na", appPath, "--args", "start", "--cwd", firstDir])
            } else if lowerName.contains("kitty") {
                return ("/usr/bin/open", ["-na", appPath, "--args", "--directory", firstDir])
            } else {
                return ("/usr/bin/open", ["-a", appPath, firstDir])
            }
        }
    }

    public static func shellScript(for app: RightClickManagedApp, mode: RightClickActionMode) -> String {
        let quotedApp = shellSingleQuote(app.appPath)
        let lowerName = URL(fileURLWithPath: app.appPath).deletingPathExtension().lastPathComponent.lowercased()

        switch mode {
        case .openSelectedFiles:
            return """
            /usr/bin/open -a \(quotedApp) "$@"
            """
        case .openCurrentDirectory:
            return """
            for f in "$@"; do
                DIR="$f"
                [ -f "$f" ] && DIR="$(/usr/bin/dirname "$f")"
                /usr/bin/open -a \(quotedApp) "$DIR"
                break
            done
            """
        case .enterDirectoryInTerminal:
            let launchLine: String
            if lowerName.contains("alacritty") {
                launchLine = "/usr/bin/open -na \(quotedApp) --args --working-directory \"$DIR\""
            } else if lowerName.contains("wezterm") {
                launchLine = "/usr/bin/open -na \(quotedApp) --args start --cwd \"$DIR\""
            } else if lowerName.contains("kitty") {
                launchLine = "/usr/bin/open -na \(quotedApp) --args --directory \"$DIR\""
            } else {
                launchLine = "/usr/bin/open -a \(quotedApp) \"$DIR\""
            }
            return """
            for f in "$@"; do
                DIR="$f"
                [ -f "$f" ] && DIR="$(/usr/bin/dirname "$f")"
                \(launchLine)
                break
            done
            """
        }
    }

    public static func createNewFile(in directory: URL, customTemplate: CustomNewFileTemplate) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let rawStem = sanitizedWorkflowName(customTemplate.stem)
        let ext = customTemplate.fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "\0", with: "")
        let extSuffix = ext.isEmpty ? "" : ".\(ext)"

        var candidate = directory.appendingPathComponent("\(rawStem)\(extSuffix)")
        var index = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(rawStem) \(index)\(extSuffix)")
            index += 1
        }

        try customTemplate.defaultContent.write(to: candidate, atomically: true, encoding: .utf8)
        if customTemplate.isExecutable {
            try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o755))], ofItemAtPath: candidate.path)
        }
        return candidate
    }

    public static func newFileShellScript(for template: CustomNewFileTemplate) -> String {
        let stem = sanitizedWorkflowName(template.stem)
        let ext = template.fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "\\", with: "")
            .replacingOccurrences(of: "\0", with: "")
        let filenameBase = ext.isEmpty ? stem : "\(stem).\(ext)"
        let dotExt = ext.isEmpty ? "" : ".\(ext)"
        let quotedStem = shellSingleQuote(stem)
        let quotedDotExt = shellSingleQuote(dotExt)
        let quotedFilenameBase = shellSingleQuote(filenameBase)
        let quotedContent = shellSingleQuote(template.defaultContent)
        let chmodLine = template.isExecutable ? "\n/bin/chmod +x \"$TARGET\"" : ""

        return """
        STEM=\(quotedStem)
        DOT_EXT=\(quotedDotExt)
        FILE_BASE=\(quotedFilenameBase)
        for f in "$@"; do
            DIR="$f"
            [ -f "$f" ] && DIR="$(/usr/bin/dirname "$f")"
            TARGET="$DIR/$FILE_BASE"
            IDX=2
            while [ -e "$TARGET" ]; do
                TARGET="$DIR/${STEM} ${IDX}${DOT_EXT}"
                IDX=$((IDX + 1))
            done
            /usr/bin/printf '%s' \(quotedContent) > "$TARGET"\(chmodLine)
            break
        done
        """
    }

    private struct KnownPreset {
        let matchNames: [String]
        let matchBundleIDs: [String]
        let openSelectedFiles: Bool
        let openCurrentDirectory: Bool
        let enterTerminal: Bool
    }

    private static let curatedPresets: [KnownPreset] = [
        // Terminals
        KnownPreset(matchNames: ["terminal", "终端"], matchBundleIDs: ["com.apple.Terminal"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["iterm", "iterm2"], matchBundleIDs: ["com.googlecode.iterm2"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["warp"], matchBundleIDs: ["dev.warp.Warp-Stable", "dev.warp.Warp"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["ghostty"], matchBundleIDs: ["com.mitchellh.ghostty"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["alacritty"], matchBundleIDs: ["org.alacritty", "io.alacritty"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["wezterm"], matchBundleIDs: ["com.github.wez.wezterm"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["kitty"], matchBundleIDs: ["net.kovidgoyal.kitty"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["hyper"], matchBundleIDs: ["co.zeit.hyper"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),
        KnownPreset(matchNames: ["tabby"], matchBundleIDs: ["org.tabby"], openSelectedFiles: false, openCurrentDirectory: false, enterTerminal: true),

        // Editors & IDEs
        KnownPreset(matchNames: ["sublime text"], matchBundleIDs: ["com.sublimetext.4", "com.sublimetext.3"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["visual studio code"], matchBundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["cursor"], matchBundleIDs: ["com.todesktop.230313mzl4w4u92"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["antigravity ide", "antigravity"], matchBundleIDs: ["com.google.antigravity"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["zed"], matchBundleIDs: ["dev.zed.Zed"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["xcode"], matchBundleIDs: ["com.apple.dt.Xcode"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["fleet"], matchBundleIDs: ["Fleet.app"], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["intellij idea", "webstorm", "pycharm", "goland", "clion", "datagrip", "rustrover", "android studio"], matchBundleIDs: [], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["typora", "obsidian", "nova", "bbedit", "coteditor"], matchBundleIDs: [], openSelectedFiles: true, openCurrentDirectory: true, enterTerminal: false),

        // Git & File Utilities
        KnownPreset(matchNames: ["fork", "sourcetree", "tower", "github desktop"], matchBundleIDs: [], openSelectedFiles: false, openCurrentDirectory: true, enterTerminal: false),
        KnownPreset(matchNames: ["keka", "iina"], matchBundleIDs: ["com.aone.keka", "com.colliderli.iina"], openSelectedFiles: true, openCurrentDirectory: false, enterTerminal: false)
    ]

    private static func matchedPreset(for app: DiscoveredApp) -> KnownPreset? {
        let lowerBundle = app.bundleName.lowercased()
        let lowerDisplay = app.displayName.lowercased()
        let lowerID = app.bundleIdentifier.lowercased()
        return curatedPresets.first { preset in
            if !lowerID.isEmpty && preset.matchBundleIDs.contains(where: { $0.lowercased() == lowerID }) {
                return true
            }
            return preset.matchNames.contains { token in
                lowerBundle == token || lowerDisplay == token || lowerBundle.hasPrefix(token + " ")
            }
        }
    }

    public static func discoverDefaultConfig(
        installedApps: [DiscoveredApp] = LocalSearchEngine.scanInstalledApplications()
    ) -> RightClickHelperConfig {
        let managed = discoverManagedApps(from: installedApps)
        return RightClickHelperConfig(
            apps: managed,
            templates: CustomNewFileTemplate.builtInDefaults,
            utilities: RightClickUtilityToggles()
        )
    }

    public static func discoverManagedApps(from installedApps: [DiscoveredApp]) -> [RightClickManagedApp] {
        var result: [RightClickManagedApp] = []
        var seenPaths = Set<String>()
        for app in installedApps {
            guard seenPaths.insert(app.path).inserted else { continue }
            guard let preset = matchedPreset(for: app) else { continue }
            result.append(RightClickManagedApp(
                appName: app.displayName,
                appPath: app.path,
                bundleIdentifier: app.bundleIdentifier,
                enableOpenSelectedFiles: preset.openSelectedFiles,
                enableOpenCurrentDirectory: preset.openCurrentDirectory,
                enableEnterTerminal: preset.enterTerminal,
                isEnabled: true
            ))
        }
        return result
    }

    public static func rediscoverMerge(
        existing: RightClickHelperConfig,
        installedApps: [DiscoveredApp] = LocalSearchEngine.scanInstalledApplications()
    ) -> (config: RightClickHelperConfig, addedCount: Int) {
        let existingPaths = Set(existing.apps.map(\.appPath))
        let newlyDetected = discoverManagedApps(from: installedApps).filter { !existingPaths.contains($0.appPath) }
        var updated = existing
        updated.apps.append(contentsOf: newlyDetected)
        return (updated, newlyDetected.count)
    }

    public static func generateQuickActions(from config: RightClickHelperConfig) -> [FinderQuickAction] {
        var result: [FinderQuickAction] = []

        for template in config.templates where template.isEnabled {
            let safeTitle = sanitizedWorkflowName(template.title)
            let safeName = safeTitle.hasPrefix("新建") ? safeTitle : "新建 \(safeTitle)"
            result.append(FinderQuickAction(
                id: "tmpl.\(template.id)",
                name: safeName,
                subtitle: "在访达当前目录一键创建 .\(template.fileExtension.isEmpty ? "txt" : template.fileExtension) 文件",
                sfSymbol: template.sfSymbol,
                accentHex: template.isExecutable ? "#FF9F0A" : "#0A84FF",
                workflowFilename: "OmniKit - \(safeName).workflow",
                shellScript: newFileShellScript(for: template),
                acceptsFoldersOnly: true
            ))
        }

        for app in config.apps where app.isEnabled && app.isInstalledOnDisk {
            let safeApp = sanitizedWorkflowName(app.appName)
            if app.enableEnterTerminal {
                result.append(FinderQuickAction(
                    id: "app.\(app.id.uuidString).terminal",
                    name: "在此处进入 \(safeApp)",
                    subtitle: "从访达右键直接进入 \(app.appName) 并定位到当前目录",
                    sfSymbol: "apple.terminal.fill",
                    accentHex: "#34C759",
                    workflowFilename: "OmniKit - 在此进入 \(safeApp).workflow",
                    shellScript: shellScript(for: app, mode: .enterDirectoryInTerminal),
                    acceptsFoldersOnly: false
                ))
            }
            if app.enableOpenCurrentDirectory {
                result.append(FinderQuickAction(
                    id: "app.\(app.id.uuidString).dir",
                    name: "在当前位置打开 \(safeApp)",
                    subtitle: "使用 \(app.appName) 打开当前目录",
                    sfSymbol: "folder.badge.gearshape",
                    accentHex: "#5E5CE6",
                    workflowFilename: "OmniKit - 在当前位置打开 \(safeApp).workflow",
                    shellScript: shellScript(for: app, mode: .openCurrentDirectory),
                    acceptsFoldersOnly: false
                ))
            }
            if app.enableOpenSelectedFiles {
                result.append(FinderQuickAction(
                    id: "app.\(app.id.uuidString).files",
                    name: "用 \(safeApp) 打开选中项",
                    subtitle: "使用 \(app.appName) 打开在访达中选中的文件或文件夹",
                    sfSymbol: "arrow.up.forward.app.fill",
                    accentHex: "#32ADE6",
                    workflowFilename: "OmniKit - 用 \(safeApp) 打开.workflow",
                    shellScript: shellScript(for: app, mode: .openSelectedFiles),
                    acceptsFoldersOnly: false
                ))
            }
        }

        if config.utilities.copyPosixPath {
            result.append(FinderQuickAction(
                id: "util.copy_posix_path",
                name: "复制完整路径",
                subtitle: "将选中文件或文件夹的标准 POSIX 路径写入剪贴板",
                sfSymbol: "doc.on.clipboard",
                accentHex: "#64D2FF",
                workflowFilename: "OmniKit - 复制完整路径.workflow",
                shellScript: """
                printf "%s\\n" "$@" | pbcopy
                """
            ))
        }
        if config.utilities.copyEscapedPath {
            result.append(FinderQuickAction(
                id: "util.copy_escaped_path",
                name: "复制转义 Shell 路径",
                subtitle: "复制带引号转义的安全路径，直接粘贴进终端执行",
                sfSymbol: "chevron.forward.square",
                accentHex: "#00C7BE",
                workflowFilename: "OmniKit - 复制 Shell 路径.workflow",
                shellScript: """
                for f in "$@"; do
                    /usr/bin/printf "'%s' " "$(/usr/bin/printf "%s" "$f" | /usr/bin/sed "s/'/'\\\\''/g")"
                done | /usr/bin/sed 's/ $//' | pbcopy
                """
            ))
        }
        if config.utilities.fileSHA256 {
            result.append(FinderQuickAction(
                id: "util.file_sha256",
                name: "计算文件 SHA256 并复制",
                subtitle: "计算选中文件 SHA256 校验值复制到剪贴板并弹窗提示",
                sfSymbol: "number.square.fill",
                accentHex: "#FF6B35",
                workflowFilename: "OmniKit - 计算 SHA256.workflow",
                shellScript: """
                for f in "$@"; do
                    if [ -f "$f" ]; then
                        HASH="$(/usr/bin/shasum -a 256 "$f" | /usr/bin/awk '{print $1}')"
                        printf "%s" "$HASH" | pbcopy
                        /usr/bin/osascript -e "display notification \\"SHA256: $HASH\\" with title \\"OmniKit 已复制校验值\\""
                        break
                    fi
                done
                """
            ))
        }

        return result
    }

    public static func syncInstalledWorkflows(
        for config: RightClickHelperConfig,
        servicesDirectory: URL = userServicesDirectory
    ) -> (installed: Int, removed: Int, failed: Int) {
        let fm = FileManager.default
        let targetActions = generateQuickActions(from: config)
        let targetNames = Set(targetActions.map(\.workflowFilename))

        var removed = 0
        if let existing = try? fm.contentsOfDirectory(at: servicesDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for url in existing {
                let name = url.lastPathComponent
                if name.hasPrefix("OmniKit - ") && name.hasSuffix(".workflow") && !targetNames.contains(name) {
                    if (try? fm.removeItem(at: url)) != nil {
                        removed += 1
                    }
                }
            }
        }

        var installed = 0
        var failed = 0
        for action in targetActions {
            if (try? installAction(action, servicesDirectory: servicesDirectory)) != nil {
                installed += 1
            } else {
                failed += 1
            }
        }
        return (installed, removed, failed)
    }
}

public enum RightClickActionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case openSelectedFiles
    case openCurrentDirectory
    case enterDirectoryInTerminal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .openSelectedFiles: return "选中文件打开"
        case .openCurrentDirectory: return "当前位置打开"
        case .enterDirectoryInTerminal: return "当前位置进入终端"
        }
    }
}

public struct RightClickManagedApp: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public var appName: String
    public var appPath: String
    public var bundleIdentifier: String
    public var enableOpenSelectedFiles: Bool
    public var enableOpenCurrentDirectory: Bool
    public var enableEnterTerminal: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        appName: String,
        appPath: String,
        bundleIdentifier: String = "",
        enableOpenSelectedFiles: Bool = true,
        enableOpenCurrentDirectory: Bool = true,
        enableEnterTerminal: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.appName = appName
        self.appPath = appPath
        self.bundleIdentifier = bundleIdentifier
        self.enableOpenSelectedFiles = enableOpenSelectedFiles
        self.enableOpenCurrentDirectory = enableOpenCurrentDirectory
        self.enableEnterTerminal = enableEnterTerminal
        self.isEnabled = isEnabled
    }

    public var isInstalledOnDisk: Bool {
        FileManager.default.fileExists(atPath: appPath)
    }
}

public struct CustomNewFileTemplate: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public var title: String
    public var stem: String
    public var fileExtension: String
    public var defaultContent: String
    public var isExecutable: Bool
    public var isEnabled: Bool
    public var sfSymbol: String

    public init(
        id: String = UUID().uuidString,
        title: String,
        stem: String,
        fileExtension: String,
        defaultContent: String,
        isExecutable: Bool = false,
        isEnabled: Bool = true,
        sfSymbol: String = "doc.text"
    ) {
        self.id = id
        self.title = title
        self.stem = stem
        self.fileExtension = fileExtension
        self.defaultContent = defaultContent
        self.isExecutable = isExecutable
        self.isEnabled = isEnabled
        self.sfSymbol = sfSymbol
    }

    public static let builtInDefaults: [CustomNewFileTemplate] = NewFileTemplate.allCases.map { tmpl in
        CustomNewFileTemplate(
            id: "builtin_\(tmpl.rawValue)",
            title: tmpl.title,
            stem: tmpl.defaultStem,
            fileExtension: tmpl.fileExtension,
            defaultContent: tmpl.defaultContent,
            isExecutable: tmpl == .shell,
            isEnabled: true,
            sfSymbol: tmpl.sfSymbol
        )
    }
}

public struct RightClickUtilityToggles: Codable, Sendable, Equatable {
    public var copyPosixPath: Bool
    public var copyEscapedPath: Bool
    public var fileSHA256: Bool
    public var sendToDropShelf: Bool
    public var toggleHiddenFiles: Bool

    public init(
        copyPosixPath: Bool = true,
        copyEscapedPath: Bool = true,
        fileSHA256: Bool = true,
        sendToDropShelf: Bool = true,
        toggleHiddenFiles: Bool = true
    ) {
        self.copyPosixPath = copyPosixPath
        self.copyEscapedPath = copyEscapedPath
        self.fileSHA256 = fileSHA256
        self.sendToDropShelf = sendToDropShelf
        self.toggleHiddenFiles = toggleHiddenFiles
    }
}

public struct RightClickHelperConfig: Codable, Sendable, Equatable {
    public var apps: [RightClickManagedApp]
    public var templates: [CustomNewFileTemplate]
    public var utilities: RightClickUtilityToggles

    public init(
        apps: [RightClickManagedApp] = [],
        templates: [CustomNewFileTemplate] = CustomNewFileTemplate.builtInDefaults,
        utilities: RightClickUtilityToggles = RightClickUtilityToggles()
    ) {
        self.apps = apps
        self.templates = templates
        self.utilities = utilities
    }
}

public final class RightClickConfigStore {
    private let fileURL: URL

    public init(storageDirectory: URL) {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        self.fileURL = storageDirectory.appendingPathComponent("right_click_config.json")
    }

    public func loadOrDiscover(
        installedApps: [DiscoveredApp]? = nil
    ) -> RightClickHelperConfig {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(RightClickHelperConfig.self, from: data) {
            return decoded
        }
        let detected = RightClickHelperEngine.discoverDefaultConfig(
            installedApps: installedApps ?? LocalSearchEngine.scanInstalledApplications()
        )
        save(detected)
        return detected
    }

    public func save(_ config: RightClickHelperConfig) {
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    public func resetToDetectedDefaults(
        installedApps: [DiscoveredApp]? = nil
    ) -> RightClickHelperConfig {
        let detected = RightClickHelperEngine.discoverDefaultConfig(
            installedApps: installedApps ?? LocalSearchEngine.scanInstalledApplications()
        )
        save(detected)
        return detected
    }
}
