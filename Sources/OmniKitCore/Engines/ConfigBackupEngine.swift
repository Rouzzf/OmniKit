import Foundation

public struct HotkeyBackupEntry: Codable, Sendable, Equatable {
    public let actionRawValue: UInt32
    public let keyCode: UInt32
    public let carbonModifiers: UInt32

    public init(actionRawValue: UInt32, keyCode: UInt32, carbonModifiers: UInt32) {
        self.actionRawValue = actionRawValue
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }
}

public struct OmniKitConfigBackup: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let exportedAt: Date
    public let enabledModules: [String]
    public let appearanceMode: String
    public let showCPUInMenuBar: Bool
    public let showGPUInMenuBar: Bool
    public let showMemoryInMenuBar: Bool
    public let showNetInMenuBar: Bool
    public let showDiskIOInMenuBar: Bool
    public let showBatteryInMenuBar: Bool
    public let popoverTileIDs: [String]
    public let hostsProfiles: [HostsProfile]
    public let snippets: [SnippetItem]
    public let scratchpadNotes: [ScratchpadNote]
    public let rightClickConfig: RightClickHelperConfig

    // v2 optional fields (backward compatible with v1 backups)
    public let activeRolePreset: String?
    public let appLanguage: String?
    public let enableMenuBarCollapse: Bool?
    public let menuBarAutoRehideSeconds: Int?
    public let showNextMeetingInMenuBar: Bool?
    public let hotkeyOverrides: [HotkeyBackupEntry]?
    public let disabledHotkeys: [UInt32]?
    public let textExpanderEnabled: Bool?
    public let textExpanderRules: [TextExpansionRule]?

    // v3 optional non-secret AI settings & templates
    public let aiProvider: String?
    public let aiBaseURL: String?
    public let aiModel: String?
    public let aiTemperature: Double?
    public let aiCustomSystemPrompt: String?
    public let aiPromptTemplates: [AIPromptTemplate]?

    public init(
        schemaVersion: Int = 2,
        exportedAt: Date = Date(),
        enabledModules: [String],
        appearanceMode: String,
        showCPUInMenuBar: Bool,
        showGPUInMenuBar: Bool,
        showMemoryInMenuBar: Bool,
        showNetInMenuBar: Bool,
        showDiskIOInMenuBar: Bool,
        showBatteryInMenuBar: Bool,
        popoverTileIDs: [String],
        hostsProfiles: [HostsProfile],
        snippets: [SnippetItem],
        scratchpadNotes: [ScratchpadNote],
        rightClickConfig: RightClickHelperConfig,
        activeRolePreset: String? = nil,
        appLanguage: String? = nil,
        enableMenuBarCollapse: Bool? = nil,
        menuBarAutoRehideSeconds: Int? = nil,
        showNextMeetingInMenuBar: Bool? = nil,
        hotkeyOverrides: [HotkeyBackupEntry]? = nil,
        disabledHotkeys: [UInt32]? = nil,
        textExpanderEnabled: Bool? = nil,
        textExpanderRules: [TextExpansionRule]? = nil,
        aiProvider: String? = nil,
        aiBaseURL: String? = nil,
        aiModel: String? = nil,
        aiTemperature: Double? = nil,
        aiCustomSystemPrompt: String? = nil,
        aiPromptTemplates: [AIPromptTemplate]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.enabledModules = enabledModules
        self.appearanceMode = appearanceMode
        self.showCPUInMenuBar = showCPUInMenuBar
        self.showGPUInMenuBar = showGPUInMenuBar
        self.showMemoryInMenuBar = showMemoryInMenuBar
        self.showNetInMenuBar = showNetInMenuBar
        self.showDiskIOInMenuBar = showDiskIOInMenuBar
        self.showBatteryInMenuBar = showBatteryInMenuBar
        self.popoverTileIDs = popoverTileIDs
        self.hostsProfiles = hostsProfiles
        self.snippets = snippets
        self.scratchpadNotes = scratchpadNotes
        self.rightClickConfig = rightClickConfig
        self.activeRolePreset = activeRolePreset
        self.appLanguage = appLanguage
        self.enableMenuBarCollapse = enableMenuBarCollapse
        self.menuBarAutoRehideSeconds = menuBarAutoRehideSeconds
        self.showNextMeetingInMenuBar = showNextMeetingInMenuBar
        self.hotkeyOverrides = hotkeyOverrides
        self.disabledHotkeys = disabledHotkeys
        self.textExpanderEnabled = textExpanderEnabled
        self.textExpanderRules = textExpanderRules
        self.aiProvider = aiProvider
        self.aiBaseURL = aiBaseURL
        self.aiModel = aiModel
        self.aiTemperature = aiTemperature
        self.aiCustomSystemPrompt = aiCustomSystemPrompt
        self.aiPromptTemplates = aiPromptTemplates
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.exportedAt = try c.decode(Date.self, forKey: .exportedAt)
        self.enabledModules = try c.decode([String].self, forKey: .enabledModules)
        self.appearanceMode = try c.decode(String.self, forKey: .appearanceMode)
        self.showCPUInMenuBar = try c.decode(Bool.self, forKey: .showCPUInMenuBar)
        self.showGPUInMenuBar = try c.decode(Bool.self, forKey: .showGPUInMenuBar)
        self.showMemoryInMenuBar = try c.decode(Bool.self, forKey: .showMemoryInMenuBar)
        self.showNetInMenuBar = try c.decode(Bool.self, forKey: .showNetInMenuBar)
        self.showDiskIOInMenuBar = try c.decode(Bool.self, forKey: .showDiskIOInMenuBar)
        self.showBatteryInMenuBar = try c.decode(Bool.self, forKey: .showBatteryInMenuBar)
        self.popoverTileIDs = try c.decode([String].self, forKey: .popoverTileIDs)
        self.hostsProfiles = try c.decode([HostsProfile].self, forKey: .hostsProfiles)
        self.snippets = try c.decode([SnippetItem].self, forKey: .snippets)
        self.scratchpadNotes = try c.decode([ScratchpadNote].self, forKey: .scratchpadNotes)
        self.rightClickConfig = try c.decode(RightClickHelperConfig.self, forKey: .rightClickConfig)
        self.activeRolePreset = try c.decodeIfPresent(String.self, forKey: .activeRolePreset)
        self.appLanguage = try c.decodeIfPresent(String.self, forKey: .appLanguage)
        self.enableMenuBarCollapse = try c.decodeIfPresent(Bool.self, forKey: .enableMenuBarCollapse)
        self.menuBarAutoRehideSeconds = try c.decodeIfPresent(Int.self, forKey: .menuBarAutoRehideSeconds)
        self.showNextMeetingInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showNextMeetingInMenuBar)
        self.hotkeyOverrides = try c.decodeIfPresent([HotkeyBackupEntry].self, forKey: .hotkeyOverrides)
        self.disabledHotkeys = try c.decodeIfPresent([UInt32].self, forKey: .disabledHotkeys)
        self.textExpanderEnabled = try c.decodeIfPresent(Bool.self, forKey: .textExpanderEnabled)
        self.textExpanderRules = try c.decodeIfPresent([TextExpansionRule].self, forKey: .textExpanderRules)
        self.aiProvider = try c.decodeIfPresent(String.self, forKey: .aiProvider)
        self.aiBaseURL = try c.decodeIfPresent(String.self, forKey: .aiBaseURL)
        self.aiModel = try c.decodeIfPresent(String.self, forKey: .aiModel)
        self.aiTemperature = try c.decodeIfPresent(Double.self, forKey: .aiTemperature)
        self.aiCustomSystemPrompt = try c.decodeIfPresent(String.self, forKey: .aiCustomSystemPrompt)
        self.aiPromptTemplates = try c.decodeIfPresent([AIPromptTemplate].self, forKey: .aiPromptTemplates)
    }
}

/// Portable JSON config export & import engine for migrating OmniKit settings across Macs.
public enum ConfigBackupEngine {
    public static func encode(_ backup: OmniKitConfigBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    public static func decode(_ data: Data) throws -> OmniKitConfigBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(OmniKitConfigBackup.self, from: data)
    }
}
