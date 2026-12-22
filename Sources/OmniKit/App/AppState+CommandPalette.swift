import AppKit
import Foundation
import OmniKitCore
import SwiftUI

extension AppState {
    // MARK: - Command Palette Indexing (Flat 1-Click Standalone Panels)

    func buildCommandActions() -> [CommandAction] {
        var actions: [CommandAction] = []

        if isEnabled(.screenshot) {
            actions.append(CommandAction(
                id: "cmd.screenshot",
                title: OmniL10n.loc("区域截图与标注"),
                subtitle: OmniL10n.loc("冻结屏幕选区、标注（矩形/椭圆/荧光笔/序号）、可拖拽贴图"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "camera.viewfinder",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenshotInteractive),
                keywords: ["screenshot", "ishot", "snipaste", "jietu", "capture"],
                payload: "action:screenshot"
            ))
            actions.append(CommandAction(
                id: "cmd.scrollingCapture",
                title: OmniL10n.loc("滚动长截图"),
                subtitle: OmniL10n.loc("框选长网页/对话区自动或手动滚动拼接，生成可预览长图"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "rectangle.expand.vertical",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .scrollingCapture),
                keywords: ["long", "scroll", "stitch", "capture", "changjietu", "gundongjietu"],
                payload: "action:scrollingCapture"
            ))
            actions.append(CommandAction(
                id: "cmd.screenshotDelay3",
                title: OmniL10n.loc("延时 3 秒截图"),
                subtitle: OmniL10n.loc("倒计时 3 秒后冻结桌面（适合截取悬浮菜单/Tooltip）"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "timer",
                keywords: ["delay", "countdown", "yanshi", "screenshot"],
                payload: "action:screenshotDelay3"
            ))
            actions.append(CommandAction(
                id: "cmd.ocr",
                title: OmniL10n.loc("截屏文字识别 (OCR)"),
                subtitle: OmniL10n.loc("框选区域立即识别中英文并复制到剪贴板"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "text.viewfinder",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenshotOCR),
                keywords: ["ocr", "text", "recognize", "wenzi"],
                payload: "action:ocr"
            ))
        }

        if isEnabled(.colorPicker) {
            actions.append(CommandAction(
                id: "cmd.colorpicker",
                title: OmniL10n.loc("屏幕取色器"),
                subtitle: OmniL10n.locf("拾取屏幕任意像素颜色并复制 %@", "\(colorPickerService.preferredFormat.rawValue)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "eyedropper.halffull",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .colorPicker),
                keywords: ["color", "eyedropper", "hex", "rgb", "quse"],
                payload: "action:colorPicker"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.screenRuler",
            title: OmniL10n.loc("屏幕像素标尺"),
            subtitle: OmniL10n.loc("全屏十字准线与拖拽测量 W×H 像素尺寸（无需录屏权限）"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "ruler",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenRuler),
            keywords: ["ruler", "measure", "px", "pixel", "biaochi", "celiang", "xscope"],
            payload: "action:screenRuler"
        ))

        if isEnabled(.clipboard) {
            actions.append(CommandAction(
                id: "cmd.clipboardPicker",
                title: OmniL10n.loc("剪贴板快速拾取"),
                subtitle: OmniL10n.loc("搜索最近复制的文本、链接、颜色和图片 (⌘1~9 秒贴)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "clipboard",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .clipboardPicker),
                keywords: ["clipboard", "paste", "maccy", "jiantieban"],
                payload: "action:clipboardPicker"
            ))
        }

        if isEnabled(.packetCapture) {
            actions.append(CommandAction(
                id: "cmd.togglePacketCapture",
                title: packetCaptureService.isRunning ? OmniL10n.loc("停止代理抓包") : OmniL10n.locf("启动 HTTP/HTTPS 代理抓包 (:%@)", "\(packetCaptureService.port)"),
                subtitle: OmniL10n.loc("一键启停本地抓包代理并捕获请求"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "dot.radiowaves.left.and.right",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .packetCapture),
                keywords: ["proxy", "charles", "proxyman", "http", "capture", "zhuabao"],
                payload: "action:togglePacketCapture"
            ))
            actions.append(CommandAction(
                id: "cmd.copyProxyEnv",
                title: OmniL10n.loc("复制终端抓包代理环境变量"),
                subtitle: packetCaptureService.terminalExportCommand,
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "terminal",
                keywords: ["export", "http_proxy", "https_proxy", "curl", "proxy"],
                payload: "action:copyProxyEnv"
            ))
        }

        if isEnabled(.dropShelf) {
            actions.append(CommandAction(
                id: "cmd.dropShelf",
                title: OmniL10n.loc("文件拖拽中转站"),
                subtitle: OmniL10n.loc("悬浮窗口暂存文件并跨应用拖出"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "tray.and.arrow.down.fill",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .dropShelf),
                keywords: ["drop", "shelf", "yoink", "dropover", "file"],
                payload: "action:dropShelf"
            ))
        }

        if isEnabled(.keepAwake) {
            actions.append(CommandAction(
                id: "cmd.keepAwakeToggle",
                title: keepAwake.isActive ? OmniL10n.loc("关闭防休眠") : OmniL10n.loc("开启防休眠（1 小时）"),
                subtitle: OmniL10n.loc("阻止显示器与系统自动休眠 (Amphetamine)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "cup.and.saucer.fill",
                keywords: ["awake", "caffeinate", "amphetamine", "sleep", "xiulian"],
                payload: "action:toggleKeepAwake"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.toggleOmniNotch",
            title: enableOmniNotch ? OmniL10n.loc("关闭 OmniNotch 灵动岛") : OmniL10n.loc("开启 OmniNotch 灵动岛"),
            subtitle: OmniL10n.loc("屏幕顶部自适应刘海/药丸状态栏、文件中转站与活动中心"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "sparkles.rectangle.stack",
            keywords: ["notch", "island", "pill", "lingdongdao", "drop"],
            payload: "action:toggleOmniNotch"
        ))

        if isEnabled(.translator) {
            actions.append(CommandAction(
                id: "cmd.translateSelection",
                title: OmniL10n.loc("划词即时翻译"),
                subtitle: OmniL10n.loc("读取当前选中文本或剪贴板并弹出迷你翻译卡片"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "character.book.closed.fill",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .translateSelection),
                keywords: ["translate", "fanyi", "dict", "bob", "english", "chinese", "ocr"],
                payload: "action:translateSelection"
            ))
            actions.append(CommandAction(
                id: "cmd.screenshotTranslate",
                title: OmniL10n.loc("一步截图直译"),
                subtitle: OmniL10n.loc("框选屏幕上无法复制的图片/字幕/外文区域，直接 OCR 并弹出译文"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "text.viewfinder",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenshotTranslate),
                keywords: ["ocr", "translate", "screenshot", "jietufanyi", "bob"],
                payload: "action:screenshotTranslate"
            ))
            actions.append(CommandAction(
                id: "cmd.regionWatchTranslate",
                title: regionWatchTranslateService.isActive ? OmniL10n.loc("停止区域持续翻译") : OmniL10n.loc("区域持续翻译（字幕实时追翻）"),
                subtitle: OmniL10n.loc("框选视频字幕等固定区域，文字变化自动实时翻译"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "captions.bubble",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .regionWatchTranslate),
                keywords: ["region", "watch", "subtitle", "translate", "quyufanyi", "zimufanyi"],
                payload: "action:regionWatchTranslate"
            ))
            actions.append(CommandAction(
                id: "cmd.inPlaceTranslate",
                title: OmniL10n.loc("输入框内就地翻译"),
                subtitle: OmniL10n.loc("自动提取当前输入框文字并就地替换成译文 (⌃⌥E)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "character.textbox",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .inPlaceTranslate),
                keywords: ["inplace", "input", "translate", "replace", "jiudi", "shuru"],
                payload: "action:inPlaceTranslate"
            ))
        }

        if isEnabled(.rightClickHelper) {
            actions.append(CommandAction(
                id: "cmd.rightClickMenu",
                title: OmniL10n.loc("弹出访达超级右键菜单"),
                subtitle: OmniL10n.loc("在当前 Finder 目录快速新建文件、打开终端 / VS Code / 拷贝路径"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "cursorarrow.click.2",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .rightClickMenu),
                keywords: ["finder", "rightclick", "newfile", "terminal", "vscode", "youjian"],
                payload: "action:rightClickMenu"
            ))
        }

        if isEnabled(.tunnelManager) {
            actions.append(CommandAction(
                id: "cmd.tunnelManager",
                title: OmniL10n.loc("内网穿透与 SSH 隧道"),
                subtitle: OmniL10n.loc("管理 SSH 反向/正向/SOCKS 端口转发及 Cloudflare Tunnel 临时公网域名"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "point.3.filled.connected.trianglepath.dotted",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .tunnelManager),
                keywords: ["tunnel", "ssh", "frp", "cloudflare", "nat", "chuantou", "forward"],
                payload: "action:tunnelManager"
            ))
        }

        // Flat Standalone DevTools (20 tools)
        if isEnabled(.devTools) {
            let devEntries: [(id: String, title: String, sub: String, icon: String, kw: [String])] = [
                ("json", OmniL10n.loc("JSON 格式化与校验"), OmniL10n.loc("格式化、压缩、转义与语法检查"), "curlybraces", ["json", "format", "pretty", "minify"]),
                ("timestamp", OmniL10n.loc("时间戳转换"), OmniL10n.loc("Unix 秒/毫秒时间戳与相对时间互转"), "clock.arrow.2.circlepath", ["timestamp", "unix", "time", "date", "shijianchuo"]),
                ("encoder", OmniL10n.loc("编码转换 (Base64 / URL / HTML / Unicode)"), OmniL10n.loc("Base64、URL、HTML 实体与 Unicode 转义"), "arrow.left.arrow.right.square", ["base64", "url", "html", "unicode", "encode", "decode"]),
                ("jwt", OmniL10n.loc("JWT 解码器"), OmniL10n.loc("解析 Token Header、Payload 与过期时间"), "key.viewfinder", ["jwt", "token", "auth"]),
                ("generator", OmniL10n.loc("UUID / NanoID / 强密码生成"), OmniL10n.loc("批量生成 UUID v4、NanoID 与密码强度评估"), "die.face.5", ["uuid", "nanoid", "password", "gen", "random"]),
                ("hash", OmniL10n.loc("Hash 摘要 & HMAC / 文件校验"), OmniL10n.loc("MD5 / SHA-1 / SHA-256 / SHA-512 / HMAC 与文件校验"), "number.square", ["hash", "md5", "sha256", "hmac", "checksum"]),
                ("regex", OmniL10n.loc("正则表达式测试与替换"), OmniL10n.loc("常用预设、实时匹配捕获组与文本替换"), "asterisk.circle", ["regex", "regexp", "replace", "zhengze"]),
                ("diff", OmniL10n.loc("文本 Diff 对比"), OmniL10n.loc("行级文本差异对比（支持忽略空白）"), "square.split.2x1", ["diff", "compare", "duibi"]),
                ("cron", OmniL10n.loc("Cron 表达式解析"), OmniL10n.loc("解析规则与未来 5 次执行时间"), "clock.badge.checkmark", ["cron", "schedule", "crontab"]),
                ("numberBase", OmniL10n.loc("进制转换器 (2/8/10/16)"), OmniL10n.loc("二进制、八进制、十进制、十六进制与 ASCII 互转"), "number", ["hex", "binary", "octal", "decimal", "jinzhi"]),
                ("formatConvert", OmniL10n.loc("格式转换 (JSON ↔ YAML ↔ Properties)"), OmniL10n.loc("配置文件格式双向无损转换"), "doc.text.magnifyingglass", ["yaml", "json", "properties", "config", "convert"]),
                ("qrCode", OmniL10n.loc("二维码生成与识别"), OmniL10n.loc("文本/URL 转高清二维码，支持拖图离线解码"), "qrcode", ["qr", "qrcode", "erweima"]),
                ("colorLab", OmniL10n.loc("调色板与色阶生成"), OmniL10n.loc("HEX/RGB/HSL/SwiftUI 互转、9 阶明暗色阶与 WCAG 对比度"), "swatchpalette", ["color", "tailwind", "wcag", "palette", "contrast"]),
                ("textInspector", OmniL10n.loc("文本统计与命名转换"), OmniL10n.loc("字数/字节统计、camelCase/snake_case 互转、去重排序"), "textformat.abc", ["text", "word", "count", "camel", "snake", "sort"]),
                ("subnet", OmniL10n.loc("CIDR 子网计算器"), OmniL10n.loc("IPv4 网段、掩码、可用主机范围与二进制解析"), "network.badge.shield.half.filled", ["cidr", "subnet", "ip", "mask", "ziwang"]),
                ("chmod", OmniL10n.loc("Unix 权限计算器 (chmod)"), OmniL10n.loc("rwx 八进制与符号权限可视化双向换算"), "lock.doc", ["chmod", "permission", "unix", "rwx", "quanxian"]),
                ("sql", OmniL10n.loc("SQL 格式化与压缩"), OmniL10n.loc("SQL 语句智能排版缩进与单行压缩"), "cylinder.split.1x2", ["sql", "format", "minify", "query"]),
                ("mockData", OmniL10n.loc("测试假数据生成器"), OmniL10n.loc("生成含 GB 身份证与 Luhn 银行卡的批量测试数据"), "person.text.rectangle", ["mock", "faker", "test", "idcard", "phone", "bank", "qa", "jiashuju"]),
                ("jsonPath", OmniL10n.loc("JSONPath 查询提取"), OmniL10n.loc("用 $.items[*] / $..key / 过滤表达式快速抽取字段"), "curlybraces.square", ["jsonpath", "query", "filter", "extract", "json"]),
                ("certInspector", OmniL10n.loc("SSL / PEM 证书解析"), OmniL10n.loc("探测网站 HTTPS 证书有效期、SAN 域名与指纹"), "lock.shield", ["ssl", "tls", "cert", "x509", "pem", "https", "zhengshu"])
            ]
            for entry in devEntries {
                actions.append(CommandAction(
                    id: "tool.\(entry.id)",
                    title: entry.title,
                    subtitle: entry.sub,
                    category: OmniL10n.loc("独立工具"),
                    sfSymbol: entry.icon,
                    keywords: entry.kw,
                    payload: "tool:\(entry.id)"
                ))
            }
        }

        // Other Modules as Standalone Panels (deduplicating modules already covered cleanly by quick actions above)
        let deduplicatedQuickModules: Set<ModuleID> = [.dropShelf, .tunnelManager, .aiAssistant, .rightClickHelper]
        for desc in OmniModuleDescriptor.all where isEnabled(desc.id) && desc.id != .devTools && !deduplicatedQuickModules.contains(desc.id) {
            let locName = OmniL10n.moduleName(desc, lang: appLanguage)
            let locSub = OmniL10n.moduleSubtitle(desc, lang: appLanguage)
            let enName = OmniL10n.moduleName(desc, lang: .en)
            let catTitle = OmniL10n.categoryTitle(desc.category, lang: appLanguage)
            actions.append(CommandAction(
                id: "module.\(desc.id.rawValue)",
                title: locName,
                subtitle: locSub,
                category: OmniL10n.loc("工具面板", lang: appLanguage),
                sfSymbol: desc.sfSymbol,
                shortcutLabel: shortcutLabel(for: desc),
                keywords: [locName, enName, desc.name, desc.id.rawValue, catTitle],
                payload: "module:\(desc.id.rawValue)"
            ))
        }

        if isEnabled(.windowManager) {
            actions.append(CommandAction(
                id: "cmd.windowUndo",
                title: OmniL10n.loc("撤销上次窗口分屏"),
                subtitle: OmniL10n.loc("恢复窗口在最近一次分屏/吸附前的位置与尺寸"),
                category: OmniL10n.loc("窗口管理"),
                sfSymbol: "arrow.uturn.backward",
                keywords: ["window", "undo", "restore", "chexiao", "chuangkou"],
                payload: "action:windowUndo"
            ))
            for snap in WindowSnapAction.allCases {
                actions.append(CommandAction(
                    id: "snap.\(snap.rawValue)",
                    title: OmniL10n.locf("窗口：%@", "\(snap.title)"),
                    subtitle: OmniL10n.loc("调整当前活动窗口位置与尺寸"),
                    category: OmniL10n.loc("窗口管理"),
                    sfSymbol: snap.sfSymbol,
                    shortcutLabel: shortcutLabel(for: snap),
                    keywords: ["window", "snap", "rectangle", snap.rawValue, snap.title],
                    payload: "snap:\(snap.rawValue)"
                ))
            }
        }

        if isEnabled(.snippets) {
            for snippet in snippets.prefix(15) {
                actions.append(CommandAction(
                    id: "snippet.\(snippet.id.uuidString)",
                    title: OmniL10n.locf("复制片段：%@", "\(snippet.title)"),
                    subtitle: snippet.content.replacingOccurrences(of: "\n", with: " "),
                    category: OmniL10n.loc("代码片段"),
                    sfSymbol: "text.badge.star",
                    shortcutLabel: snippet.keyword,
                    keywords: [snippet.keyword, snippet.category, snippet.title],
                    payload: "snippet:\(snippet.id.uuidString)"
                ))
            }
        }

        if isEnabled(.clipboard) {
            for item in clipboardService.items.prefix(10) where item.kind != .image {
                actions.append(CommandAction(
                    id: "clip.\(item.id.uuidString)",
                    title: OmniL10n.locf("剪贴板：%@", "\(item.previewTitle)"),
                    subtitle: item.sourceApp ?? item.kind.title,
                    category: OmniL10n.loc("最近剪贴"),
                    sfSymbol: item.kind.sfSymbol,
                    keywords: [item.previewTitle, item.kind.title],
                    payload: "clip:\(item.id.uuidString)"
                ))
            }
        }

        if isEnabled(.aiAssistant) {
            let aiReadyNow = isAIReady
            actions.append(CommandAction(
                id: "cmd.aiAssistant",
                title: aiReadyNow ? OmniL10n.loc("打开 AI 智能助手", lang: appLanguage) : OmniL10n.loc("配置 AI 智能助手", lang: appLanguage),
                subtitle: OmniL10n.loc("接入 Ollama 本地模型或自带 API Key 问答、排错与总结", lang: appLanguage),
                category: OmniL10n.loc("AI 助手", lang: appLanguage),
                sfSymbol: "sparkles",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .aiAssistant),
                keywords: ["ai", "ollama", "gpt", "deepseek", "llm", "chat", "ask", "assistant"],
                payload: "module:aiAssistant"
            ))

            if aiReadyNow {
                actions.append(CommandAction(
                    id: "cmd.aiOCR",
                    title: OmniL10n.loc("截图 OCR 并发送给 AI 总结", lang: appLanguage),
                    subtitle: OmniL10n.loc("框选屏幕文本，离线 OCR 后自动由 AI 梳理重点", lang: appLanguage),
                    category: OmniL10n.loc("AI 助手", lang: appLanguage),
                    sfSymbol: "text.viewfinder",
                    keywords: ["ai", "ocr", "screenshot", "digest", "summarize"],
                    payload: "action:ocrToAI"
                ))

                actions.append(CommandAction(
                    id: "cmd.aiVision",
                    title: OmniL10n.loc("截图直接发图给多模态 AI 识图", lang: appLanguage),
                    subtitle: OmniL10n.loc("将屏幕选区截图直接传给支持视觉的模型分析架构图/报错", lang: appLanguage),
                    category: OmniL10n.loc("AI 助手", lang: appLanguage),
                    sfSymbol: "sparkle.magnifyingglass",
                    keywords: ["ai", "vision", "image", "screenshot", "multimodal"],
                    payload: "action:visionToAI"
                ))

                for tpl in aiService.customTemplates {
                    actions.append(CommandAction(
                        id: "cmd.aitpl.\(tpl.id)",
                        title: "AI: \(tpl.name)",
                        subtitle: tpl.prompt.replacingOccurrences(of: "\n", with: " "),
                        category: OmniL10n.loc("AI 模板", lang: appLanguage),
                        sfSymbol: tpl.sfSymbol,
                        keywords: ["ai", "template", "prompt", tpl.name],
                        payload: "aitpl:\(tpl.id)"
                    ))
                }
            }

            for profile in aiService.savedProfiles {
                actions.append(CommandAction(
                    id: "aiprofile.\(profile.id.uuidString)",
                    title: OmniL10n.locf("切换 AI 配置档：%@", lang: appLanguage, profile.name),
                    subtitle: "\(profile.provider.title) · \(profile.model)",
                    category: OmniL10n.loc("AI 助手", lang: appLanguage),
                    sfSymbol: "person.crop.rectangle.stack",
                    shortcutLabel: "AI",
                    keywords: ["ai", "profile", "model", profile.name, profile.model],
                    payload: "aiprofile:\(profile.id.uuidString)"
                ))
            }
        }

        actions.append(CommandAction(
            id: "cmd.sys.dark",
            title: OmniL10n.loc("切换系统深色 / 浅色模式"),
            subtitle: OmniL10n.loc("立即切换 macOS 全局外观深浅色主题"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "circle.lefthalf.filled",
            keywords: ["dark", "light", "appearance", "theme", "shense", "qianse"],
            payload: "sys:toggleDark"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.mute",
            title: OmniL10n.loc("切换系统静音"),
            subtitle: OmniL10n.loc("开启或取消 macOS 输出音量静音"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "speaker.slash.fill",
            keywords: ["mute", "sound", "volume", "audio", "jingyin"],
            payload: "sys:toggleMute"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.lock",
            title: OmniL10n.loc("锁屏 / 关闭显示器"),
            subtitle: OmniL10n.loc("立即锁定屏幕或休眠显示器 (pmset displaysleepnow)"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "lock.display",
            keywords: ["lock", "screen", "suoping", "displaysleep"],
            payload: "sys:lockScreen"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.sleep",
            title: OmniL10n.loc("立即休眠 Mac"),
            subtitle: OmniL10n.loc("弹窗确认后令整机进入睡眠状态"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "moon.zzz.fill",
            keywords: ["sleep", "xiumian", "pmset"],
            payload: "sys:sleepMac"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.finder",
            title: OmniL10n.loc("重启访达 (Finder)"),
            subtitle: OmniL10n.loc("当访达卡顿或右键扩展刷新后快速重启 Finder"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "macwindow.badge.plus",
            keywords: ["finder", "relaunch", "restart", "fangda"],
            payload: "sys:relaunchFinder"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.trash",
            title: OmniL10n.loc("清空废纸篓"),
            subtitle: OmniL10n.loc("弹窗二次确认后安全清空系统废纸篓"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "trash.fill",
            keywords: ["trash", "empty", "bin", "feizhilou"],
            payload: "sys:emptyTrash"
        ))

        for ext in installedExtensions where ext.isEnabled {
            let argSuffix = ext.manifest.argument.map { " [\($0.placeholder.isEmpty ? $0.name : $0.placeholder)]" } ?? ""
            actions.append(CommandAction(
                id: "ext.\(ext.id)",
                title: "\(t("扩展", "Ext")): \(ext.manifest.name)\(argSuffix)",
                subtitle: ext.manifest.description,
                category: t("社区扩展", "Extensions"),
                sfSymbol: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill",
                shortcutLabel: ext.manifest.trigger,
                keywords: ext.manifest.keywords + [ext.manifest.name, ext.manifest.trigger ?? ""],
                payload: "ext:\(ext.id)::"
            ))
        }

        for script in customScripts {
            actions.append(CommandAction(
                id: script.id,
                title: OmniL10n.locf("脚本：%@", "\(script.title)"),
                subtitle: script.subtitle,
                category: OmniL10n.loc("自定义脚本"),
                sfSymbol: "terminal.fill",
                keywords: script.keywords,
                payload: "script:\(script.filePath)"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.windowSwitcher",
            title: OmniL10n.loc("窗口级切换器 (AltTab)"),
            subtitle: OmniL10n.loc("跨多开应用精准检索并切换到任意独立窗口"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "rectangle.stack",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .windowSwitcher),
            keywords: ["alttab", "window", "switch", "chuangkou"],
            payload: "action:windowSwitcher"
        ))

        actions.append(CommandAction(
            id: "cmd.shortcutCheatsheet",
            title: OmniL10n.loc("当前 App 快捷键速查 (KeyClu)"),
            subtitle: OmniL10n.loc("扫描当前活动软件的全部菜单快捷键并支持检索"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "command",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .shortcutCheatsheet),
            keywords: ["keyclu", "cheatsheet", "shortcut", "menu", "kuaijiejian"],
            payload: "action:shortcutCheatsheet"
        ))

        actions.append(CommandAction(
            id: "cmd.keystrokeHUD",
            title: OmniL10n.loc("开关屏幕按键回显 HUD (KeyCastr)"),
            subtitle: OmniL10n.loc("录屏或投屏演示时实时浮现按键组合"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "keyboard.badge.eye",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .toggleKeystrokeHUD),
            keywords: ["keycastr", "keystroke", "hud", "anjin"],
            payload: "action:keystrokeHUD"
        ))

        actions.append(CommandAction(
            id: "cmd.menuBarCollapse",
            title: OmniL10n.loc("展开 / 折叠顶部菜单栏图标"),
            subtitle: OmniL10n.loc("一键切换菜单栏收纳区显示状态 (Ice / Hidden Bar)"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "menubar.rectangle",
            keywords: ["ice", "hidden", "menubar", "collapse", "caidanlan"],
            payload: "action:menuBarCollapse"
        ))

        for preset in windowWorkspaces {
            actions.append(CommandAction(
                id: "ws_\(preset.id.uuidString)",
                title: OmniL10n.locf("恢复窗口布局：%@", "\(preset.name)"),
                subtitle: OmniL10n.locf("一键还原 %@ 个应用的桌面窗口位置", "\(preset.entries.count)"),
                category: OmniL10n.loc("窗口管理"),
                sfSymbol: "macwindow.on.rectangle",
                keywords: ["workspace", "layout", preset.name],
                payload: "workspace:\(preset.id.uuidString)"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.focusMode",
            title: focusModeService.isActive ? OmniL10n.loc("退出专注模式") : OmniL10n.loc("进入专注模式"),
            subtitle: OmniL10n.loc("一键隐藏桌面图标、折叠菜单栏杂项并暂停划词翻译悬浮打扰"),
            category: OmniL10n.loc("高效专注"),
            sfSymbol: "moon.stars.fill",
            keywords: ["focus", "zen", "dnd", "desktop", "zhuanzhu"],
            payload: "action:focusMode"
        ))

        actions.append(CommandAction(
            id: "cmd.archivePeek",
            title: OmniL10n.loc("压缩包速览 (Archive Peek)"),
            subtitle: OmniL10n.loc("不解压直接预览 .zip / .tar.gz / .omnikitext 内容与单文件提取"),
            category: OmniL10n.loc("文件与归档"),
            sfSymbol: "doc.zipper",
            keywords: ["zip", "tar", "archive", "peek", "yasuo"],
            payload: "action:archivePeek"
        ))

        actions.append(CommandAction(
            id: "cmd.devEnvHub",
            title: OmniL10n.loc("开发环境中心 (Toolchain / PATH / Git)"),
            subtitle: OmniL10n.loc("一键切换 nvm/pyenv/rbenv/rustup 默认版本、PATH 体检、Git 多身份与 SSH 直连"),
            category: OmniL10n.loc("开发工具"),
            sfSymbol: "hammer.fill",
            keywords: ["dev", "env", "nvm", "pyenv", "rbenv", "rustup", "path", "git", "ssh", "kaifa"],
            payload: "action:devEnvHub"
        ))

        for pipeline in workflowPipelines {
            actions.append(CommandAction(
                id: "wf.\(pipeline.id.uuidString)",
                title: OmniL10n.locf("工作流：%@", pipeline.name),
                subtitle: pipeline.steps.map(\.title).joined(separator: " → "),
                category: OmniL10n.loc("动作串联"),
                sfSymbol: pipeline.sfSymbol,
                shortcutLabel: "WF",
                keywords: ["wf", "workflow", "pipeline", pipeline.name] + pipeline.steps.map(\.title),
                payload: "wf:\(pipeline.id.uuidString)"
            ))
        }

        for scene in automationService.scenes {
            actions.append(CommandAction(
                id: "scene.\(scene.id.uuidString)",
                title: OmniL10n.locf("场景：%@", scene.name),
                subtitle: OmniL10n.loc("一键切换工作场景、专注与菜单栏状态"),
                category: OmniL10n.loc("工作场景"),
                sfSymbol: scene.sfSymbol,
                shortcutLabel: "SC",
                keywords: ["scene", "mode", OmniL10n.loc("工作场景"), scene.name],
                payload: "scene:\(scene.id.uuidString)"
            ))
        }

        for projCmd in discoveredProjectCommands {
            actions.append(CommandAction(
                id: "proj.\(projCmd.id)",
                title: "\(projCmd.projectName): \(projCmd.title)",
                subtitle: projCmd.projectPath,
                category: OmniL10n.loc("项目命令"),
                sfSymbol: projCmd.sfSymbol,
                shortcutLabel: "RUN",
                keywords: ["proj", "project", "run", projCmd.projectName, projCmd.title],
                payload: "proj:\(projCmd.id)"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.hub",
            title: OmniL10n.loc("全部工具中心"),
            subtitle: OmniL10n.loc("平铺浏览所有模块与快捷入口"),
            category: OmniL10n.loc("系统"),
            sfSymbol: "square.grid.2x2.fill",
            keywords: ["all", "tools", "hub", "home", "dashboard"],
            payload: "action:hub"
        ))

        actions.append(CommandAction(
            id: "cmd.settings",
            title: OmniL10n.loc("OmniKit 设置"),
            subtitle: OmniL10n.loc("模块开关、菜单栏指标定制、自定义快捷键与权限中心"),
            category: OmniL10n.loc("系统"),
            sfSymbol: "gearshape.fill",
            shortcutLabel: "⌘,",
            keywords: ["settings", "preferences", "permissions", "shezhi", "theme", "hotkey"],
            payload: "action:settings"
        ))

        return actions
    }

    func shortcutLabel(for snap: WindowSnapAction) -> String? {
        switch snap {
        case .leftHalf: return hotkeyManager.activeDisplayLabel(for: .windowLeftHalf)
        case .rightHalf: return hotkeyManager.activeDisplayLabel(for: .windowRightHalf)
        case .topHalf: return hotkeyManager.activeDisplayLabel(for: .windowTopHalf)
        case .bottomHalf: return hotkeyManager.activeDisplayLabel(for: .windowBottomHalf)
        case .maximize: return hotkeyManager.activeDisplayLabel(for: .windowMaximize)
        case .center: return hotkeyManager.activeDisplayLabel(for: .windowCenter)
        default: return snap.defaultShortcutLabel
        }
    }

    func shortcutLabel(for desc: OmniModuleDescriptor) -> String? {
        switch desc.id {
        case .aiAssistant: return hotkeyManager.activeDisplayLabel(for: .aiAssistant)
        case .screenshot: return hotkeyManager.activeDisplayLabel(for: .screenshotInteractive)
        case .colorPicker: return hotkeyManager.activeDisplayLabel(for: .colorPicker)
        case .clipboard: return hotkeyManager.activeDisplayLabel(for: .clipboardPicker)
        case .dropShelf: return hotkeyManager.activeDisplayLabel(for: .dropShelf)
        case .trafficMonitor: return hotkeyManager.activeDisplayLabel(for: .trafficMonitor)
        case .packetCapture: return hotkeyManager.activeDisplayLabel(for: .packetCapture)
        case .tunnelManager: return hotkeyManager.activeDisplayLabel(for: .tunnelManager)
        case .translator: return hotkeyManager.activeDisplayLabel(for: .translateSelection)
        case .rightClickHelper: return hotkeyManager.activeDisplayLabel(for: .rightClickMenu)
        case .scratchpad: return hotkeyManager.activeDisplayLabel(for: .scratchpad)
        case .focusTimer: return hotkeyManager.activeDisplayLabel(for: .focusTimer)
        case .miniCalendar: return hotkeyManager.activeDisplayLabel(for: .miniCalendar)
        case .screenRecorder: return hotkeyManager.activeDisplayLabel(for: .screenRecorder)
        default: return desc.defaultShortcutLabel
        }
    }

    func executeCommandAction(_ action: CommandAction) {
        let payload = action.payload
        if payload.hasPrefix("copy:") {
            let value = action.instantCopyValue ?? String(payload.dropFirst("copy:".count))
            clipboardService.copyPlainText(value, toastMessage: OmniL10n.locf("已复制结果：%@", "\(value)"))
        } else if payload.hasPrefix("tool:") {
            let toolKey = String(payload.dropFirst("tool:".count))
            let input = action.initialInput
            switch toolKey {
            case "json": openStandaloneTool(.devJSON, initialInput: input)
            case "encoder": openStandaloneTool(.devEncoder, initialInput: input)
            case "jwt": openStandaloneTool(.devJWT, initialInput: input)
            case "timestamp": openStandaloneTool(.devTimestamp, initialInput: input)
            case "generator": openStandaloneTool(.devGenerator, initialInput: input)
            case "hash": openStandaloneTool(.devHash, initialInput: input)
            case "regex": openStandaloneTool(.devRegex, initialInput: input)
            case "diff": openStandaloneTool(.devDiff, initialInput: input)
            case "cron": openStandaloneTool(.devCron, initialInput: input)
            case "numberBase": openStandaloneTool(.devNumberBase, initialInput: input)
            case "formatConvert": openStandaloneTool(.devFormatConvert, initialInput: input)
            case "qrCode": openStandaloneTool(.devQRCode, initialInput: input)
            case "colorLab": openStandaloneTool(.devColorLab, initialInput: input)
            case "textInspector": openStandaloneTool(.devTextInspector, initialInput: input)
            case "subnet": openStandaloneTool(.devSubnet, initialInput: input)
            case "chmod": openStandaloneTool(.devChmod, initialInput: input)
            case "sql": openStandaloneTool(.devSQL, initialInput: input)
            case "mockData": openStandaloneTool(.devMockData, initialInput: input)
            case "jsonPath": openStandaloneTool(.devJSONPath, initialInput: input)
            case "certInspector": openStandaloneTool(.devCertInspector, initialInput: input)
            case "colorPicker": openStandaloneTool(.colorPicker, initialInput: input)
            default: break
            }
        } else if payload.hasPrefix("killport:") {
            let comps = payload.dropFirst("killport:".count).split(separator: ":", maxSplits: 2).map(String.init)
            if comps.count >= 3, let pid = Int32(comps[0]) {
                killAnyProcess(pid: pid, name: "\(comps[2]) (:\(comps[1]))", force: false)
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    await refreshPorts()
                }
            }
        } else if payload == "action:screenshot" {
            triggerScreenshot(mode: .interactive)
        } else if payload == "action:scrollingCapture" {
            triggerScrollingScreenshot()
        } else if payload == "action:screenshotDelay3" {
            triggerScreenshot(mode: .interactive, delaySeconds: 3)
        } else if payload == "action:ocr" {
            triggerScreenshot(mode: .ocrOnly)
        } else if payload == "action:colorPicker" {
            triggerColorPicker()
        } else if payload == "action:screenRuler" {
            onClosePopover?()
            onToggleScreenRuler?()
        } else if payload == "action:clipboardPicker" {
            onToggleClipboardPicker?()
        } else if payload == "action:dropShelf" {
            onToggleDropShelf?()
        } else if payload == "action:toggleKeepAwake" {
            keepAwake.toggle(preset: .hour1)
        } else if payload == "action:toggleOmniNotch" {
            enableOmniNotch.toggle()
            ToastHUDController.shared.show(
                message: enableOmniNotch ? OmniL10n.loc("已开启 OmniNotch 灵动岛") : OmniL10n.loc("已关闭 OmniNotch 灵动岛"),
                symbol: "sparkles.rectangle.stack",
                accent: .accentColor
            )
        } else if payload == "action:togglePacketCapture" {
            packetCaptureService.toggle()
        } else if payload == "action:copyProxyEnv" {
            clipboardService.copyPlainText(packetCaptureService.terminalExportCommand, toastMessage: OmniL10n.loc("已复制终端代理变量"))
        } else if payload == "action:translateSelection" {
            onTriggerTranslateSelection?()
        } else if payload == "action:screenshotTranslate" {
            triggerScreenshot(mode: .ocrTranslate)
        } else if payload == "action:regionWatchTranslate" {
            if regionWatchTranslateService.isActive {
                regionWatchTranslateService.stop()
            } else {
                triggerRegionWatchTranslate()
            }
        } else if payload == "action:inPlaceTranslate" {
            triggerInPlaceTranslation()
        } else if payload == "action:rightClickMenu" {
            onTriggerRightClickMenu?()
        } else if payload.hasPrefix("openapp:") {
            let path = String(payload.dropFirst("openapp:".count))
            let url = URL(fileURLWithPath: path)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        } else if payload.hasPrefix("openfile:") {
            let path = String(payload.dropFirst("openfile:".count))
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else if payload.hasPrefix("revealfile:") {
            let path = String(payload.dropFirst("revealfile:".count))
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else if payload.hasPrefix("action:startFocus:") {
            let minsStr = String(payload.dropFirst("action:startFocus:".count))
            let mins = Int(minsStr) ?? 25
            focusTimerService.startCountdown(minutes: mins)
            openStandaloneTool(.focusTimer)
        } else if payload == "action:tunnelManager" {
            openStandaloneTool(.tunnelManager)
        } else if payload == "action:focusMode" {
            toggleFocusMode()
        } else if payload == "action:archivePeek" {
            requestedDropShelfTab = 1
            openStandaloneTool(.archivePeek)
        } else if payload == "action:devEnvHub" {
            requestedLocalServicesSection = 3
            openWorkspace(destination: .module(.localServices))
        } else if payload.hasPrefix("wf:") {
            let raw = String(payload.dropFirst("wf:".count))
            if let uuid = UUID(uuidString: raw),
               let pipeline = workflowPipelines.first(where: { $0.id == uuid }) {
                runWorkflowPipeline(pipeline)
            }
        } else if payload.hasPrefix("scene:") {
            let raw = String(payload.dropFirst("scene:".count))
            if let uuid = UUID(uuidString: raw),
               let scene = automationService.scenes.first(where: { $0.id == uuid }) {
                activateWorkspaceScene(scene)
            }
        } else if payload.hasPrefix("proj:") {
            let raw = String(payload.dropFirst("proj:".count))
            if let cmd = discoveredProjectCommands.first(where: { $0.id == raw }) {
                runProjectCommandInTerminal(cmd)
            }
        } else if payload == "action:hub" {
            openWorkspace(destination: .dashboard)
        } else if payload == "sys:toggleDark" {
            runAppleScriptAsync("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode", toast: OmniL10n.loc("已切换系统深浅色模式"), symbol: "circle.lefthalf.filled")
        } else if payload == "sys:toggleMute" {
            runAppleScriptAsync("set curMute to output muted of (get volume settings)\nset volume output muted (not curMute)", toast: OmniL10n.loc("已切换系统静音状态"), symbol: "speaker.slash.fill")
        } else if payload == "sys:lockScreen" {
            runProcessAsync(executable: "/usr/bin/pmset", arguments: ["displaysleepnow"])
        } else if payload == "sys:sleepMac" {
            confirmSystemAction(title: OmniL10n.loc("确认休眠 Mac？"), message: OmniL10n.loc("当前运行的连接与任务可能会暂停。")) { [weak self] in
                self?.runProcessAsync(executable: "/usr/bin/pmset", arguments: ["sleepnow"])
            }
        } else if payload == "sys:relaunchFinder" {
            runProcessAsync(executable: "/usr/bin/killall", arguments: ["Finder"], toast: OmniL10n.loc("正在重启访达 (Finder)…"), symbol: "arrow.clockwise")
        } else if payload == "sys:emptyTrash" {
            confirmSystemAction(title: OmniL10n.loc("确认清空废纸篓？"), message: OmniL10n.loc("清空后文件将无法直接从废纸篓恢复。")) { [weak self] in
                self?.runAppleScriptAsync("tell application \"Finder\" to empty trash", toast: OmniL10n.loc("正在清空废纸篓…"), symbol: "trash.fill")
            }
        } else if payload.hasPrefix("ai:") {
            let rest = String(payload.dropFirst("ai:".count))
            let parts = rest.components(separatedBy: "::")
            let actionKind = AIQuickActionKind(rawValue: parts.first ?? "ask") ?? .ask
            let promptText = parts.count > 1 ? parts.dropFirst().joined(separator: "::") : ""
            openAIAssistant(action: actionKind, initialInput: promptText, autoRun: !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else if payload == "action:ocrToAI" {
            triggerOCRToAI()
        } else if payload == "action:visionToAI" {
            triggerVisionToAI()
        } else if payload.hasPrefix("aiprofile:") {
            let raw = String(payload.dropFirst("aiprofile:".count))
            if let uuid = UUID(uuidString: raw),
               let profile = aiService.savedProfiles.first(where: { $0.id == uuid }) {
                aiService.activateSavedProfile(profile)
            }
        } else if payload.hasPrefix("aitpl:") {
            let tplID = String(payload.dropFirst("aitpl:".count))
            if let tpl = aiService.customTemplates.first(where: { $0.id == tplID }) {
                let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let rendered = tpl.render(input: clip, clipboard: clip)
                openAIAssistant(action: tpl.action, initialInput: rendered, autoRun: !rendered.isEmpty)
            }
        } else if payload == "action:settings" {
            openSettings(tab: 0)
        } else if payload.hasPrefix("module:") {
            let raw = String(payload.dropFirst("module:".count))
            if let moduleId = ModuleID(rawValue: raw) {
                if moduleId == .aiAssistant, let initInput = action.initialInput, !initInput.isEmpty {
                    openAIAssistant(action: .explainError, initialInput: initInput, autoRun: true, openSetup: !isAIReady)
                } else {
                    openWorkspace(destination: .module(moduleId))
                }
            }
        } else if payload == "action:windowUndo" {
            triggerWindowUndo()
        } else if payload.hasPrefix("snap:") {
            let raw = String(payload.dropFirst("snap:".count))
            if let snap = WindowSnapAction(rawValue: raw) {
                triggerWindowSnap(snap)
            }
        } else if payload.hasPrefix("snippet:") {
            let raw = String(payload.dropFirst("snippet:".count))
            if let uuid = UUID(uuidString: raw), let item = snippets.first(where: { $0.id == uuid }) {
                clipboardService.copyPlainText(item.content, toastMessage: OmniL10n.locf("已复制片段「%@」", "\(item.title)"))
            }
        } else if payload.hasPrefix("ext:") {
            let rest = String(payload.dropFirst("ext:".count))
            let parts = rest.components(separatedBy: "::")
            let extID = parts.first ?? rest
            let arg = parts.count > 1 ? parts.dropFirst().joined(separator: "::") : ""
            runExtension(id: extID, argument: arg)
        } else if payload.hasPrefix("script:") {
            let path = String(payload.dropFirst("script:".count))
            runCustomScript(path: path)
        } else if payload == "action:windowSwitcher" {
            onClosePopover?()
            onToggleWindowSwitcher?()
        } else if payload == "action:shortcutCheatsheet" {
            onClosePopover?()
            onToggleShortcutCheatsheet?()
        } else if payload == "action:keystrokeHUD" {
            onToggleKeystrokeHUD?()
        } else if payload == "action:menuBarCollapse" {
            onToggleMenuBarCollapse?()
        } else if payload.hasPrefix("workspace:") {
            let raw = String(payload.dropFirst("workspace:".count))
            if let uuid = UUID(uuidString: raw), let preset = windowWorkspaces.first(where: { $0.id == uuid }) {
                applyWindowWorkspace(preset)
            }
        } else if payload.hasPrefix("clip:") {
            let raw = String(payload.dropFirst("clip:".count))
            if let uuid = UUID(uuidString: raw), let item = clipboardService.items.first(where: { $0.id == uuid }) {
                clipboardService.copyToPasteboard(item, autoPaste: true, targetApp: windowManager.lastExternalApplication)
            }
        }
    }


    private func confirmSystemAction(title: String, message: String, onConfirm: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: OmniL10n.loc("确认执行"))
        alert.addButton(withTitle: OmniL10n.loc("取消"))
        if alert.runModal() == .alertFirstButtonReturn {
            onConfirm()
        }
    }

    private func runProcessAsync(executable: String, arguments: [String], toast: String? = nil, symbol: String = "terminal") {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 else { return }
                if let toast {
                    Task { @MainActor in
                        ToastHUDController.shared.show(message: toast, symbol: symbol, accent: .accentColor)
                    }
                }
            } catch {
                // ignore launch failure without crashing
            }
        }
    }

    private func runAppleScriptAsync(_ script: String, toast: String, symbol: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 else { return }
                Task { @MainActor in
                    ToastHUDController.shared.show(message: toast, symbol: symbol, accent: .accentColor)
                }
            } catch {
                // ignore launch failure without crashing
            }
        }
    }
}
