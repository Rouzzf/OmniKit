import Foundation

public struct PortEntry: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let pid: Int32
    public let processName: String
    public let user: String
    public let port: Int
    public let address: String
    public let protocolName: String
    public let ipVersion: String

    public init(
        pid: Int32,
        processName: String,
        user: String,
        port: Int,
        address: String,
        protocolName: String = "TCP",
        ipVersion: String = "IPv4"
    ) {
        self.id = "\(pid)-\(protocolName)-\(ipVersion)-\(address)-\(port)"
        self.pid = pid
        self.processName = processName
        self.user = user
        self.port = port
        self.address = address
        self.protocolName = protocolName
        self.ipVersion = ipVersion
    }

    public var localURLString: String {
        "http://localhost:\(port)"
    }
}

public struct HostsProfile: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public var name: String
    public var content: String
    public var isEnabled: Bool
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        content: String,
        isEnabled: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.content = content
        self.isEnabled = isEnabled
        self.updatedAt = updatedAt
    }
}

public struct SnippetItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public var title: String
    public var keyword: String
    public var category: String
    public var content: String
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        keyword: String,
        category: String = OmniL10n.loc("通用"),
        content: String,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.keyword = keyword
        self.category = category
        self.content = content
        self.updatedAt = updatedAt
    }
}
