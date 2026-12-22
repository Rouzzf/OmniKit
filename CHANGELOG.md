# Changelog

All notable changes to **OmniKit** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [3.0.0] - 2026-12-22

### Added
- **Automation, Workspace Scenes, Global Text Expander & Shortcuts Integration (`AutomationTriggerEngine`, `TextExpanderEngine`, `OmniURLSchemeEngine`)**: Decomposed `AppState` into focused extensions (`TelemetryAndPorts`, `ToolsAndTriggers`, `DataAndWorkspaces`); unified global snippet expansion (`{{date}}`, `{{time}}`, `{{iso8601}}`, `{{uuid}}`, `{{clipboard}}`, `{{cursor}}`); added event-driven automation rules + built-in/custom Workspace Scenes (`scene:`), `omnikit://` URL scheme registration (`CFBundleURLTypes`) with Shortcuts copy card, and customizable menu bar divider styles (`|`, `•`, `·`, `none`) with right-click/Control-click scene menu.
- **Studio Screen Recorder, Lossless Screenshot History, Ghost Pin & AI Inline Diff (`RecordingCameraMotionEngine`, `ScreenshotHistoryStore`, `PinWindowController`, `InlineDiffEngine`)**: Added click-zoom motion & studio gradient backdrop MP4 export (`RecordingStudioExportSheet`), persistent 20-shot lossless PNG history with async downsampled thumbnails, click-through Ghost Pin with `PinGhostExitPillController` recovery & horizontal flip, and inline red/green Diff preview with 1-click **Replace Selection** in `AIQuickHUDController`.
- **Ecosystem, Git Dormancy & Project Context Commands (`DevEnvironmentCleanerEngine`, `CommunityExtensionCatalogEngine`, `ProjectContextEngine`)**: Added zero-subprocess Git last-commit dormancy badges (`Git ≥30d` zombie project filter supporting worktrees, submodules & monorepos), built-in audited Community Extension Catalog with mandatory pre-install source & permission review, and pure-FS project task discovery (`package.json`, `Makefile`, Docker Compose, SwiftPM, Cargo, `pyproject.toml`) launchable via `proj:` in `⌥Space`.

### Security, Concurrency & Apple HIG Audit Hardening
- **Security & Crash Hardening**: Closed path traversal/manifest-overwrite & temp-root leaks in `CommunityExtensionCatalogEngine.stageForReview` and `ScreenshotHistoryStore`; blocked PTY control-character & leading-dash option injection in `ProjectContextEngine` and migrated `runProjectCommandInTerminal` to `osascript` `on run argv`; queued cold-launch `omnikit://` deep links in `AppDelegate` and switched matching to exact case-insensitive names; hardened `ScreenRecorderEngine.exportStudioVideo` (track validation, even `renderSize`, safe `CILinearGradient`, clamped corner radius, cancellation cleanup).
- **Concurrency, Lifecycle & Accessibility**: Made `ScreenshotHistoryStore` thread-safe (`@unchecked Sendable` + `NSLock`) on a background serial queue with ImageIO PNG encoding; eliminated per-keystroke pasteboard reads, inherited `Shift+LeftArrow` selection bugs, cross-app buffer bleed, and browser password-field triggers in `InputPeripheralsService`; fixed `ScreenRecorderService` global click-monitor leaks, click-zoom frame anchoring, pause/resume wall-time drift, and click-event rebasing on trim; switched `AutomationTriggerService` to `DispatchSourceTimer` with sleep/wake display delta preservation and lightweight IOKit power polling; verified `AXIsProcessTrusted()`, full multi-type pasteboard restoration, and frontmost PID matching in `AIQuickHUDController`.
- **Apple HIG, Layout & Localization**: Widened `AIQuickHUD` to `520pt` with cached non-streaming diff and `26pt` compact `CopyActionButton`; added async `CGImageSource` thumbnails, confirmation alerts, and accurate double-click Pin instructions; compacted `ScreenRecorderView` history rows with overflow `Menu` and localized frame counts; added `ViewThatFits` overflow safety in `SystemCleanerView`; added tri-state Scene/Rule editors with delete/reset confirmations and canonical catalog category keys; verified **3,482** 6-locale keys (`check_i18n.py --strict`, 0 unwrapped UI strings) and **215** passing unit tests.

## [2.6.0] - 2026-12-14

### Added & Redesigned
- **Unified Capture Stage & Manual-First Long Screenshot (`ScreenshotOverlayWindow`, `ScrollingCaptureService`, `LongCaptureResultWindowController`)**: Shared capture selection stage across region/long screenshot, recording, pinning, and translation; passthrough manual scrolling capture with live stitched preview, secondary auto-scroll fallback, and post-capture handoff (Redact, Pin, Beautify, OCR, Translate, AI, Drop Shelf, Copy, Save).
- **Unified Quick Access Card & Global AI HUD (`ScreenshotQuickAccessController`, `AIQuickHUDController`, `AIAssistantView`)**: CleanShot-style bottom-right quick access card for both screenshots and recordings (`336pt` width), global AI Quick HUD with `restoreFocus` window promotion, and consolidated `Capture ▾` menu pill in the AI Assistant toolbar so all actions remain visible without horizontal clipping.
- **8-Pane Settings Architecture (`SettingsView`)**: Separated **Workflows** and **Extensions** into dedicated top-level Settings panes for cleaner navigation and direct-manipulation clarity.

