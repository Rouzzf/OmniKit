import Foundation
@testable import OmniKitCore
import XCTest

final class V3NewModulesTests: XCTestCase {
    // MARK: - TunnelEngine & TunnelProfile

    func testSSHRemoteForwardArguments() {
        let profile = TunnelProfile(
            name: "Webhook",
            mode: .remoteForward,
            sshHost: "vps.example.com",
            sshPort: 2222,
            sshUser: "deploy",
            identityFile: "/tmp/test_id_ed25519",
            localHost: "127.0.0.1",
            localPort: 8080,
            remoteBindAddress: "0.0.0.0",
            remotePort: 9000
        )

        let args = profile.buildSSHArguments()
        XCTAssertTrue(args.contains("-N"))
        XCTAssertTrue(args.contains("-p"))
        XCTAssertTrue(args.contains("2222"))
        XCTAssertTrue(args.contains("-i"))
        XCTAssertTrue(args.contains("/tmp/test_id_ed25519"))
        XCTAssertTrue(args.contains("-R"))
        XCTAssertTrue(args.contains("0.0.0.0:9000:127.0.0.1:8080"))
        XCTAssertEqual(args.last, "deploy@vps.example.com")
    }

    func testSSHLocalForwardAndSocksAndCloudflaredArguments() {
        let localProfile = TunnelProfile(
            name: "DB",
            mode: .localForward,
            sshHost: "bastion.internal",
            sshUser: "ubuntu",
            localHost: "127.0.0.1",
            localPort: 13306,
            remoteBindAddress: "127.0.0.1",
            remotePort: 3306
        )
        let localArgs = localProfile.buildSSHArguments()
        XCTAssertTrue(localArgs.contains("-L"))
        XCTAssertTrue(localArgs.contains("127.0.0.1:13306:127.0.0.1:3306"))

        let socksProfile = TunnelProfile(
            name: "SOCKS",
            mode: .dynamicSocks,
            sshHost: "jump.example.com",
            sshUser: "ops",
            localHost: "127.0.0.1",
            localPort: 1080
        )
        let socksArgs = socksProfile.buildSSHArguments()
        XCTAssertTrue(socksArgs.contains("-D"))
        XCTAssertTrue(socksArgs.contains("127.0.0.1:1080"))

        let cfProfile = TunnelProfile(
            name: "CF",
            mode: .cloudflareQuick,
            localHost: "127.0.0.1",
            localPort: 3000
        )
        XCTAssertEqual(cfProfile.buildCloudflaredArguments(), ["tunnel", "--url", "http://127.0.0.1:3000"])
    }

    func testTunnelPublicAccessURL() {
        let remoteHTTP = TunnelProfile(name: "HTTP", mode: .remoteForward, sshHost: "1.2.3.4", remotePort: 9000)
        XCTAssertEqual(remoteHTTP.publicAccessURL, "http://1.2.3.4:9000")

        let remoteHTTPS = TunnelProfile(name: "HTTPS", mode: .remoteForward, sshHost: "api.example.com", remotePort: 443)
        XCTAssertEqual(remoteHTTPS.publicAccessURL, "https://api.example.com:443")

        let local = TunnelProfile(name: "L", mode: .localForward, localHost: "127.0.0.1", localPort: 13306)
        XCTAssertEqual(local.publicAccessURL, "http://127.0.0.1:13306")

        let socks = TunnelProfile(name: "D", mode: .dynamicSocks, localHost: "127.0.0.1", localPort: 1080)
        XCTAssertEqual(socks.publicAccessURL, "socks5://127.0.0.1:1080")

        let cf = TunnelProfile(name: "CF", mode: .cloudflareQuick, localPort: 3000)
        XCTAssertNil(cf.publicAccessURL)
    }

    func testExtractCloudflareURL() {
        let logSample = """
        2026-11-30T05:00:00Z INF +------------------------------------------------------------+
        2026-11-30T05:00:00Z INF |  Your quick Tunnel has been created! Visit it at (it may   |
        2026-11-30T05:00:00Z INF |  https://foo-bar-123.trycloudflare.com                     |
        2026-11-30T05:00:00Z INF +------------------------------------------------------------+
        """
        XCTAssertEqual(TunnelEngine.extractCloudflareURL(from: logSample), "https://foo-bar-123.trycloudflare.com")
        XCTAssertNil(TunnelEngine.extractCloudflareURL(from: "connecting without url yet"))
    }

    func testParseSSHConfigHosts() {
        let config = """
        # Global comment
        Host prod-web staging-api prod-web
            HostName 10.0.0.1
            User root

        Host *.internal !bastion-excluded ?single
            User ops

        Host dev-box # inline comment
            HostName 192.168.1.50
        """
        let hosts = TunnelEngine.parseSSHConfigHosts(from: config)
        XCTAssertEqual(hosts, ["prod-web", "staging-api", "dev-box"])
    }

