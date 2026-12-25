import Foundation

/// M5 运行时版本 JSON 解析错误（禁止静默成功，失败显式返回）。
enum MinecraftDataError: LocalizedError, Equatable {
    case badJSON(String)
    case missingField(String)
    case invalidHash(String)
    case unsupportedRule(String)

    var errorDescription: String? {
        switch self {
        case .badJSON(let detail):
            return "版本数据不是合法 JSON：\(detail)"
        case .missingField(let field):
            return "版本数据缺少必填字段：\(field)"
        case .invalidHash(let detail):
            return "资源 hash 非法：\(detail)"
        case .unsupportedRule(let detail):
            return "不支持的规则：\(detail)"
        }
    }
}

/// Mojang 版本 JSON 中的可选特征开关（归一化只保留启用的特征名）。
struct OSRule: Decodable, Equatable {
    var name: String? = nil
    var arch: String? = nil
}

/// 规则（allow / disallow，可带 os 与 features 条件）。
struct LibraryRule: Decodable, Equatable {
    var action: String = "allow"
    var os: OSRule? = nil
    /// 启用的特征名列表（由 JSON 对象 `{name: true}` 归一化提取）。
    var features: [String]? = nil

    enum CodingKeys: String, CodingKey {
        case action, os, features
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decodeIfPresent(String.self, forKey: .action) ?? "allow"
        os = try container.decodeIfPresent(OSRule.self, forKey: .os)
        if let featureMap = try container.decodeIfPresent([String: Bool].self, forKey: .features) {
            features = featureMap.filter { $0.value }.keys.sorted()
        } else {
            features = nil
        }
    }

    init(action: String = "allow", os: OSRule? = nil, features: [String]? = nil) {
        self.action = action
        self.os = os
        self.features = features
    }
}

/// 单个参数项：纯字符串或 `{rules, value: String | [String]}` 条件项。
enum ArgumentEntry: Decodable, Equatable {
    case single(String)
    case conditional([LibraryRule], [String])

    enum CodingKeys: String, CodingKey {
        case rules, value
    }

    init(from decoder: Decoder) throws {
        if let singleContainer = try? decoder.singleValueContainer(),
           let text = try? singleContainer.decode(String.self) {
            self = .single(text)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rules = try container.decodeIfPresent([LibraryRule].self, forKey: .rules) ?? []
        let value: [String]
        if let array = try? container.decodeIfPresent([String].self, forKey: .value) {
            value = array
        } else if let text = try? container.decodeIfPresent(String.self, forKey: .value) {
            value = [text]
        } else {
            throw MinecraftDataError.missingField("arguments.value")
        }
        self = .conditional(rules, value)
    }
}

/// 版本 JSON 的 `arguments` 对象（game / jvm 两组）。
struct ArgumentsSpec: Decodable, Equatable {
    var game: [ArgumentEntry] = []
    var jvm: [ArgumentEntry] = []

    enum CodingKeys: String, CodingKey {
        case game, jvm
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        game = try container.decodeIfPresent([ArgumentEntry].self, forKey: .game) ?? []
        jvm = try container.decodeIfPresent([ArgumentEntry].self, forKey: .jvm) ?? []
    }

    init(game: [ArgumentEntry] = [], jvm: [ArgumentEntry] = []) {
        self.game = game
        self.jvm = jvm
    }
}

/// 下载产物描述（path 允许缺省，缺省时由 coordinateToPath 推导）。
struct ArtifactSpec: Decodable, Equatable {
    var path: String = ""
    var url: String? = nil
    var sha1: String? = nil
    var size: Int64? = nil

    enum CodingKeys: String, CodingKey {
        case path, url, sha1, size
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? ""
        url = try container.decodeIfPresent(String.self, forKey: .url)
        sha1 = try container.decodeIfPresent(String.self, forKey: .sha1)
        size = try container.decodeIfPresent(Int64.self, forKey: .size)
    }

    init(path: String = "", url: String? = nil, sha1: String? = nil, size: Int64? = nil) {
        self.path = path
        self.url = url
        self.sha1 = sha1
        self.size = size
    }
}

/// 依赖库的 downloads（主 artifact + natives classifiers）。
struct LibraryDownloadsSpec: Decodable, Equatable {
    var artifact: ArtifactSpec? = nil
    var classifiers: [String: ArtifactSpec]? = nil
}

/// 单个依赖库声明。
struct LibrarySpec: Decodable, Equatable {
    var name: String = ""
    var downloads: LibraryDownloadsSpec? = nil
    var natives: [String: String]? = nil
    var rules: [LibraryRule]? = nil

