import AppKit
import OmniKitCore
import SwiftUI

@Observable
@MainActor
final class CommandPaletteState {
    enum SearchScope: String, CaseIterable, Identifiable {
        case all = "全部"
        case apps = "应用"
        case files = "文件"
        case tools = "工具"

        var id: String { rawValue }

        func localizedTitle(for lang: AppLanguage) -> String {
            switch self {
            case .all: return OmniL10n.tr("全部", "All", lang: lang)
            case .apps: return OmniL10n.tr("应用", "Apps", lang: lang)
            case .files: return OmniL10n.tr("文件", "Files", lang: lang)
            case .tools: return OmniL10n.tr("工具", "Tools", lang: lang)
            }
        }
    }

    var scope: SearchScope = .all {
        didSet {
            if oldValue != scope {
                selectedIndex = 0
                if !suppressRebuild { rebuildFilteredActions() }
            }
        }
    }

    var query: String = "" {
        didSet {
            if oldValue != query {
                cachedGeneratedUUID = UUID().uuidString.lowercased()
                cachedGeneratedNanoID = DevToolsEngine.generateNanoIDs(count: 1, length: 21).first ?? ""
                selectedIndex = 0
                if !suppressRebuild { rebuildFilteredActions() }
            }
        }
    }
    var selectedIndex: Int = 0
    var actions: [CommandAction] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var installedApps: [CommandAction] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var fileResults: [CommandAction] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var recentFiles: [CommandAction] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var isSearchingFiles: Bool = false
    var clipboardMatches: [SmartMatchResult] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var clipboardPreviewText: String? = nil
    var appearanceMode: AppAppearanceMode = .system
    var appLanguage: AppLanguage = .system {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var installedExtensions: [InstalledOmniExtension] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var isAIEnabled: Bool = true {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var isAIReady: Bool = false {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var extensionListTitle: String? = nil {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var extensionListItems: [ExtensionListItem] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var topRecentIDs: [String] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var frecencyBoostProvider: ((String) -> Int)?
    var focusToken: Int = 0
    var listeningPorts: [PortEntry] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var publicIPInfo: PublicIPInfo? = nil {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var localIP: String = "—" {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var clipboardHistoryItems: [ClipboardItem] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var snippets: [SnippetItem] = [] {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }
    var lastFrontmostBundleID: String? = nil {
        didSet { if !suppressRebuild { rebuildFilteredActions() } }
    }

    private(set) var filteredActions: [CommandAction] = []
    private(set) var recommendedActions: [CommandAction] = []
    @ObservationIgnored private var suppressRebuild = false
    @ObservationIgnored private var cachedGeneratedUUID: String = UUID().uuidString.lowercased()
    @ObservationIgnored private var cachedGeneratedNanoID: String = DevToolsEngine.generateNanoIDs(count: 1, length: 21).first ?? ""

    func batchUpdate(_ block: () -> Void) {
        let wasSuppressed = suppressRebuild
        suppressRebuild = true
        defer { suppressRebuild = wasSuppressed }
        block()
        if !wasSuppressed {
            rebuildFilteredActions()
        }
    }

    func rebuildFilteredActions() {
        let computed = computeFilteredActions()
        filteredActions = computed
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (scope == .all || scope == .tools)
            && extensionListTitle == nil
            && clipboardMatches.isEmpty {
            let latestClip = clipboardHistoryItems.first
            let recIDs = CommandIntentRouter.contextualRecommendations(
                frontmostBundleID: lastFrontmostBundleID,
                latestClipboardKind: latestClip?.kind,
                latestClipboardText: latestClip?.text,
                includeFallback: false
            )
            let topVisibleIDs = Set(computed.prefix(2).map(\.id))
            var picks: [CommandAction] = []
            for rid in recIDs where !topVisibleIDs.contains(rid) {
                if let act = actions.first(where: { $0.id == rid }) {
                    picks.append(act)
                    if picks.count == 3 { break }
                }
            }
            recommendedActions = picks
        } else {
            recommendedActions = []
        }
        if computed.isEmpty {
            selectedIndex = 0
        } else if selectedIndex >= computed.count {
            selectedIndex = computed.count - 1
        }
    }

    private func bestScore(query: String, for action: CommandAction, stripAppPrefix: Bool = false) -> Int? {
        var candidates: [String] = []
        if stripAppPrefix {
            let prefix = OmniL10n.loc("打开应用：")
            candidates.append(action.title.replacingOccurrences(of: prefix, with: ""))
        } else {
            candidates.append(action.title)
        }
        candidates.append(contentsOf: action.keywords)
        candidates.append(action.subtitle)
        candidates.append(action.category)

        var best: Int?
        for candidate in candidates where !candidate.isEmpty {
            if let s = FuzzySearch.score(query: query, candidate: candidate) {
                if let current = best {
                    if s > current { best = s }
                } else {
                    best = s
                }
            }
        }
        return best
    }

    private func computeFilteredActions() -> [CommandAction] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        if let listTitle = extensionListTitle {
            let matching = FuzzySearch.filterAndRank(extensionListItems, query: trimmed) { item in
                [item.title, item.subtitle, item.badge ?? ""]
            }
            return matching.map { item in
                let actionPayload: String
                if let urlStr = item.url, !urlStr.isEmpty {
                    actionPayload = "extlist:url::\(urlStr)"
                } else {
                    actionPayload = "copy:\(item.value ?? item.title)"
                }
                return CommandAction(
                    id: "extlist.\(item.id)",
                    title: item.title,
                    subtitle: item.subtitle.isEmpty ? OmniL10n.loc("回车复制内容", lang: appLanguage) : item.subtitle,
                    category: item.badge ?? listTitle,
                    sfSymbol: item.sfSymbol ?? "list.bullet.rectangle",
                    shortcutLabel: item.url != nil ? "URL" : "COPY",
                    payload: actionPayload,
                    instantCopyValue: item.value ?? item.title
                )
            }
        }

        let parsed = LocalSearchEngine.parseQuery(trimmed)
        let term = parsed.effectiveTerm

        if trimmed.isEmpty {
            let recentPrefix: [CommandAction] = topRecentIDs.compactMap { id in
                guard let hit = (actions + installedApps).first(where: { $0.id == id }) else { return nil }
                return CommandAction(
                    id: hit.id,
                    title: hit.title,
                    subtitle: hit.subtitle,
                    category: OmniL10n.tr("最近常用", "Recent", lang: appLanguage),
                    sfSymbol: hit.sfSymbol,
                    shortcutLabel: hit.shortcutLabel,
                    keywords: hit.keywords,
                    payload: hit.payload,
                    initialInput: hit.initialInput,
                    instantCopyValue: hit.instantCopyValue,
                    previewTitle: hit.previewTitle,
                    previewContent: hit.previewContent,
                    previewLanguage: hit.previewLanguage,
                    secondaryToolPayload: hit.secondaryToolPayload,
                    filePath: hit.filePath
                )
            }
            let recentSet = Set(recentPrefix.map(\.id))

            switch scope {
            case .all:
                let smartActions = clipboardMatches.map { $0.asCommandAction(sourceLabel: OmniL10n.tr("剪贴板匹配", "Clipboard", lang: appLanguage)) }
                return smartActions + recentPrefix + actions.filter { !recentSet.contains($0.id) }
            case .apps:
                return Array(installedApps.prefix(40))
            case .files:
                return recentFiles
            case .tools:
                let smartActions = clipboardMatches.map { $0.asCommandAction(sourceLabel: OmniL10n.tr("剪贴板匹配", "Clipboard", lang: appLanguage)) }
                let toolRecents = recentPrefix.filter { act in actions.contains(where: { $0.id == act.id }) }
                let toolRecentSet = Set(toolRecents.map(\.id))
                return smartActions + toolRecents + actions.filter { !toolRecentSet.contains($0.id) }
            }
        }

        if scope == .apps {
            guard !term.isEmpty else { return Array(installedApps.prefix(40)) }
            return installedApps
                .compactMap { action -> (CommandAction, Int)? in
                    guard let base = bestScore(query: term, for: action, stripAppPrefix: true) else {
                        return nil
                    }
                    return (action, base + (frecencyBoostProvider?(action.id) ?? 0))
                }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        }

        if scope == .files {
            guard !term.isEmpty else { return recentFiles }
            return fileResults
        }

        let liveQueryMatches = ClipboardIntentDetector.detect(from: trimmed)
            .filter { $0.kind != .stackTrace || isAIReady }
            .map { $0.asCommandAction(sourceLabel: OmniL10n.loc("实时识别")) }
        let dynamicActions = buildDynamicQueryActions(for: trimmed)
        let prioritizedLivePrefix: [CommandAction] = dynamicActions.first?.id == "live.ai.ask"
            ? dynamicActions + liveQueryMatches
            : liveQueryMatches + dynamicActions
        let searchTerm = term.isEmpty ? trimmed : term
        let lowerTrimmed = trimmed.lowercased()
        let isSpecialQuery = lowerTrimmed.hasPrefix("?")
            || lowerTrimmed.hasPrefix("？")
            || lowerTrimmed.hasPrefix("ai ")
            || lowerTrimmed.hasPrefix("cb ")
            || lowerTrimmed.hasPrefix("clip ")
            || lowerTrimmed.hasPrefix("sn ")
            || lowerTrimmed.hasPrefix("snip ")
            || lowerTrimmed.hasPrefix(":")
            || lowerTrimmed.hasPrefix("port ")
            || lowerTrimmed.hasPrefix("kill ")
            || lowerTrimmed.hasPrefix("/")
            || lowerTrimmed.hasPrefix("~")

        var intentBoostedActions: [CommandAction] = []
        var intentBoostedIDs: Set<String> = []
        if !isSpecialQuery && parsed != .filesOnly(term) {
            let intents = CommandIntentRouter.matchNaturalLanguage(query: trimmed)
            for match in intents {
                if let hit = actions.first(where: { $0.id == match.actionID }),
                   intentBoostedIDs.insert(hit.id).inserted {
                    intentBoostedActions.append(CommandAction(
                        id: hit.id,
                        title: hit.title,
                        subtitle: hit.subtitle,
                        category: match.reason,
                        sfSymbol: hit.sfSymbol,
                        shortcutLabel: hit.shortcutLabel,
                        keywords: hit.keywords,
                        payload: hit.payload,
                        initialInput: hit.initialInput,
                        instantCopyValue: hit.instantCopyValue,
                        previewTitle: hit.previewTitle,
                        previewContent: hit.previewContent,
                        previewLanguage: hit.previewLanguage,
                        secondaryToolPayload: hit.secondaryToolPayload,
                        filePath: hit.filePath
                    ))
                }
            }
        }

        let rankedActions: [CommandAction] = actions
            .filter { !intentBoostedIDs.contains($0.id) }
            .compactMap { action -> (CommandAction, Int)? in
                guard let base = bestScore(query: searchTerm, for: action) else { return nil }
                return (action, base + (frecencyBoostProvider?(action.id) ?? 0))
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)

        if scope == .tools {
            return prioritizedLivePrefix + intentBoostedActions + rankedActions
        }

        // Scope == .all
        switch parsed {
        case .directPath, .filesOnly:
            return fileResults + prioritizedLivePrefix
        case .appsOnly(let appTerm):
            if appTerm.isEmpty { return Array(installedApps.prefix(40)) }
            return installedApps
                .compactMap { action -> (CommandAction, Int)? in
                    guard let base = bestScore(query: appTerm, for: action, stripAppPrefix: true) else { return nil }
                    return (action, base + (frecencyBoostProvider?(action.id) ?? 0))
                }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        case .mixed(let mixedTerm):
            let appMatches: [(action: CommandAction, score: Int)] = installedApps
                .compactMap { action in
                    guard let base = bestScore(query: mixedTerm, for: action, stripAppPrefix: true) else { return nil }
                    return (action, base + (frecencyBoostProvider?(action.id) ?? 0))
                }
                .sorted { $0.score > $1.score }
            var mergedToolAndApp: [(action: CommandAction, score: Int)] = []
            for action in rankedActions {
                let s = (bestScore(query: mixedTerm, for: action) ?? 1) + (frecencyBoostProvider?(action.id) ?? 0)
                mergedToolAndApp.append((action, s))
            }
            mergedToolAndApp.append(contentsOf: appMatches.prefix(10))
            mergedToolAndApp.sort { $0.score > $1.score }
            return prioritizedLivePrefix + intentBoostedActions + mergedToolAndApp.map(\.action) + Array(fileResults.prefix(10))
        }
    }

    var selectedAction: CommandAction? {
        let list = filteredActions
        guard !list.isEmpty else { return nil }
        let idx = max(0, min(list.count - 1, selectedIndex))
        return list[idx]
    }

    private func buildDynamicQueryActions(for trimmed: String) -> [CommandAction] {
        var result: [CommandAction] = []
        let lower = trimmed.lowercased()

        // ":3000" / "port 3000" / "kill 3000" -> live listening port lookup + quick kill
        if lower.hasPrefix(":") || lower.hasPrefix("port ") || lower.hasPrefix("kill ") {
            let token = lower
                .replacingOccurrences(of: ":", with: "")
                .replacingOccurrences(of: "port ", with: "")
                .replacingOccurrences(of: "kill ", with: "")
                .trimmingCharacters(in: .whitespaces)
            let matchedPorts = listeningPorts.filter { entry in
                token.isEmpty || String(entry.port).contains(token) || entry.processName.lowercased().contains(token)
            }
            for entry in matchedPorts.prefix(5) {
                let preview = [
                    OmniL10n.locf("监听端口: :%@ (%@)", "\(entry.port)", "\(entry.protocolName)"),
                    OmniL10n.locf("占用进程: %@", "\(entry.processName)"),
                    "PID:     \(entry.pid)",
                    OmniL10n.locf("用户:     %@", "\(entry.user)"),
                    OmniL10n.locf("绑定地址: %@", "\(entry.address)"),
                    OmniL10n.locf("本地 URL: %@", "\(entry.localURLString)")
                ].joined(separator: "\n")
                result.append(CommandAction(
                    id: "live.killport.\(entry.pid).\(entry.port)",
                    title: OmniL10n.locf("端口 :%@ · %@ (PID %@)", "\(entry.port)", "\(entry.processName)", "\(entry.pid)"),
                    subtitle: OmniL10n.loc("↩ 打开端口管理 · ⌥↩ 复制 URL · ⌘⌫ 结束进程"),
                    category: OmniL10n.loc("端口快查"),
                    sfSymbol: "network",
                    shortcutLabel: ":\(entry.port)",
                    keywords: ["port", "kill", "\(entry.port)", entry.processName],
                    payload: "killport:\(entry.pid):\(entry.port):\(entry.processName)",
                    instantCopyValue: entry.localURLString,
                    previewTitle: OmniL10n.locf("端口 :%@ 进程详情", "\(entry.port)"),
                    previewContent: preview,
                    previewLanguage: "kv",
                    secondaryToolPayload: "module:portManager"
                ))
            }
        }

        // "uuid" / "nanoid" instant inline generator
        if "uuid".hasPrefix(lower) && lower.count >= 2 {
            let uuid = cachedGeneratedUUID
            result.append(CommandAction(
                id: "live.uuid",
                title: OmniL10n.locf("生成 UUID v4 → %@", "\(uuid)"),
                subtitle: OmniL10n.loc("↩ 立即复制 UUID · ⌥↩ 直接粘贴 · ⌘O 批量生成"),
                category: OmniL10n.loc("即时生成"),
                sfSymbol: "die.face.5",
                shortcutLabel: "UUID",
                payload: "copy:\(uuid)",
                instantCopyValue: uuid,
                previewTitle: OmniL10n.loc("随机 UUID v4"),
                previewContent: OmniL10n.locf("小写: %@\n大写: %@\n无连字符: %@", "\(uuid)", "\(uuid.uppercased())", "\(uuid.replacingOccurrences(of: "-", with: ""))"),
                previewLanguage: "kv",
                secondaryToolPayload: "tool:generator"
            ))
        }
        if "nanoid".hasPrefix(lower) && lower.count >= 3 {
            let nid = cachedGeneratedNanoID
            result.append(CommandAction(
                id: "live.nanoid",
                title: OmniL10n.locf("生成 NanoID → %@", "\(nid)"),
                subtitle: OmniL10n.loc("↩ 立即复制 21 位 NanoID · ⌥↩ 直接粘贴"),
                category: OmniL10n.loc("即时生成"),
                sfSymbol: "die.face.5",
                shortcutLabel: "NanoID",
                payload: "copy:\(nid)",
                instantCopyValue: nid,
                previewTitle: OmniL10n.loc("随机 NanoID (21位)"),
                previewContent: "NanoID: \(nid)",
                previewLanguage: "kv",
                secondaryToolPayload: "tool:generator"
            ))
        }

        // "now" / "ts" instant timestamp
        if lower == "now" || lower == "ts" || lower == "timestamp" {
            let now = Date()
            let sec = Int64(now.timeIntervalSince1970)
            let ms = Int64(now.timeIntervalSince1970 * 1000)
            let localStr = (try? DevToolsEngine.timestampToDate("\(sec)").localFormatted) ?? ""
            let utcStr = (try? DevToolsEngine.timestampToDate("\(sec)").iso8601UTC) ?? ""
            result.append(CommandAction(
                id: "live.nowts",
                title: OmniL10n.locf("当前时间戳 → %@", "\(sec)"),
                subtitle: OmniL10n.loc("↩ 复制 Unix 秒 · ⌥↩ 直接粘贴 · ⌘O 打开时间戳转换"),
                category: OmniL10n.loc("即时时间"),
                sfSymbol: "clock.fill",
                shortcutLabel: "NOW",
                payload: "copy:\(sec)",
                initialInput: "\(sec)",
                instantCopyValue: "\(sec)",
                previewTitle: OmniL10n.loc("当前系统时间"),
                previewContent: OmniL10n.locf("Unix 秒 (s):   %@\nUnix 毫秒 (ms): %@\n本地时间:       %@\nUTC (ISO):     %@", "\(sec)", "\(ms)", "\(localStr)", "\(utcStr)"),
                previewLanguage: "kv",
                secondaryToolPayload: "tool:timestamp"
            ))
        }

        // "ip" instant network lookup
        if lower == "ip" || lower == "myip" {
            let pubStr = publicIPInfo.map { "\($0.flagEmoji) \($0.ip) · \($0.locationDisplay)" } ?? OmniL10n.loc("未获取（点击详情刷新）")
            let copyVal = publicIPInfo?.ip ?? localIP
            result.append(CommandAction(
                id: "live.ip",
                title: OmniL10n.locf("本机与公网 IP → %@", "\(copyVal)"),
                subtitle: OmniL10n.loc("↩ 复制 IP 地址 · ⌥↩ 直接粘贴 · ⌘O 打开流量监控"),
                category: OmniL10n.loc("网络速查"),
                sfSymbol: "globe.asia.australia.fill",
                shortcutLabel: "IP",
                payload: "copy:\(copyVal)",
                instantCopyValue: copyVal,
                previewTitle: OmniL10n.loc("本机与公网地址"),
                previewContent: OmniL10n.locf("公网 IP:   %@\n局域网 IP: %@", "\(pubStr)", "\(localIP)"),
                previewLanguage: "kv",
                secondaryToolPayload: "module:trafficMonitor"
            ))
        }

        // Inline AI Assistant ("ai <prompt>" or "?<question>" / "? <question>")
        if isAIEnabled && (lower.hasPrefix("ai ") || trimmed.hasPrefix("?") || trimmed.hasPrefix("？")) {
            let promptText: String
            if lower.hasPrefix("ai ") {
                promptText = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                promptText = String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !promptText.isEmpty {
                result.append(CommandAction(
                    id: "live.ai.ask",
                    title: "\(OmniL10n.loc("向 AI 提问", lang: appLanguage)) → \(promptText)",
                    subtitle: OmniL10n.loc("↩ 面板内直接流式回答 · ⌘O 打开完整 AI 对话窗", lang: appLanguage),
                    category: OmniL10n.loc("AI 助手", lang: appLanguage),
                    sfSymbol: "sparkles",
                    shortcutLabel: "AI",
                    keywords: ["ai", "ask", "llm", "ollama"],
                    payload: "ai_inline::\(promptText)",
                    previewTitle: OmniL10n.loc("AI 即时问答", lang: appLanguage),
                    previewContent: promptText,
                    previewLanguage: "ai_inline",
                    secondaryToolPayload: "module:aiAssistant"
                ))
            }
        }

        // Community Extensions trigger matching ("trigger argument")
        if !trimmed.isEmpty {
            let tokens = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).map(String.init)
            let cmdToken = (tokens.first ?? "").lowercased()
            let argValue = tokens.count > 1 ? tokens[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            for ext in installedExtensions where ext.isEnabled {
                guard let trigger = ext.manifest.trigger?.lowercased(), !trigger.isEmpty else { continue }
                if cmdToken == trigger || (!argValue.isEmpty && trigger.hasPrefix(cmdToken) && cmdToken.count >= 2) {
                    let displayArg = argValue.isEmpty ? "" : " → \(argValue)"
                    result.append(CommandAction(
                        id: "live.ext.\(ext.id)",
                        title: "\(ext.manifest.name)\(displayArg)",
                        subtitle: ext.manifest.description,
                        category: OmniL10n.tr("社区扩展", "Extensions", lang: appLanguage),
                        sfSymbol: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill",
                        shortcutLabel: trigger,
                        keywords: ext.manifest.keywords + [trigger],
                        payload: "ext:\(ext.id)::\(argValue)"
                    ))
                }
            }
        }

        // "cb <query>" / "clip <query>" live clipboard history + image OCR search
        if lower == "cb" || lower.hasPrefix("cb ") || lower == "clip" || lower.hasPrefix("clip ") {
            let token: String
            if lower.hasPrefix("cb ") {
                token = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            } else if lower.hasPrefix("clip ") {
                token = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            } else {
                token = ""
            }
            let hits = clipboardHistoryItems.filter { item in
                guard !token.isEmpty else { return true }
                return [item.text, item.ocrText, item.hexColor, item.sourceApp]
                    .compactMap { $0?.lowercased() }
                    .joined(separator: " ")
                    .contains(token)
            }
            for item in hits.prefix(8) {
                let preview = item.text ?? item.ocrText ?? item.hexColor ?? item.previewTitle
                result.append(CommandAction(
                    id: "live.cb.\(item.id.uuidString)",
                    title: item.previewTitle,
                    subtitle: OmniL10n.locf("剪贴板 %@ · ↩ 粘贴到当前应用", "\(item.kind.title)"),
                    category: OmniL10n.loc("剪贴板搜索"),
                    sfSymbol: item.kind.sfSymbol,
                    shortcutLabel: "CB",
                    keywords: ["cb", "clip", item.sourceApp ?? ""],
                    payload: "clip:\(item.id.uuidString)",
                    instantCopyValue: item.text ?? item.ocrText ?? item.hexColor,
                    previewTitle: item.kind.title,
                    previewContent: preview,
                    previewLanguage: "plain",
                    secondaryToolPayload: "module:clipboard"
                ))
            }
        }

        // "sn <query>" / "snip <query>" live snippet search
        if lower == "sn" || lower.hasPrefix("sn ") || lower == "snip" || lower.hasPrefix("snip ") {
            let token: String
            if lower.hasPrefix("sn ") {
                token = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            } else if lower.hasPrefix("snip ") {
                token = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            } else {
                token = ""
            }
            let hits = snippets.filter { snip in
                guard !token.isEmpty else { return true }
                return [snip.title, snip.keyword, snip.category, snip.content]
                    .joined(separator: " ")
                    .lowercased()
                    .contains(token)
            }
            for snip in hits.prefix(8) {
                result.append(CommandAction(
                    id: "live.sn.\(snip.id.uuidString)",
                    title: snip.title,
                    subtitle: "\(snip.category) · " + OmniL10n.loc("↩ 复制片段"),
                    category: OmniL10n.loc("代码片段"),
                    sfSymbol: "curlybraces",
                    shortcutLabel: snip.keyword.isEmpty ? snip.category.uppercased() : snip.keyword,
                    keywords: ["sn", "snippet", snip.category, snip.keyword],
                    payload: "snippet:\(snip.id.uuidString)",
                    instantCopyValue: snip.content,
                    previewTitle: snip.title,
                    previewContent: snip.content,
                    previewLanguage: "plain",
                    secondaryToolPayload: "module:snippets"
                ))
            }
        }

        // "pomo" / "focus" / "timer 15" quick Focus Timer trigger
        if lower == "pomo" || lower == "focus" || lower == "timer" || lower.hasPrefix("timer ") {
            let rest = lower.hasPrefix("timer ") ? String(lower.dropFirst(6)).trimmingCharacters(in: .whitespaces) : ""
            let mins = max(1, min(180, Int(rest) ?? 25))
            result.append(CommandAction(
                id: "live.focus.\(mins)",
                title: OmniL10n.locf("立即开始 %@ 分钟专注倒计时", "\(mins)"),
                subtitle: OmniL10n.locf("↩ 启动 %@m 番茄专注并开启状态栏倒计时", "\(mins)"),
                category: OmniL10n.loc("高效专注"),
                sfSymbol: "timer",
                shortcutLabel: "\(mins)m",
                payload: "action:startFocus:\(mins)",
                secondaryToolPayload: "module:focusTimer"
            ))
        }

        return result
    }
}

@MainActor
final class CommandPaletteController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let paletteState = CommandPaletteState()
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var anchorTopY: CGFloat = 0
    private var anchorMidX: CGFloat = 0
    private var lastAppScanAt: Date?
    private var lastAppScanLanguage: AppLanguage?
    private var fileSearchTask: Task<Void, Never>?
    private var previousExternalApp: NSRunningApplication?

    init(appState: AppState) {
        self.appState = appState
        super.init()
        appState.onShowExtensionListResults = { [weak self] title, items in
            self?.showExtensionListResults(title: title, items: items)
        }
    }

    func showExtensionListResults(title: String, items: [ExtensionListItem]) {
        if panel?.isVisible != true {
            show()
        }
        paletteState.batchUpdate {
            paletteState.extensionListTitle = title
            paletteState.extensionListItems = items
            paletteState.query = ""
            paletteState.selectedIndex = 0
        }
        updatePanelHeightIfNeeded(forceReposition: true)
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide(restoreFocus: true)
        } else {
            show()
        }
    }

    func show(initialQuery: String = "") {
        fileSearchTask?.cancel()
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousExternalApp = front
        } else {
            previousExternalApp = nil
        }

        paletteState.batchUpdate {
            paletteState.extensionListTitle = nil
            paletteState.extensionListItems = []
            paletteState.scope = .all
            paletteState.query = initialQuery
            paletteState.fileResults = []
            paletteState.isSearchingFiles = false
            paletteState.selectedIndex = 0
            paletteState.appearanceMode = appState.appearanceMode
            paletteState.appLanguage = appState.appLanguage
            paletteState.isAIEnabled = appState.isEnabled(.aiAssistant)
            paletteState.isAIReady = appState.isAIReady
            paletteState.installedExtensions = appState.installedExtensions
            paletteState.topRecentIDs = appState.commandFrecencyStore.topIDs(limit: 5)
            paletteState.frecencyBoostProvider = { [weak store = appState.commandFrecencyStore] id in
                store?.frecencyBoost(for: id) ?? 0
            }
            paletteState.actions = appState.buildCommandActions()
            paletteState.listeningPorts = appState.listeningPorts
            paletteState.publicIPInfo = appState.trafficService.publicIPInfo
            paletteState.localIP = appState.metrics.localIPAddress
            paletteState.clipboardHistoryItems = appState.isEnabled(.clipboard) ? appState.clipboardService.items : []
            paletteState.snippets = appState.isEnabled(.snippets) ? appState.snippets : []
            paletteState.lastFrontmostBundleID = previousExternalApp?.bundleIdentifier
        }

        let shouldScanApps = paletteState.installedApps.isEmpty
            || lastAppScanLanguage != appState.appLanguage
            || (lastAppScanAt.map { Date().timeIntervalSince($0) > 60 } ?? true)
        if shouldScanApps {
            lastAppScanAt = Date()
            lastAppScanLanguage = appState.appLanguage
            let state = paletteState
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let apps = Self.scanLaunchableAppActions()
                let recent = Self.makeRecentFileActions()
                Task { @MainActor [weak self] in
                    state.installedApps = apps
                    state.recentFiles = recent
                    self?.updatePanelHeightIfNeeded()
                }
            }
        } else if paletteState.recentFiles.isEmpty {
            let state = paletteState
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let recent = Self.makeRecentFileActions()
                Task { @MainActor [weak self] in
                    state.recentFiles = recent
                    self?.updatePanelHeightIfNeeded()
                }
            }
        }

        // Smart clipboard intent detection on every summon
        let pb = NSPasteboard.general
        let types = (pb.types ?? []).map(\.rawValue)
        if !ClipboardStore.shouldIgnorePasteboardTypes(types),
           let clipText = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clipText.isEmpty {
            let matches = ClipboardIntentDetector.detect(from: clipText)
                .filter { $0.kind != .stackTrace || appState.isAIReady }
            paletteState.clipboardMatches = matches
            if !matches.isEmpty {
                let flat = clipText.replacingOccurrences(of: "\n", with: " ")
                paletteState.clipboardPreviewText = flat.count > 48 ? String(flat.prefix(48)) + "…" : flat
            } else {
                paletteState.clipboardPreviewText = nil
            }
        } else {
            paletteState.clipboardMatches = []
            paletteState.clipboardPreviewText = nil
        }

        let p = ensurePanel()
        p.appearance = appState.appearanceMode.nsAppearance
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            anchorMidX = vf.midX
            anchorTopY = vf.maxY - min(140, vf.height * 0.14)
        }
        paletteState.focusToken &+= 1
        updatePanelHeightIfNeeded(forceReposition: true)

        let targetFrame = p.frame
        let reducedMotion = OmniMotion.isReducedMotionEnabled
        if !reducedMotion {
            p.setFrame(targetFrame.offsetBy(dx: 0, dy: 8), display: false)
        }
        p.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reducedMotion ? 0.12 : 0.15
            ctx.timingFunction = OmniMotion.appleEaseOut
            ctx.allowsImplicitAnimation = true
            p.animator().alphaValue = 1
            if !reducedMotion {
                p.animator().setFrame(targetFrame, display: true)
            }
        }
        installKeyMonitor()

