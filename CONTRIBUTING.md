# Contributing to OmniKit

Thank you for helping make **OmniKit** a cleaner, faster, and more capable native macOS toolkit!

## Project Principles

1. **Zero external SwiftPM dependencies**: Keep `Package.swift` free of third-party packages so anyone can clone and build cleanly with just Xcode / Swift Command Line Tools.
2. **Pure Engine vs UI Separation**:
   - Put parsing, formatting, scoring, conversion, and state models in `Sources/OmniKitCore/` as pure Swift types without AppKit/UI window side effects so they stay unit-testable.
   - Put AppKit panels, NSWorkspace/Service coordinators, and SwiftUI views in `Sources/OmniKit/`.
3. **Zero Compiler Warnings**: All PRs must compile with zero warnings under Swift 5.10 (`swift test` and `scripts/build_app.sh`; CI runs on `macos-15`).
4. **Respect Multiple Audiences, Power Budgets & 6-Language i18n**:
   - New background pollers must only run when their module is enabled and pause cleanly via `AppState.pauseBackgroundTelemetryForSleep()`.
   - User-facing UI strings must go through `OmniL10n.loc` / `locf` across all 6 locales (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es`) and pass `python3 scripts/check_i18n.py --strict`.
   - Reserve the `sparkles` SF Symbol strictly for AI-powered features (gated on `appState.isAIReady`).

## Local Development Workflow

```bash
# 1. Validate 6-language i18n catalogs & Homebrew Cask syntax
python3 scripts/check_i18n.py --strict
ruby -c Casks/omnikit.rb

# 2. Run all unit tests
swift test

# 3. Build release .app bundle (add --universal for arm64 + x86_64)
bash scripts/build_app.sh

# 4. Verify bundle signature and smoke test (native & headless CI mode)
codesign --verify --deep --strict build/OmniKit.app
build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test
CI=true build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test

# 5. Launch app
open build/OmniKit.app
```

## Pull Request Checklist

- [ ] `python3 scripts/check_i18n.py --strict` passes with 0 unwrapped UI strings and matching keys across all 6 `.lproj` files.
- [ ] `ruby -c Casks/omnikit.rb` reports `Syntax OK`.
- [ ] `swift test` passes with 0 failures and 0 compiler warnings.
- [ ] `build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test` outputs `OK`.
- [ ] New pure logic in `OmniKitCore` has corresponding unit tests in `Tests/OmniKitTests/`.
- [ ] No hardcoded personal usernames, local absolute paths, API keys, or proprietary binaries are included.
