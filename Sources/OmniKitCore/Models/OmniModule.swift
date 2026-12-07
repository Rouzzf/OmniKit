import Foundation

public enum ModuleCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case monitor
    case visual
    case productivity
    case developer
    case files

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .monitor: return "系统与清理"
        case .visual: return "视觉与截图"
        case .productivity: return "效率增强"
        case .developer: return "开发与网络"
        case .files: return "文件与应用"
        }
    }
}

public enum SystemPermission: String, Codable, Sendable, Hashable, CaseIterable {
    case screenRecording
    case accessibility
    case calendar
    case microphone

    public var title: String {
        switch self {
        case .screenRecording: return "屏幕录制"
        case .accessibility: return "辅助功能"
        case .calendar: return "系统日历"
        case .microphone: return "麦克风"
        }
    }

    public var reason: String {
        switch self {
        case .screenRecording: return "用于高清截图、区域录屏、OCR 文字识别与桌面贴图"
        case .accessibility: return "用于窗口分屏吸附、剪贴板自动粘贴与文本缩写展开"
        case .calendar: return "用于极简日历同步日程与线上会议一键入会提醒"
        case .microphone: return "用于录屏时录制麦克风解说人声；未授权不影响无声录屏"
        }
    }
}

public enum ModuleID: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case systemMonitor
    case trafficMonitor
    case systemCleaner
    case keepAwake
    case screenshot
    case colorPicker
    case clipboard
    case windowManager
    case packetCapture
    case portManager
    case hostsManager
    case devTools
    case tunnelManager
    case dropShelf
    case imageOptimizer
    case snippets
    case appUninstaller
    case translator
    case rightClickHelper
    case focusTimer
    case scratchpad
    case appUpdater
    case apiClient
    case pdfTools
    case batchRename
    case lanShare
    case localServices
    case screenRecorder
    case inputPeripherals
    case usbInspector
    case diskLens
    case privacyGuard
    case miniCalendar
    case aiAssistant

    public var id: String { rawValue }
}

public struct OmniModuleDescriptor: Identifiable, Sendable, Hashable {
    public let id: ModuleID
    public let name: String
    public let subtitle: String
    public let category: ModuleCategory
    public let sfSymbol: String
    public let accentHex: String
    public let defaultShortcutLabel: String?
    public let requiredPermissions: [SystemPermission]
    public let defaultEnabled: Bool

    public init(
        id: ModuleID,
        name: String,
        subtitle: String,
        category: ModuleCategory,
        sfSymbol: String,
        accentHex: String,
        defaultShortcutLabel: String? = nil,
        requiredPermissions: [SystemPermission] = [],
        defaultEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.category = category
        self.sfSymbol = sfSymbol
        self.accentHex = accentHex
        self.defaultShortcutLabel = defaultShortcutLabel
        self.requiredPermissions = requiredPermissions
        self.defaultEnabled = defaultEnabled
    }

