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
            if ch.isNewline {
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
        // Strip common prefix and suffix to shrink DP grid dramatically
        var prefixCount = 0
        let minLen = min(a.count, b.count)
        while prefixCount < minLen && a[prefixCount] == b[prefixCount] {
            prefixCount += 1
        }
        var suffixCount = 0
        while suffixCount < (minLen - prefixCount) && a[a.count - 1 - suffixCount] == b[b.count - 1 - suffixCount] {
            suffixCount += 1
        }

        let aMid = Array(a[prefixCount..<(a.count - suffixCount)])
        let bMid = Array(b[prefixCount..<(b.count - suffixCount)])

        var raw: [(InlineDiffOp, String)] = []
        if prefixCount > 0 {
            raw.append((.equal, a[..<prefixCount].joined()))
        }

        let n = aMid.count
        let m = bMid.count
        if n == 0 && m > 0 {
            raw.append((.insert, bMid.joined()))
        } else if m == 0 && n > 0 {
            raw.append((.delete, aMid.joined()))
        } else if n > 0 && m > 0 {
            let cols = m + 1
            var dp = Array(repeating: Int32(0), count: (n + 1) * cols)
            for i in stride(from: n - 1, through: 0, by: -1) {
                let rowOffset = i * cols
                let nextRowOffset = (i + 1) * cols
                let ai = aMid[i]
                for j in stride(from: m - 1, through: 0, by: -1) {
                    if ai == bMid[j] {
                        dp[rowOffset + j] = dp[nextRowOffset + j + 1] + 1
                    } else {
                        let down = dp[nextRowOffset + j]
                        let right = dp[rowOffset + j + 1]
                        dp[rowOffset + j] = down >= right ? down : right
                    }
                }
            }

            var i = 0
            var j = 0
            while i < n && j < m {
                if aMid[i] == bMid[j] {
                    raw.append((.equal, aMid[i]))
                    i += 1
                    j += 1
                } else if dp[(i + 1) * cols + j] >= dp[i * cols + j + 1] {
                    raw.append((.delete, aMid[i]))
                    i += 1
                } else {
                    raw.append((.insert, bMid[j]))
                    j += 1
                }
            }
            while i < n {
                raw.append((.delete, aMid[i]))
                i += 1
            }
            while j < m {
                raw.append((.insert, bMid[j]))
                j += 1
            }
        }

        if suffixCount > 0 {
            raw.append((.equal, a[(a.count - suffixCount)...].joined()))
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
