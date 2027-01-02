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

    // 基础目录
    static var profilesRoot: URL { applicationSupportRoot.appendingPathComponent("instances", isDirectory: true) }
    static var versionsRoot: URL { applicationSupportRoot.appendingPathComponent("versions", isDirectory: true) }
    static var librariesRoot: URL { applicationSupportRoot.appendingPathComponent("libraries", isDirectory: true) }
    static var assetsRoot: URL { applicationSupportRoot.appendingPathComponent("assets", isDirectory: true) }
    static var logsRoot: URL { applicationSupportRoot.appendingPathComponent("logs", isDirectory: true) }
    static var cacheRoot: URL { applicationSupportRoot.appendingPathComponent("cache", isDirectory: true) }

    // Batch A 新增资源目录
    static var resourcePacksRoot: URL { applicationSupportRoot.appendingPathComponent("resourcepacks", isDirectory: true) }
    static var shaderPacksRoot: URL { applicationSupportRoot.appendingPathComponent("shaderpacks", isDirectory: true) }
    static var modpacksRoot: URL { applicationSupportRoot.appendingPathComponent("modpacks", isDirectory: true) }
    static var blueprintsRoot: URL { applicationSupportRoot.appendingPathComponent("schematics", isDirectory: true) }
    static var backupsRoot: URL { applicationSupportRoot.appendingPathComponent("backups", isDirectory: true) }
    static var snapshotsRoot: URL { applicationSupportRoot.appendingPathComponent("snapshots", isDirectory: true) }
    static var themesRoot: URL { applicationSupportRoot.appendingPathComponent("themes", isDirectory: true) }
    static var tempRoot: URL { applicationSupportRoot.appendingPathComponent("temp", isDirectory: true) }
    /// v0.4.0：本地皮肤目录（`skins/<账户标识>.png`，仅用户本地提供的 PNG，不进包）。
    static var skinsRoot: URL { applicationSupportRoot.appendingPathComponent("skins", isDirectory: true) }

    /// 本地皮肤文件路径（按账户标识命名，扩展名固定 png）。
    static func skinFileURL(accountId: String) -> URL {
        let safe = accountId.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return skinsRoot.appendingPathComponent("\(safe).png", isDirectory: false)
    }

    /// 某个实例的 saves 目录。
    static func savesDirectory(profileId: String) -> URL {
        profilesRoot.appendingPathComponent(profileId, isDirectory: true)
            .appendingPathComponent("saves", isDirectory: true)
    }

    /// 某个实例的 mods 目录。
    static func modsDirectory(profileId: String) -> URL {
        profilesRoot.appendingPathComponent(profileId, isDirectory: true)
            .appendingPathComponent("mods", isDirectory: true)
    }

    // 索引文件
    static var profilesIndex: URL { applicationSupportRoot.appendingPathComponent("profiles.json") }
    static var configFile: URL { applicationSupportRoot.appendingPathComponent("config.json") }
    static var modsIndex: URL { applicationSupportRoot.appendingPathComponent("mods.json") }
    static var worldsIndex: URL { applicationSupportRoot.appendingPathComponent("worlds.json") }
    static var blueprintsIndex: URL { applicationSupportRoot.appendingPathComponent("blueprints.json") }
    static var layoutsIndex: URL { applicationSupportRoot.appendingPathComponent("layouts.json") }

    // Batch A 新增索引文件
    static var accountsIndex: URL { applicationSupportRoot.appendingPathComponent("accounts.json") }
    static var authServersIndex: URL { applicationSupportRoot.appendingPathComponent("auth_servers.json") }
    static var resourcePacksIndex: URL { applicationSupportRoot.appendingPathComponent("resourcepacks.json") }
    static var shaderPacksIndex: URL { applicationSupportRoot.appendingPathComponent("shaderpacks.json") }
    static var modpacksIndex: URL { applicationSupportRoot.appendingPathComponent("modpacks.json") }
    static var downloadTasksIndex: URL { applicationSupportRoot.appendingPathComponent("download_tasks.json") }
    static var modPresetsIndex: URL { applicationSupportRoot.appendingPathComponent("mod_presets.json") }
    static var snapshotsIndex: URL { applicationSupportRoot.appendingPathComponent("snapshots.json") }
    static var relayNodesIndex: URL { applicationSupportRoot.appendingPathComponent("relay_nodes.json") }
    static var sessionsIndex: URL { applicationSupportRoot.appendingPathComponent("sessions.json") }

    static var requiredDirectories: [URL] {
        [
            applicationSupportRoot,
            profilesRoot,
            versionsRoot,
            librariesRoot,
            assetsRoot,
            logsRoot,
            cacheRoot,
            resourcePacksRoot,
            shaderPacksRoot,
            modpacksRoot,
            blueprintsRoot,
            backupsRoot,
            snapshotsRoot,
            themesRoot,
            tempRoot,
            skinsRoot
        ]
    }

    static func ensureDirectories() throws {
        let manager = FileManager.default
        for url in requiredDirectories {
            try manager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        }
    }
}
