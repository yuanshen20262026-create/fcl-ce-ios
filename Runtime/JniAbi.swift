import Foundation
import Darwin

// MARK: - JNI 1.8 纯 Swift 原创 ABI 声明

/// C 的 `JNIEnv *`：指向 `JNINativeInterface_` 函数表指针的指针。
/// 调用任意 JNIEnv 函数时第一参数必须传 `&envTablePtr`，函数指针本身从 `envTablePtr` 指向的表按槽位读取。
typealias JniEnvHandle = UnsafeMutablePointer<UnsafeMutableRawPointer?>

/// C 的 `JavaVM *`：指向 `JNIInvokeInterface_` 函数表指针的指针。
typealias JniVMHandle = UnsafeMutablePointer<UnsafeMutableRawPointer?>

/// `jint JNICALL JNI_CreateJavaVM(JavaVM **p_vm, void **p_env, void *vm_args)`
/// 仅用于非变参 C 函数；iOS arm64 下 JNICALL 为空修饰，与 Swift `@convention(c)` 默认约定一致。
typealias JniCreateJavaVM = @convention(c) (
    UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
    UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
    UnsafeMutableRawPointer?
) -> Int32

/// `typedef struct JavaVMOption { char *optionString; void *extraInfo; } JavaVMOption;`
/// arm64 (LP64)：size=16, stride=16, alignment=8, `optionString@0`, `extraInfo@8`。
struct JniVMOption {
    var optionString: UnsafeMutablePointer<CChar>?
    var extraInfo: UnsafeMutableRawPointer?
}

/// `typedef struct JavaVMInitArgs { jint version; jint nOptions; JavaVMOption *options; jboolean ignoreUnrecognized; } JavaVMInitArgs;`
/// arm64 (LP64)：size=24, stride=24, alignment=8, `version@0`, `nOptions@4`, `options@8`, `ignoreUnrecognized@16` + 7B pad。
struct JniVMInitArgs {
    var version: Int32
    var nOptions: Int32
    var options: UnsafeMutablePointer<JniVMOption>?
    var ignoreUnrecognized: UInt8
}

/// `JNINativeInterface_` 函数表槽位（JNI 1.8 官方 LINKAGE 序号）。
/// 注意：有 4 个 `reserved`（0–3），故 `GetVersion = 4`（不是旧版资料的 3）。
/// 槽 `i` 的字节偏移 = `i * 8`（arm64 下每个函数指针 8 字节）。
enum JniNativeSlot: Int32 {
    case getVersion = 4
    case findClass = 6
    case exceptionOccurred = 15
    case exceptionDescribe = 16
    case exceptionClear = 17
    case deleteLocalRef = 23
    case getMethodID = 33
    case callVoidMethodA = 63
    case getStaticMethodID = 113
    case callStaticObjectMethodA = 116
    case callStaticVoidMethodA = 143
    case getStaticFieldID = 144
    case getStaticObjectField = 145
    case newStringUTF = 167
    case getStringUTFChars = 169
    case releaseStringUTFChars = 170
}

/// `JNIInvokeInterface_` 函数表槽位（3 个 `reserved`：0–2）。
enum JniInvokeSlot: Int32 {
    case destroyJavaVM = 3
    case attachCurrentThread = 4
    case detachCurrentThread = 5
    case getEnv = 6
    case attachCurrentThreadAsDaemon = 7
}

/// JNI 1.8 ABI 常量、结构布局断言与 `dlopen`/`dlsym` 符号解析封装。
/// 全部依据公开 JNI 1.8 规范独立声明，不引入任何第三方头文件或构建配置变更。
enum JniAbi {
    /// `JNI_VERSION_1_8 = 0x00010008`。
    static let jniVersion1_8: Int32 = 0x00010008
    /// `JNI_TRUE = 1`。
    static let jniTrue: UInt8 = 1
    /// `JNI_FALSE = 0`。
    static let jniFalse: UInt8 = 0
    /// `JNI_OK = 0`。
    static let jniOK: Int32 = 0
    /// `JNI_ERR = -1`。
    static let jniErr: Int32 = -1
    /// `JNI_EDETACHED = -2`。
    static let jniEDetached: Int32 = -2
    /// `JNI_EVERSION = -3`。
    static let jniEVersion: Int32 = -3
    /// `JNI_ENOMEM = -4`。
    static let jniENomem: Int32 = -4
    /// `JNI_EEXIST = -5`。
    static let jniEExist: Int32 = -5
    /// `JNI_EINVAL = -6`。
    static let jniEInvalid: Int32 = -6

    /// 动态解析入口符号名。
    static let createJavaVMSymbol = "JNI_CreateJavaVM"

    /// 真机 LLDB 调试前置条件（**不是 JVM 启动参数**，绝不写入 `JavaVMInitArgs.options`）。
    /// 来源：OpenJDK iOS 官方页 Known Issues #1 与 JDK-8165063；
    /// 作用是让调试器将 HotSpot 主动使用的 SIGSEGV/SIGBUS 透传至 JVM 自身信号处理器。
    static let iosDebuggerPreconditions: [String] = [
        "process handle -s false SIGSEGV",
        "process handle -s false SIGBUS"
    ]

    // MARK: - 布局断言

    /// 校验 arm64 (LP64) 下 ABI 结构与基础标量布局是否与 JNI 1.8 完全吻合。
    /// 任一断言失败即返回 false，调用方必须返回 `.invalidAbiLayout` 并停止后续解引用。
    static func validateStructLayout() -> Bool {
        return layoutDiagnostics() == nil
    }

