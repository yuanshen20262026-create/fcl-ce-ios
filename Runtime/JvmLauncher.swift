import Foundation
import Darwin

// MARK: - 启动请求 / 结果与错误模型

/// JNI 字节码自检模式。
enum JniSelfCheckMode: Equatable {
    /// 仅调用 JDK 引导类（System.getProperty + System.out.println），无需外部 class 文件。
    case bootstrapVersionAndHello
    /// 预留：真机提供已编译主类与 classpath 后方可执行，本版一律显式拒绝。
    case customMainClass(className: String, classpath: String)
}

/// 一次 JNI 自检的完整输入（纯值语义 + 部署计划引用）。
struct JniLaunchRequest {
    var deploymentPlan: JreDeploymentPlan
    var jvmArguments: [String]
    var mode: JniSelfCheckMode = .bootstrapVersionAndHello
    var helloMessage: String = "FCL-CE JNI bootstrap OK"
    var verifyArchiveSHA256: Bool = false
}

/// 自检总体结论。
enum JniLaunchOutcome: String, Equatable {
    case succeeded
    case failed
}

/// 单个阶段的真实执行记录（禁止伪造成功）。
struct JniLaunchTraceStep: Equatable {
    var stage: String
    var succeeded: Bool
    var detail: String? = nil
}

/// JNI 启动链路失败原因（覆盖全部失败路径；禁止静默成功）。
enum JniLaunchError: LocalizedError, Equatable {
    case jreNotDeployed([String])
    case archiveVerificationFailed(String)
    case dlopenFailed(String, String)
    case symbolNotFound(String)
    case invalidAbiLayout(String)
    case createVMFailed(Int32)
    case findClassFailed(String)
    case methodOrFieldNotFound(String)
    case jniException(String)
    case destroyVMFailed(Int32)
    case multipleVMNotSupported
    case customClassRequiresDevice(String)
    /// 静态链路检查通过，但尚未在真机 dlopen / 执行字节码（probeChain 使用，绝不计入 `.succeeded`）。
    case deviceVerificationRequired(String)

    var reason: String {
        switch self {
        case .jreNotDeployed(let missing):
            return "JRE 路径未就位：缺少关键 dylib（\(missing.joined(separator: "、"))）；R1 起 4 套 JRE 已随 IPA 内置（Runtime/java_runtimes/），R2.1 起内置 JRE 已进入 JNI/JLI 自检链路（未真机验证）；须真机确认内置路径与清点结果。"
        case .archiveVerificationFailed(let detail):
            return "JRE 归档校验失败：\(detail)"
        case .dlopenFailed(let path, let detail):
            return "dlopen 失败：\(path)（\(detail)）；受 iOS 沙盒 W^X 与签名约束，须在真机侧载环境验证。"
        case .symbolNotFound(let symbol):
            return "未解析到 JNI 符号 \(symbol)（dlsym 返回空）。"
        case .invalidAbiLayout(let detail):
            return "JNI ABI 布局或版本校验失败：\(detail)"
        case .createVMFailed(let code):
            return "JNI_CreateJavaVM 失败：\(JniAbi.describe(code: code))（忽略未知参数已关闭，任何不支持的选项都会显式失败）。"
        case .findClassFailed(let name):
            return "FindClass 失败：\(name)（未找到 JDK 引导类，须真机确认 JRE classlib / -Djava.class.path）。"
        case .methodOrFieldNotFound(let detail):
            return "方法或字段未找到：\(detail)"
        case .jniException(let detail):
            return "JNI 调用触发待决 Java 异常：\(detail)"
        case .destroyVMFailed(let code):
            return "DestroyJavaVM 返回非 JNI_OK：\(JniAbi.describe(code: code))（JNI 规范不支持卸载 VM，仅记录不强求成功）。"
        case .multipleVMNotSupported:
            return "单进程不支持创建多个 JVM（JNI 规范限制）；本进程已尝试过创建 JVM（JNI_CreateJavaVM 或 JLI_Launch，共享进程级门闩），拒绝重复创建。"
        case .customClassRequiresDevice(let detail):
            return "自定义主类需真机提供已编译 class：\(detail)"
        case .deviceVerificationRequired(let detail):
            return "真机验证尚未执行：\(detail)"
        }
    }

    var errorDescription: String? { return reason }
}

/// 真实 JNI 自检结果（值语义）。
/// 硬约束：只有 `JNI_CreateJavaVM == JNI_OK` 且版本探测与方法调用全部无异常返回，才允许 `outcome == .succeeded`。
struct JniLaunchResult: Equatable {
    var outcome: JniLaunchOutcome
    var javaVersion: String?
    var helloOutput: String?
    var dlopenTargetPath: String?
    var jniSymbolResolved: Bool = false
    var argumentCount: Int = 0
    var iosDebuggerPreconditions: [String] = JniAbi.iosDebuggerPreconditions
    var trace: [JniLaunchTraceStep] = []
    var error: JniLaunchError? = nil
    /// 仅在真机真实执行过一次 Java 字节码且成功时赋值；静态探测恒为 nil。
    var verifiedAt: Date? = nil

