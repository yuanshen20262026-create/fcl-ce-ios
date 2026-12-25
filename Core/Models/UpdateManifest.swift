import Foundation

/// 版本表 `description` 中的单条语言说明。
struct UpdateDescriptionEntry: Decodable, Equatable {
    var lang: String = ""
    var text: String = ""

    enum CodingKeys: String, CodingKey {
        case lang, text
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lang = try container.decodeIfPresent(String.self, forKey: .lang) ?? ""
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
    }

    init(lang: String = "", text: String = "") {
        self.lang = lang
        self.text = text
    }
}

/// `version_map.json` 单条版本记录（平台无关模型）。
/// `url` 通常指向安卓 APK，`ipaUrl` 指向 iOS IPA；iOS 侧只接受带 `.ipa` 的条目。
struct RemoteVersionEntry: Decodable, Equatable {
    var type: String = "release"
    var versionCode: Int = 0
    var versionName: String = ""
    var date: String? = nil
    var description: [UpdateDescriptionEntry]? = nil
    var url: String? = nil
    var ipaUrl: String? = nil

    enum CodingKeys: String, CodingKey {
        case type, versionCode, versionName, date, description, url, ipaUrl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "release"
        versionCode = try container.decodeIfPresent(Int.self, forKey: .versionCode) ?? 0
        versionName = try container.decodeIfPresent(String.self, forKey: .versionName) ?? ""
        date = try container.decodeIfPresent(String.self, forKey: .date)
        description = try container.decodeIfPresent([UpdateDescriptionEntry].self, forKey: .description)
        url = try container.decodeIfPresent(String.self, forKey: .url)
        ipaUrl = try container.decodeIfPresent(String.self, forKey: .ipaUrl)
    }

    init(
        type: String = "release",
        versionCode: Int = 0,
        versionName: String = "",
        date: String? = nil,
        description: [UpdateDescriptionEntry]? = nil,
        url: String? = nil,
        ipaUrl: String? = nil
    ) {
        self.type = type
        self.versionCode = versionCode
        self.versionName = versionName
        self.date = date
        self.description = description
        self.url = url
        self.ipaUrl = ipaUrl
    }
}
