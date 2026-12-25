import Foundation

/// `.minecraft` 沙盒目录布局（M5 纯函数）：统一计算 `<Application Support/FCL-CE>/.minecraft` 及子目录。
/// 不改 `Paths.swift`（保持启动器既有资源目录语义），与 V9 的 `-Duser.home/-Duser.dir` 重定向约定一致。
/// 本类型只做路径计算，不做任何文件 I/O、不检查文件存在性。
struct MinecraftDirectoryLayout: Equatable {
    var minecraftRoot: URL

    /// 默认沙盒布局：`Paths.applicationSupportRoot/.minecraft`。
    static let defaultLayout = MinecraftDirectoryLayout(
        minecraftRoot: Paths.applicationSupportRoot.appendingPathComponent(".minecraft", isDirectory: true)
    )

    var versionsDirectory: URL {
        return minecraftRoot.appendingPathComponent("versions", isDirectory: true)
    }

    var librariesDirectory: URL {
        return minecraftRoot.appendingPathComponent("libraries", isDirectory: true)
    }

    var assetsDirectory: URL {
        return minecraftRoot.appendingPathComponent("assets", isDirectory: true)
    }

    var savesDirectory: URL {
        return minecraftRoot.appendingPathComponent("saves", isDirectory: true)
    }

    var modsDirectory: URL {
        return minecraftRoot.appendingPathComponent("mods", isDirectory: true)
    }

    /// 版本目录：`versions/<id>`。对 id 中的路径分隔符做安全替换，避免越界拼接。
    func versionDirectory(_ versionID: String) -> URL {
        let safeID = versionID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return versionsDirectory.appendingPathComponent(safeID, isDirectory: true)
    }

    /// 版本 JSON：`versions/<id>/<id>.json`。
    func versionJsonURL(_ versionID: String) -> URL {
        let safeID = versionID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return versionDirectory(versionID).appendingPathComponent("\(safeID).json", isDirectory: false)
    }

    /// 版本客户端 jar：`versions/<id>/<id>.jar`。
    func versionJarURL(_ versionID: String) -> URL {
        let safeID = versionID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return versionDirectory(versionID).appendingPathComponent("\(safeID).jar", isDirectory: false)
    }

    /// 依赖库 jar：`libraries/<relativePath>`。
    func libraryJarURL(_ relativePath: String) -> URL {
        return librariesDirectory.appendingPathComponent(relativePath, isDirectory: false)
    }

    /// assetIndex JSON：`assets/indexes/<indexID>.json`（对 id 中的路径分隔符做安全替换）。
    func assetIndexJsonURL(_ indexID: String) -> URL {
        let safeID = indexID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return assetsDirectory
            .appendingPathComponent("indexes", isDirectory: true)
            .appendingPathComponent("\(safeID).json", isDirectory: false)
    }

    /// 资源对象：`assets/objects/<hash前2位>/<hash>`。hash 不足 2 位时用 "00" 兜底（非法 hash 由 AssetIndexLoader 记 warning）。
    func assetObjectURL(_ hash: String) -> URL {
        let prefix = hash.count >= 2 ? String(hash.prefix(2)) : "00"
        return assetsDirectory
            .appendingPathComponent("objects", isDirectory: true)
            .appendingPathComponent(prefix, isDirectory: true)
            .appendingPathComponent(hash, isDirectory: false)
    }

    /// 供自检页展示的布局清单（相对路径 + 沙盒根）。
    func layoutLines() -> [String] {
        return [
            ".minecraft 根：\(minecraftRoot.path)",
            ".minecraft/versions/（版本 JSON 与客户端 jar）",
            ".minecraft/libraries/（依赖库 jar）",
            ".minecraft/assets/objects/<hash前2位>/<hash>（资源对象）",
            ".minecraft/saves/（世界存档）",
            ".minecraft/mods/（模组）",
            "说明：位于 App 容器沙盒，V9 真机校验；本版仅路径规划，不读真实 .minecraft"
        ]
    }
}
