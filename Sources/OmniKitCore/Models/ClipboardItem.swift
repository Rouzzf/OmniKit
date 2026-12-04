import Foundation

public enum ClipboardKind: String, Codable, Sendable, CaseIterable {
    case text
    case url
    case color
    case image

    public var title: String {
        switch self {
        case .text: return OmniL10n.loc("文本")
        case .url: return OmniL10n.loc("链接")
        case .color: return OmniL10n.loc("颜色")
        case .image: return OmniL10n.loc("图片")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .text: return "doc.text"
        case .url: return "link"
        case .color: return "paintpalette"
        case .image: return "photo"
        }
    }
}

public struct ClipboardItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public let kind: ClipboardKind
    public let text: String?
    public let imageFileName: String?
    public let hexColor: String?
    public let sourceApp: String?
    public let createdAt: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        kind: ClipboardKind,
        text: String? = nil,
        imageFileName: String? = nil,
        hexColor: String? = nil,
        sourceApp: String? = nil,
        createdAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFileName = imageFileName
        self.hexColor = hexColor
        self.sourceApp = sourceApp
        self.createdAt = createdAt
        self.isPinned = isPinned
    }

    public var previewTitle: String {
        switch kind {
        case .image:
            return imageFileName ?? OmniL10n.loc("剪贴板图片")
        case .color:
            return hexColor ?? text ?? OmniL10n.loc("颜色")
        case .url, .text:
            let trimmed = (text ?? "")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count > 120 {
                return String(trimmed.prefix(120)) + "…"
            }
            return trimmed.isEmpty ? OmniL10n.loc("(空白文本)") : trimmed
        }
    }
}
