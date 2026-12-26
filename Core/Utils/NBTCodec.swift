import Foundation

/// NBT 标签值（v0.3.2）：完整可往返读写，保留标签类型与 Compound 条目顺序。
indirect enum NBTValue: Equatable {
    case byte(Int8)
    case short(Int16)
    case int(Int32)
    case long(Int64)
    case float(Float)
    case double(Double)
    case byteArray([UInt8])
    case string(String)
    case list(elementType: UInt8, items: [NBTValue])
    case compound([NBTEntry])
    case intArray([Int32])
    case longArray([Int64])

    /// NBT 标签类型编号（1...12）。
    var tagType: UInt8 {
        switch self {
        case .byte: return 1
        case .short: return 2
        case .int: return 3
        case .long: return 4
        case .float: return 5
        case .double: return 6
        case .byteArray: return 7
        case .string: return 8
        case .list: return 9
        case .compound: return 10
        case .intArray: return 11
        case .longArray: return 12
        }
    }
}

/// NBT Compound 中的一条（名称 + 值）。数组保序即保留原始标签顺序。
struct NBTEntry: Equatable {
    var name: String
    var value: NBTValue
}

/// 完整 NBT 文档：根为 Compound（根名 + 根复合体条目）。
struct NBTDocument: Equatable {
    var rootName: String
    var root: [NBTEntry]
}

/// NBT 编解码（v0.3.2 世界游戏规则管理基础能力）。
/// 能力边界：
/// - 支持全部 12 种标准标签（Byte/Short/Int/Long/Float/Double/ByteArray/String/List/Compound/IntArray/LongArray）；
/// - Compound 条目保序、未知键与未知标签类型（非内置规则的任意标签）原样保留并可原样序列化；
/// - 解析对深度与长度做边界检查（防止构造的畸形输入耗尽内存），不支持修改版的 13+ 自定义标签（显式失败，不丢数据）；
/// - 纯 Swift 实现，无第三方依赖。
enum NBTCodec {
    /// 嵌套深度上限（正常 level.dat 远小于该值）。
    static let maxDepth = 64
    /// 单次解析的字节上限。
    static let maxParseBytes = 32 * 1024 * 1024

    // MARK: - 解析

    /// 纯函数：解析未压缩的 NBT 字节流；结构非法返回 nil（不伪造数据）。
    static func parse(_ data: Data) -> NBTDocument? {
        guard !data.isEmpty, data.count <= maxParseBytes else { return nil }
        var reader = ByteReader(bytes: [UInt8](data))
        guard let rootType = reader.readUInt8(), rootType == 10 else { return nil }
        guard let rootName = reader.readString() else { return nil }
        guard let root = parseCompoundBody(reader: &reader, depth: 1) else { return nil }
        return NBTDocument(rootName: rootName, root: root)
    }

    private static func parseCompoundBody(reader: inout ByteReader, depth: Int) -> [NBTEntry]? {
        guard depth <= maxDepth else { return nil }
        var entries: [NBTEntry] = []
        while true {
            guard let type = reader.readUInt8() else { return nil }
            if type == 0 { return entries }
            guard type <= 12 else { return nil }
            guard let name = reader.readString() else { return nil }
            guard let value = parseValue(type: type, reader: &reader, depth: depth) else { return nil }
            entries.append(NBTEntry(name: name, value: value))
        }
    }

