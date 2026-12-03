#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CASK_PATH="$ROOT_DIR/Casks/omnikit.rb"

VERSION="${1:-}"
SHA256="${2:-}"

if [[ -z "$VERSION" ]]; then
  echo "Usage: $0 <version> [sha256]" >&2
  exit 1
fi

VERSION="${VERSION#v}"
SHA256_VALUE=":no_check"
if [[ -n "$SHA256" && "$SHA256" != ":no_check" ]]; then
  SHA256_VALUE="\"$SHA256\""
fi

cat > "$CASK_PATH" << EOF
cask "omnikit" do
  version "${VERSION}"
  sha256 ${SHA256_VALUE}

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
    If macOS Gatekeeper warns on first launch, install with \`--no-quarantine\` or run:
      xattr -cr /Applications/OmniKit.app

    To preserve macOS permissions across local source rebuilds at \$0 cost:
      bash scripts/setup_local_codesign.sh
  EOS
end
EOF

echo "==> Updated $CASK_PATH (version=$VERSION, sha256=$SHA256_VALUE)"
