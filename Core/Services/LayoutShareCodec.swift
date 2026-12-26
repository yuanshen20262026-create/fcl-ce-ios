import Foundation
import Compression

/// 触控布局分享码编解码（T-04/T-05）：GZIP + URL 安全 Base64，FCLCE 前缀。
/// 纯系统 Compression.framework，无第三方依赖。
final class LayoutShareCodec {
    static let shared = LayoutShareCodec()

    /// 当前前缀（兼容旧 FCLCE1）。
    private let currentPrefix = "FCLCE2"
    private let legacyPrefix = "FCLCE1"

    /// 编码布局为分享码。
    func encode(_ layout: TouchLayout) -> String {
        guard let json = try? layout.serialized(),
              let compressed = gzip(json) else { return "" }
        let base64 = compressed.base64EncodedString()
        let urlSafe = base64
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return currentPrefix + ":" + urlSafe
    }

    /// 解码分享码为布局（兼容 FCLCE1/FCLCE2）。
    func decode(_ code: String) throws -> TouchLayout {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(":") else {
            throw FclError.make("SHARE_CODE_FORMAT", "分享码缺少前缀分隔符")
        }
        let parts = trimmed.split(separator: ":", maxSplits: 1)
        let prefix = String(parts[0])
        guard prefix == currentPrefix || prefix == legacyPrefix else {
            throw FclError.make("SHARE_CODE_PREFIX", "未知的分享码前缀：\(prefix)")
        }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padding = base64.count % 4
        if padding != 0 { base64 += String(repeating: "=", count: 4 - padding) }
        guard let compressed = Data(base64Encoded: base64) else {
            throw FclError.make("SHARE_CODE_BASE64", "分享码 Base64 解码失败")
        }
        guard let json = ungzip(compressed, maxSize: 1 << 20) else {
            throw FclError.make("SHARE_CODE_GZIP", "分享码解压失败")
        }
        return try TouchLayout.deserialize(json)
    }

    /// FCL ↔ ZL 双向转换（T-05）：基于公开基准的缺省值语义，独立实现。
    /// v0.3.0（T-06）：上滑疾跑阈值 `sprintThreshold` 与键值 `sprintKeycode` 按原值保留，
    /// 往返（含分享码）不丢失；缺失时由 `effectiveSprintThreshold` / `effectiveSprintKeycode` 回退默认。
    func convertToZL(_ layout: TouchLayout) -> TouchLayout {
        var converted = layout
        converted.schemaVersion = 1
        converted.sprintThreshold = layout.sprintThreshold
        converted.sprintKeycode = layout.sprintKeycode
        converted.buttons = layout.buttons.map { button in
            var item = button
            // ZL 基准：摇杆上滑疾跑默认值关闭。
            item.keySymbol = item.keySymbol.isEmpty ? "unknown" : item.keySymbol
            return item
        }
        return converted
    }

    // MARK: - GZIP（Compression.framework 全局常量 COMPRESSION_ZLIB）

    private func gzip(_ data: Data) -> Data? {
        let bound = compression_encode_scratch_buffer_size(COMPRESSION_ZLIB)
        let capacity = data.count + data.count / 2 + 1024
        var output = [UInt8](repeating: 0, count: capacity)
        let result = data.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            guard let source = src.baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
                guard let destination = dst.baseAddress else { return 0 }
                let scratch = UnsafeMutableRawPointer.allocate(byteCount: bound, alignment: 1)
                defer { scratch.deallocate() }
                return compression_encode_buffer(
                    destination, capacity,
                    source, data.count,
                    scratch,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard result > 0 else { return nil }
        return Data(output[0..<result])
    }

    private func ungzip(_ data: Data, maxSize: Int) -> Data? {
        var output = [UInt8](repeating: 0, count: maxSize)
        let bound = compression_decode_scratch_buffer_size(COMPRESSION_ZLIB)
        let result = data.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            guard let source = src.baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
                guard let destination = dst.baseAddress else { return 0 }
                let scratch = UnsafeMutableRawPointer.allocate(byteCount: bound, alignment: 1)
                defer { scratch.deallocate() }
                return compression_decode_buffer(
                    destination, maxSize,
                    source, data.count,
                    scratch,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard result > 0 else { return nil }
        return Data(output[0..<result])
    }
}