    private static func parseValue(type: UInt8, reader: inout ByteReader, depth: Int) -> NBTValue? {
        guard depth <= maxDepth else { return nil }
        switch type {
        case 1:
            guard let raw = reader.readUInt8() else { return nil }
            return .byte(Int8(bitPattern: raw))
        case 2:
            guard let raw = reader.readUInt16BE() else { return nil }
            return .short(Int16(bitPattern: raw))
        case 3:
            guard let raw = reader.readInt32BE() else { return nil }
            return .int(raw)
        case 4:
            guard let raw = reader.readInt64BE() else { return nil }
            return .long(raw)
        case 5:
            guard let raw = reader.readInt32BE() else { return nil }
            return .float(Float(bitPattern: UInt32(bitPattern: raw)))
        case 6:
            guard let raw = reader.readInt64BE() else { return nil }
            return .double(Double(bitPattern: UInt64(bitPattern: raw)))
        case 7:
            guard let length = reader.readInt32BE(), length >= 0 else { return nil }
            guard let bytes = reader.readBytes(Int(length)) else { return nil }
            return .byteArray(bytes)
        case 8:
            guard let text = reader.readString() else { return nil }
            return .string(text)
        case 9:
            guard let elementType = reader.readUInt8(),
                  let length = reader.readInt32BE(),
                  length >= 0 else { return nil }
            if length == 0 {
                return .list(elementType: elementType, items: [])
            }
            guard elementType >= 1, elementType <= 12 else { return nil }
            let count = Int(length)
            // 每个元素至少 1 字节，长度不能超过剩余字节数。
            guard count <= reader.remaining else { return nil }
            var items: [NBTValue] = []
            items.reserveCapacity(min(count, 1024))
            for _ in 0..<count {
                guard let item = parseValue(type: elementType, reader: &reader, depth: depth + 1) else { return nil }
                items.append(item)
            }
            return .list(elementType: elementType, items: items)
        case 10:
            guard let entries = parseCompoundBody(reader: &reader, depth: depth + 1) else { return nil }
            return .compound(entries)
        case 11:
            guard let length = reader.readInt32BE(), length >= 0 else { return nil }
            let count = Int(length)
            guard count <= reader.remaining / 4 else { return nil }
            var values: [Int32] = []
            values.reserveCapacity(min(count, 1024))
            for _ in 0..<count {
                guard let value = reader.readInt32BE() else { return nil }
                values.append(value)
            }
            return .intArray(values)
        case 12:
            guard let length = reader.readInt32BE(), length >= 0 else { return nil }
            let count = Int(length)
            guard count <= reader.remaining / 8 else { return nil }
            var values: [Int64] = []
            values.reserveCapacity(min(count, 1024))
            for _ in 0..<count {
                guard let value = reader.readInt64BE() else { return nil }
                values.append(value)
            }
            return .longArray(values)
        default:
            return nil
        }
    }

    // MARK: - 序列化

    /// 纯函数：把 NBT 文档序列化为字节流（与 `parse` 对称，类型/顺序不变）。
    static func serialize(_ document: NBTDocument) -> Data {
        var out: [UInt8] = []
        out.append(10)
        appendString(document.rootName, to: &out)
        appendCompoundBody(document.root, to: &out)
        return Data(out)
    }

    private static func appendCompoundBody(_ entries: [NBTEntry], to out: inout [UInt8]) {
        for entry in entries {
            out.append(entry.value.tagType)
            appendString(entry.name, to: &out)
            appendValue(entry.value, to: &out)
        }
        out.append(0)
    }

    private static func appendValue(_ value: NBTValue, to out: inout [UInt8]) {
        switch value {
        case .byte(let raw):
            out.append(UInt8(bitPattern: raw))
        case .short(let raw):
            appendUInt16(UInt16(bitPattern: raw), to: &out)
        case .int(let raw):
            appendUInt32(UInt32(bitPattern: raw), to: &out)
        case .long(let raw):
            appendUInt64(UInt64(bitPattern: raw), to: &out)
        case .float(let raw):
            appendUInt32(raw.bitPattern, to: &out)
        case .double(let raw):
            appendUInt64(raw.bitPattern, to: &out)
        case .byteArray(let bytes):
            appendUInt32(UInt32(clamping: bytes.count), to: &out)
            out.append(contentsOf: bytes)
        case .string(let text):
            appendString(text, to: &out)
        case .list(let elementType, let items):
            out.append(elementType)
            appendUInt32(UInt32(clamping: items.count), to: &out)
            for item in items {
                appendValue(item, to: &out)
            }
        case .compound(let entries):
            appendCompoundBody(entries, to: &out)
        case .intArray(let values):
            appendUInt32(UInt32(clamping: values.count), to: &out)
            for item in values {
                appendUInt32(UInt32(bitPattern: item), to: &out)
            }
        case .longArray(let values):
            appendUInt32(UInt32(clamping: values.count), to: &out)
            for item in values {
                appendUInt64(UInt64(bitPattern: item), to: &out)
            }
        }
    }