    /// 人类可读摘要（供 UI 与日志呈现，绝不夸大状态）。
    func summary() -> String {
        var parts: [String] = [
            "结论=\(outcome.rawValue)",
            "JNI符号已解析=\(jniSymbolResolved)",
            "JVM参数数=\(argumentCount)"
        ]
        if let javaVersion = javaVersion, !javaVersion.isEmpty {
            parts.append("java.version=\(javaVersion)")
        }
        if let helloOutput = helloOutput, !helloOutput.isEmpty {
            parts.append("println文本=\(helloOutput)")
        }
        if let dlopenTargetPath = dlopenTargetPath {
            parts.append("dlopen目标=\(dlopenTargetPath)")
        }
        if let error = error {
            parts.append("错误=\(error.reason)")
        }
        parts.append("真机字节码验证时间=\(verifiedAt.map { ISO8601DateFormatter().string(from: $0) } ?? "未验证")")
        return parts.joined(separator: "；")
    }

    /// 结构化日志字段（凭据由 `Logging` 统一脱敏，不记录原始 JVM 参数内容）。
    func logFields() -> [String: String] {
        var fields: [String: String] = [
            "outcome": outcome.rawValue,
            "jniSymbolResolved": "\(jniSymbolResolved)",
            "argumentCount": "\(argumentCount)",
            "verifiedAt": verifiedAt.map { ISO8601DateFormatter().string(from: $0) } ?? "未验证"
        ]
        if let javaVersion = javaVersion { fields["javaVersion"] = javaVersion }
        if let dlopenTargetPath = dlopenTargetPath { fields["dlopenTargetPath"] = dlopenTargetPath }
        if let error = error { fields["errorReason"] = error.reason }
        return fields
    }
}

/// 最小 Java 字节码自检输出。
struct ProbeOutput: Equatable {
    var javaVersion: String
    var helloOutput: String
}

// MARK: - JNIEnv / JavaVM 函数签名（仅非变参 ...A 变体）

private typealias JniGetVersionFn = @convention(c) (JniEnvHandle) -> Int32
private typealias JniFindClassFn = @convention(c) (JniEnvHandle, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
private typealias JniExceptionOccurredFn = @convention(c) (JniEnvHandle) -> UnsafeMutableRawPointer?
private typealias JniExceptionClearFn = @convention(c) (JniEnvHandle) -> Void
private typealias JniDeleteLocalRefFn = @convention(c) (JniEnvHandle, UnsafeMutableRawPointer?) -> Void
private typealias JniGetMethodIDFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer?
private typealias JniCallVoidMethodAFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafePointer<UInt64>?
) -> Void
private typealias JniGetStaticMethodIDFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer?
private typealias JniCallStaticObjectMethodAFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafePointer<UInt64>?
) -> UnsafeMutableRawPointer?
private typealias JniCallStaticVoidMethodAFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafePointer<UInt64>?
) -> Void
private typealias JniGetStaticFieldIDFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer?
private typealias JniGetStaticObjectFieldFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer?
private typealias JniNewStringUTF8Fn = @convention(c) (JniEnvHandle, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
private typealias JniGetStringUTFCharsFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt8>?
) -> UnsafePointer<CChar>?
private typealias JniReleaseStringUTFCharsFn = @convention(c) (
    JniEnvHandle, UnsafeMutableRawPointer?, UnsafePointer<CChar>?
) -> Void
private typealias JniDestroyJavaVMFn = @convention(c) (JniVMHandle) -> Int32

// MARK: - 动态符号表与 JNI 函数表包装

/// 持有 `dlopen` 句柄、`JNI_CreateJavaVM` 与 `JNI_CreateJavaVM` 写回的两张函数表指针。
/// 每个 JNIEnv 包装函数第一参数均传 `&envTablePtr`（即 `JNIEnv *`），函数指针从函数表按槽位读取。
final class JniSymbolTable {
    private(set) var handle: UnsafeMutableRawPointer?
    private let createJavaVM: JniCreateJavaVM
    private(set) var envTablePtr: UnsafeMutableRawPointer?
    private(set) var vmTablePtr: UnsafeMutableRawPointer?
    private(set) var vmCreated: Bool = false

    private init(handle: UnsafeMutableRawPointer, createJavaVM: @escaping JniCreateJavaVM) {
        self.handle = handle
        self.createJavaVM = createJavaVM
    }

    deinit {
        closeWithoutVM()
    }

    /// `dlopen(libjvmPath, RTLD_NOW | RTLD_LOCAL)` + `dlsym("JNI_CreateJavaVM")` + ABI 布局断言。
    static func open(libjvmPath: String) -> Result<JniSymbolTable, JniLaunchError> {
        guard JniAbi.validateStructLayout() else {
            return .failure(.invalidAbiLayout(JniAbi.layoutDiagnostics() ?? "ABI 布局断言未通过"))
        }
        let rawHandle = libjvmPath.withCString { dlopen($0, RTLD_NOW | RTLD_LOCAL) }
        guard let handle = rawHandle else {
            let detail = JniAbi.lastDlError() ?? "dlerror 未返回可读信息"
            return .failure(.dlopenFailed(libjvmPath, detail))
        }
        guard let createVM = JniAbi.resolveCreateJavaVM(handle) else {
            _ = dlclose(handle)
            return .failure(.symbolNotFound(JniAbi.createJavaVMSymbol))
        }
        return .success(JniSymbolTable(handle: handle, createJavaVM: createVM))
    }

