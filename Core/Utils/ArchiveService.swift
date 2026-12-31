import Foundation
import Compression

/// 基于系统 Compression.framework 的最小 ZIP 解包 / 打包工具（纯原创，无远程依赖）。
/// 支持 stored(0) 与 deflate(8) 两种方法；包含路径穿越防护。
enum ArchiveService {
    private static let localHeaderMagic: UInt32 = 0x04034b50
    private static let centralHeaderMagic: UInt32 = 0x02014b50
    private static let endRecordMagic: UInt32 = 0x06054b50

    /// 解包 zip 到目标目录，返回所有落盘文件 URL。
    /// - Parameter skippingJunkEntries: 为 true 时跳过 `__MACOSX/`、`.DS_Store`、`._*`、`Thumbs.db`
    ///   等系统垃圾条目（`.minecraft` zip 导入使用；默认 false 保持既有调用方语义不变）。
    static func unpack(
        zip source: URL,
        to destination: URL,
        skippingJunkEntries: Bool = false
    ) -> Result<[URL], FclError> {
        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            return .failure(FclError.make("ARCHIVE_READ_FAILED", "无法读取压缩文件", underlying: error))
        }
        guard let endOffset = findEndRecord(data) else {
            return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "不是合法的 ZIP 文件（缺少结束记录）"))
        }
        let entryCount = Int(readU16(data, endOffset + 10))
        var centralOffset = Int(readU32(data, endOffset + 16))
        var written: [URL] = []

        for _ in 0..<entryCount {
            guard centralOffset + 46 <= data.count,
                  readU32(data, centralOffset) == centralHeaderMagic else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 中央目录损坏"))
            }
            let method = readU16(data, centralOffset + 10)
            let compressedSize = Int(readU32(data, centralOffset + 20))
            let uncompressedSize = Int(readU32(data, centralOffset + 24))
            let nameLength = Int(readU16(data, centralOffset + 28))
            let extraLength = Int(readU16(data, centralOffset + 30))
            let commentLength = Int(readU16(data, centralOffset + 32))
            let localOffset = Int(readU32(data, centralOffset + 42))

            guard let nameData = slice(data, centralOffset + 46, nameLength),
                  let name = String(data: nameData, encoding: .utf8) else {
                return .failure(FclError.make("ARCHIVE_BAD_NAME", "ZIP 文件名无法解码"))
            }
            centralOffset += 46 + nameLength + extraLength + commentLength

            // 目录条目或路径穿越条目直接跳过；可选的垃圾条目过滤（macOS 资源分支等）。
            if name.hasSuffix("/") || isUnsafePath(name) { continue }
            if skippingJunkEntries && isJunkEntry(name) { continue }
            guard localOffset + 30 <= data.count,
                  readU32(data, localOffset) == localHeaderMagic else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 本地文件头损坏"))
            }
            let localNameLength = Int(readU16(data, localOffset + 26))
            let localExtraLength = Int(readU16(data, localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard let compressed = slice(data, dataStart, compressedSize) else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 文件内容越界"))
            }

            let output: Data
            switch method {
            case 0:
                output = compressed
            case 8:
                guard let inflated = inflate(compressed, expectedSize: uncompressedSize) else {
                    return .failure(FclError.make("ARCHIVE_DECOMPRESS_FAILED", "ZIP 条目解压失败：\(name)"))
                }
                output = inflated
            default:
                return .failure(FclError.make("ARCHIVE_UNSUPPORTED_METHOD", "不支持的 ZIP 压缩方法：\(method)"))
            }

            let target = destination.appendingPathComponent(name)
            do {
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true,
                    attributes: nil
                )
                try output.write(to: target, options: [.atomic])
                written.append(target)
            } catch {
                return .failure(FclError.make("ARCHIVE_WRITE_FAILED", "ZIP 条目落盘失败：\(name)", underlying: error))
            }
        }
        return .success(written)
    }

    /// 读取 zip 内指定名称条目的内容（不落盘，v0.3.1 供模组清单解析复用）；仅支持 stored(0)/deflate(8)。
    /// 能力边界：不支持 ZIP64 与加密条目；deflate 的 `COMPRESSION_ZLIB` 兼容性同 `unpack`，运行时待真机验证。
    static func readEntries(
        zip source: URL,
        names: Set<String>,
        maximumBytes: Int = 2 * 1024 * 1024
    ) -> Result<[String: Data], FclError> {
        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            return .failure(FclError.make("ARCHIVE_READ_FAILED", "无法读取压缩文件", underlying: error))
        }
        guard let endOffset = findEndRecord(data) else {
            return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "不是合法的 ZIP 文件（缺少结束记录）"))
        }
        let entryCount = Int(readU16(data, endOffset + 10))
        var centralOffset = Int(readU32(data, endOffset + 16))
        var output: [String: Data] = [:]

        for _ in 0..<entryCount {
            guard centralOffset + 46 <= data.count,
                  readU32(data, centralOffset) == centralHeaderMagic else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 中央目录损坏"))
            }
            let method = readU16(data, centralOffset + 10)
            let compressedSize = Int(readU32(data, centralOffset + 20))
            let uncompressedSize = Int(readU32(data, centralOffset + 24))
            let nameLength = Int(readU16(data, centralOffset + 28))
            let extraLength = Int(readU16(data, centralOffset + 30))
            let commentLength = Int(readU16(data, centralOffset + 32))
            let localOffset = Int(readU32(data, centralOffset + 42))

            guard let nameData = slice(data, centralOffset + 46, nameLength),
                  let rawName = String(data: nameData, encoding: .utf8) else {
                return .failure(FclError.make("ARCHIVE_BAD_NAME", "ZIP 文件名无法解码"))
            }
            centralOffset += 46 + nameLength + extraLength + commentLength
            let name = normalizedEntryName(rawName)
            guard names.contains(name), !rawName.hasSuffix("/"), !isUnsafePath(rawName) else { continue }
            guard uncompressedSize <= maximumBytes else {
                return .failure(FclError.make("ARCHIVE_ENTRY_TOO_LARGE", "ZIP 条目过大：\(name)"))
            }
            guard localOffset + 30 <= data.count,
                  readU32(data, localOffset) == localHeaderMagic else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 本地文件头损坏"))
            }
            let localNameLength = Int(readU16(data, localOffset + 26))
            let localExtraLength = Int(readU16(data, localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard let compressed = slice(data, dataStart, compressedSize) else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 文件内容越界"))
            }
            switch method {
            case 0:
                output[name] = compressed
            case 8:
                guard let inflated = inflate(compressed, expectedSize: uncompressedSize) else {
                    return .failure(FclError.make("ARCHIVE_DECOMPRESS_FAILED", "ZIP 条目解压失败：\(name)"))
                }
                output[name] = inflated
            default:
                return .failure(FclError.make("ARCHIVE_UNSUPPORTED_METHOD", "不支持的 ZIP 压缩方法：\(method)"))
            }
        }
        return .success(output)
    }

    /// 列出 zip 内全部文件条目名（不读内容；v0.3.2 供资源包/光影包扫描判定目录结构与图标）。
    /// 能力边界：不支持 ZIP64 与加密条目；不校验 CRC。
    static func listEntries(zip source: URL) -> Result<[String], FclError> {
        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            return .failure(FclError.make("ARCHIVE_READ_FAILED", "无法读取压缩文件", underlying: error))
        }
        guard let endOffset = findEndRecord(data) else {
            return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "不是合法的 ZIP 文件（缺少结束记录）"))
        }
        let entryCount = Int(readU16(data, endOffset + 10))
        var centralOffset = Int(readU32(data, endOffset + 16))
        var names: [String] = []

        for _ in 0..<entryCount {
            guard centralOffset + 46 <= data.count,
                  readU32(data, centralOffset) == centralHeaderMagic else {
                return .failure(FclError.make("ARCHIVE_BAD_FORMAT", "ZIP 中央目录损坏"))
            }
            let nameLength = Int(readU16(data, centralOffset + 28))
            let extraLength = Int(readU16(data, centralOffset + 30))
            let commentLength = Int(readU16(data, centralOffset + 32))
            guard let nameData = slice(data, centralOffset + 46, nameLength),
                  let rawName = String(data: nameData, encoding: .utf8) else {
                return .failure(FclError.make("ARCHIVE_BAD_NAME", "ZIP 文件名无法解码"))
            }
            centralOffset += 46 + nameLength + extraLength + commentLength
            if rawName.hasSuffix("/") || isUnsafePath(rawName) { continue }
            names.append(normalizedEntryName(rawName))
        }
        return .success(names)
    }

    /// 把目录打包为 zip（使用 stored 方法，保证跨版本稳定；不依赖外部压缩库）。
    static func pack(directory source: URL, to destination: URL) -> Result<URL, FclError> {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: source,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return .failure(FclError.make("ARCHIVE_ENUM_FAILED", "无法枚举待打包目录"))
        }

        var payload = Data()
        var central = Data()
        var entryCount: UInt16 = 0

        while let url = enumerator.nextObject() as? URL {
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            guard isFile else { continue }
            let relative = url.path.replacingOccurrences(of: source.path + "/", with: "")
            guard !relative.isEmpty else { continue }
            guard let nameData = relative.data(using: .utf8),
                  let fileData = try? Data(contentsOf: url) else { continue }

            let localOffset = UInt32(payload.count)
            let crc = crc32(fileData)
            let size = UInt32(fileData.count)

            var local = Data()
            local.append(contentsOf: localHeaderMagic.littleEndianBytes)
            local.append(contentsOf: UInt16(20).littleEndianBytes)   // 版本
            local.append(contentsOf: UInt16(0).littleEndianBytes)    // 标志
            local.append(contentsOf: UInt16(0).littleEndianBytes)    // stored
            local.append(contentsOf: UInt16(0).littleEndianBytes)    // 时间占位
            local.append(contentsOf: UInt16(0).littleEndianBytes)    // 日期占位
            local.append(contentsOf: crc.littleEndianBytes)
            local.append(contentsOf: size.littleEndianBytes)
            local.append(contentsOf: size.littleEndianBytes)
            local.append(contentsOf: UInt16(nameData.count).littleEndianBytes)
            local.append(contentsOf: UInt16(0).littleEndianBytes)
            local.append(nameData)
            payload.append(local)
            payload.append(fileData)

            var centralEntry = Data()
            centralEntry.append(contentsOf: centralHeaderMagic.littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(20).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(20).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: crc.littleEndianBytes)
            centralEntry.append(contentsOf: size.littleEndianBytes)
            centralEntry.append(contentsOf: size.littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(nameData.count).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt16(0).littleEndianBytes)
            centralEntry.append(contentsOf: UInt32(0).littleEndianBytes)
            centralEntry.append(contentsOf: localOffset.littleEndianBytes)
            centralEntry.append(nameData)
            central.append(centralEntry)
            entryCount += 1
        }

        let centralSize = UInt32(central.count)
        var end = Data()
        end.append(contentsOf: endRecordMagic.littleEndianBytes)
        end.append(contentsOf: UInt16(0).littleEndianBytes)
        end.append(contentsOf: UInt16(0).littleEndianBytes)
        end.append(contentsOf: entryCount.littleEndianBytes)
        end.append(contentsOf: entryCount.littleEndianBytes)
        end.append(contentsOf: centralSize.littleEndianBytes)
        end.append(contentsOf: UInt32(payload.count).littleEndianBytes)
        end.append(contentsOf: UInt16(0).littleEndianBytes)

        var archive = Data()
        archive.append(payload)
        archive.append(central)
        archive.append(end)
        do {
            try AtomicFile.write(archive, to: destination)
            return .success(destination)
        } catch {
            return .failure(FclError.make("ARCHIVE_WRITE_FAILED", "ZIP 打包落盘失败", underlying: error))
        }
    }

    /// 判定 ZIP 条目是否为可忽略的系统垃圾条目（macOS 元数据 / 资源分支 / 缩略图缓存）。
    /// 规则：路径中包含 `__MACOSX` 目录、文件名为 `.DS_Store` / `Thumbs.db`、或文件名以 `._` 开头。
    /// 注意：`.minecraft` 本身以点开头，绝不能按「隐藏文件」一刀切，这里只匹配明确的垃圾条目。
    static func isJunkEntry(_ name: String) -> Bool {
        let normalized = normalizedEntryName(name)
        let components = normalized.split(separator: "/").map(String.init)
        if components.contains("__MACOSX") { return true }
        guard let last = components.last else { return false }
        if last == ".DS_Store" || last == "Thumbs.db" { return true }
        if last.hasPrefix("._") { return true }
        return false
    }

    // MARK: - 私有工具

    private static func findEndRecord(_ data: Data) -> Int? {
        let minIndex = max(0, data.count - 65557)
        var index = data.count - 4
        while index >= minIndex {
            if readU32(data, index) == endRecordMagic { return index }
            index -= 1
        }
        return nil
    }

    private static func isUnsafePath(_ name: String) -> Bool {
        name.contains("..") || name.hasPrefix("/") || name.contains("\\")
    }

    /// 归一化条目名：去掉前导 `./`（部分打包器会带）。
    private static func normalizedEntryName(_ name: String) -> String {
        var value = name
        while value.hasPrefix("./") {
            value = String(value.dropFirst(2))
        }
        return value
    }

    private static func slice(_ data: Data, _ offset: Int, _ length: Int) -> Data? {
        guard offset >= 0, length >= 0, offset + length <= data.count else { return nil }
        return data.subdata(in: offset..<(offset + length))
    }

    private static func readU16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        return data[offset].toU16 | (data[offset + 1].toU16 << 8)
    }

    private static func readU32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }

    private static func inflate(_ data: Data, expectedSize: Int) -> Data? {
        guard expectedSize > 0 else { return Data() }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let result = data.withUnsafeBytes { (rawBuffer: UnsafeRawBufferPointer) -> Int in
            guard let source = rawBuffer.baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { (destBuffer: UnsafeMutableRawBufferPointer) -> Int in
                guard let destination = destBuffer.baseAddress else { return 0 }
                // Compression.framework 在 Swift 中把算法常量导入为带 COMPRESSION_ 前缀的全局 var。
                // 标准 ZIP 条目为 raw deflate，而 COMPRESSION_ZLIB 带 zlib 头；
                // 二者可能存在兼容差异，ZIP 解压运行时正确性待真机验证。
                return compression_decode_buffer(
                    destination, expectedSize,
                    source, data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard result == expectedSize else { return nil }
        return Data(output)
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ ((crc & 1) != 0 ? 0xEDB88320 : 0)
            }
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension UInt16 {
    var littleEndianBytes: [UInt8] {
        [UInt8(truncatingIfNeeded: self), UInt8(truncatingIfNeeded: self >> 8)]
    }
}

private extension UInt32 {
    var littleEndianBytes: [UInt8] {
        [
            UInt8(truncatingIfNeeded: self),
            UInt8(truncatingIfNeeded: self >> 8),
            UInt8(truncatingIfNeeded: self >> 16),
            UInt8(truncatingIfNeeded: self >> 24)
        ]
    }
}

private extension UInt8 {
    var toU16: UInt16 { UInt16(self) }
}
