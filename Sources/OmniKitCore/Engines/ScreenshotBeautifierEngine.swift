import CoreGraphics
import Foundation

// MARK: - Screenshot Beautifier Engine

public enum BeautifyBackgroundPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case midnightIndigo
    case sunsetPeach
    case oceanCyan
    case emeraldMint
    case graphiteDark
    case warmPaper
    case transparent

    public var id: String { rawValue }

    public var previewColorsHex: [String] {
        switch self {
        case .midnightIndigo: return ["#1e1b4b", "#312e81", "#4338ca"]
        case .sunsetPeach: return ["#ff7e5f", "#feb47b", "#f472b6"]
        case .oceanCyan: return ["#0f172a", "#0369a1", "#06b6d4"]
        case .emeraldMint: return ["#064e3b", "#047857", "#34d399"]
        case .graphiteDark: return ["#18181b", "#27272a", "#3f3f46"]
        case .warmPaper: return ["#f5f5f4", "#e7e5e4", "#fafaf9"]
        case .transparent: return []
        }
    }

    public var localizedTitle: String {
        switch self {
        case .midnightIndigo: return OmniL10n.loc("午夜靛蓝")
        case .sunsetPeach: return OmniL10n.loc("日落蜜桃")
        case .oceanCyan: return OmniL10n.loc("深海青蓝")
        case .emeraldMint: return OmniL10n.loc("翠绿薄荷")
        case .graphiteDark: return OmniL10n.loc("深空石墨")
        case .warmPaper: return OmniL10n.loc("极简暖白")
        case .transparent: return OmniL10n.loc("透明阴影")
        }
    }
}

public enum BeautifyAspectRatio: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case ratio16x9
    case ratio4x3
    case ratio1x1
    case ratio3x2

    public var id: String { rawValue }

    public var numericRatio: CGFloat? {
        switch self {
        case .auto: return nil
        case .ratio16x9: return 16.0 / 9.0
        case .ratio4x3: return 4.0 / 3.0
        case .ratio1x1: return 1.0
        case .ratio3x2: return 3.0 / 2.0
        }
    }

    public var displayLabel: String {
        switch self {
        case .auto: return OmniL10n.loc("自适应")
        case .ratio16x9: return "16:9"
        case .ratio4x3: return "4:3"
        case .ratio1x1: return "1:1"
        case .ratio3x2: return "3:2"
        }
    }
}

public struct BeautifyConfig: Equatable, Codable, Sendable {
    public var preset: BeautifyBackgroundPreset = .midnightIndigo
    public var padding: CGFloat = 48
    public var cornerRadius: CGFloat = 14
    public var shadowRadius: CGFloat = 24
    public var aspectRatio: BeautifyAspectRatio = .auto
    public var showWindowChrome: Bool = false
    public var darkWindowChrome: Bool = true

    public init(
        preset: BeautifyBackgroundPreset = .midnightIndigo,
        padding: CGFloat = 48,
        cornerRadius: CGFloat = 14,
        shadowRadius: CGFloat = 24,
        aspectRatio: BeautifyAspectRatio = .auto,
        showWindowChrome: Bool = false,
        darkWindowChrome: Bool = true
    ) {
        self.preset = preset
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadowRadius = shadowRadius
        self.aspectRatio = aspectRatio
        self.showWindowChrome = showWindowChrome
        self.darkWindowChrome = darkWindowChrome
    }
}

/// Pure CoreGraphics screenshot beautifier compositor (gradients, aspect-ratio padding, rounded corners, drop shadow, macOS window chrome).
public enum ScreenshotBeautifierEngine {
    /// Absolute maximum pixel dimension for full-res export to prevent multi-GB OOM on long captures.
    public static let defaultMaxExportDimension: Int = 8192

