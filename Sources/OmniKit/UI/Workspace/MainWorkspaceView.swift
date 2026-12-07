import OmniKitCore
import SwiftUI

struct MainWorkspaceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState
    var onDismissHub: (() -> Void)? = nil

    @State private var searchQuery = ""
    @State private var selectedCategory: ModuleCategory? = nil
    @State private var showEnabledOnly = false
    @FocusState private var searchFocused: Bool

    private var lang: AppLanguage { appState.appLanguage }

    private enum HubSection {
        case coreModules
        case quickOverlays
        case devUtilities
    }

    private struct HubToolTile: Identifiable {
        let id: String
        let section: HubSection
        let moduleID: ModuleID?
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

        // Put AI Assistant at the top of Core Modules so its primary Hub entry is immediately discoverable
        let orderedDescriptors = OmniModuleDescriptor.all
            .filter { $0.id != .devTools }
            .sorted { lhs, rhs in
                if lhs.id == .aiAssistant && rhs.id != .aiAssistant { return true }
                if rhs.id == .aiAssistant && lhs.id != .aiAssistant { return false }
                return false
            }

        for desc in orderedDescriptors {
            let tileID = "hub_mod_\(desc.id.rawValue)"
            tiles.append(HubToolTile(
                id: tileID,
                section: .coreModules,
                moduleID: desc.id,
                title: OmniL10n.moduleName(desc, lang: lang),
                subtitle: OmniL10n.moduleSubtitle(desc, lang: lang),
                icon: desc.sfSymbol,
                accent: Color(hex: desc.accentHex),
                shortcut: dynamicShortcutLabel(for: desc.id, fallback: desc.defaultShortcutLabel),
                category: desc.category,
                enabled: appState.isEnabled(desc.id),
                action: {
                    if !appState.isEnabled(desc.id) {
                        appState.setModule(desc.id, enabled: true)
                        ToastHUDController.shared.show(
                            message: OmniL10n.locf("已启用「%@」", "\(OmniL10n.moduleName(desc, lang: lang))"),
                            symbol: desc.sfSymbol,
                            accent: Color(hex: desc.accentHex)
                        )
                    }
                    appState.recordRecentHubTool(tileID)
                    onDismissHub?()
                    switch desc.id {
                    case .screenshot: appState.triggerScreenshot(mode: .interactive)
                    case .colorPicker: appState.triggerColorPicker()
                    case .dropShelf: appState.onToggleDropShelf?()
                    case .aiAssistant: appState.openAIAssistant(openSetup: !appState.isAIReady)
                    default:
                        if let tool = StandaloneToolID.from(moduleID: desc.id) {
                            appState.openStandaloneTool(tool)
                        }
                    }
                }
            ))
        }

        let winBadge = appState.t("独立窗", "Window")
        let devItems: [(tool: StandaloneToolID, title: String, sub: String, icon: String, accentHex: String)] = [
            (.devJSON, appState.t("JSON 格式化", "JSON Formatter"), appState.t("格式化、压缩、转义与校验", "Pretty-print, minify, escape & validate JSON"), "curlybraces", "#00C7BE"),
            (.devFormatConvert, appState.t("格式互转", "Format Converter"), "JSON ↔ YAML ↔ Properties", "doc.text.magnifyingglass", "#00C7BE"),
            (.devTextInspector, appState.t("文本统计与命名", "Text & Case Inspector"), appState.t("字数统计、camelCase/snake_case", "Word stats & camelCase/snake_case conversion"), "textformat.abc", "#00C7BE"),
            (.devJWT, appState.t("JWT 解码器", "JWT Decoder"), appState.t("Header / Payload 与时间 Claim", "Inspect JWT Header, Payload & expiration claims"), "key.viewfinder", "#6366F1"),
            (.devHash, appState.t("Hash & 文件校验", "Hash & Checksum"), appState.t("MD5/SHA/HMAC 与文件 Checksum", "Compute MD5/SHA/HMAC digests & file checksums"), "number.square", "#6366F1"),
            (.devGenerator, appState.t("UUID / NanoID / 密码", "UUID / NanoID / Passwords"), appState.t("批量生成 ID 与强密码强度评估", "Bulk UUID/NanoID & strong password generator"), "die.face.5", "#6366F1"),
            (.devChmod, appState.t("Unix 权限计算", "chmod Calculator"), appState.t("chmod rwx 与八进制权限双向换算", "Interactive rwx & octal permission converter"), "lock.doc", "#6366F1"),
            (.devTimestamp, appState.t("时间戳转换", "Timestamp Converter"), appState.t("实时时钟、秒/毫秒与相对时间", "Live Unix epoch, ISO-8601 & relative timestamps"), "clock.arrow.2.circlepath", "#F59E0B"),
            (.devCron, appState.t("Cron 解析", "Cron Parser"), appState.t("解析规则与未来执行时间", "Human-readable Cron rules & next trigger times"), "clock.badge.checkmark", "#F59E0B"),
            (.devNumberBase, appState.t("进制转换", "Base Converter"), appState.t("2 / 8 / 10 / 16 进制与 ASCII", "Binary, Octal, Decimal, Hex & ASCII lookup"), "number", "#F59E0B"),
            (.devSubnet, appState.t("CIDR 子网计算", "CIDR Subnet"), appState.t("IPv4 网段、掩码与主机范围计算", "Calculate IPv4 netmask, broadcast & host ranges"), "network.badge.shield.half.filled", "#06B6D4"),
            (.devSQL, appState.t("SQL 格式化", "SQL Formatter"), appState.t("SQL 智能缩进排版与单行压缩", "Pretty-format or compact SQL queries cleanly"), "cylinder.split.1x2", "#06B6D4"),
            (.devRegex, appState.t("正则测试与替换", "Regex Tester"), appState.t("常用预设、捕获组与替换输出", "Live regex match groups, presets & replace"), "asterisk.circle", "#06B6D4"),
            (.devDiff, appState.t("文本 Diff", "Text Diff"), appState.t("行级差异对比与空白忽略", "Line-by-line text comparison & diff stats"), "square.split.2x1", "#06B6D4"),
            (.devEncoder, appState.t("编码转换", "Encoders"), appState.t("Base64 / URL / HTML 实体 / Unicode", "Encode & decode Base64, URL, HTML & Unicode"), "arrow.left.arrow.right.square", "#EC4899"),
            (.devQRCode, appState.t("二维码生成/识别", "QR Code Studio"), appState.t("高清二维码与拖图离线解码", "Generate crisp QR codes & decode offline images"), "qrcode", "#EC4899"),
            (.devColorLab, appState.t("色阶实验室", "Color Lab & WCAG"), appState.t("HEX/RGB/HSL 与 Tailwind 色板", "HEX/RGB/HSL shades & WCAG contrast ratios"), "swatchpalette", "#EC4899"),
            (.devMockData, appState.t("测试假数据", "Mock Data"), appState.t("姓名/手机/GB身份证/Luhn银行卡批量导出", "Generate test names, IDs, phones & Luhn cards"), "person.text.rectangle", "#10B981"),
            (.devJSONPath, appState.t("JSONPath 查询", "JSONPath Query"), appState.t("结构化筛选提取嵌套 JSON 字段与节点", "Filter and extract nested fields with JSONPath"), "curlybraces.square", "#00C7BE"),
            (.devCertInspector, appState.t("SSL / PEM 证书", "SSL / PEM Inspector"), appState.t("检测网站 HTTPS 证书有效期与 SAN 域名", "Inspect TLS certificate expiry dates & SAN domains"), "lock.shield", "#6366F1")
        ]

        let devEnabled = appState.isEnabled(.devTools)
        for item in devItems {
            let tileID = "hub_dev_\(item.tool.autosaveKey)"
            tiles.append(HubToolTile(
                id: tileID,
                section: .devUtilities,
                moduleID: .devTools,
                title: item.title,
                subtitle: item.sub,
                icon: item.icon,
                accent: Color(hex: item.accentHex),
                shortcut: winBadge,
                category: .developer,
                enabled: devEnabled,
                action: {
                    if !appState.isEnabled(.devTools) {
                        appState.setModule(.devTools, enabled: true)
                    }
                    appState.recordRecentHubTool(tileID)
                    onDismissHub?()
                    appState.openStandaloneTool(item.tool)
                }
            ))
        }

        tiles.append(HubToolTile(
            id: "hub_screen_ruler",
            section: .quickOverlays,
            moduleID: nil,
            title: appState.t("屏幕像素标尺", "Pixel Screen Ruler"),
            subtitle: appState.t("全屏十字准线、W×H 像素尺寸与比例测量", "Full-screen crosshair & W×H pixel ruler"),
            icon: "ruler",
            accent: Color(hex: "#06B6D4"),
            shortcut: appState.hotkeyManager.activeDisplayLabel(for: .screenRuler),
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
            section: .quickOverlays,
            moduleID: .windowManager,
            title: appState.t("窗口级切换器 (AltTab)", "Window Switcher (AltTab)"),
            subtitle: appState.t("模糊检索并秒切任意应用的多开独立窗口", "Fuzzy-search and focus any open app window"),
            icon: "rectangle.stack",
            accent: Color(hex: "#5E5CE6"),
            shortcut: appState.hotkeyManager.activeDisplayLabel(for: .windowSwitcher),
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
            section: .quickOverlays,
            moduleID: nil,
            title: appState.t("App 快捷键速查 (KeyClu)", "Shortcut Cheatsheet (KeyClu)"),
            subtitle: appState.t("实时扫描当前前台软件的全部菜单栏快捷键", "Inspect live menu-bar shortcuts of the active app"),
            icon: "command",
            accent: Color(hex: "#3B82F6"),
            shortcut: appState.hotkeyManager.activeDisplayLabel(for: .shortcutCheatsheet),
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
            section: .quickOverlays,
            moduleID: nil,
            title: appState.t("屏幕按键回显 (KeyCastr)", "Keystroke HUD (KeyCastr)"),
            subtitle: appState.t("录屏与投屏演示时在屏幕底部实时浮现按键", "Display live pressed keys while presenting or recording"),
            icon: "keyboard.badge.eye",
            accent: Color(hex: "#06B6D4"),
            shortcut: appState.hotkeyManager.activeDisplayLabel(for: .toggleKeystrokeHUD),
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

    private func dynamicShortcutLabel(for moduleID: ModuleID, fallback: String?) -> String? {
        switch moduleID {
        case .screenshot: return appState.hotkeyManager.activeDisplayLabel(for: .screenshotInteractive)
        case .clipboard: return appState.hotkeyManager.activeDisplayLabel(for: .clipboardPicker)
        case .colorPicker: return appState.hotkeyManager.activeDisplayLabel(for: .colorPicker)
        case .dropShelf: return appState.hotkeyManager.activeDisplayLabel(for: .dropShelf)
        case .trafficMonitor: return appState.hotkeyManager.activeDisplayLabel(for: .trafficMonitor)
        case .packetCapture: return appState.hotkeyManager.activeDisplayLabel(for: .packetCapture)
        case .translator: return appState.hotkeyManager.activeDisplayLabel(for: .translateSelection)
        case .rightClickHelper: return appState.hotkeyManager.activeDisplayLabel(for: .rightClickMenu)
        case .tunnelManager: return appState.hotkeyManager.activeDisplayLabel(for: .tunnelManager)
        case .scratchpad: return appState.hotkeyManager.activeDisplayLabel(for: .scratchpad)
        case .focusTimer: return appState.hotkeyManager.activeDisplayLabel(for: .focusTimer)
        case .miniCalendar: return appState.hotkeyManager.activeDisplayLabel(for: .miniCalendar)
        case .aiAssistant: return appState.hotkeyManager.activeDisplayLabel(for: .aiAssistant)
        case .screenRecorder: return appState.hotkeyManager.activeDisplayLabel(for: .screenRecorder)
        case .windowManager: return appState.shortcutLabel(for: .leftHalf) ?? fallback ?? OmniL10n.loc("独立窗")
        default: return fallback ?? appState.t("独立窗", "Window")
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
                    .focused($searchFocused)
                    .frame(width: 210)

                Button("") { searchFocused = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .hidden()
                    .frame(width: 0, height: 0)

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

                OmniActionButton(title: OmniL10n.tr("命令面板", "Palette", lang: lang), systemImage: "command.square", role: .secondary) {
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
                                categoryPill(OmniL10n.locf("全部 (%@)", lang: lang, "\(allTiles.count)"), category: nil)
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
                                Text(OmniL10n.locf("在全局搜索中查找「%@」（应用与本地文件）", "\(searchQuery)"))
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
                            Text(appState.t("置顶与最近使用", "Pinned & Recent"))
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
                        let moduleTiles = filteredTiles.filter { $0.section == .coreModules }
                        let overlayTiles = filteredTiles.filter { $0.section == .quickOverlays }
                        let devTiles = filteredTiles.filter { $0.section == .devUtilities }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.locf("核心效率与系统模块 (%@)", lang: lang, "\(moduleTiles.count)"))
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

                        if !overlayTiles.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(OmniL10n.locf("快捷悬浮工具 (%@)", lang: lang, "\(overlayTiles.count)"))
                                    .font(OmniFont.secondaryMedium)
                                    .foregroundStyle(.secondary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 260), spacing: 12)], spacing: 12) {
                                    ForEach(overlayTiles) { tile in
                                        HubModuleCard(
                                            tile: tile,
                                            isPinned: appState.pinnedHubToolIDs.contains(tile.id),
                                            onTogglePin: { appState.togglePinnedHubTool(tile.id) }
                                        )
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.locf("开发者微工具 (%@)", lang: lang, "\(devTiles.count)"))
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
                    } else if filteredTiles.isEmpty {
                        OmniEmptyState(
                            icon: "magnifyingglass",
                            title: OmniL10n.loc("没有匹配的工具", lang: lang),
                            subtitle: OmniL10n.loc("换个关键词或切换分类/启用状态筛选试试", lang: lang)
                        )
                        .padding(.top, 28)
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
        .environment(\.omniLanguage, appState.appLanguage)
        .environment(\.omniAskAI, appState.askAIEnvironmentHandler())
        .environment(\.omniOpenTool, { tool, payload in
            appState.openStandaloneTool(tool, initialInput: payload)
        })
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
                            if !tile.enabled {
                                OmniBadge(text: OmniL10n.loc("点击启用"), color: .secondary)
                            } else if let shortcut = tile.shortcut {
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
                    .opacity(tile.enabled ? 1.0 : 0.56)
                }
            }
            .buttonStyle(OmniInteractiveButtonStyle())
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
                    .help(isPinned ? OmniL10n.loc("取消置顶") : OmniL10n.loc("置顶到顶部常用条"))
                }
            }
            .onHover { isHovered = $0 }
        }
    }
}
