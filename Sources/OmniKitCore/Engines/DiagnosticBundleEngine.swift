import Foundation

public struct DiagnosticReportContext: Sendable {
    public let appVersion: String
    public let buildNumber: String
    public let osVersion: String
    public let architecture: String
    public let enabledModuleCount: Int
    public let totalModuleCount: Int
    public let permissionSummary: [(title: String, granted: Bool)]
    public let aiEndpointCategory: String
    public let installedExtensionCount: Int
    public let workflowPipelineCount: Int
    public let homeDirectoryPath: String

    public init(
        appVersion: String,
        buildNumber: String,
        osVersion: String,
        architecture: String,
        enabledModuleCount: Int,
        totalModuleCount: Int,
        permissionSummary: [(title: String, granted: Bool)],
        aiEndpointCategory: String,
        installedExtensionCount: Int,
        workflowPipelineCount: Int,
        homeDirectoryPath: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.osVersion = osVersion
        self.architecture = architecture
        self.enabledModuleCount = enabledModuleCount
        self.totalModuleCount = totalModuleCount
        self.permissionSummary = permissionSummary
        self.aiEndpointCategory = aiEndpointCategory
        self.installedExtensionCount = installedExtensionCount
        self.workflowPipelineCount = workflowPipelineCount
        self.homeDirectoryPath = homeDirectoryPath
    }
}

/// Generates a user-reviewable, credential- and path-redacted diagnostic report for bug reports.
public enum DiagnosticBundleEngine {
    public static func redactSensitiveText(
        _ text: String,
        homePath: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        var output = text
        let cleanHome = homePath.count > 1 && homePath.hasSuffix("/") ? String(homePath.dropLast()) : homePath
        if !cleanHome.isEmpty {
            output = output.replacingOccurrences(of: cleanHome, with: "~")
        }
        // Redact any /Users/<username>/ path segments (case-insensitive, bounded by whitespace/quotes/brackets)
        if let userPathRegex = try? NSRegularExpression(pattern: #"/Users/[^/\s"'<>()]+"#, options: [.caseInsensitive]) {
            let range = NSRange(output.startIndex..<output.endIndex, in: output)
            output = userPathRegex.stringByReplacingMatches(in: output, range: range, withTemplate: "~")
        }
        if let urlUserinfoRegex = try? NSRegularExpression(
            pattern: #"\b(https?|socks5h?|postgres(?:ql)?|mysql|redis)://[^:\s/@]+:[^@\s/]+@"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(output.startIndex..<output.endIndex, in: output)
            output = urlUserinfoRegex.stringByReplacingMatches(in: output, range: range, withTemplate: "$1://[REDACTED]@")
        }
        let secretPatterns: [(String, NSRegularExpression.Options)] = [
            (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#, []),
            (#"sk-[A-Za-z0-9_-]{8,}"#, []),
            (#"AIza[0-9A-Za-z_-]{8,}"#, []),
            (#"gh[pousr]_[A-Za-z0-9_]{8,}"#, []),
            (#"github_pat_[A-Za-z0-9_]{20,}"#, []),
            (#"xox[baprs]-[0-9A-Za-z-]{8,}"#, []),
            (#"(?:AKIA|ASIA)[0-9A-Z]{12,}"#, []),
            (#"(?:gsk_|hf_|pplx-|npm_|rk_live_)[A-Za-z0-9_-]{8,}"#, []),
            (#"DeepL-Auth-Key\s+\S+"#, [.caseInsensitive]),
            (#"Bearer\s+[A-Za-z0-9._~+/=-]{8,}"#, [.caseInsensitive]),
            (#"Basic\s+[A-Za-z0-9+/=]{8,}"#, [.caseInsensitive]),
            (#"eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#, []),
            (#"(?:api[_-]?key|x-api-key|password|passwd|secret|access[_-]?token)\s*[:=]\s*["']?[^\s"',;]+"#, [.caseInsensitive])
        ]
        for (pattern, options) in secretPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: options) {
                let range = NSRange(output.startIndex..<output.endIndex, in: output)
                output = regex.stringByReplacingMatches(in: output, range: range, withTemplate: "[REDACTED]")
            }
        }
        return output
    }

    public static func generateSanitizedReport(_ ctx: DiagnosticReportContext, extraNotes: String = "") -> String {
        let df = ISO8601DateFormatter()
        let timestamp = df.string(from: Date())
        let permLines = ctx.permissionSummary.map { item in
            "- \(item.title): \(item.granted ? "Granted" : "Not Granted")"
        }.joined(separator: "\n")

        var lines: [String] = [
            "# OmniKit Diagnostic Report (Sanitized)",
            "Generated: \(timestamp)",
            "",
            "## Environment",
            "- App Version: \(ctx.appVersion) (\(ctx.buildNumber))",
            "- macOS: \(ctx.osVersion)",
            "- Architecture: \(ctx.architecture)",
            "- Modules Enabled: \(ctx.enabledModuleCount) / \(ctx.totalModuleCount)",
            "- Installed Extensions: \(ctx.installedExtensionCount)",
            "- Workflow Pipelines: \(ctx.workflowPipelineCount)",
            "- AI Endpoint Mode: \(ctx.aiEndpointCategory)",
            "",
            "## Permissions",
            permLines
        ]
        let cleanNotes = extraNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanNotes.isEmpty {
            lines.append("")
            lines.append("## Notes")
            lines.append(cleanNotes)
        }
        return redactSensitiveText(lines.joined(separator: "\n") + "\n", homePath: ctx.homeDirectoryPath)
    }
}
