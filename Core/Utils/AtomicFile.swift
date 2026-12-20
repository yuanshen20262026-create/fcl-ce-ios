import Foundation

/// JSON / 小文件的原子落盘工具：先写同目录 .tmp，再原子替换目标。
/// 保证中途崩溃不会留下半写文件。
enum AtomicFile {
    static func write(_ data: Data, to destination: URL) throws {
        let folder = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true,
            attributes: nil
        )
        let temporary = folder.appendingPathComponent(destination.lastPathComponent + ".tmp")
        try data.write(to: temporary, options: [.atomic])

        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(
                destination,
                withItemAt: temporary,
                backupItemName: nil,
                options: []
            )
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }

    static func read(from source: URL) throws -> Data {
        try Data(contentsOf: source)
    }

    static func readIfExists(from source: URL) -> Data? {
        try? Data(contentsOf: source)
    }

    static func remove(at target: URL) throws {
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }

    /// 原子追加：读旧内容 + 新内容一次性替换（追加路径统一走此入口，避免半写）。
    static func append(_ data: Data, to destination: URL) throws {
        let existing = readIfExists(from: destination) ?? Data()
        var combined = existing
        combined.append(data)
        try write(combined, to: destination)
    }

    /// 目录原子替换：先把新目录写到临时名，再删除旧目录并改名（用于解包落盘）。
    static func replaceDirectory(at newURL: URL, with sourceDirectory: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: newURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
        if manager.fileExists(atPath: newURL.path) {
            try manager.removeItem(at: newURL)
        }
        try manager.moveItem(at: sourceDirectory, to: newURL)
    }
}
