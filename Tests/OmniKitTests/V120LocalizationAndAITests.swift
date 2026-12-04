import Foundation
import XCTest
@testable import OmniKitCore

final class V120LocalizationAndAITests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV120Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    // MARK: - 6-Language Catalogs & System Locale Resolution

    func testAllSixSupportedLanguagesLoadCleanCatalogsWithKeyParity() throws {
        XCTAssertEqual(
            AppLanguage.supportedLanguages.map(\.lprojCode),
            ["zh-Hans", "zh-Hant", "en", "ja", "ko", "es"]
        )

        var dicts: [AppLanguage: [String: String]] = [:]
        for lang in AppLanguage.supportedLanguages {
            let dict = OmniL10n.stringsDictionary(for: lang)
            XCTAssertGreaterThan(dict.count, 1000, "Catalog for \(lang.lprojCode) unexpectedly small")
            dicts[lang] = dict
        }

        let enKeys = Set(try XCTUnwrap(dicts[.en]?.keys))
        for lang in AppLanguage.supportedLanguages {
            let keys = Set(try XCTUnwrap(dicts[lang]?.keys))
            XCTAssertEqual(keys, enKeys, "Key parity mismatch for \(lang.lprojCode)")
        }
    }

    func testSystemLanguageResolutionMapsPreferredLocales() {
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["zh-Hant-TW"]), .zhHant)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["zh-HK"]), .zhHant)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["ja-JP"]), .ja)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["ko-KR"]), .ko)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["es-419"]), .es)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["fr-FR"]), .en)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .ja, preferredLanguages: ["en-US"]), .ja)
    }

    func testModulesTilesCategoriesPermissionsAndPresetsHaveTranslationsInAllLanguages() {
        for lang in AppLanguage.supportedLanguages {
            for mod in OmniModuleDescriptor.all {
                XCTAssertFalse(OmniL10n.moduleName(mod, lang: lang).isEmpty)
            }
            for tile in PopoverTileID.allCases {
                XCTAssertFalse(OmniL10n.tileTitle(tile, lang: lang).isEmpty)
            }
            for cat in ModuleCategory.allCases {
                XCTAssertFalse(OmniL10n.categoryTitle(cat, lang: lang).isEmpty)
            }
            for perm in SystemPermission.allCases {
                XCTAssertFalse(OmniL10n.permissionTitle(perm, lang: lang).isEmpty)
            }
            for preset in RolePresetKind.allCases {
                XCTAssertFalse(OmniL10n.presetTitle(preset, lang: lang).isEmpty)
            }
            XCTAssertFalse(OmniL10n.locf("已复制 %@", lang: lang, "test").isEmpty)
            XCTAssertFalse(OmniL10n.tr("设置", "Settings", lang: lang).isEmpty)
        }
        XCTAssertTrue(OmniModuleDescriptor.all.contains(where: { $0.id == .aiAssistant }))
    }

    // MARK: - Logic vs Display Decoupling

    func testConnectionRouteKindAndCleanerSafetyLevelInferIndependentOfLocale() {
        XCTAssertEqual(ConnectionRouteKind.infer(from: "🌐 公网外连", remoteIP: "8.8.8.8"), .publicNet)
        XCTAssertEqual(ConnectionRouteKind.infer(from: "代理 -> clash:7890", remoteIP: "127.0.0.1"), .proxied)
        XCTAssertEqual(ConnectionRouteKind.infer(from: "🛡️ 本地代理 (:7897)", remoteIP: "127.0.0.1"), .proxied)
        XCTAssertEqual(ConnectionRouteKind.infer(from: "🛡️ 虚拟隧道 (TUN)", remoteIP: "198.18.0.1"), .tunnel)
        XCTAssertEqual(ConnectionRouteKind.infer(from: "🏠 本机回环", remoteIP: "127.0.0.1"), .loopback)
        XCTAssertEqual(ConnectionRouteKind.infer(from: "🏢 局域网内网", remoteIP: "192.168.1.10"), .lan)

        XCTAssertEqual(CleanerSafetyLevel.infer(from: "安全"), .safe)
        XCTAssertEqual(CleanerSafetyLevel.infer(from: "需重编译"), .caution)
        XCTAssertEqual(CleanerSafetyLevel.infer(from: "需重下"), .caution)
        XCTAssertEqual(CleanerSafetyLevel.infer(from: "不可恢复"), .irreversible)
    }

    // MARK: - Native AI Assistant Engine

    func testAIAssistantURLNormalizationAndValidation() throws {
        XCTAssertEqual(
            AIAssistantEngine.chatCompletionsURL(from: "http://127.0.0.1:11434/v1/")?.absoluteString,
            "http://127.0.0.1:11434/v1/chat/completions"
        )
        XCTAssertEqual(
            AIAssistantEngine.ollamaTagsURL(from: "http://127.0.0.1:11434/v1")?.absoluteString,
            "http://127.0.0.1:11434/api/tags"
        )

        var cloudCfg = AIAssistantConfig(provider: .openAI, apiKey: "")
        XCTAssertFalse(cloudCfg.isReadyToRun)
        XCTAssertThrowsError(
            try AIAssistantEngine.buildChatCompletionsRequest(
                config: cloudCfg,
                action: .ask,
                input: "hello",
                lang: .en,
                stream: true
            )
        ) { err in
            XCTAssertEqual(err as? AIAssistantError, .missingAPIKey)
        }

        cloudCfg.apiKey = "sk-test-token"
        let req = try AIAssistantEngine.buildChatCompletionsRequest(
            config: cloudCfg,
            action: .explainError,
            input: "exit status 1",
            lang: .ja,
            stream: true
        )
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test-token")
        let localCfg = AIAssistantConfig(provider: .ollama)
        XCTAssertTrue(localCfg.isReadyToRun)
    }

    func testAIAssistantResponseSSEAndOllamaTagsParsing() throws {
        let jsonResp = #"{"choices":[{"message":{"role":"assistant","content":"  OK result  "}}]}"#.data(using: .utf8)!
        XCTAssertEqual(try AIAssistantEngine.parseChatCompletionResponse(from: jsonResp), "OK result")

        let sseChunk = AIAssistantEngine.parseSSEDelta(fromLine: #"data: {"choices":[{"delta":{"content":"Hello"}}]}"#)
        XCTAssertEqual(sseChunk.delta, "Hello")
        XCTAssertFalse(sseChunk.finished)

        let sseDone = AIAssistantEngine.parseSSEDelta(fromLine: "data: [DONE]")
        XCTAssertNil(sseDone.delta)
        XCTAssertTrue(sseDone.finished)

        let tagsJSON = #"{"models":[{"name":"qwen2.5:7b"},{"name":"llama3.2:latest"}]}"#.data(using: .utf8)!
        XCTAssertEqual(AIAssistantEngine.parseOllamaModelNames(from: tagsJSON), ["qwen2.5:7b", "llama3.2:latest"])
    }

    // MARK: - Extensions 2.0 (Interactive List Mode & Template Generator)

    func testExtensionListOutputParsingAndTemplateCreation() throws {
        let jsonList = """
        [
          {"id": "1", "title": "git rebase -i", "subtitle": "Interactive rebase", "value": "git rebase -i HEAD~3", "badge": "git"},
          {"title": "docker ps", "url": "https://docs.docker.com"}
        ]
        """
        let items = ExtensionManifestEngine.parseListOutput(from: jsonList)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].title, "git rebase -i")
        XCTAssertEqual(items[0].value, "git rebase -i HEAD~3")
        XCTAssertEqual(items[1].url, "https://docs.docker.com")

        let rootDir = try makeTempDir()
        let created = try ExtensionManifestEngine.createExtensionTemplate(
            id: "my-list-tool",
            name: "My List Tool",
            trigger: "mlt",
            outputMode: .list,
            usePython: true,
            in: rootDir
        )
        XCTAssertEqual(created.manifest.outputMode, .list)
        let runResult = ExtensionManifestEngine.runExtension(created, argument: "Omni")
        XCTAssertEqual(runResult.exitCode, 0)
        let parsed = ExtensionManifestEngine.parseListOutput(from: runResult.stdout)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].value, "OMNI")
    }
}
