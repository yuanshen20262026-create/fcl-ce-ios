import Foundation

/// 资源包目录真实扫描（R-01，v0.3.2）：扫描 `resourcepacks/` 下的**目录与 zip 文件**，
/// 读取 `pack.mcmeta`（zip 内用 `ArchiveService` 读条目；目录直接读文件）解析
/// `pack.pack_format` 与 `pack.description`（字符串 / `{"text": ...}` / `{"translate": ...}` 取兜底）。
/// 能力边界：
/// - 只读 `resourcepacks/` 一级条目；目录大小递归统计（跳过隐藏文件）；
/// - zip 只读 `pack.mcmeta` 单个条目并列出条目名判断图标/资源目录；不做超大图（pack.png）解析，
///   仅标注「包含 pack.png / assets 目录」；
/// - 不校验资源包与游戏版本的真实兼容性，pack_format 仅作展示。
enum ResourcePackScanner {
    /// 一次扫描的结果（索引合并前的原始条目）。
    struct ScannedEntry: Equatable {
        var fileName: String
        var displayName: String
        var fileSize: Int64
        var isDirectory: Bool
        var packFormat: Int?
        var packDescription: String
        var iconNote: String
        var scanNote: String
    }

    /// 扫描结果摘要。
    struct ScanResult: Equatable {
        var rootPath: String = ""
        var entries: [ScannedEntry] = []
        var directoryCount: Int = 0
        var zipCount: Int = 0
        var parsedManifestCount: Int = 0
        var fallbackCount: Int = 0
        var emptyDirectory: Bool = false
    }

    /// 纯函数：解析 `pack.mcmeta` JSON；缺 `pack` 对象或非法 JSON 返回 nil。
    static func parseMCMeta(_ data: Data) -> (packFormat: Int?, description: String)? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let root = object as? [String: Any],
              let pack = root["pack"] as? [String: Any] else {
            return nil
        }
        let format = intValue(pack["pack_format"])
        let description = describe(pack["description"])
        return (format, description)
    }

    /// 纯函数：解析 `pack.description`（字符串 / `{"text":...}` / `{"translate":...}` 兜底）。
    static func describe(_ raw: Any?) -> String {
        if let text = raw as? String {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let object = raw as? [String: Any] {
            if let text = object["text"] as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let translate = object["translate"] as? String {
                let trimmed = translate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return ""
    }

    /// 扫描资源包根目录（目录缺失/不可读返回明确 `FclError`）。
    static func scan(root: URL, fileManager: FileManager = .default) -> Result<ScanResult, FclError> {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(FclError.make("RESOURCEPACKS_DIR_MISSING", "未找到资源包目录：\(root.path)"))
        }
        let children: [URL]
        do {
            children = try fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return .failure(FclError.make("RESOURCEPACKS_DIR_UNREADABLE", "无法读取资源包目录", underlying: error))
        }

        var result = ScanResult(rootPath: root.path)
        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                result.directoryCount += 1
                let entry = scanDirectoryPack(child, fileManager: fileManager, result: &result)
                result.entries.append(entry)
            } else if child.pathExtension.lowercased() == "zip" {
                result.zipCount += 1
                let entry = scanZipPack(child, fileManager: fileManager, result: &result)
                result.entries.append(entry)
            }
        }
        result.emptyDirectory = result.entries.isEmpty
        return .success(result)
    }

    // MARK: - 私有

    private static func scanDirectoryPack(
        _ folder: URL,
        fileManager: FileManager,
        result: inout ScanResult
    ) -> ScannedEntry {
        let name = folder.lastPathComponent
        let size = directoryByteSize(folder, fileManager: fileManager)
        var format: Int? = nil
        var description = ""
        var note = ""
        if let data = AtomicFile.readIfExists(from: folder.appendingPathComponent("pack.mcmeta")),
           let meta = parseMCMeta(data) {
            format = meta.packFormat
            description = meta.description
            result.parsedManifestCount += 1
        } else {
            note = "缺少或无法解析 pack.mcmeta"
            result.fallbackCount += 1
        }
        var iconNote = ""
        if fileManager.fileExists(atPath: folder.appendingPathComponent("pack.png").path) {
            iconNote = "含 pack.png（未解析图像）"
        }
        if fileManager.fileExists(atPath: folder.appendingPathComponent("assets").path) {
            iconNote = iconNote.isEmpty ? "含 assets 目录" : iconNote + "；含 assets 目录"
        }
        return ScannedEntry(
            fileName: name,
            displayName: name,
            fileSize: size,
            isDirectory: true,
            packFormat: format,
            packDescription: description,
            iconNote: iconNote,
            scanNote: note.isEmpty ? "目录资源包" : note
        )
    }

    private static func scanZipPack(
        _ zip: URL,
        fileManager: FileManager,
        result: inout ScanResult
    ) -> ScannedEntry {
        let name = zip.lastPathComponent
        let size = Int64((try? zip.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        var format: Int? = nil
        var description = ""
        var note = ""
        var iconNote = ""

        switch ArchiveService.listEntries(zip: zip) {
        case .failure(let error):
            note = "zip 读取失败：\(error.reason)"
            result.fallbackCount += 1
        case .success(let names):
            if names.contains("pack.png") {
                iconNote = "含 pack.png（未解析图像）"
            }
            if names.contains(where: { $0.hasPrefix("assets/") }) {
                iconNote = iconNote.isEmpty ? "含 assets 目录" : iconNote + "；含 assets 目录"
            }
            if names.contains("pack.mcmeta") {
                switch ArchiveService.readEntries(zip: zip, names: ["pack.mcmeta"], maximumBytes: 256 * 1024) {
                case .failure(let error):
                    note = "pack.mcmeta 读取失败：\(error.reason)"
                    result.fallbackCount += 1
                case .success(let entries):
                    if let data = entries["pack.mcmeta"], let meta = parseMCMeta(data) {
                        format = meta.packFormat
                        description = meta.description
                        result.parsedManifestCount += 1
                    } else {
                        note = "pack.mcmeta 无法解析"
                        result.fallbackCount += 1
                    }
                }
            } else {
                note = "zip 内缺少 pack.mcmeta"
                result.fallbackCount += 1
            }
        }
        return ScannedEntry(
            fileName: name,
            displayName: zip.deletingPathExtension().lastPathComponent,
            fileSize: size,
            isDirectory: false,
            packFormat: format,
            packDescription: description,
            iconNote: iconNote,
            scanNote: note.isEmpty ? "zip 资源包" : note
        )
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let number = raw as? NSNumber { return number.intValue }
        if let text = raw as? String { return Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    /// 递归统计目录字节数（跳过隐藏项；不可读返回 0）。
    private static func directoryByteSize(_ folder: URL, fileManager: FileManager) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}