    public static let all: [OmniModuleDescriptor] = [
        OmniModuleDescriptor(
            id: .systemMonitor,
            name: "系统监控",
            subtitle: "CPU、内存、网速、磁盘与电池实时遥测",
            category: .monitor,
            sfSymbol: "gauge.with.dots.needle.67percent",
            accentHex: "#0A84FF"
        ),
        OmniModuleDescriptor(
            id: .trafficMonitor,
            name: "流量监控",
            subtitle: "网卡实时上下行、峰值统计、进程流量排行与 TCP 连接",
            category: .monitor,
            sfSymbol: "waveform.path.ecg.rectangle",
            accentHex: "#34C759",
            defaultShortcutLabel: "⇧⌘N"
        ),
        OmniModuleDescriptor(
            id: .systemCleaner,
            name: "系统缓存清理",
            subtitle: "一键扫描清理 Xcode/Homebrew/npm/用户缓存与废纸篓",
            category: .monitor,
            sfSymbol: "paintbrush.pointed.fill",
            accentHex: "#30D158"
        ),
        OmniModuleDescriptor(
            id: .keepAwake,
            name: "防休眠咖啡",
            subtitle: "阻止系统与显示器自动休眠，支持定时倒计时",
            category: .monitor,
            sfSymbol: "cup.and.saucer.fill",
            accentHex: "#FF9F0A"
        ),
        OmniModuleDescriptor(
            id: .screenshot,
            name: "截图贴图 & OCR",
            subtitle: "冻结屏幕选区、标注、可拖拽桌面贴图与中英文字识别",
            category: .visual,
            sfSymbol: "camera.viewfinder",
            accentHex: "#FF375F",
            defaultShortcutLabel: "⇧⌘A",
            requiredPermissions: [.screenRecording]
        ),
        OmniModuleDescriptor(
            id: .colorPicker,
            name: "屏幕取色器",
            subtitle: "像素级取色、HEX/RGB/HSL/SwiftUI 复制与对比度检测",
            category: .visual,
            sfSymbol: "eyedropper.halffull",
            accentHex: "#AF52DE",
            defaultShortcutLabel: "⇧⌘P"
        ),
        OmniModuleDescriptor(
            id: .clipboard,
            name: "剪贴板历史",
            subtitle: "智能去重、隐私过滤、快速检索与置顶固定",
            category: .productivity,
            sfSymbol: "clipboard",
            accentHex: "#30D158",
            defaultShortcutLabel: "⇧⌘V",
            requiredPermissions: [.accessibility]
        ),
        OmniModuleDescriptor(
            id: .windowManager,
            name: "窗口分屏管理",
            subtitle: "左/右/三分屏、四象限、居中与跨屏迁移",
            category: .productivity,
            sfSymbol: "macwindow.on.rectangle",
            accentHex: "#5E5CE6",
            defaultShortcutLabel: "⌃⌥←→",
            requiredPermissions: [.accessibility]
        ),
        OmniModuleDescriptor(
            id: .packetCapture,
            name: "简易抓包",
            subtitle: "本地 HTTP/HTTPS 代理抓包、JSON 格式化、重放与 cURL 导出",
            category: .developer,
            sfSymbol: "dot.radiowaves.left.and.right",
            accentHex: "#FF6B35",
            defaultShortcutLabel: "⇧⌘X"
        ),
        OmniModuleDescriptor(
            id: .portManager,
            name: "端口进程管理",
            subtitle: "扫描 TCP 监听端口、快速预览与一键终止进程",
            category: .developer,
            sfSymbol: "network",
            accentHex: "#64D2FF"
        ),
        OmniModuleDescriptor(
            id: .hostsManager,
            name: "Hosts 配置切换",
            subtitle: "多环境分组管理、实时合成预览与系统同步",
            category: .developer,
            sfSymbol: "doc.text.fill",
            accentHex: "#BF5AF2"
        ),
        OmniModuleDescriptor(
            id: .devTools,
            name: "开发者小工具",
            subtitle: "JSON/Base64/JWT/时间戳/UUID/Hash/正则/Diff/Cron 独立弹出",
            category: .developer,
            sfSymbol: "wrench.and.screwdriver.fill",
            accentHex: "#00C7BE"
        ),
        OmniModuleDescriptor(
            id: .tunnelManager,
            name: "内网穿透 & SSH 隧道",
            subtitle: "SSH 反向穿透 (-R) / 本地映射 (-L) / SOCKS5 与 Cloudflare HTTPS",
            category: .developer,
            sfSymbol: "point.3.filled.connected.trianglepath.dotted",
            accentHex: "#06B6D4",
            defaultShortcutLabel: "⇧⌘T"
        ),
        OmniModuleDescriptor(
            id: .translator,
            name: "划词 / 悬停翻译",
            subtitle: "全局 ⌥D 划词、悬停取词、系统词典离线释义与 OCR 联动",
            category: .productivity,
            sfSymbol: "character.book.closed.fill",
            accentHex: "#6366F1",
            defaultShortcutLabel: "⌥D",
            requiredPermissions: [.accessibility]
        ),
        OmniModuleDescriptor(
            id: .appUninstaller,
            name: "软件彻底卸载",
            subtitle: "扫描应用及残留缓存/配置/容器文件，安全移至废纸篓",
            category: .files,
            sfSymbol: "trash.square.fill",
            accentHex: "#FF453A"
        ),
        OmniModuleDescriptor(
            id: .rightClickHelper,
            name: "访达右键助手",
            subtitle: "原生访达快速操作安装与 ⌥R 光标超级菜单（新建文件/终端/IDE）",
            category: .files,
            sfSymbol: "cursorarrow.click.2",
            accentHex: "#F59E0B",
            defaultShortcutLabel: "⌥R"
        ),
        OmniModuleDescriptor(
            id: .dropShelf,
            name: "文件拖拽中转站",
            subtitle: "跨应用临时暂存文件、拖拽传出与路径复制",
            category: .files,
            sfSymbol: "tray.and.arrow.down.fill",
            accentHex: "#FF6482",
            defaultShortcutLabel: "⇧⌘D"
        ),
        OmniModuleDescriptor(
            id: .imageOptimizer,
            name: "图片压缩与转换",
            subtitle: "批量调整尺寸、质量压缩及 JPEG/PNG/HEIC 转换",
            category: .files,
            sfSymbol: "photo.stack.fill",
            accentHex: "#32ADE6"
        ),
        OmniModuleDescriptor(
            id: .snippets,
            name: "常用代码片段",
            subtitle: "高频 Git/Docker/Shell 命令模板检索与一键复制",
            category: .files,
            sfSymbol: "text.badge.star",
            accentHex: "#FFD60A"
        ),
        OmniModuleDescriptor(
            id: .focusTimer,
            name: "番茄专注 & 计时器",
            subtitle: "番茄钟/深度工作/正计时计圈、状态栏实时倒计时与防休眠联动",
            category: .productivity,
            sfSymbol: "timer",
            accentHex: "#F43F5E",
            defaultShortcutLabel: "⌥F"
        ),
        OmniModuleDescriptor(
            id: .scratchpad,
            name: "悬浮灵感便签",
            subtitle: "Tot 风格多色标签便签、Markdown 预览与行内表达式实时计算",
            category: .productivity,
            sfSymbol: "note.text",
            accentHex: "#F59E0B",
            defaultShortcutLabel: "⌥N"
        ),
        OmniModuleDescriptor(
            id: .appUpdater,
            name: "应用与 Brew 更新",
            subtitle: "一键扫描 Homebrew Formula/Cask 与本机 Sparkle 应用新版更新",
            category: .monitor,
            sfSymbol: "arrow.down.app.fill",
            accentHex: "#10B981"
        ),
        OmniModuleDescriptor(
            id: .apiClient,
            name: "API 请求调试器",
            subtitle: "支持导入 cURL、编辑 Headers/Body 重放与多语言请求代码生成",
            category: .developer,
            sfSymbol: "paperplane.circle.fill",
            accentHex: "#3B82F6"
        ),
        OmniModuleDescriptor(
            id: .localServices,
            name: "本地服务管理",
            subtitle: "统一查看并一键启停 Homebrew Services 与 Docker / OrbStack 容器",
            category: .developer,
            sfSymbol: "server.rack",
            accentHex: "#10B981"
        ),
        OmniModuleDescriptor(
            id: .pdfTools,
            name: "PDF 工具箱",
            subtitle: "零依赖原生合并 PDF、按页码拆分提取、图片与 PDF 双向互转",
            category: .files,
            sfSymbol: "doc.richtext.fill",
            accentHex: "#EF4444"
        ),
        OmniModuleDescriptor(
            id: .batchRename,
            name: "文件批量重命名",
            subtitle: "正则替换、递增编号、前后缀、命名风格转换与安全防冲突撤销",
            category: .files,
            sfSymbol: "pencil.and.list.clipboard",
            accentHex: "#8B5CF6"
        ),
        OmniModuleDescriptor(
            id: .lanShare,
            name: "局域网扫码快传",
            subtitle: "内网生成二维码网页，手机免装 App 扫码双向互传文件与文字",
            category: .files,
            sfSymbol: "qrcode.viewfinder",
            accentHex: "#06B6D4"
        ),
        OmniModuleDescriptor(
            id: .screenRecorder,
            name: "区域录屏转 GIF/MP4",
            subtitle: "框选区域或全屏录制、按键回显 HUD，一键导出动图/视频并复制",
            category: .visual,
            sfSymbol: "record.circle.fill",
            accentHex: "#EF4444",
            defaultShortcutLabel: "⇧⌘G",
            requiredPermissions: [.screenRecording]
        ),
        OmniModuleDescriptor(
            id: .inputPeripherals,
            name: "输入法 / 鼠标 / 缩写展开",
            subtitle: "按应用自动切输入法、外接鼠标独立滚轮方向与全局文本缩写展开",
            category: .productivity,
            sfSymbol: "keyboard.badge.ellipsis",
            accentHex: "#6366F1",
            requiredPermissions: [.accessibility]
        ),
        OmniModuleDescriptor(
            id: .usbInspector,
            name: "USB / 雷电线缆检测",
            subtitle: "识别 Type-C 线缆协商速率 (480M/5G/10G/40G) 与 PD 充电功率",
            category: .monitor,
            sfSymbol: "cable.connector",
            accentHex: "#06B6D4"
        ),
        OmniModuleDescriptor(
            id: .diskLens,
            name: "磁盘空间透视分析",
            subtitle: "大文件夹/大文件占比柱状透视下钻，快速定位磁盘占用元凶",
            category: .files,
            sfSymbol: "chart.pie.fill",
            accentHex: "#F59E0B"
        ),
        OmniModuleDescriptor(
            id: .privacyGuard,
            name: "摄像头/麦克风隐私卫士",
            subtitle: "实时监控系统麦克风与摄像头激活状态，后台偷开即时弹窗告警",
            category: .monitor,
            sfSymbol: "eye.trianglebadge.exclamationmark",
            accentHex: "#EC4899"
        ),
        OmniModuleDescriptor(
            id: .miniCalendar,
            name: "极简日历 & 会议提醒",
            subtitle: "月历周数速览、系统日程同步与 Zoom / 腾讯会议 / 飞书一键入会",
            category: .productivity,
            sfSymbol: "calendar",
            accentHex: "#F43F5E"
        ),
        OmniModuleDescriptor(
            id: .aiAssistant,
            name: "AI 智能助手",
            subtitle: "接入本机 Ollama / LM Studio 或自带 API Key 处理问答、报错、代码与 OCR 总结",
            category: .productivity,
            sfSymbol: "sparkles",
            accentHex: "#A855F7",
            defaultShortcutLabel: "⇧⌘I"
        )
    ]