    enum CodingKeys: String, CodingKey {
        case name, downloads, natives, rules
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        downloads = try container.decodeIfPresent(LibraryDownloadsSpec.self, forKey: .downloads)
        natives = try container.decodeIfPresent([String: String].self, forKey: .natives)
        rules = try container.decodeIfPresent([LibraryRule].self, forKey: .rules)
    }

    init(
        name: String = "",
        downloads: LibraryDownloadsSpec? = nil,
        natives: [String: String]? = nil,
        rules: [LibraryRule]? = nil
    ) {
        self.name = name
        self.downloads = downloads
        self.natives = natives
        self.rules = rules
    }
}

/// assetIndex 引用。
struct AssetIndexRef: Decodable, Equatable {
    var id: String = ""
    var url: String? = nil
    var sha1: String? = nil
    var size: Int64? = nil
}

/// Java 版本要求。
struct JavaVersionSpec: Decodable, Equatable {
    var majorVersion: Int32? = nil
    var component: String? = nil

    enum CodingKeys: String, CodingKey {
        case majorVersion, component
    }
}

/// 客户端下载产物。
struct DownloadsSpec: Decodable, Equatable {
    var client: ArtifactSpec? = nil
}

/// M5 运行时版本 JSON 完整模型（与 `Core/Services/ManifestParser` 的 `GameVersionMeta` 独立建模）。
/// 字段语义对齐公开 version JSON 规范：id / arguments / libraries / assetIndex / mainClass 等。
struct MinecraftVersionManifest: Decodable, Equatable {
    var id: String
    var type: String? = nil
    var mainClass: String? = nil
    var minecraftArguments: String? = nil
    var arguments: ArgumentsSpec? = nil
    var libraries: [LibrarySpec] = []
    var assets: String? = nil
    var assetIndex: AssetIndexRef? = nil
    var javaVersion: JavaVersionSpec? = nil
    var downloads: DownloadsSpec? = nil
    var inheritsFrom: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, type, mainClass, minecraftArguments, arguments
        case libraries, assets, assetIndex, javaVersion, downloads, inheritsFrom
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = try container.decodeIfPresent(String.self, forKey: .id), !id.isEmpty else {
            throw MinecraftDataError.missingField("id")
        }
        self.id = id
        type = try container.decodeIfPresent(String.self, forKey: .type)
        mainClass = try container.decodeIfPresent(String.self, forKey: .mainClass)
        minecraftArguments = try container.decodeIfPresent(String.self, forKey: .minecraftArguments)
        arguments = try container.decodeIfPresent(ArgumentsSpec.self, forKey: .arguments)
        libraries = try container.decodeIfPresent([LibrarySpec].self, forKey: .libraries) ?? []
        assets = try container.decodeIfPresent(String.self, forKey: .assets)
        assetIndex = try container.decodeIfPresent(AssetIndexRef.self, forKey: .assetIndex)
        javaVersion = try container.decodeIfPresent(JavaVersionSpec.self, forKey: .javaVersion)
        downloads = try container.decodeIfPresent(DownloadsSpec.self, forKey: .downloads)
        inheritsFrom = try container.decodeIfPresent(String.self, forKey: .inheritsFrom)
    }

    init(
        id: String,
        type: String? = nil,
        mainClass: String? = nil,
        minecraftArguments: String? = nil,
        arguments: ArgumentsSpec? = nil,
        libraries: [LibrarySpec] = [],
        assets: String? = nil,
        assetIndex: AssetIndexRef? = nil,
        javaVersion: JavaVersionSpec? = nil,
        downloads: DownloadsSpec? = nil,
        inheritsFrom: String? = nil
    ) {
        self.id = id
        self.type = type
        self.mainClass = mainClass
        self.minecraftArguments = minecraftArguments
        self.arguments = arguments
        self.libraries = libraries
        self.assets = assets
        self.assetIndex = assetIndex
        self.javaVersion = javaVersion
        self.downloads = downloads
        self.inheritsFrom = inheritsFrom
    }
}

/// 版本 JSON 纯函数加载器：不读真实 `.minecraft`、不做网络 I/O。
enum VersionJsonLoader {
    /// 从给定 `Data` 解析版本 JSON；任何失败显式返回 `MinecraftDataError`。
    static func load(from data: Data) -> Result<MinecraftVersionManifest, MinecraftDataError> {
        do {
            let manifest = try JSONDecoder().decode(MinecraftVersionManifest.self, from: data)
            return .success(manifest)
        } catch let error as MinecraftDataError {
            return .failure(error)
        } catch {
            return .failure(.badJSON("\(error)"))
        }
    }

    /// 计算版本 JSON 的沙盒路径：`versions/<id>/<id>.json`。
    static func versionJsonURL(id: String, layout: MinecraftDirectoryLayout) -> URL {
        return layout.versionJsonURL(id)
    }
}
