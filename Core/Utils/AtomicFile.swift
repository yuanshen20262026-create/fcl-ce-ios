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
}
