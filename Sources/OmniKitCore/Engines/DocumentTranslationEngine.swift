import Foundation

public enum DocumentBlockKind: String, Codable, Sendable, Equatable {
    case prose
    case codeFence
}

public struct DocumentTranslationBlock: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let kind: DocumentBlockKind
    public let originalText: String
    public var translatedText: String?

    public init(
        id: UUID = UUID(),
        kind: DocumentBlockKind,
        originalText: String,
        translatedText: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.originalText = originalText
        self.translatedText = translatedText
    }
}

/// Splits Markdown/TXT/PDF-extracted documents into fenced code blocks (untouched) and prose chunks for translation.
public enum DocumentTranslationEngine {
    public static func splitIntoBlocks(_ text: String, maxChunkChars: Int = 1200) -> [DocumentTranslationBlock] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }

        let lines = normalized.components(separatedBy: "\n")
        var blocks: [DocumentTranslationBlock] = []
        var proseBuffer: [String] = []
        var codeBuffer: [String] = []
        var inCodeFence = false

        func flushProse() {
            let raw = proseBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            proseBuffer.removeAll()
            guard !raw.isEmpty else { return }
            for chunk in splitProseParagraphs(raw, maxChunkChars: max(200, maxChunkChars)) {
                blocks.append(DocumentTranslationBlock(kind: .prose, originalText: chunk))
            }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCodeFence {
                    codeBuffer.append(line)
                    blocks.append(DocumentTranslationBlock(kind: .codeFence, originalText: codeBuffer.joined(separator: "\n")))
                    codeBuffer.removeAll()
                    inCodeFence = false
                } else {
                    flushProse()
                    inCodeFence = true
                    codeBuffer.append(line)
                }
            } else if inCodeFence {
                codeBuffer.append(line)
            } else {
                proseBuffer.append(line)
            }
        }

        if inCodeFence && !codeBuffer.isEmpty {
            blocks.append(DocumentTranslationBlock(kind: .codeFence, originalText: codeBuffer.joined(separator: "\n")))
        }
        flushProse()
        return blocks
    }

    private static func splitProseParagraphs(_ text: String, maxChunkChars: Int) -> [String] {
        let paragraphs = text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var chunks: [String] = []
        var current = ""

        for para in paragraphs {
            if para.count > maxChunkChars {
                if !current.isEmpty {
                    chunks.append(current)
                    current = ""
                }
                var remaining = para
                while remaining.count > maxChunkChars {
                    let cutoff = remaining.index(remaining.startIndex, offsetBy: maxChunkChars)
                    let ws = remaining[..<cutoff].lastIndex(where: { $0 == "\n" || $0 == " " })
                    let splitAt = (ws != nil && ws! > remaining.startIndex) ? ws! : cutoff
                    let head = String(remaining[..<splitAt]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !head.isEmpty { chunks.append(head) }
                    let next = String(remaining[splitAt...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if next.count >= remaining.count {
                        let forced = String(remaining.dropFirst(maxChunkChars)).trimmingCharacters(in: .whitespacesAndNewlines)
                        remaining = forced
                    } else {
                        remaining = next
                    }
                }
                if !remaining.isEmpty {
                    current = remaining
                }
            } else if current.isEmpty {
                current = para
            } else if current.count + 2 + para.count <= maxChunkChars {
                current += "\n\n" + para
            } else {
                chunks.append(current)
                current = para
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    public static func renderOutput(blocks: [DocumentTranslationBlock], bilingual: Bool) -> String {
        var sections: [String] = []
        for block in blocks {
            switch block.kind {
            case .codeFence:
                sections.append(block.originalText)
            case .prose:
                let translated = (block.translatedText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if bilingual {
                    if !translated.isEmpty {
                        let quotedTranslation = translated
                            .components(separatedBy: "\n")
                            .map { "> \($0)" }
                            .joined(separator: "\n")
                        sections.append("\(block.originalText)\n\n\(quotedTranslation)")
                    } else {
                        sections.append(block.originalText)
                    }
                } else {
                    sections.append(translated.isEmpty ? block.originalText : translated)
                }
            }
        }
        return sections.joined(separator: "\n\n")
    }
}