    public static func descriptor(for id: ModuleID) -> OmniModuleDescriptor {
        all.first { $0.id == id }!
    }
}

public enum PopoverTileID: String, CaseIterable, Codable, Sendable, Identifiable {
    case screenshot
    case screenshotOCR
    case screenshotTranslate
    case translateSelection
    case tunnelManager
    case rightClickMenu
    case colorPicker
    case clipboard
    case devJSON
    case devTimestamp
    case portManager
    case packetCapture
    case trafficMonitor
    case appUninstaller
    case systemCleaner
    case dropShelf
    case focusTimer
    case scratchpad
    case appUpdater
    case screenRuler
    case apiClient
    case pdfTools
    case batchRename
    case lanShare
    case localServices
    case screenRecorder
    case windowSwitcher
    case shortcutCheatsheet
    case inputPeripherals
    case usbInspector
    case diskLens
    case miniCalendar
    case aiAssistant
    case scrollingCapture
    case regionWatchTranslate

    public var id: String { rawValue }

    public static let defaultEight: [PopoverTileID] = [
        .screenshot, .screenshotTranslate, .translateSelection, .clipboard,
        .tunnelManager, .rightClickMenu, .portManager, .packetCapture
    ]

    public var title: String {
        switch self {
        case .screenshot: return "区域截图"
        case .screenshotOCR: return "截图 OCR"
        case .screenshotTranslate: return "截图直译"
        case .translateSelection: return "划词翻译"
        case .tunnelManager: return "内网穿透"
        case .rightClickMenu: return "访达右键"
        case .colorPicker: return "屏幕取色"
        case .clipboard: return "剪贴板"
        case .devJSON: return "JSON 工具"
        case .devTimestamp: return "时间戳"
        case .portManager: return "端口管理"
        case .packetCapture: return "简易抓包"
        case .trafficMonitor: return "流量监控"
        case .appUninstaller: return "彻底卸载"
        case .systemCleaner: return "深度清理"
        case .dropShelf: return "文件中转"
        case .focusTimer: return "番茄专注"
        case .scratchpad: return "灵感便签"
        case .appUpdater: return "应用更新"
        case .screenRuler: return "像素标尺"
        case .apiClient: return "API 调试"
        case .pdfTools: return "PDF 工具"
        case .batchRename: return "批量改名"
        case .lanShare: return "扫码快传"
        case .localServices: return "本地服务"
        case .screenRecorder: return "区域录屏"
        case .windowSwitcher: return "窗口切换"
        case .shortcutCheatsheet: return "快捷键图"
        case .inputPeripherals: return "输入增强"
        case .usbInspector: return "线缆检测"
        case .diskLens: return "磁盘透视"
        case .miniCalendar: return "极简日历"
        case .aiAssistant: return "AI 助手"
        case .scrollingCapture: return "长截图"
        case .regionWatchTranslate: return "区域字幕"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .screenshot: return "camera.viewfinder"
        case .screenshotOCR: return "text.viewfinder"
        case .screenshotTranslate: return "character.bubble.fill"
        case .translateSelection: return "character.book.closed.fill"
        case .tunnelManager: return "point.3.filled.connected.trianglepath.dotted"
        case .rightClickMenu: return "cursorarrow.click.2"
        case .colorPicker: return "eyedropper.halffull"
        case .clipboard: return "clipboard"
        case .devJSON: return "curlybraces"
        case .devTimestamp: return "clock.arrow.2.circlepath"
        case .portManager: return "network"
        case .packetCapture: return "dot.radiowaves.left.and.right"
        case .trafficMonitor: return "waveform.path.ecg.rectangle"
        case .appUninstaller: return "trash.square.fill"
        case .systemCleaner: return "paintbrush.pointed.fill"
        case .dropShelf: return "tray.and.arrow.down.fill"
        case .focusTimer: return "timer"
        case .scratchpad: return "note.text"
        case .appUpdater: return "arrow.down.app.fill"
        case .screenRuler: return "ruler"
        case .apiClient: return "paperplane.circle.fill"
        case .pdfTools: return "doc.richtext.fill"
        case .batchRename: return "pencil.and.list.clipboard"
        case .lanShare: return "qrcode.viewfinder"
        case .localServices: return "server.rack"
        case .screenRecorder: return "record.circle.fill"
        case .windowSwitcher: return "rectangle.stack"
        case .shortcutCheatsheet: return "command"
        case .inputPeripherals: return "keyboard.badge.ellipsis"
        case .usbInspector: return "cable.connector"
        case .diskLens: return "chart.pie.fill"
        case .miniCalendar: return "calendar"
        case .aiAssistant: return "sparkles"
        case .scrollingCapture: return "rectangle.expand.vertical"
        case .regionWatchTranslate: return "captions.bubble"
        }
    }

