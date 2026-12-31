import Foundation

/// `.minecraft` ZIP 导入服务（v0.3.7 真机验证前 P0-2）。
///
/// 背景：本 App 的 `.minecraft` 固定在 `Paths.applicationSupportRoot/.minecraft`
/// （`MinecraftDirectoryLayout.defaultLayout.minecraftRoot`）；`App/Info.plist` 虽开了
/// `UIFileSharingEnabled`/`LSSupportsOpeningDocumentsInPlace`，但系统「文件」App 只能访问
/// Documents，无法把 `.minecraft` 写进 Application Support，且 TrollStore 设备通常无越狱。
/// 因此提供「选 zip → 后台解压到沙盒」的入口。
///
/// 诚实边界：本服务只负责把文件放进沙盒，**不启动游戏、不改实例配置、未真机验证，本版仍不能进游戏**。
enum MinecraftArchiveImporter {

    /// 解压目标判定结果（纯值语义）。
    enum Destination: Equatable {
        /// ZIP 顶层就是 `.minecraft/...` → 解压到 Application Support 根（自然得到 `.minecraft`）。
        case applicationSupport
        /// ZIP 顶层就是 `versions/`、`libraries/`、`assets/` 等 → 解压到 `.minecraft` 根。
        case minecraftRoot

        /// 面向 UI / 日志的说明文案。
        var displayName: String {
            switch self {
            case .applicationSupport:
                return "ZIP 顶层为 .minecraft/ → 解压到 Application Support/FCL-CE"
            case .minecraftRoot:
                return "ZIP 顶层为 versions/libraries 等 → 解压到 Application Support/FCL-CE/.minecraft"
            }
        }
    }

    /// 顶层结构判定结果（比 `Destination` 多出「空」与「不支持」两种需明确报错的情况）。
    enum Resolution: Equatable {
        /// 全部有效条目以 `.minecraft/` 开头 → 解到 Application Support 根。
        case applicationSupport
        /// 全部有效条目的顶层首段都属于 `.minecraft` 正式内容（versions/libraries/assets 等）→ 解到 .minecraft 根。
        case minecraftRoot
        /// 顶层不是 `.minecraft/` 也不是 `versions/` 等内容（如 `mc/.minecraft/...`、`minecraft/versions/...`）。
        case unsupportedTopLevel(prefix: String)
        /// 没有任何有效条目（空 zip / 只有目录与垃圾条目）。
        case empty
    }

    /// `.minecraft` 根目录下常见的顶层条目名集合（正式内容 + 常见启动器/模组元数据）。
    /// 用途：
    /// 1) 判定「整包多套一层」（如 `mc/.minecraft/...`、`minecraft/versions/...`）；
    /// 2) 命中白名单外的首段只作 warning 提示，不阻断导入（真实 `.minecraft` 顶层很杂）。
    static let minecraftTopLevelEntries: Set<String> = [
        // 正式内容
        "versions", "libraries", "assets", "saves", "mods", "resourcepacks", "shaderpacks",
        "config", "defaultconfigs", "kubejs", "schematics", "texturepacks", "datapacks",
        "options.txt", "optionsshaders.txt", "servers.dat", "usercache.json", "usernamecache.json",
        "realms_persistence.json", "launcher_profiles.json", "launcher_profiles_microsoft_store.json",
        "launcher_accounts.json", "hmclversion.cfg", "pack.mcmeta", "client.jar",
        // 运行期常见目录/文件
        "logs", "crash-reports", "debug", "screenshots", "tlauncher_profiles.json",
        "icons", "natives", "versions_backup", "libraries_backup",
        // 模组加载器/启动器常见隐藏目录（压缩工具可能保留）
        ".fabric", ".mixin.out", ".forge", ".quilt", ".optifine"
    ]

    /// 归一首段列表：取每个有效条目按 `/` 分割的第一段（供顶层判定与未知条目提示共用）。
    static func topLevelSegments(ofEntryNames names: [String]) -> [String] {
        return names.map { entry in
            return entry.split(separator: "/", maxSplits: 1).first.map(String.init) ?? entry
        }
    }

    /// 导入报告：写入统计 + 版本目录 + 缺项提示（报告只含统计与路径，不含任何凭据）。
    struct Report {
        var destination: Destination = .minecraftRoot
        var targetPath: String = ""
        var writtenFileCount: Int = 0
        var versionIDs: [String] = []
        var hasLibraries: Bool = false
        var hasAssets: Bool = false
        var warnings: [String] = []
        var message: String = ""
    }

    /// 打包建议（结果文案与启动页脚注共用；只有静态文本，不涉及文件系统）。
    static let packagingHint = "提示：ArchiveService 会把整个 zip 读入内存，建议只打包最小 .minecraft（versions/<版本>/、libraries/、assets/indexes/、assets/objects/，不含 saves/mods/截图），zip 体积建议 ≤ 约 500 MB。"

    /// 单文件 ZIP 体积告警阈值（500 MB）。
    static let recommendedMaxZipBytes: Int64 = 500 * 1024 * 1024

