import Foundation
import Combine

/// 光影包扫描/索引仓库（SH-01~SH-03）。
final class ShaderPackStore: JSONStore<ShaderPack> {
    init() {
        super.init(location: Paths.shaderPacksIndex)
    }

    func list() -> [ShaderPack] { items }

    /// 扫描 shaderpacks 目录（zip 或 .glsl 文件）。
    @discardableResult
    func scan() -> [ShaderPack] {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: Paths.shaderPacksRoot, includingPropertiesForKeys: nil) else {
            return items
        }
        var known = Dictionary(items.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
        for url in files where url.pathExtension.lowercased() == "zip" || url.pathExtension.lowercased() == "glsl" {
            if known[url.lastPathComponent] == nil {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                known[url.lastPathComponent] = ShaderPack(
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
