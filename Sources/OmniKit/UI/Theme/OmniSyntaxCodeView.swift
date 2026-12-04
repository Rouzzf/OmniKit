import AppKit
import SwiftUI

enum OmniSyntaxLanguage: Sendable {
    case plain
    case json
    case yaml
    case http
    case properties
    case sql
}

struct NativeCodeTextView: NSViewRepresentable {
    @Binding var text: String
    var isEditable: Bool = true
    var language: OmniSyntaxLanguage = .plain
    var showLineNumbers: Bool = true
    var placeholder: String = ""
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.wantsLayer = true
        scrollView.clipsToBounds = true

        let textView = OmniNSTextView()
        textView.delegate = context.coordinator
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3.0
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]
        textView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.placeholderString = placeholder
        textView.string = text
        textView.postsFrameChangedNotifications = true

        scrollView.documentView = textView
        context.coordinator.textView = textView

        if showLineNumbers {
            let ruler = LineNumberRulerView(textView: textView)
            ruler.wantsLayer = true
            ruler.clipsToBounds = true
            scrollView.verticalRulerView = ruler
            scrollView.hasVerticalRuler = true
            scrollView.rulersVisible = true
            context.coordinator.rulerView = ruler
        }

        context.coordinator.applyHighlighting(language: language, isDark: colorScheme == .dark)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        let isDark = (colorScheme == .dark)
        textView.isEditable = isEditable
        textView.placeholderString = placeholder

        let textChanged = textView.string != text
        if textChanged && textView.markedRange().location == NSNotFound {
            let savedSelection = textView.selectedRange()
            textView.string = text
            let maxLoc = (text as NSString).length
            let safeLoc = min(savedSelection.location, maxLoc)
            let safeLen = min(savedSelection.length, maxLoc - safeLoc)
            textView.setSelectedRange(NSRange(location: safeLoc, length: safeLen))
        }

        if textChanged || context.coordinator.lastLanguage != language || context.coordinator.lastIsDark != isDark {
            context.coordinator.applyHighlighting(language: language, isDark: isDark)
            context.coordinator.rulerView?.needsDisplay = true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeCodeTextView
        weak var textView: OmniNSTextView?
        weak var rulerView: LineNumberRulerView?
        var lastLanguage: OmniSyntaxLanguage = .plain
        var lastIsDark: Bool = false

        init(_ parent: NativeCodeTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            guard textView.markedRange().location == NSNotFound else { return }
            let current = textView.string
            if parent.text != current {
                parent.text = current
            }
            applyHighlighting(language: parent.language, isDark: lastIsDark)
            rulerView?.needsDisplay = true
        }

        private static let compiledRegexCache: [String: NSRegularExpression] = {
            let patterns = [
                #"(?<=[:,\[\s])-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?"#,
                #"\b(true|false|null)\b"#,
                #"\"(?:\\.|[^\"\\])*\""#,
                #"\"(?:\\.|[^\"\\])*\"\s*(?=:)"#,
                #"(?m)^\s*//.*$"#,
                #"(?<=:\s)-?\d+(?:\.\d+)?"#,
                #"(?<=:\s)(true|false|null|~)\b"#,
                #"(?m)^(\s*[A-Za-z0-9_.\-/]+)\s*(?=:)"#,
                #"\"(?:\\.|[^\"\\])*\"|'(?:[^']*)'"#,
                #"(?m)(?:^|\s)#.*$"#,
                #"(?m)^[^#!\s][^=:]*(?=[=:])"#,
                #"(?m)^[#!].*$"#,
                #"(?m)^(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS|CONNECT|HTTP/[\d.]+)"#,
                #"(?m)^[A-Za-z0-9\-]+(?=:)"#,
                #"(?i)\b(SELECT|FROM|WHERE|JOIN|LEFT|RIGHT|INNER|OUTER|ON|GROUP|BY|ORDER|HAVING|LIMIT|OFFSET|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|ALTER|DROP|AS|AND|OR|NOT|NULL|IS|IN|EXISTS|DISTINCT|COUNT|SUM|AVG|MAX|MIN|CASE|WHEN|THEN|ELSE|END|UNION|ALL)\b"#,
                #"'(?:''|[^'])*'"#,
                #"(?m)--.*$"#,
                #"\b\d+(?:\.\d+)?\b"#
            ]
            var dict: [String: NSRegularExpression] = [:]
            for p in patterns {
                if let r = try? NSRegularExpression(pattern: p, options: []) {
                    dict[p] = r
                }
            }
            return dict
        }()

        func applyHighlighting(language: OmniSyntaxLanguage, isDark: Bool) {
            lastLanguage = language
            lastIsDark = isDark
            guard let textView, let layoutManager = textView.layoutManager else { return }
            let raw = textView.string as NSString
            let fullRange = NSRange(location: 0, length: raw.length)
            guard fullRange.length > 0 else { return }

            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
            textView.textColor = .labelColor
            guard language != .plain, fullRange.length <= 120_000 else { return }

            let keyColor = isDark ? NSColor(srgbRed: 0.48, green: 0.76, blue: 1.0, alpha: 1.0) : NSColor(srgbRed: 0.04, green: 0.42, blue: 0.85, alpha: 1.0)
            let stringColor = isDark ? NSColor(srgbRed: 0.56, green: 0.88, blue: 0.62, alpha: 1.0) : NSColor(srgbRed: 0.11, green: 0.56, blue: 0.24, alpha: 1.0)
            let numberColor = isDark ? NSColor(srgbRed: 1.0, green: 0.72, blue: 0.40, alpha: 1.0) : NSColor(srgbRed: 0.82, green: 0.39, blue: 0.05, alpha: 1.0)
            let keywordColor = isDark ? NSColor(srgbRed: 0.82, green: 0.60, blue: 1.0, alpha: 1.0) : NSColor(srgbRed: 0.55, green: 0.22, blue: 0.78, alpha: 1.0)
            let commentColor = NSColor.secondaryLabelColor

            switch language {
            case .plain:
                break
            case .json:
                applyRegex(#"(?<=[:,\[\s])-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?"#, color: numberColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"\b(true|false|null)\b"#, color: keywordColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"\"(?:\\.|[^\"\\])*\""#, color: stringColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"\"(?:\\.|[^\"\\])*\"\s*(?=:)"#, color: keyColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?m)^\s*//.*$"#, color: commentColor, in: raw, layoutManager: layoutManager)
            case .yaml:
                applyRegex(#"(?<=:\s)-?\d+(?:\.\d+)?"#, color: numberColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?<=:\s)(true|false|null|~)\b"#, color: keywordColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?m)^(\s*[A-Za-z0-9_.\-/]+)\s*(?=:)"#, color: keyColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"\"(?:\\.|[^\"\\])*\"|'(?:[^']*)'"#, color: stringColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?m)(?:^|\s)#.*$"#, color: commentColor, in: raw, layoutManager: layoutManager)
            case .properties:
                applyRegex(#"(?m)^[^#!\s][^=:]*(?=[=:])"#, color: keyColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?m)^[#!].*$"#, color: commentColor, in: raw, layoutManager: layoutManager)
            case .http:
                applyRegex(#"(?m)^(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS|CONNECT|HTTP/[\d.]+)"#, color: keywordColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?m)^[A-Za-z0-9\-]+(?=:)"#, color: keyColor, in: raw, layoutManager: layoutManager)
            case .sql:
                applyRegex(#"\b\d+(?:\.\d+)?\b"#, color: numberColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?i)\b(SELECT|FROM|WHERE|JOIN|LEFT|RIGHT|INNER|OUTER|ON|GROUP|BY|ORDER|HAVING|LIMIT|OFFSET|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|ALTER|DROP|AS|AND|OR|NOT|NULL|IS|IN|EXISTS|DISTINCT|COUNT|SUM|AVG|MAX|MIN|CASE|WHEN|THEN|ELSE|END|UNION|ALL)\b"#, color: keywordColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"'(?:''|[^'])*'"#, color: stringColor, in: raw, layoutManager: layoutManager)
                applyRegex(#"(?m)--.*$"#, color: commentColor, in: raw, layoutManager: layoutManager)
            }
        }

        private func applyRegex(_ pattern: String, color: NSColor, in text: NSString, layoutManager: NSLayoutManager) {
            guard let regex = Self.compiledRegexCache[pattern] ?? (try? NSRegularExpression(pattern: pattern, options: [])) else { return }
            let range = NSRange(location: 0, length: text.length)
            regex.enumerateMatches(in: text as String, options: [], range: range) { match, _, _ in
                guard let match else { return }
                let targetRange = match.numberOfRanges > 1 ? match.range(at: 1) : match.range
                if targetRange.location != NSNotFound && targetRange.length > 0 {
                    layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: targetRange)
                }
            }
        }
    }
}

final class OmniNSTextView: NSTextView {
    var placeholderString: String = "" {
        didSet {
            if oldValue != placeholderString {
                needsDisplay = true
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderString.isEmpty {
            let inset = textContainerInset
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
                .foregroundColor: NSColor.tertiaryLabelColor
            ]
            NSAttributedString(string: placeholderString, attributes: attrs)
                .draw(at: NSPoint(x: inset.width + 5, y: inset.height))
        }
    }
}

@MainActor
final class LineNumberRulerView: NSRulerView {
    private weak var textView: NSTextView?

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 36
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTextOrFrameChange),
            name: NSText.didChangeNotification,
            object: textView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTextOrFrameChange),
            name: NSView.boundsDidChangeNotification,
            object: textView.enclosingScrollView?.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTextOrFrameChange),
            name: NSView.frameDidChangeNotification,
            object: textView
        )
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleTextOrFrameChange(_ notification: Notification) {
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let relativePoint = convert(NSPoint.zero, from: textView)
        let textInset = textView.textContainerInset
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]

        let nsText = textView.string as NSString
        if nsText.length == 0 {
            let label = NSAttributedString(string: "1", attributes: attrs)
            let y = relativePoint.y + textInset.height
            label.draw(at: NSPoint(x: ruleThickness - label.size().width - 8, y: y))
            return
        }

        let totalGlyphs = layoutManager.numberOfGlyphs
        let visibleGlyphRange = layoutManager.glyphRange(
            forBoundingRect: textView.visibleRect,
            in: textContainer
        )
        guard totalGlyphs > 0,
              visibleGlyphRange.location != NSNotFound,
              visibleGlyphRange.location < totalGlyphs else { return }

        var lineNumber = 1
        var scanIndex = 0
        let startCharIdx = layoutManager.characterIndexForGlyph(at: visibleGlyphRange.location)
        while scanIndex < startCharIdx && scanIndex < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: scanIndex, length: 0))
            scanIndex = NSMaxRange(lineRange)
            lineNumber += 1
        }

        var charIndex = startCharIdx
        let maxChar = NSMaxRange(layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil))

        while charIndex <= min(maxChar, nsText.length) {
            let lineRange = nsText.lineRange(for: NSRange(location: min(charIndex, max(0, nsText.length - 1)), length: 0))
            let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            if glyphRange.location != NSNotFound && glyphRange.length > 0 {
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
                let label = NSAttributedString(string: "\(lineNumber)", attributes: attrs)
                let y = relativePoint.y + textInset.height + lineRect.minY + (lineRect.height - label.size().height) * 0.5
                label.draw(at: NSPoint(x: ruleThickness - label.size().width - 8, y: y))
            }
            if NSMaxRange(lineRange) <= charIndex { break }
            charIndex = NSMaxRange(lineRange)
            lineNumber += 1
            if charIndex == nsText.length { break }
        }

        let extraRect = layoutManager.extraLineFragmentRect
        if extraRect.height > 0 {
            let lastChar = nsText.character(at: nsText.length - 1)
            if lastChar == 10 || lastChar == 13 {
                let label = NSAttributedString(string: "\(lineNumber)", attributes: attrs)
                let y = relativePoint.y + textInset.height + extraRect.minY + (extraRect.height - label.size().height) * 0.5
                label.draw(at: NSPoint(x: ruleThickness - label.size().width - 8, y: y))
            }
        }
    }
}
