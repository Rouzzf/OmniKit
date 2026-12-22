import Foundation

public enum OmniDeepLinkAction: Sendable, Equatable {
    case capture(mode: String)
    case translate(text: String?)
    case focus(state: String)
    case keepAwake(state: String)
    case workflow(id: UUID?, name: String?)
    case scene(id: UUID?, name: String?)
    case tool(name: String, input: String?)
    case palette(query: String?)
    case menuBar(state: String)
}

public enum OmniURLSchemeEngine {
    public static let scheme = "omnikit"
    private static let validCaptureModes: Set<String> = ["region", "long", "pin", "ocr", "translate", "beautify"]
    private static let validToggleStates: Set<String> = ["on", "off", "toggle"]
    private static let validMenuBarStates: Set<String> = ["collapse", "expand", "toggle"]

    public static func parse(_ url: URL) -> OmniDeepLinkAction? {
        guard url.scheme?.lowercased() == scheme,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawHost = comps.host?.lowercased(), !rawHost.isEmpty else {
            return nil
        }

        let queryMap = Dictionary(
            (comps.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name.lowercased(), value)
            },
            uniquingKeysWith: { first, _ in first }
        )

        switch rawHost {
        case "capture":
            let mode = (queryMap["mode"] ?? "region").lowercased()
            guard validCaptureModes.contains(mode) else { return nil }
            return .capture(mode: mode)
        case "translate":
            return .translate(text: queryMap["text"])
        case "focus":
            let state = (queryMap["state"] ?? "toggle").lowercased()
            guard validToggleStates.contains(state) else { return nil }
            return .focus(state: state)
        case "keepawake":
            let state = (queryMap["state"] ?? "toggle").lowercased()
            guard validToggleStates.contains(state) else { return nil }
            return .keepAwake(state: state)
        case "workflow":
            let uuid = queryMap["id"].flatMap(UUID.init(uuidString:))
            let name = queryMap["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard uuid != nil || (name != nil && !name!.isEmpty) else { return nil }
            return .workflow(id: uuid, name: name?.isEmpty == true ? nil : name)
        case "scene":
            let uuid = queryMap["id"].flatMap(UUID.init(uuidString:))
            let name = queryMap["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard uuid != nil || (name != nil && !name!.isEmpty) else { return nil }
            return .scene(id: uuid, name: name?.isEmpty == true ? nil : name)
        case "tool":
            guard let name = queryMap["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return nil
            }
            return .tool(name: name, input: queryMap["input"])
        case "palette":
            return .palette(query: queryMap["q"] ?? queryMap["query"])
        case "menubar":
            let state = (queryMap["state"] ?? "toggle").lowercased()
            guard validMenuBarStates.contains(state) else { return nil }
            return .menuBar(state: state)
        default:
            return nil
        }
    }

    public static func urlString(for action: OmniDeepLinkAction) -> String {
        var comps = URLComponents()
        comps.scheme = scheme
        var items: [URLQueryItem] = []

        switch action {
        case .capture(let mode):
            comps.host = "capture"
            items.append(URLQueryItem(name: "mode", value: mode))
        case .translate(let text):
            comps.host = "translate"
            if let text, !text.isEmpty {
                items.append(URLQueryItem(name: "text", value: text))
            }
        case .focus(let state):
            comps.host = "focus"
            items.append(URLQueryItem(name: "state", value: state))
        case .keepAwake(let state):
            comps.host = "keepawake"
            items.append(URLQueryItem(name: "state", value: state))
        case .workflow(let id, let name):
            comps.host = "workflow"
            if let id { items.append(URLQueryItem(name: "id", value: id.uuidString)) }
            if let name, !name.isEmpty { items.append(URLQueryItem(name: "name", value: name)) }
        case .scene(let id, let name):
            comps.host = "scene"
            if let id { items.append(URLQueryItem(name: "id", value: id.uuidString)) }
            if let name, !name.isEmpty { items.append(URLQueryItem(name: "name", value: name)) }
        case .tool(let name, let input):
            comps.host = "tool"
            items.append(URLQueryItem(name: "name", value: name))
            if let input, !input.isEmpty { items.append(URLQueryItem(name: "input", value: input)) }
        case .palette(let query):
            comps.host = "palette"
            if let query, !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
        case .menuBar(let state):
            comps.host = "menubar"
            items.append(URLQueryItem(name: "state", value: state))
        }

        if !items.isEmpty {
            comps.queryItems = items
        }
        return comps.string ?? "\(scheme)://"
    }
}