    public var accentHex: String {
        switch self {
        case .screenshot: return "#FF375F"
        case .screenshotOCR: return "#0A84FF"
        case .screenshotTranslate: return "#6366F1"
        case .translateSelection: return "#6366F1"
        case .tunnelManager: return "#06B6D4"
        case .rightClickMenu: return "#F59E0B"
        case .colorPicker: return "#AF52DE"
        case .clipboard: return "#30D158"
        case .devJSON, .devTimestamp: return "#00C7BE"
        case .portManager: return "#64D2FF"
        case .packetCapture: return "#FF6B35"
        case .trafficMonitor: return "#34C759"
        case .appUninstaller: return "#FF453A"
        case .systemCleaner: return "#30D158"
        case .dropShelf: return "#FF6482"
        case .focusTimer: return "#F43F5E"
        case .scratchpad: return "#F59E0B"
        case .appUpdater: return "#10B981"
        case .screenRuler: return "#06B6D4"
        case .apiClient: return "#3B82F6"
        case .pdfTools: return "#EF4444"
        case .batchRename: return "#8B5CF6"
        case .lanShare: return "#06B6D4"
        case .localServices: return "#10B981"
        case .screenRecorder: return "#EF4444"
        case .windowSwitcher: return "#5E5CE6"
        case .shortcutCheatsheet: return "#3B82F6"
        case .inputPeripherals: return "#6366F1"
        case .usbInspector: return "#06B6D4"
        case .diskLens: return "#F59E0B"
        case .miniCalendar: return "#F43F5E"
        case .aiAssistant: return "#A855F7"
        case .scrollingCapture: return "#EC4899"
        case .regionWatchTranslate: return "#6366F1"
        }
    }