    private static func appendString(_ text: String, to out: inout [UInt8]) {
        let bytes = Array(text.utf8)
        let length = UInt16(clamping: bytes.count)
        appendUInt16(length, to: &out)
        out.append(contentsOf: bytes.prefix(Int(length)))
    }

    private static func appendUInt16(_ value: UInt16, to out: inout [UInt8]) {
        out.append(UInt8(truncatingIfNeeded: value >> 8))
        out.append(UInt8(truncatingIfNeeded: value))
    }

    private static func appendUInt32(_ value: UInt32, to out: inout [UInt8]) {
        out.append(UInt8(truncatingIfNeeded: value >> 24))
        out.append(UInt8(truncatingIfNeeded: value >> 16))
        out.append(UInt8(truncatingIfNeeded: value >> 8))
        out.append(UInt8(truncatingIfNeeded: value))
    }

    private static func appendUInt64(_ value: UInt64, to out: inout [UInt8]) {
        out.append(UInt8(truncatingIfNeeded: value >> 56))
        out.append(UInt8(truncatingIfNeeded: value >> 48))
        out.append(UInt8(truncatingIfNeeded: value >> 40))
        out.append(UInt8(truncatingIfNeeded: value >> 32))
        out.append(UInt8(truncatingIfNeeded: value >> 24))
        out.append(UInt8(truncatingIfNeeded: value >> 16))
        out.append(UInt8(truncatingIfNeeded: value >> 8))
        out.append(UInt8(truncatingIfNeeded: value))
    }

    // MARK: - Compound 访问 / 修改（保序）

    /// 取指定名称的 Compound 子条目（不存在或类型不符返回 nil）。
    static func compoundEntries(named name: String, in entries: [NBTEntry]) -> [NBTEntry]? {
        guard let entry = entries.first(where: { $0.name == name }),
              case .compound(let children) = entry.value else { return nil }
        return children
    }

    /// 取指定名称的 String 值（不存在或类型不符返回 nil）。
    static func stringValue(named name: String, in entries: [NBTEntry]) -> String? {
        guard let entry = entries.first(where: { $0.name == name }),
              case .string(let value) = entry.value else { return nil }
        return value
    }

    /// 原位替换或追加 String 标签（不改动其它条目顺序）。
    static func setString(_ value: String, named name: String, in entries: inout [NBTEntry]) {
        if let index = entries.firstIndex(where: { $0.name == name }) {
            entries[index].value = .string(value)
        } else {
            entries.append(NBTEntry(name: name, value: .string(value)))
        }
    }

    /// 原位替换或追加 Compound 标签（不改动其它条目顺序）。
    static func setCompound(_ children: [NBTEntry], named name: String, in entries: inout [NBTEntry]) {
        if let index = entries.firstIndex(where: { $0.name == name }) {
            entries[index].value = .compound(children)
        } else {
            entries.append(NBTEntry(name: name, value: .compound(children)))
        }
    }

    // MARK: - 字节读取器

    private struct ByteReader {
        let bytes: [UInt8]
        var offset: Int = 0

        var remaining: Int { bytes.count - offset }

        mutating func readUInt8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            let value = bytes[offset]
            offset += 1
            return value
        }

        mutating func readBytes(_ count: Int) -> [UInt8]? {
            guard count >= 0, offset + count <= bytes.count else { return nil }
            let slice = Array(bytes[offset..<(offset + count)])
            offset += count
            return slice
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

        mutating func readInt64BE() -> Int64? {
            guard offset + 8 <= bytes.count else { return nil }
            var value: UInt64 = 0
            for index in 0..<8 {
                value = (value << 8) | UInt64(bytes[offset + index])
            }
            offset += 8
            return Int64(bitPattern: value)
        }

        mutating func readString() -> String? {
            guard let length = readUInt16BE() else { return nil }
            guard let slice = readBytes(Int(length)) else { return nil }
            guard let text = String(bytes: slice, encoding: .utf8) else { return nil }
            return text
        }
    }
}
