import Foundation
import Compression

/// 世界目录扫描 + level.dat 解析（W-01，v0.3.1）：纯 Swift、可离线断言。
/// 能力边界（诚实声明）：
/// - `saves/` 扫描只读一级子目录，统计文件总字节数与修改时间；
/// - `level.dat` 为 gzip 压缩的 NBT：先按 RFC 1952 剥掉 gzip 头尾，再用系统
///   `Compression.framework` 解 raw deflate，最后按公开 NBT 标签结构读取
///   `Data.LevelName` / `Data.Version.Name` / `DataVersion` / `Difficulty`；
/// - inflate 的 `COMPRESSION_ZLIB` 运行时兼容性待真机确认；解压或 NBT 解析失败时
///   回退为目录名（`nameSource = "目录名"`）并写明原因，绝不伪造世界名；
/// - 不做区块级（region）完整性与损坏校验。
enum WorldScanner {
    /// level.dat 中读取到的关键字段。
    struct LevelDatSummary: Equatable {
        var worldName: String = ""
        var minecraftVersion: String = ""
        var dataVersion: Int? = nil
        var difficulty: Int = 2
    }

    /// 单个世界目录的扫描条目。
    struct ScanEntry: Equatable {
        var folderName: String
        var worldName: String
        var minecraftVersion: String
        var byteSize: Int64
        var lastModified: Date
        var nameSource: String
        var levelDatNote: String
        var hasLevelDat: Bool
        var difficulty: String
    }

    /// 一次扫描的结果摘要。
    struct ScanOutcome: Equatable {
        var savesPath: String
        var entries: [ScanEntry]
        var levelDatParsed: Int
        var fallbackCount: Int
    }

    // MARK: - gzip（RFC 1952）

