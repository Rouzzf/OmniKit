import Foundation
@testable import OmniKitCore
import XCTest

final class FullAuditRegressionTests: XCTestCase {

    // MARK: - HTTPPacketParser & CapturedExchange

    func testHTTPParserHandlesNonZeroDataSliceAndRawPercentPath() {
        let prefix = Data([0xAA, 0xBB, 0xCC])
        let http = Data("GET /api/v1/items%20test?q=a%2Bb HTTP/1.1\r\nHost: example.com:8443\r\nContent-Length: 4\r\n\r\nPING".utf8)
        let combined = prefix + http
        let slice = combined.dropFirst(3)

        let sep = HTTPPacketParser.findHeaderSeparator(in: slice)
        XCTAssertNotNil(sep)

        let head = HTTPPacketParser.parseRequestHead(slice)
        XCTAssertEqual(head?.method, "GET")
        XCTAssertEqual(head?.host, "example.com")
        XCTAssertEqual(head?.port, 8443)
        XCTAssertEqual(head?.path, "/api/v1/items%20test?q=a%2Bb")
        XCTAssertEqual(head?.contentLength, 4)
    }

    func testHTTPParserParsesIPv6HostPortAndRejectsOutOfRangePorts() {
        let ipv6Req = Data("CONNECT [::1]:8443 HTTP/1.1\r\nHost: [::1]:8443\r\n\r\n".utf8)
        let parsed6 = HTTPPacketParser.parseRequestHead(ipv6Req)
        XCTAssertEqual(parsed6?.host, "::1")
        XCTAssertEqual(parsed6?.port, 8443)
        XCTAssertEqual(parsed6?.isConnect, true)

        let bareV6 = Data("GET http://[2001:db8::1]/status HTTP/1.1\r\nHost: 2001:db8::1\r\n\r\n".utf8)
        let parsedBare = HTTPPacketParser.parseRequestHead(bareV6)
        XCTAssertEqual(parsedBare?.host, "2001:db8::1")
        XCTAssertEqual(parsedBare?.port, 80)

        let invalidPortReq = Data("GET / HTTP/1.1\r\nHost: example.com:99999\r\n\r\n".utf8)
        let parsedInvalid = HTTPPacketParser.parseRequestHead(invalidPortReq)
        XCTAssertNil(parsedInvalid)
    }

    func testHTTPParserEarliestHeaderSeparatorAndSafeChunkDecoding() {
        let lfFirst = Data("HTTP/1.1 200 OK\nContent-Length: 2\n\nOK\r\n\r\n".utf8)
        let sep = HTTPPacketParser.findHeaderSeparator(in: lfFirst)
        XCTAssertNotNil(sep)
        if let sep {
            XCTAssertEqual(String(data: lfFirst.prefix(sep.lowerBound), encoding: .utf8), "HTTP/1.1 200 OK\nContent-Length: 2")
        }

        let validChunked = Data("4\r\nOmni\r\n3\r\nKit\r\n0\r\n\r\n".utf8)
        XCTAssertEqual(String(data: HTTPPacketParser.decodeChunkedBody(validChunked), encoding: .utf8), "OmniKit")

        let negativeOrOverflowChunk = Data("-5\r\nhello\r\nFFFFFFFFFFFFFFFF\r\nworld\r\n0\r\n\r\n".utf8)
        XCTAssertEqual(HTTPPacketParser.decodeChunkedBody(negativeOrOverflowChunk), Data())
    }

    func testCapturedExchangeCurlQuotesAndIPv6AndRequestJSON() {
        let ex = CapturedExchange(
            method: "POST",
            scheme: "https",
            host: "2001:db8::1",
            port: 8443,
            path: "/v1/echo?x='1'",
            fullURL: "https://[2001:db8::1]:8443/v1/echo?x='1'",
            requestHeaders: [
                HTTPHeaderField(name: "Content-Type", value: "application/json"),
                HTTPHeaderField(name: "X-Quote", value: "a'b")
            ],
            requestBody: Data("{\"ok\":true}".utf8)
        )
        XCTAssertTrue(ex.isRequestJSON)
        let curl = ex.cURLCommand
        XCTAssertTrue(curl.contains("curl -X POST"))
        XCTAssertTrue(curl.contains("--data-raw '{\"ok\":true}'"))
        XCTAssertTrue(curl.contains("'https://[2001:db8::1]:8443/v1/echo?x='\\''1'\\'''"))
        XCTAssertTrue(curl.contains("-H 'X-Quote: a'\\''b'"))
    }

    // MARK: - NetworkDiagnosticsEngine & NetworkTrafficModels