    public static func render(
        cgImage: CGImage,
        config: BeautifyConfig,
        maxOutputDimension: Int? = nil,
        displayScale: CGFloat? = nil
    ) -> CGImage? {
        guard cgImage.width > 0, cgImage.height > 0 else { return nil }

        let clampedPadding = max(0, min(120, config.padding))
        let clampedCorner = max(0, min(32, config.cornerRadius))
        let clampedShadow = max(0, min(48, config.shadowRadius))

        let resolvedScale: CGFloat
        if let displayScale, displayScale > 0 {
            resolvedScale = displayScale
        } else {
            resolvedScale = max(cgImage.width, cgImage.height) >= 900 ? 2.0 : 1.0
        }

        // Compute full target dimensions (including chrome and aspect ratio) BEFORE deciding downsample scale
        let fullPad = (clampedPadding * resolvedScale).rounded()
        let fullChromeH = config.showWindowChrome ? (28.0 * resolvedScale).rounded() : 0
        let fullCardW = CGFloat(cgImage.width)
        let fullCardH = CGFloat(cgImage.height) + fullChromeH
        var estCanvasW = max(2, fullCardW + fullPad * 2)
        var estCanvasH = max(2, fullCardH + fullPad * 2)
        if let targetRatio = config.aspectRatio.numericRatio, targetRatio > 0 {
            let curRatio = estCanvasW / estCanvasH
            if curRatio < targetRatio {
                estCanvasW = (estCanvasH * targetRatio).rounded()
            } else if curRatio > targetRatio {
                estCanvasH = (estCanvasW / targetRatio).rounded()
            }
        }

        let targetCap = max(64, maxOutputDimension ?? defaultMaxExportDimension)
        let longestCanvasSide = max(estCanvasW, estCanvasH)
        var src = cgImage
        var effectiveScale = resolvedScale
        var targetColorSpace: CGColorSpace = {
            if let cs = cgImage.colorSpace, cs.model == .rgb {
                return cs
            }
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }()

        if longestCanvasSide > CGFloat(targetCap) {
            let ratio = CGFloat(targetCap) / longestCanvasSide
            let scaledW = max(1, Int((CGFloat(cgImage.width) * ratio).rounded()))
            let scaledH = max(1, Int((CGFloat(cgImage.height) * ratio).rounded()))
            if let downsampled = resizeCGImage(cgImage, width: scaledW, height: scaledH, colorSpace: targetColorSpace) {
                src = downsampled
                effectiveScale = resolvedScale * ratio
            }
        }

        let pad = (clampedPadding * effectiveScale).rounded()
        let shadow = clampedShadow * effectiveScale
        let chromeH = config.showWindowChrome ? (28.0 * effectiveScale).rounded() : 0

        let cardW = CGFloat(src.width)
        let cardH = CGFloat(src.height) + chromeH
        let radius = min(clampedCorner * effectiveScale, min(cardW, cardH) * 0.5)

        var canvasW = max(2, cardW + pad * 2)
        var canvasH = max(2, cardH + pad * 2)

        if let targetRatio = config.aspectRatio.numericRatio, targetRatio > 0 {
            let currentRatio = canvasW / canvasH
            if currentRatio < targetRatio {
                canvasW = (canvasH * targetRatio).rounded()
            } else if currentRatio > targetRatio {
                canvasH = (canvasW / targetRatio).rounded()
            }
        }

        let intW = max(2, min(targetCap, Int(canvasW.rounded())))
        let intH = max(2, min(targetCap, Int(canvasH.rounded())))

        func makeContext(space: CGColorSpace) -> CGContext? {
            CGContext(
                data: nil,
                width: intW,
                height: intH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }

        guard let ctx = makeContext(space: targetColorSpace) ?? {
            let fallback = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            targetColorSpace = fallback
            return makeContext(space: fallback)
        }() else {
            return nil
        }

        let colorSpace = targetColorSpace
        let fullRect = CGRect(x: 0, y: 0, width: CGFloat(intW), height: CGFloat(intH))

        // 1. Background gradient (or transparent)
        if config.preset != .transparent {
            let cgColors = config.preset.previewColorsHex.compactMap { parseHexCGColor($0, in: colorSpace) }
            if cgColors.count >= 2,
               let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors as CFArray, locations: nil) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: fullRect.maxY),
                    end: CGPoint(x: fullRect.maxX, y: 0),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            } else if let solid = cgColors.first {
                ctx.setFillColor(solid)
                ctx.fill(fullRect)
            }