### Security, Concurrency & UX Hardening
- **Subprocess & Streaming Hardening (`SafeProcessRunner`, `ArchivePeekEngine`, `LANShareService`)**: Added `SafeProcessRunner` bounded pipe reads with timeout `SIGTERM`/`SIGKILL` escalation; migrated `ArchivePeekEngine` off blocking waits and eliminated `maxBytes + 1` overflow traps; upgraded LAN `/download/<id>` transfers to 256 KB chunked `FileHandle` streaming over `NWConnection`.
- **Recording & Workflow Lifecycle (`ScreenRecorderService`, `WorkflowPipelineRunner`)**: Synchronized audio/microphone PTS across MP4 pause/resume boundaries, cleaned up failed/cancelled recording sessions, and guarded pipeline `defer` cleanup with monotonic `runGeneration` tokens.
- **Keyboard Discipline, Confirmation Guards & Localization (`OmniNotchController`, `CommandPaletteController`, `ScreenRecorderView`, `TrafficMonitorView`)**: Scoped `OmniNotchController` `Esc` handling to active panel focus, added Sheet & `NSTextInputClient.hasMarkedText()` IME guards across floating overlays and Numpad Enter support in `WindowSwitcherController`, added confirmation alerts before `:port` process kills (`⌘⌫`) and recording deletions, localized `remoteGeoLabels` at all UI display call sites, and expanded the suite to **3,328** verified 6-locale keys and **201** passing unit tests (`SecurityAndAuditRegressionTests`).

## [2.5.1] - 2026-12-14

### Added
- **Fluid Physics Engine (`FluidPhysicsEngine` & `FluidPhysicsTests`)**: Added pure velocity-projection deceleration (`project`), rubber-band edge resistance (`rubberband`), gesture-to-spring velocity handoff (`relativeSpringVelocity`), and momentum corner-snap projection (`nearestCornerSnap`), verified by 4 new unit tests.

### Changed & Polished
- **Apple Fluid Interfaces, Materials & Optical Typography (`OmniTheme`, Floating Surfaces & Popover)**:
  - Upgraded `CameraOverlayController` (`CameraBubbleContainerView`) from passive dragging to 1:1 pointer tracking with edge rubber-banding, release velocity sampling, interruptible momentum corner snapping, and tactile settle haptics.
  - Standardized `OmniMotion` critically damped springs (`defaultSpring`, `snappy`, `gentle`, `reposition`), under-damped `momentum`, `appleEaseOut` curve, `OmniFont` optical tracking tokens (`displayTracking`, `headingTracking`, `captionTracking`), and immediate pointer-down press feedback (`OmniInteractiveButtonStyle`).
  - Added `matchedGeometryEffect` gliding capsule indicators to Command Palette scope tabs (`paletteScopePill`) and Menu Bar Popover drawer pills (`popoverDrawerPill`), plus symmetric enter/exit paths and `.omniGlassSurface` materials across `ToastHUDController`, `ScreenshotQuickAccessController`, `OmniNotchController`, `CommandPaletteController`, `TranslationHUDController`, and `ClipboardPickerController`.
  - Wired system **Reduce Motion**, **Reduce Transparency**, and **Increase Contrast** accessibility preferences across `VisualEffectView`, `OmniCard`, `.omniGlassSurface`, `OmniPalette.borderColor`, floating panels, and animations.
  - Verified **3,213** 6-locale keys (`check_i18n.py --strict`, 0 unwrapped UI strings) and **189** passing unit tests.

## [2.5.0] - 2026-12-14

### Added
- **Developer Environment Hub (`Local Services → Dev Environment` & `cmd.devEnvHub`)**: Added `DevEnvironmentManagerEngine` and 4th Hub tab for one-click `nvm` / `pyenv` / `rbenv` / `rustup` default toolchain switching, `JAVA_HOME` quick copy, `PATH` health diagnostics (missing/duplicate entries), `GitIdentityStore` multi-identity profile switching, and `~/.ssh/config` host quick-connect in Terminal.
- **Action Chains (`WorkflowPipelineEngine` & `WorkflowPipelineRunner`)**: Added composable multi-step pipelines (Screenshot / Read Clipboard / OCR / Translate / AI Summarize / AI Polish / Format JSON / Base64 / Copy / Pin Image / Toast) with 4 built-in templates, custom pipeline builder in Settings, and `wf:<uuid>` execution in `⌥Space`.
- **Smart Command Palette (`CommandIntentRouter` + Contextual Strip + File Quick Actions)**: Added zero-latency Chinese & English natural-language intent matching, contextual top-3 recommendations based on frontmost app + clipboard kind, and Finder Quick Actions (`⌘R` Reveal, `⌘Y` QuickLook, `⌘D` Drop Shelf, `⌥↩` Copy Path) plus full-width `？` help prefix support.
- **Focus Mode (`FocusModeService`)**: Added one-click distraction-free session (`cmd.focusMode`, Menu Bar strip, OmniNotch live strip) combining Finder desktop icon hiding, Menu Bar auto-collapse, optional translation DND, and timed auto-restore on exit or app termination.
- **Archive Peek & `.omnikitext` Single-File Sharing (`ArchivePeekEngine`, `ExtensionManifestEngine`, `DropShelfWorkspaceView`)**: Added non-extracting `.zip` / `.tar.gz` / `.omnikitext` inspection, text/binary entry preview, and safe single-file extraction in the 2-tab Drop Shelf workspace, plus Zip-Slip & symlink-protected `.omnikitext` community extension export/import in Settings.
- **Full Document Translation & Sanitized Diagnostic Bundle (`DocumentTranslationEngine`, `DiagnosticBundleEngine`)**: Added `.pdf` / `.md` / `.txt` block translation in Translator preserving fenced code blocks and Personal Glossary terms with bilingual Markdown export, plus one-click path/API-key/token-redacted diagnostic report export in Settings.

