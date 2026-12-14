import AppKit
import Foundation
import PDFKit

public struct PDFDocumentInfo: Identifiable, Sendable, Equatable {
    public var id: String { url.path }
    public let url: URL
    public let fileName: String
    public let pageCount: Int
    public let fileSizeBytes: Int64
    public let title: String?

    public init(url: URL, fileName: String, pageCount: Int, fileSizeBytes: Int64, title: String?) {
        self.url = url
        self.fileName = fileName
        self.pageCount = pageCount
        self.fileSizeBytes = fileSizeBytes
        self.title = title
    }
}

public enum PDFToolsError: LocalizedError, Equatable {
    case emptyInput
    case unreadablePDF(String)
    case invalidPageRange(String)
    case unreadableImage(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return OmniL10n.loc("请先选择至少一个输入文件")
        case .unreadablePDF(let name):
            return OmniL10n.locf("无法读取 PDF 文件：%@", "\(name)")
        case .invalidPageRange(let detail):
            return OmniL10n.locf("页码范围无效：%@", "\(detail)")
        case .unreadableImage(let name):
            return OmniL10n.locf("无法读取图片文件：%@", "\(name)")
        case .writeFailed(let detail):
            return OmniL10n.locf("写入输出文件失败：%@", "\(detail)")
        }
    }
}

/// Pure native PDFKit engine for inspecting, merging, splitting, converting images <-> PDF.
public enum PDFToolsEngine {
    /// Parses 1-based inclusive expressions such as "1-3, 5, 8-10". Empty returns all pages.
    public static func parsePageRange(_ expression: String, pageCount: Int) throws -> [Int] {
        guard pageCount > 0 else {
            throw PDFToolsError.invalidPageRange(OmniL10n.loc("文档页数为 0"))
        }
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Array(1...pageCount)
        }

        var pages: [Int] = []
        let segments = trimmed.split(separator: ",")
        for rawSeg in segments {
            let seg = rawSeg.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !seg.isEmpty else { continue }
            if seg.contains("-") {
                let bounds = seg.split(separator: "-", omittingEmptySubsequences: false).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
                guard bounds.count == 2,
                      let start = Int(bounds[0]),
                      let end = Int(bounds[1]),
                      start >= 1,
                      end >= start,
                      end <= pageCount else {
                    throw PDFToolsError.invalidPageRange(OmniL10n.locf("无效区间 '%@'（总页数 %@）", "\(seg)", "\(pageCount)"))
                }
                for p in start...end {
                    pages.append(p)
                }
            } else {
                guard let single = Int(seg), single >= 1, single <= pageCount else {
                    throw PDFToolsError.invalidPageRange(OmniL10n.locf("无效页码 '%@'（总页数 %@）", "\(seg)", "\(pageCount)"))
                }
                pages.append(single)
            }
        }

