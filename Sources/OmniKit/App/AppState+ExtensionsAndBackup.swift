import AppKit
import Foundation
import OmniKitCore
import SwiftUI

extension AppState {
    // MARK: - Custom Scripts & Config Backup

    func reloadCustomScripts() {
        customScripts = ScriptCommandEngine.discoverScripts(in: scriptsDirectory, seedSamplesIfEmpty: true)
    }

    func reloadExtensions() {
        let shouldSeed = !UserDefaults.standard.bool(forKey: Keys.didSeedExampleExtensions)
        installedExtensions = ExtensionManifestEngine.discoverExtensions(
            in: extensionsDirectory,
            disabledIDs: disabledExtensionIDs,
            seedExamplesIfEmpty: shouldSeed
        )
        if shouldSeed {
            UserDefaults.standard.set(true, forKey: Keys.didSeedExampleExtensions)
        }
    }

    func toggleExtension(id: String) {
        if disabledExtensionIDs.contains(id) {
            disabledExtensionIDs.remove(id)
        } else {
            disabledExtensionIDs.insert(id)
        }
        reloadExtensions()
    }

    @discardableResult
    func installExtension(from folderURL: URL) -> Result<InstalledOmniExtension, Error> {
        do {
            let installed = try ExtensionManifestEngine.installExtension(from: folderURL, into: extensionsDirectory)
            disabledExtensionIDs.remove(installed.id)
            reloadExtensions()
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已安装扩展「%@」", "\(installed.manifest.name)"),
                symbol: "puzzlepiece.extension.fill",
                accent: .green
            )
            return .success(installed)
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
            return .failure(error)
        }
    }

    func uninstallExtension(id: String) {
        try? ExtensionManifestEngine.uninstallExtension(id: id, in: extensionsDirectory)
        disabledExtensionIDs.remove(id)
        reloadExtensions()
    }

    func runExtension(id: String, argument: String = "") {
        guard !runningExtensionIDs.contains(id) else { return }
        guard let ext = installedExtensions.first(where: { $0.id == id }) else { return }
        guard ext.isEnabled else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("请先启用此扩展再运行", lang: appLanguage),
                symbol: "pause.circle",
                accent: .orange
            )
            return
        }
        let extSnapshot = ext
        let argCopy = argument
        runningExtensionIDs.insert(id)
        Task { @MainActor [weak self] in
            defer { self?.runningExtensionIDs.remove(id) }
            let res: ExtensionRunResult = await Task.detached(priority: .userInitiated) {
                ExtensionManifestEngine.runExtension(extSnapshot, argument: argCopy)
            }.value
            guard let self else { return }
            let combined = res.stdout.isEmpty ? res.stderr : res.stdout
            switch res.outputMode {
            case .clipboard:
                if !combined.isEmpty {
                    self.clipboardService.copyPlainText(
                        combined,
                        toastMessage: OmniL10n.locf("扩展已复制结果：%@", "\(combined.replacingOccurrences(of: "\n", with: " "))")
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("扩展「%@」执行完成", "\(extSnapshot.manifest.name)"),
                        symbol: "puzzlepiece.extension.fill",
                        accent: .green
                    )
                }
            case .toast:
                ToastHUDController.shared.show(
                    message: combined.isEmpty ? OmniL10n.locf("扩展执行完成 (Exit %@)", "\(res.exitCode)") : combined,
                    symbol: res.exitCode == 0 ? "puzzlepiece.extension.fill" : "exclamationmark.triangle",
                    accent: res.exitCode == 0 ? .cyan : .orange
                )
            case .openURL:
                if let url = URL(string: combined),
                   let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    NSWorkspace.shared.open(url)
                } else {
                    ExtensionResultPanelController.shared.show(
                        title: extSnapshot.manifest.name,
                        output: combined,
                        exitCode: res.exitCode,
                        lang: self.appLanguage
                    )
                }
            case .preview:
                ExtensionResultPanelController.shared.show(
                    title: extSnapshot.manifest.name,
                    output: combined,
                    exitCode: res.exitCode,
                    lang: self.appLanguage
                )
            case .list:
                let listItems = ExtensionManifestEngine.parseListOutput(from: res.stdout)
                if listItems.isEmpty {
                    ExtensionResultPanelController.shared.show(
                        title: extSnapshot.manifest.name,
                        output: combined.isEmpty ? OmniL10n.loc("列表输出为空", lang: self.appLanguage) : combined,
                        exitCode: res.exitCode,
                        lang: self.appLanguage
                    )
                } else {
                    self.onShowExtensionListResults?(extSnapshot.manifest.name, listItems)
                }
            }
        }
    }

    func runCustomScript(path: String) {
        guard let script = customScripts.first(where: { $0.filePath == path }) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = ScriptCommandEngine.runScript(script)
            Task { @MainActor [weak self] in
                if res.output.isEmpty {
                    ToastHUDController.shared.show(
                        message: res.exitCode == 0 ? OmniL10n.locf("脚本「%@」执行完成", "\(script.title)") : OmniL10n.locf("脚本退出码 %@", "\(res.exitCode)"),
                        symbol: "terminal.fill",
                        accent: res.exitCode == 0 ? .green : .orange
                    )
                } else {
                    self?.clipboardService.copyPlainText(
                        res.output,
                        toastMessage: OmniL10n.locf("脚本完成，输出已复制：%@", "\(res.output.replacingOccurrences(of: "\n", with: " "))")
                    )
                }
            }
        }
    }

    func buildConfigBackup() -> OmniKitConfigBackup {
        let (hotkeyEntries, disabledKeys) = hotkeyManager.exportBackupEntries()
        return OmniKitConfigBackup(
            enabledModules: enabledModules.map(\.rawValue).sorted(),
            appearanceMode: appearanceMode.rawValue,
            showCPUInMenuBar: showCPUInMenuBar,
            showGPUInMenuBar: showGPUInMenuBar,
            showMemoryInMenuBar: showMemoryInMenuBar,
            showNetInMenuBar: showNetInMenuBar,
            showDiskIOInMenuBar: showDiskIOInMenuBar,
            showBatteryInMenuBar: showBatteryInMenuBar,
            popoverTileIDs: popoverTileIDs.map(\.rawValue),
            hostsProfiles: hostsProfiles,
            snippets: snippets,
            scratchpadNotes: scratchpadNotes,
            rightClickConfig: rightClickConfig,
            activeRolePreset: activeRolePreset?.rawValue,
            appLanguage: appLanguage.rawValue,
            enableMenuBarCollapse: enableMenuBarCollapse,
            menuBarAutoRehideSeconds: menuBarAutoRehideSeconds,
            showNextMeetingInMenuBar: showNextMeetingInMenuBar,
            hotkeyOverrides: hotkeyEntries,
            disabledHotkeys: disabledKeys,
            textExpanderEnabled: inputPeripheralsService.textExpanderEnabled,
            textExpanderRules: inputPeripheralsService.textRules,
            aiProvider: aiService.config.provider.rawValue,
            aiBaseURL: aiService.config.baseURL,
            aiModel: aiService.config.model,
            aiTemperature: aiService.config.temperature,
            aiCustomSystemPrompt: aiService.config.customSystemPrompt,
            aiPromptTemplates: aiService.customTemplates
        )
    }

    func applyConfigBackup(_ backup: OmniKitConfigBackup) {
        let modules = Set(backup.enabledModules.compactMap(ModuleID.init(rawValue:)))
        if !modules.isEmpty { enabledModules = modules }
        if let mode = AppAppearanceMode(rawValue: backup.appearanceMode) {
            appearanceMode = mode
        }
        showCPUInMenuBar = backup.showCPUInMenuBar
        showGPUInMenuBar = backup.showGPUInMenuBar
        showMemoryInMenuBar = backup.showMemoryInMenuBar
        showNetInMenuBar = backup.showNetInMenuBar
        showDiskIOInMenuBar = backup.showDiskIOInMenuBar
        showBatteryInMenuBar = backup.showBatteryInMenuBar

        let tiles = backup.popoverTileIDs.compactMap(PopoverTileID.init(rawValue:))
        if !tiles.isEmpty {
            popoverTileIDs = Array(tiles.prefix(8))
        }

        if let presetRaw = backup.activeRolePreset, let preset = RolePresetKind(rawValue: presetRaw) {
            activeRolePreset = preset
        }
        if let langRaw = backup.appLanguage, let lang = AppLanguage(rawValue: langRaw) {
            appLanguage = lang
        }
        if let collapse = backup.enableMenuBarCollapse {
            enableMenuBarCollapse = collapse
        }
        if let rehide = backup.menuBarAutoRehideSeconds {
            menuBarAutoRehideSeconds = rehide
        }
        if let showMeeting = backup.showNextMeetingInMenuBar {
            showNextMeetingInMenuBar = showMeeting
        }

        hostsStore.replaceAll(backup.hostsProfiles)
        hostsProfiles = hostsStore.profiles
        snippetStore.replaceAll(backup.snippets)
        snippets = snippetStore.snippets
        scratchpadStore.replaceAll(backup.scratchpadNotes)
        scratchpadNotes = scratchpadStore.notes
        updateRightClickConfig(backup.rightClickConfig)
        hotkeyManager.applyBackupEntries(backup.hotkeyOverrides, disabled: backup.disabledHotkeys) { [weak self] mod in
            self?.isEnabled(mod) ?? false
        }
        if let textRules = backup.textExpanderRules {
            inputPeripheralsService.replaceTextRules(textRules)
        }
        if let textEnabled = backup.textExpanderEnabled {
            inputPeripheralsService.textExpanderEnabled = textEnabled
        }
        if let aiProvRaw = backup.aiProvider, let prov = AIProviderPreset(rawValue: aiProvRaw) {
            aiService.applyBackupConfig(
                provider: prov,
                baseURL: backup.aiBaseURL,
                model: backup.aiModel,
                temperature: backup.aiTemperature,
                customSystemPrompt: backup.aiCustomSystemPrompt
            )
        }
        if let aiTpls = backup.aiPromptTemplates, !aiTpls.isEmpty {
            aiService.replaceTemplates(aiTpls)
        }
    }

    func resolvedDefaultICloudSyncURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/OmniKitSync", isDirectory: true)
    }

    @discardableResult
    func syncConfigToFolder() -> Bool {
        let dirPath = syncDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dirPath.isEmpty else { return false }
        let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
        let backup = buildConfigBackup()
        Task { @MainActor [weak self] in
            let lang = self?.appLanguage ?? .zhHans
            let result: Result<Void, Error> = await Task.detached(priority: .utility) {
                do {
                    try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                    let data = try ConfigBackupEngine.encode(backup)
                    try data.write(to: dirURL.appendingPathComponent("omnikit-sync.json"), options: .atomic)
                    return .success(())
                } catch {
                    return .failure(error)
                }
            }.value
            switch result {
            case .success:
                ToastHUDController.shared.show(message: OmniL10n.tr("已同步配置到云盘/本地目录", "Saved sync snapshot to folder", lang: lang), symbol: "icloud.and.arrow.up", accent: .green)
            case .failure(let error):
                ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
            }
        }
        return true
    }

    @discardableResult
    func pullConfigFromFolder() -> Bool {
        let dirPath = syncDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dirPath.isEmpty else { return false }
        let fileURL = URL(fileURLWithPath: dirPath, isDirectory: true).appendingPathComponent("omnikit-sync.json")
        Task { @MainActor [weak self] in
            let backup = await Task.detached(priority: .utility) {
                try? ConfigBackupEngine.decode(Data(contentsOf: fileURL))
            }.value
            guard let self else { return }
            if let backup {
                self.applyConfigBackup(backup)
                ToastHUDController.shared.show(message: OmniL10n.tr("已从同步目录恢复配置", "Restored configuration from sync folder", lang: self.appLanguage), symbol: "icloud.and.arrow.down", accent: .green)
            } else {
                ToastHUDController.shared.show(message: OmniL10n.tr("未找到有效同步文件 omnikit-sync.json", "No valid omnikit-sync.json found", lang: self.appLanguage), symbol: "exclamationmark.triangle", accent: .orange)
            }
        }
        return true
    }

    func checkForUpdates() {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        updateCheckError = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCheckingUpdates = false }
            do {
                let info = try await ReleaseUpdateChecker.checkLatestRelease()
                self.latestUpdateInfo = info
                if info.isUpdateAvailable {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("发现新版本 v%@", lang: self.appLanguage, "\(info.latestVersion)"),
                        symbol: "arrow.down.circle.fill",
                        accent: .blue
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已是最新版本 v%@", lang: self.appLanguage, "\(info.currentVersion)"),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                }
            } catch {
                self.updateCheckError = error.localizedDescription
            }
        }
    }

    func downloadAndVerifyLatestDMG() {
        guard !isDownloadingUpdate else { return }
        guard let info = latestUpdateInfo,
              let dmgURL = info.dmgDownloadURL,
              dmgURL.scheme?.lowercased() == "https",
              let checksumsURL = info.checksumsURL,
              checksumsURL.scheme?.lowercased() == "https",
              let fileName = ReleaseUpdateChecker.sanitizedDMGFileName(info.dmgAssetName ?? dmgURL.lastPathComponent) else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("未找到有效校验文件，为保障安全已取消自动安装，请前往 GitHub Releases 手动下载"),
                symbol: "exclamationmark.shield.fill",
                accent: .orange
            )
            return
        }
        isDownloadingUpdate = true
        ToastHUDController.shared.show(
            message: OmniL10n.locf("正在下载 v%@ 安装包…", "\(info.latestVersion)"),
            symbol: "arrow.down.circle",
            accent: .blue
        )
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isDownloadingUpdate = false }
            do {
                // 1. Fail-closed: fetch and parse expected SHA-256 before writing/opening any DMG
                var sumReq = URLRequest(url: checksumsURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                sumReq.setValue("OmniKit/\(OmniKitMetadata.version)", forHTTPHeaderField: "User-Agent")
                let (sumData, sumResp) = try await URLSession.shared.data(for: sumReq)
                if let http = sumResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw ReleaseUpdateError.httpFailure(http.statusCode)
                }
                guard let sumText = String(data: sumData, encoding: .utf8),
                      let expectedHash = ReleaseUpdateChecker.parseSHA256(from: sumText, matchingFileName: fileName) else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.loc("未找到有效校验文件，为保障安全已取消自动安装，请前往 GitHub Releases 手动下载"),
                        symbol: "exclamationmark.shield.fill",
                        accent: .orange
                    )
                    return
                }

                // 2. Stream DMG directly to temporary file on disk
                var dmgReq = URLRequest(url: dmgURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
                dmgReq.setValue("OmniKit/\(OmniKitMetadata.version)", forHTTPHeaderField: "User-Agent")
                let (tempURL, dmgResp) = try await URLSession.shared.download(for: dmgReq)
                defer { try? FileManager.default.removeItem(at: tempURL) }
                if let http = dmgResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw ReleaseUpdateError.httpFailure(http.statusCode)
                }

                // 3. Stream-hash DMG off MainActor
                let actualHash = try await Task.detached(priority: .userInitiated) {
                    try ReleaseUpdateChecker.sha256Hex(fileURL: tempURL)
                }.value

                guard actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.loc("安装包 SHA-256 校验失败，已中止安装"),
                        symbol: "xmark.shield.fill",
                        accent: .red
                    )
                    return
                }

                let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
                let destURL = downloadsDir.appendingPathComponent(fileName).standardizedFileURL
                guard destURL.deletingLastPathComponent() == downloadsDir.standardizedFileURL else {
                    throw ReleaseUpdateError.malformedPayload
                }
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.moveItem(at: tempURL, to: destURL)

                NSWorkspace.shared.activateFileViewerSelecting([destURL])
                NSWorkspace.shared.open(destURL)
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("校验通过并已打开 %@", fileName),
                    symbol: "checkmark.shield.fill",
                    accent: .green
                )
            } catch {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("下载失败：%@", error.localizedDescription),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
            }
        }
    }

}
