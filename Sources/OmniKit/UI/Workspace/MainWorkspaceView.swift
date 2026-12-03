import OmniKitCore
import SwiftUI

struct MainWorkspaceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState
    var onDismissHub: (() -> Void)? = nil

    @State private var searchQuery = ""
    @State private var selectedCategory: ModuleCategory? = nil
    @State private var showEnabledOnly = false

    private var lang: AppLanguage { appState.appLanguage }

    private struct HubToolTile: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let accent: Color
        let shortcut: String?
        let category: ModuleCategory
        let enabled: Bool
        let action: () -> Void
    }

    private var allTiles: [HubToolTile] {
        var tiles: [HubToolTile] = []

        for desc in OmniModuleDescriptor.all where desc.id != .devTools {
            tiles.append(HubToolTile(
                id: "hub_mod_\(desc.id.rawValue)",
                title: OmniL10n.moduleName(desc, lang: lang),
                subtitle: OmniL10n.moduleSubtitle(desc, lang: lang),
                icon: desc.sfSymbol,
                accent: Color(hex: desc.accentHex),
                shortcut: dynamicShortcutLabel(for: desc.id, fallback: desc.defaultShortcutLabel),
                category: desc.category,
                enabled: appState.isEnabled(desc.id),
                action: {
                    appState.recordRecentHubTool("hub_mod_\(desc.id.rawValue)")
                    onDismissHub?()
                    switch desc.id {
                    case .screenshot: appState.triggerScreenshot(mode: .interactive)
                    case .colorPicker: appState.triggerColorPicker()
                    case .dropShelf: appState.onToggleDropShelf?()
                    default: appState.openStandaloneTool(StandaloneToolID.from(moduleID: desc.id))
                    }
                }
            ))
        }

        let devItems: [(tool: StandaloneToolID, title: String, sub: String, icon: String, accentHex: String)] = [
            (.devJSON, "JSON 格式化", "格式化、压缩、转义与校验", "curlybraces", "#00C7BE"),
            (.devFormatConvert, "格式互转", "JSON ↔ YAML ↔ Properties", "doc.text.magnifyingglass", "#00C7BE"),
            (.devTextInspector, "文本统计与命名", "字数统计、camelCase/snake_case", "textformat.abc", "#00C7BE"),
            (.devJWT, "JWT 解码器", "Header / Payload 与时间 Claim", "key.viewfinder", "#6366F1"),
            (.devHash, "Hash & 文件校验", "MD5/SHA/HMAC 与文件 Checksum", "number.square", "#6366F1"),
            (.devGenerator, "UUID / NanoID / 密码", "批量生成 ID 与强密码强度评估", "die.face.5", "#6366F1"),
            (.devChmod, "Unix 权限计算", "chmod rwx 与八进制权限双向换算", "lock.doc", "#6366F1"),
            (.devTimestamp, "时间戳转换", "实时时钟、秒/毫秒与相对时间", "clock.arrow.2.circlepath", "#F59E0B"),
            (.devCron, "Cron 解析", "解析规则与未来执行时间", "calendar.badge.clock", "#F59E0B"),
            (.devNumberBase, "进制转换", "2 / 8 / 10 / 16 进制与 ASCII", "number", "#F59E0B"),
            (.devSubnet, "CIDR 子网计算", "IPv4 网段、掩码与主机范围计算", "network.badge.shield.half.filled", "#06B6D4"),
            (.devSQL, "SQL 格式化", "SQL 智能缩进排版与单行压缩", "cylinder.split.1x2", "#06B6D4"),
            (.devRegex, "正则测试与替换", "常用预设、捕获组与替换输出", "asterisk.circle", "#06B6D4"),
            (.devDiff, "文本 Diff", "行级差异对比与空白忽略", "square.split.2x1", "#06B6D4"),
            (.devEncoder, "编码转换", "Base64 / URL / HTML 实体 / Unicode", "arrow.left.arrow.right.square", "#EC4899"),
            (.devQRCode, "二维码生成/识别", "高清二维码与拖图离线解码", "qrcode", "#EC4899"),
            (.devColorLab, "色阶实验室", "HEX/RGB/HSL 与 Tailwind 色板", "swatchpalette", "#EC4899"),
            (.devMockData, "测试假数据", "姓名/手机/GB身份证/Luhn银行卡批量导出", "person.text.rectangle", "#10B981"),
            (.devJSONPath, "JSONPath 查询", "结构化筛选提取嵌套 JSON 字段与节点", "curlybraces.square", "#00C7BE"),
            (.devCertInspector, "SSL / PEM 证书", "检测网站 HTTPS 证书有效期与 SAN 域名", "lock.shield", "#6366F1")
        ]

        let devEnabled = appState.isEnabled(.devTools)
        for item in devItems {
            tiles.append(HubToolTile(
                id: "hub_\(item.title)",
                title: item.title,
                subtitle: item.sub,
                icon: item.icon,
                accent: Color(hex: item.accentHex),
                shortcut: "独立窗",
                category: .developer,
                enabled: devEnabled,
                action: {
                    appState.recordRecentHubTool("hub_\(item.title)")
                    onDismissHub?()
                    appState.openStandaloneTool(item.tool)
                }
            ))
        }

        tiles.append(HubToolTile(
            id: "hub_screen_ruler",
            title: "屏幕像素标尺",
            subtitle: "全屏十字准线、W×H 像素尺寸与比例测量",
            icon: "ruler",
            accent: Color(hex: "#06B6D4"),
            shortcut: appState.hotkeyManager.displayLabel(for: .screenRuler),
            category: .visual,
            enabled: true,
            action: {
                appState.recordRecentHubTool("hub_screen_ruler")
                onDismissHub?()
                appState.onToggleScreenRuler?()
            }
        ))

        tiles.append(HubToolTile(
            id: "hub_window_switcher",
            title: "窗口级切换器 (AltTab)",
            subtitle: "模糊检索并秒切任意应用的多开独立窗口",
            icon: "rectangle.stack",
            accent: Color(hex: "#5E5CE6"),
            shortcut: appState.hotkeyManager.displayLabel(for: .windowSwitcher),
            category: .productivity,
            enabled: true,
            action: {
                appState.recordRecentHubTool("hub_window_switcher")
                onDismissHub?()
                appState.onToggleWindowSwitcher?()
            }
        ))

        tiles.append(HubToolTile(
            id: "hub_shortcut_cheatsheet",
            title: "App 快捷键速查 (KeyClu)",
            subtitle: "实时扫描当前前台软件的全部菜单栏快捷键",
            icon: "command",
            accent: Color(hex: "#3B82F6"),
            shortcut: appState.hotkeyManager.displayLabel(for: .shortcutCheatsheet),
            category: .productivity,
            enabled: true,
            action: {
                appState.recordRecentHubTool("hub_shortcut_cheatsheet")
                onDismissHub?()
                appState.onToggleShortcutCheatsheet?()
            }
        ))

        tiles.append(HubToolTile(
            id: "hub_keystroke_hud",
            title: "屏幕按键回显 (KeyCastr)",
            subtitle: "录屏与投屏演示时在屏幕底部实时浮现按键",
            icon: "keyboard.badge.eye",
            accent: Color(hex: "#06B6D4"),
            shortcut: appState.hotkeyManager.displayLabel(for: .toggleKeystrokeHUD),
            category: .visual,
            enabled: true,
            action: {
                appState.recordRecentHubTool("hub_keystroke_hud")
                onDismissHub?()
                appState.onToggleKeystrokeHUD?()
            }
        ))

        return tiles
    }

    private func dynamicShortcutLabel(for moduleID: ModuleID, fallback: String?) -> String {
        switch moduleID {
        case .screenshot: return appState.hotkeyManager.displayLabel(for: .screenshotInteractive)
        case .clipboard: return appState.hotkeyManager.displayLabel(for: .clipboardPicker)
        case .colorPicker: return appState.hotkeyManager.displayLabel(for: .colorPicker)
        case .dropShelf: return appState.hotkeyManager.displayLabel(for: .dropShelf)
        case .trafficMonitor: return appState.hotkeyManager.displayLabel(for: .trafficMonitor)
        case .packetCapture: return appState.hotkeyManager.displayLabel(for: .packetCapture)
        case .translator: return appState.hotkeyManager.displayLabel(for: .translateSelection)
        case .rightClickHelper: return appState.hotkeyManager.displayLabel(for: .rightClickMenu)
        case .tunnelManager: return appState.hotkeyManager.displayLabel(for: .tunnelManager)
        case .scratchpad: return appState.hotkeyManager.displayLabel(for: .scratchpad)
        case .focusTimer: return appState.hotkeyManager.displayLabel(for: .focusTimer)
        case .windowManager: return appState.shortcutLabel(for: .leftHalf) ?? fallback ?? "独立窗"
        default: return fallback ?? "独立窗"
        }
    }

    private var pinnedOrRecentTiles: [HubToolTile] {
        var orderedIDs: [String] = []
        for id in appState.pinnedHubToolIDs where !orderedIDs.contains(id) {
            orderedIDs.append(id)
        }
        for id in appState.recentHubToolIDs where !orderedIDs.contains(id) {
            orderedIDs.append(id)
        }
        return orderedIDs.compactMap { id in allTiles.first(where: { $0.id == id && $0.enabled }) }
    }

    private var filteredTiles: [HubToolTile] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allTiles.filter { tile in
            if showEnabledOnly && !tile.enabled { return false }
            if let selectedCategory, tile.category != selectedCategory { return false }
            if q.isEmpty { return true }
            return tile.title.lowercased().contains(q)
                || tile.subtitle.lowercased().contains(q)
                || FuzzySearch.score(query: q, candidate: tile.title) != nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Unified 52pt Toolbar sitting flush at top (traffic lights centered)
            HStack(spacing: 12) {
                Spacer().frame(width: 76)

                ZStack {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#3B82F6"), Color(hex: "#6366F1")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 26, height: 26)
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text(OmniL10n.tr("OmniKit 全部工具中心", "OmniKit All Tools Hub", lang: lang))
                    .font(.system(size: 14, weight: .semibold))

                Spacer()

                OmniSearchField(placeholder: OmniL10n.tr("筛选工具或拼音…", "Filter tools…", lang: lang), text: $searchQuery)
                    .frame(width: 210)

                HStack(spacing: 2) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        let selected = appState.appearanceMode == mode
                        Button {
                            appState.appearanceMode = mode
                        } label: {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 11.5))
                                .frame(width: 26, height: 24)
                                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? OmniPalette.elevatedFill(colorScheme) : Color.clear))
                                .foregroundStyle(selected ? Color.accentColor : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(mode.title)
                    }
                }
                .padding(3)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.insetFill(colorScheme)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75))

                OmniActionButton(title: OmniL10n.tr("命令面板", "Palette", lang: lang), systemImage: "sparkles", role: .secondary) {
                    onDismissHub?()
                    appState.onToggleCommandPalette?()
                }

                OmniActionButton(title: OmniL10n.tr("设置", "Settings", lang: lang), systemImage: "gearshape", role: .secondary) {
                    onDismissHub?()
                    appState.openSettings(tab: 0)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(.ultraThinMaterial)

            Divider().opacity(0.55)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                categoryPill(OmniL10n.tr("全部 (\(allTiles.count))", "All (\(allTiles.count))", lang: lang), category: nil)
                                ForEach(ModuleCategory.allCases) { cat in
                                    categoryPill(OmniL10n.categoryTitle(cat, lang: lang), category: cat)
                                }
                            }
                        }

                        Button {
                            showEnabledOnly.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: showEnabledOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                                Text(showEnabledOnly ? OmniL10n.tr("仅已启用", "Enabled Only", lang: lang) : OmniL10n.tr("含未启用", "Show Disabled", lang: lang))
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Capsule().fill(showEnabledOnly ? Color.accentColor.opacity(0.16) : OmniPalette.subtleSurface(colorScheme)))
                            .overlay(Capsule().strokeBorder(showEnabledOnly ? Color.accentColor.opacity(0.45) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                            .foregroundStyle(showEnabledOnly ? Color.accentColor : .secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            let q = searchQuery
                            onDismissHub?()
                            appState.onOpenCommandPaletteWithQuery?(q)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                                Text("在全局搜索中查找「\(searchQuery)」（应用与本地文件）")
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.accentColor.opacity(0.10)))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                    }

                    if searchQuery.isEmpty && selectedCategory == nil && !pinnedOrRecentTiles.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("置顶与最近使用")
                                .font(OmniFont.secondaryMedium)
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(pinnedOrRecentTiles.prefix(8)) { tile in
                                        let isPinned = appState.pinnedHubToolIDs.contains(tile.id)
                                        Button(action: tile.action) {
                                            HStack(spacing: 6) {
                                                Image(systemName: tile.icon)
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundStyle(tile.accent)
                                                Text(tile.title)
                                                    .font(.system(size: 12, weight: .medium))
                                                if isPinned {
                                                    Image(systemName: "star.fill")
                                                        .font(.system(size: 9))
                                                        .foregroundStyle(.orange)
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .frame(height: 28)
                                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(OmniPalette.cardFill(colorScheme)))
                                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    if searchQuery.isEmpty && selectedCategory == nil {
                        let moduleTiles = filteredTiles.filter { $0.id.hasPrefix("hub_mod_") }
                        let devTiles = filteredTiles.filter { !$0.id.hasPrefix("hub_mod_") }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.tr("核心效率与系统模块 (\(moduleTiles.count))", "Core & System Modules (\(moduleTiles.count))", lang: lang))
                                .font(OmniFont.secondaryMedium)
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 260), spacing: 12)], spacing: 12) {
                                ForEach(moduleTiles) { tile in
                                    HubModuleCard(
                                        tile: tile,
                                        isPinned: appState.pinnedHubToolIDs.contains(tile.id),
                                        onTogglePin: { appState.togglePinnedHubTool(tile.id) }
                                    )
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.tr("开发者微工具 (\(devTiles.count))", "Developer Micro-Tools (\(devTiles.count))", lang: lang))
                                .font(OmniFont.secondaryMedium)
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 260), spacing: 12)], spacing: 12) {
                                ForEach(devTiles) { tile in
                                    HubModuleCard(
                                        tile: tile,
                                        isPinned: appState.pinnedHubToolIDs.contains(tile.id),
                                        onTogglePin: { appState.togglePinnedHubTool(tile.id) }
                                    )
                                }
                            }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 260), spacing: 12)], spacing: 12) {
                            ForEach(filteredTiles) { tile in
                                HubModuleCard(
                                    tile: tile,
                                    isPinned: appState.pinnedHubToolIDs.contains(tile.id),
                                    onTogglePin: { appState.togglePinnedHubTool(tile.id) }
                                )
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(OmniPalette.windowBackground(colorScheme))
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }

    private func categoryPill(_ title: String, category: ModuleCategory?) -> some View {
        let selected = selectedCategory == category
        return Button {
            selectedCategory = category
        } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                .overlay(Capsule().strokeBorder(selected ? Color.clear : OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private struct HubModuleCard: View {
        let tile: HubToolTile
        let isPinned: Bool
        let onTogglePin: () -> Void
        @State private var isHovered = false

        var body: some View {
            Button(action: tile.action) {
                OmniCard(padding: 13, highlightBorder: isHovered ? tile.accent.opacity(0.45) : nil) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .fill(tile.accent.opacity(isHovered ? 0.22 : 0.14))
                                    .frame(width: 30, height: 30)
                                Image(systemName: tile.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(tile.accent)
                            }
                            Spacer()
                            if let shortcut = tile.shortcut {
                                ShortcutBadge(text: shortcut)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(tile.title)
                                .font(OmniFont.cardTitle)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(tile.subtitle)
                                .font(OmniFont.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(height: 30, alignment: .topLeading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(tile.enabled ? 1.0 : 0.45)
                }
            }
            .buttonStyle(OmniInteractiveButtonStyle())
            .disabled(!tile.enabled)
            .overlay(alignment: .bottomTrailing) {
                if (isHovered || isPinned) && tile.enabled {
                    Button(action: onTogglePin) {
                        Image(systemName: isPinned ? "star.fill" : "star")
                            .font(.system(size: 11))
                            .foregroundStyle(isPinned ? .orange : .secondary)
                            .padding(5)
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help(isPinned ? "取消置顶" : "置顶到顶部常用条")
                }
            }
            .onHover { isHovered = $0 }
        }
    }
}
