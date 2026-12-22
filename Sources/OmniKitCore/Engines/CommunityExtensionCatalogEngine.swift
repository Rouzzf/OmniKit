import Foundation

public struct CommunityExtensionListing: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let version: String
    public let author: String
    public let category: String
    public let summary: String
    public let trigger: String
    public let outputMode: ExtensionOutputMode
    public let permissions: [String]
    public let entryScript: String
    public let interpreter: String
    public let scriptSource: String
    public let argumentPlaceholder: String?

    public init(
        id: String,
        name: String,
        version: String,
        author: String,
        category: String,
        summary: String,
        trigger: String,
        outputMode: ExtensionOutputMode,
        permissions: [String],
        entryScript: String,
        interpreter: String,
        scriptSource: String,
        argumentPlaceholder: String? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.author = author
        self.category = category
        self.summary = summary
        self.trigger = trigger
        self.outputMode = outputMode
        self.permissions = permissions
        self.entryScript = entryScript
        self.interpreter = interpreter
        self.scriptSource = scriptSource
        self.argumentPlaceholder = argumentPlaceholder
    }
}

public enum CommunityExtensionCatalogEngine {
    public static func localizedCategory(_ raw: String) -> String {
        switch raw {
        case "all": return OmniL10n.loc("全部")
        case "dev": return OmniL10n.loc("开发")
        case "system": return OmniL10n.loc("系统")
        case "productivity": return OmniL10n.loc("效率")
        default: return OmniL10n.loc(raw)
        }
    }

    public static var builtInCatalog: [CommunityExtensionListing] {
        [
            CommunityExtensionListing(
                id: "community.batch-uuid-gen",
                name: OmniL10n.loc("批量 UUID 生成器"),
                version: "1.0.0",
                author: "OmniKit",
                category: "dev",
                summary: OmniL10n.loc("一次性生成 5 个小写 UUIDv4 并以列表一键复制"),
                trigger: "uuids",
                outputMode: .list,
                permissions: [],
                entryScript: "run.py",
                interpreter: "/usr/bin/python3",
                scriptSource: """
                import json, uuid
                items = []
                for i in range(5):
                    u = str(uuid.uuid4())
                    items.append({"title": u, "subtitle": f"UUIDv4 #{i + 1}", "value": u, "sfSymbol": "number"})
                print(json.dumps(items))
                """
            ),
            CommunityExtensionListing(
                id: "community.timestamp-presets",
                name: OmniL10n.loc("常用时间戳清单"),
                version: "1.0.0",
                author: "OmniKit",
                category: "dev",
                summary: OmniL10n.loc("快速复制当前秒/毫秒时间戳及今日零点、ISO8601"),
                trigger: "tspreset",
                outputMode: .list,
                permissions: [],
                entryScript: "run.py",
                interpreter: "/usr/bin/python3",
                scriptSource: """
                import datetime, json, time
                now = datetime.datetime.now().astimezone()
                midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
                items = [
                    {"title": str(int(now.timestamp())), "subtitle": "Unix seconds (now)", "value": str(int(now.timestamp())), "sfSymbol": "clock"},
                    {"title": str(int(now.timestamp() * 1000)), "subtitle": "Unix milliseconds (now)", "value": str(int(now.timestamp() * 1000)), "sfSymbol": "clock.fill"},
                    {"title": now.isoformat(timespec="seconds"), "subtitle": "ISO 8601", "value": now.isoformat(timespec="seconds"), "sfSymbol": "calendar"},
                    {"title": str(int(midnight.timestamp())), "subtitle": "Today 00:00:00", "value": str(int(midnight.timestamp())), "sfSymbol": "sunrise"},
                ]
                print(json.dumps(items))
                """
            ),
            CommunityExtensionListing(
                id: "community.net-quick-summary",
                name: OmniL10n.loc("本机网络接口速览"),
                version: "1.0.0",
                author: "OmniKit",
                category: "system",
                summary: OmniL10n.loc("列出当前活跃网卡与 IPv4 地址，回车复制"),
                trigger: "netinfo",
                outputMode: .list,
                permissions: ["shell", "network"],
                entryScript: "run.sh",
                interpreter: "/bin/zsh",
                scriptSource: """
                #!/bin/zsh
                /usr/bin/python3 - <<'PY'
                import json, re, subprocess
                out = subprocess.check_output(["/sbin/ifconfig"], text=True, stderr=subprocess.DEVNULL)
                cur = ""
                items = []
                for line in out.splitlines():
                    if not line.startswith((" ", "\\t")) and ":" in line:
                        cur = line.split(":", 1)[0]
                    m = re.search(r"\\binet (\\d+\\.\\d+\\.\\d+\\.\\d+)", line)
                    if m and cur and not m.group(1).startswith("127."):
                        ip = m.group(1)
                        items.append({"title": f"{cur}: {ip}", "subtitle": "IPv4 interface", "value": ip, "sfSymbol": "network"})
                print(json.dumps(items or [{"title": "No active IPv4", "subtitle": ""}]))
                PY
                """
            ),
            CommunityExtensionListing(
                id: "community.git-daily-digest",
                name: OmniL10n.loc("Git 当日提交统计"),
                version: "1.0.0",
                author: "OmniKit",
                category: "productivity",
                summary: OmniL10n.loc("输入仓库路径查看最近 24 小时提交记录"),
                trigger: "gitday",
                outputMode: .preview,
                permissions: ["filesystem", "shell"],
                entryScript: "run.sh",
                interpreter: "/bin/zsh",
                scriptSource: """
                #!/bin/zsh
                DIR="${1:-.}"
                DIR="${DIR/#\\~/$HOME}"
                if ! /usr/bin/git -C "$DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
                  echo "Not a git repository: $DIR"
                  exit 0
                fi
                /usr/bin/git -C "$DIR" log --since="24 hours ago" --oneline -n 30
                """,
                argumentPlaceholder: "/path/to/repo"
            ),
            CommunityExtensionListing(
                id: "community.disk-battery-report",
                name: OmniL10n.loc("磁盘与电池快照"),
                version: "1.0.0",
                author: "OmniKit",
                category: "system",
                summary: OmniL10n.loc("输出根分区可用空间与电池供电状态摘要"),
                trigger: "sysbrief",
                outputMode: .preview,
                permissions: ["shell"],
                entryScript: "run.sh",
                interpreter: "/bin/zsh",
                scriptSource: """
                #!/bin/zsh
                echo "=== Disk ==="
                /bin/df -h /
                echo ""
                echo "=== Power ==="
                /usr/bin/pmset -g batt
                """
            )
        ]
    }

