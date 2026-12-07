import CoreGraphics
import Foundation

/// Vertical image stitcher resilient to moving scrollbars, sticky headers/footers, and subpixel antialiasing.
public final class ScrollStitchEngine {
    public let width: Int
    public private(set) var height: Int = 0
    public private(set) var frameCount: Int = 0

    private let maxHeight: Int
    private let sampleColumns = 64
    private let rowBytes: Int

    private var bodyBytes: [UInt8] = []
    private var bodyRowCount: Int = 0
    private var bodyProfiles: [UInt8] = [] // bodyRowCount * sampleColumns
    private var bodyEnergies: [UInt16] = []

    private var lastFrameProfiles: [UInt8] = []
    private var lastFrameEnergies: [UInt16] = []
    private var lastFrameHeight: Int = 0

    private var footerBytes: [UInt8] = []
    private var footerHeight: Int = 0
    private var hasTrimmedInitialFooter: Bool = false

    private struct RasterizedFrame {
        let width: Int
        let height: Int
        let bytes: [UInt8]
        let profiles: [UInt8]
        let energies: [UInt16]
    }

    public init?(firstFrame: CGImage, maxHeight: Int = 24_000) {
        self.maxHeight = maxHeight
        guard firstFrame.width >= 24, firstFrame.height >= 24 else { return nil }
        self.width = firstFrame.width
        self.rowBytes = firstFrame.width * 4
        guard let raster = Self.rasterize(firstFrame, sampleColumns: sampleColumns) else { return nil }

        bodyBytes = raster.bytes
        bodyProfiles = raster.profiles
        bodyEnergies = raster.energies
        bodyRowCount = raster.height

        lastFrameProfiles = raster.profiles
        lastFrameEnergies = raster.energies
        lastFrameHeight = raster.height

        height = raster.height
        frameCount = 1
    }

    /// Appends the next frame and returns the number of newly added body rows (0 if static or unalignable).
    @discardableResult
    public func append(frame: CGImage) -> Int {
        guard frame.width == width, frame.height >= 24 else { return 0 }
        guard bodyRowCount < maxHeight else { return 0 }
        guard let curr = Self.rasterize(frame, sampleColumns: sampleColumns) else { return 0 }

        if isFrameMostlyStatic(curr: curr) {
            return 0
        }

        let (stickyTop, stickyBottom) = detectStickyBands(curr: curr)

        if stickyBottom >= 8, !hasTrimmedInitialFooter, bodyRowCount > stickyBottom + 16 {
            let trimRows = stickyBottom
            bodyBytes.removeLast(trimRows * rowBytes)
            bodyProfiles.removeLast(trimRows * sampleColumns)
            bodyEnergies.removeLast(trimRows)
            bodyRowCount -= trimRows
            hasTrimmedInitialFooter = true
        }

        if stickyBottom >= 8 {
            footerHeight = stickyBottom
            let startOffset = (curr.height - stickyBottom) * rowBytes
            footerBytes = Array(curr.bytes[startOffset...])
        }

        let bodyTop = stickyTop
        let bodyBottom = curr.height - stickyBottom
        let currBodyHeight = bodyBottom - bodyTop
        guard currBodyHeight >= 20, bodyRowCount >= 20 else {
            updateLastFrame(curr)
            return 0
        }

        let maxOverlap = min(bodyRowCount, currBodyHeight)
        let minOverlap = max(12, min(40, currBodyHeight / 6))
        guard maxOverlap >= minOverlap else {
            updateLastFrame(curr)
            return 0
        }

        var bestOverlap: Int?
        var bestMAD: Double = .greatestFiniteMagnitude

        for candidate in stride(from: maxOverlap, through: minOverlap, by: -1) {
            guard let mad = overlapMAD(
                currProfiles: curr.profiles,
                currEnergies: curr.energies,
                currBodyTop: bodyTop,
                overlap: candidate
            ) else {
                continue
            }
            if mad <= 2.5 {
                bestOverlap = candidate
                bestMAD = mad
                break
            }
            if mad < bestMAD {
                bestMAD = mad
                bestOverlap = candidate
            }
        }

        guard let overlap = bestOverlap, bestMAD <= 7.5 else {
            updateLastFrame(curr)
            return 0
        }

        let newRows = currBodyHeight - overlap
        guard newRows > 0 else {
            updateLastFrame(curr)
            return 0
        }

        let allowedNew = min(newRows, max(0, maxHeight - bodyRowCount))
        guard allowedNew > 0 else { return 0 }

        let appendStartRow = bodyTop + overlap
        let appendEndRow = appendStartRow + allowedNew
        bodyBytes.append(contentsOf: curr.bytes[(appendStartRow * rowBytes)..<(appendEndRow * rowBytes)])
        bodyProfiles.append(contentsOf: curr.profiles[(appendStartRow * sampleColumns)..<(appendEndRow * sampleColumns)])
        bodyEnergies.append(contentsOf: curr.energies[appendStartRow..<appendEndRow])
        bodyRowCount += allowedNew

        updateLastFrame(curr)
        height = bodyRowCount + footerHeight
        frameCount += 1
        return allowedNew
    }

