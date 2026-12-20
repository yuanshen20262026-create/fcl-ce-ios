import Foundation
import CryptoKit

/// 摘要工具（资源完整性校验 / 构建哈希，非安全用途）。
/// 使用 CryptoKit，iOS 13+ / Xcode 15 可编译。
enum Hashing {
    static func sha1Hex(of data: Data) -> String {
        let digest = Insecure.SHA1.hash(data: data)
        return digest.map { byte in String(format: "%02x", byte) }.joined()
    }

    static func sha1Hex(ofFile url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { byte in String(format: "%02x", byte) }.joined()
    }

    /// SHA-256 摘要（T-13 构建哈希）。
    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { byte in String(format: "%02x", byte) }.joined()
    }

    static func sha256Hex(ofFile url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { byte in String(format: "%02x", byte) }.joined()
    }
}
