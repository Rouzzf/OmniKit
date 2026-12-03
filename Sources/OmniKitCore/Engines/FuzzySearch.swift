import Foundation

public enum FuzzySearch {
    private static let cacheLock = NSLock()
    private static var pinyinCache: [String: (full: String, initials: String)] = [:]

    public static func romanize(_ text: String) -> (full: String, initials: String) {
        cacheLock.lock()
        if let cached = pinyinCache[text] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let latin = (mutable as String).lowercased()

        let tokens = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        let full = tokens.joined()
        let initials = tokens.compactMap { $0.first.map(String.init) }.joined()
        let result = (full, initials)

        cacheLock.lock()
        if pinyinCache.count > 2000 {
            pinyinCache.removeAll(keepingCapacity: true)
        }
        pinyinCache[text] = result
        cacheLock.unlock()

        return result
    }

    public static func score(query: String, candidate: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return 1 }

        let direct = scoreDirect(query: q, candidate: candidate.lowercased())

        var pinyinBest: Int?
        let hasNonASCII = candidate.unicodeScalars.contains { !$0.isASCII }
        let queryNoSpaces = q.filter { !$0.isWhitespace }
        let queryIsASCII = !queryNoSpaces.isEmpty && queryNoSpaces.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0))
        }

        if hasNonASCII && queryIsASCII {
            let (full, initials) = romanize(candidate)
            if !initials.isEmpty {
                if initials == queryNoSpaces {
                    pinyinBest = 8_500
                } else if initials.hasPrefix(queryNoSpaces) {
                    pinyinBest = max(4_000, 4_800 - (initials.count - queryNoSpaces.count))
                } else if let range = initials.range(of: queryNoSpaces) {
                    let offset = initials.distance(from: initials.startIndex, to: range.lowerBound)
                    pinyinBest = max(pinyinBest ?? 0, max(2_200, 2_900 - offset * 10))
                } else if isSubsequence(queryNoSpaces, in: initials) {
                    pinyinBest = max(pinyinBest ?? 0, max(1_100, 1_900 - initials.count))
                }
            }
            if !full.isEmpty {
                if full.hasPrefix(queryNoSpaces) {
                    pinyinBest = max(pinyinBest ?? 0, max(3_800, 4_600 - (full.count - queryNoSpaces.count)))
                } else if let range = full.range(of: queryNoSpaces) {
                    let offset = full.distance(from: full.startIndex, to: range.lowerBound)
                    pinyinBest = max(pinyinBest ?? 0, max(2_100, 2_800 - offset * 5))
                }
            }
        }

        switch (direct, pinyinBest) {
        case (.some(let d), .some(let p)): return max(d, p)
        case (.some(let d), .none): return d
        case (.none, .some(let p)): return p
        case (.none, .none): return nil
        }
    }

    private static func scoreDirect(query q: String, candidate target: String) -> Int? {
        if target == q { return 10_000 }
        if target.hasPrefix(q) { return max(3_500, 5_000 - (target.count - q.count)) }
        if let range = target.range(of: q) {
            let offset = target.distance(from: target.startIndex, to: range.lowerBound)
            return max(2_000, 3_000 - offset * 5)
        }

        let qChars = Array(q)
        let tChars = Array(target)
        var qi = 0
        var score = 1_000
        var lastMatchIndex = -2

        for (ti, ch) in tChars.enumerated() {
            if qi < qChars.count && ch == qChars[qi] {
                if ti == lastMatchIndex + 1 {
                    score += 40
                }
                if ti == 0 || tChars[ti - 1] == " " || tChars[ti - 1] == "-" || tChars[ti - 1] == "_" {
                    score += 60
                }
                lastMatchIndex = ti
                qi += 1
            }
        }

        return qi == qChars.count ? max(1, score - tChars.count) : nil
    }

    private static func isSubsequence(_ q: String, in target: String) -> Bool {
        let qChars = Array(q)
        let tChars = Array(target)
        var qi = 0
        for ch in tChars {
            if qi < qChars.count && ch == qChars[qi] {
                qi += 1
            }
        }
        return qi == qChars.count
    }

    public static func filterAndRank<T>(_ items: [T], query: String, textExtractor: (T) -> [String]) -> [T] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return items }

        let scored: [(item: T, bestScore: Int)] = items.compactMap { item in
            let fields = textExtractor(item)
            var best: Int?
            for (index, field) in fields.enumerated() {
                if let s = score(query: trimmed, candidate: field) {
                    let weighted = max(1, s - index * 120)
                    if best == nil || weighted > best! {
                        best = weighted
                    }
                }
            }
            guard let finalScore = best else { return nil }
            return (item, finalScore)
        }

        return scored.sorted { $0.bestScore > $1.bestScore }.map(\.item)
    }
}