### Changed & Polished
- Hardened Zip-Slip, symlink, Zip-Bomb (500-entry / 50 MB), Info-ZIP wildcard escaping, Python/Go `?rw-------` listing, tar UTF-8 & `" -> "` filename parsing across `ArchivePeekEngine`, `ExtensionManifestEngine`, and 2-pane Archive Peek UI; upgraded `DevEnvironmentManagerEngine` with login-shell `PATH` capture, `nvm`/`pyenv`/`rustup` edge-case fixes, and `osascript` `on run argv` SSH Terminal launch.
- Hardened `FocusModeService` (`UserDefaults` crash recovery + source-keyed translation DND + Menu Bar collapse non-mutation), `ScreenshotOverlayWindow` `.pipelineRegion` capture isolation, `WorkflowPipelineStore` lossy reload & mid-chain trigger rejection, CommonMark/CJK `DocumentTranslationEngine`, comprehensive `DiagnosticBundleEngine` credential redaction + review sheet, 2-row `TranslatorView` toolbar, and `CommandIntentRouter` exact-match/height fixes.
- Expanded 6-locale `.lproj` catalogs to **3,213** verified keys across `zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es` (`check_i18n.py --strict`, 0 unwrapped UI strings) and expanded the unit test suite to **185** passing tests (`V250Batch1Tests`, `V250Batch2Tests`).

## [2.4.0] - 2026-12-13

### Added
- **OmniNotch Interactive Hub & Screenshot Quick Access Card**: Added opt-in adaptive **OmniNotch** (`OmniNotchController`: blends with MacBook physical notches when `safeAreaInsets.top > 0` and adapts into a centered Dynamic Pill on external displays, 0% CPU when disabled or sleeping) featuring hover expansion, direct Finder file-drop tray bridged to `DropShelf`, Live Activities (recording stop, focus pause, KeepAwake toggle, upcoming meeting join), and live CPU/RAM/Power chips. Added a CleanShot-style bottom-right **Screenshot Quick Access Card** (`ScreenshotQuickAccessController`) after copying/saving captures with direct drag-out and 1-click Beautify / Pin / OCR / Copy.
- **App-In-Place Superpowers & Personal Glossary**: Added **In-Place Input Translation** (`⌃⌥E` / `HotkeyAction.inPlaceTranslate`) that translates text right inside any active app's text field and replaces it seamlessly in-place with clipboard restoration; upgraded the selection badge into an Apple-glass floating **Action Pill** (Translate HUD, AI Explain, AI Polish, Plain-Text Copy) with per-app bundle exclusions (Terminal/iTerm2/Warp/Ghostty); added persistent **Personal Glossary** (`TranslationGlossaryStore`) enforced across both AI prompts and free-engine token protection, plus an inline Glossary tab in `TranslatorView`.
- **Full Homebrew GUI, Docker Resources, Power Telemetry & LaunchAgents Inspector**: Added **BrewManagerEngine** + full **Brew Packages** tab (`brew leaves`, Casks, Outdated, Upgrade/Upgrade All, Pin/Unpin, Uninstall, Doctor, Cleanup, `Brewfile` export); expanded **LocalServicesEngine** + **Docker Resources** view (Images, Volumes, `System Prune`, live `docker stats` badges, 1-click Terminal `exec` Shell, and `podman`/Colima discovery); added **Apple Silicon Wattage & PD Telemetry** (`systemPowerWatts`, `adapterWatts`, dynamic `IOReport` CPU/GPU/ANE power breakdown, Menu Bar `PWR` sensor, and **80% Battery Charge Alert**); and added **Xcode DeviceSupport** cache cleanup + read-only/user-safe **LaunchAgents Inspector** flagging orphaned startup agents.

