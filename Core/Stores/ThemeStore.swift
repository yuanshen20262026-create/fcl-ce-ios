import Foundation
import Combine

/// 主题设置读写 + 取色算法（S-06/S-08/S-09）。
/// 依赖 ConfigStore 持久化，本类提供取色等纯计算能力。
final class ThemeStore: ObservableObject {
    @Published var settings: ThemeSettings

    private let configStore: ConfigStore

    init(configStore: ConfigStore) {
        self.configStore = configStore
        self.settings = configStore.configuration.theme
    }

    func apply(_ settings: ThemeSettings) throws {
        self.settings = settings
        try configStore.updateTheme(settings)
    }

    /// 从十六进制字符串解析 RGB（0...1），失败返回 nil。
    static func parseHex(_ hex: String) -> (Double, Double, Double)? {
        let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard raw.count == 6 else { return nil }
        let scanner = Scanner(string: raw)
        var value: UInt64 = 0
        guard scanner.scanHexInt64(&value) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    /// 从主色推导辅色（简单提亮，原创取色策略）。
    static func deriveAccent(from hex: String) -> String {
        guard let (r, g, b) = parseHex(hex) else { return "#8B5CF6" }
        let lighten = { (channel: Double) -> Int in
            Int(min(1.0, channel * 0.75 + 0.25) * 255)
        }
        return String(format: "#%02X%02X%02X", lighten(r), lighten(g), lighten(b))
    }
}
