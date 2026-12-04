import Foundation

public final class HostsStore {
    public static let managedBeginMarker = "# >>> OmniKit Managed Profiles Begin"
    public static let managedEndMarker = "# <<< OmniKit Managed Profiles End"

    public private(set) var profiles: [HostsProfile] = []
    public let storageDirectory: URL?

    private let fileName = "hosts_profiles.json"

    public init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory
        load()
        if profiles.isEmpty {
            profiles = [
                HostsProfile(
                    name: OmniL10n.loc("本地开发 (Localhost Dev)"),
                    content: """
                    127.0.0.1 api.local.dev
                    127.0.0.1 web.local.dev
                    """,
                    isEnabled: false
                ),
                HostsProfile(
                    name: OmniL10n.loc("屏蔽遥测示例"),
                    content: """
                    # 0.0.0.0 analytics.example.com
                    """,
                    isEnabled: false
                )
            ]
            save()
        }
    }

    public static func readSystemHosts() -> String {
        (try? readSystemHostsStrict()) ?? ""
    }

    public static func readSystemHostsStrict() throws -> String {
        let url = URL(fileURLWithPath: "/etc/hosts")
        let data = try Data(contentsOf: url)
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        throw NSError(domain: "OmniKit.Hosts", code: -1, userInfo: [NSLocalizedDescriptionKey: OmniL10n.loc("无法解码系统 /etc/hosts 文件")])
    }

    /// Strips any previously generated OmniKit managed block from `systemHosts`.
    public static func stripManagedBlock(from systemHosts: String) -> String {
        let normalized = systemHosts
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        while let beginIdx = lines.firstIndex(where: { $0.contains(managedBeginMarker) }) {
            if let endRelIdx = lines[beginIdx...].firstIndex(where: { $0.contains(managedEndMarker) }) {
                lines.removeSubrange(beginIdx...endRelIdx)
            } else {
                lines.remove(at: beginIdx)
            }
        }
        lines.removeAll { $0.contains(managedEndMarker) }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
    }

    public static func composeHostsContent(baseSystemHosts: String, profiles: [HostsProfile]) -> String {
        let base = stripManagedBlock(from: baseSystemHosts)
        let enabledProfiles = profiles.filter(\.isEnabled)
        guard !enabledProfiles.isEmpty else {
            return base + "\n"
        }

        var blockLines: [String] = [managedBeginMarker]
        for profile in enabledProfiles {
            let safeName = profile.name
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: managedBeginMarker, with: "")
                .replacingOccurrences(of: managedEndMarker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            blockLines.append("# [Profile] \(safeName)")
            let normalizedContent = profile.content
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
                .filter { !$0.contains(managedBeginMarker) && !$0.contains(managedEndMarker) }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalizedContent.isEmpty {
                blockLines.append(normalizedContent)
            }
        }
        blockLines.append(managedEndMarker)

        if base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return blockLines.joined(separator: "\n") + "\n"
        }
        return base + "\n\n" + blockLines.joined(separator: "\n") + "\n"
    }

    public func addProfile(name: String, content: String = "127.0.0.1 example.local") -> HostsProfile {
        let profile = HostsProfile(name: name, content: content, isEnabled: false)
        profiles.append(profile)
        save()
        return profile
    }

    public func updateProfile(_ profile: HostsProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        var updated = profile
        updated.updatedAt = Date()
        profiles[idx] = updated
        save()
    }

    public func toggleProfile(id: UUID) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[idx].isEnabled.toggle()
        profiles[idx].updatedAt = Date()
        save()
    }

    public func deleteProfile(id: UUID) {
        profiles.removeAll { $0.id == id }
        save()
    }

    public func replaceAll(_ nextProfiles: [HostsProfile]) {
        profiles = nextProfiles
        save()
    }

    public func composedPreview() -> String {
        Self.composeHostsContent(baseSystemHosts: Self.readSystemHosts(), profiles: profiles)
    }

    /// Writes merged content to a temporary file and uses macOS administrator privileges prompt to update `/etc/hosts`.
    public static func applyToSystemHosts(_ content: String) async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit_hosts_\(UUID().uuidString).txt")
        try content.write(to: tempURL, atomically: true, encoding: .utf8)

        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        let appleScript = """
        on run argv
            set srcPath to quoted form of (item 1 of argv)
            set cmd to "/bin/cp " & srcPath & " /etc/hosts && /bin/chmod 644 /etc/hosts && /usr/bin/dscacheutil -flushcache && (/usr/bin/killall -HUP mDNSResponder || true)"
            do shell script cmd with administrator privileges
        end run
        """

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", appleScript, "--", tempURL.path]

                let errPipe = Pipe()
                process.standardOutput = FileHandle.nullDevice
                process.standardError = errPipe

                do {
                    try process.run()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    if process.terminationStatus == 0 {
                        continuation.resume(returning: ())
                    } else {
                        let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        continuation.resume(throwing: NSError(
                            domain: "OmniKit.Hosts",
                            code: Int(process.terminationStatus),
                            userInfo: [NSLocalizedDescriptionKey: errText?.isEmpty == false ? errText! : OmniL10n.loc("管理员授权被取消或写入失败")]
                        ))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func fileURL() -> URL? {
        storageDirectory?.appendingPathComponent(fileName)
    }

    private func load() {
        guard let url = fileURL(), let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([HostsProfile].self, from: data) {
            profiles = decoded
        }
    }

    private func save() {
        guard let dir = storageDirectory, let url = fileURL() else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(profiles) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