    /// 诚实口径后缀（所有结果文案统一带上）。
    static let honestNote = "未真机验证，本版仍不能进游戏"

    // MARK: - 纯函数判定（可在自检/单测中复用，不做任何 I/O）

    /// 过滤掉系统垃圾条目（`__MACOSX/`、`.DS_Store`、`._*`、`Thumbs.db`），返回有效条目名。
    static func meaningfulEntries(_ names: [String]) -> [String] {
        return names.filter { !ArchiveService.isJunkEntry($0) }
    }

    /// 判定解压目标（纯函数）。
    /// - 没有有效条目（空 zip / 只有目录与垃圾条目）→ `.empty`；
    /// - 全部有效条目以 `.minecraft/` 开头 → `.applicationSupport`；
    /// - 所有有效条目共享同一首段 X 且 X 不在 `.minecraft` 内容白名单内（如 `mc/.minecraft/...`、
    ///   `minecraft/versions/...`、单文件 `mc/options.txt`）→ `.unsupportedTopLevel(prefix: X)`；
    /// - 其余 → `.minecraftRoot`（白名单外的首段不阻断，由 `importArchive` 追加 warning 提示）。
    static func resolveDestination(forEntryNames names: [String]) -> Resolution {
        let meaningful = meaningfulEntries(names)
        guard !meaningful.isEmpty else { return .empty }
        if meaningful.allSatisfy({ $0 == ".minecraft" || $0.hasPrefix(".minecraft/") }) {
            return .applicationSupport
        }
        let firstSegments = topLevelSegments(ofEntryNames: meaningful)
        let uniqueFirstSegments = Array(Set(firstSegments))
        if uniqueFirstSegments.count == 1,
           let only = uniqueFirstSegments.first,
           !minecraftTopLevelEntries.contains(only) {
            return .unsupportedTopLevel(prefix: only)
        }
        return .minecraftRoot
    }

    // MARK: - 导入主流程

    /// 同步执行导入（调用方需自行在后台队列调用；本函数不做线程切换、不触碰 UI）。
    /// - Parameters:
    ///   - source: 用户通过 `.fileImporter` 选中的 zip（调用方负责安全作用域 URL 的 start/stop）。
    ///   - layout: 目标布局，默认 `MinecraftDirectoryLayout.defaultLayout`。
    ///   - applicationSupportRoot: `.minecraft` 的上级目录，默认 `Paths.applicationSupportRoot`。
    ///   - fileManager: 便于测试注入。
    /// - Returns: 成功返回 `Report`（含统计与提示），失败返回明确中文原因（`FclError.reason`）。
    static func importArchive(
        zip source: URL,
        layout: MinecraftDirectoryLayout = .defaultLayout,
        applicationSupportRoot: URL = Paths.applicationSupportRoot,
        fileManager: FileManager = .default
    ) -> Result<Report, FclError> {
        var warnings: [String] = []

        // 体积告警（不阻塞导入，只如实提示内存风险）。
        if let attributes = try? fileManager.attributesOfItem(atPath: source.path),
           let sizeNumber = attributes[.size] as? NSNumber,
           sizeNumber.int64Value > recommendedMaxZipBytes {
            let megabytes = sizeNumber.int64Value / (1024 * 1024)
            warnings.append("zip 体积约 \(megabytes) MB，超过建议上限 500 MB；ArchiveService 会整体读入内存，可能触发内存压力")
        }

        // 1) 探测条目并判定顶层结构。
        let entries: [String]
        switch ArchiveService.listEntries(zip: source) {
        case .success(let names):
            entries = names
        case .failure(let error):
            return .failure(error)
        }
        let destinationKind: Destination
        switch resolveDestination(forEntryNames: entries) {
        case .applicationSupport:
            destinationKind = .applicationSupport
        case .minecraftRoot:
            destinationKind = .minecraftRoot
        case .empty:
            return .failure(FclError.make(
                "MC_IMPORT_EMPTY",
                "ZIP 内没有可导入的文件条目（可能是空压缩包，或只含目录/__MACOSX/.DS_Store 等垃圾条目）；\(honestNote)"
            ))
        case .unsupportedTopLevel(let prefix):
            let prefixText = prefix.isEmpty ? "（未能识别）" : "\(prefix)/"
            return .failure(FclError.make(
                "MC_IMPORT_UNSUPPORTED_TOP_LEVEL",
                "ZIP 顶层结构不是 .minecraft/ 也不是 versions 等内容（检测到所有条目都在同一顶层目录：\(prefixText)）：请直接压缩 .minecraft 文件夹本身，或进入 .minecraft 内全选 versions/libraries/assets 后压缩再导入；\(honestNote)"
            ))
        }

        // 1.1) `.minecraft` 根目录模式：白名单外的顶层首段不阻断，只作 warning 如实提示。
        if destinationKind == .minecraftRoot {
            let unknownTopLevel = Array(Set(
                topLevelSegments(ofEntryNames: meaningfulEntries(entries))
                    .filter { !minecraftTopLevelEntries.contains($0) }
            )).sorted()
            if !unknownTopLevel.isEmpty {
                let preview = unknownTopLevel.prefix(8).joined(separator: "、")
                let suffix = unknownTopLevel.count > 8 ? " 等 \(unknownTopLevel.count) 项" : ""
                warnings.append("检测到额外/未知顶层条目：\(preview)\(suffix)（仍按 .minecraft 内容处理）")
            }
        }

        // 2) 解压到目标目录（跳过垃圾条目，路径穿越由 ArchiveService 既有逻辑拦截）。
        let target: URL = (destinationKind == .applicationSupport) ? applicationSupportRoot : layout.minecraftRoot
        do {
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true, attributes: nil)
        } catch {
            return .failure(FclError.make(
                "MC_IMPORT_TARGET_FAILED",
                "无法创建导入目标目录：\(target.path)；\(error.localizedDescription)；\(honestNote)",
                underlying: error
            ))
        }
        let written: [URL]
        switch ArchiveService.unpack(zip: source, to: target, skippingJunkEntries: true) {
        case .success(let urls):
            written = urls
        case .failure(let error):
            return .failure(error)
        }
        guard !written.isEmpty else {
            return .failure(FclError.make(
                "MC_IMPORT_NO_FILES",
                "ZIP 解压出 0 个文件（条目可能全部是目录、垃圾条目或不支持的类型）；\(honestNote)"
            ))
        }

