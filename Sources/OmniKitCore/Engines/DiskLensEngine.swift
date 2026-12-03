import Foundation

public struct DiskTreeNode: Identifiable, Sendable, Equatable {
    public let id: String
    public let url: URL
    public let name: String
    public let sizeBytes: UInt64
    public let isDirectory: Bool
    public let itemCount: Int
    public let children: [DiskTreeNode]

    public init(
        url: URL,
        name: String,
        sizeBytes: UInt64,
        isDirectory: Bool,
        itemCount: Int,
        children: [DiskTreeNode]
    ) {
        self.id = url.path
        self.url = url
        self.name = name
        self.sizeBytes = sizeBytes
        self.isDirectory = isDirectory
        self.itemCount = itemCount
        self.children = children
    }
}

/// Fast recursive disk space analyzer with drill-down child rankings (DaisyDisk / GrandPerspective-style).
public enum DiskLensEngine {
    public static func scanDirectory(
        _ rootURL: URL,
        maxDepth: Int = 2,
        maxChildrenPerLevel: Int = 80
    ) -> DiskTreeNode {
        scanNode(rootURL, remainingDepth: maxDepth, maxChildren: maxChildrenPerLevel)
    }

    private static func scanNode(_ url: URL, remainingDepth: Int, maxChildren: Int) -> DiskTreeNode {
        let fm = FileManager.default
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return DiskTreeNode(url: url, name: name, sizeBytes: 0, isDirectory: false, itemCount: 0, children: [])
        }
        if !isDir.boolValue {
            let rv = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            let sz = UInt64(max(0, rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0))
            return DiskTreeNode(url: url, name: name, sizeBytes: sz, isDirectory: false, itemCount: 1, children: [])
        }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        let directChildren = (try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        )) ?? []

        var childNodes: [DiskTreeNode] = []
        var totalSize: UInt64 = 0
        var totalItems = 0

        for child in directChildren {
            let rv = try? child.resourceValues(forKeys: Set(keys))
            if rv?.isSymbolicLink == true { continue }
            let childIsDir = rv?.isDirectory ?? false

            if !childIsDir {
                let sz = UInt64(max(0, rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0))
                totalSize += sz
                totalItems += 1
                childNodes.append(DiskTreeNode(
                    url: child,
                    name: child.lastPathComponent,
                    sizeBytes: sz,
                    isDirectory: false,
                    itemCount: 1,
                    children: []
                ))
            } else if remainingDepth > 0 {
                let sub = scanNode(child, remainingDepth: remainingDepth - 1, maxChildren: maxChildren)
                totalSize += sub.sizeBytes
                totalItems += sub.itemCount
                childNodes.append(sub)
            } else {
                let agg = measureSubtreeFast(child)
                totalSize += agg.size
                totalItems += agg.count
                childNodes.append(DiskTreeNode(
                    url: child,
                    name: child.lastPathComponent,
                    sizeBytes: agg.size,
                    isDirectory: true,
                    itemCount: agg.count,
                    children: []
                ))
            }
        }

        let sortedChildren = Array(
            childNodes
                .sorted { $0.sizeBytes > $1.sizeBytes }
                .prefix(maxChildren)
        )
        return DiskTreeNode(
            url: url,
            name: name,
            sizeBytes: totalSize,
            isDirectory: true,
            itemCount: max(1, totalItems),
            children: sortedChildren
        )
    }

    private static func measureSubtreeFast(_ dir: URL) -> (size: UInt64, count: Int) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let en = fm.enumerator(
            at: dir,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else {
            return (0, 0)
        }

        var sum: UInt64 = 0
        var count = 0
        for case let fileURL as URL in en {
            let rv = try? fileURL.resourceValues(forKeys: Set(keys))
            if rv?.isSymbolicLink == true { continue }
            if rv?.isRegularFile == true {
                sum += UInt64(max(0, rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0))
                count += 1
            }
        }
        return (sum, count)
    }
}
