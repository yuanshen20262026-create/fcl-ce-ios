import Foundation

/// 统一路径解析；禁止在其它文件硬编码应用数据目录。
/// 所有数据位于 Application Support/FCL-CE 下。
enum Paths {
    static let appDirectoryName = "FCL-CE"

    static var applicationSupportRoot: URL {
        let urls = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        guard let base = urls.first else {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent(appDirectoryName, isDirectory: true)
        }
        return base.appendingPathComponent(appDirectoryName, isDirectory: true)
    }

    static var profilesRoot: URL { applicationSupportRoot.appendingPathComponent("instances", isDirectory: true) }
    static var versionsRoot: URL { applicationSupportRoot.appendingPathComponent("versions", isDirectory: true) }
    static var librariesRoot: URL { applicationSupportRoot.appendingPathComponent("libraries", isDirectory: true) }
    static var assetsRoot: URL { applicationSupportRoot.appendingPathComponent("assets", isDirectory: true) }
    static var logsRoot: URL { applicationSupportRoot.appendingPathComponent("logs", isDirectory: true) }
    static var cacheRoot: URL { applicationSupportRoot.appendingPathComponent("cache", isDirectory: true) }

    static var profilesIndex: URL { applicationSupportRoot.appendingPathComponent("profiles.json") }
    static var configFile: URL { applicationSupportRoot.appendingPathComponent("config.json") }
    static var modsIndex: URL { applicationSupportRoot.appendingPathComponent("mods.json") }
    static var worldsIndex: URL { applicationSupportRoot.appendingPathComponent("worlds.json") }
    static var blueprintsIndex: URL { applicationSupportRoot.appendingPathComponent("blueprints.json") }
    static var layoutsIndex: URL { applicationSupportRoot.appendingPathComponent("layouts.json") }

    static var requiredDirectories: [URL] {
        [
            applicationSupportRoot,
            profilesRoot,
            versionsRoot,
            librariesRoot,
            assetsRoot,
            logsRoot,
            cacheRoot
        ]
    }

    static func ensureDirectories() throws {
        let manager = FileManager.default
        for url in requiredDirectories {
            try manager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        }
    }
}