    /// 纯函数：解开 gzip（头 + raw deflate + 8 字节尾）；非法或超限返回 nil。
    static func gunzip(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 18 else { return nil }
        guard bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 0x08 else { return nil }
        let flags = bytes[3]
        var index = 10
        // FEXTRA
        if flags & 0x04 != 0 {
            guard index + 2 <= bytes.count else { return nil }
            let extraLength = Int(bytes[index]) | (Int(bytes[index + 1]) << 8)
            index += 2 + extraLength
        }
        // FNAME
        if flags & 0x08 != 0 {
            while index < bytes.count && bytes[index] != 0 { index += 1 }
            index += 1
        }
        // FCOMMENT
        if flags & 0x10 != 0 {
            while index < bytes.count && bytes[index] != 0 { index += 1 }
            index += 1
        }
        // FHCRC
        if flags & 0x02 != 0 {
            index += 2
        }
        guard index + 8 <= bytes.count else { return nil }
        let trailerStart = bytes.count - 8
        guard index < trailerStart else { return nil }
        let isize = Int(bytes[trailerStart])
            | (Int(bytes[trailerStart + 1]) << 8)
            | (Int(bytes[trailerStart + 2]) << 16)
            | (Int(bytes[trailerStart + 3]) << 24)
        guard isize > 0, isize <= 16 * 1024 * 1024 else { return nil }
        let compressed = Array(bytes[index..<trailerStart])
        var output = [UInt8](repeating: 0, count: isize)
        let decoded = compressed.withUnsafeBytes { (rawBuffer: UnsafeRawBufferPointer) -> Int in
            guard let source = rawBuffer.baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { (destBuffer: UnsafeMutableRawBufferPointer) -> Int in
                guard let destination = destBuffer.baseAddress else { return 0 }
                return compression_decode_buffer(
                    destination,
                    isize,
                    source,
                    compressed.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decoded == isize else { return nil }
        return Data(output)
    }

    // MARK: - 最小 NBT 读取（level.dat）

    /// 纯函数：解析已解压的 level.dat NBT，只提取世界名 / 版本 / 数据版本 / 难度。
    /// 非法或结构损坏返回 nil（不伪造数据）。
    static func parseLevelDat(_ data: Data) -> LevelDatSummary? {
        var cursor = Cursor(bytes: [UInt8](data))
        guard let rootType = cursor.readUInt8(), rootType == 10 else { return nil }
        guard cursor.readString() != nil else { return nil }
        var summary = LevelDatSummary()
        var captured = false
        let ok = parseCompoundBody(
            &cursor,
            depth: 0,
            collecting: false,
            versionScope: false,
            summary: &summary,
            captured: &captured
        )
        guard ok, captured else { return nil }
        return summary
    }

    private static func parseCompoundBody(
        _ cursor: inout Cursor,
        depth: Int,
        collecting: Bool,
        versionScope: Bool,
        summary: inout LevelDatSummary,
        captured: inout Bool
    ) -> Bool {
        guard depth <= 8 else { return false }
        while true {
            guard let tagType = cursor.readUInt8() else { return false }
            if tagType == 0 { return true }
            guard let name = cursor.readString() else { return false }
            if tagType == 10 {
                let childCollecting = collecting || (depth == 0 && name == "Data")
                let childVersionScope = collecting && name == "Version"
                if !parseCompoundBody(
                    &cursor,
                    depth: depth + 1,
                    collecting: childCollecting,
                    versionScope: childVersionScope,
                    summary: &summary,
                    captured: &captured
                ) {
                    return false
                }
                continue
            }
            switch tagType {
            case 1:
                guard let raw = cursor.readUInt8() else { return false }
                if collecting && name == "Difficulty" {
                    summary.difficulty = Int(Int8(bitPattern: raw))
                    captured = true
                }
            case 3:
                guard let value = cursor.readInt32BE() else { return false }
                if collecting && name == "DataVersion" {
                    summary.dataVersion = Int(value)
                    captured = true
                }
            case 8:
                guard let value = cursor.readString() else { return false }
                if collecting && name == "LevelName" {
                    summary.worldName = value
                    captured = true
                } else if versionScope && name == "Name" {
                    summary.minecraftVersion = value
                    captured = true
                }
            default:
                if !skipPayload(tagType, cursor: &cursor, depth: depth) { return false }
            }
        }
    }

    private static func skipPayload(_ type: UInt8, cursor: inout Cursor, depth: Int) -> Bool {
        guard depth <= 16 else { return false }
        switch type {
        case 0:
            return true
        case 1:
            return cursor.skip(1)
        case 2:
            return cursor.skip(2)
        case 3:
            return cursor.skip(4)
        case 4:
            return cursor.skip(8)
        case 5:
            return cursor.skip(4)
        case 6:
            return cursor.skip(8)
        case 7:
            guard let length = cursor.readInt32BE(), length >= 0 else { return false }
            return cursor.skip(Int(length))
        case 8:
            return cursor.readString() != nil
        case 9:
            guard let elementType = cursor.readUInt8(),
                  let length = cursor.readInt32BE(),
                  length >= 0 else { return false }
            if length == 0 || elementType == 0 { return true }
            for _ in 0..<Int(length) {
                if !skipPayload(elementType, cursor: &cursor, depth: depth + 1) { return false }
            }
            return true
        case 10:
            while true {
                guard let childType = cursor.readUInt8() else { return false }
                if childType == 0 { return true }
                guard cursor.readString() != nil else { return false }
                if !skipPayload(childType, cursor: &cursor, depth: depth + 1) { return false }
            }
        case 11:
            guard let length = cursor.readInt32BE(), length >= 0 else { return false }
            return cursor.skip(Int(length) * 4)
        case 12:
            guard let length = cursor.readInt32BE(), length >= 0 else { return false }
            return cursor.skip(Int(length) * 8)
        default:
            return false
        }
    }

    private struct Cursor {
        let bytes: [UInt8]
        var offset: Int = 0

        mutating func readUInt8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            let value = bytes[offset]
            offset += 1
            return value
        }

        mutating func readUInt16BE() -> UInt16? {
            guard offset + 2 <= bytes.count else { return nil }
            let value = (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
            offset += 2
            return value
        }

        mutating func readInt32BE() -> Int32? {
            guard offset + 4 <= bytes.count else { return nil }
            let value = (UInt32(bytes[offset]) << 24)
                | (UInt32(bytes[offset + 1]) << 16)
                | (UInt32(bytes[offset + 2]) << 8)
                | UInt32(bytes[offset + 3])
            offset += 4
            return Int32(bitPattern: value)
        }

        mutating func skip(_ count: Int) -> Bool {
            guard count >= 0, offset + count <= bytes.count else { return false }
            offset += count
            return true
        }

        mutating func readString() -> String? {
            guard let length = readUInt16BE() else { return nil }
            let count = Int(length)
            guard offset + count <= bytes.count else { return nil }
            let slice = bytes[offset..<(offset + count)]
            offset += count
            return String(bytes: slice, encoding: .utf8)
        }
    }

    // MARK: - 纯函数映射

    /// 纯函数：DataVersion → 公开版本号（只列确定映射；未知返回「数据版本 N」）。
    static func minecraftVersion(dataVersion: Int?) -> String {
        guard let value = dataVersion else { return "未知" }
        let table: [Int: String] = [
            3465: "1.20.1",
            3463: "1.20",
            3337: "1.19.4",
            3120: "1.19.2",
            2975: "1.18.2",
            2730: "1.17.1",
            2586: "1.16.5",
            2230: "1.15.2",
            1976: "1.14.4",
            1631: "1.13.2",
            1519: "1.12.2",
            1343: "1.10.2",
            922: "1.9"
        ]
        if let label = table[value] { return label }
        return "数据版本 \(value)"
    }

    /// 纯函数：难度字节 → 文案（0 peaceful / 1 easy / 2 normal / 3 hard）。
    static func difficultyLabel(_ raw: Int) -> String {
        switch raw {
        case 0: return "peaceful"
        case 1: return "easy"
        case 2: return "normal"
        case 3: return "hard"
        default: return "normal"
        }
    }

    /// 纯函数：把 level.dat 摘要映射为展示字段（解不出时回退目录名并标注来源/原因）。
    static func resolveDisplay(
        folderName: String,
        summary: LevelDatSummary?,
        levelDatPresent: Bool
    ) -> (name: String, version: String, source: String, difficulty: String, note: String) {
        guard levelDatPresent else {
            return (folderName, "未知", "目录名", "normal", "缺少 level.dat")
        }
        guard let summary else {
            return (folderName, "未知", "目录名", "normal", "level.dat 解压或 NBT 解析失败")
        }
        let trimmedName = summary.worldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedName.isEmpty ? folderName : trimmedName
        let source = trimmedName.isEmpty ? "目录名" : "level.dat"
        let trimmedVersion = summary.minecraftVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = trimmedVersion.isEmpty ? minecraftVersion(dataVersion: summary.dataVersion) : trimmedVersion
        let note = trimmedName.isEmpty ? "level.dat 未包含 LevelName" : ""
        return (name, version, source, difficultyLabel(summary.difficulty), note)
    }

    // MARK: - 目录扫描

    /// 扫描 `saves/` 根目录下的一级子目录（跳过隐藏项）；目录缺失/不可读给出明确 `FclError`。
    static func scan(savesRoot: URL, fileManager: FileManager = .default) -> Result<ScanOutcome, FclError> {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: savesRoot.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(FclError.make("SAVES_DIR_MISSING", "未找到世界存档目录：\(savesRoot.path)"))
        }
        let children: [URL]
        do {
            children = try fileManager.contentsOfDirectory(
                at: savesRoot,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return .failure(FclError.make("SAVES_DIR_UNREADABLE", "无法读取世界存档目录", underlying: error))
        }

        var entries: [ScanEntry] = []
        var parsedCount = 0
        var fallbackCount = 0

        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            guard values?.isDirectory == true else { continue }
            let folderName = child.lastPathComponent
            let size = directoryByteSize(child, fileManager: fileManager)
            let levelDatURL = child.appendingPathComponent("level.dat")
            let hasLevelDat = fileManager.fileExists(atPath: levelDatURL.path)
            var summary: LevelDatSummary? = nil
            if hasLevelDat,
               let raw = try? Data(contentsOf: levelDatURL),
               let inflated = gunzip(raw) {
                summary = parseLevelDat(inflated)
            }
            let resolved = resolveDisplay(folderName: folderName, summary: summary, levelDatPresent: hasLevelDat)
            if resolved.source == "level.dat" {
                parsedCount += 1
            } else {
                fallbackCount += 1
            }
            entries.append(ScanEntry(
                folderName: folderName,
                worldName: resolved.name,
                minecraftVersion: resolved.version,
                byteSize: size,
                lastModified: values?.contentModificationDate ?? Date(),
                nameSource: resolved.source,
                levelDatNote: resolved.note,
                hasLevelDat: hasLevelDat,
                difficulty: resolved.difficulty
            ))
        }
        return .success(ScanOutcome(
            savesPath: savesRoot.path,
            entries: entries,
            levelDatParsed: parsedCount,
            fallbackCount: fallbackCount
        ))
    }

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
