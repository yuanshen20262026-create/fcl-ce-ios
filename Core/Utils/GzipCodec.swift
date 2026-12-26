import Foundation
import Compression

/// gzip（RFC 1952）读写 + CRC32 纯函数（v0.3.2，供世界游戏规则写回 `level.dat`）。
/// - 解压复用 `WorldScanner.gunzip`（剥离 gzip 头尾 + 系统 `Compression` 解码）；
/// - 压缩用系统 `Compression` 的 `COMPRESSION_ZLIB` 生成 raw deflate，再包
///   10 字节 gzip 头（`1F 8B 08 00` + MTIME=0 + XFL=0 + OS=255）+ CRC32 + ISIZE；
/// - 若系统编码结果意外带 zlib 封装（RFC 1950），会自动剥掉 2 字节头与 4 字节 Adler-32，
///   统一输出 raw deflate；`WorldScanner.gunzip` 与本编码器在真机的 inflate 兼容性仍待真机确认，
///   因此写盘前会做「压缩→解压」自检，自检不符即拒绝写盘（不破坏原 level.dat）。
enum GzipCodec {
    /// 解压 gzip（委托 `WorldScanner.gunzip`）。
    static func gunzip(_ data: Data) -> Data? {
        WorldScanner.gunzip(data)
    }

    /// 纯函数：标准 CRC32（IEEE 802.3，查表法）。
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    /// 纯函数：gzip 压缩；输入为空或压缩失败返回 nil。
    static func gzip(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        guard let deflated = rawDeflate(data) else { return nil }
        var out = Data()
        // gzip 头：ID1 ID2 CM FLG MTIME(4B=0) XFL=0 OS=255（未知）
        out.append(contentsOf: [0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF])
        out.append(deflated)
        appendUInt32LE(crc32(data), to: &out)
        appendUInt32LE(UInt32(truncatingIfNeeded: data.count), to: &out)
        return out
    }

    /// 纯函数：按 gzip 尾部 4 字节 ISIZE 读取未压缩长度（供自检/诊断）。
    static func uncompressedSize(_ gzipData: Data) -> Int? {
        let bytes = [UInt8](gzipData)
        guard bytes.count >= 18 else { return nil }
        let start = bytes.count - 4
        let value = UInt32(bytes[start])
            | (UInt32(bytes[start + 1]) << 8)
            | (UInt32(bytes[start + 2]) << 16)
            | (UInt32(bytes[start + 3]) << 24)
        return Int(value)
    }

    // MARK: - 私有

    private static let crcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for index in 0..<256 {
            var value = UInt32(index)
            for _ in 0..<8 {
                value = (value & 1) != 0 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
            }
            table[index] = value
        }
        return table
    }()

    /// raw deflate 压缩（系统 Compression）；容量不足时加倍重试。
    private static func rawDeflate(_ data: Data) -> Data? {
        let source = [UInt8](data)
        var capacity = source.count + source.count / 4 + 512
        let limit = source.count * 4 + 8192
        while capacity <= limit {
            var destination = [UInt8](repeating: 0, count: capacity)
            let encoded: Int = source.withUnsafeBufferPointer { sourceBuffer -> Int in
                destination.withUnsafeMutableBufferPointer { destinationBuffer -> Int in
                    guard let sourceBase = sourceBuffer.baseAddress,
                          let destinationBase = destinationBuffer.baseAddress else { return 0 }
                    return compression_encode_buffer(
                        destinationBase,
                        capacity,
                        sourceBase,
                        source.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if encoded > 0 {
                let output = Data(destination.prefix(encoded))
                return stripZlibWrapperIfPresent(output)
            }
            capacity *= 2
        }
        return nil
    }

    /// 若结果以 zlib 封装（RFC 1950：CMF/FLG 校验 (CMF*256+FLG)%31==0 且 CM==8）则剥掉头尾。
    private static func stripZlibWrapperIfPresent(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 6 else { return data }
        let cmf = Int(bytes[0])
        let flg = Int(bytes[1])
        let isZlib = (cmf & 0x0F) == 8 && ((cmf * 256 + flg) % 31 == 0)
        guard isZlib else { return data }
        return Data(bytes[2..<(bytes.count - 4)])
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        data.append(contentsOf: [
            UInt8(truncatingIfNeeded: value),
            UInt8(truncatingIfNeeded: value >> 8),
            UInt8(truncatingIfNeeded: value >> 16),
            UInt8(truncatingIfNeeded: value >> 24)
        ])
    }
}
