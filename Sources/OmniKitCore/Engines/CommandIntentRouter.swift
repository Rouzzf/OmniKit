import Foundation

public struct IntentRouteMatch: Sendable, Equatable {
    public let actionID: String
    public let score: Int
    public let reason: String

    public init(actionID: String, score: Int, reason: String) {
        self.actionID = actionID
        self.score = score
        self.reason = reason
    }
}

/// Zero-latency natural-language intent matcher and contextual action recommender for Command Palette.
public enum CommandIntentRouter {
    private struct IntentRule {
        let actionID: String
        let phrases: [String]
        let reason: String
    }

    private static var rules: [IntentRule] { [
        IntentRule(
            actionID: "cmd.screenshotTranslate",
            phrases: ["截图翻译", "图片翻译", "翻译图片", "translate screenshot", "screenshot translate"],
            reason: OmniL10n.loc("自然语言：截图翻译")
        ),
        IntentRule(
            actionID: "cmd.ocr",
            phrases: ["图片转文字", "截图识字", "提取文字", "ocr", "extract text", "recognize text"],
            reason: OmniL10n.loc("自然语言：图片识字")
        ),
        IntentRule(
            actionID: "cmd.scrollingCapture",
            phrases: ["截长图", "长截图", "滚动截图", "scrolling screenshot", "long capture"],
            reason: OmniL10n.loc("自然语言：滚动长截图")
        ),
        IntentRule(
            actionID: "cmd.inPlaceTranslate",
            phrases: ["输入框翻译", "就地翻译", "原位翻译", "in-place translate", "translate input"],
            reason: OmniL10n.loc("自然语言：输入框就地翻译")
        ),
        IntentRule(
            actionID: "cmd.translateSelection",
            phrases: ["翻译这段话", "翻成英文", "翻成中文", "翻译选中", "翻译剪贴板", "translate clipboard", "translate to english", "translate selection"],
            reason: OmniL10n.loc("自然语言：划词 / 剪贴板翻译")
        ),
        IntentRule(
            actionID: "cmd.focusMode",
            phrases: ["专注模式", "隐藏桌面", "沉浸工作", "focus mode", "hide desktop"],
            reason: OmniL10n.loc("自然语言：切换专注模式")
        ),
        IntentRule(
            actionID: "cmd.keepAwakeToggle",
            phrases: ["保持唤醒", "防止休眠", "别睡眠", "不锁屏", "keep awake", "prevent sleep", "caffeine"],
            reason: OmniL10n.loc("自然语言：保持 Mac 唤醒")
        ),
        IntentRule(
            actionID: "cmd.archivePeek",
            phrases: ["看压缩包", "预览压缩包", "解压预览", "压缩包速览", "archive peek", "inspect zip", "peek archive"],
            reason: OmniL10n.loc("自然语言：压缩包速览")
        ),
        IntentRule(
            actionID: "cmd.devEnvHub",
            phrases: ["开发环境", "切换node", "切换python", "git身份", "环境管理", "dev environment", "switch node", "path health"],
            reason: OmniL10n.loc("自然语言：开发环境管理")
        ),
        IntentRule(
            actionID: "module.systemCleaner",
            phrases: ["清理缓存", "清理垃圾", "释放空间", "清xcode", "clean cache", "free space", "system cleaner"],
            reason: OmniL10n.loc("自然语言：清理系统与开发缓存")
        ),
        IntentRule(
            actionID: "module.screenRecorder",
            phrases: ["录屏", "录制屏幕", "录gif", "record screen", "screen record", "record gif"],
            reason: OmniL10n.loc("自然语言：屏幕与 GIF 录制")
        ),
        IntentRule(
            actionID: "module.portManager",
            phrases: ["查端口", "检查端口", "杀端口", "占用端口", "check port", "kill port"],
            reason: OmniL10n.loc("自然语言：端口检查")
        ),
        IntentRule(
            actionID: "cmd.sys.dark",
            phrases: ["切换深色", "深色模式", "浅色模式", "暗黑模式", "dark mode", "light mode", "toggle theme"],
            reason: OmniL10n.loc("自然语言：切换深浅色外观")
        ),
        IntentRule(
            actionID: "cmd.clipboardPicker",
            phrases: ["剪贴板历史", "复制记录", "clipboard history"],
            reason: OmniL10n.loc("自然语言：剪贴板历史")
        ),
        IntentRule(
            actionID: "cmd.colorpicker",
            phrases: ["取色", "屏幕吸管", "pick color", "eyedropper"],
            reason: OmniL10n.loc("自然语言：屏幕取色")
        )
    ] }

    public static func matchNaturalLanguage(query: String) -> [IntentRouteMatch] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard q.count >= 2 else { return [] }

        var matches: [IntentRouteMatch] = []
        var seen: Set<String> = []
        for rule in rules {
            for phrase in rule.phrases {
                if q == phrase {
                    if seen.insert(rule.actionID).inserted {
                        matches.append(IntentRouteMatch(actionID: rule.actionID, score: 260, reason: rule.reason))
                    }
                    break
                } else if q.contains(phrase) || (q.count >= 3 && phrase.contains(q)) {
                    if seen.insert(rule.actionID).inserted {
                        matches.append(IntentRouteMatch(actionID: rule.actionID, score: 220, reason: rule.reason))
                    }
                    break
                }
            }
        }
        return matches.sorted { $0.score > $1.score }
    }

    public static func contextualRecommendations(
        frontmostBundleID: String?,
        latestClipboardKind: ClipboardKind?,
        latestClipboardText: String?
    ) -> [String] {
        var recs: [String] = []
        func push(_ id: String) {
            if !recs.contains(id) {
                recs.append(id)
            }
        }

        // Clipboard-driven recommendations first
        switch latestClipboardKind {
        case .image:
            push("cmd.ocr")
            push("cmd.screenshotTranslate")
        case .color:
            push("cmd.colorpicker")
        case .file:
            push("cmd.archivePeek")
            push("cmd.dropShelf")
        case .url:
            push("tool.qrCode")
        case .text, .richText:
            if let text = latestClipboardText {
                if ClipboardIntentDetector.looksLikeErrorOrStackTrace(text) {
                    push("cmd.aiAssistant")
                } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    push("cmd.translateSelection")
                }
            }
        case .none:
            break
        }

        // Frontmost application awareness
        let bid = (frontmostBundleID ?? "").lowercased()
        if bid.contains("xcode") || bid.contains("vscode") || bid.contains("cursor") || bid.contains("jetbrains")
            || bid.contains("terminal") || bid.contains("iterm") || bid.contains("warp") || bid.contains("ghostty") {
            push("cmd.devEnvHub")
            push("module.portManager")
            push("tool.json")
        } else if bid.contains("safari") || bid.contains("chrome") || bid.contains("arc") || bid.contains("firefox") {
            push("cmd.scrollingCapture")
            push("cmd.screenshotTranslate")
        } else if bid.contains("figma") || bid.contains("sketch") || bid.contains("photoshop") {
            push("cmd.colorpicker")
            push("cmd.screenRuler")
        } else if bid.contains("slack") || bid.contains("wechat") || bid.contains("mail") || bid.contains("notion") {
            push("cmd.inPlaceTranslate")
            push("cmd.clipboardPicker")
        }

        // Baseline fallback if still < 3
        push("cmd.screenshot")
        push("cmd.clipboardPicker")
        push("cmd.focusMode")

        return Array(recs.prefix(3))
    }
}