    /// 布局断言失败时返回可读差异原因；全部通过时返回 nil。
    /// 用 `MemoryLayout.size/stride/alignment/offset(of:)` 锁死字段顺序与对齐，杜绝静默错位。
    static func layoutDiagnostics() -> String? {
        var failures: [String] = []

        if MemoryLayout<Int32>.size != 4 {
            failures.append("Int32.size=\(MemoryLayout<Int32>.size)，预期 4")
        }
        if MemoryLayout<UInt8>.size != 1 {
            failures.append("UInt8.size=\(MemoryLayout<UInt8>.size)，预期 1")
        }
        if MemoryLayout<UnsafeMutableRawPointer>.size != 8 {
            failures.append("指针.size=\(MemoryLayout<UnsafeMutableRawPointer>.size)，预期 8（仅支持 arm64 LP64）")
        }

        if MemoryLayout<JniVMOption>.size != 16
            || MemoryLayout<JniVMOption>.stride != 16
            || MemoryLayout<JniVMOption>.alignment != 8 {
            failures.append("JniVMOption(size=\(MemoryLayout<JniVMOption>.size), stride=\(MemoryLayout<JniVMOption>.stride), alignment=\(MemoryLayout<JniVMOption>.alignment))，预期 (16, 16, 8)")
        }
        let optionStringOffset = MemoryLayout<JniVMOption>.offset(of: \.optionString)
        if optionStringOffset != 0 {
            failures.append("JniVMOption.optionString 偏移=\(optionStringOffset.map(String.init) ?? "nil")，预期 0")
        }
        let extraInfoOffset = MemoryLayout<JniVMOption>.offset(of: \.extraInfo)
        if extraInfoOffset != 8 {
            failures.append("JniVMOption.extraInfo 偏移=\(extraInfoOffset.map(String.init) ?? "nil")，预期 8")
        }

        if MemoryLayout<JniVMInitArgs>.size != 24
            || MemoryLayout<JniVMInitArgs>.stride != 24
            || MemoryLayout<JniVMInitArgs>.alignment != 8 {
            failures.append("JniVMInitArgs(size=\(MemoryLayout<JniVMInitArgs>.size), stride=\(MemoryLayout<JniVMInitArgs>.stride), alignment=\(MemoryLayout<JniVMInitArgs>.alignment))，预期 (24, 24, 8)")
        }
        let versionOffset = MemoryLayout<JniVMInitArgs>.offset(of: \.version)
        if versionOffset != 0 {
            failures.append("JniVMInitArgs.version 偏移=\(versionOffset.map(String.init) ?? "nil")，预期 0")
        }
        let nOptionsOffset = MemoryLayout<JniVMInitArgs>.offset(of: \.nOptions)
        if nOptionsOffset != 4 {
            failures.append("JniVMInitArgs.nOptions 偏移=\(nOptionsOffset.map(String.init) ?? "nil")，预期 4")
        }
        let optionsOffset = MemoryLayout<JniVMInitArgs>.offset(of: \.options)
        if optionsOffset != 8 {
            failures.append("JniVMInitArgs.options 偏移=\(optionsOffset.map(String.init) ?? "nil")，预期 8")
        }
        let ignoreUnrecognizedOffset = MemoryLayout<JniVMInitArgs>.offset(of: \.ignoreUnrecognized)
        if ignoreUnrecognizedOffset != 16 {
            failures.append("JniVMInitArgs.ignoreUnrecognized 偏移=\(ignoreUnrecognizedOffset.map(String.init) ?? "nil")，预期 16")
        }

        return failures.isEmpty ? nil : failures.joined(separator: "；")
    }

    // MARK: - 动态符号解析

    /// `dlerror()` 读取最近一次动态加载错误；无错误时返回 nil。
    static func lastDlError() -> String? {
        guard let cError = dlerror() else {
            return nil
        }
        return String(cString: cError)
    }

    /// 以 `dlsym` + `unsafeBitCast` 从已打开句柄解析 `JNI_CreateJavaVM`。
    /// 调用方在返回 nil 时须自行 `dlclose`（此时从未创建 VM，安全）。
    static func resolveCreateJavaVM(_ handle: UnsafeMutableRawPointer) -> JniCreateJavaVM? {
        guard let symbol = createJavaVMSymbol.withCString({ dlsym(handle, $0) }) else {
            return nil
        }
        return unsafeBitCast(symbol, to: JniCreateJavaVM.self)
    }

    /// 读取函数表第 `slot` 个 8 字节函数指针（原始指针形式，供各类型化包装函数再做 `unsafeBitCast`）。
    /// - Parameters:
    ///   - table: `JNIEnv` 或 `JavaVM` 指向的函数表首地址。
    ///   - slot: `JniNativeSlot` / `JniInvokeSlot` 的序号。
    static func slotRawFunction(from table: UnsafeMutableRawPointer, slot: Int32) -> UnsafeMutableRawPointer? {
        guard slot >= 0 else { return nil }
        let byteOffset = Int(slot) * MemoryLayout<UnsafeMutableRawPointer>.size
        return table.advanced(by: byteOffset).load(as: UnsafeMutableRawPointer?.self)
    }

    /// 返回 JNI 错误码的可读说明，用于结构化日志与失败原因。
    static func describe(code: Int32) -> String {
        switch code {
        case jniOK: return "JNI_OK(0)"
        case jniErr: return "JNI_ERR(-1)"
        case jniEDetached: return "JNI_EDETACHED(-2)"
        case jniEVersion: return "JNI_EVERSION(-3)"
        case jniENomem: return "JNI_ENOMEM(-4)"
        case jniEExist: return "JNI_EEXIST(-5)"
        case jniEInvalid: return "JNI_EINVAL(-6)"
        default: return "未知 JNI 错误码(\(code))"
        }
    }
}
