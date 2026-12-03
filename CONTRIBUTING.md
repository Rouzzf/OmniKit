# Contributing to OmniKit

Thank you for helping make **OmniKit** a cleaner, faster, and more capable native macOS toolkit!

## Project Principles

1. **Zero external SwiftPM dependencies**: Keep `Package.swift` free of third-party packages so anyone can clone and build cleanly with just Xcode / Swift Command Line Tools.
2. **Pure Engine vs UI Separation**:
   - Put parsing, formatting, scoring, conversion, and state models in `Sources/OmniKitCore/` as pure Swift types without AppKit/UI window side effects so they stay unit-testable.
   - Put AppKit panels, NSWorkspace/Service coordinators, and SwiftUI views in `Sources/OmniKit/`.
3. **Zero Compiler Warnings**: All PRs must compile with zero warnings under Swift 5.10 (`swift test` and `scripts/build_app.sh`).
4. **Respect Multiple Audiences & Power Budgets**:
   - New background pollers must only run when their module is enabled and pause cleanly via `AppState.pauseBackgroundTelemetryForSleep()`.
   - UI strings should use `OmniL10n` when adding chrome visible across bilingual presets.

## Local Development Workflow

```bash
# 1. Run all unit tests
swift test

# 2. Build release .app bundle
bash scripts/build_app.sh

# 3. Verify bundle signature and smoke test
codesign --verify --deep --strict build/OmniKit.app
build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test

# 4. Launch app
open build/OmniKit.app
```

## Pull Request Checklist

- [ ] `swift test` passes with 0 failures and 0 compiler warnings.
- [ ] `build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test` outputs `OK`.
- [ ] New pure logic in `OmniKitCore` has corresponding unit tests in `Tests/OmniKitTests/`.
- [ ] No hardcoded personal usernames, local absolute paths, or proprietary binaries are included.
