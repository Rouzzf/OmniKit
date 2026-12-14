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
        var activeFenceChar: Character? = nil
        var activeFenceLength = 0

        func flushProse() {
            let raw = proseBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            proseBuffer.removeAll()
            guard !raw.isEmpty else { return }
            for chunk in splitProseParagraphs(raw, maxChunkChars: max(200, maxChunkChars)) {
                blocks.append(DocumentTranslationBlock(kind: .prose, originalText: chunk))
            }
        }

        for line in lines {
            if let fence = parseFenceMarker(line) {
                if let openChar = activeFenceChar {
                    if fence.char == openChar && fence.length >= activeFenceLength && fence.info.isEmpty {
                        codeBuffer.append(line)
                        blocks.append(DocumentTranslationBlock(kind: .codeFence, originalText: codeBuffer.joined(separator: "\n")))
                        codeBuffer.removeAll()
                        activeFenceChar = nil
                        activeFenceLength = 0
                    } else {
                        codeBuffer.append(line)
                    }
                } else if fence.char == "~" || !fence.info.contains("`") {
                    flushProse()
                    activeFenceChar = fence.char
                    activeFenceLength = fence.length
                    codeBuffer.append(line)
                } else {
                    proseBuffer.append(line)
                }
            } else if activeFenceChar != nil {
                codeBuffer.append(line)
            } else {
                proseBuffer.append(line)
            }
        }

        if activeFenceChar != nil && !codeBuffer.isEmpty {
            blocks.append(DocumentTranslationBlock(kind: .codeFence, originalText: codeBuffer.joined(separator: "\n")))
        }
        flushProse()
        return blocks
    }

    private static func parseFenceMarker(_ line: String) -> (char: Character, length: Int, info: String)? {
        var idx = line.startIndex
        var leadingSpaces = 0
        while idx < line.endIndex && line[idx] == " " {
            leadingSpaces += 1
            if leadingSpaces > 3 { return nil }
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex else { return nil }
        let ch = line[idx]
        guard ch == "`" || ch == "~" else { return nil }
        var count = 0
        while idx < line.endIndex && line[idx] == ch {
            count += 1
            idx = line.index(after: idx)
        }
        guard count >= 3 else { return nil }
        let info = String(line[idx...]).trimmingCharacters(in: .whitespaces)
        return (ch, count, info)
    }

    private static func splitProseParagraphs(_ text: String, maxChunkChars: Int) -> [String] {
        // Split across blank lines that may also contain spaces or tabs
        let sentinel = "\u{0000}"
        let splitMarked: String
        if let blankLineRegex = try? NSRegularExpression(pattern: #"\n(?:[ \t]*\n)+"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            splitMarked = blankLineRegex.stringByReplacingMatches(in: text, range: range, withTemplate: sentinel)
        } else {
            splitMarked = text.replacingOccurrences(of: "\n\n", with: sentinel)
        }
        let paragraphs = splitMarked.components(separatedBy: sentinel)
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
                    let prefix = remaining[..<cutoff]
                    let splitAt: String.Index
                    if let nl = prefix.lastIndex(of: "\n"), nl > remaining.startIndex {
                        splitAt = nl
                    } else if let cjkEnd = prefix.lastIndex(where: { $0 == "。" || $0 == "！" || $0 == "？" }) {
                        let after = remaining.index(after: cjkEnd)
                        splitAt = after <= cutoff ? after : cutoff
                    } else if let sp = prefix.lastIndex(of: " "), sp > remaining.startIndex {
                        splitAt = sp
                    } else {
                        splitAt = cutoff
                    }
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
                let translated = (block.translatedText ?? "")
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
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
