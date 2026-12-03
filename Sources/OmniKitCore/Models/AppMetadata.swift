import Foundation

public enum OmniKitMetadata {
    public static let appName = "OmniKit"
    public static let bundleIdentifier = "com.omnikit.app"
    public static let licenseName = "MIT"
    public static let defaultRepoSlug = "Rouzzf/OmniKit"
    private static let repoSlugOverrideKey = "omnikit.githubRepoSlug"

    public static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    public static var buildNumber: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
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
