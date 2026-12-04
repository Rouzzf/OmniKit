import Foundation
import XCTest
@testable import OmniKitCore

final class V130AIEverywhereTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV130Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    func testOmniMarkdownParserSplitsHeadingsListsParagraphsAndCodeBlocks() {
        let sample = """
        ### Title Heading

        First summary line.

        - Item A
        - Item B

        ```swift
        let x = 42
        print(x)
        ```
        """

        let blocks = OmniMarkdownParser.parse(sample)
        XCTAssertEqual(blocks.count, 4)

        if case .heading(_, let level, let text) = blocks[0] {
            XCTAssertEqual(level, 3)
            XCTAssertEqual(text, "Title Heading")
        } else {
            XCTFail("Expected heading block at index 0")
        }

        if case .paragraph(_, let text) = blocks[1] {
            XCTAssertEqual(text, "First summary line.")
        } else {
            XCTFail("Expected paragraph block at index 1")
        }

        if case .bulletList(_, let items) = blocks[2] {
            XCTAssertEqual(items, ["Item A", "Item B"])
        } else {
            XCTFail("Expected bulletList block at index 2")
        }

        if case .code(_, let lang, let code) = blocks[3] {
            XCTAssertEqual(lang, "swift")
            XCTAssertTrue(code.contains("let x = 42"))
        } else {
            XCTFail("Expected code block at index 3")
        }
    }

    func testMultiTurnAndMultimodalRequestBuilder() throws {
        let cfg = AIAssistantConfig(
            provider: .openAI,
            baseURL: "https://api.openai.com/v1",
            apiKey: "sk-unit-test",
            model: "gpt-4o-mini",
            temperature: 0.4
        )
        let messages = [
            AIConversationMessage(role: "user", content: "First question"),
            AIConversationMessage(role: "assistant", content: "First reply"),
            AIConversationMessage(role: "user", content: "Check this screenshot", hasImageAttachment: true)
        ]

        let req = try AIAssistantEngine.buildMultiTurnChatRequest(
            config: cfg,
            action: .ask,
            messages: messages,
            imageBase64JPEG: "AAAA",
            lang: .en,
            stream: true
        )

        let body = try XCTUnwrap(req.httpBody)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let apiMsgs = try XCTUnwrap(obj["messages"] as? [[String: Any]])
        XCTAssertEqual(apiMsgs.count, 4) // system + 3 conversation turns
        XCTAssertEqual(apiMsgs[1]["content"] as? String, "First question")
        XCTAssertEqual(apiMsgs[2]["content"] as? String, "First reply")
        let lastParts = try XCTUnwrap(apiMsgs[3]["content"] as? [[String: Any]])
        XCTAssertEqual(lastParts.count, 2)
        XCTAssertEqual(lastParts[1]["type"] as? String, "image_url")
    }

    func testExtractErrorMessageParsesStructuredAndFlatPayloads() {
        let openaiErr = #"{"error":{"message":"Invalid API key provided"}}"#.data(using: .utf8)!
        XCTAssertEqual(
            AIAssistantEngine.extractErrorMessage(from: openaiErr, statusCode: 401),
            "HTTP 401: Invalid API key provided"
        )

        let flatErr = #"{"error":"model not found"}"#.data(using: .utf8)!
        XCTAssertEqual(
            AIAssistantEngine.extractErrorMessage(from: flatErr, statusCode: 404),
            "HTTP 404: model not found"
        )

        let plain = "Bad Gateway".data(using: .utf8)!
        XCTAssertEqual(
            AIAssistantEngine.extractErrorMessage(from: plain, statusCode: 502),
            "HTTP 502: Bad Gateway"
        )
    }

    func testPromptTemplateRenderingAndKeychainStoreRoundTrip() {
        let tpl = AIPromptTemplate(
            id: "test.tpl",
            name: "Summary",
            prompt: "Summarize {{clipboard}} with note: {{input}}",
            action: .summarize
        )
        XCTAssertEqual(
            tpl.render(input: "keep short", clipboard: "Release notes"),
            "Summarize Release notes with note: keep short"
        )

        let account = "omnikit.unit.test.\(UUID().uuidString)"
        XCTAssertNil(OmniKeychainStore.load(forAccount: account))
        XCTAssertTrue(OmniKeychainStore.save(secret: "secret-123", forAccount: account))
        XCTAssertEqual(OmniKeychainStore.load(forAccount: account), "secret-123")
        OmniKeychainStore.delete(forAccount: account)
        XCTAssertNil(OmniKeychainStore.load(forAccount: account))

        let openAISlot = "omnikit.ai.test.\(AIProviderPreset.openAI.rawValue).\(UUID().uuidString)"
        let deepSeekSlot = "omnikit.ai.test.\(AIProviderPreset.deepSeek.rawValue).\(UUID().uuidString)"
        addTeardownBlock {
            OmniKeychainStore.delete(forAccount: openAISlot)
            OmniKeychainStore.delete(forAccount: deepSeekSlot)
        }
        OmniKeychainStore.save(secret: "sk-openai-1", forAccount: openAISlot)
        OmniKeychainStore.save(secret: "sk-deepseek-2", forAccount: deepSeekSlot)
        XCTAssertEqual(OmniKeychainStore.load(forAccount: openAISlot), "sk-openai-1")
        XCTAssertEqual(OmniKeychainStore.load(forAccount: deepSeekSlot), "sk-deepseek-2")
    }

    func testBashListExtensionTemplateGeneratesValidJSON() throws {
        let rootDir = try makeTempDir()
        let created = try ExtensionManifestEngine.createExtensionTemplate(
            id: "bash-list-demo",
            name: "Bash List Demo",
            trigger: "bld",
            outputMode: .list,
            usePython: false,
            in: rootDir
        )
        let res = ExtensionManifestEngine.runExtension(created, argument: "OmniKit")
        XCTAssertEqual(res.exitCode, 0, "stderr: \(res.stderr)")
        let parsed = ExtensionManifestEngine.parseListOutput(from: res.stdout)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed.first?.value, "OMNIKIT")
        XCTAssertEqual(parsed.last?.value, "omnikit")
    }

    func testConfigBackupRoundTripPreservesNonSecretAISettingsWithoutAPIKey() throws {
        let backup = OmniKitConfigBackup(
            enabledModules: ["aiAssistant"],
            appearanceMode: "dark",
            showCPUInMenuBar: true,
            showGPUInMenuBar: true,
            showMemoryInMenuBar: true,
            showNetInMenuBar: false,
            showDiskIOInMenuBar: false,
            showBatteryInMenuBar: true,
            popoverTileIDs: ["screenshot"],
            hostsProfiles: [],
            snippets: [],
            scratchpadNotes: [],
            rightClickConfig: RightClickHelperConfig(),
            appLanguage: "ja",
            aiProvider: "openRouter",
            aiBaseURL: "https://openrouter.ai/api/v1",
            aiModel: "openai/gpt-4o-mini",
            aiTemperature: 0.2,
            aiCustomSystemPrompt: "Be concise.",
            aiPromptTemplates: AIPromptTemplate.defaults
        )

        let encoded = try ConfigBackupEngine.encode(backup)
        let jsonText = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertFalse(jsonText.contains("apiKey"))

        let decoded = try ConfigBackupEngine.decode(encoded)
        XCTAssertEqual(decoded.aiProvider, "openRouter")
        XCTAssertEqual(decoded.aiModel, "openai/gpt-4o-mini")
        XCTAssertEqual(decoded.aiTemperature, 0.2)
        XCTAssertEqual(decoded.aiPromptTemplates?.count, AIPromptTemplate.defaults.count)
    }
}
