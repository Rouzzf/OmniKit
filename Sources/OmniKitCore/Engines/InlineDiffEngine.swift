import Foundation

public enum InlineDiffOp: String, Codable, Sendable, Equatable {
    case equal
    case insert
    case delete
}

public struct InlineDiffSegment: Identifiable, Sendable, Equatable {
    public let id: Int
    public let op: InlineDiffOp
    public let text: String

    public init(id: Int, op: InlineDiffOp, text: String) {
        self.id = id
        self.op = op
        self.text = text
    }
}

/// Token-aware inline diff engine for AI rewrite/polish preview inside `AIQuickHUD`.
public enum InlineDiffEngine {
    public static func diff(original: String, revised: String) -> [InlineDiffSegment] {
        if original == revised {
            return original.isEmpty ? [] : [InlineDiffSegment(id: 0, op: .equal, text: original)]
        }

        let aTokens = tokenize(original)
        let bTokens = tokenize(revised)

        if aTokens.count > 600 || bTokens.count > 600 {
            let aLines = splitLinesPreservingNewlines(original)
            let bLines = splitLinesPreservingNewlines(revised)
            if aLines.count <= 400 && bLines.count <= 400 {
                return computeLCSDiff(aLines, bLines)
            }
            var fallback: [InlineDiffSegment] = []
            if !original.isEmpty { fallback.append(InlineDiffSegment(id: 0, op: .delete, text: original)) }
            if !revised.isEmpty { fallback.append(InlineDiffSegment(id: fallback.count, op: .insert, text: revised)) }
            return fallback
        }

        return computeLCSDiff(aTokens, bTokens)
    }

    public static func hasMeaningfulDiff(original: String, revised: String) -> Bool {
        original.trimmingCharacters(in: .whitespacesAndNewlines) != revised.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        enum Bucket { case none, word, space }
        var bucket: Bucket = .none

        func flush() {
            if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
            bucket = .none
        }

        for ch in text {
            if ch.isWhitespace || ch.isNewline {
                if bucket != .space { flush() }
                bucket = .space
                current.append(ch)
            } else if ch.unicodeScalars.contains(where: { isCJKScalar($0) }) {
                flush()
                tokens.append(String(ch))
            } else if ch.isLetter || ch.isNumber || ch == "_" {
                if bucket != .word { flush() }
                bucket = .word
                current.append(ch)
            } else {
                flush()
                tokens.append(String(ch))
            }
        }
        flush()
        return tokens
    }

    private static func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x3040...0x30FF).contains(v)
            || (0xAC00...0xD7AF).contains(v)
    }

    private static func splitLinesPreservingNewlines(_ text: String) -> [String] {
        var lines: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "\n" {
                lines.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            lines.append(current)
        }
        return lines
    }

    private static func computeLCSDiff(_ a: [String], _ b: [String]) -> [InlineDiffSegment] {
        let n = a.count
        let m = b.count
        if n == 0 {
            return m == 0 ? [] : [InlineDiffSegment(id: 0, op: .insert, text: b.joined())]
        }
        if m == 0 {
            return [InlineDiffSegment(id: 0, op: .delete, text: a.joined())]
        }

        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }

        var raw: [(InlineDiffOp, String)] = []
        var i = 0
        var j = 0
        while i < n && j < m {
            if a[i] == b[j] {
                raw.append((.equal, a[i]))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                raw.append((.delete, a[i]))
                i += 1
            } else {
                raw.append((.insert, b[j]))
                j += 1
            }
        }
        while i < n {
            raw.append((.delete, a[i]))
            i += 1
        }
        while j < m {
            raw.append((.insert, b[j]))
            j += 1
        }

        var coalesced: [InlineDiffSegment] = []
        var curOp: InlineDiffOp?
        var curText = ""
        for (op, txt) in raw {
            if curOp == op {
                curText.append(txt)
            } else {
                if let prevOp = curOp {
                    coalesced.append(InlineDiffSegment(id: coalesced.count, op: prevOp, text: curText))
                }
                curOp = op
                curText = txt
            }
        }
        if let prevOp = curOp {
            coalesced.append(InlineDiffSegment(id: coalesced.count, op: prevOp, text: curText))
        }
        return coalesced
    }
}