            // Subtle diagonal sheen
            if let c1 = CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.14]),
               let c2 = CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.0]),
               let sheen = CGGradient(colorsSpace: colorSpace, colors: [c1, c2] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    sheen,
                    startCenter: CGPoint(x: fullRect.width * 0.18, y: fullRect.height * 0.84),
                    startRadius: 0,
                    endCenter: CGPoint(x: fullRect.width * 0.18, y: fullRect.height * 0.84),
                    endRadius: max(fullRect.width, fullRect.height) * 0.72,
                    options: []
                )
            }
        }

        // 2. Centered screenshot card + drop shadow (transparency layer preserves PNG alpha and avoids dark corner fringes)
        let cardOriginX = ((CGFloat(intW) - cardW) * 0.5).rounded()
        let cardOriginY = ((CGFloat(intH) - cardH) * 0.5).rounded()
        let cardRect = CGRect(x: cardOriginX, y: cardOriginY, width: cardW, height: cardH)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        ctx.saveGState()
        if shadow > 0.5, let shadowColor = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.42]) {
            ctx.setShadow(offset: CGSize(width: 0, height: -shadow * 0.35), blur: shadow, color: shadowColor)
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)

        ctx.addPath(cardPath)
        ctx.clip()

        if config.showWindowChrome && chromeH >= 6 {
            let barRect = CGRect(x: cardRect.minX, y: cardRect.maxY - chromeH, width: cardW, height: chromeH)
            if let barColor = config.darkWindowChrome
                ? CGColor(colorSpace: colorSpace, components: [0.12, 0.13, 0.16, 1])
                : CGColor(colorSpace: colorSpace, components: [0.95, 0.95, 0.97, 1]) {
                ctx.setFillColor(barColor)
                ctx.fill(barRect)
            }

            // Traffic lights (scale proportionally with downsampled chromeH and skip if too tiny)
            let dotR = min(5.5 * effectiveScale, chromeH * 0.24)
            let dotY = barRect.midY
            let startX = barRect.minX + 16.0 * effectiveScale
            let spacing = 18.0 * effectiveScale
            if dotR >= 1.2 && cardW >= (16.0 * effectiveScale + spacing * 2 + dotR * 2) {
                let dotHexes = ["#ff5f57", "#febc2e", "#28c840"]
                for (idx, hex) in dotHexes.enumerated() {
                    if let c = parseHexCGColor(hex, in: colorSpace) {
                        ctx.setFillColor(c)
                        let cx = startX + CGFloat(idx) * spacing
                        ctx.fillEllipse(in: CGRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2))
                    }
                }
            }
        }

        let imageRect = CGRect(x: cardRect.minX, y: cardRect.minY, width: CGFloat(src.width), height: CGFloat(src.height))
        ctx.interpolationQuality = .high
        ctx.draw(src, in: imageRect)

        ctx.endTransparencyLayer()
        ctx.restoreGState()

        // 3. Subtle inner highlight hairline
        ctx.saveGState()
        if let borderColor = config.preset == .warmPaper
            ? CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.10])
            : CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.18]) {
            ctx.setStrokeColor(borderColor)
            ctx.setLineWidth(max(1.0, effectiveScale))
            ctx.addPath(cardPath)
            ctx.strokePath()
        }
        ctx.restoreGState()

        return ctx.makeImage()
    }

    private static func resizeCGImage(_ source: CGImage, width: Int, height: Int, colorSpace: CGColorSpace) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) ?? CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private static func parseHexCGColor(_ hex: String, in colorSpace: CGColorSpace) -> CGColor? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let int = UInt64(cleaned, radix: 16) else { return nil }
        let r = CGFloat((int >> 16) & 0xff) / 255.0
        let g = CGFloat((int >> 8) & 0xff) / 255.0
        let b = CGFloat(int & 0xff) / 255.0
        return CGColor(colorSpace: colorSpace, components: [r, g, b, 1.0])
    }
}

// MARK: - Smart Sensitive Data Auto-Redaction Detector

public enum SensitiveMatchKind: String, Sendable, CaseIterable {
    case apiKey
    case jwt
    case email
    case phone
    case ipv4
    case cardNumber
}

public struct SensitiveMatch: Equatable, Sendable {
    public let kind: SensitiveMatchKind
    public let matchedText: String
    public let range: Range<String.Index>

    public init(kind: SensitiveMatchKind, matchedText: String, range: Range<String.Index>) {
        self.kind = kind
        self.matchedText = matchedText
        self.range = range
    }
}