        if !initialQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            scheduleLocalFileSearch()
        }
    }

    func hide(restoreFocus: Bool = false) {
        fileSearchTask?.cancel()
        appState.aiService.cancelInlinePaletteQuery()
        removeKeyMonitor()
        panel?.orderOut(nil)
        if restoreFocus, let prev = previousExternalApp, !prev.isTerminated {
            prev.activate()
        }
        previousExternalApp = nil
    }

    private func scheduleLocalFileSearch() {
        fileSearchTask?.cancel()
        let rawQuery = paletteState.query
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerTrimmed = trimmed.lowercased()
        let currentScope = paletteState.scope

        if paletteState.extensionListTitle != nil
            || currentScope == .apps
            || currentScope == .tools
            || trimmed.isEmpty
            || lowerTrimmed == "cb" || lowerTrimmed.hasPrefix("cb ")
            || lowerTrimmed == "clip" || lowerTrimmed.hasPrefix("clip ")
            || lowerTrimmed == "sn" || lowerTrimmed.hasPrefix("sn ")
            || lowerTrimmed == "snip" || lowerTrimmed.hasPrefix("snip ")
            || (paletteState.isAIEnabled && (lowerTrimmed.hasPrefix("ai ") || trimmed.hasPrefix("?") || trimmed.hasPrefix("？"))) {
            paletteState.isSearchingFiles = false
            if !paletteState.fileResults.isEmpty {
                paletteState.fileResults = []
                updatePanelHeightIfNeeded()
            }
            return
        }

        let parsed = LocalSearchEngine.parseQuery(trimmed)
        let effective = parsed.effectiveTerm
        let isPath = {
            if case .directPath = parsed { return true }
            return false
        }()
        if case .appsOnly = parsed {
            paletteState.isSearchingFiles = false
            paletteState.fileResults = []
            return
        }
        guard isPath || effective.count >= 2 else {
            paletteState.isSearchingFiles = false
            paletteState.fileResults = []
            updatePanelHeightIfNeeded()
            return
        }

        paletteState.isSearchingFiles = true
        let limit = currentScope == .files ? 20 : 12
        let queryToRun = isPath ? trimmed : effective
        fileSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(130))
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) {
                LocalSearchEngine.searchLocalFiles(query: queryToRun, limit: limit)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.paletteState.fileResults = Self.convertFileResultsToActions(found)
            self.paletteState.isSearchingFiles = false
            self.updatePanelHeightIfNeeded()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    private func targetHeight() -> CGFloat {
        let list = paletteState.filteredActions
        let selected = paletteState.selectedAction
        let hasPreview = selected?.previewContent != nil || selected?.previewLanguage == "ai_inline"
        let showClipStrip = paletteState.query.isEmpty
            && (paletteState.scope == .all || paletteState.scope == .tools)
            && paletteState.clipboardPreviewText != nil
            && !paletteState.clipboardMatches.isEmpty
        let showRecStrip = !paletteState.recommendedActions.isEmpty
        let extraStrips: CGFloat = (showClipStrip ? 34 : 0) + (showRecStrip ? 34 : 0)
        if hasPreview {
            return 468 + extraStrips
        }
        let headerAndFooter: CGFloat = 134 + extraStrips
        if list.isEmpty {
            return headerAndFooter + 165
        }
        let rowsHeight = max(184, CGFloat(min(list.count, 7)) * 46)
        return min(504, max(318, headerAndFooter + rowsHeight))
    }

    private func updatePanelHeightIfNeeded(forceReposition: Bool = false) {
        guard let panel else { return }
        let width: CGFloat = 700
        let rawH = targetHeight()
        let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchorMidX, y: anchorTopY)) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
        let h: CGFloat
        let y: CGFloat
        if let vf = screenFrame {
            h = min(rawH, max(280, vf.height - 40))
            y = max(vf.minY + 16, min(vf.maxY - h - 12, anchorTopY - h))
        } else {
            h = rawH
            y = anchorTopY - h
        }
        let x = anchorMidX - width / 2
        guard forceReposition
            || abs(panel.frame.origin.x - x) > 1.5
            || abs(panel.frame.origin.y - y) > 1.5
            || abs(panel.frame.height - h) > 1.5
            || abs(panel.frame.width - width) > 1.5 else { return }
        panel.setFrame(NSRect(x: x, y: y, width: width, height: h), display: true, animate: false)
    }

    private func quickLookFile(at filePath: String) {
        hide()
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
            proc.arguments = ["-p", filePath]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
            }
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let view = CommandPaletteView(
            state: paletteState,
            aiService: appState.aiService,
            onExecute: { [weak self] action in
                self?.performPrimaryExecute(action)
            },
            onCopyValue: { [weak self] val in
                self?.hide()
                self?.appState.clipboardService.copyPlainText(val, toastMessage: OmniL10n.loc("已复制路径/结果"))
            },
            onOpenTool: { [weak self] action in
                self?.openInStandaloneWindow(action)
            },
            onConfigureAI: { [weak self] in
                guard let self else { return }
                let selectedPrompt = self.paletteState.selectedAction?.previewLanguage == "ai_inline"
                    ? self.paletteState.selectedAction?.previewContent
                    : nil
                self.hide()
                self.appState.openAIAssistant(action: .ask, initialInput: selectedPrompt, autoRun: false, openSetup: true)
            },
            onRevealFile: { [weak self] path in
                self?.hide()
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            },
            onQuickLookFile: { [weak self] path in
                self?.quickLookFile(at: path)
            },
            onAddToDropShelf: { [weak self] path in
                self?.hide()
                self?.appState.addDropShelfURLs([URL(fileURLWithPath: path)])
                self?.appState.onShowDropShelf?()
            },
            onKillPort: { [weak self] action in
                self?.confirmAndKillPort(action)
            },
            onQueryOrScopeChanged: { [weak self] in
                self?.scheduleLocalFileSearch()
                self?.updatePanelHeightIfNeeded()
            },
            onSelectionChanged: { [weak self] in
                self?.updatePanelHeightIfNeeded()
            }
        )

        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 440),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
        p.delegate = self
        p.contentView = NSHostingView(rootView: view)
        panel = p
        return p
    }

    private func performPrimaryExecute(_ action: CommandAction) {
        if action.payload.hasPrefix("ai_inline::") {
            let promptText = String(action.payload.dropFirst("ai_inline::".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !promptText.isEmpty else { return }
            appState.commandFrecencyStore.recordUse(id: action.id)
            if !appState.isAIReady {
                hide()
                appState.openAIAssistant(action: .ask, initialInput: promptText, autoRun: false, openSetup: true)
                return
            }
            if appState.aiService.inlinePrompt == promptText,
               !appState.aiService.inlineOutput.isEmpty,
               !appState.aiService.inlineIsRunning {
                let answer = appState.aiService.inlineOutput
                hide()
                appState.clipboardService.copyPlainText(answer, toastMessage: OmniL10n.loc("已复制 AI 回答"))
                return
            }
            appState.aiService.runInlinePaletteQuery(promptText, lang: appState.appLanguage)
            return
        }
        if action.payload.hasPrefix("ext:") {
            let rest = String(action.payload.dropFirst("ext:".count))
            let extID = rest.components(separatedBy: "::").first ?? rest
            if let ext = appState.installedExtensions.first(where: { $0.id == extID && $0.isEnabled }),
               ext.manifest.outputMode == .list {
                appState.commandFrecencyStore.recordUse(id: action.id)
                appState.executeCommandAction(action)
                return
            }
        }
        if action.payload.hasPrefix("extlist:url::") {
            let urlStr = String(action.payload.dropFirst("extlist:url::".count))
            hide()
            if let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }
            return
        }
        hide()
        appState.commandFrecencyStore.recordUse(id: action.id)
        // Safe default for :port results: Return inspects Port Manager; ⌘⌫ performs the destructive kill.
        if action.payload.hasPrefix("killport:") {
            openInStandaloneWindow(action)
            return
        }
        // For instant smart/computed matches (excluding killport, clip, and snippet actions which have custom handlers), Return copies plain text directly.
        if (action.id.hasPrefix("smart.") || action.id.hasPrefix("live."))
            && !action.payload.hasPrefix("killport:")
            && !action.payload.hasPrefix("clip:")
            && !action.payload.hasPrefix("snippet:"),
           let copyVal = action.instantCopyValue {
            appState.clipboardService.copyPlainText(copyVal, toastMessage: OmniL10n.locf("已复制：%@", "\(previewToast(copyVal))"))
            return
        }
        appState.executeCommandAction(action)
    }

    private func openInStandaloneWindow(_ action: CommandAction) {
        if action.payload.hasPrefix("ai_inline::") {
            let promptText = String(action.payload.dropFirst("ai_inline::".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !appState.isAIReady {
                hide()
                appState.openAIAssistant(action: .ask, initialInput: promptText, autoRun: false, openSetup: true)
                return
            }
            if appState.aiService.inlinePrompt != promptText {
                appState.aiService.inlinePrompt = promptText
                appState.aiService.inlineOutput = ""
                appState.aiService.inlineError = nil
            }
            let hasAnswer = !appState.aiService.inlineOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            appState.aiService.promoteInlineToMainThread()
            hide()
            appState.openAIAssistant(action: .ask, initialInput: nil, autoRun: !hasAnswer && !promptText.isEmpty)
            return
        }
        let targetPayload = action.secondaryToolPayload
            ?? (action.payload.hasPrefix("tool:") || action.payload.hasPrefix("module:") ? action.payload : nil)
        guard let targetPayload else {
            performPrimaryExecute(action)
            return
        }
        hide()
        appState.commandFrecencyStore.recordUse(id: action.id)
        let synthetic = CommandAction(
            id: action.id,
            title: action.title,
            subtitle: action.subtitle,
            category: action.category,
            sfSymbol: action.sfSymbol,
            payload: targetPayload,
            initialInput: action.initialInput
        )
        appState.executeCommandAction(synthetic)
    }

    private func confirmAndKillPort(_ action: CommandAction) {
        hide()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = OmniL10n.loc("确认结束该端口进程？")
        alert.informativeText = action.title
        alert.addButton(withTitle: OmniL10n.loc("结束进程"))
        alert.addButton(withTitle: OmniL10n.loc("取消"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            appState.commandFrecencyStore.recordUse(id: action.id)
            appState.executeCommandAction(action)
        }
    }

    private func previewToast(_ str: String) -> String {
        let flat = str.replacingOccurrences(of: "\n", with: " ")
        return flat.count > 36 ? String(flat.prefix(36)) + "…" : flat
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }

            // Protect Chinese IME input composition from Esc / Return hijacking
            if let textInput = panel.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
                return event
            }

            let list = self.paletteState.filteredActions
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // ⌘1..⌘9 quick trigger
            if mods.contains(.command),
               let chars = event.charactersIgnoringModifiers,
               let digit = Int(chars), digit >= 1 && digit <= 9 {
                let idx = digit - 1
                if idx < list.count {
                    self.performPrimaryExecute(list[idx])
                    return nil
                }
            }

            // ⌘O opens in standalone window when available
            if mods.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "o",
               let selected = self.paletteState.selectedAction {
                self.openInStandaloneWindow(selected)
                return nil
            }

            // Tab / Shift+Tab cycles search scope (disabled inside extension list mode; ignores Caps Lock / Fn)
            let relevantMods = mods.intersection([.shift, .command, .option, .control])
            if event.keyCode == 48 && (relevantMods.isEmpty || relevantMods == .shift) {
                guard self.paletteState.extensionListTitle == nil else { return event }
                let allScopes = CommandPaletteState.SearchScope.allCases
                if let idx = allScopes.firstIndex(of: self.paletteState.scope) {
                    let delta = relevantMods.contains(.shift) ? -1 : 1
                    self.paletteState.scope = allScopes[(idx + delta + allScopes.count) % allScopes.count]
                    self.scheduleLocalFileSearch()
                    self.updatePanelHeightIfNeeded()
                }
                return nil
            }

            // ⌘R reveals file/app in Finder when applicable
            if mods.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "r",
               let selected = self.paletteState.selectedAction,
               let filePath = selected.filePath {
                self.hide()
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: filePath)])
                return nil
            }

            // ⌘Y previews file via QuickLook (/usr/bin/qlmanage -p)
            if mods.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "y",
               let selected = self.paletteState.selectedAction,
               selected.previewLanguage == "file",
               let filePath = selected.filePath {
                self.quickLookFile(at: filePath)
                return nil
            }

            // ⌘⌫ terminates listening process for :port query results (with confirmation)
            if mods.contains(.command),
               event.keyCode == 51,
               let selected = self.paletteState.selectedAction,
               selected.payload.hasPrefix("killport:") {
                self.confirmAndKillPort(selected)
                return nil
            }

            // ⌘D sends selected file to Drop Shelf
            if mods.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "d",
               let selected = self.paletteState.selectedAction,
               selected.previewLanguage == "file",
               let filePath = selected.filePath {
                self.hide()
                self.appState.addDropShelfURLs([URL(fileURLWithPath: filePath)])
                self.appState.onShowDropShelf?()
                return nil
            }

            switch event.keyCode {
            case 53: // Esc
                if self.appState.aiService.inlineIsRunning {
                    self.appState.aiService.cancelInlinePaletteQuery()
                } else if self.paletteState.extensionListTitle != nil {
                    self.paletteState.batchUpdate {
                        self.paletteState.extensionListTitle = nil
                        self.paletteState.extensionListItems = []
                        self.paletteState.query = ""
                        self.paletteState.selectedIndex = 0
                    }
                    self.updatePanelHeightIfNeeded()
                } else {
                    self.hide(restoreFocus: true)
                }
                return nil
            case 125: // Down arrow
                if !list.isEmpty {
                    self.paletteState.selectedIndex = (self.paletteState.selectedIndex + 1) % list.count
                    self.updatePanelHeightIfNeeded()
                }
                return nil
            case 126: // Up arrow
                if !list.isEmpty {
                    self.paletteState.selectedIndex = (self.paletteState.selectedIndex - 1 + list.count) % list.count
                    self.updatePanelHeightIfNeeded()
                }
                return nil
            case 36, 76: // Return or Numpad Enter
                guard let chosen = self.paletteState.selectedAction else { return event }
                if mods.contains(.option), let copyVal = chosen.instantCopyValue {
                    if chosen.payload.hasPrefix("killport:") {
                        self.hide()
                        self.appState.clipboardService.copyPlainText(copyVal, toastMessage: OmniL10n.loc("已复制端口 URL"))
                    } else if chosen.filePath != nil {
                        self.hide()
                        self.appState.clipboardService.copyPlainText(copyVal, toastMessage: OmniL10n.loc("已复制完整路径"))
                    } else if chosen.payload.hasPrefix("clip:") {
                        self.hide()
                        self.appState.clipboardService.copyPlainText(copyVal, toastMessage: OmniL10n.loc("已复制文本"))
                    } else {
                        let targetApp = self.previousExternalApp ?? self.appState.windowManager.lastExternalApplication
                        self.hide()
                        self.appState.clipboardService.copyAndAutoPastePlainText(copyVal, targetApp: targetApp)
                    }
                    return nil
                }
                if mods.contains(.command) {
                    if let filePath = chosen.filePath {
                        self.hide()
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: filePath)])
                    } else {
                        self.openInStandaloneWindow(chosen)
                    }
                    return nil
                }
                self.performPrimaryExecute(chosen)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    nonisolated private static func scanLaunchableAppActions() -> [CommandAction] {
        LocalSearchEngine.scanInstalledApplications().map { app in
            CommandAction(
                id: "launch.\(app.path)",
                title: "\(OmniL10n.loc("打开应用："))\(app.displayName)",
                subtitle: app.path,
                category: OmniL10n.loc("应用程序"),
                sfSymbol: "app.badge.checkmark",
                shortcutLabel: "App",
                keywords: app.keywords + ["app", "open"],
                payload: "openapp:\(app.path)",
                instantCopyValue: app.path,
                previewTitle: OmniL10n.loc("本机应用程序"),
                previewContent: OmniL10n.locf("应用名称: %@\n安装路径: %@\nBundle ID: %@", "\(app.displayName)", "\(app.path)", "\(app.bundleIdentifier.isEmpty ? "—" : app.bundleIdentifier)"),
                previewLanguage: "app",
                filePath: app.path
            )
        }
    }

    nonisolated private static func makeRecentFileActions() -> [CommandAction] {
        convertFileResultsToActions(LocalSearchEngine.recentUserFiles(limit: 15))
    }

    nonisolated private static func convertFileResultsToActions(_ results: [LocalFileResult]) -> [CommandAction] {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return results.map { item in
            let sizeStr = item.isDirectory ? OmniL10n.loc("文件夹") : SystemMetricsFormatter.formatBytes(item.fileSizeBytes)
            let modStr = item.modifiedAt.map { df.string(from: $0) } ?? "—"
            return CommandAction(
                id: "file.\(item.path)",
                title: item.name,
                subtitle: item.parentDisplayPath,
                category: item.isDirectory ? OmniL10n.loc("本地文件夹") : OmniL10n.loc("本地文件"),
                sfSymbol: item.isDirectory ? "folder.fill" : "doc.fill",
                shortcutLabel: sizeStr,
                keywords: [item.name, item.parentDisplayPath],
                payload: "openfile:\(item.path)",
                instantCopyValue: item.path,
                previewTitle: item.isDirectory ? OmniL10n.loc("本地文件夹") : OmniL10n.loc("本地文件"),
                previewContent: OmniL10n.locf("名称: %@\n位置: %@\n完整路径: %@\n大小: %@\n修改时间: %@", "\(item.name)", "\(item.parentDisplayPath)", "\(item.path)", "\(sizeStr)", "\(modStr)"),
                previewLanguage: "file",
                filePath: item.path
            )
        }
    }
}

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
