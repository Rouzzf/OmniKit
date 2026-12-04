import Foundation
import Observation
import OmniKitCore

@Observable
@MainActor
final class AIAssistantService {
    var config: AIAssistantConfig {
        didSet {
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: Keys.config)
            }
        }
    }

    var selectedAction: AIQuickActionKind = .ask
    var draftInput: String = ""
    private(set) var currentOutput: String = ""
    private(set) var errorMessage: String? = nil
    private(set) var isRunning: Bool = false
    private(set) var detectedOllamaModels: [String] = []
    private(set) var isProbingOllama: Bool = false
    private(set) var history: [AISessionRecord] = []

    @ObservationIgnored private let historyURL: URL
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    private enum Keys {
        static let config = "omnikit.ai.config"
    }

    init(storageDirectory: URL) {
        self.historyURL = storageDirectory.appendingPathComponent("ai_history.json")
        if let data = UserDefaults.standard.data(forKey: Keys.config),
           let decoded = try? JSONDecoder().decode(AIAssistantConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = AIAssistantConfig()
        }
        loadHistory()
    }

    func applyProviderPreset(_ preset: AIProviderPreset) {
        var next = config
        next.provider = preset
        next.baseURL = preset.defaultBaseURL
        next.model = preset.defaultModel
        config = next
        errorMessage = nil
    }

    func syncFromTranslatorConfig(_ customAPI: CustomTranslateAPIConfig) {
        let base = customAPI.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = customAPI.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = customAPI.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = config
        if base.contains("127.0.0.1:11434") || base.contains("localhost:11434") {
            next.provider = .ollama
        } else if base.contains("deepseek") {
            next.provider = .deepSeek
        } else if base.contains("openrouter") {
            next.provider = .openRouter
        } else if !base.contains("api.openai.com") && !base.isEmpty {
            next.provider = .custom
        } else {
            next.provider = .openAI
        }
        if !base.isEmpty { next.baseURL = base }
        if !key.isEmpty { next.apiKey = key }
        if !model.isEmpty { next.model = model }
        config = next
    }

    func detectLocalOllamaModels() async -> [String] {
        guard !isProbingOllama, let tagsURL = AIAssistantEngine.ollamaTagsURL(from: config.baseURL) else {
            return detectedOllamaModels
        }
        isProbingOllama = true
        defer { isProbingOllama = false }

        var req = URLRequest(url: tagsURL, timeoutInterval: 2.0)
        req.httpMethod = "GET"
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let names = AIAssistantEngine.parseOllamaModelNames(from: data)
            detectedOllamaModels = names
            if !names.isEmpty && !names.contains(config.model) {
                var next = config
                next.model = names[0]
                config = next
            }
            return names
        } catch {
            return []
        }
    }

    func cancelCurrentRun() {
        activeTask?.cancel()
        activeTask = nil
        isRunning = false
    }

    func startRun(action: AIQuickActionKind? = nil, input: String? = nil, lang: AppLanguage) {
        if let action { selectedAction = action }
        if let input { draftInput = input }
        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            await self?.run(action: self?.selectedAction ?? .ask, input: self?.draftInput ?? "", lang: lang)
        }
    }

    func run(action: AIQuickActionKind, input: String, lang: AppLanguage) async {
        selectedAction = action
        draftInput = input
        errorMessage = nil
        currentOutput = ""

        let request: URLRequest
        do {
            request = try AIAssistantEngine.buildChatCompletionsRequest(
                config: config,
                action: action,
                input: input,
                lang: lang,
                stream: true
            )
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isRunning = true
        defer { isRunning = false }

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                var rawData = Data()
                for try await b in bytes {
                    rawData.append(b)
                    if rawData.count > 16_384 { break }
                }
                if let parsedErr = try? AIAssistantEngine.parseChatCompletionResponse(from: rawData) {
                    errorMessage = parsedErr
                } else {
                    let text = String(data: rawData, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                    errorMessage = "HTTP \(http.statusCode): \(text.prefix(240))"
                }
                return
            }

            var accumulated = ""
            var nonStreamBuffer: [String] = []
            for try await line in bytes.lines {
                if Task.isCancelled { break }
                let parsed = AIAssistantEngine.parseSSEDelta(fromLine: line)
                if let delta = parsed.delta {
                    accumulated += delta
                    currentOutput = accumulated
                } else if parsed.finished {
                    break
                } else if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !line.hasPrefix("data:") {
                    nonStreamBuffer.append(line)
                }
            }

            if accumulated.isEmpty && !nonStreamBuffer.isEmpty {
                let raw = nonStreamBuffer.joined(separator: "\n")
                if let data = raw.data(using: .utf8),
                   let full = try? AIAssistantEngine.parseChatCompletionResponse(from: data) {
                    accumulated = full
                    currentOutput = full
                }
            }

            let trimmedOut = currentOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedOut.isEmpty {
                appendHistory(AISessionRecord(
                    action: action,
                    input: input.trimmingCharacters(in: .whitespacesAndNewlines),
                    output: trimmedOut,
                    model: config.model,
                    providerName: config.provider.title
                ))
            } else if !Task.isCancelled && errorMessage == nil {
                errorMessage = OmniL10n.loc("AI 未返回有效文本", lang: lang)
            }
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }

    func loadRecord(_ record: AISessionRecord) {
        selectedAction = record.action
        draftInput = record.input
        currentOutput = record.output
        errorMessage = nil
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
    }

    private func appendHistory(_ record: AISessionRecord) {
        history.insert(record, at: 0)
        if history.count > 50 {
            history = Array(history.prefix(50))
        }
        persistHistory()
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([AISessionRecord].self, from: data) else {
            return
        }
        history = decoded
    }

    private func persistHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }
}