/// Detects PII and secret tokens in OCR text strings for one-click screenshot redaction.
public enum SensitiveDataDetector {
    private static let jwtRegex = try! NSRegularExpression(pattern: #"eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#)
    private static let apiKeyRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])(?:(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{16,}|sk-[A-Za-z0-9_-]{16,}|github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_-]{20,}|(?:AKIA|ASIA)[0-9A-Z]{16}|xox[baprs]-[0-9A-Za-z-]{16,})"#)
    private static let bearerRegex = try! NSRegularExpression(pattern: #"Bearer\s+([A-Za-z0-9._~+/=-]{16,})"#, options: [.caseInsensitive])
    private static let emailRegex = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)
    private static let cnPhoneRegex = try! NSRegularExpression(pattern: #"(?<!\d)(?:\+?86[\s-]?)?1[3-9]\d{9}(?!\d)"#)
    private static let e164PhoneRegex = try! NSRegularExpression(pattern: #"(?<!\d)\+[1-9]\d{9,14}(?!\d)"#)
    private static let intlPhoneRegex = try! NSRegularExpression(pattern: #"(?<!\d)(?:\+\d{1,3}[\s-]?(?:\(\d{3}\)|\d{3})[\s-]?\d{3,4}[\s-]?\d{4}|\(\d{3}\)[\s-]?\d{3,4}[\s-]?\d{4}|\d{3}-\d{3,4}-\d{4})(?!\d)"#)
    private static let ipv4Regex = try! NSRegularExpression(pattern: #"(?<![\dA-Za-z.])(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?![\d.])"#)
    private static let cardRegex = try! NSRegularExpression(pattern: #"(?<!\d)(?:\d[ -]?){14,18}\d(?!\d)"#)

    private static let nonEmailAssetExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "svg", "heic", "tiff", "tif", "ico", "pdf", "bmp", "avif"
    ]

    public static func detect(in text: String) -> [SensitiveMatch] {
        guard !text.isEmpty else { return [] }
        let fullNSRange = NSRange(text.startIndex..<text.endIndex, in: text)

        var candidates: [(kind: SensitiveMatchKind, priority: Int, nsRange: NSRange)] = []

        func collect(_ regex: NSRegularExpression, kind: SensitiveMatchKind, priority: Int, group: Int = 0, filter: ((String) -> Bool)? = nil) {
            for match in regex.matches(in: text, range: fullNSRange) {
                let ns = match.range(at: group)
                guard ns.location != NSNotFound, let r = Range(ns, in: text) else { continue }
                let substr = String(text[r])
                if let filter, !filter(substr) { continue }
                candidates.append((kind, priority, ns))
            }
        }

        collect(jwtRegex, kind: .jwt, priority: 6)
        collect(apiKeyRegex, kind: .apiKey, priority: 5)
        collect(bearerRegex, kind: .apiKey, priority: 5, group: 1)
        collect(emailRegex, kind: .email, priority: 4) { isPlausibleEmail($0) }
        collect(cardRegex, kind: .cardNumber, priority: 4) { isPlausibleCardNumber($0) }
        collect(cnPhoneRegex, kind: .phone, priority: 3)
        collect(e164PhoneRegex, kind: .phone, priority: 3)
        collect(intlPhoneRegex, kind: .phone, priority: 3)
        collect(ipv4Regex, kind: .ipv4, priority: 2) { $0 != "0.0.0.0" }

        // Sort by priority desc, length desc, start location asc so longer/stronger matches win overlaps
        candidates.sort {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            if $0.nsRange.length != $1.nsRange.length { return $0.nsRange.length > $1.nsRange.length }
            return $0.nsRange.location < $1.nsRange.location
        }

        var acceptedRanges: [NSRange] = []
        var results: [SensitiveMatch] = []
        for item in candidates {
            let overlaps = acceptedRanges.contains { NSIntersectionRange($0, item.nsRange).length > 0 }
            guard !overlaps, let swiftRange = Range(item.nsRange, in: text) else { continue }
            acceptedRanges.append(item.nsRange)
            results.append(SensitiveMatch(kind: item.kind, matchedText: String(text[swiftRange]), range: swiftRange))
        }

        results.sort { $0.range.lowerBound < $1.range.lowerBound }
        return results
    }

    private static func isPlausibleEmail(_ candidate: String) -> Bool {
        guard let atIdx = candidate.lastIndex(of: "@") else { return false }
        let domain = candidate[candidate.index(after: atIdx)...].lowercased()
        if let dotIdx = domain.lastIndex(of: ".") {
            let tld = String(domain[domain.index(after: dotIdx)...])
            if nonEmailAssetExtensions.contains(tld) { return false }
        }
        if domain.hasPrefix("1x.") || domain.hasPrefix("2x.") || domain.hasPrefix("3x.") || domain.hasPrefix("4x.") {
            return false
        }
        return true
    }

    private static func isPlausibleCardNumber(_ raw: String) -> Bool {
        let digits = raw.compactMap(\.wholeNumberValue)
        guard (15...19).contains(digits.count) else { return false }
        // Reject all-identical digits like 0000 0000 0000 0000
        if Set(digits).count <= 1 { return false }

        // Require known payment network BIN prefix
        let d0 = digits[0]
        let p2 = d0 * 10 + digits[1]
        let p4 = d0 * 1000 + digits[1] * 100 + digits[2] * 10 + digits[3]
        let validBIN: Bool = {
            switch digits.count {
            case 15:
                return p2 == 34 || p2 == 37 // Amex
            case 16:
                return d0 == 4 // Visa
                    || (51...55).contains(p2) // Mastercard
                    || (2221...2720).contains(p4) // Mastercard 2-series
                    || p2 == 62 // UnionPay
                    || p4 == 6011 || p2 == 65 // Discover
                    || (3528...3589).contains(p4) // JCB
            case 17...19:
                return p2 == 62 // UnionPay
            default:
                return false
            }
        }()
        guard validBIN else { return false }

        var sum = 0
        for (idx, d) in digits.reversed().enumerated() {
            if idx % 2 == 1 {
                let doubled = d * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += d
            }
        }
        return sum % 10 == 0
    }
}