    /// 调用 `JNI_CreateJavaVM`；仅在返回 JNI_OK 且两张表指针均非空时置 `vmCreated = true`。
    func createVM(options: UnsafeMutablePointer<JniVMOption>, count: Int32) -> Int32 {
        var vm: UnsafeMutableRawPointer? = nil
        var env: UnsafeMutableRawPointer? = nil
        var args = JniVMInitArgs(
            version: JniAbi.jniVersion1_8,
            nOptions: count,
            options: options,
            ignoreUnrecognized: JniAbi.jniFalse
        )
        let status = withUnsafeMutablePointer(to: &args) { argsPtr -> Int32 in
            return createJavaVM(&vm, &env, UnsafeMutableRawPointer(argsPtr))
        }
        if status == JniAbi.jniOK, vm != nil, env != nil {
            vmTablePtr = vm
            envTablePtr = env
            vmCreated = true
        }
        return status
    }

    /// 槽 4 GetVersion：ABI 自证门控，校验 `JNI_VERSION_1_8`。
    func getVersion() -> Int32? {
        guard let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.getVersion.rawValue) else {
            return nil
        }
        let fn = unsafeBitCast(raw, to: JniGetVersionFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env)
    }

    /// 槽 6 FindClass。
    func findClass(name: String) -> UnsafeMutableRawPointer? {
        guard let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.findClass.rawValue),
              let cName = duplicateCString(name) else {
            return nil
        }
        defer { free(cName) }
        let fn = unsafeBitCast(raw, to: JniFindClassFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, UnsafePointer(cName))
    }

    /// 槽 113 GetStaticMethodID。
    func getStaticMethodID(cls: UnsafeMutableRawPointer?, name: String, signature: String) -> UnsafeMutableRawPointer? {
        guard let cls = cls, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.getStaticMethodID.rawValue),
              let cName = duplicateCString(name),
              let cSignature = duplicateCString(signature) else {
            return nil
        }
        defer { free(cName); free(cSignature) }
        let fn = unsafeBitCast(raw, to: JniGetStaticMethodIDFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, cls, UnsafePointer(cName), UnsafePointer(cSignature))
    }

    /// 槽 144 GetStaticFieldID。
    func getStaticFieldID(cls: UnsafeMutableRawPointer?, name: String, signature: String) -> UnsafeMutableRawPointer? {
        guard let cls = cls, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.getStaticFieldID.rawValue),
              let cName = duplicateCString(name),
              let cSignature = duplicateCString(signature) else {
            return nil
        }
        defer { free(cName); free(cSignature) }
        let fn = unsafeBitCast(raw, to: JniGetStaticFieldIDFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, cls, UnsafePointer(cName), UnsafePointer(cSignature))
    }

    /// 槽 145 GetStaticObjectField。
    func getStaticObjectField(cls: UnsafeMutableRawPointer?, field: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        guard let cls = cls, let field = field, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.getStaticObjectField.rawValue) else {
            return nil
        }
        let fn = unsafeBitCast(raw, to: JniGetStaticObjectFieldFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, cls, field)
    }

    /// 槽 33 GetMethodID。
    func getMethodID(cls: UnsafeMutableRawPointer?, name: String, signature: String) -> UnsafeMutableRawPointer? {
        guard let cls = cls, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.getMethodID.rawValue),
              let cName = duplicateCString(name),
              let cSignature = duplicateCString(signature) else {
            return nil
        }
        defer { free(cName); free(cSignature) }
        let fn = unsafeBitCast(raw, to: JniGetMethodIDFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, cls, UnsafePointer(cName), UnsafePointer(cSignature))
    }

    /// 槽 167 NewStringUTF。
    func newStringUTF(text: String) -> UnsafeMutableRawPointer? {
        guard let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.newStringUTF.rawValue),
              let cText = duplicateCString(text) else {
            return nil
        }
        defer { free(cText) }
        let fn = unsafeBitCast(raw, to: JniNewStringUTF8Fn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, UnsafePointer(cText))
    }

    /// 槽 116 CallStaticObjectMethodA（非变参，参数以 `jvalue`（UInt64）数组传递）。
    func callStaticObjectMethodA(
        cls: UnsafeMutableRawPointer?,
        mid: UnsafeMutableRawPointer?,
        args: [UInt64]
    ) -> UnsafeMutableRawPointer? {
        guard let cls = cls, let mid = mid, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.callStaticObjectMethodA.rawValue) else {
            return nil
        }
        let fn = unsafeBitCast(raw, to: JniCallStaticObjectMethodAFn.self)
        var env: UnsafeMutableRawPointer? = table
        return withJValueBuffer(args) { pointer in
            fn(&env, cls, mid, pointer)
        }
    }

    /// 槽 143 CallStaticVoidMethodA（预留静态无参 void 入口）。
    func callStaticVoidMethodA(
        cls: UnsafeMutableRawPointer?,
        mid: UnsafeMutableRawPointer?,
        args: [UInt64]
    ) {
        guard let cls = cls, let mid = mid, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.callStaticVoidMethodA.rawValue) else {
            return
        }
        let fn = unsafeBitCast(raw, to: JniCallStaticVoidMethodAFn.self)
        var env: UnsafeMutableRawPointer? = table
        withJValueBuffer(args) { pointer in
            fn(&env, cls, mid, pointer)
        }
    }

    /// 槽 63 CallVoidMethodA（执行 `PrintStream.println(String)`）。
    func callVoidMethodA(
        obj: UnsafeMutableRawPointer?,
        mid: UnsafeMutableRawPointer?,
        args: [UInt64]
    ) {
        guard let obj = obj, let mid = mid, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.callVoidMethodA.rawValue) else {
            return
        }
        let fn = unsafeBitCast(raw, to: JniCallVoidMethodAFn.self)
        var env: UnsafeMutableRawPointer? = table
        _ = withJValueBuffer(args) { pointer in
            fn(&env, obj, mid, pointer)
            return true as Bool
        }
    }

    /// 槽 169 GetStringUTFChars（isCopy 传 NULL，由 JVM 决定拷贝策略）。
    func getStringUTFChars(str: UnsafeMutableRawPointer?) -> UnsafePointer<CChar>? {
        guard let str = str, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.getStringUTFChars.rawValue) else {
            return nil
        }
        let fn = unsafeBitCast(raw, to: JniGetStringUTFCharsFn.self)
        var env: UnsafeMutableRawPointer? = table
        return fn(&env, str, nil)
    }

    /// 槽 170 ReleaseStringUTFChars。
    func releaseStringUTFChars(str: UnsafeMutableRawPointer?, chars: UnsafePointer<CChar>?) {
        guard let str = str, let chars = chars, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.releaseStringUTFChars.rawValue) else {
            return
        }
        let fn = unsafeBitCast(raw, to: JniReleaseStringUTFCharsFn.self)
        var env: UnsafeMutableRawPointer? = table
        fn(&env, str, chars)
    }

    /// 槽 15 ExceptionOccurred；若存在待决异常，先释放其局部引用再返回 true。
    /// 函数表槽缺失时保守返回 true，绝不静默判定「无异常」。
    func hasPendingException() -> Bool {
        guard let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.exceptionOccurred.rawValue) else {
            return true
        }
        let fn = unsafeBitCast(raw, to: JniExceptionOccurredFn.self)
        var env: UnsafeMutableRawPointer? = table
        let throwable = fn(&env)
        if let throwable = throwable {
            deleteLocalRef(throwable)
            return true
        }
        return false
    }

    /// 槽 17 ExceptionClear。
    func clearException() {
        guard let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.exceptionClear.rawValue) else {
            return
        }
        let fn = unsafeBitCast(raw, to: JniExceptionClearFn.self)
        var env: UnsafeMutableRawPointer? = table
        fn(&env)
    }

    /// 槽 23 DeleteLocalRef（仅用于 jobject / jclass / jstring，不用于 jmethodID / jfieldID）。
    func deleteLocalRef(_ obj: UnsafeMutableRawPointer?) {
        guard let obj = obj, let table = envTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniNativeSlot.deleteLocalRef.rawValue) else {
            return
        }
        let fn = unsafeBitCast(raw, to: JniDeleteLocalRefFn.self)
        var env: UnsafeMutableRawPointer? = table
        fn(&env, obj)
    }

    /// 槽 3 DestroyJavaVM；记录返回码，不强求卸载成功（JNI 规范不支持卸载 VM）。
    func destroyJavaVM() -> Int32 {
        guard let table = vmTablePtr,
              let raw = JniAbi.slotRawFunction(from: table, slot: JniInvokeSlot.destroyJavaVM.rawValue) else {
            return JniAbi.jniErr
        }
        let fn = unsafeBitCast(raw, to: JniDestroyJavaVMFn.self)
        var vm: UnsafeMutableRawPointer? = table
        return fn(&vm)
    }

    /// 仅在从未成功创建 VM 时 `dlclose`；VM 已创建时绝不卸载仍含活跃线程的 dylib。
    func closeWithoutVM() {
        guard !vmCreated, let handle = handle else { return }
        _ = dlclose(handle)
        self.handle = nil
    }

    // MARK: - 私有辅助

    /// 为非变参 `...A` 函数构造临时 `const jvalue *` 缓冲；空数组传 NULL。
    private func withJValueBuffer<T>(
        _ args: [UInt64],
        _ body: (UnsafePointer<UInt64>?) -> T
    ) -> T {
        guard !args.isEmpty else {
            return body(nil)
        }
        let buffer = UnsafeMutablePointer<UInt64>.allocate(capacity: args.count)
        defer { buffer.deallocate() }
        for (index, value) in args.enumerated() {
            buffer[index] = value
        }
        return body(UnsafePointer(buffer))
    }

    private func duplicateCString(_ text: String) -> UnsafeMutablePointer<CChar>? {
        guard let copy = text.withCString({ strdup($0) }) else { return nil }
        return copy
    }
}

