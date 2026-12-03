import Foundation
import XCTest
@testable import OmniKitCore

final class ExpandedTelemetryAndToolsTests: XCTestCase {
    func testPublicIPJSONParsers() throws {
        let ipwhoData = Data("""
        {
          "ip": "1.2.3.4",
          "country": "United States",
          "country_code": "US",
          "region": "California",
          "city": "San Jose",
          "connection": { "asn": 13335, "isp": "Cloudflare" },
          "timezone": { "id": "America/Los_Angeles" }
        }
        """.utf8)

        let parsed = try XCTUnwrap(NetworkDiagnosticsEngine.parsePublicIPJSON(ipwhoData, latencyMs: 42))
        XCTAssertEqual(parsed.ip, "1.2.3.4")
        XCTAssertEqual(parsed.countryCode, "US")
        XCTAssertEqual(parsed.flagEmoji, "🇺🇸")
        XCTAssertEqual(parsed.isp, "Cloudflare")
        XCTAssertEqual(parsed.asn, "AS13335")
        XCTAssertEqual(parsed.latencyMs, 42)

        let ipifyData = Data(#"{"ip":"8.8.8.8"}"#.utf8)
        let ipify = try XCTUnwrap(NetworkDiagnosticsEngine.parsePublicIPJSON(ipifyData))
        XCTAssertEqual(ipify.ip, "8.8.8.8")
        XCTAssertEqual(ipify.flagEmoji, "🌐")
        XCTAssertFalse(ipify.hasGeoDetails)

        // Rejection on explicit error payload
        let ipwhoFail = Data(#"{"ip":"203.0.113.42","success":false,"message":"rate limit"}"#.utf8)
        XCTAssertNil(NetworkDiagnosticsEngine.parsePublicIPJSON(ipwhoFail))

        // ipinfo.io schema with AS+Org split & Chinese localization for CH
        let ipinfoData = Data(#"{"ip":"203.0.113.42","city":"Zurich","region":"Zurich","country":"CH","org":"AS64512 Example Transit","timezone":"Europe/Zurich"}"#.utf8)
        let ipinfo = try XCTUnwrap(NetworkDiagnosticsEngine.parsePublicIPJSON(ipinfoData, latencyMs: 65))
        XCTAssertEqual(ipinfo.countryCode, "CH")
        XCTAssertEqual(ipinfo.flagEmoji, "🇨🇭")
        XCTAssertEqual(ipinfo.country, "瑞士")
        XCTAssertEqual(ipinfo.asn, "AS64512")
        XCTAssertEqual(ipinfo.isp, "Example Transit")
        XCTAssertTrue(ipinfo.hasGeoDetails)

        // ip.useragentinfo.com domestic Chinese ISP schema
        let uaData = Data(#"{"ip":"198.51.100.18","country":"中国","short_name":"CN","province":"广东省","city":"深圳市","isp":"电信"}"#.utf8)
        let ua = try XCTUnwrap(NetworkDiagnosticsEngine.parsePublicIPJSON(uaData))
        XCTAssertEqual(ua.country, "中国")
        XCTAssertEqual(ua.region, "广东省")
        XCTAssertEqual(ua.city, "深圳市")
        XCTAssertEqual(ua.isp, "电信")
        XCTAssertEqual(ua.flagEmoji, "🇨🇳")

        // myip.ipip.net nested location schema
        let ipipData = Data(#"{"ret":"ok","data":{"ip":"223.5.5.5","location":["中国","浙江","杭州","","阿里云"]}}"#.utf8)
        let ipip = try XCTUnwrap(NetworkDiagnosticsEngine.parsePublicIPJSON(ipipData))
        XCTAssertEqual(ipip.ip, "223.5.5.5")
        XCTAssertEqual(ipip.country, "中国")
        XCTAssertEqual(ipip.region, "浙江")
        XCTAssertEqual(ipip.city, "杭州")
        XCTAssertEqual(ipip.isp, "阿里云")
    }

    func testIPClassificationAndAllLsofSocketParsing() {
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("127.0.0.1"), "🏠 本机回环")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("192.168.1.100"), "🏢 局域网内网")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("198.18.0.48"), "🛡️ 虚拟隧道 (TUN)")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("[fe80::1%lo0]"), "🔗 链路本地")
        XCTAssertEqual(NetworkDiagnosticsEngine.classifyIP("223.5.5.5"), "🇨🇳 阿里 DNS")
        XCTAssertNil(NetworkDiagnosticsEngine.classifyIP("203.0.113.42"))

        let lsofSample = """
        COMMAND     PID   USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
        proxy-daemon 1558 demo 10u  IPv4 0x424edd54bca48c40      0t0  TCP 127.0.0.1:7897 (LISTEN)
        rapportd   1014 demo   24u  IPv4 0x3e44ed573348e27c      0t0  UDP *:3722
        Slack      1627 demo   23u  IPv4 0x0f299d1e58d15053      0t0  TCP 127.0.0.1:58454->127.0.0.1:7897 (ESTABLISHED)
        Muse      39970 demo   14u  IPv4 0xdb4cbe77a45a8982      0t0  TCP 198.18.0.0:58404->198.18.0.48:443 (ESTABLISHED)
        identitys  1049 demo   12u  IPv6 0x65d0918238cff7e2      0t0  TCP [fe80:17::1]:1024->[fe80:17::2]:1024 (SYN_SENT)
        curl      41000 demo    5u  IPv4 0x1111111111111111      0t0  TCP 192.168.1.100:51234->203.0.113.42:443 (ESTABLISHED)
        """
        let parsed = NetworkTrafficSampler.parseAllLsofSockets(lsofSample)
        XCTAssertEqual(parsed.ports.count, 2)
        XCTAssertTrue(parsed.ports.contains(where: { $0.port == 7897 && $0.protocolName == "TCP" }))
        XCTAssertTrue(parsed.ports.contains(where: { $0.port == 3722 && $0.protocolName == "UDP" }))

        let slackConn = parsed.connections.first(where: { $0.pid == 1627 })
        XCTAssertEqual(slackConn?.routeBadge, "代理 -> proxy-daemon:7897")

        let museConn = parsed.connections.first(where: { $0.pid == 39970 })
        XCTAssertEqual(museConn?.routeBadge, "🛡️ 虚拟隧道 (TUN)")
        XCTAssertEqual(museConn?.serviceHint, "HTTPS")

        let curlConn = parsed.connections.first(where: { $0.pid == 41000 })
        XCTAssertEqual(curlConn?.routeBadge, "🌐 公网外连")
    }

    func testUptimeAndProcessTelemetrySampler() {
        XCTAssertEqual(SystemMetricsFormatter.formatUptime(90060), "1天 1小时 1分")
        XCTAssertEqual(SystemMetricsFormatter.formatUptime(3660), "1小时 1分")

        let sampler = ProcessTelemetrySampler()
        let snap = sampler.sampleSnapshots(topLimit: 10, catalogLimit: 100)
        XCTAssertFalse(snap.catalog.isEmpty)
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let me = snap.catalog.first(where: { $0.pid == currentPID }) ?? sampler.sampleProcesses().first(where: { $0.pid == currentPID })
        XCTAssertNotNil(me)
        XCTAssertFalse(me?.executablePath.isEmpty ?? true)
        XCTAssertFalse(me?.architecture.isEmpty ?? true)
    }

    func testExtendedDevToolsEncodingAndHMAC() throws {
        XCTAssertEqual(DevToolsEngine.htmlEntityEncode("<div class=\"a\">Tom & Jerry</div>"), "&lt;div class=&quot;a&quot;&gt;Tom &amp; Jerry&lt;/div&gt;")
        XCTAssertEqual(DevToolsEngine.htmlEntityDecode("&lt;tag&gt;&amp;"), "<tag>&")

        let escaped = DevToolsEngine.unicodeEscape("Hi你好")
        XCTAssertEqual(escaped, "Hi\\u4F60\\u597D")
        XCTAssertEqual(DevToolsEngine.unicodeUnescape(escaped), "Hi你好")

        let hmac = DevToolsEngine.computeHMACSHA256(message: "hello", key: "secret")
        XCTAssertEqual(hmac, "88aab3ede8d3adf94d26ab90d3bafd4a2083070c3bcce9c014ee04a443847c0b")

        let replaced = try DevToolsEngine.regexReplace(pattern: #"(\w+)=(\d+)"#, text: "x=1 y=2", replacement: "$1:$2")
        XCTAssertEqual(replaced, "x:1 y:2")

        let nano = DevToolsEngine.generateNanoIDs(count: 3, length: 16)
        XCTAssertEqual(nano.count, 3)
        XCTAssertTrue(nano.allSatisfy { $0.count == 16 })
    }

    func testDevToolsExtrasConversionsAndQR() throws {
        let num = try XCTUnwrap(DevToolsExtrasEngine.convertNumberBase("FF", fromBase: 16))
        XCTAssertEqual(num.decimal, "255")
        XCTAssertEqual(num.binary, "11111111")
        XCTAssertEqual(num.octal, "377")

        let jsonInput = #"{"app":{"name":"OmniKit","port":8888}}"#
        let yaml = try DevToolsExtrasEngine.convertConfig(jsonInput, from: .json, to: .yaml)
        XCTAssertTrue(yaml.contains("name: OmniKit"))
        let props = try DevToolsExtrasEngine.convertConfig(yaml, from: .yaml, to: .properties)
        XCTAssertTrue(props.contains("app.name=OmniKit"))
        let backToJSON = try DevToolsExtrasEngine.convertConfig(props, from: .properties, to: .json)
        XCTAssertTrue(backToJSON.contains("OmniKit"))

        let stats = DevToolsExtrasEngine.analyzeText("Hello 世界\nLine 2")
        XCTAssertEqual(stats.lines, 2)
        XCTAssertEqual(stats.cjkChars, 2)

        XCTAssertEqual(DevToolsExtrasEngine.transformCase("hello_world_test", style: .camelCase), "helloWorldTest")
        XCTAssertEqual(DevToolsExtrasEngine.transformCase("helloWorldTest", style: .snakeCase), "hello_world_test")
        XCTAssertEqual(DevToolsExtrasEngine.deduplicateLines("a\nb\na\nc"), "a\nb\nc")

        let colorInfo = try XCTUnwrap(DevToolsExtrasEngine.inspectColor(hex: "#3B82F6"))
        XCTAssertEqual(colorInfo.scales.count, 9)
        XCTAssertGreaterThan(colorInfo.contrastBlack, 4.5)

        let qr = DevToolsExtrasEngine.generateQRCode(text: "https://omnikit.app", pixelSize: 256)
        XCTAssertNotNil(qr)
    }
}
