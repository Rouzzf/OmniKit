cask "omnikit" do
  version "1.1.0"
  sha256 :no_check

  url "https://github.com/Rouzzf/OmniKit/releases/download/v#{version}/OmniKit-v#{version}-universal.dmg",
      verified: "github.com/Rouzzf/OmniKit/"
  name "OmniKit"
  desc "Native macOS developer & power-user Swiss-army knife (Raycast + Stats + Cleanshot + iStat)"
  homepage "https://github.com/Rouzzf/OmniKit"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"

  app "OmniKit.app"

  zap trash: [
    "~/Library/Application Support/OmniKit",
    "~/Library/Caches/com.omnikit.app",
    "~/Library/Preferences/com.omnikit.app.plist",
    "~/Library/Saved Application State/com.omnikit.app.savedState",
  ]

  caveats <<~EOS
    OmniKit is open-source software signed without a paid Apple Developer ID.
    If macOS Gatekeeper warns on first launch, install with `--no-quarantine` or run:
      xattr -cr /Applications/OmniKit.app

    To preserve macOS permissions across local source rebuilds at $0 cost:
      bash scripts/setup_local_codesign.sh
  EOS
end
