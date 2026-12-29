import Foundation

/// 键码映射表（原创数据）：逻辑键符 ↔ GLFW 公开键码。
/// 设计原则：
/// - 键符使用自研的归一化小写命名（如 "space" / "arrowUp" / "shiftLeft"），
///   不与任何启动器源码的符号逐字对应。
/// - 目标键码采用 GLFW 官方公开规范中的整数值（公开标准数据，非源码复制），
///   并与 `Tools/native-bridge/include/amethyst/glfw_keycodes.h` 的数值逐一核对。
/// - R3/T05 修复：原 `glfwCode(for:)` 对入参 `lowercased()` 却在表内保留 camelCase
///   （如 "shiftLeft"），导致修饰键/方向键恒返回 nil；现同时支持精确匹配与大小写无关匹配。
/// - 本类型只做数据映射，不负责事件注入（注入由 GameSurfaceInputController 驱动）。
final class KeycodeMap {
    static let shared = KeycodeMap()
    private init() {}

    /// 归一化键符 → GLFW 键码。
    private let symbolToCode: [String: Int] = {
        var table: [String: Int] = [
            "space": 32, "apostrophe": 39, "comma": 44, "minus": 45,
            "period": 46, "slash": 47, "semicolon": 59, "equal": 61,
            "leftBracket": 91, "backslash": 92, "rightBracket": 93, "graveAccent": 96,
            "escape": 256, "enter": 257, "tab": 258,
            "backspace": 259, "insert": 260, "delete": 261,
            "arrowRight": 262, "arrowLeft": 263, "arrowDown": 264, "arrowUp": 265,
            "pageUp": 266, "pageDown": 267, "home": 268, "end": 269,
            "capsLock": 280, "scrollLock": 281, "numLock": 282,
            "printScreen": 283, "pause": 284,
            // 与 glfw_keycodes.h / patched GLFW.java 严格一致（P3-3）：
            // 340=LEFT_SHIFT, 341=LEFT_CONTROL, 342=LEFT_ALT, 343=LEFT_SUPER,
            // 344=RIGHT_SHIFT, 345=RIGHT_CONTROL, 346=RIGHT_ALT, 347=RIGHT_SUPER。
            "shiftLeft": 340, "controlLeft": 341, "altLeft": 342, "superLeft": 343,
            "shiftRight": 344, "controlRight": 345, "altRight": 346, "superRight": 347,
            "kp0": 320, "kp1": 321, "kp2": 322, "kp3": 323, "kp4": 324,
            "kp5": 325, "kp6": 326, "kp7": 327, "kp8": 328, "kp9": 329,
            "kpDecimal": 330, "kpDivide": 331, "kpMultiply": 332,
            "kpSubtract": 333, "kpAdd": 334, "kpEnter": 335, "kpEqual": 336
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
        // 功能键 GLFW_KEY_F1..F12 = 290..301。
        for value in 1...12 {
            table["f\(value)"] = 289 + value
        }
        return table
    }()

    /// 大小写无关反查表：lowercased 键符 → GLFW 键码（确定性构建，不依赖字典遍历顺序）。
    private lazy var loweredSymbolToCode: [String: Int] = {
        var result: [String: Int] = [:]
        for (symbol, code) in symbolToCode {
            result[symbol.lowercased()] = code
        }
        return result
    }()

    /// 反查表：GLFW 键码 → 归一化键符。
    private lazy var codeToSymbol: [Int: String] = {
        var result: [Int: String] = [:]
        for (symbol, code) in symbolToCode where result[code] == nil {
            result[code] = symbol
        }
        return result
    }()

    /// 把逻辑键符转换为 GLFW 键码；精确匹配优先，其次大小写无关匹配；未知键符返回 nil。
    func glfwCode(for symbol: String) -> Int? {
        if let exact = symbolToCode[symbol] { return exact }
        return loweredSymbolToCode[symbol.lowercased()]
    }

    /// 把 GLFW 键码反查为归一化键符；未知键码返回 nil。
    func symbol(forGLFWCode code: Int) -> String? {
        return codeToSymbol[code]
    }

    /// 判断键符是否在本表内（供输入层预校验）。
    func isKnown(symbol: String) -> Bool {
        return glfwCode(for: symbol) != nil
    }

    /// 逻辑按键名 → GLFW 鼠标按键编号（对照 glfw_keycodes.h：LEFT=0 / RIGHT=1 / MIDDLE=2）。
    func glfwMouseButton(for symbol: String) -> Int? {
        switch symbol.lowercased() {
        case "left", "mouseleft", "buttonleft", "primary": return 0
        case "right", "mouseright", "buttonright", "secondary": return 1
        case "middle", "mousemiddle", "buttonmiddle": return 2
        default: return nil
        }
    }

    /// 逻辑键符 → GLFW modifier 位掩码（GLFW_MOD_SHIFT=1 / CONTROL=2 / ALT=4 / SUPER=8）。
    func glfwModifierMask(for symbol: String) -> Int {
        guard let code = glfwCode(for: symbol) else { return 0 }
        switch code {
        case 340, 344: return 0x0001 // LEFT/RIGHT_SHIFT
        case 341, 345: return 0x0002 // LEFT/RIGHT_CONTROL
        case 342, 346: return 0x0004 // LEFT/RIGHT_ALT
        case 343, 347: return 0x0008 // LEFT/RIGHT_SUPER
        default: return 0
        }
    }
}