    public var requiredModule: ModuleID {
        switch self {
        case .screenshot, .screenshotOCR, .scrollingCapture: return .screenshot
        case .screenshotTranslate, .translateSelection, .regionWatchTranslate: return .translator
        case .tunnelManager: return .tunnelManager
        case .rightClickMenu: return .rightClickHelper
        case .colorPicker: return .colorPicker
        case .clipboard: return .clipboard
        case .devJSON, .devTimestamp: return .devTools
        case .portManager: return .portManager
        case .packetCapture: return .packetCapture
        case .trafficMonitor: return .trafficMonitor
        case .appUninstaller: return .appUninstaller
        case .systemCleaner: return .systemCleaner
        case .dropShelf: return .dropShelf
        case .focusTimer: return .focusTimer
        case .scratchpad: return .scratchpad
        case .appUpdater: return .appUpdater
        case .screenRuler: return .screenshot
        case .apiClient: return .apiClient
        case .pdfTools: return .pdfTools
        case .batchRename: return .batchRename
        case .lanShare: return .lanShare
        case .localServices: return .localServices
        case .screenRecorder: return .screenRecorder
        case .windowSwitcher: return .windowManager
        case .shortcutCheatsheet: return .windowManager
        case .inputPeripherals: return .inputPeripherals
        case .usbInspector: return .usbInspector
        case .diskLens: return .diskLens
        case .miniCalendar: return .miniCalendar
        case .aiAssistant: return .aiAssistant
        }
    }
}

public struct CommandAction: Identifiable, Hashable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let category: String
    public let sfSymbol: String
    public let shortcutLabel: String?
    public let keywords: [String]
    public let payload: String
    public let initialInput: String?
    public let instantCopyValue: String?
    public let previewTitle: String?
    public let previewContent: String?
    public let previewLanguage: String?
    public let secondaryToolPayload: String?
    public let filePath: String?

    public init(
        id: String,
        title: String,
        subtitle: String,
        category: String,
        sfSymbol: String,
        shortcutLabel: String? = nil,
        keywords: [String] = [],
        payload: String,
        initialInput: String? = nil,
        instantCopyValue: String? = nil,
        previewTitle: String? = nil,
        previewContent: String? = nil,
        previewLanguage: String? = nil,
        secondaryToolPayload: String? = nil,
        filePath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.sfSymbol = sfSymbol
        self.shortcutLabel = shortcutLabel
        self.keywords = keywords
        self.payload = payload
        self.initialInput = initialInput
        self.instantCopyValue = instantCopyValue
        self.previewTitle = previewTitle
        self.previewContent = previewContent
        self.previewLanguage = previewLanguage
        self.secondaryToolPayload = secondaryToolPayload
        self.filePath = filePath
    }
}
