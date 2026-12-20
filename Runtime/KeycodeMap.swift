import Foundation

/// 键码映射表（原创数据）：逻辑键符 ↔ GLFW 公开键码。
/// 设计原则：
/// - 键符使用自研的归一化小写命名（如 "space" / "arrowUp" / "shiftLeft"），
///   不与任何启动器源码的符号逐字对应。
/// - 目标键码采用 GLFW 官方公开规范中的整数值（公开标准数据，非源码复制）。
/// - 本类型只做数据映射，不负责事件注入（注入属真机 spike）。
final class KeycodeMap {
    static let shared = KeycodeMap()
    private init() {}

    /// 归一化键符 → GLFW 键码。
    private let symbolToCode: [String: Int] = {
        var table: [String: Int] = [
            "space": 32, "escape": 256, "enter": 257, "tab": 258,
            "backspace": 259, "insert": 260, "delete": 261,
            "arrowRight": 262, "arrowLeft": 263, "arrowDown": 264, "arrowUp": 265,
            "pageUp": 266, "pageDown": 267, "home": 268, "end": 269,
            "capsLock": 280, "scrollLock": 281, "numLock": 282,
            "printScreen": 283, "pause": 284,
            "shiftLeft": 340, "shiftRight": 341,
            "controlLeft": 342, "controlRight": 343,
            "altLeft": 344, "altRight": 345,
            "superLeft": 346, "superRight": 347
        ]
        // 数字键 GLFW_KEY_0..9 = 48..57。
        for value in 0...9 {
            table["\(value)"] = 48 + value
        }
        // 字母键 GLFW_KEY_A..Z = 65..90，键符用小写 a..z。
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        for (offset, letter) in letters.enumerated() {
            table[String([letter])] = 65 + offset
        }
        return table
    }()

    /// 反查表：GLFW 键码 → 归一化键符。
    private lazy var codeToSymbol: [Int: String] = {
        var result: [Int: String] = [:]
        for (symbol, code) in symbolToCode where result[code] == nil {
            result[code] = symbol
        }
        return result
    }()

    /// 把逻辑键符转换为 GLFW 键码；未知键符返回 nil。
    func glfwCode(for symbol: String) -> Int? {
        return symbolToCode[symbol.lowercased()]
    }

    /// 把 GLFW 键码反查为归一化键符；未知键码返回 nil。
    func symbol(forGLFWCode code: Int) -> String? {
        return codeToSymbol[code]
    }

    /// 判断键符是否在本表内（供输入层预校验）。
    func isKnown(symbol: String) -> Bool {
        return glfwCode(for: symbol) != nil
    }
}