    public static func parseCatalogJSON(_ data: Data) throws -> [CommunityExtensionListing] {
        let decoded = try JSONDecoder().decode([CommunityExtensionListing].self, from: data)
        return decoded.filter { isValidListing($0) }
    }

    public static func isValidListing(_ listing: CommunityExtensionListing) -> Bool {
        let trimmedInterp = listing.interpreter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ExtensionManifestEngine.isValidExtensionID(listing.id),
              !listing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !listing.trigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !trimmedInterp.isEmpty,
              ExtensionManifestEngine.isAllowedInterpreter(trimmedInterp),
              ExtensionManifestEngine.isSafeRelativeEntryScript(listing.entryScript),
              listing.entryScript != ".",
              listing.entryScript != ExtensionManifestEngine.manifestFileName,
              !listing.entryScript.contains("/"),
              !listing.entryScript.contains("\\"),
              !listing.entryScript.contains(".."),
              !listing.entryScript.contains("\0") else {
            return false
        }
        return true
    }

    /// Stages a catalog extension into a temporary folder and runs the exact same
    /// permission + source inspection gate as local folder / `.omnikitext` imports.
    public static func stageForReview(
        _ listing: CommunityExtensionListing
    ) throws -> (tempRoot: URL, folderURL: URL, preview: InstalledOmniExtension) {
        guard isValidListing(listing) else {
            throw NSError(
                domain: "OmniKit.Catalog",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: OmniL10n.loc("扩展清单校验未通过")]
            )
        }

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("OmniKitCatalog_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        do {
            let folderURL = tempRoot.appendingPathComponent(listing.id, isDirectory: true)
            guard folderURL.standardizedFileURL.deletingLastPathComponent() == tempRoot.standardizedFileURL else {
                throw NSError(
                    domain: "OmniKit.Catalog",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: OmniL10n.loc("扩展清单校验未通过")]
                )
            }
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)

            let argSpec: ExtensionArgumentSpec? = listing.argumentPlaceholder.map {
                ExtensionArgumentSpec(name: "arg", placeholder: $0, required: false)
            }

            let manifest = OmniExtensionManifest(
                id: listing.id,
                name: listing.name,
                version: listing.version,
                author: listing.author,
                description: listing.summary,
                entryScript: listing.entryScript,
                interpreter: listing.interpreter,
                trigger: listing.trigger,
                keywords: [listing.trigger, listing.name, localizedCategory(listing.category)],
                sfSymbol: "puzzlepiece.extension.fill",
                outputMode: listing.outputMode,
                argument: argSpec,
                permissions: listing.permissions
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let manifestData = try encoder.encode(manifest)
            try manifestData.write(to: folderURL.appendingPathComponent(ExtensionManifestEngine.manifestFileName), options: .atomic)

            let scriptURL = folderURL.appendingPathComponent(listing.entryScript)
            try Data(listing.scriptSource.utf8).write(to: scriptURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

            let preview = try ExtensionManifestEngine.inspectExtensionFolder(at: folderURL)
            return (tempRoot, folderURL, preview)
        } catch {
            try? fm.removeItem(at: tempRoot)
            throw error
        }
    }
}
