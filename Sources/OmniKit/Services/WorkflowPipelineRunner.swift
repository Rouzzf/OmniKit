import AppKit
import Foundation
import Observation
import OmniKitCore
import SwiftUI

/// Executes multi-step `WorkflowPipeline` action chains sequentially with live progress and re-entrancy protection.
@Observable
@MainActor
final class WorkflowPipelineRunner {
    private(set) var isRunning: Bool = false
    private(set) var currentPipelineName: String?
    private(set) var currentStepTitle: String?

    func run(_ pipeline: WorkflowPipeline, appState: AppState) {
        guard !isRunning else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("已有动作串联正在执行中"),
                symbol: "hourglass",
                accent: .orange
            )
            return
        }
        if let invalid = WorkflowPipelineEngine.validate(steps: pipeline.steps) {
            ToastHUDController.shared.show(message: invalid, symbol: "exclamationmark.triangle", accent: .orange)
            return
        }
        if pipeline.steps.contains(where: { $0 == .aiSummarize || $0 == .aiPolish }), !appState.isAIReady {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("请先在设置中配置 AI 服务"),
                symbol: "sparkles",
                accent: .orange
            )
            return
        }

        isRunning = true
        currentPipelineName = pipeline.name

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isRunning = false
                self.currentPipelineName = nil
                self.currentStepTitle = nil
            }

            var currentImage: CGImage?
            var currentText: String = ""

            for step in pipeline.steps {
                self.currentStepTitle = step.title
                switch step {
                case .captureScreenshot:
                    let captured: CGImage? = await withCheckedContinuation { cont in
                        appState.screenshotService.captureRegionForPipeline(permissionManager: appState.permissionManager) { img in
                            cont.resume(returning: img)
                        }
                    }
                    guard let captured else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("工作流已取消"), symbol: "xmark.circle", accent: .secondary)
                        return
                    }
                    currentImage = captured

                case .readClipboard:
                    let clip = NSPasteboard.general.string(forType: .string)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    guard !clip.isEmpty else {
                        ToastHUDController.shared.show(
                            message: OmniL10n.loc("剪贴板暂无可用文本"),
                            symbol: "doc.on.clipboard",
                            accent: .orange
                        )
                        return
                    }
                    currentText = clip

                case .ocrImage:
                    guard let img = currentImage else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("未获取到截图图像"), symbol: "photo", accent: .orange)
                        return
                    }
                    ToastHUDController.shared.show(message: OmniL10n.loc("正在识别文字…"), symbol: "text.viewfinder", accent: .blue)
                    guard let recognized = await ScreenshotService.recognizeText(from: img),
                          !recognized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("未识别到文字"), symbol: "text.magnifyingglass", accent: .orange)
                        return
                    }
                    currentText = recognized

                case .translateText:
                    let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("上一步未产生可翻译文本"), symbol: "exclamationmark.triangle", accent: .orange)
                        return
                    }
                    ToastHUDController.shared.show(message: OmniL10n.loc("正在翻译…"), symbol: "character.book.closed.fill", accent: .indigo)
                    let targetLang = pipeline.targetLanguage ?? TranslationEngine.resolveTargetLanguage(
                        source: .auto,
                        preferredTarget: appState.translationService.targetLanguage,
                        text: trimmed
                    )
                    let res = await appState.translationService.translate(trimmed, source: .auto, target: targetLang, recordHistory: true)
                    let out = res.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard res.errorMessage == nil, !out.isEmpty else {
                        ToastHUDController.shared.show(
                            message: res.errorMessage ?? OmniL10n.loc("工作流翻译失败"),
                            symbol: "exclamationmark.triangle.fill",
                            accent: .red
                        )
                        return
                    }
                    currentText = out

                case .aiSummarize, .aiPolish:
                    guard appState.isAIReady else {
                        ToastHUDController.shared.show(
                            message: OmniL10n.loc("请先在设置中配置 AI 服务"),
                            symbol: "sparkles",
                            accent: .orange
                        )
                        return
                    }
                    let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("上一步未产生可处理文本"), symbol: "exclamationmark.triangle", accent: .orange)
                        return
                    }
                    let kind: AIQuickActionKind = (step == .aiSummarize) ? .summarize : .polish
                    ToastHUDController.shared.show(message: step.title, symbol: "sparkles", accent: .purple)
                    do {
                        currentText = try await self.runOneShotAI(
                            config: appState.aiService.config,
                            action: kind,
                            input: trimmed,
                            lang: appState.appLanguage
                        )
                    } catch {
                        ToastHUDController.shared.show(
                            message: String(error.localizedDescription.prefix(80)),
                            symbol: "exclamationmark.triangle.fill",
                            accent: .red
                        )
                        return
                    }

                case .formatJSON:
                    let rawJSON = currentText
                    let formattedResult: Result<String, Error> = await Task.detached(priority: .userInitiated) {
                        Result { try DevToolsEngine.formatJSON(rawJSON) }
                    }.value
                    switch formattedResult {
                    case .success(let formatted):
                        currentText = formatted
                    case .failure:
                        ToastHUDController.shared.show(
                            message: OmniL10n.loc("文本不是有效的 JSON"),
                            symbol: "curlybraces",
                            accent: .orange
                        )
                        return
                    }

                case .base64Encode:
                    let rawText = currentText
                    currentText = await Task.detached(priority: .userInitiated) {
                        Data(rawText.utf8).base64EncodedString()
                    }.value

                case .base64Decode:
                    let rawBase64 = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let decodedStr: String? = await Task.detached(priority: .userInitiated) {
                        guard let decodedData = Data(base64Encoded: rawBase64) else { return nil }
                        return String(data: decodedData, encoding: .utf8)
                    }.value
                    guard let decodedStr else {
                        ToastHUDController.shared.show(
                            message: OmniL10n.loc("文本不是有效的 Base64"),
                            symbol: "lock.open.doc",
                            accent: .orange
                        )
                        return
                    }
                    currentText = decodedStr

                case .copyToClipboard:
                    let clean = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("上一步结果为空，未写入剪贴板"), symbol: "exclamationmark.triangle", accent: .orange)
                        return
                    }
                    appState.clipboardService.copyPlainText(
                        clean,
                        toastMessage: OmniL10n.locf("工作流完成：%@", pipeline.name)
                    )
                    OmniHaptics.alignment()

                case .pinImage:
                    if let img = currentImage {
                        appState.screenshotService.pinCenteredImage(img)
                    }

                case .showToast:
                    let preview = String(currentText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90))
                    ToastHUDController.shared.show(
                        message: preview.isEmpty ? pipeline.name : preview,
                        symbol: pipeline.sfSymbol,
                        accent: .indigo
                    )
                }
            }
        }
    }

    private func runOneShotAI(
        config: AIAssistantConfig,
        action: AIQuickActionKind,
        input: String,
        lang: AppLanguage
    ) async throws -> String {
        var req = try AIAssistantEngine.buildChatCompletionsRequest(
            config: config,
            action: action,
            input: input,
            lang: lang,
            stream: false
        )
        req.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if !(200...299).contains(status) {
            let msg = AIAssistantEngine.extractErrorMessage(from: data, statusCode: status)
            throw NSError(domain: "OmniKit.PipelineAI", code: status, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        let parsed = try AIAssistantEngine.parseChatCompletionResponse(from: data)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parsed.isEmpty else {
            throw NSError(domain: "OmniKit.PipelineAI", code: -1, userInfo: [NSLocalizedDescriptionKey: OmniL10n.loc("AI 返回内容为空")])
        }
        return parsed
    }
}