        guard !pages.isEmpty else {
            throw PDFToolsError.invalidPageRange(OmniL10n.loc("未解析出任何有效页码"))
        }
        return pages
    }

    public static func inspectPDF(url: URL) -> PDFDocumentInfo? {
        guard let doc = PDFDocument(url: url) else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let rawTitle = doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        let title = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        return PDFDocumentInfo(
            url: url,
            fileName: url.lastPathComponent,
            pageCount: doc.pageCount,
            fileSizeBytes: size,
            title: (title?.isEmpty == true) ? nil : title
        )
    }

    @discardableResult
    public static func mergePDFs(urls: [URL], outputURL: URL) throws -> Int {
        guard !urls.isEmpty else { throw PDFToolsError.emptyInput }
        let outDoc = PDFDocument()
        for url in urls {
            guard let doc = PDFDocument(url: url) else {
                throw PDFToolsError.unreadablePDF(url.lastPathComponent)
            }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i)?.copy() as? PDFPage {
                    outDoc.insert(page, at: outDoc.pageCount)
                } else if let page = doc.page(at: i) {
                    outDoc.insert(page, at: outDoc.pageCount)
                }
            }
        }
        guard outDoc.write(to: outputURL) else {
            throw PDFToolsError.writeFailed(outputURL.path)
        }
        return outDoc.pageCount
    }

    @discardableResult
    public static func extractPages(from sourceURL: URL, pageRange: String, outputURL: URL) throws -> Int {
        guard let doc = PDFDocument(url: sourceURL) else {
            throw PDFToolsError.unreadablePDF(sourceURL.lastPathComponent)
        }
        let pageNumbers = try parsePageRange(pageRange, pageCount: doc.pageCount)
        let outDoc = PDFDocument()
        for oneBased in pageNumbers {
            guard let page = doc.page(at: oneBased - 1) else { continue }
            if let copied = page.copy() as? PDFPage {
                outDoc.insert(copied, at: outDoc.pageCount)
            } else {
                outDoc.insert(page, at: outDoc.pageCount)
            }
        }
        guard outDoc.write(to: outputURL) else {
            throw PDFToolsError.writeFailed(outputURL.path)
        }
        return outDoc.pageCount
    }

    @discardableResult
    public static func imagesToPDF(imageURLs: [URL], outputURL: URL) throws -> Int {
        guard !imageURLs.isEmpty else { throw PDFToolsError.emptyInput }
        let outDoc = PDFDocument()
        for url in imageURLs {
            guard let image = NSImage(contentsOf: url),
                  let page = PDFPage(image: image) else {
                throw PDFToolsError.unreadableImage(url.lastPathComponent)
            }
            outDoc.insert(page, at: outDoc.pageCount)
        }
        guard outDoc.write(to: outputURL) else {
            throw PDFToolsError.writeFailed(outputURL.path)
        }
        return outDoc.pageCount
    }

    @discardableResult
    public static func exportPagesAsPNG(
        from sourceURL: URL,
        pageRange: String?,
        outputDirectory: URL,
        scale: CGFloat = 2.0
    ) throws -> [URL] {
        guard let doc = PDFDocument(url: sourceURL) else {
            throw PDFToolsError.unreadablePDF(sourceURL.lastPathComponent)
        }
        let pages = try parsePageRange(pageRange ?? "", pageCount: doc.pageCount)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        var exported: [URL] = []

        for oneBased in pages {
            guard let page = doc.page(at: oneBased - 1) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let normalizedRot = ((page.rotation % 360) + 360) % 360
            let swapAxes = normalizedRot == 90 || normalizedRot == 270
            let displaySizePoints = swapAxes
                ? CGSize(width: bounds.height, height: bounds.width)
                : bounds.size
            let width = max(1, Int((displaySizePoints.width * scale).rounded()))
            let height = max(1, Int((displaySizePoints.height * scale).rounded()))

            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                throw PDFToolsError.writeFailed(OmniL10n.loc("无法创建位图上下文"))
            }

            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)
            let drawTransform = page.transform(for: .mediaBox)
            ctx.concatenate(drawTransform)
            page.draw(with: .mediaBox, to: ctx)
            ctx.restoreGState()

            guard let cgImg = ctx.makeImage() else {
                throw PDFToolsError.writeFailed(OmniL10n.locf("渲染第 %@ 页失败", "\(oneBased)"))
            }
            let rep = NSBitmapImageRep(cgImage: cgImg)
            guard let pngData = rep.representation(using: .png, properties: [:]) else {
                throw PDFToolsError.writeFailed(OmniL10n.loc("PNG 编码失败"))
            }

            let outFile = outputDirectory.appendingPathComponent("\(baseName)_page_\(String(format: "%03d", oneBased)).png")
            try pngData.write(to: outFile, options: .atomic)
            exported.append(outFile)
        }

        return exported
    }

    public static func extractText(
        from sourceURL: URL,
        pageRangeSpec: String? = nil,
        maxCharacters: Int = 12_000
    ) throws -> String {
        guard let doc = PDFDocument(url: sourceURL) else {
            throw PDFToolsError.unreadablePDF(sourceURL.lastPathComponent)
        }
        let pages: [Int]
        let trimmedRange = pageRangeSpec?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedRange.isEmpty {
            pages = doc.pageCount > 0 ? Array(1...doc.pageCount) : []
        } else {
            pages = try parsePageRange(trimmedRange, pageCount: doc.pageCount)
        }

        var parts: [String] = []
        var total = 0
        for oneBased in pages {
            guard let page = doc.page(at: oneBased - 1) else { continue }
            let raw = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let section = "[Page \(oneBased)]\n\(raw)"
            if total + section.count > maxCharacters {
                let remaining = max(0, maxCharacters - total)
                if remaining > 40 {
                    parts.append(String(section.prefix(remaining)) + "\n…")
                }
                break
            }
            parts.append(section)
            total += section.count
        }
        return parts.joined(separator: "\n\n")
    }
}
