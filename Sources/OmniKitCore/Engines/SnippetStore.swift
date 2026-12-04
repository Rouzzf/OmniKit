import Foundation

public final class SnippetStore {
    public private(set) var snippets: [SnippetItem] = []
    public let storageDirectory: URL?
    private let fileName = "snippets.json"

    public init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory
        let shouldSeedDefaults = (storageDirectory == nil) || !(fileURL().map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        load()
        if snippets.isEmpty && shouldSeedDefaults {
            snippets = Self.defaultSnippets
            save()
        }
    }

    public static let defaultSnippets: [SnippetItem] = [
        SnippetItem(
            title: OmniL10n.loc("Git 撤销最近一次提交 (保留改动)"),
            keyword: "git-undo",
            category: "Git",
            content: "git reset --soft HEAD~1"
        ),
        SnippetItem(
            title: OmniL10n.loc("Git 清理已合并本地分支"),
            keyword: "git-clean",
            category: "Git",
            content: "git branch --merged | egrep -v \"(^\\*|main|master|dev)\" | xargs git branch -d"
        ),
        SnippetItem(
            title: OmniL10n.loc("Docker 清理悬空镜像与容器"),
            keyword: "docker-prune",
            category: "Docker",
            content: "docker system prune -af --volumes"
        ),
        SnippetItem(
            title: OmniL10n.loc("cURL 发送 JSON POST 请求"),
            keyword: "curl-json",
            category: "HTTP",
            content: """
            curl -X POST https://api.example.com/v1/resource \\
              -H "Content-Type: application/json" \\
              -d '{"key":"value"}'
            """
        ),
        SnippetItem(
            title: OmniL10n.loc("生成 Ed25519 SSH 密钥"),
            keyword: "ssh-keygen",
            category: "SSH",
            content: "ssh-keygen -t ed25519 -C \"dev@example.com\""
        ),
        SnippetItem(
            title: OmniL10n.loc("查找当前目录大于 100MB 的文件"),
            keyword: "find-large",
            category: "Shell",
            content: "find . -type f -size +100M -exec ls -lh {} +"
        )
    ]

    public func add(title: String, keyword: String, category: String, content: String) -> SnippetItem {
        let item = SnippetItem(title: title, keyword: keyword, category: category, content: content)
        snippets.insert(item, at: 0)
        save()
        return item
    }

    public func update(_ item: SnippetItem) {
        guard let idx = snippets.firstIndex(where: { $0.id == item.id }) else { return }
        var updated = item
        updated.updatedAt = Date()
        snippets[idx] = updated
        save()
    }

    public func delete(id: UUID) {
        snippets.removeAll { $0.id == id }
        save()
    }

    public func replaceAll(_ nextSnippets: [SnippetItem]) {
        snippets = nextSnippets
        save()
    }

    public func filtered(query: String, category: String? = nil) -> [SnippetItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return snippets.filter { item in
            if let category, !category.isEmpty, category != "全部", item.category != category {
                return false
            }
            if q.isEmpty { return true }
            return item.title.lowercased().contains(q)
                || item.keyword.lowercased().contains(q)
                || item.category.lowercased().contains(q)
                || item.content.lowercased().contains(q)
        }
    }

    private func fileURL() -> URL? {
        storageDirectory?.appendingPathComponent(fileName)
    }

    private func load() {
        guard let url = fileURL(), let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([SnippetItem].self, from: data) {
            snippets = decoded
        } else {
            let backupURL = url.deletingPathExtension().appendingPathExtension("corrupt.json")
            if !FileManager.default.fileExists(atPath: backupURL.path) {
                try? FileManager.default.copyItem(at: url, to: backupURL)
            }
        }
    }

    private func save() {
        guard let dir = storageDirectory, let url = fileURL() else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snippets) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
