import Foundation
import Combine

/// 通用 JSON 原子持久化基类（Batch A）。
/// 子类持有具体模型数组；本类提供编解码与原子落盘的最小实现。
class JSONStore<Item: Codable>: ObservableObject {
    /// 存储数组：允许子类直接增删改（Swift 无 protected，故用 internal 可写）。
    @Published var items: [Item] = []

    let location: URL
    let encoder: JSONEncoder
    let decoder: JSONDecoder

    init(location: URL) {
        self.location = location
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.encoder = enc
        self.decoder = dec
        loadSilently()
    }

    /// 从磁盘加载（子类可覆盖以处理分组结构）。
    func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        items = (try? decoder.decode([Item].self, from: data)) ?? []
    }

    /// 原子落盘当前内存态。
    func persist() throws {
        let data = try encoder.encode(items)
        try AtomicFile.write(data, to: location)
    }

    /// 用新数组整体替换（原子落盘）。
    func replaceAll(with newItems: [Item]) throws {
        items = newItems
        try persist()
    }
}
