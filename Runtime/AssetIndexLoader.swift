import Foundation

/// assetIndex JSON 中的单个资源对象。
struct AssetObject: Decodable, Equatable {
    var hash: String
    var size: Int64
}

/// assetIndex JSON 模型。
struct AssetIndex: Decodable, Equatable {
    var objects: [String: AssetObject] = [:]
    var virtual: Bool? = nil
    var mapToResources: String? = nil

    enum CodingKeys: String, CodingKey {
        case objects, virtual, mapToResources = "map_to_resources"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        objects = try container.decodeIfPresent([String: AssetObject].self, forKey: .objects) ?? [:]
        virtual = try container.decodeIfPresent(Bool.self, forKey: .virtual)
        mapToResources = try container.decodeIfPresent(String.self, forKey: .mapToResources)
    }

    init(objects: [String: AssetObject] = [:], virtual: Bool? = nil, mapToResources: String? = nil) {
        self.objects = objects
        self.virtual = virtual
        self.mapToResources = mapToResources
    }
}

/// 资源闭包中的单条路径规划。
struct AssetClosureEntry: Equatable {
    var name: String
    var hash: String
    var size: Int64
    var localURL: URL
}

/// 资源闭包（按资源名确定性排序；含非法 hash 告警）。
struct AssetClosure: Equatable {
    var entries: [AssetClosureEntry] = []
    var warnings: [String] = []

    /// 人类可读摘要（明确纯路径规划，未读取真实 assets）。
    func summary() -> String {
        return "assets=\(entries.count) warnings=\(warnings.count)（纯路径规划，未读取真实 assets）"
    }
}

/// 单个资源对象的 size / sha1 校验结果。
struct AssetVerificationResult: Equatable {
    var isMatch: Bool
    var reason: String
    var actualSHA1Hex: String? = nil
}

/// M5 assetIndex 解析 + 资源闭包路径 + size/sha1 校验规则（纯函数，无 I/O 副作用）。
enum AssetIndexLoader {
    /// 从给定 `Data` 解析 assetIndex JSON；失败显式返回 `MinecraftDataError`。
    static func load(from data: Data) -> Result<AssetIndex, MinecraftDataError> {
        do {
            let index = try JSONDecoder().decode(AssetIndex.self, from: data)
            return .success(index)
        } catch let error as MinecraftDataError {
            return .failure(error)
        } catch {
            return .failure(.badJSON("assetIndex：\(error)"))
        }
    }

    /// 计算资源闭包：`assets/objects/<hash前2位>/<hash>`，按资源名 key 字典序排序。
    static func closure(from index: AssetIndex, layout: MinecraftDirectoryLayout) -> AssetClosure {
        var entries: [AssetClosureEntry] = []
        var warnings: [String] = []
        for name in index.objects.keys.sorted() {
            guard let object = index.objects[name] else { continue }
            let hash = object.hash
            if hash.count < 2 || !isHexadecimal(hash) {
                warnings.append("非法 hash（长度 < 2 或非十六进制）：\(name)=\(hash)")
            }
            entries.append(AssetClosureEntry(
                name: name,
                hash: hash,
                size: object.size,
                localURL: layout.assetObjectURL(hash)
            ))
        }
        return AssetClosure(entries: entries, warnings: warnings)
    }

    /// 兼容类图签名的重载（`closure(index:layout:)` 与 `closure(from:layout:)` 等价）。
    static func closure(_ index: AssetIndex, layout: MinecraftDirectoryLayout) -> AssetClosure {
        return closure(from: index, layout: layout)
    }

    /// 通过注入的 `dataProvider` 校验资源字节的 size 与 SHA-1（大小写不敏感）；不直接读文件。
    /// - Parameters:
    ///   - entry: 资源闭包条目（含期望 size 与 hash）。
    ///   - dataProvider: 由调用方注入的字节提供闭包，返回 nil 表示资源缺失或不可读。
    /// - Returns: 校验结果；任何不匹配显式返回 `isMatch=false`。
    static func verify(
        entry: AssetClosureEntry,
        dataProvider: (URL) -> Data?
    ) -> AssetVerificationResult {
        guard let data = dataProvider(entry.localURL) else {
            return AssetVerificationResult(
                isMatch: false,
                reason: "资源对象不存在或无法读取：\(entry.name)",
                actualSHA1Hex: nil
            )
        }
        let actual = Hashing.sha1Hex(of: data)
        guard Int64(data.count) == entry.size else {
            return AssetVerificationResult(
                isMatch: false,
                reason: "资源大小不匹配：期望 \(entry.size) 字节，实际 \(data.count) 字节",
                actualSHA1Hex: actual
            )
        }
        guard actual.lowercased() == entry.hash.lowercased() else {
            return AssetVerificationResult(
                isMatch: false,
                reason: "资源 SHA-1 不匹配：期望 \(entry.hash)，实际 \(actual)",
                actualSHA1Hex: actual
            )
        }
        return AssetVerificationResult(
            isMatch: true,
            reason: "size 与 SHA-1 均匹配",
            actualSHA1Hex: actual
        )
    }

    private static func isHexadecimal(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        for scalar in text.unicodeScalars {
            let isDigit = scalar.value >= 48 && scalar.value <= 57
            let isUpper = scalar.value >= 65 && scalar.value <= 70
            let isLower = scalar.value >= 97 && scalar.value <= 102
            if !(isDigit || isUpper || isLower) {
                return false
            }
        }
        return true
    }
}
