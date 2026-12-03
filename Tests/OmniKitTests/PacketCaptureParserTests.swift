import Foundation
import XCTest
@testable import OmniKitCore

final class PacketCaptureParserTests: XCTestCase {
    func testParseHTTPProxyRequestAndBuildUpstream() throws {
        let rawReq = """
        POST http://api.example.com:8080/v1/items?page=2 HTTP/1.1\r
        Host: api.example.com:8080\r
        Content-Type: application/json\r
        Proxy-Connection: keep-alive\r
        Content-Length: 14\r
        \r
        {"hello":"ok"}
        """
        let data = Data(rawReq.utf8)
        let head = try XCTUnwrap(HTTPPacketParser.parseRequestHead(data))
        XCTAssertEqual(head.method, "POST")
        XCTAssertEqual(head.host, "api.example.com")
        XCTAssertEqual(head.port, 8080)
        XCTAssertEqual(head.path, "/v1/items?page=2")
        XCTAssertFalse(head.isConnect)
        XCTAssertEqual(head.contentLength, 14)

        let body = data.subdata(in: head.headerEndIndex..<data.count)
        let upstream = HTTPPacketParser.buildUpstreamRequestData(head: head, body: body)
        let upstreamStr = String(data: upstream, encoding: .utf8) ?? ""
        XCTAssertTrue(upstreamStr.hasPrefix("POST /v1/items?page=2 HTTP/1.1\r\n"))
        XCTAssertTrue(upstreamStr.contains("Connection: close"))
        XCTAssertFalse(upstreamStr.contains("Proxy-Connection"))
    }

    func testParseConnectTunnelRequest() throws {
        let raw = "CONNECT github.com:443 HTTP/1.1\r\nHost: github.com:443\r\n\r\n"
        let head = try XCTUnwrap(HTTPPacketParser.parseRequestHead(Data(raw.utf8)))
        XCTAssertTrue(head.isConnect)
        XCTAssertEqual(head.host, "github.com")
        XCTAssertEqual(head.port, 443)
        XCTAssertEqual(head.fullURL, "https://github.com")
    }

    func testParseResponseAndChunkedDecode() throws {
        let rawResp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n5\r\n{\"a\":\r\n2\r\n1}\r\n0\r\n\r\n"
        let data = Data(rawResp.utf8)
        let respHead = try XCTUnwrap(HTTPPacketParser.parseResponseHead(data))
        XCTAssertEqual(respHead.statusCode, 200)
        XCTAssertEqual(respHead.statusText, "OK")
        XCTAssertTrue(respHead.isChunked)
        XCTAssertEqual(respHead.contentType, "application/json")

        let rawBody = data.subdata(in: respHead.headerEndIndex..<data.count)
        let decoded = HTTPPacketParser.decodeChunkedBody(rawBody)
        XCTAssertEqual(String(data: decoded, encoding: .utf8), "{\"a\":1}")
    }

    func testExchangePrettyJSONAndCurl() {
        let ex = CapturedExchange(
            method: "POST",
            scheme: "http",
            host: "omnikit.local",
            port: 80,
            path: "/api/demo",
            fullURL: "http://omnikit.local/api/demo",
            statusCode: 200,
            statusText: "OK",
            requestHeaders: [HTTPHeaderField(name: "Content-Type", value: "application/json")],
            requestBody: Data("{\"k\":1}".utf8),
            responseHeaders: [HTTPHeaderField(name: "Content-Type", value: "application/json")],
            responseBody: Data("{\"ok\":true}".utf8),
            contentType: "application/json"
        )
        XCTAssertTrue(ex.isJSON)
        XCTAssertTrue(ex.prettyResponseBody.contains("\n"))
        XCTAssertTrue(ex.cURLCommand.contains("curl -X POST 'http://omnikit.local/api/demo'"))
        XCTAssertTrue(ex.cURLCommand.contains("-H 'Content-Type: application/json'"))
    }
}