// MARK: - 进程级单 JVM 门闩（JNI / JLI 跨链路共享）

/// 进程级单 JVM 门闩：`JNI_CreateJavaVM`（`JvmLauncher`）与 `JLI_Launch`（`JliLauncher`）共用同一把
/// 锁保护的占位标记，保证同进程内最多只有一条链路真正调用创建入口（JNI 规范不支持单进程多 VM）。
/// 语义：仅置位一次，**失败后不重置**（创建尝试过后进程状态不可信）；不提供 `reset`。
final class JvmProcessGate {
    static let shared = JvmProcessGate()

    private let lock = NSLock()
    private var reserved: Bool = false

    private init() {}

    /// 只读快照：判断门闩是否已被占用（不占位，供调用前的快速预检）。
    var isReserved: Bool {
        lock.lock()
        defer { lock.unlock() }
        return reserved
    }

    /// 原子占位：首次调用返回 `true`（调用方获准调用创建入口），之后恒返回 `false`。
    @discardableResult
    func tryReserveVM() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if reserved {
            return false
        }
        reserved = true
        return true
    }
}

// MARK: - 启动器

/// JNI 链路启动器：部署校验 → dlopen/dlsym → JNI_CreateJavaVM → GetVersion 门控 →
/// 最小 JDK 引导类字节码自检 → DestroyJavaVM 清理。
/// 在专有串行后台队列执行全部 JNI 调用，结果回传主线程供 SwiftUI 展示，绝不阻塞主线程。
/// 单进程仅允许一次创建尝试（走 `JvmProcessGate.shared`，与 JLI 链路共享门闩）。
final class JvmLauncher {
    static let shared = JvmLauncher()