    // MARK: - TranslationEngine

    func testContainsCJKAndResolveTargetLanguage() {
        XCTAssertTrue(TranslationEngine.containsCJK("你好 OmniKit"))
        XCTAssertTrue(TranslationEngine.containsCJK("こんにちは"))
        XCTAssertTrue(TranslationEngine.containsCJK("안녕하세요"))
        XCTAssertFalse(TranslationEngine.containsCJK("OmniKit Developer Suite 123"))

        XCTAssertEqual(
            TranslationEngine.resolveTargetLanguage(source: .auto, preferredTarget: .zhHans, text: "中文内容"),
            .en
        )
        XCTAssertEqual(
            TranslationEngine.resolveTargetLanguage(source: .auto, preferredTarget: .en, text: "Hello World"),
            .zhHans
        )
        XCTAssertEqual(
            TranslationEngine.resolveTargetLanguage(source: .auto, preferredTarget: .auto, text: "Hello World"),
            .zhHans
        )
        XCTAssertEqual(
            TranslationEngine.resolveTargetLanguage(source: .en, preferredTarget: .ja, text: "Hello"),
            .ja
        )
    }

    func testParseTranslationProviderJSONs() {
        let googleJSON = #"""
        [[["你好","Hello",null,null,10],["世界"," world",null,null,10],[null,null,null,"nǐ hǎo shì jiè"]],null,"en"]
        """#.data(using: .utf8)!
        let parsedGoogle = TranslationEngine.parseGoogleTranslateJSON(googleJSON)
        XCTAssertEqual(parsedGoogle?.translated, "你好世界")
        XCTAssertEqual(parsedGoogle?.phonetic, "nǐ hǎo shì jiè")
        XCTAssertEqual(parsedGoogle?.detectedLang, "en")
        XCTAssertNil(TranslationEngine.parseGoogleTranslateJSON(Data("invalid".utf8)))

        let myMemoryJSON = #"{"responseData":{"translatedText":"测试文本"}}"#.data(using: .utf8)!
        XCTAssertEqual(TranslationEngine.parseMyMemoryJSON(myMemoryJSON), "测试文本")
        XCTAssertNil(TranslationEngine.parseMyMemoryJSON(Data("{}".utf8)))

        let openAIJSON = #"{"choices":[{"message":{"content":"流畅翻译结果"}}]}"#.data(using: .utf8)!
        XCTAssertEqual(TranslationEngine.parseOpenAIChatJSON(openAIJSON), "流畅翻译结果")
        XCTAssertNil(TranslationEngine.parseOpenAIChatJSON(Data("{\"choices\":[]}".utf8)))
    }

    // MARK: - RightClickHelperEngine

    func testWorkflowInstallIsInstalledAndUninstall() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-services-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let action = try XCTUnwrap(RightClickHelperEngine.allActions.first)
        XCTAssertFalse(RightClickHelperEngine.isInstalled(action, servicesDirectory: tempDir))

        let bundleURL = try RightClickHelperEngine.installAction(action, servicesDirectory: tempDir)
        XCTAssertTrue(RightClickHelperEngine.isInstalled(action, servicesDirectory: tempDir))

        let infoData = try Data(contentsOf: bundleURL.appendingPathComponent("Contents/Info.plist"))
        let infoPlist = try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]
        XCTAssertNotNil(infoPlist?["NSServices"])

        let wflowData = try Data(contentsOf: bundleURL.appendingPathComponent("Contents/document.wflow"))
        let wflowPlist = try PropertyListSerialization.propertyList(from: wflowData, format: nil) as? [String: Any]
        XCTAssertEqual(wflowPlist?["AMDocumentVersion"] as? String, "2")

        try RightClickHelperEngine.uninstallAction(action, servicesDirectory: tempDir)
        XCTAssertFalse(RightClickHelperEngine.isInstalled(action, servicesDirectory: tempDir))
    }

    func testCreateNewFileUniqueNamingAndShellPermissions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-newfile-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let first = try RightClickHelperEngine.createNewFile(in: tempDir, template: .markdown)
        XCTAssertEqual(first.lastPathComponent, "Untitled.md")

        let second = try RightClickHelperEngine.createNewFile(in: tempDir, template: .markdown)
        XCTAssertEqual(second.lastPathComponent, "Untitled 2.md")

        let shellFile = try RightClickHelperEngine.createNewFile(in: tempDir, template: .shell)
        let attrs = try FileManager.default.attributesOfItem(atPath: shellFile.path)
        let posix = attrs[.posixPermissions] as? NSNumber
        XCTAssertEqual(posix?.intValue, 0o755)
    }
}
