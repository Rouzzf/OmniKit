import CryptoKit
import Foundation

public struct ReleaseUpdateInfo: Sendable, Equatable {
    public let latestVersion: String
    public let currentVersion: String
    public let isUpdateAvailable: Bool
    public let releaseNotes: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL?
    public let checksumsURL: URL?

    public init(
        latestVersion: String,
        currentVersion: String,
        isUpdateAvailable: Bool,
        releaseNotes: String,
        htmlURL: URL,
        dmgDownloadURL: URL?,
        checksumsURL: URL? = nil
    ) {
        self.latestVersion = latestVersion
        self.currentVersion = currentVersion
        self.isUpdateAvailable = isUpdateAvailable
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.checksumsURL = checksumsURL
    }
}

public enum ReleaseUpdateError: LocalizedError {
    case invalidEndpoint
    case httpFailure(Int)
    case malformedPayload

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return OmniL10n.loc("无效的 GitHub Releases 地址")
        case .httpFailure(let code): return OmniL10n.locf("GitHub API 返回状态码 %@", "\(code)")
        case .malformedPayload: return OmniL10n.loc("无法解析 GitHub Release 响应数据")
        }
    }
}

/// Zero-dependency GitHub Releases latest-version parser & update checker.
public enum ReleaseUpdateChecker {
    private struct GitHubReleaseAssetPayload: Decodable {
        let name: String
        let browser_download_url: String
    }

    private struct GitHubReleasePayload: Decodable {
        let tag_name: String
        let body: String?
        let html_url: String
        let assets: [GitHubReleaseAssetPayload]?
    }

    public static func parseLatestRelease(from data: Data, currentVersion: String) -> ReleaseUpdateInfo? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data),
              let htmlURL = URL(string: payload.html_url) else {
            return nil
        }

        let cleanLatest = normalizeVersionString(payload.tag_name)
        let cleanCurrent = normalizeVersionString(currentVersion)
        let dmgURL = payload.assets?
            .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
            .flatMap { URL(string: $0.browser_download_url) }
        let checksumsURL = payload.assets?
            .first(where: {
                let lower = $0.name.lowercased()
                return lower == "sha256sums.txt" || lower.contains("sha256")
            })
            .flatMap { URL(string: $0.browser_download_url) }

        return ReleaseUpdateInfo(
            latestVersion: cleanLatest,
            currentVersion: cleanCurrent,
            isUpdateAvailable: isVersion(cleanLatest, newerThan: cleanCurrent),
            releaseNotes: payload.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            htmlURL: htmlURL,
            dmgDownloadURL: dmgURL,
            checksumsURL: checksumsURL
        )
    }

    public static func parseSHA256(from checksumsText: String, matchingFileName: String) -> String? {
        for rawLine in checksumsText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2 else { continue }
            let digest = String(parts[0]).lowercased()
            guard digest.count == 64, digest.allSatisfy(\.isHexDigit) else { continue }
            var fileName = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if fileName.hasPrefix("*") { fileName.removeFirst() }
            if (fileName as NSString).lastPathComponent.caseInsensitiveCompare(matchingFileName) == .orderedSame {
                return digest
            }
        }
        return nil
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = numericComponents(candidate)
        let rhs = numericComponents(current)
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let l = i < lhs.count ? lhs[i] : 0
            let r = i < rhs.count ? rhs[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    public static func checkLatestRelease(
        repoSlug: String = OmniKitMetadata.repoSlug,
        currentVersion: String = OmniKitMetadata.version
    ) async throws -> ReleaseUpdateInfo {
        guard let url = OmniKitMetadata.releasesAPIURL(for: repoSlug) else {
            throw ReleaseUpdateError.invalidEndpoint
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OmniKit/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ReleaseUpdateError.httpFailure(http.statusCode)
        }
        guard let parsed = parseLatestRelease(from: data, currentVersion: currentVersion) else {
            throw ReleaseUpdateError.malformedPayload
        }
        return parsed
    }

    private static func normalizeVersionString(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("v") {
            s.removeFirst()
        }
        return s
    }

    private static func numericComponents(_ version: String) -> [Int] {
        let base = normalizeVersionString(version).split(separator: "-").first.map(String.init) ?? version
        return base.split(separator: ".").map { Int($0) ?? 0 }
    }
}