    private let workQueue: DispatchQueue

    private init() {
        self.workQueue = DispatchQueue(label: "com.fclce.ios.jvm-launcher", qos: .utility)
    }

    /// 静态链路探测（不 dlopen、不创建 JVM，绝不计入真机已验证）。
    /// 检查 ABI 布局、关键 dylib 路径与参数数量；返回结果的 `outcome` 恒不为 `.succeeded`。
    func probeChain(plan: JreDeploymentPlan, arguments: [String]) -> JniLaunchResult {
        let builder = ResultBuilder()
        builder.argumentCount = arguments.count
        let libjvmURL = plan.keyDylibURLs.first
            ?? plan.extractedRoot.appendingPathComponent("lib/server/libjvm.dylib")
        builder.dlopenTargetPath = libjvmURL.path

        if let diagnostics = JniAbi.layoutDiagnostics() {
            builder.trace.append(JniLaunchTraceStep(stage: "ABI 布局断言", succeeded: false, detail: diagnostics))
            return builder.fail(.invalidAbiLayout(diagnostics))
        }
        builder.trace.append(JniLaunchTraceStep(stage: "ABI 布局断言", succeeded: true, detail: "JniVMOption=16B / JniVMInitArgs=24B，槽位 GetVersion=4"))

        let missing = plan.keyDylibURLs.filter {
            !FileManager.default.fileExists(atPath: $0.path)
        }.map { $0.path }
        if !missing.isEmpty {
            builder.trace.append(JniLaunchTraceStep(stage: "关键 dylib 路径", succeeded: false, detail: "缺少 \(missing.count) 项"))
            return builder.fail(.jreNotDeployed(missing))
        }
        builder.trace.append(JniLaunchTraceStep(stage: "关键 dylib 路径", succeeded: true, detail: "\(plan.keyDylibURLs.count) 项均存在"))
        builder.trace.append(JniLaunchTraceStep(stage: "JVM 参数数量", succeeded: true, detail: "\(arguments.count) 条（仅计数，未传入 JNI_CreateJavaVM）"))
        builder.trace.append(JniLaunchTraceStep(stage: "动态符号解析", succeeded: false, detail: "静态探测不执行 dlopen/dlsym"))
        return builder.fail(.deviceVerificationRequired(
            "JRE 已随包内置（R1），JLI 最小启动链路已实现（R2.1）、R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（均未真机验证）；游戏启动、表面/GL 上下文与输入注入仍未接通，本版仍不能进游戏；须真机侧载后执行「JNI 字节码自检」「JLI 最小主类自检」与「图形桥自检」验证 GetVersion、JNI_CreateJavaVM、JLI_Launch、7 库 dlopen 与 EGL 初始化。"
        ))
    }

    /// 同步执行真实 JNI 自检（通过专有串行后台队列；供非 UI 调用方与设计契约兼容）。
    func runSelfCheck(request: JniLaunchRequest) -> JniLaunchResult {
        return workQueue.sync {
            return executeSelfCheck(request)
        }
    }