    public func makeImage() -> CGImage? {
        let totalHeight = bodyRowCount + footerHeight
        guard width > 0, totalHeight > 0 else { return nil }
        var combined = bodyBytes
        if footerHeight > 0 && footerBytes.count == footerHeight * rowBytes {
            combined.append(contentsOf: footerBytes)
        }
        return combined.withUnsafeMutableBytes { raw -> CGImage? in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: totalHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: rowBytes,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            return ctx.makeImage()
        }
    }

    private func updateLastFrame(_ curr: RasterizedFrame) {
        lastFrameProfiles = curr.profiles
        lastFrameEnergies = curr.energies
        lastFrameHeight = curr.height
    }

    private func isFrameMostlyStatic(curr: RasterizedFrame) -> Bool {
        guard lastFrameHeight == curr.height else { return false }
        var changedRows = 0
        let sampleStride = max(1, curr.height / 48)
        var checked = 0
        var y = 0
        while y < curr.height {
            checked += 1
            if rowMAD(a: lastFrameProfiles, aRow: y, b: curr.profiles, bRow: y) > 2.2 {
                changedRows += 1
            }
            y += sampleStride
        }
        guard checked > 0 else { return true }
        return Double(changedRows) / Double(checked) < 0.03
    }

    private func detectStickyBands(curr: RasterizedFrame) -> (top: Int, bottom: Int) {
        let commonH = min(lastFrameHeight, curr.height)
        let maxTop = min(commonH / 3, 280)
        var topMatch = 0
        while topMatch < maxTop {
            if rowMAD(a: lastFrameProfiles, aRow: topMatch, b: curr.profiles, bRow: topMatch) <= 3.0 {
                topMatch += 1
            } else {
                break
            }
        }
        let stickyTop: Int
        if topMatch >= 8, hasAnyTexture(energies: curr.energies, range: 0..<topMatch) {
            stickyTop = topMatch
        } else {
            stickyTop = 0
        }

        let maxBottom = min((commonH - stickyTop) / 3, 180)
        var bottomMatch = 0
        while bottomMatch < maxBottom {
            let prevY = lastFrameHeight - 1 - bottomMatch
            let currY = curr.height - 1 - bottomMatch
            if rowMAD(a: lastFrameProfiles, aRow: prevY, b: curr.profiles, bRow: currY) <= 3.0 {
                bottomMatch += 1
            } else {
                break
            }
        }
        let bottomStart = curr.height - bottomMatch
        let stickyBottom: Int
        if bottomMatch >= 8, hasAnyTexture(energies: curr.energies, range: bottomStart..<curr.height) {
            stickyBottom = bottomMatch
        } else {
            stickyBottom = 0
        }

        return (stickyTop, stickyBottom)
    }

