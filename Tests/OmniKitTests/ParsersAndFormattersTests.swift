import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import OmniKitCore

final class ParsersAndFormattersTests: XCTestCase {
    func testLsofPortParser() {
        let sample = """
        COMMAND     PID   USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
        node      12345 demo   21u  IPv4 0x1234567890abcdef      0t0  TCP 127.0.0.1:3000 (LISTEN)
        Python\\x20Server 54321 demo 8u IPv6 0xabcdef123456 0t0 TCP *:8080 (LISTEN)
        node      12345 demo   21u  IPv4 0x1234567890abcdef      0t0  TCP 127.0.0.1:3000 (LISTEN)
        """
        let ports = PortScanner.parseLsofOutput(sample)
        XCTAssertEqual(ports.count, 2)
        XCTAssertEqual(ports[0].port, 3000)
        XCTAssertEqual(ports[0].processName, "node")
        XCTAssertEqual(ports[1].port, 8080)
        XCTAssertEqual(ports[1].processName, "Python Server")
    }

    func testHostsComposeAndStrip() {
        let systemHosts = """
        127.0.0.1 localhost
        ::1 localhost

        # >>> OmniKit Managed Profiles Begin
        127.0.0.1 old.local
        # <<< OmniKit Managed Profiles End
        """
        let profiles = [
            HostsProfile(name: "Dev", content: "127.0.0.1 api.dev.local", isEnabled: true),
            HostsProfile(name: "Off", content: "127.0.0.1 off.local", isEnabled: false)
        ]

        let composed = HostsStore.composeHostsContent(baseSystemHosts: systemHosts, profiles: profiles)
        XCTAssertTrue(composed.contains("127.0.0.1 localhost"))
        XCTAssertTrue(composed.contains("127.0.0.1 api.dev.local"))
        XCTAssertFalse(composed.contains("old.local"))
        XCTAssertFalse(composed.contains("off.local"))
    }

    func testMetricsFormatter() {
        XCTAssertEqual(SystemMetricsFormatter.formatBytes(1024 * 1024 * 512), "512 MB")
        XCTAssertEqual(SystemMetricsFormatter.formatRate(1024 * 1024 * 2.5), "2.5 MB/s")
        XCTAssertEqual(SystemMetricsFormatter.formatCountdown(3665), "1:01:05")
        XCTAssertEqual(SystemMetricsFormatter.formatCountdown(65), "01:05")
    }

    func testImageOptimizerRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitImgTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let inputURL = tempDir.appendingPathComponent("sample.png")
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 200,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to create CGContext")
            return
        }
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let cgImage = try XCTUnwrap(ctx.makeImage())

        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(inputURL as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let result = try ImageOptimizerEngine.optimize(
            inputURL: inputURL,
            outputDirectory: tempDir,
            format: .jpeg,
            quality: 0.8,
            maxDimension: 100
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.outputURL.path))
        XCTAssertEqual(result.width, 100)
        XCTAssertEqual(result.height, 50)
    }
}
