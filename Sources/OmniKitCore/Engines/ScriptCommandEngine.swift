import Foundation

public struct CustomScriptCommand: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let filePath: String
    public let fileName: String
    public let title: String
    public let subtitle: String
    public let keywords: [String]
    public let interpreter: String

    public init(
        id: String,
        filePath: String,
        fileName: String,
        title: String,
        subtitle: String,
        keywords: [String],
        interpreter: String
    ) {
        self.id = id
        self.filePath = filePath
        self.fileName = fileName
        self.title = title
        self.subtitle = subtitle
        self.keywords = keywords
        self.interpreter = interpreter
    }
}

/// Discovers and executes user script commands (`.sh` / `.zsh` / `.py` / `.rb`) inside `OmniKit/Scripts`.
public enum ScriptCommandEngine {
    private static let supportedExtensions: Set<String> = ["sh", "zsh", "py", "rb"]

    public static func parseScriptMetadata(content: String, fileURL: URL) -> CustomScriptCommand {
        let fileName = fileURL.lastPathComponent
        var title = fileURL.deletingPathExtension().lastPathComponent
        var subtitle = OmniL10n.locf("本地自定义脚本 (%@)", fileName)
        var keywords: [String] = [fileName, title]

        let lines = content.components(separatedBy: .newlines).prefix(20)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let r = line.range(of: "@title:") {
                let val = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !val.isEmpty { title = val }
            } else if let r = line.range(of: "@desc:") {
                let val = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !val.isEmpty { subtitle = val }
            } else if let r = line.range(of: "@keywords:") {
                let val = String(line[r.upperBound...])
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                keywords.append(contentsOf: val)
            }
        }

        let ext = fileURL.pathExtension.lowercased()
        let interpreter: String
        switch ext {
        case "py": interpreter = "/usr/bin/python3"
        case "rb": interpreter = "/usr/bin/ruby"
        case "sh": interpreter = "/bin/sh"
        default: interpreter = "/bin/zsh"
        }

        return CustomScriptCommand(
            id: "script_\(fileName)",
            filePath: fileURL.path,
            fileName: fileName,
            title: title,
            subtitle: subtitle,
            keywords: Array(Set(keywords)),
            interpreter: interpreter
        )
    }

    public static func discoverScripts(in directory: URL, seedSamplesIfEmpty: Bool = true) -> [CustomScriptCommand] {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)

        if seedSamplesIfEmpty {
            let existing = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            if existing.isEmpty {
                seedDefaultScripts(in: directory)
            }
        }

        let urls = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var commands: [CustomScriptCommand] = []
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            commands.append(parseScriptMetadata(content: content, fileURL: url))
        }
        return commands
    }

    public static func runScript(_ script: CustomScriptCommand, timeoutSeconds: TimeInterval = 15.0) -> (exitCode: Int32, output: String) {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:\(env["PATH"] ?? "")"
        let res = SafeProcessRunner.run(
            executable: script.interpreter,
            arguments: [script.filePath],
            environment: env,
            timeoutSeconds: timeoutSeconds,
            maxOutputBytes: 4 * 1024 * 1024
        )
        if res.timedOut {
            return (-1, OmniL10n.loc("脚本执行超时"))
        }
        let stdout = res.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        let stderr = res.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        return (res.exitCode, combined)
    }

    private static func seedDefaultScripts(in directory: URL) {
        let sample1 = """
        #!/bin/zsh
        # @title: 查看本机内网与网关摘要
        # @desc: 快速输出当前活跃网卡、内网 IP 与默认网关
        # @keywords: ip, gateway, network, wangluo

        echo "Interface: $(route get default 2>/dev/null | awk '/interface:/{print $2}')"
        echo "Gateway: $(route get default 2>/dev/null | awk '/gateway:/{print $2}')"
        ifconfig | awk '/inet / && $2 != "127.0.0.1" {print "Local IP: " $2}'
        """

        let sample2 = """
        #!/bin/zsh
        # @title: 查看本机开发环境版本 (Git / Python / Swift)
        # @desc: 一键汇总常用开发运行时与 Xcode CLT 版本
        # @keywords: env, version, git, swift, python

        echo "macOS: $(sw_vers -productVersion)"
        echo "Swift: $(swift --version 2>/dev/null | head -n 1)"
        echo "Git: $(git --version 2>/dev/null)"
        echo "Python3: $(python3 --version 2>/dev/null)"
        """

        try? sample1.write(to: directory.appendingPathComponent("network_summary.zsh"), atomically: true, encoding: .utf8)
        try? sample2.write(to: directory.appendingPathComponent("dev_env_versions.zsh"), atomically: true, encoding: .utf8)
    }
}