    private func hasAnyTexture(energies: [UInt16], range: Range<Int>) -> Bool {
        guard !range.isEmpty else { return false }
        var total = 0
        for row in range {
            total += Int(energies[row])
        }
        return (Double(total) / Double(range.count)) >= 2.0
    }

    private func overlapMAD(
        currProfiles: [UInt8],
        currEnergies: [UInt16],
        currBodyTop: Int,
        overlap: Int
    ) -> Double? {
        let accStart = bodyRowCount - overlap

        // Stage 1: coarse evenly-spaced 16-row check for rapid rejection
        let coarseCount = min(16, overlap)
        var coarseSum = 0.0
        for s in 0..<coarseCount {
            let i = (s * (overlap - 1)) / max(1, coarseCount - 1)
            coarseSum += rowMAD(a: bodyProfiles, aRow: accStart + i, b: currProfiles, bRow: currBodyTop + i)
        }
        if (coarseSum / Double(coarseCount)) > 9.5 {
            return nil
        }

        // Stage 2: denser verification (up to 72 rows) + energy guard against flat bands
        let fineCount = min(72, overlap)
        var fineSum = 0.0
        var energySum = 0
        for s in 0..<fineCount {
            let i = (s * (overlap - 1)) / max(1, fineCount - 1)
            let accRow = accStart + i
            let currRow = currBodyTop + i
            fineSum += rowMAD(a: bodyProfiles, aRow: accRow, b: currProfiles, bRow: currRow)
            energySum += Int(currEnergies[currRow])
        }
        let mad = fineSum / Double(fineCount)
        let meanEnergy = Double(energySum) / Double(fineCount)
        if meanEnergy < 1.5 && mad > 2.0 {
            return nil
        }
        // Reject trivial overlap that only covers blank padding when another textured row differs
        if meanEnergy < 0.8 && overlap < 48 {
            return nil
        }
        return mad
    }

    private func rowMAD(a: [UInt8], aRow: Int, b: [UInt8], bRow: Int) -> Double {
        let aBase = aRow * sampleColumns
        let bBase = bRow * sampleColumns
        var diff = 0
        for k in 0..<sampleColumns {
            diff += abs(Int(a[aBase + k]) - Int(b[bBase + k]))
        }
        return Double(diff) / Double(sampleColumns)
    }

    private static func rasterize(_ image: CGImage, sampleColumns: Int) -> RasterizedFrame? {
        let width = image.width
        let height = image.height
        let rowBytes = width * 4
        var bytes = [UInt8](repeating: 0, count: rowBytes * height)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: rowBytes,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }

        // Exclude left gutter & right scrollbar area (~28px max) so scrollbar movement never breaks row overlap
        let leftPad = min(8, max(0, width / 20))
        let rightPad = min(28, max(0, width / 8))
        let usableWidth = max(1, width - leftPad - rightPad)

        var sampleXs = [Int](repeating: 0, count: sampleColumns)
        for k in 0..<sampleColumns {
            sampleXs[k] = leftPad + (k * max(0, usableWidth - 1)) / max(1, sampleColumns - 1)
        }

        var profiles = [UInt8](repeating: 0, count: height * sampleColumns)
        var energies = [UInt16](repeating: 0, count: height)

        for y in 0..<height {
            let srcRow = y * rowBytes
            let dstRow = y * sampleColumns
            var prevLuma = 0
            var rowEnergy = 0
            for k in 0..<sampleColumns {
                let offset = srcRow + sampleXs[k] * 4
                let r = Int(bytes[offset])
                let g = Int(bytes[offset + 1])
                let b = Int(bytes[offset + 2])
                let luma = (54 * r + 183 * g + 19 * b) >> 8
                profiles[dstRow + k] = UInt8(luma)
                if k > 0 {
                    rowEnergy += abs(luma - prevLuma)
                }
                prevLuma = luma
            }
            energies[y] = UInt16(min(65535, rowEnergy / max(1, sampleColumns - 1)))
        }

        return RasterizedFrame(
            width: width,
            height: height,
            bytes: bytes,
            profiles: profiles,
            energies: energies
        )
    }
}
