#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])

func renderIconPNGData(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: pixelSize,
              height: pixelSize,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        return nil
    }

    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let squircleRect = rect.insetBy(dx: inset, dy: inset)
    let cornerRadius = squircleRect.width * 0.225

    let bgPath = CGPath(roundedRect: squircleRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(colorSpace: colorSpace, components: [0.11, 0.19, 0.48, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.24, 0.32, 0.82, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.06, 0.56, 0.96, 1.0])!
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.5, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: squircleRect.minX, y: squircleRect.maxY),
            end: CGPoint(x: squircleRect.maxX, y: squircleRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Inner subtle highlight border
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.25])!)
    ctx.setLineWidth(max(1.0, size * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    // 2x2 Bento modules emblem
    let gridMargin = squircleRect.width * 0.22
    let gridRect = squircleRect.insetBy(dx: gridMargin, dy: gridMargin)
    let gap = gridRect.width * 0.12
    let cellSize = (gridRect.width - gap) / 2.0
    let cellRadius = cellSize * 0.28

    let cells: [(CGFloat, CGFloat, [CGFloat])] = [
        (0, cellSize + gap, [1.0, 1.0, 1.0, 0.96]),
        (cellSize + gap, cellSize + gap, [0.42, 0.90, 1.0, 0.96]),
        (0, 0, [0.65, 0.82, 1.0, 0.92]),
        (cellSize + gap, 0, [1.0, 1.0, 1.0, 0.96])
    ]

    for (ox, oy, rgba) in cells {
        let cellRect = CGRect(
            x: gridRect.minX + ox,
            y: gridRect.minY + oy,
            width: cellSize,
            height: cellSize
        )
        let cellPath = CGPath(roundedRect: cellRect, cornerWidth: cellRadius, cornerHeight: cellRadius, transform: nil)
        ctx.addPath(cellPath)
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: rgba)!)
        ctx.fillPath()
    }

    guard let cgImage = ctx.makeImage() else { return nil }
    let mutableData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return mutableData as Data
}

// Standard Apple ICNS PNG chunk types
let chunksSpec: [(String, Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("icp6", 64),   // 64x64
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

func appendBigEndianUInt32(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var bodyData = Data()
for (tag, px) in chunksSpec {
    guard let png = renderIconPNGData(pixelSize: px) else {
        fputs("Failed to render \(tag) (\(px)px)\n", stderr)
        exit(1)
    }
    bodyData.append(contentsOf: tag.utf8)
    appendBigEndianUInt32(&bodyData, UInt32(8 + png.count))
    bodyData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
appendBigEndianUInt32(&icnsData, UInt32(8 + bodyData.count))
icnsData.append(bodyData)

try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icnsData.write(to: outputURL, options: .atomic)