### Changed & Polished
- Upgraded `OmniTheme`, `OmniSegmentedControl` (`matchedGeometryEffect` gliding capsule), `ToastHUDController` (`.ultraThinMaterial` + top specular edge), Menu Bar numeric rolling (`.contentTransition(.numericText())`), hover auto-expand `<` collapsed icons (`CollapseHoverTrackerView`), and `OmniHaptics` Trackpad tactile feedback.
- Expanded 6-locale `.lproj` catalogs to **3,008** verified keys across `zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es` (`check_i18n.py --strict`, 0 unwrapped UI strings) and expanded the unit test suite to **179** passing tests (`V240Batch1Tests`, `V240Batch2Tests`), hardening LaunchAgent symlink/label/process safety, Docker image tag/digest deletion & Shell escaping, Homebrew stderr separation & tap-qualified outdated matching, single-pass Glossary token protection, `IOReportPowerReader` ANE/multi-die channel matching, physical-notch `OmniNotch` geometry & multi-monitor anchoring, Quick Access hover/temp-drag lifecycle, and In-Place Translation clipboard suppression.

## [2.3.0] - 2026-12-10

### Added
- **Screenshot Beautifier Studio & Smart Auto-Redact**: Added `ScreenshotBeautifierEngine` & `ScreenshotBeautifierWindowController` with 7 curated gradients/presets, live canvas padding/corner-radius/shadow/aspect-ratio controls (`Auto`, `16:9`, `4:3`, `1:1`, `3:2`), optional Light/Dark macOS window chrome, full-resolution Copy (`⌘C` / `↩`), Save PNG (`⌘S`), and Pin (`P`) reachable from Screenshot Overlay (`B`), Long Capture (`Beautify`), and Pin right-click menus (`Beautify Canvas...`). Added `.redactRect` mosaic tool and one-click Vision `Smart Auto-Redact` (`M` / toolbar button) powered by `SensitiveDataDetector` (JWTs, `sk-`/`gh*`/`AIza`/`AKIA`/`xox`/`Bearer` API keys, emails, phones, IPv4, Luhn-verified card numbers) with single-`⌘Z` batch undo.
- **Clipboard 3.0 Image OCR & Command Palette Quick Scopes**: Added backwards-compatible `ocrText` indexing in `ClipboardItem` + background Vision OCR on captured PNG/TIFF images (`ClipboardMonitorService`), OCR badge & inline extract copy (`Copy Text in Image`) in Floating Picker & Workspace, and instant `cb `/`clip ` (clipboard + OCR search) and `sn `/`snip ` (snippet search by title/keyword/category/body) prefixes in Command Palette (`⌥Space`).
- **Translator 3.0 Vocabulary Book, Drag-Drop Image OCR & Focus DND**: Added persistent `TranslationVocabularyStore` (`vocabulary.json`) with one-click Star save/remove in both Floating Translation HUD and Translator Workspace, searchable Vocabulary tab, RFC-4180 UTF-8-BOM CSV export (`Export CSV`), Finder image drag-and-drop OCR translation directly into Translator Workspace, and Focus Timer **Pause Translation Overlays During Focus** mode (`pauseTranslatorOverlays`).
- **AI Multi-Profile Keychain Switcher & Verified In-App Updater**: Added `SavedAIProfile` Keychain-backed configuration switcher (`Profiles` toolbar menu + save sheet + `aiprofile:` Command Palette entries) in AI Assistant, plus SHA-256 `CryptoKit` verification (`SHA256SUMS.txt` parsing + checksum validation) and release-notes preview for one-click in-app GitHub Release DMG downloads in Settings → About & Updates.

### Changed & Refactored
- Split Command Palette indexing/execution and Extensions/Backup/Updater flows out of `AppState.swift` (2,516 → 1,334 lines) into dedicated `AppState+CommandPalette.swift` and `AppState+ExtensionsAndBackup.swift` extensions without changing stored `@Observable` state.
- Expanded 6-locale `.lproj` catalogs to **2,914** verified keys across `zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es` (`check_i18n.py --strict`, 0 unwrapped UI strings) and expanded the unit test suite to **172** passing tests (`V230Batch1Tests`, `V230Batch2Tests`), hardening fail-closed SHA-256 update verification, isolated Keychain AI profiles, thin-strip CoreGraphics safety, and sensitive-data detection accuracy.

## [2.2.0] - 2026-12-07

### Added
- **Long Capture v2 & Complete Entry Points**: Built a two-stage coarse/fine SAD/MAD stitching engine (`ScrollStitchEngine` with gutter/scrollbar masking and sticky header/footer stripping), dual **Auto / Manual** scroll modes with live toggle & auto-fallback on stall, and a scrollable zoomable result window (`LongCaptureResultWindowController`: `50% / Fit / 100%`, Copy, Save PNG, Pin, OCR, Translate). Added Long Capture and Region Watch entry points to Screenshot Overlay (`L`), Menu Bar Popover tiles, Menu Bar right-click menu, Command Palette (`cmd.scrollingCapture`, `cmd.regionWatchTranslate`), and global shortcuts (`⌃⌥L`, `⌃⌥T`).
- **Visual Screen Recorder Upgrades**: Added live `AVKit` `VideoPlayer` trim preview with non-crossing seek sliders and non-overwriting output filenames, up to `60fps` MP4 & `Original` resolution, Pause/Resume & Discard controls, real VFR GIF frame timing (`SCFrameStatus.complete`), right-click Camera PiP customization menu (circle/roundedRect, size, horizontal mirror, camera switcher, hide), and `Esc` countdown cancel.
- **Window Management Multi-Monitor & Undo**: Added **Undo Last Snap** (`cmd.windowUndo` + Window Manager button), bottom-left/bottom-right drag-snap quarters, multi-monitor shared-edge suppression, unfocused window titlebar drag-snap, and per-display `displayID` workspace restore.
- **Clipboard Privacy & Extension Install Guardrails**: Added user-editable Clipboard privacy bundle exclusions, `⌥⌫` quick delete (freeing `⌘⌫` in search), double-click paste & Plain Text buttons, `ExtensionManifestEngine.inspectExtensionFolder` pre-install permission & source confirmation sheet, uninstall alert confirmation, persistent example seeding guard, and duplicate-click protection while an extension is running.