    func testClassifyIPAndSplitEndpointEdgeCases() {
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("::ffff:127.0.0.1"), "🏠 本机回环")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("::ffff:192.168.1.25"), "🏢 局域网内网")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("fd12:3456:789a::1"), "🏢 局域网内网")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("fe80::1%en0"), "🔗 链路本地")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("2001:4860:4860::8888"), "🌐 Google DNS")
        XCTAssertNil(NetworkDiagnosticsEngine.classifyIP("2606:4700:4700::64"))
        XCTAssertNil(NetworkDiagnosticsEngine.classifyIP("not-an-ip.example.com"))

        let bareIPv6 = NetworkConnectionEntry.splitEndpoint("2001:db8::1")
        XCTAssertEqual(bareIPv6.address, "2001:db8::1")
        XCTAssertEqual(bareIPv6.port, 0)

        let bracketed = NetworkConnectionEntry.splitEndpoint("[2001:db8::1]:443")
        XCTAssertEqual(bracketed.address, "2001:db8::1")
        XCTAssertEqual(bracketed.port, 443)

        let dotPort = NetworkConnectionEntry.splitEndpoint("2001:db8::1.8080")
        XCTAssertEqual(dotPort.address, "2001:db8::1")
        XCTAssertEqual(dotPort.port, 8080)

        let badPort = NetworkConnectionEntry.splitEndpoint("127.0.0.1:70000")
        XCTAssertEqual(badPort.port, 0)
    }

    // MARK: - HostsStore & AppUninstallerEngine

    func testHostsComposeHandlesCRLFMultipleBlocksAndMarkerSanitization() {
        let begin = HostsStore.managedBeginMarker
        let end = HostsStore.managedEndMarker
        let dirtyBase = "127.0.0.1 localhost\r\n\(begin)\r\n1.2.3.4 stale.local\r\n\(end)\r\n\(begin)\r\n5.6.7.8 stale2.local\r\n\(end)\r\n::1 localhost\r\n"
        let profile = HostsProfile(
            name: "Dev\n\(end)",
            content: "127.0.0.1 api.dev.local\r\n\(end)\r\n127.0.0.2 web.dev.local",
            isEnabled: true
        )
        let composed = HostsStore.composeHostsContent(baseSystemHosts: dirtyBase, profiles: [profile])
        XCTAssertFalse(composed.contains("stale.local"))
        XCTAssertFalse(composed.contains("stale2.local"))
        XCTAssertFalse(composed.contains("\r"))
        XCTAssertTrue(composed.contains("127.0.0.1 api.dev.local"))
        XCTAssertTrue(composed.contains("127.0.0.2 web.dev.local"))
        let endMarkerCount = composed.components(separatedBy: end).count - 1
        XCTAssertEqual(endMarkerCount, 1)
    }

    func testAppUninstallerPrivilegedPathValidationAndApplePrefixGuard() throws {
        let valid = AppUninstallerEngine.validatedPrivilegedPaths([
            "/Library/Application Support/SomeTool",
            "/Library/../etc/passwd",
            "/Users/someone/Desktop",
            "/System/Library/CoreServices/Finder.app"
        ])
        XCTAssertEqual(valid, ["/Library/Application Support/SomeTool"])

        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-apple-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }

        let appleCache = tempHome.appendingPathComponent("Library/Caches/com.apple.Safari", isDirectory: true)
        let thirdPartyCache = tempHome.appendingPathComponent("Library/Caches/com.acme.Widget", isDirectory: true)
        try FileManager.default.createDirectory(at: appleCache, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: thirdPartyCache, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: appleCache.appendingPathComponent("cache.db"))
        try Data("y".utf8).write(to: thirdPartyCache.appendingPathComponent("cache.db"))

        let app = InstalledAppInfo(
            name: "Widget",
            bundleIdentifier: "com.acme.Widget",
            version: "1.0",
            appURL: tempHome.appendingPathComponent("Widget.app", isDirectory: true),
            bundleSizeBytes: 1024
        )
        let found = AppUninstallerEngine.findAssociatedFiles(for: app, homeDirectory: tempHome)
        XCTAssertTrue(found.contains { $0.url.lastPathComponent == "com.acme.Widget" })
        XCTAssertFalse(found.contains { $0.url.lastPathComponent.hasPrefix("com.apple.") })
    }

    // MARK: - DevTools & DevToolsExtras & ClipboardIntentDetector

    func testDevToolsJSONFragmentsTimestampBoundsCronAndBase64() throws {
        XCTAssertEqual(try DevToolsEngine.formatJSON("\"hello\""), "\"hello\"")
        XCTAssertEqual(try DevToolsEngine.minifyJSON(" 42 "), "42")

        XCTAssertThrowsError(try DevToolsEngine.timestampToDate("NaN"))
        XCTAssertThrowsError(try DevToolsEngine.timestampToDate("99999999999999999"))

        let decoded = try DevToolsEngine.base64Decode("SGVs\nbG8s\r\nIE9tbmlLaXQh")
        XCTAssertEqual(decoded, "Hello, OmniKit!")

        XCTAssertThrowsError(try DevToolsEngine.explainCron("1,,2 * * * *"))
    }

    func testDevToolsExtrasYAMLBooleanPreservationPropertiesAndCaseSplit() throws {
        let yaml = try DevToolsExtrasEngine.convertConfig(
            #"{"flag": true, "zero": 0, "one": 1, "ratio": 0.5}"#,
            from: .json,
            to: .yaml
        )
        XCTAssertTrue(yaml.contains("flag: true"))
        XCTAssertTrue(yaml.contains("zero: 0"))
        XCTAssertTrue(yaml.contains("one: 1"))

        let jsonFromProps = try DevToolsExtrasEngine.convertConfig(
            "endpoint=https://example.com:8443/v1?a=b",
            from: .properties,
            to: .json
        )
        XCTAssertTrue(jsonFromProps.contains("\"endpoint\""))
        XCTAssertTrue(jsonFromProps.contains("https:\\/\\/example.com:8443\\/v1?a=b") || jsonFromProps.contains("https://example.com:8443/v1?a=b"))

        XCTAssertNil(DevToolsExtrasEngine.convertNumberBase("10", fromBase: 1))
        XCTAssertEqual(DevToolsExtrasEngine.convertNumberBase("18446744073709551615", fromBase: 10)?.hex, "0xFFFFFFFFFFFFFFFF")

        XCTAssertEqual(DevToolsExtrasEngine.transformCase("parseHTTPResponseURL", style: .snakeCase), "parse_http_response_url")
    }

    func testClipboardIntentDetectorSafetyAndUnitConversions() {
        XCTAssertTrue(ClipboardIntentDetector.detect(from: "2026-11-30").allSatisfy { $0.kind != .mathExpression })
        XCTAssertTrue(ClipboardIntentDetector.detect(from: "138-0013-8000").allSatisfy { $0.kind != .mathExpression })
        XCTAssertNil(ClipboardIntentDetector.evaluateArithmetic("+123"))

        XCTAssertEqual(ClipboardIntentDetector.evaluateArithmetic("10 % 3"), 1)
        XCTAssertEqual(ClipboardIntentDetector.evaluateArithmetic("-0x10 + 6"), -10)

        let inchMatches = ClipboardIntentDetector.detect(from: "10 in to cm")
        XCTAssertTrue(inchMatches.contains { match in
            match.kind == .unitConversion
                && ((match.instantCopyValue?.contains("25.4") == true) || match.title.contains("25.4") || match.subtitle.contains("25.4"))
        })
    }

    // MARK: - TunnelEngine & SystemMetricsFormatter

    func testTunnelEngineTokenizesQuotesAndBlocksSSHOptionInjection() {
        let args = TunnelProfile.tokenizeShellArgs(#"-o "ServerAliveInterval 60" -J 'bastion host' -i my\ key.pem"#)
        XCTAssertEqual(args, ["-o", "ServerAliveInterval 60", "-J", "bastion host", "-i", "my key.pem"])

        let injectedProfile = TunnelProfile(
            name: "Injected",
            mode: .remoteForward,
            sshHost: "-oProxyCommand=calc",
            sshUser: "root",
            localHost: "127.0.0.1",
            localPort: 3000,
            remoteBindAddress: "0.0.0.0",
            remotePort: 8080
        )
        XCTAssertEqual(injectedProfile.buildSSHArguments(), [])

        let safeProfile = TunnelProfile(
            name: "Safe",
            mode: .remoteForward,
            sshHost: "10.0.0.5",
            sshUser: "deploy",
            localHost: "127.0.0.1",
            localPort: 3000,
            remoteBindAddress: "0.0.0.0",
            remotePort: 8080
        )
        let safeArgs = safeProfile.buildSSHArguments()
        XCTAssertTrue(safeArgs.contains("--"))
        XCTAssertEqual(safeArgs.last, "deploy@10.0.0.5")

        let hosts = TunnelEngine.parseSSHConfigHosts(from: """
        Host = prod-bastion *.internal
            HostName 1.2.3.4
        Host dev-box
            HostName 5.6.7.8
        """)
        XCTAssertEqual(hosts, ["prod-bastion", "dev-box"])
    }

    func testSystemMetricsFormatterGuardsNaNAndFormatsGigabytes() {
        XCTAssertEqual(SystemMetricsFormatter.formatCountdown(.nan), "00:00")
        XCTAssertEqual(SystemMetricsFormatter.formatCountdown(.infinity), "00:00")
        XCTAssertEqual(SystemMetricsFormatter.formatUptime(-12), "0分钟")
        XCTAssertEqual(SystemMetricsFormatter.formatUptime(.nan), "0分钟")
        XCTAssertEqual(SystemMetricsFormatter.formatCompactRate(2.5 * 1024 * 1024 * 1024), "2.5G")
    }
}