    /// 异步执行真实 JNI 自检，结果在主队列回传，绝不阻塞 SwiftUI 主线程。
    func runSelfCheck(request: JniLaunchRequest, completion: @escaping (JniLaunchResult) -> Void) {
        workQueue.async {
            let result = self.executeSelfCheck(request)
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    /// 部署校验：ABI 布局 + 关键 dylib 存在 + 可选归档字节数与 SHA-256 复验。
    private func verifyDeployment(_ request: JniLaunchRequest) -> Result<Void, JniLaunchError> {
        if let diagnostics = JniAbi.layoutDiagnostics() {
            return .failure(.invalidAbiLayout(diagnostics))
        }
        let plan = request.deploymentPlan
        let missing = plan.keyDylibURLs.filter {
            !FileManager.default.fileExists(atPath: $0.path)
        }.map { $0.path }
        if !missing.isEmpty {
            return .failure(.jreNotDeployed(missing))
        }
        if request.verifyArchiveSHA256
            && FileManager.default.fileExists(atPath: plan.archiveURL.path) {
            guard let asset = JreAssetCatalog.asset(withIdentifier: plan.assetIdentifier) else {
                return .failure(.archiveVerificationFailed("清单中找不到资产 \(plan.assetIdentifier)"))
            }
            do {
                let data = try Data(contentsOf: plan.archiveURL)
                let verification = JreAssetCatalog.verify(data: data, matches: asset)
                guard verification.isMatch else {
                    return .failure(.archiveVerificationFailed(verification.reason))
                }
            } catch {
                return .failure(.archiveVerificationFailed("读取归档失败：\(error.localizedDescription)"))
            }
        }
        return .success(())
    }

    /// 将参数逐条 `strdup` 为 `JniVMOption`；任何失败路径立即释放已分配内存。
    private func assembleInitArgs(_ arguments: [String]) -> Result<[JniVMOption], JniLaunchError> {
        var options: [JniVMOption] = []
        options.reserveCapacity(arguments.count)
        for argument in arguments {
            guard !argument.isEmpty, !argument.contains("\0") else {
                releaseOptions(options)
                return .failure(.invalidAbiLayout("JVM 参数为空或含内嵌 NUL，拒绝传入 JNI_CreateJavaVM"))
            }
            guard let cString = argument.withCString({ strdup($0) }) else {
                releaseOptions(options)
                return .failure(.invalidAbiLayout("strdup 失败，无法为 JVM 参数分配 C 字符串"))
            }
            options.append(JniVMOption(optionString: cString, extraInfo: nil))
        }
        return .success(options)
    }

    private func releaseOptions(_ options: [JniVMOption]) {
        for option in options {
            if let cString = option.optionString {
                free(cString)
            }
        }
    }

    /// 主执行链路；任何一步失败均返回明确 `.failure(JniLaunchError)`。
    private func executeSelfCheck(_ request: JniLaunchRequest) -> JniLaunchResult {
        let builder = ResultBuilder()
        builder.argumentCount = request.jvmArguments.count
        let plan = request.deploymentPlan
        let libjvmURL = plan.keyDylibURLs.first
            ?? plan.extractedRoot.appendingPathComponent("lib/server/libjvm.dylib")
        builder.dlopenTargetPath = libjvmURL.path

        switch verifyDeployment(request) {
        case .failure(let error):
            builder.trace.append(JniLaunchTraceStep(stage: "部署校验", succeeded: false, detail: error.reason))
            return builder.fail(error)
        case .success:
            builder.trace.append(JniLaunchTraceStep(stage: "部署校验", succeeded: true, detail: "ABI 布局与关键 dylib 均通过"))
        }

        switch request.mode {
        case .bootstrapVersionAndHello:
            break
        case .customMainClass(let className, let classpath):
            return builder.fail(.customClassRequiresDevice(
                "主类 \(className)（classpath=\(classpath)）需真机提供已编译 class；本版仅随包附带 fclce.Bootstrap 自检主类，仍不能进游戏"
            ))
        }

        if JvmProcessGate.shared.isReserved {
            builder.trace.append(JniLaunchTraceStep(
                stage: "单 JVM 门闩",
                succeeded: false,
                detail: "本进程已尝试过创建 JVM（JNI/JLI 共享门闩，单进程仅支持一个 JVM）"
            ))
            return builder.fail(.multipleVMNotSupported)
        }

        let opened = JniSymbolTable.open(libjvmPath: libjvmURL.path)
        switch opened {
        case .failure(let error):
            builder.trace.append(JniLaunchTraceStep(stage: "dlopen / dlsym", succeeded: false, detail: error.reason))
            return builder.fail(error)
        case .success(let table):
            builder.jniSymbolResolved = true
            builder.trace.append(JniLaunchTraceStep(
                stage: "dlopen / dlsym",
                succeeded: true,
                detail: "已解析 \(JniAbi.createJavaVMSymbol)（RTLD_NOW | RTLD_LOCAL）"
            ))

            let assembled = assembleInitArgs(request.jvmArguments)
            switch assembled {
            case .failure(let error):
                table.closeWithoutVM()
                return builder.fail(error)
            case .success(let options):
                let optionBuffer = UnsafeMutablePointer<JniVMOption>.allocate(capacity: max(options.count, 1))
                defer {
                    optionBuffer.deallocate()
                    releaseOptions(options)
                }
                for (index, option) in options.enumerated() {
                    optionBuffer[index] = option
                }

                // 真正调用 JNI_CreateJavaVM 前原子占位（与 JLI 链路共享进程级门闩，失败后不重置）。
                guard JvmProcessGate.shared.tryReserveVM() else {
                    table.closeWithoutVM()
                    builder.trace.append(JniLaunchTraceStep(
                        stage: "单 JVM 门闩",
                        succeeded: false,
                        detail: "门闩已被占用（并发/重复创建），单进程仅支持一个 JVM"
                    ))
                    return builder.fail(.multipleVMNotSupported)
                }

                let status = table.createVM(options: optionBuffer, count: Int32(options.count))
                guard status == JniAbi.jniOK, table.vmCreated else {
                    table.closeWithoutVM()
                    builder.trace.append(JniLaunchTraceStep(
                        stage: "JNI_CreateJavaVM",
                        succeeded: false,
                        detail: JniAbi.describe(code: status)
                    ))
                    return builder.fail(.createVMFailed(status == JniAbi.jniOK ? JniAbi.jniErr : status))
                }
                builder.trace.append(JniLaunchTraceStep(
                    stage: "JNI_CreateJavaVM",
                    succeeded: true,
                    detail: "\(JniAbi.describe(code: status))；ignoreUnrecognized=JNI_FALSE，参数数 \(options.count)"
                ))

                let version = table.getVersion()
                guard version == JniAbi.jniVersion1_8 else {
                    let actual = version.map { String(format: "0x%08x", $0) } ?? "nil"
                    builder.trace.append(JniLaunchTraceStep(
                        stage: "GetVersion ABI 自证门控",
                        succeeded: false,
                        detail: "返回 \(actual)，预期 0x00010008"
                    ))
                    cleanup(table: table, builder: builder)
                    return builder.fail(.invalidAbiLayout("GetVersion()=\(actual)，预期 0x00010008（4 个 reserved 槽，GetVersion=4）"))
                }
                builder.trace.append(JniLaunchTraceStep(
                    stage: "GetVersion ABI 自证门控",
                    succeeded: true,
                    detail: "0x00010008（JNI_VERSION_1_8）"
                ))

                let probe = executeBootstrapProbe(table: table, message: request.helloMessage)
                switch probe {
                case .failure(let error):
                    cleanup(table: table, builder: builder)
                    return builder.fail(error)
                case .success(let output):
                    builder.trace.append(JniLaunchTraceStep(
                        stage: "最小 Java 字节码自检",
                        succeeded: true,
                        detail: "java.version=\(output.javaVersion)；System.out.println 无待决异常"
                    ))
                    cleanup(table: table, builder: builder)
                    return builder.succeed(javaVersion: output.javaVersion, helloOutput: output.helloOutput)
                }
            }
        }
    }

    /// 仅依赖 JDK 引导类的最小字节码自检：System.getProperty("java.version") 与 System.out.println(message)。
    private func executeBootstrapProbe(
        table: JniSymbolTable,
        message: String
    ) -> Result<ProbeOutput, JniLaunchError> {
        var systemClass: UnsafeMutableRawPointer? = nil
        var versionKeyString: UnsafeMutableRawPointer? = nil
        var versionValueString: UnsafeMutableRawPointer? = nil
        var versionChars: UnsafePointer<CChar>? = nil
        var printStream: UnsafeMutableRawPointer? = nil
        var printStreamClass: UnsafeMutableRawPointer? = nil
        var messageString: UnsafeMutableRawPointer? = nil

        defer {
            if let value = versionValueString, let chars = versionChars {
                table.releaseStringUTFChars(str: value, chars: chars)
            }
            table.deleteLocalRef(messageString)
            table.deleteLocalRef(printStream)
            table.deleteLocalRef(printStreamClass)
            table.deleteLocalRef(versionValueString)
            table.deleteLocalRef(versionKeyString)
            table.deleteLocalRef(systemClass)
        }

        func mappedFailure(_ fallback: JniLaunchError, _ detail: String) -> JniLaunchError {
            if table.hasPendingException() {
                table.clearException()
                return .jniException("\(detail)；待决异常已清理")
            }
            return fallback
        }

        systemClass = table.findClass(name: "java/lang/System")
        guard let systemClass = systemClass else {
            return .failure(mappedFailure(
                .findClassFailed("java/lang/System"),
                "FindClass(java/lang/System) 返回空"
            ))
        }

        let getPropertyMethod = table.getStaticMethodID(
            cls: systemClass,
            name: "getProperty",
            signature: "(Ljava/lang/String;)Ljava/lang/String;"
        )
        guard let getPropertyMethod = getPropertyMethod else {
            return .failure(mappedFailure(
                .methodOrFieldNotFound("java.lang.System.getProperty(String)"),
                "GetStaticMethodID(System.getProperty) 返回空"
            ))
        }

        versionKeyString = table.newStringUTF(text: "java.version")
        guard let versionKeyString = versionKeyString else {
            return .failure(mappedFailure(
                .jniException("NewStringUTF(\"java.version\") 返回空"),
                "NewStringUTF 失败"
            ))
        }

        versionValueString = table.callStaticObjectMethodA(
            cls: systemClass,
            mid: getPropertyMethod,
            args: [jvalueBits(from: versionKeyString)]
        )
        guard let versionValueString = versionValueString else {
            return .failure(mappedFailure(
                .jniException("System.getProperty(\"java.version\") 返回空"),
                "CallStaticObjectMethodA 失败"
            ))
        }

        versionChars = table.getStringUTFChars(str: versionValueString)
        guard let versionChars = versionChars else {
            return .failure(mappedFailure(
                .jniException("GetStringUTFChars(java.version 返回值) 返回空"),
                "GetStringUTFChars 失败"
            ))
        }
        let javaVersion = String(cString: versionChars)

        let outField = table.getStaticFieldID(
            cls: systemClass,
            name: "out",
            signature: "Ljava/io/PrintStream;"
        )
        guard let outField = outField else {
            return .failure(mappedFailure(
                .methodOrFieldNotFound("java.lang.System.out"),
                "GetStaticFieldID(System.out) 返回空"
            ))
        }

        printStream = table.getStaticObjectField(cls: systemClass, field: outField)
        guard let printStream = printStream else {
            return .failure(mappedFailure(
                .methodOrFieldNotFound("java.lang.System.out 实例"),
                "GetStaticObjectField(System.out) 返回空"
            ))
        }

        printStreamClass = table.findClass(name: "java/io/PrintStream")
        guard let printStreamClass = printStreamClass else {
            return .failure(mappedFailure(
                .findClassFailed("java/io/PrintStream"),
                "FindClass(java/io/PrintStream) 返回空"
            ))
        }

        let printlnMethod = table.getMethodID(
            cls: printStreamClass,
            name: "println",
            signature: "(Ljava/lang/String;)V"
        )
        guard let printlnMethod = printlnMethod else {
            return .failure(mappedFailure(
                .methodOrFieldNotFound("java.io.PrintStream.println(String)"),
                "GetMethodID(PrintStream.println) 返回空"
            ))
        }

        messageString = table.newStringUTF(text: message)
        guard let messageString = messageString else {
            return .failure(mappedFailure(
                .jniException("NewStringUTF(helloMessage) 返回空"),
                "NewStringUTF 失败"
            ))
        }

        table.callVoidMethodA(
            obj: printStream,
            mid: printlnMethod,
            args: [jvalueBits(from: messageString)]
        )
        if table.hasPendingException() {
            table.clearException()
            return .failure(.jniException("System.out.println 触发待决 Java 异常，已清理"))
        }

        return .success(ProbeOutput(javaVersion: javaVersion, helloOutput: message))
    }

    /// 清理：调用 DestroyJavaVM 记录返回码；VM 已创建时不强行 dlclose，未创建时才安全 dlclose。
    private func cleanup(table: JniSymbolTable, builder: ResultBuilder) {
        if table.vmCreated {
            let code = table.destroyJavaVM()
            if code == JniAbi.jniOK {
                builder.trace.append(JniLaunchTraceStep(
                    stage: "DestroyJavaVM",
                    succeeded: true,
                    detail: "JNI_OK；按 JNI 规范不强行 dlclose 含活跃线程的 dylib"
                ))
            } else {
                let detail = JniLaunchError.destroyVMFailed(code).reason
                builder.trace.append(JniLaunchTraceStep(stage: "DestroyJavaVM", succeeded: false, detail: detail))
                Logging.error("JNI DestroyJavaVM 返回非 JNI_OK：\(detail)")
            }
        } else {
            table.closeWithoutVM()
            builder.trace.append(JniLaunchTraceStep(
                stage: "dlclose",
                succeeded: true,
                detail: "从未成功创建 VM，安全卸载 libjvm.dylib"
            ))
        }
    }

    /// `jobject` → LP64 `jvalue`（8 字节联合）。
    private func jvalueBits(from reference: UnsafeMutableRawPointer?) -> UInt64 {
        return UInt64(UInt(bitPattern: reference))
    }
}

// MARK: - 结果累加器（保证所有路径的 trace / 结论一致）

private final class ResultBuilder {
    var outcome: JniLaunchOutcome = .failed
    var javaVersion: String? = nil
    var helloOutput: String? = nil
    var dlopenTargetPath: String? = nil
    var jniSymbolResolved: Bool = false
    var argumentCount: Int = 0
    var trace: [JniLaunchTraceStep] = []
    var error: JniLaunchError? = .deviceVerificationRequired("尚未开始")
    var verifiedAt: Date? = nil

    @discardableResult
    func fail(_ error: JniLaunchError) -> JniLaunchResult {
        self.outcome = .failed
        self.error = error
        self.verifiedAt = nil
        trace.append(JniLaunchTraceStep(stage: "结论", succeeded: false, detail: error.reason))
        return build()
    }

    @discardableResult
    func succeed(javaVersion: String, helloOutput: String) -> JniLaunchResult {
        self.outcome = .succeeded
        self.error = nil
        self.javaVersion = javaVersion
        self.helloOutput = helloOutput
        self.verifiedAt = Date()
        trace.append(JniLaunchTraceStep(
            stage: "结论",
            succeeded: true,
            detail: "真机已真实执行 Java 字节码且无待决异常"
        ))
        return build()
    }

    func build() -> JniLaunchResult {
        return JniLaunchResult(
            outcome: outcome,
            javaVersion: javaVersion,
            helloOutput: helloOutput,
            dlopenTargetPath: dlopenTargetPath,
            jniSymbolResolved: jniSymbolResolved,
            argumentCount: argumentCount,
            iosDebuggerPreconditions: JniAbi.iosDebuggerPreconditions,
            trace: trace,
            error: error,
            verifiedAt: verifiedAt
        )
    }
}
