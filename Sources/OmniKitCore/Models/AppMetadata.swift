import Foundation

public enum OmniKitMetadata {
    public static let appName = "OmniKit"
    public static let bundleIdentifier = "com.omnikit.app"
    public static let licenseName = "MIT"
    public static let defaultRepoSlug = "Rouzzf/OmniKit"
    private static let repoSlugOverrideKey = "omnikit.githubRepoSlug"

    public static var version: String {
        guard Bundle.main.bundleIdentifier == bundleIdentifier,
              let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else {
            return "1.3.0"
        }
        return ver
    }

    public static var buildNumber: String {
        guard Bundle.main.bundleIdentifier == bundleIdentifier,
              let num = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else {
            return "1"
        }
        return num
    }

    public static var repoSlug: String {
        let override = UserDefaults.standard.string(forKey: repoSlugOverrideKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return override.isEmpty ? defaultRepoSlug : override
    }

    public static func releasesAPIURL(for slug: String = repoSlug) -> URL? {
        URL(string: "https://api.github.com/repos/\(slug)/releases/latest")
    }

    public static func releasesWebURL(for slug: String = repoSlug) -> URL? {
        URL(string: "https://github.com/\(slug)/releases")
    }

    public static func repositoryWebURL(for slug: String = repoSlug) -> URL? {
        URL(string: "https://github.com/\(slug)")
    }
}
