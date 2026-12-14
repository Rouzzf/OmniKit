import Foundation

public enum PipelineDataKind: String, Codable, Sendable, Equatable {
    case none
    case image
    case text
}

public enum PipelineStepKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case captureScreenshot
    case readClipboard
    case ocrImage
    case translateText
    case aiSummarize
    case aiPolish
    case formatJSON
    case base64Encode
    case base64Decode
    case copyToClipboard
    case pinImage
    case showToast

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .captureScreenshot: return OmniL10n.loc("区域截图")
        case .readClipboard: return OmniL10n.loc("读取剪贴板文本")
        case .ocrImage: return OmniL10n.loc("图片 OCR 识字")
        case .translateText: return OmniL10n.loc("翻译文本")
        case .aiSummarize: return OmniL10n.loc("AI 摘要总结")
        case .aiPolish: return OmniL10n.loc("AI 润色改写")
        case .formatJSON: return OmniL10n.loc("格式化 JSON")
        case .base64Encode: return OmniL10n.loc("Base64 编码")
        case .base64Decode: return OmniL10n.loc("Base64 解码")
        case .copyToClipboard: return OmniL10n.loc("复制到剪贴板")
        case .pinImage: return OmniL10n.loc("贴图置顶显示")
        case .showToast: return OmniL10n.loc("悬浮提示结果")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .captureScreenshot: return "camera.viewfinder"
        case .readClipboard: return "doc.on.clipboard"
        case .ocrImage: return "text.viewfinder"
        case .translateText: return "character.book.closed.fill"
        case .aiSummarize: return "sparkles"
        case .aiPolish: return "wand.and.stars"
        case .formatJSON: return "curlybraces"
        case .base64Encode: return "lock.doc"
        case .base64Decode: return "lock.open.doc"
        case .copyToClipboard: return "doc.on.doc.fill"
        case .pinImage: return "pin.fill"
        case .showToast: return "bell.badge.fill"
        }
    }

    public var inputKind: PipelineDataKind {
        switch self {
        case .captureScreenshot, .readClipboard:
            return .none
        case .ocrImage, .pinImage:
            return .image
        case .translateText, .aiSummarize, .aiPolish, .formatJSON, .base64Encode, .base64Decode, .copyToClipboard, .showToast:
            return .text
        }
    }

    public var outputKind: PipelineDataKind {
        switch self {
        case .captureScreenshot, .pinImage:
            return .image
        case .readClipboard, .ocrImage, .translateText, .aiSummarize, .aiPolish, .formatJSON, .base64Encode, .base64Decode, .copyToClipboard, .showToast:
            return .text
        }
    }
}

public struct WorkflowPipeline: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var sfSymbol: String
    public var steps: [PipelineStepKind]
    public var targetLanguage: TranslationLanguage?
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        sfSymbol: String = "arrow.triangle.branch",
        steps: [PipelineStepKind],
        targetLanguage: TranslationLanguage? = nil,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.sfSymbol = sfSymbol
        self.steps = steps
        self.targetLanguage = targetLanguage
        self.isBuiltIn = isBuiltIn
    }
}

public enum WorkflowPipelineEngine {
    public static var defaultPipelines: [WorkflowPipeline] {
        [
            WorkflowPipeline(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000001")!,
                name: OmniL10n.loc("截图 → OCR → 翻译 → 复制"),
                sfSymbol: "camera.viewfinder",
                steps: [.captureScreenshot, .ocrImage, .translateText, .copyToClipboard],
                targetLanguage: nil,
                isBuiltIn: true
            ),
            WorkflowPipeline(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000002")!,
                name: OmniL10n.loc("截图 → OCR → AI 总结 → 复制"),
                sfSymbol: "sparkles",
                steps: [.captureScreenshot, .ocrImage, .aiSummarize, .copyToClipboard],
                targetLanguage: nil,
                isBuiltIn: true
            ),
            WorkflowPipeline(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000003")!,
                name: OmniL10n.loc("剪贴板 → 翻译 → 复制"),
                sfSymbol: "character.book.closed.fill",
                steps: [.readClipboard, .translateText, .copyToClipboard],
                targetLanguage: nil,
                isBuiltIn: true
            ),
            WorkflowPipeline(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000004")!,
                name: OmniL10n.loc("剪贴板 → AI 润色 → 复制"),
                sfSymbol: "wand.and.stars",
                steps: [.readClipboard, .aiPolish, .copyToClipboard],
                targetLanguage: nil,
                isBuiltIn: true
            )
        ]
    }

    /// Validates that a step sequence starts from a source trigger and passes compatible data types end-to-end.
    public static func validate(steps: [PipelineStepKind]) -> String? {
        guard !steps.isEmpty else {
            return OmniL10n.loc("工作流至少需要包含 1 个步骤")
        }
        guard steps[0].inputKind == .none else {
            return OmniL10n.loc("首个步骤必须是触发输入（如区域截图或读取剪贴板文本）")
        }
        var currentData = steps[0].outputKind
        for step in steps.dropFirst() {
            guard step.inputKind != .none else {
                return OmniL10n.locf("触发步骤「%@」只能位于动作链第一步", step.title)
            }
            if step.inputKind != currentData {
                return OmniL10n.locf("步骤「%@」需要前一步输出兼容数据类型", step.title)
            }
            currentData = step.outputKind
        }
        return nil
    }
}

public final class WorkflowPipelineStore {
    public private(set) var pipelines: [WorkflowPipeline] = []
    private let fileURL: URL?

    public init(storageDirectory: URL?) {
        if let storageDirectory {
            try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            self.fileURL = storageDirectory.appendingPathComponent("pipelines.json")
        } else {
            self.fileURL = nil
        }
        load()
    }

    @discardableResult
    public func addOrUpdate(_ pipeline: WorkflowPipeline) -> Bool {
        let cleanName = pipeline.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, WorkflowPipelineEngine.validate(steps: pipeline.steps) == nil else {
            return false
        }
        var normalized = pipeline
        normalized.name = cleanName
        if let idx = pipelines.firstIndex(where: { $0.id == normalized.id }) {
            pipelines[idx] = normalized
        } else {
            pipelines.append(normalized)
        }
        save()
        return true
    }

    public func remove(id: UUID) {
        pipelines.removeAll { $0.id == id }
        save()
    }

    public func resetDefaults() {
        pipelines = WorkflowPipelineEngine.defaultPipelines
        save()
    }

    private func load() {
        guard let fileURL else {
            pipelines = WorkflowPipelineEngine.defaultPipelines
            return
        }
        let fm = FileManager.default
        if !fm.fileExists(atPath: fileURL.path) {
            pipelines = WorkflowPipelineEngine.defaultPipelines
            save()
            return
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            pipelines = []
            return
        }
        if let decoded = try? JSONDecoder().decode([WorkflowPipeline].self, from: data) {
            pipelines = decoded
            return
        }
        // Lossy per-element fallback so one corrupt/unknown entry does not wipe user workflows
        if let rawArray = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            let decoder = JSONDecoder()
            pipelines = rawArray.compactMap { elem in
                guard let elemData = try? JSONSerialization.data(withJSONObject: elem),
                      let item = try? decoder.decode(WorkflowPipeline.self, from: elemData) else {
                    return nil
                }
                return item
            }
            return
        }
        pipelines = WorkflowPipelineEngine.defaultPipelines
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(pipelines) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