        // 3) 扫描结果目录并统计（不依赖新接口，直接用 FileManager）。
        let versionIDs = versionDirectoryNames(in: layout, fileManager: fileManager)
        let hasLibraries = directoryExists(layout.librariesDirectory, fileManager: fileManager)
        let hasAssets = directoryExists(layout.assetsDirectory, fileManager: fileManager)

        if !directoryExists(layout.versionsDirectory, fileManager: fileManager) {
            warnings.append("未发现 .minecraft/versions/ 目录：已解压文件保留未删除，请确认 zip 内含 versions/<版本>/ 后重新导入")
        } else if versionIDs.isEmpty {
            warnings.append(".minecraft/versions/ 存在但没有任何版本子目录：已解压文件保留未删除，请确认 zip 内含 versions/<版本>/ 后重新导入")
        }

        // 4) 组装面向用户的报告文案（含择实例指引与诚实口径）。
        var lines: [String] = []
        lines.append("导入完成：写入 \(written.count) 个文件")
        lines.append("目标：\(destinationKind.displayName)（\(target.path)）")
        if versionIDs.isEmpty {
            lines.append("versions 下的版本目录：未发现")
        } else {
            let preview = versionIDs.prefix(6).joined(separator: "、")
            let suffix = versionIDs.count > 6 ? " 等" : ""
            lines.append("versions 下的版本目录（\(versionIDs.count) 个）：\(preview)\(suffix)")
        }
        lines.append("libraries：\(hasLibraries ? "已检测到" : "未检测到")；assets：\(hasAssets ? "已检测到" : "未检测到")")
        lines.append("请在「版本」/「启动」页选择与 versions 目录同名的实例（如 1.16.5 等），并确认实例版本号与之一致")
        for warning in warnings {
            lines.append("注意：\(warning)")
        }
        lines.append(honestNote)
        lines.append(packagingHint)
        let message = lines.joined(separator: "\n")

        let report = Report(
            destination: destinationKind,
            targetPath: target.path,
            writtenFileCount: written.count,
            versionIDs: versionIDs,
            hasLibraries: hasLibraries,
            hasAssets: hasAssets,
            warnings: warnings,
            message: message
        )
        Logging.structured("Minecraft zip 导入完成", fields: [
            "written": "\(written.count)",
            "versions": "\(versionIDs.count)",
            "libraries": "\(hasLibraries)",
            "assets": "\(hasAssets)",
            "warnings": "\(warnings.count)",
            "state": honestNote
        ])
        return .success(report)
    }

    /// 后台队列执行导入，完成后主线程回调（View 只负责选择文件与展示结果）。
    /// - Parameter onCompletion: 保证在主线程回调。
    static func importArchiveInBackground(
        zip source: URL,
        onCompletion: @escaping (Result<Report, FclError>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = importArchive(zip: source)
            DispatchQueue.main.async {
                onCompletion(result)
            }
        }
    }

    // MARK: - 私有工具

    /// 判断目录是否存在（不跟随同名文件的误判）。
    private static func directoryExists(_ url: URL, fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    /// 列出 `.minecraft/versions/` 下的一级版本目录名（排序返回；不存在或读取失败返回空数组）。
    private static func versionDirectoryNames(
        in layout: MinecraftDirectoryLayout,
        fileManager: FileManager
    ) -> [String] {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: layout.versionsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let names: [String] = entries.compactMap { url -> String? in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            let isDirectory = values?.isDirectory ?? false
            return isDirectory ? url.lastPathComponent : nil
        }
        return names.sorted()
    }
}
