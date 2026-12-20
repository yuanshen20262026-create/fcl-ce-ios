import Foundation
import Combine

/// 资源包扫描/索引仓库（R-01~R-03）。
final class ResourcePackStore: JSONStore<ResourcePack> {
    init() {
        super.init(location: Paths.resourcePacksIndex)
    }

    func list() -> [ResourcePack] { items }

    /// 扫描资源包目录，增量合并索引。
    @discardableResult
    func scan() -> [ResourcePack] {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: Paths.resourcePacksRoot, includingPropertiesForKeys: nil) else {
            return items
        }
        var known = Dictionary(items.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
        for url in files where url.pathExtension.lowercased() == "zip" {
            if known[url.lastPathComponent] == nil {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                known[url.lastPathComponent] = ResourcePack(
                    identifier: UUID().uuidString,
                    fileName: url.lastPathComponent,
                    displayName: url.deletingPathExtension().lastPathComponent,
                    fileSize: Int64(size)
                )
            }
        }
        items = known.values.sorted { $0.displayName < $1.displayName }
        try? persist()
        return items
    }

    func toggle(identifier: String) throws {
        guard let index = items.firstIndex(where: { $0.identifier == identifier }) else { return }
        items[index].isEnabled.toggle()
        try persist()
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}