### Changed
- **Conflict-Free Default Global Hotkeys**: Replaced colliding `⇧⌘` and bare `⌥+Letter` defaults with conflict-free `⌃⇧` / `⌃⌥` chords across all 29 actions, added live registration conflict tracking (`Conflict` badge in Settings → Shortcuts), and hid disabled shortcut badges across UI views.
- **Hover & Selection Translation Engine v2**: Pre-enables `AXEnhancedUserInterface` / `AXManualAccessibility`, adds `AXTextMarker` word/line range extraction, UTF-16 surrogate-pair-safe `TranslationEngine.extractTokenAroundCursor`, word-level Vision OCR bounding-box fallback (excluding OmniKit's own windows), Caps Lock/Fn-safe Option modifier mask, Option-up hover reset, `.zhHant` auto-flip to `.en` on Chinese input, and `Esc` dismissal restoring previous external app focus.
- **Off-Main-Thread Telemetry & Command Palette Caching**: Moved `SystemMetricsSampler` 1.5s IOKit/HID polling off `@MainActor` onto a serial utility queue; cached Command Palette `filteredActions` via `rebuildFilteredActions()` and `batchUpdate(...)` with per-keyword `bestScore` + frecency across all scopes, focus restoration on `Esc`/toggle, Caps Lock-safe `Tab`, stable preview `HStack`, and `⌘1~9` index visibility; surfaced CPU/GPU die temperatures on all Macs (desktop and laptop) in a horizontal scrollable strip.
- **6-Locale LAN Share Mobile Portal**: Localized mobile portal & PIN verification HTML pages across all 6 languages (`<html lang="...">`), added plain-HTTP `document.execCommand('copy')` fallback with `"Copied ✓"` feedback, replaced mutable index downloads with stable per-file UUIDs, rejected dropped directories with an orange warning toast, and reflowed the top toolbar into 2 tidy rows.

### Fixed
- Fixed smart `Esc` in standalone tool windows (blurs active text editors before closing), Popover Quit confirmation during active sessions, Pin window right-click `OCR` / `Translate` items & `Esc` responsiveness, `RegionWatchTranslateService` global `Esc` hijacking & OCR jitter suppression, `ClipboardStore` RTF/file overwrite & simultaneous `.png` + `.tiff` pasteboard writing, `LocalSearchEngine` trailing `.app` suffix stripping, `AIAssistantView` duplicate setup cards, false Screen Recording warning banner in Color Picker, `SettingsView` CPU diagnostics percentage (`cpuTotal * 100`) & `.requiresApproval` Launch-at-Login handling, 2-line adaptive Toast HUD with `NSApp.appearance` sync, and `OmniEmptyState` views for 0-match Hub/Settings searches.
- Completed idiomatic 6-locale `.lproj` catalogs (**2,852** verified keys via `check_i18n.py --strict`, 0 unwrapped UI strings) and expanded the unit suite to **164** passing tests (`V220Batch1Tests`, `V220Batch2ATests`, `V220Batch2BTests`).

## [2.1.0] - 2026-12-06

### Added
- **Scrolling long screenshots**: Select a screen region to auto-scroll downward and stitch frames seamlessly by row-signature overlap detection, with live frame/height HUD, Accessibility pre-check, non-scrollable fallback notice, and local + global `Esc` finish/cancel.
- **Batched in-place screenshot translation**: OCR Translate now renders translated lines cleanly in place over the original image (rounded translucent chips, 2-line wrapping, hover tooltip for source text, side-by-side comparison drawer, Copy Translation / Copy Pairs, `Esc` close). Lines are batched (20 per request via `TranslationEngine.alignBatchLines`, falling back cleanly on mismatch) instead of firing sequential per-line network calls.
- **Continuous region translation**: Added **Watch Region** in Translator to monitor video subtitles or live text regions via region-only `SCStreamConfiguration.sourceRect` captures (falling back to full-display crop if unavailable), with cloud vs. local processing disclosure and local + global `Esc` stop.
- **Chip temperatures**: System Monitor now displays CPU & GPU die temperatures via a retained IOKit handle (4-argument `IOHIDServiceClientCopyEvent` signature) throttled to every 4th sample (~6s), hiding gracefully when unavailable.
- **Opt-in drag-to-edge window snapping**: Window Manager adds an `@Observable` **Drag-to-Edge Window Snapping** toggle (`WindowManagerView`, off by default so it won't conflict with macOS Sequoia's built-in tiling), complete with live preview frame and actual-window-movement checks so pulling browser tabs never misfires.
- **Screen Recorder trim & live camera PiP**: Added frame-accurate MP4 re-encoded trim (`AVAssetExportPresetHighestQuality`, non-destructive copy export) and a draggable rounded webcam PiP bubble included directly in recorded frames (`sharingType = .readOnly` + SCContentFilter inclusion, cleanly torn down in `stopRecording()` & `shutdown()`).
- **Richer clipboard history**: Added `.file` (Finder file references) and `.richText` (RTF payload preservation) support, floating picker `File` filter & `Text` rich-text coverage, and increased capacity from `200` → `500`.
- **Extension permission disclosure**: Added `permissions` array to `omnikit-extension.json`, transparent capability & user-privilege disclosure warnings in Settings, and declarations on all 4 bundled example extensions.

### Changed
- **Zero-disturbance defaults & safer LAN Share**: Kept Selection Translate Badge, Hover Translate (`⌥` + `0.6s` with one-time hint), and Drag-to-Edge Snapping opt-in by default; enabled LAN Share 4-digit PIN protection by default, disabled uploads by default, and added plaintext HTTP LAN notice.
- **Expanded Translator & Permissions**: Added 5 translation languages (`zh-Hant`, `es`, `ru`, `pt`, `it` — 12 total), Accessibility permission toast throttling on failed selection reads, Microphone permission in System Permissions, `NSLocalNetworkUsageDescription` & `NSCameraUsageDescription`, Command Palette selection contrast + matched character highlighting + brighter `ShortcutBadge`, and green active module toggles.

### Fixed & Hardened
- Fixed LAN Share PIN leakage in URL/history: replaced `<form method="get">` with `POST /auth` + CSRF origin check + `303 See Other` redirect to `/` issuing `HttpOnly; SameSite=Lax` cookie + 8-attempt 60s lockout.
- Fixed Region Watch secondary-display `sourceRect` double-offset coordinate bug, decoupled region selection canvas prompt from Scrolling Capture, fixed duplicate `.help` modifier on Translator buttons, and widened narrow In-Place Translation overlay windows (`>= 480pt`) + clamped chips inside bounds.
- Completed idiomatic 6-locale `.lproj` catalogs across all new and updated strings (**2,753** keys verified via `check_i18n.py --strict`, 0 unwrapped UI strings) and expanded the unit suite to **147** passing tests (`V210UpgradeTests`).

## [2.0.0] - 2026-12-05

### Added
- **Unified AI Configuration Hub, 30s Guided Setup & Real Readiness (`isAIReady`)**:
  - Added a dedicated **Settings -> AI Service** configuration center with live local Ollama / LM Studio discovery, macOS Keychain secret storage (`OmniKeychainStore`), streaming reasoning (`reasoning_content` / `reasoning`) & model list parsing, and strict real-readiness checks (`isAIReady`) instead of naive config checks.
  - Added an interactive **30s Guided AI Setup** card directly inside unconfigured AI entrypoints (Cloud Key quick-presets for DeepSeek / OpenAI / OpenRouter + zero-key local Ollama / LM Studio onboarding) plus Popover readiness pill (`AI` dot indicator), Command Palette setup guidance, and bidirectional Translator backend unification (`freeEngines` / `unifiedOmniAI` with automatic fallback toggle).
- **Deep Contextual AI Synergy Across Tools (Strictly Gated on AI Readiness)**:
  - **Command Palette (`⌥Space`) & Capture**: Instant `?` / `ai` inline answers + `⌘O` handoff, Vision/OCR direct analysis & translation, Clipboard `.stackTrace` debugging & `⌘I` image AI inspection.
  - **Workspace & Productivity**: Mini Calendar Daily Brief & Meeting Prep, Scratchpad AI actions (`Summarize`, `Extract Todos - [ ]`, `Polish`, `Structure Markdown`), Code Snippets `AI Generate` / `AI Explain`, and Batch Rename natural-language rule generation (`BatchRenameEngine.decodeAIRuleJSON`).
  - **System, Files & DevOps**: System Monitor `AI System Checkup`, System Cleaner & App Uninstaller `AI Cleanup Plan` / orphan analysis, Disk Lens file safety audit, PDF Tools page summary, USB Topology diagnostics, Hosts conflict review, Traffic/Services/Tunnel log diagnostics, API Client / Packet Capture inspection, and DevTools JSON Fix/Explain, JWT Security Audit, and X.509 Cert Diagnostics.
- **Cross-Tool Handoff Bus (`ToolHandoffBus`) & Production Ergonomics**:
  - Unified tool-to-tool handoffs connecting Disk Lens, Drop Shelf, PDF Tools, Batch Rename, LAN Share, Image Optimizer, Process Inspector (`PPID` navigation + `.appUninstaller` + `.trafficMonitor`), API Client / Packet Capture -> JSON / JSONPath / JWT / Cert, Clipboard URL/Calc/Timezone jumps, and Hosts / Local Services -> Port Manager / API Client.
  - Interactive Markdown checklist toggling & `⌘E` inline evaluation in Scratchpad, `30s` live meeting countdowns in Mini Calendar, and `<20%` low-battery auto-pause in Keep Awake.

### Fixed & Hardened
- Moved Batch Rename, PDF Tools, App Uninstaller app discovery, LAN Share HTTP disk/multipart I/O, and Network diagnostics off the main thread with cancellation/generation tokens (`scanGeneration`) and in-flight mutation locks.
- Hardened input, security, and window lifecycles across the suite:
  - Added safe confirmation alerts before destructive System Cleaner `.caution`/`.irreversible` cleanups (with one-click `Safe Only` preset & `$subItem` bindings), Batch Rename execution (preserving conflict/failed items & accurate undo journals), App Uninstaller self-bundle guard + `/Library/Java/JavaVirtualMachines/` system checks & running-app quit flow, Popover 3-second two-click process/port kill confirmation, and critical/`root` process kill warnings.
  - Added `"null"`/cross-origin CSRF write checks and optional upload gating in `LANShareService`, full multi-flavor pasteboard snapshot restoration + clipboard monitor suppression for text expansion in `InputPeripheralsService`, `Esc` streaming cancellation + retain-cycle cleanup in `StandaloneToolManager`, and `apiKeyDraft`/inbox synchronization across `AIAssistantView`, `SettingsView`, and `TranslatorView`.
- Upgraded `OmniTheme` Light/Dark WCAG contrast tokens, reserved `sparkles` strictly for AI features, refreshed multi-language Popover/Translator/System Monitor layouts across all 6 locales (`2,701` verified `.lproj` keys, `0` unwrapped UI strings), pinned GitHub CI & Universal DMG Release workflows to `macos-15`, and verified **137** passing unit tests.

## [1.3.0] - 2026-12-04

### Added
- **AI Workbench 2.0 (Keychain, Multi-Turn, Markdown, Vision & Templates)**:
  - **macOS Keychain Secret Storage (`OmniKeychainStore`)**: User API keys are stored encrypted in the login Keychain (`com.omnikit.app.secrets`) with automatic migration from legacy preferences and zero key exposure in Schema v2 backups.
  - **Multi-Turn Chat & Native Markdown View (`OmniMarkdownParser` / `OmniMarkdownView`)**: Follow-up conversation threads with auto-scrolling streaming output, regenerate & per-record delete, styled headings/lists, and fenced code blocks with one-click **Copy Code**.
  - **Multimodal Vision Screenshot Analysis (`visionToAI`)**: Drag to capture any region directly as JPEG base64 to Vision-capable Ollama (`qwen2.5vl`, `llava`) or OpenAI-compatible models.
  - **Custom Prompt Templates & Provider Diagnostics**: Reusable templates supporting `{{clipboard}}` and `{{input}}` variables (also indexed in `⌥ Space`), temperature & custom system prompt controls, live HTTP latency connection testing, and 2-way Translator config sync.
- **AI Everywhere Context Integrations**:
  - **Inline Command Palette Streaming (`⌥ Space` `ai <prompt>` / `? <question>`)**: Streams AI answers directly in the Command Palette right preview pane with one-key copy or `⌘O` handoff into a multi-turn AI window thread.
  - **One-Click Contextual AI Triggers** across **OCR Result Window** (`AI Summary` / `AI Debug`), **Clipboard Picker** (`Ask AI`), **Translation HUD** (`AI Polish`), **Packet Capture & API Client** (`Explain w/ AI`), **Process Inspector** (`Explain Process`), and **DevTools** (`Regex`, `Diff -> Commit Message`, `Cron`, `SQL`).
- **Extensions 2.5**: Settings **Run** now prompts cleanly for extension arguments when `argument` is declared, disables runs on inactive extensions with helpful guidance, and emits valid escaped JSON from Bash `list` templates.

### Fixed
- Bound `⌘↩` to send inside AI Assistant, parsed structured HTTP JSON errors instead of swallowing them in `try?`, redirected Ollama probing cleanly to localhost, gated Command Palette AI triggers cleanly on module enablement, recalculated `list` extension panel height, suppressed redundant Spotlight searches during inline AI queries, updated open standalone `NSWindow` titles + Command Palette app cache on hot language switches, fixed `.ocrToAI` / `.visionToAI` overlay banner prompts, and refined compact multi-language Popover layout spacing.

## [1.2.0] - 2026-12-04

### Added
- **Full 6-Language Localization + System Auto (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`, `es`)**:
  - Added standard Apple `.lproj` localization bundles (`Localizable.strings` + native macOS permission `InfoPlist.strings`) packaged into `OmniKit_OmniKitCore.bundle` and `OmniKit.app/Contents/Resources/` with 2,388 verified keys across all 6 languages.
  - Added instant hot-switching across Hub, Popover, Onboarding, Settings, Command Palette, Standalone Windows, and Menu Bar without restarting the app, plus a strict CI verification script (`scripts/check_i18n.py --strict`).
  - Decoupled core telemetry, network route badges (`ConnectionRouteKind`), cleaner safety levels (`CleanerSafetyLevel`), and LAN transfer logs from localized UI display strings.
- **Native AI Assistant (`⇧⌘I`, Command Palette `ai <prompt>` / `? <question>`, Screenshot OCR → AI)**:
  - Supports zero-cost local models via **Ollama** (`/api/tags` discovery + `/v1/chat/completions`) and **LM Studio**, plus BYOK **OpenAI**, **DeepSeek**, **OpenRouter**, and custom OpenAI-compatible SSE streaming endpoints with zero third-party SwiftPM packages.
  - Includes 6 built-in quick actions (`Free Q&A`, `Summarize`, `Debug Error`, `Polish Text`, `Command / SQL / Regex`, `Code Review`), screenshot OCR-to-AI shortcut (`ocrToAI`), persistent conversation history, and clipboard integration.
- **Community Extensions 2.0 (`outputMode: "list"` & Template Wizard)**:
  - Added interactive JSON array `list` output mode inside the `⌥ Space` Command Palette with inline filtering, keyboard selection (`↩` to copy/open URL), and subtitle/badge rows.
  - Added an in-app **New Extension Template…** generator and one-click **Run** test button inside Settings → General & Extensions → Community Extensions.
  - Added the 4th built-in example extension [`examples/extensions/dev-cheatsheet/`](examples/extensions/dev-cheatsheet/) (trigger `cheat`) alongside `git-repo-pulse`, `port-health-check`, and `url-slugify`.

## [1.1.0] - 2026-12-04

### Added
- **Homebrew Cask Distribution (`Casks/omnikit.rb`)**: Added local & release-ready Cask formula alongside `scripts/update_cask.sh`; GitHub Releases workflow now auto-computes universal DMG SHA-256 and attaches `omnikit.rb` cleanly.
- **Zero-Cost (`$0`) Persistent Local Code Signing (`scripts/setup_local_codesign.sh`)**: Generates a 10-year self-signed `"OmniKit Local Dev"` Code Signing certificate in the login keychain; `scripts/build_app.sh` automatically signs local builds with it (while CI cleanly uses ad-hoc signing with zero paid Apple Developer secrets) so macOS preserves Screen Recording and Accessibility permissions across local rebuilds.
- **Community Command Palette Extensions (`omnikit-extension.json`)**: Added `ExtensionManifestEngine`, 3 runnable example extensions (`git-repo-pulse` / `gpulse`, `port-health-check` / `probe`, `url-slugify` / `slug`) under `examples/extensions/`, developer guide [`docs/EXTENSIONS.md`](docs/EXTENSIONS.md), inline `trigger <arg>` execution in `⌥ Space`, floating result HUD (`ExtensionResultPanelController`), and a Settings Extension Manager with raw script inspection before enabling.
- **Expanded Bilingual UI Coverage (ZH / EN)**: Extended runtime Chinese/English switching across Hub, Menu Bar Popover, Settings (`Modules`, `Menu Bar`, `Shortcuts`, `General`, `Permissions`), Standalone Window Chrome, Mini Calendar countdowns, Screen Recorder, and primary workspace toolbars/tabs/empty states.

## [1.0.0] - 2026-12-03

### Added
- **Pure Native macOS Efficiency Suite (56 Tools)** built with Swift 5.10, SwiftUI, and AppKit with zero third-party dependencies.
- **4 Curated Role Presets & 2-Step Onboarding**: Minimal Daily, Full-Stack Dev, Designer & Creator, and All-in-One Pro presets paired with a quick permissions readiness checklist.
- **Bilingual Runtime Localization (ZH / EN)** across Hub, Popover, Command Palette, Onboarding, Settings, and Menu Bar context actions.
- **Adaptive Frecency Command Palette (`⌥Space`)** with smart clipboard intent detection, instant inline preview, pinyin/English fuzzy search, app launcher, local file search, and `:port` inspection.
- **Streaming Screen Recorder (`⇧⌘G`)**: Direct-to-disk H.264 MP4 recording with system audio (and microphone mix on macOS 15+), bounded GIF export, optional 3-2-1 countdown, top floating control HUD, and bottom-right thumbnail preview card.
- **Mini Calendar & Meeting Join (`⌥⌘C`)**: 6×7 month grid with week numbers, native Chinese lunar calendar dates & festivals, EventKit agenda sync, 1-click join for Zoom / Google Meet / Teams / Tencent Meeting / Feishu / DingTalk / Webex, and 3-minute pre-meeting floating banner.
- **7×24 Low-Power & Stability Guardrails**: Single-instance launch protection, orphan HTTP proxy self-healing on startup, system/display sleep pause for hardware/clipboard/privacy polling, and Chinese IME boundary protection for text expansion.
- **Schema v2 Portable Backup & Folder Sync**: JSON backup covering modules, shortcuts (including per-action disable states), text expansion snippets, Hosts, code snippets, notes, and Finder actions, plus one-click iCloud/local folder sync and GitHub Releases update check.
- **GitHub CI & Automated Universal Binary `.dmg` Releases**.
