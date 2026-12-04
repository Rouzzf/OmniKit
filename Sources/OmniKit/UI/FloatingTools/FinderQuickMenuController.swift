import AppKit
import CryptoKit
import Foundation
import OmniKitCore

@MainActor
final class FinderQuickMenuController: NSObject {
    private struct MenuLaunchAction {
        let appPath: String
        let mode: RightClickActionMode
    }

    private let appState: AppState
    private var activeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    private var selectedURLs: [URL] = []

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func showAtMouseLocation() {
        let mousePoint = NSEvent.mouseLocation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let context = Self.readFinderContext()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeDirectoryURL = context.directory
                self.selectedURLs = context.selected
                self.presentMenu(at: mousePoint)
            }
        }
    }

    private func appMenuIcon(for path: String) -> NSImage {
        let img = NSWorkspace.shared.icon(forFile: path)
        let copy = img.copy() as? NSImage ?? img
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    private func presentMenu(at point: NSPoint) {
        let config = appState.rightClickConfig
        let activeApps = config.apps.filter { $0.isEnabled && $0.isInstalledOnDisk }
        let menu = NSMenu(title: OmniL10n.loc("OmniKit 访达超级菜单"))

        let header = NSMenuItem(title: OmniL10n.locf("当前位置: %@", "\(activeDirectoryURL.path)"), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if !selectedURLs.isEmpty {
            let selItem = NSMenuItem(title: OmniL10n.locf("已选中 %@ 项: %@", "\(selectedURLs.count)", "\(selectedURLs.first?.lastPathComponent ?? "")"), action: nil, keyEquivalent: "")
            selItem.isEnabled = false
            menu.addItem(selItem)
        }

        // 1. Open Selected Files (only when files/folders are selected in Finder)
        let openSelectedApps = activeApps.filter(\.enableOpenSelectedFiles)
        if !selectedURLs.isEmpty && !openSelectedApps.isEmpty {
            menu.addItem(.separator())
            let sectionHeader = NSMenuItem(title: OmniL10n.loc("选中文件在哪里打开"), action: nil, keyEquivalent: "")
            sectionHeader.isEnabled = false
            menu.addItem(sectionHeader)

            for app in openSelectedApps {
                let item = NSMenuItem(title: OmniL10n.locf("用 %@ 打开选中项", "\(app.appName)"), action: #selector(handleAppLaunch(_:)), keyEquivalent: "")
                item.representedObject = MenuLaunchAction(appPath: app.appPath, mode: .openSelectedFiles)
                item.image = appMenuIcon(for: app.appPath)
                item.target = self
                menu.addItem(item)
            }
        }

        // 2. Open App at Current Directory
        let openDirApps = activeApps.filter(\.enableOpenCurrentDirectory)
        if !openDirApps.isEmpty {
            menu.addItem(.separator())
            let sectionHeader = NSMenuItem(title: OmniL10n.loc("在当前位置打开应用"), action: nil, keyEquivalent: "")
            sectionHeader.isEnabled = false
            menu.addItem(sectionHeader)

            for app in openDirApps {
                let item = NSMenuItem(title: OmniL10n.locf("在当前位置打开 %@", "\(app.appName)"), action: #selector(handleAppLaunch(_:)), keyEquivalent: "")
                item.representedObject = MenuLaunchAction(appPath: app.appPath, mode: .openCurrentDirectory)
                item.image = appMenuIcon(for: app.appPath)
                item.target = self
                menu.addItem(item)
            }
        }

        // 3. Enter Directory in Terminal
        let terminalApps = activeApps.filter(\.enableEnterTerminal)
        if !terminalApps.isEmpty {
            menu.addItem(.separator())
            let sectionHeader = NSMenuItem(title: OmniL10n.loc("在当前位置进入终端"), action: nil, keyEquivalent: "")
            sectionHeader.isEnabled = false
            menu.addItem(sectionHeader)

            for app in terminalApps {
                let item = NSMenuItem(title: OmniL10n.locf("在当前位置进入 %@", "\(app.appName)"), action: #selector(handleAppLaunch(_:)), keyEquivalent: "")
                item.representedObject = MenuLaunchAction(appPath: app.appPath, mode: .enterDirectoryInTerminal)
                item.image = appMenuIcon(for: app.appPath)
                item.target = self
                menu.addItem(item)
            }
        }

        // 4. New File Templates
        let activeTemplates = config.templates.filter(\.isEnabled)
        if !activeTemplates.isEmpty {
            menu.addItem(.separator())
            let newMenuItem = NSMenuItem(title: OmniL10n.loc("新建文件"), action: nil, keyEquivalent: "")
            newMenuItem.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
            let newSubmenu = NSMenu()
            for template in activeTemplates {
                let item = NSMenuItem(title: template.title, action: #selector(createFileAction(_:)), keyEquivalent: "")
                item.representedObject = template.id
                item.image = NSImage(systemSymbolName: template.sfSymbol, accessibilityDescription: nil)
                item.target = self
                newSubmenu.addItem(item)
            }
            newMenuItem.submenu = newSubmenu
            menu.addItem(newMenuItem)
        }

        // 5. Utilities
        let utils = config.utilities
        if utils.copyPosixPath || utils.copyEscapedPath || (utils.fileSHA256 && !selectedURLs.isEmpty) || (utils.sendToDropShelf && !selectedURLs.isEmpty) {
            menu.addItem(.separator())
        }
        if utils.copyPosixPath {
            let copyPath = NSMenuItem(title: OmniL10n.loc("复制完整路径"), action: #selector(copyPosixPathAction), keyEquivalent: "")
            copyPath.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            copyPath.target = self
            menu.addItem(copyPath)
        }
        if utils.copyEscapedPath {
            let copyEscaped = NSMenuItem(title: OmniL10n.loc("复制转义 Shell 路径"), action: #selector(copyEscapedPathAction), keyEquivalent: "")
            copyEscaped.image = NSImage(systemSymbolName: "chevron.forward.square", accessibilityDescription: nil)
            copyEscaped.target = self
            menu.addItem(copyEscaped)
        }
        if !selectedURLs.isEmpty {
            if utils.fileSHA256 {
                let shaItem = NSMenuItem(title: OmniL10n.loc("计算 SHA256 并复制"), action: #selector(hashSelectedAction), keyEquivalent: "")
                shaItem.image = NSImage(systemSymbolName: "number.square", accessibilityDescription: nil)
                shaItem.target = self
                menu.addItem(shaItem)
            }
            if utils.sendToDropShelf {
                let dropItem = NSMenuItem(title: OmniL10n.loc("发送到文件中转站"), action: #selector(sendToDropShelfAction), keyEquivalent: "")
                dropItem.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil)
                dropItem.target = self
                menu.addItem(dropItem)
            }
        }

        menu.addItem(.separator())
        if utils.toggleHiddenFiles {
            let hiddenItem = NSMenuItem(title: OmniL10n.loc("切换显示访达隐藏文件"), action: #selector(toggleHiddenFilesAction), keyEquivalent: "")
            hiddenItem.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil)
            hiddenItem.target = self
            menu.addItem(hiddenItem)
        }

        let manageItem = NSMenuItem(title: OmniL10n.loc("管理右键助手应用与模板…"), action: #selector(openRightClickWorkbench), keyEquivalent: "")
        manageItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        manageItem.target = self
        menu.addItem(manageItem)

        menu.popUp(positioning: nil, at: point, in: nil)
    }

    @objc private func handleAppLaunch(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? MenuLaunchAction else { return }
        let targetPaths: [String]
        switch payload.mode {
        case .openSelectedFiles:
            targetPaths = selectedURLs.isEmpty ? [activeDirectoryURL.path] : selectedURLs.map(\.path)
        case .openCurrentDirectory, .enterDirectoryInTerminal:
            if let first = selectedURLs.first {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), !isDir.boolValue {
                    targetPaths = [first.deletingLastPathComponent().path]
                } else {
                    targetPaths = [first.path]
                }
            } else {
                targetPaths = [activeDirectoryURL.path]
            }
        }

        let spec = RightClickHelperEngine.launchArguments(
            for: payload.appPath,
            mode: payload.mode,
            targetPaths: targetPaths
        )
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.runProcess(spec.executable, arguments: spec.arguments)
        }
    }

    @objc private func createFileAction(_ sender: NSMenuItem) {
        guard let templateID = sender.representedObject as? String,
              let template = appState.rightClickConfig.templates.first(where: { $0.id == templateID }) else {
            return
        }
        do {
            let created = try RightClickHelperEngine.createNewFile(in: activeDirectoryURL, customTemplate: template)
            NSWorkspace.shared.activateFileViewerSelecting([created])
            ToastHUDController.shared.show(message: OmniL10n.locf("已创建 %@", "\(created.lastPathComponent)"), symbol: template.sfSymbol, accent: .green)
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.locf("创建失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle.fill", accent: .red)
        }
    }

    @objc private func copyPosixPathAction() {
        let paths = (selectedURLs.isEmpty ? [activeDirectoryURL] : selectedURLs).map(\.path).joined(separator: "\n")
        appState.clipboardService.copyPlainText(paths, toastMessage: OmniL10n.loc("已复制完整路径"))
    }

    @objc private func copyEscapedPathAction() {
        let paths = (selectedURLs.isEmpty ? [activeDirectoryURL] : selectedURLs)
            .map { RightClickHelperEngine.shellSingleQuote($0.path) }
            .joined(separator: " ")
        appState.clipboardService.copyPlainText(paths, toastMessage: OmniL10n.loc("已复制 Shell 转义路径"))
    }

    @objc private func hashSelectedAction() {
        guard let first = selectedURLs.first else {
            ToastHUDController.shared.show(message: OmniL10n.loc("请选中单个可读文件"), symbol: "exclamationmark.triangle", accent: .orange)
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), !isDir.boolValue else {
            ToastHUDController.shared.show(message: OmniL10n.loc("请选中单个可读文件（非文件夹）"), symbol: "exclamationmark.triangle", accent: .orange)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let digest = Self.computeSHA256Streaming(url: first)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let digest {
                    self.appState.clipboardService.copyPlainText(digest, toastMessage: OmniL10n.locf("已复制 SHA256：%@…", "\(digest.prefix(12))"))
                } else {
                    ToastHUDController.shared.show(message: OmniL10n.loc("请选中单个可读文件"), symbol: "exclamationmark.triangle", accent: .orange)
                }
            }
        }
    }

    @objc private func sendToDropShelfAction() {
        appState.addDropShelfURLs(selectedURLs)
        appState.onShowDropShelf?()
    }

    @objc private func toggleHiddenFilesAction() {
        DispatchQueue.global(qos: .userInitiated).async {
            let currentlyShown = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
            let next = currentlyShown ? "NO" : "YES"
            _ = Self.runProcess("/usr/bin/defaults", arguments: ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", next])
            _ = Self.runProcess("/usr/bin/killall", arguments: ["Finder"])
            Task { @MainActor in
                ToastHUDController.shared.show(
                    message: currentlyShown ? OmniL10n.loc("已隐藏系统隐藏文件") : OmniL10n.loc("已显示系统隐藏文件"),
                    symbol: "eye",
                    accent: .orange
                )
            }
        }
    }

    @objc private func openRightClickWorkbench() {
        appState.openStandaloneTool(.rightClickHelper)
    }

    nonisolated private static func readFinderContext() -> (directory: URL, selected: [URL]) {
        let script = """
        tell application "Finder"
            set selectedList to {}
            try
                set sel to selection
                repeat with anItem in sel
                    set end of selectedList to POSIX path of (anItem as alias)
                end repeat
            end try
            set currentFolder to ""
            try
                set currentFolder to POSIX path of (insertion location as alias)
            on error
                set currentFolder to POSIX path of (path to desktop folder)
            end try
            set AppleScript's text item delimiters to linefeed
            return currentFolder & linefeed & "---SEL---" & linefeed & (selectedList as text)
        end tell
        """
        let output = runProcess("/usr/bin/osascript", arguments: ["-e", script])
        let parts = output.components(separatedBy: "\n---SEL---\n")
        let folderPath = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let dirURL = folderPath.isEmpty ? desktop : URL(fileURLWithPath: folderPath, isDirectory: true)

        var selected: [URL] = []
        if parts.count > 1 {
            selected = parts[1]
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { URL(fileURLWithPath: $0) }
        }
        return (dirURL, selected)
    }

    nonisolated private static func computeSHA256Streaming(url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data
            do {
                guard let read = try handle.read(upToCount: 1_048_576), !read.isEmpty else {
                    break
                }
                chunk = read
            } catch {
                return nil
            }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func runProcess(_ path: String, arguments: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
