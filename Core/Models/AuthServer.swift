import Foundation

/// 外置认证服务器（A-03/N-10）。
struct AuthServer: Codable, Identifiable, Hashable {
    var identifier: String
    var name: String
    var baseURL: String
    var isPreset: Bool = false
    var note: String = ""

    var id: String { identifier }

    static let presets: [AuthServer] = [
        AuthServer(
            identifier: "preset-littleskin",
            name: "LittleSkin",
            baseURL: "https://littleskin.cn/api/yggdrasil",
            isPreset: true
        )
    ]
}
