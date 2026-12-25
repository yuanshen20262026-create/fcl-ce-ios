# FCL-CE iOS 运行时层 M3 本体设计（真实 JNI ABI 桥接 + JNI 拉起 JVM 执行最小 Java 字节码）

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（M3 本体纯原创代码实现设计） |
| 日期 | 2026-12-25 |
| 作者 | 高见远（Gao）· 架构师 |
| 项目 | FCL-CE iOS 版（`/workspace/FCL-iOS`），Swift + SwiftUI，最低 iOS 15，Swift 5.9 |
| 定位 | T03 路线（`docs/ios-runtime-t03-plan.md`）§6 M3 与 §7 V4/V5 的代码设计；延续 M2（`docs/ios-runtime-m2-design.md`）分层、错误模型与「禁止静默成功」不变量，把运行时从「JRE 资产清单 + JVM 参数确定性拼装」推进到「**具备真实 JNI 拉起 JVM 的代码链路**」 |
| 范围约束 | 仅设计，不改任何现有 Swift 源码；不引入任何第三方头文件或未验证二进制；不随包塞 44MB JRE；不改 `project.yml` / workflow / 版本号；不提交 git；云端编译由 QA 阶段负责 |
| 上游依据 | `docs/ios-runtime-t03-plan.md`（M3 行、§2.1 B3/B4、§7 V4/V5、§8/§9）、`docs/ios-runtime-m2-design.md`、`Runtime/RuntimeBridge.swift`、`Runtime/RuntimeCapability.swift`、`Runtime/JreAssetCatalog.swift`、`Runtime/JitManager.swift`、`Runtime/MetalSurface.swift`、`Runtime/InputBridge.swift`、`Core/Services/LaunchService.swift`、`Features/Settings/RuntimeSelfCheckView.swift`、`Runtime/Vendor/README.md`、`Runtime/Vendor/JRE/*`、`Core/Models/FclError.swift`、`Core/Utils/Logging.swift`、`Core/Utils/Paths.swift`、`project.yml` |
| ABI 事实核实 | JNI 1.8 规范（Oracle Invocation API / JNI Functions 文档、OpenJDK `jni.h`）与 OpenJDK iOS 官方页（Known Issues #1 / JDK-8165063），逐条见 §1.2、§5.1 |
| 许可与署名 | GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创，不读取或拷贝 FCL Android / Pojav / Amethyst 源码 |

> **一句话边界（先读）**：本设计交付的是**纯原创、可在 iOS 15 / Swift 5.9 下云端编译验证的真实 JNI 1.8 ABI 代码链路**——按 JNI 规范独立声明 `JavaVMOption` / `JavaVMInitArgs` / `JNI_CreateJavaVM` 与函数表槽位，用 `dlopen`/`dlsym` 动态解析真机部署的 `libjvm.dylib`，调用 `JNI_CreateJavaVM` 后经 `FindClass`/`GetStaticMethodID`/`CallStaticVoidMethodA` 执行一段**仅依赖 JDK 引导类、无需外部 class 文件**的最小 Java 字节码自检（版本探测 + HelloWorld）。但 **`jvmIntegrated` 只有在真机真实执行过一次 Java 字节码且返回成功后才置 true**；纯探测/云端编译阶段恒为 false，`RuntimeBridge.start()` 仍如实返回 `.failure`、`isGameRuntimeReady()` 仍恒为 `false`，**绝不混淆「代码链路已实现」与「真机已执行字节码」，绝不宣称游戏可玩**。

---

## Part A：系统设计

### 1. 实现方案与框架选型

#### 1.1 技术难点与选型结论

| 难点 | 选型 | 理由 |
|---|---|---|
| iOS SDK 无 `jni.h`，且本轮**不改 `project.yml`**（不能加 `SWIFT_OBJC_BRIDGING_HEADER` 或 module map） | **纯 Swift 按 JNI 1.8 规范原创声明 C 兼容结构体与 `@convention(c)` 函数指针**，配合 `MemoryLayout.offset(of:)` / `size` 断言在运行时自检字段布局 | 只用 `import Darwin` 的 `dlopen`/`dlsym`/`dlclose` 等公开 API；无需任何 `.h` / bridging header / 第三方头文件，不触碰构建配置，云端编译风险最低；布局断言让任何 ABI 漂移**立即失败**而非静默错位 |
| `JNIEnv`/`JavaVM` 函数表槽位易错位导致真机崩溃 | 按官方 JNI 1.8 槽位表定义 `JniNativeSlot` / `JniInvokeSlot` 整数常量，先调 `GetVersion`（槽 4）校验返回值 `JNI_VERSION_1_8 = 0x00010008` 再使用其余槽位 | 「先校验版本再解引用函数表」是 ABI 自证门控；槽位号逐条附官方 LINKAGE 来源（§1.2），工程师一次性写对 |
| Swift `@convention(c)` **无法表达 C 变参函数**（`CallStaticVoidMethod(env, cls, mid, ...)`） | 统一只使用 **`...A` 非变参变体**（`CallStaticVoidMethodA` / `CallStaticObjectMethodA` / `CallVoidMethodA`），参数以 `const jvalue *` 数组传递；`jvalue` 在 LP64 下为 8 字节联合，Swift 以 `UInt64` 承载 | 彻底规避 arm64 AAPCS64 变参调用约定（x0–x7 固定参 + 栈变参）与 Swift 变参函数指针不可用问题；`...A` 变体是 JNI 规范一等公民，签名固定、可安全 `@convention(c)` |
| 最小 Java 字节码自检不随包塞 class、也不塞 44MB JRE | 自检只调用 **JDK 引导类**：`java/lang/System.getProperty("java.version")`（版本探测）与 `java/lang/System.out` → `java/io/PrintStream.println(String)`（HelloWorld）；由 `JreDeploymentPlan` 指向真机侧载后自行部署的 `libjvm.dylib` | 零外部 class 文件、零内置二进制；同时真实验证了 `FindClass` → `GetStaticMethodID`/`GetStaticFieldID` → `GetStringUTFChars`/`NewStringUTF` → `CallStatic*MethodA` 完整 JNI 调用链；自定义主类（未来 M4/M5）明确标注「需真机提供已编译类」 |
| dlopen 依赖链与符号解析失败 | `dlopen(path, RTLD_NOW \| RTLD_LOCAL)`；前置校验全部 `keyDylibURLs` 存在；`dlsym` 解析 `JNI_CreateJavaVM`（并用 `dlerror()` 取真实错误） | `RTLD_NOW` 立即解析全部依赖（缺 `libjava.dylib`/`libffi.8.dylib` 立即失败，不留到 `JNI_CreateJavaVM` 才崩）；`RTLD_LOCAL` 避免污染进程符号表；任何 `nil` handle/`nil` 符号均显式返回明确错误 |
| `DestroyJavaVM` 不支持真正卸载、`dlclose` 时机 | 先调函数表槽 3 `DestroyJavaVM` 记录返回码；**仅当 `JNI_CreateJavaVM` 从未成功创建 VM 时才安全 `dlclose`**；VM 已创建时按 JNI 规范「单进程不支持创建多个 VM」设置一次性门闩，不强行 `dlclose` 仍在运行 JVM 线程的 dylib | JNI 规范明确「Unloading of the VM is not supported」「Creation of multiple VMs in a single process is not supported」；避免卸载仍含活跃线程的 Mach-O 导致 SIGSEGV |
| 主线程与线程亲和 | `JvmLauncher` 在专有串行后台队列执行 `JNI_CreateJavaVM` 与字节码调用，结果回传主线程供 SwiftUI 展示；跨线程复用 `JavaVM` 需经 `AttachCurrentThread`(槽 4)/`GetEnv`(槽 6)/`DetachCurrentThread`(槽 5) | `JNIEnv *` 仅在创建它的线程有效（等价 GIL/线程亲和约束）；不阻塞 SwiftUI 主线程，不让 `DestroyJavaVM` 卡住 UI |
| 守住「禁止静默成功」与能力位语义 | 新增 `JniChainStatus` 区分「代码链路已实现但未真机验证」vs「真机已执行字节码」；`jvmIntegrated` 仅由真实成功结果驱动；`isGameRuntimeReady()` 追加 `gameplaySubsystemsReady`（M4/M5 门控，恒 false） | 满足本轮硬约束：能力位真实、启动仍失败、绝不因 M3 误报「可玩」 |

#### 1.2 JNI 1.8 ABI 权威声明（工程师一次性写对的核心）

> 以下全部按 Oracle《JNI Specification》Invocation API / Functions 与 OpenJDK JDK8 `jni.h` 核实；**arm64（LP64）下所有指针 8 字节、`jint`/`jsize` 4 字节、`jboolean` 1 字节**。

##### (1) 基础标量类型（Swift 侧别名）

| JNI C 类型 | Swift 类型 | 说明 |
|---|---|---|
| `jint` / `jsize` | `Int32` | 4 字节 |
| `jboolean` | `UInt8` | `JNI_TRUE = 1`、`JNI_FALSE = 0` |
| `jobject` / `jclass` / `jstring` / `jthrowable` / `jmethodID` / `jfieldID` | `UnsafeMutableRawPointer?` | 不透明句柄，均为 8 字节指针 |
| `jvalue` | `UInt64` | LP64 下 8 字节联合，传对象引用用 `UInt64(bitPattern: Int(bitPattern: ptr))` |
| `JNIEnv` | `UnsafeMutableRawPointer?` | 指向 `JNINativeInterface_` 函数表 |
| `JNIEnv *`（JNI 函数第一参数） | `UnsafeMutablePointer<UnsafeMutableRawPointer?>` | **指向「函数表指针」的指针**；不能把表指针直接当第一参数 |
| `JavaVM` | `UnsafeMutableRawPointer?` | 指向 `JNIInvokeInterface_` 函数表 |
| `JavaVM *`（JavaVM 函数第一参数） | `UnsafeMutablePointer<UnsafeMutableRawPointer?>` | 同上，指向「函数表指针」的指针 |

**关键约定（最容易写错处）**：`JNI_CreateJavaVM` 通过 `void **p_env` 写回的是 `JNIEnv` 值（即 `JNINativeInterface_` 表指针，存入 `envTablePtr`）；调用任意 `JNIEnv` 函数时，**第一参数必须传 `&envTablePtr`（`JNIEnv *`），而函数指针本身从 `envTablePtr` 指向的表中按槽位读取**，即等价于 C 的 `(*env)->FindClass(env, name)`。`JavaVM` 同理（第一参数传 `&vmTablePtr`，函数指针从 `vmTablePtr` 表中读取）。

##### (2) `JavaVMOption` 与 `JavaVMInitArgs`（字段顺序与对齐）

```c
typedef struct JavaVMOption {
    char *optionString;   /* offset 0, 8 bytes */
    void *extraInfo;      /* offset 8, 8 bytes */
} JavaVMOption;           /* size=16, stride=16, alignment=8 (arm64) */

typedef struct JavaVMInitArgs {
    jint version;               /* offset 0,  4 bytes */
    jint nOptions;              /* offset 4,  4 bytes */
    JavaVMOption *options;      /* offset 8,  8 bytes */
    jboolean ignoreUnrecognized;/* offset 16, 1 byte  + 7 trailing pad */
} JavaVMInitArgs;               /* size=24, stride=24, alignment=8 (arm64) */
```

Swift 原创声明（只用 C 原语字段，并在运行时以 `MemoryLayout` 断言锁死布局）：

```swift
struct JniVMOption {
    var optionString: UnsafeMutablePointer<CChar>?   // offset 0
    var extraInfo: UnsafeMutableRawPointer?          // offset 8
}
struct JniVMInitArgs {
    var version: Int32                               // offset 0  = JNI_VERSION_1_8
    var nOptions: Int32                              // offset 4
    var options: UnsafeMutablePointer<JniVMOption>?  // offset 8
    var ignoreUnrecognized: UInt8                    // offset 16 = JNI_FALSE(0)
}
```

初始化/调用前必须断言（任一不符即返回 `.invalidAbiLayout`，禁止继续）：

- `MemoryLayout<JniVMOption>.size == 16`、`stride == 16`、`alignment == 8`、`offset(of: \.optionString) == 0`、`offset(of: \.extraInfo) == 8`
- `MemoryLayout<JniVMInitArgs>.size == 24`、`stride == 24`、`alignment == 8`、`offset(of: \.version) == 0`、`offset(of: \.nOptions) == 4`、`offset(of: \.options) == 8`、`offset(of: \.ignoreUnrecognized) == 16`

##### (3) `JNI_CreateJavaVM` 函数指针签名

```c
jint JNICALL JNI_CreateJavaVM(JavaVM **p_vm, void **p_env, void *vm_args);
```

```swift
typealias JniCreateJavaVM = @convention(c) (
    UnsafeMutablePointer<UnsafeMutableRawPointer?>?,  // JavaVM **p_vm
    UnsafeMutablePointer<UnsafeMutableRawPointer?>?,  // void **p_env（写回 JNIEnv）
    UnsafeMutableRawPointer?                          // void *vm_args（指向 JniVMInitArgs）
) -> Int32                                            // jint: JNI_OK(0) / 负错误码
```

`dlsym` 拿到 `UnsafeMutableRawPointer?` 后以 `unsafeBitCast(symbol, to: JniCreateJavaVM.self)` 转换；`JNICALL` 在 iOS arm64 为空修饰，与 Swift `@convention(c)` 默认 C 调用约定一致。

##### (4) 常量

| 常量 | 值 | 用途 |
|---|---|---|
| `JNI_VERSION_1_8` | `0x00010008` (`Int32`) | `JavaVMInitArgs.version` 与 `GetVersion` 校验 |
| `JNI_TRUE` / `JNI_FALSE` | `1` / `0` (`UInt8`) | `ignoreUnrecognized` 设为 `JNI_FALSE`，任何不认识的参数**立即失败**，禁止静默吞掉 |
| `JNI_OK` | `0` | `JNI_CreateJavaVM` / `DestroyJavaVM` 成功 |
| `JNI_ERR` / `JNI_EDETACHED` / `JNI_EVERSION` / `JNI_ENOMEM` / `JNI_EEXIST` / `JNI_EINVAL` | `-1` / `-2` / `-3` / `-4` / `-5` / `-6` | 错误码可读化 |

##### (5) `JNINativeInterface_`（`JNIEnv`）函数表槽位

> **4 个 `reserved` 槽（0–3）**，故 `GetVersion` 为 **Index 4**（官方 JNI 规范 LINKAGE 原文）。每个槽占 8 字节，槽 `i` 的字节偏移 = `i * 8`。

| 槽位 | 函数 | 签名（C 简写） | 本设计用途 |
|---:|---|---|---|
| 4 | `GetVersion` | `jint (*)(JNIEnv *)` | **ABI 自证门控**，校验 `0x00010008` |
| 6 | `FindClass` | `jclass (*)(JNIEnv *, const char *)` | 查找 `java/lang/System`、`java/io/PrintStream` |
| 15 | `ExceptionOccurred` | `jthrowable (*)(JNIEnv *)` | 捕获待决 Java 异常 |
| 16 | `ExceptionDescribe` | `void (*)(JNIEnv *)` | 异常栈打印到 stderr（可选） |
| 17 | `ExceptionClear` | `void (*)(JNIEnv *)` | 清理待决异常后安全返回 |
| 23 | `DeleteLocalRef` | `void (*)(JNIEnv *, jobject)` | 释放局部引用（`jclass`/`jstring`/`jobject`） |
| 33 | `GetMethodID` | `jmethodID (*)(JNIEnv *, jclass, const char *, const char *)` | 取 `PrintStream.println(String)` |
| 63 | `CallVoidMethodA` | `void (*)(JNIEnv *, jobject, jmethodID, const jvalue *)` | 执行 `println` |
| 113 | `GetStaticMethodID` | `jmethodID (*)(JNIEnv *, jclass, const char *, const char *)` | 取 `System.getProperty(String)` |
| 116 | `CallStaticObjectMethodA` | `jobject (*)(JNIEnv *, jclass, jmethodID, const jvalue *)` | 执行 `getProperty` |
| 143 | `CallStaticVoidMethodA` | `void (*)(JNIEnv *, jclass, jmethodID, const jvalue *)` | 执行无参静态 `void` 自检/预留主类入口 |
| 144 | `GetStaticFieldID` | `jfieldID (*)(JNIEnv *, jclass, const char *, const char *)` | 取 `System.out` |
| 145 | `GetStaticObjectField` | `jobject (*)(JNIEnv *, jclass, jfieldID)` | 取 `PrintStream` 实例 |
| 167 | `NewStringUTF` | `jstring (*)(JNIEnv *, const char *)` | 构造 Java `String` 参数 |
| 169 | `GetStringUTFChars` | `const char *(*)(JNIEnv *, jstring, jboolean *)` | 读回 `java.version` |
| 170 | `ReleaseStringUTFChars` | `void (*)(JNIEnv *, jstring, const char *)` | 释放 UTF 缓冲 |

> 常见误区：部分旧资料/绑定库写「3 个 reserved、GetVersion=Index 3」，那是旧版/非 JDK 布局；**本项目目标 JRE 为 OpenJDK 8 派生，务必按 4 个 reserved、`GetVersion=4` 实现**，并以 `GetVersion()` 返回值做运行时校验。

##### (6) `JNIInvokeInterface_`（`JavaVM`）函数表槽位

> **3 个 `reserved` 槽（0–2）**。

| 槽位 | 函数 | 签名（C 简写） | 本设计用途 |
|---:|---|---|---|
| 3 | `DestroyJavaVM` | `jint (*)(JavaVM *)` | 清理（记录返回码，不强求卸载成功） |
| 4 | `AttachCurrentThread` | `jint (*)(JavaVM *, void **, void *)` | 预留：跨线程获取 `JNIEnv` |
| 5 | `DetachCurrentThread` | `jint (*)(JavaVM *)` | 预留：跨线程解绑 |
| 6 | `GetEnv` | `jint (*)(JavaVM *, void **, jint)` | 预留：查询当前线程 `JNIEnv` |
| 7 | `AttachCurrentThreadAsDaemon` | `jint (*)(JavaVM *, void **, void *)` | 预留 |

##### (7) 关于 `process handle -s false` 的事实更正（重要）

T03 V5 与任务描述提到的 `process handle -s false` **并非 JVM 启动参数，而是一条 LLDB 调试器命令**（完整形式 `process handle -s false SIGSEGV` / `process handle -s false SIGBUS`；来源：OpenJDK iOS 官方页 Known Issues #1 与 JDK-8165063）。其作用是让调试器把 HotSpot 主动触发/使用的 SIGSEGV/SIGBUS **透传给 JVM 自己的信号处理器**，而不是被调试器拦截误判崩溃。

因此本设计**绝不把 `"process handle -s false"` 塞进 `JavaVMInitArgs.options`**（那会被 JVM 判为无法识别选项，在 `ignoreUnrecognized=JNI_FALSE` 下直接导致 `JNI_ERR`，或设 `TRUE` 时被静默忽略，反而制造假象）。正确做法：

- `JniAbi.iosDebuggerPreconditions` 以常量数组保存这两条 LLDB 命令，作为**真机调试前置条件**在自检页与 `JniLaunchResult` 诊断字段中如实展示；
- `JavaVMInitArgs` 只放真正的 JVM 选项：来自 `LaunchService.assembleJvmArguments` 的参数 + 自检所需 `-Djava.class.path`（如真机提供）、`-Djava.library.path` 等；`ignoreUnrecognized = JNI_FALSE` 保证任何选项错误**显式失败**。

#### 1.3 dlopen 策略与调用链

1. **部署校验**（不下载、不解压）：`JreAssetCatalog.deploymentPlan(for:)` 得到 `extractedRoot` 与 `keyDylibURLs`；`FileManager.default.fileExists(atPath:)` 逐一校验 `lib/server/libjvm.dylib`、`lib/jli/libjli.dylib`、`lib/libjava.dylib`、`lib/server/libffi.8.dylib`；若 `archiveURL` 存在，可选用 `JreAssetCatalog.verify(data:matches:)` 复验字节数与 SHA-256；任一缺失/校验失败 → 明确 `.jreNotDeployed` / `.archiveVerificationFailed`。
2. **加载**：`dlopen(libjvmURL.path, RTLD_NOW | RTLD_LOCAL)`；失败用 `dlerror()` 取 C 字符串记录真实原因 → `.dlopenFailed`。
3. **符号解析**：`dlsym(handle, "JNI_CreateJavaVM")`；`nil` → `.symbolNotFound` 并 `dlclose`。
4. **组装 `JniVMInitArgs`**：运行 `MemoryLayout` 断言；`version = JNI_VERSION_1_8`、`ignoreUnrecognized = JNI_FALSE`；把入参 `jvmArguments` 逐条以 `strdup` 转成 `char *` 写入 `JniVMOption` 数组（用 `defer` 逐个 `free` 与 `free(options)`，无内存泄漏）。
5. **创建 VM**：`createVM(&vmTablePtr, &envTablePtr, &initArgs)`；`status != JNI_OK` 或表指针为 `nil` → `.createVMFailed(code)` 并 `dlclose`；成功则置 `vmCreated = true`（一次性门闩）。
6. **ABI 门控**：从 `envTablePtr` 槽 4 读 `GetVersion`，校验 `== 0x00010008`，否则 `.invalidAbiLayout` 并走清理。
7. **执行最小 Java 字节码自检**（见 §4 时序图）：`FindClass` → `GetStaticMethodID`/`GetStaticFieldID` → `NewStringUTF` + `CallStaticObjectMethodA` / `CallVoidMethodA` → 捕获 `java.version` 与 `println`；每步检查返回句柄非空并检查 `ExceptionOccurred`，有异常则 `ExceptionClear` 并返回 `.jniException`；`defer` 释放全部局部引用（槽 23）与 UTF 缓冲（槽 170）。
8. **清理**：调用槽 3 `DestroyJavaVM(&vmTablePtr)` 记录返回码；**仅当 `vmCreated == false` 时才 `dlclose`**（VM 已创建时不强行卸载仍含活跃线程的 dylib），并记结构化日志。

#### 1.4 错误处理模型（禁止静默成功）

- `JniLaunchError: LocalizedError, Equatable` 枚举覆盖全部分支：`.jreNotDeployed(missing:)`、`.archiveVerificationFailed(reason:)`、`.dlopenFailed(path:detail:)`、`.symbolNotFound(symbol:)`、`.invalidAbiLayout(detail:)`、`.createVMFailed(code:)`、`.findClassFailed(name:)`、`.methodOrFieldNotFound(detail:)`、`.jniException(detail:)`、`.destroyVMFailed(code:)`、`.multipleVMNotSupported`、`.customClassRequiresDevice(String)`。
- `JniLaunchResult` 为**值语义结果**，含 `outcome`（成功/失败）、`javaVersion`、`helloOutput`、`trace`（每步成败与耗时）、`error`、`dlopenTargetPath`、`jniSymbolResolved`、`argumentCount`、`iosDebuggerPreconditions`、`verifiedAt`。
- **只有 `JNI_CreateJavaVM == JNI_OK` 且版本探测与方法调用全部无异常返回，才允许 `outcome == .succeeded`**；任何一步失败都返回 `.failure(JniLaunchError)`，绝不伪造「已启动」。
- `RuntimeBridge` 边界把 `JniLaunchError` 映射为 `FclError.make("JNI_LAUNCH_FAILED", ...)` 等明确错误码；`start()` 的错误码 `RUNTIME_NOT_INTEGRATED` 保持不变以兼容现有调用方（自检页 `verifyStart()` 仍断言其必失败）。

#### 1.5 逐文件改动与理由（最小改动）

| 文件 | 改动 | 为什么这样改 |
|---|---|---|
| `Runtime/JniAbi.swift` | **新增** | 纯原创 JNI 1.8 ABI 声明、常量、函数表槽位、布局断言、`dlopen`/`dlsym` 符号解析封装；本轮「基础设施」核心，零第三方头文件、零构建配置改动 |
| `Runtime/JvmLauncher.swift` | **新增** | `JniLaunchRequest` / `JniSelfCheckMode` / `JniLaunchResult` / `JniLaunchError` / `JvmLauncher`：编排部署校验→dlopen→JNI_CreateJavaVM→最小字节码→清理，所有失败路径显式返回 |
| `Runtime/RuntimeCapability.swift` | **修改** | 新增 `jniChainStatus: JniChainStatus`（明确区分「代码链路已实现但未真机验证」与「真机已执行字节码」）、`gameplaySubsystemsReady: Bool = false`（M4/M5 门控）；`jvmIntegrated` 语义收紧为「真机真实执行过一次 Java 字节码且成功」；`isGameRuntimeReady()` 追加 `gameplaySubsystemsReady` 保持恒 false；`summary()` 增补 JNI 状态 |
| `Runtime/RuntimeBridge.swift` | **修改** | 新增 `lastVerifiedJniResult`、`probeJniChain()`（静态链路探测，不创建 JVM）、`runJniSelfCheck(request:)`（真实执行，成功才更新 `jvmIntegrated` 证据）；`buildSnapshot()` 聚合 JNI 证据；`start()` 仍 `.failure`、`status()` 仍 `.notIntegrated`；`RuntimeUnavailability.jvmNotIntegrated` 文案更新为 M3 诚实边界 |
| `Features/Settings/RuntimeSelfCheckView.swift` | **修改** | 新增「JNI / JVM 链路」卡片：展示 dlopen 目标路径、JNI 函数在位状态、参数数量、自检执行结果与诚实说明「代码链路已实现，须真机侧载 + 部署 JRE 后验证；本版仍不能进游戏」；**不提供假的「一键运行游戏」按钮** |
| `Runtime/README.md` | **修改** | 同步 M3 本体状态、ABI 事实、真机前置条件与诚实边界 |

> 不变文件：`Runtime/JreAssetCatalog.swift`、`Core/Services/LaunchService.swift`、`Runtime/JitManager.swift`、`Runtime/MetalSurface.swift`、`Runtime/GameSurfaceHostingView.swift`、`Runtime/InputBridge.swift`、`Runtime/KeycodeMap.swift`、`Runtime/RendererPolicy.swift`、`Runtime/Vendor/**`（本轮完全不动，不含任何二进制）、`project.yml`、`.github/workflows/**`、`Features/Settings/SettingsView.swift`、`Features/Launch/LaunchView.swift`。无新增第三方包、无新增配置文件。

---

### 2. 文件列表及相对路径

| 相对路径 | 状态 | 说明 |
|---|---|---|
| `Runtime/JniAbi.swift` | **新增** | JNI 1.8 ABI 类型/常量/槽位/布局断言/`dlopen`+`dlsym` 符号表解析 |
| `Runtime/JvmLauncher.swift` | **新增** | 启动请求、结果、错误模型与 `JvmLauncher` 完整调用链 |
| `Runtime/RuntimeCapability.swift` | 修改 | `JniChainStatus`、`gameplaySubsystemsReady`、`isGameRuntimeReady()` 门控 |
| `Runtime/RuntimeBridge.swift` | 修改 | `probeJniChain()` / `runJniSelfCheck()`、能力快照聚合、`start()` 仍失败 |
| `Features/Settings/RuntimeSelfCheckView.swift` | 修改 | 「JNI / JVM 链路」卡片 + 诚实说明 |
| `Runtime/README.md` | 修改 | 同步 M3 本体状态与诚实边界 |

---

### 3. 数据结构与接口（类图 Mermaid）

```mermaid
classDiagram
direction LR

%% ===== JNI ABI 层（新增，纯原创）=====
class JniAbi {
  <<utility>>
  +Int32 jniVersion1_8 = 0x00010008
  +UInt8 jniTrue = 1
  +UInt8 jniFalse = 0
  +Int32 jniOK = 0
  +String createJavaVMSymbol = "JNI_CreateJavaVM"
  +String[] iosDebuggerPreconditions
  +Bool validateStructLayout() Bool
  +JniCreateJavaVM? resolveCreateJavaVM(UnsafeMutableRawPointer) JniCreateJavaVM?
  +String? lastDlError() String?
}
class JniVMOption {
  +UnsafeMutablePointer~CChar~? optionString
  +UnsafeMutableRawPointer? extraInfo
}
class JniVMInitArgs {
  +Int32 version
  +Int32 nOptions
  +UnsafeMutablePointer~JniVMOption~? options
  +UInt8 ignoreUnrecognized
}
class JniCreateJavaVM {
  <<typealias>>
  +@convention(c)(JavaVM**, void**, void*) -> jint
}
class JniNativeSlot {
  <<enumeration>>
  +Int32 getVersion = 4
  +Int32 findClass = 6
  +Int32 exceptionOccurred = 15
  +Int32 exceptionDescribe = 16
  +Int32 exceptionClear = 17
  +Int32 deleteLocalRef = 23
  +Int32 getMethodID = 33
  +Int32 callVoidMethodA = 63
  +Int32 getStaticMethodID = 113
  +Int32 callStaticObjectMethodA = 116
  +Int32 callStaticVoidMethodA = 143
  +Int32 getStaticFieldID = 144
  +Int32 getStaticObjectField = 145
  +Int32 newStringUTF = 167
  +Int32 getStringUTFChars = 169
  +Int32 releaseStringUTFChars = 170
}
class JniInvokeSlot {
  <<enumeration>>
  +Int32 destroyJavaVM = 3
  +Int32 attachCurrentThread = 4
  +Int32 detachCurrentThread = 5
  +Int32 getEnv = 6
  +Int32 attachCurrentThreadAsDaemon = 7
}
class JniSymbolTable {
  -UnsafeMutableRawPointer handle
  -JniCreateJavaVM createJavaVM
  -UnsafeMutableRawPointer? envTablePtr
  -UnsafeMutableRawPointer? vmTablePtr
  -Bool vmCreated
  +static open(libjvmPath) Result~JniSymbolTable, JniLaunchError~
  +getVersion() Int32?
  +findClass(name) UnsafeMutableRawPointer?
  +getStaticMethodID(cls, name, sig) UnsafeMutableRawPointer?
  +getStaticFieldID(cls, name, sig) UnsafeMutableRawPointer?
  +getStaticObjectField(cls, field) UnsafeMutableRawPointer?
  +getMethodID(cls, name, sig) UnsafeMutableRawPointer?
  +newStringUTF(text) UnsafeMutableRawPointer?
  +callStaticObjectMethodA(cls, mid, args) UnsafeMutableRawPointer?
  +callStaticVoidMethodA(cls, mid, args) Void
  +callVoidMethodA(obj, mid, args) Void
  +getStringUTFChars(str) UnsafePointer~CChar~?
  +releaseStringUTFChars(str, chars) Void
  +hasPendingException() Bool
  +clearException() Void
  +deleteLocalRef(obj) Void
  +destroyJavaVM() Int32
  +closeWithoutVM() Void
  -slotFunction(slot) UnsafeMutableRawPointer?
}

%% ===== 启动结果 / 错误模型（新增）=====
class JniSelfCheckMode {
  <<enumeration>>
  +bootstrapVersionAndHello
  +customMainClass(className, classpath)
}
class JniLaunchRequest {
  +JreDeploymentPlan deploymentPlan
  +[String] jvmArguments
  +JniSelfCheckMode mode
  +String helloMessage
  +Bool verifyArchiveSHA256
}
class JniLaunchTraceStep {
  +String stage
  +Bool succeeded
  +String? detail
}
class JniLaunchResult {
  +JniLaunchOutcome outcome
  +String? javaVersion
  +String? helloOutput
  +String? dlopenTargetPath
  +Bool jniSymbolResolved
  +Int argumentCount
  +[String] iosDebuggerPreconditions
  +[JniLaunchTraceStep] trace
  +JniLaunchError? error
  +Date? verifiedAt
  +String summary() String
}
class JniLaunchOutcome {
  <<enumeration>>
  +succeeded
  +failed
}
class JniLaunchError {
  <<enumeration>>
  +jreNotDeployed([String])
  +archiveVerificationFailed(String)
  +dlopenFailed(String, String)
  +symbolNotFound(String)
  +invalidAbiLayout(String)
  +createVMFailed(Int32)
  +findClassFailed(String)
  +methodOrFieldNotFound(String)
  +jniException(String)
  +destroyVMFailed(Int32)
  +multipleVMNotSupported
  +customClassRequiresDevice(String)
  +String reason
}
class JvmLauncher {
  -Bool creationAttempted
  +static shared JvmLauncher
  +probeChain(plan, arguments) JniLaunchResult
  +runSelfCheck(request) JniLaunchResult
  -verifyDeployment(request) Result~Void, JniLaunchError~
  -assembleInitArgs(arguments) Result~[JniVMOption], JniLaunchError~
  -executeBootstrapProbe(table, message) Result~ProbeOutput, JniLaunchError~
  -cleanup(table) Void
}
class ProbeOutput {
  +String javaVersion
  +String helloOutput
}

%% ===== 能力模型（修改）=====
class JniChainStatus {
  <<enumeration>>
  +notImplemented
  +codeReadyUnverified
  +failedOnDevice(String)
  +verifiedOnDevice
}
class RuntimeCapability {
  +Bool jit
  +Bool graphics
  +Bool input
  +Bool relay
  +Bool jvmIntegrated
  +Bool gameplaySubsystemsReady = false
  +JniChainStatus jniChainStatus
  +String? jitDetail
  +String? graphicsDetail
  +String? inputDetail
  +String? jniDetail
  +Date? probedAt
  +static launcherOnly RuntimeCapability
  +isLauncherOnly() Bool
  +isGameRuntimeReady() Bool
  +summary() String
}

%% ===== 桥接层（修改）=====
class RuntimeUnavailability {
  <<enumeration>>
  +notIntegrated
  +jitUnavailable
  +graphicsUnsupported
  +inputBridgePending
  +jvmNotIntegrated
  +String reason
}
class RuntimeBridging {
  <<protocol>>
  +start(command, environment) async Result~Void, FclError~
  +stop() async
  +status() RuntimeStatus
  +capability() RuntimeCapability
}
class RuntimeBridge {
  +currentStatus RuntimeStatus
  +lastVerifiedJniResult JniLaunchResult?
  +start(command, environment) async Result~Void, FclError~
  +stop() async
  +status() RuntimeStatus
  +capability() RuntimeCapability
  +probeJniChain() JniLaunchResult
  +runJniSelfCheck(request) JniLaunchResult
  -buildSnapshot() RuntimeCapability
}

%% ===== 自检 UI（修改）=====
class RuntimeSelfCheckView {
  <<View>>
  -JniLaunchResult jniResult
  +reloadAll() Void
  +runJniChainProbe() Void
  -jniChainCard some View
}

%% ===== 关系 =====
JniAbi <.. JniVMOption : 布局断言引用
JniAbi <.. JniVMInitArgs : 布局断言引用
JniAbi <.. JniCreateJavaVM : dlsym 解析
JniAbi <.. JniNativeSlot : 槽位常量
JniAbi <.. JniInvokeSlot : 槽位常量
JniSymbolTable --> JniAbi : 常量与符号解析
JniSymbolTable --> JniNativeSlot : 读 Env 函数表
JniSymbolTable --> JniInvokeSlot : 读 VM 函数表

JvmLauncher ..> JniVMInitArgs : 组装
JvmLauncher ..> JniVMOption : 组装
JvmLauncher ..> JniSymbolTable : open / probe / cleanup
JvmLauncher ..> JniLaunchRequest : 输入
JvmLauncher ..> JniLaunchResult : 产出
JvmLauncher ..> JniLaunchError : 失败返回
JvmLauncher ..> ProbeOutput : 自检输出
JvmLaunchRequest *-- JreDeploymentPlan : 持有
JvmLaunchRequest *-- JniSelfCheckMode : 持有
JniLaunchResult *-- JniLaunchOutcome : 持有
JniLaunchResult *-- JniLaunchError : 可选
JniLaunchResult *-- JniLaunchTraceStep : 追踪数组

RuntimeBridging <|.. RuntimeBridge : 实现
RuntimeBridge *-- RuntimeCapability : 产出快照
RuntimeBridge ..> JvmLauncher : probeChain / runSelfCheck
RuntimeBridge ..> RuntimeUnavailability : 失败原因
RuntimeBridge ..> FclError : start() 返回失败
RuntimeCapability *-- JniChainStatus : 状态枚举
RuntimeBridge ..> JreAssetCatalog : deploymentPlan(for:)
RuntimeSelfCheckView --> RuntimeBridge : probeJniChain / runJniSelfCheck
RuntimeSelfCheckView --> JvmLauncher : 展示 JniLaunchResult
```

---

### 4. 程序调用流程（时序图 Mermaid）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant SC as RuntimeSelfCheckView
    participant RB as RuntimeBridge
    participant JL as JvmLauncher
    participant CAT as JreAssetCatalog
    participant FM as FileManager
    participant ABI as JniAbi / Darwin
    participant SYM as JniSymbolTable
    participant JVM as libjvm.dylib (JNI_CreateJavaVM)
    participant RC as RuntimeCapability
    participant LG as Logging

    %% 1) 链路静态探测（不创建 JVM，不宣称已验证）
    U->>SC: 打开运行时自检 / 点击「重新探测」
    SC->>RB: capability()
    RB->>RB: buildSnapshot()
    RB->>JL: probeChain(plan, arguments)
    JL->>CAT: deploymentPlan(for: defaultAsset)
    CAT-->>JL: JreDeploymentPlan (runtimeRoot / keyDylibURLs / archiveURL)
    JL->>ABI: validateStructLayout()
    ABI-->>JL: 布局断言通过 / .invalidAbiLayout
    JL->>FM: fileExists(atPath:) 逐项校验 keyDylibURLs
    FM-->>JL: 缺失清单 / 全部存在
    JL-->>RB: JniLaunchResult(outcome, dlopenTargetPath, jniSymbolResolved=false, argumentCount, iosDebuggerPreconditions)
    RB->>RC: 组装快照(jniChainStatus=.codeReadyUnverified, jvmIntegrated=false, gameplaySubsystemsReady=false)
    RC-->>RB: RuntimeCapability
    RB-->>SC: 能力快照（isGameRuntimeReady()==false）
    SC->>SC: 显示「代码链路已实现，须真机侧载 + 部署 JRE 后验证」

    %% 2) 真机侧载 + 部署 JRE 后的真实 JNI 自检
    U->>SC: 点击「执行 JNI 字节码自检（需已部署 JRE）」
    SC->>RB: runJniSelfCheck(request)
    RB->>JL: runSelfCheck(request)
    Note over JL: 专有串行后台队列执行；不阻塞主线程
    JL->>JL: verifyDeployment(request)
    opt verifyArchiveSHA256 == true 且 archiveURL 存在
        JL->>CAT: verify(data: archiveData, matches: asset)
        CAT-->>JL: JreAssetVerification(isMatch)
        alt 校验失败
            JL-->>RB: .failure(.archiveVerificationFailed)
        end
    end
    alt 关键 dylib 缺失
        JL-->>RB: .failure(.jreNotDeployed(missing))
        RB-->>SC: 展示缺失路径与侧载/部署引导
    else 关键 dylib 全部存在
        JL->>ABI: dlopen(lib/server/libjvm.dylib, RTLD_NOW|RTLD_LOCAL)
        alt dlopen 失败
            ABI->>ABI: dlerror()
            ABI-->>JL: nil + 真实错误串
            JL-->>RB: .failure(.dlopenFailed(path, detail))
        else dlopen 成功
            ABI-->>JL: handle
            JL->>ABI: dlsym(handle, "JNI_CreateJavaVM")
            alt 符号缺失
                ABI-->>JL: nil
                JL->>ABI: dlclose(handle)（未创建 VM，安全）
                JL-->>RB: .failure(.symbolNotFound)
            else 符号命中
                ABI-->>JL: JniCreateJavaVM 函数指针（jniSymbolResolved=true）
                JL->>JL: assembleInitArgs(arguments)：version=JNI_VERSION_1_8, ignoreUnrecognized=JNI_FALSE
                JL->>JVM: JNI_CreateJavaVM(&vmTablePtr, &envTablePtr, &initArgs)
                alt 返回非 JNI_OK 或表指针为空
                    JVM-->>JL: 负错误码
                    JL->>ABI: free(options/strdup) + dlclose(handle)
                    JL-->>RB: .failure(.createVMFailed(code))
                else JNI_OK
                    JVM-->>JL: vmTablePtr / envTablePtr（vmCreated=true）
                    JL->>SYM: JniSymbolTable.open / attach(vmTablePtr, envTablePtr)
                    JL->>SYM: getVersion()（槽 4）
                    SYM-->>JL: 0x00010008 / 其他
                    alt 版本不符
                        JL-->>RB: .failure(.invalidAbiLayout)
                    else 版本校验通过
                        %% 版本探测：System.getProperty("java.version")
                        JL->>SYM: findClass("java/lang/System")（槽 6）
                        SYM-->>JL: jclass / nil + ExceptionOccurred(槽15)
                        JL->>SYM: getStaticMethodID(cls, "getProperty", "(Ljava/lang/String;)Ljava/lang/String;")（槽 113）
                        SYM-->>JL: jmethodID
                        JL->>SYM: newStringUTF("java.version")（槽 167）
                        JL->>SYM: callStaticObjectMethodA(cls, mid, [jstring])（槽 116）
                        SYM-->>JL: jstring (javaVersion)
                        JL->>SYM: getStringUTFChars / releaseStringUTFChars（槽 169/170）
                        JL->>SYM: deleteLocalRef（槽 23）释放局部引用
                        %% HelloWorld：System.out.println(message)
                        JL->>SYM: getStaticFieldID(cls, "out", "Ljava/io/PrintStream;")（槽 144）
                        JL->>SYM: getStaticObjectField(cls, field)（槽 145）
                        JL->>SYM: findClass("java/io/PrintStream") + getMethodID("println", "(Ljava/lang/String;)V")（槽 6/33）
                        JL->>SYM: newStringUTF(message) + callVoidMethodA(out, mid, [jstring])（槽 63）
                        SYM-->>JL: 无待决异常
                        opt 任一步返回 nil 或 hasPendingException()
                            JL->>SYM: clearException()（槽 17）
                            JL-->>RB: .failure(.findClassFailed / .methodOrFieldNotFound / .jniException)
                        end
                        JL->>SYM: destroyJavaVM()（槽 3）
                        SYM-->>JL: JNI_OK 或 JNI_ERR（记录，不强求卸载成功）
                        Note over JL: vmCreated==true，不强行 dlclose（避免卸载含活跃线程的 dylib）
                        JL-->>RB: JniLaunchResult(outcome=.succeeded, javaVersion, helloOutput, argumentCount, verifiedAt)
                    end
                end
            end
        end
    end

    %% 3) 能力快照更新与禁止静默成功
    RB->>RB: 仅当 .succeeded 时缓存 lastVerifiedJniResult
    RB->>RC: 重新 buildSnapshot()
    RC->>RC: jvmIntegrated = (lastVerifiedJniResult?.outcome == .succeeded)
    RC->>RC: jniChainStatus = jvmIntegrated ? .verifiedOnDevice : .codeReadyUnverified/.failedOnDevice
    RC->>RC: isGameRuntimeReady() = jvmIntegrated && jit && graphics && input && gameplaySubsystemsReady(false)
    RC-->>RB: RuntimeCapability（isGameRuntimeReady() 仍恒 false）
    RB-->>SC: JniLaunchResult + 能力快照
    SC->>LG: structured("JNI 自检完成", fields: outcome / javaVersion / dlopenTargetPath / argumentCount)
    SC-->>U: 显示真实字节码自检结果或明确失败原因

    %% 4) start() 仍如实失败
    U->>SC: 点击「调用 RuntimeBridge.start()（应如实失败）」
    SC->>RB: start(command, environment) async
    RB->>LG: structured("运行时未集成，拒绝启动", fields: capability.summary())
    RB-->>SC: .failure(FclError RUNTIME_NOT_INTEGRATED)
    SC-->>U: 显示「JNI 代码链路已实现，但 M4/M5 渲染方块与 .minecraft 未集成，本版不能进游戏」
```

---

### 5. Anything UNCLEAR（本轮假设与待明确事项）

1. **`process handle -s false` 的归属已澄清**（见 §1.2(7)）：它是 LLDB 命令而非 JVM 参数，本设计不写入 `JavaVMInitArgs`，仅作为真机调试前置条件如实提示。若真机侧载环境（TrollStore / StikDebug）以非调试方式运行，HotSpot 的 SIGSEGV/SIGBUS 由 JVM 自身信号处理器接管，是否仍需额外配置须由 V5 实测确认。
2. **真实 JRE 的 `JNI_CreateJavaVM` 符号可见性**：`jre8-zero-aarch64-ios.tar.xz` 已探明含 `lib/server/libjvm.dylib`（6.9MB，arm64 iOS Mach-O），但**符号是否导出、`RTLD_NOW` 依赖链是否完整**无法在 Linux 沙箱验证；若 `dlsym` 失败或依赖缺失，按 `.symbolNotFound` / `.dlopenFailed` 显式报错，不静默降级。
3. **`-Djava.class.path` 与引导类路径**：JRE 归档内 `rt.jar` / classlib 的精确路径须真机解压后确认；本轮版本探测与 HelloWorld 只用 JDK 引导类，若该 JRE 需要显式 `-Djava.class.path` 指向 `lib/rt.jar` 或 boot classpath，须由真机 V5 补齐并作为 JVM 参数传入，不得臆造路径。
4. **自定义主类入口（M4/M5）**：`JniSelfCheckMode.customMainClass` 仅保留接口与 `.customClassRequiresDevice` 明确错误，本版不提供已编译 class，也不提供假的「一键运行游戏」。
5. **V4/V5 真机结论未知**：本沙箱为 Linux，无 Xcode/真机；云端 `macos-latest` 仅能验证「编译通过、ABI 布局断言在 iOS arm64 下成立」，**不能验证 dlopen 成功、Java 字节码真正执行或 W^X 合规**。
6. **M2 能力位与 `LaunchService.isLauncherOnly()`**：M3 保持 `RuntimeBridge.start()` 失败与 `status() == .notIntegrated`；`jvmIntegrated` 即便在真机自检成功置 true，`isGameRuntimeReady()` 仍因 `gameplaySubsystemsReady == false` 恒 false，不会误报游戏可玩。

---

## Part B：任务分解

### 6. Required Packages

**本轮无新增第三方包**（全部使用 Apple 官方 SDK，不引入任何第三方头文件或二进制，符合洁净室原创与云端编译约束）：

```
- Darwin (系统模块): dlopen / dlsym / dlclose / dlerror / RTLD_NOW / RTLD_LOCAL / strdup / free
- Foundation (系统框架): FileManager / Data / URL / Date / LocalizedError / NSLock
- CryptoKit (系统框架): 复用 JreAssetCatalog.verify(data:matches:) 的 SHA256.hash(data:)（iOS 13+）
- SwiftUI / Combine (系统框架): 自检视图卡片（沿用 M2 的 ObservableObject/@StateObject）
```

> 沿用既有 `project.yml`（`SWIFT_VERSION: 5.9`、`IPHONEOS_DEPLOYMENT_TARGET: 15.0`，**无 bridging header、无新增 build phase**）与 `.github/workflows/build-ios.yml`，无需改配置。

---

### 7. Task List（按实现顺序，含依赖关系）

#### T01 · JNI 1.8 ABI 基础设施、启动器与能力模型（项目基础设施任务）
- **Priority**: P0
- **Dependencies**: 无（本轮「项目基础设施」任务：建立跨文件共享的 ABI 契约、结果/错误模型与能力状态；本轮无新增配置文件与依赖声明）
- **Source Files**:
  - `Runtime/JniAbi.swift`（新增）
  - `Runtime/JvmLauncher.swift`（新增）
  - `Runtime/RuntimeCapability.swift`（修改）
- **实现要点**：
  1. `JniAbi.swift`：按 §1.2 原样声明常量（`jniVersion1_8 = 0x00010008`、`jniTrue=1`、`jniFalse=0`、`jniOK=0`、`createJavaVMSymbol="JNI_CreateJavaVM"`、`iosDebuggerPreconditions`）、`JniVMOption`/`JniVMInitArgs`、`JniCreateJavaVM`、`JniNativeSlot`/`JniInvokeSlot` 槽位常量；`validateStructLayout()` 用 `MemoryLayout.size/stride/alignment/offset(of:)` 断言 §1.2(2) 全部偏移；`resolveCreateJavaVM(handle)` 经 `dlsym` + `unsafeBitCast` 返回函数指针；`lastDlError()` 读 `dlerror()`。
  2. `JvmLauncher.swift`：定义 `JniSelfCheckMode`、`JniLaunchRequest`、`JniLaunchOutcome`、`JniLaunchTraceStep`、`JniLaunchResult`、`JniLaunchError`、`ProbeOutput`、`JniSymbolTable` 与 `JvmLauncher`。`JvmLauncher` 串行后台队列执行 `runSelfCheck(request:)`：部署校验 → `JniSymbolTable.open(libjvmPath)`（`dlopen` + `dlsym` + 布局断言 + 持有 `vmTablePtr`/`envTablePtr`/`vmCreated`）→ `assembleInitArgs`（`version=JNI_VERSION_1_8`、`ignoreUnrecognized=JNI_FALSE`、`defer` 释放 `strdup` 与 options 数组）→ `JNI_CreateJavaVM` → `getVersion()` 门控 → `executeBootstrapProbe`（版本探测 `System.getProperty("java.version")` 与 `System.out.println(message)`，全用 `...A` 非变参变体，每步检查空句柄与 `ExceptionOccurred`，`defer` 释放局部引用与 UTF 缓冲）→ `destroyJavaVM()` 记录返回码 → 仅 `vmCreated==false` 时 `dlclose`。
  3. `RuntimeCapability.swift`：新增 `JniChainStatus`（`.notImplemented`/`.codeReadyUnverified`/`.failedOnDevice(String)`/`.verifiedOnDevice`）与 `gameplaySubsystemsReady: Bool = false`；`jvmIntegrated` 注释收紧为「仅真机真实执行过一次 Java 字节码且成功」；`isGameRuntimeReady()` 改为 `jvmIntegrated && jit && graphics && input && gameplaySubsystemsReady`；`summary()` 增补 `JNI链路=<status>` 与 `可玩子系统=<gameplaySubsystemsReady>`。
- **验收**：`macos-latest` iOS 15 / Swift 5.9 编译通过；`validateStructLayout()` 在 arm64 下全通过；`JreDeploymentPlan` 未部署或 dlopen/符号/ABI/创建 VM/字节码任一失败均返回明确 `JniLaunchError`，绝不 `.succeeded`；`isGameRuntimeReady()` 恒 false。

#### T02 · 桥接集成、自检页 JNI 卡片与文档同步
- **Priority**: P0
- **Dependencies**: T01（依赖 `JniAbi` / `JvmLauncher` / `JniLaunchResult` / `JniChainStatus`）
- **Source Files**:
  - `Runtime/RuntimeBridge.swift`（修改）
  - `Features/Settings/RuntimeSelfCheckView.swift`（修改）
  - `Runtime/README.md`（修改）
- **实现要点**：
  1. `RuntimeBridge.swift`：新增 `private(set) var lastVerifiedJniResult: JniLaunchResult?`；`probeJniChain()` 用 `JreAssetCatalog.deploymentPlan(for: .defaultAsset)` + `LaunchService.assembleJvmArguments` 的最小自检参数调用 `JvmLauncher.shared.probeChain(...)`（**只做布局/路径/参数检查，不 dlopen、不创建 JVM**）；`runJniSelfCheck(request:)` 调 `JvmLauncher.shared.runSelfCheck(request:)` 并**仅当 `outcome == .succeeded` 才缓存** `lastVerifiedJniResult`；`buildSnapshot()` 读取缓存设置 `jvmIntegrated` 与 `jniChainStatus`（无缓存时为 `.codeReadyUnverified`），并填 `jniDetail`；`start()` 保持 `.failure(FclError.make("RUNTIME_NOT_INTEGRATED", ...))`、`status()` 保持 `.notIntegrated`；`RuntimeUnavailability.jvmNotIntegrated.reason` 改为「JNI 链路已实现，须真机侧载 + 部署 JRE 后验证；M4/M5 渲染方块与 .minecraft 未集成，不启动游戏」。
  2. `RuntimeSelfCheckView.swift`：新增 `@State private var jniResult = ...` 与 `jniChainCard` 卡片，展示 `dlopenTargetPath`、`jniSymbolResolved`、`argumentCount`、`iosDebuggerPreconditions`、`javaVersion`/`helloOutput`、`trace` 与 `error?.reason`；提供「静态链路探测」与「执行 JNI 字节码自检（须已部署 JRE）」两个明确区分的按钮（后者在真机未部署时如实失败）；顶部诚实横幅更新为 M3 本体边界；**不提供「一键运行游戏」按钮**；`reloadAll()` 同步 `probeJniChain()`。
  3. `Runtime/README.md`：把 M3 本体状态从「后续里程碑待办」移入「已实现」，写清 ABI 声明方式、`GetVersion=4` 槽位事实、`process handle -s false` 属 LLDB 命令的更正、最小字节码自检范围、V4/V5 真机前置与诚实边界。
- **验收**：`macos-latest` 编译通过；自检页可区分「代码链路已实现但未验证」与「真机已执行字节码」；`start()` 必失败、`isGameRuntimeReady()` 恒 false；所有文案不宣称游戏可玩。

---

### 8. Shared Knowledge（跨文件约定）

| 约定 | 内容 |
|---|---|
| 分层依赖 | `Features → Core → Runtime`；`Runtime/Vendor/**` 本轮不动；`Features`/`Core` 只依赖 `RuntimeBridging` 协议；自检视图只读 Runtime 公开类型；JNI ABI 类型仅存于 `Runtime/` |
| JNI 版本常量 | 一律用 `JNI_VERSION_1_8 = 0x00010008`；`JavaVMInitArgs.version = JNI_VERSION_1_8`；`GetVersion()` 返回值须与之相等，否则 `.invalidAbiLayout` |
| ABI 对齐（arm64 / LP64） | `JavaVMOption` = 16B（`optionString@0`, `extraInfo@8`）；`JavaVMInitArgs` = 24B（`version@0`, `nOptions@4`, `options@8`, `ignoreUnrecognized@16` + 7B pad）；一律 `MemoryLayout` 断言后再传入 `JNI_CreateJavaVM`，禁止强制解包 |
| 槽位基准 | `JNINativeInterface_` 有 **4 个 reserved**（0–3），`GetVersion=4`、`FindClass=6`、`GetStaticMethodID=113`、`CallStaticVoidMethodA=143`、`GetStringUTFChars=169`；`JNIInvokeInterface_` 有 **3 个 reserved**（0–2），`DestroyJavaVM=3`、`GetEnv=6`；槽 `i` 字节偏移 = `i * 8` |
| `JNIEnv *` 双指针约定 | `JNI_CreateJavaVM` 写回 `envTablePtr`（表指针）；调用 JNI 函数时第一参数传 `&envTablePtr`，函数指针从 `envTablePtr` 表中按槽位读；`JavaVM` 同理 |
| 变参规避 | 只用 `...A` 非变参函数（`CallStaticObjectMethodA`/`CallStaticVoidMethodA`/`CallVoidMethodA`），`jvalue` 以 `UInt64` 传 8 字节；**禁止**声明 `@convention(c)` 变参函数指针 |
| dlopen 符号解析失败 | `dlopen(path, RTLD_NOW \| RTLD_LOCAL)` 失败取 `dlerror()`；`dlsym("JNI_CreateJavaVM")` 返回 nil 记 `.symbolNotFound`；**仅在从未成功创建 VM 时 `dlclose`**；VM 已创建则遵守「单进程单 VM」门闩，不强行卸载 |
| iOS 15 / Swift 5.9 白名单 | `import Darwin`（`dlopen`/`dlsym`/`dlclose`/`dlerror`/`strdup`/`free`）、`Foundation`、`CryptoKit`、`Combine`、`@StateObject`、`@MainActor`（如需要） |
| iOS 15 / Swift 5.9 黑名单 | ❌ `@Observable`（iOS 17+）、❌ `SwiftData`、❌ Swift 6 严格并发 / `Sendable` 强制检查、❌ iOS 16+ 独有 API、❌ 私有 API、❌ 第三方 `jni.h` / bridging header / 构建配置改动 |
| GIL/主线程与线程亲和 | `JNIEnv *` 仅在其所属线程有效，跨线程须经 `AttachCurrentThread`(槽 4)/`GetEnv`(槽 6)/`DetachCurrentThread`(槽 5)，不跨线程复用 `JNIEnv *`；`JvmLauncher` 在专有串行后台队列执行 JNI 调用，UI 状态回传切主线程；绝不阻塞 SwiftUI 主线程 |
| 禁止静默成功 | ① `RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`；② `jvmIntegrated` 仅在真实执行一次 Java 字节码成功后置 true；③ `jniChainStatus` 严格区分「代码链路已实现但未验证」与「真机已执行字节码」；④ `isGameRuntimeReady()` 因 `gameplaySubsystemsReady=false` 恒 false；⑤ `ignoreUnrecognized=JNI_FALSE`，未知 JVM 选项立即失败；⑥ 所有 `nil` 句柄/负错误码/待决异常均显式返回 `JniLaunchError` |
| 日志与凭据 | 统一 `Logging.note` / `Logging.structured` / `Logging.error`（channel `.launcher`）；`JniLaunchResult` 追踪各阶段成败；JVM 参数中的凭据相关不落盘（`Redaction.sanitize` 已内置），绝不把 `accessToken` 明文写入 option 字符串 |
| 合规与署名 | GPL-3.0；保留 FCL-Team 署名与「社区非官方版」声明；洁净室原创，不读取/拷贝 FCL Android / Pojav / Amethyst 源码；`Runtime/Vendor/**` 不引入任何未验证二进制 |

---

### 9. Task Dependency Graph

```mermaid
graph LR
    T01["T01 JNI 1.8 ABI 基础设施 / 启动器 / 能力模型<br/>JniAbi · JvmLauncher · RuntimeCapability"]
    T02["T02 桥接集成 / 自检页 JNI 卡片 / README<br/>RuntimeBridge · RuntimeSelfCheckView · Runtime/README.md"]

    T01 --> T02

    style T01 fill:#e6f0ff,stroke:#3366aa
    style T02 fill:#e6ffe6,stroke:#339933
```

---

## 待明确事项与诚实边界（V4/V5 真机验证 + M4/M5 + 合规）

> 本沙箱（Linux）**无 Xcode、无真机**。云端 `macos-latest` 仅能验证「Swift 5.9 / iOS 15 编译通过、ABI 布局断言成立」，**不能验证下列运行时行为**。V4/V5 必须在 Mac + 真机 + 侧载环境逐项确认，确认前均为设计假设。

| # | 验证点 | 验证步骤 | 成功判据 | 关联里程碑 |
|---|---|---|---|---|
| V4 | **动态库加载策略** | 真机侧载环境在 `Application Support/FCL-CE/runtimes/jre8-zero-aarch64-ios/java-8-openjdk/` 部署已校验的 JRE，打开自检页执行 JNI 自检 | `dlopen(lib/server/libjvm.dylib, RTLD_NOW\|RTLD_LOCAL)` 成功；`dlsym("JNI_CreateJavaVM")` 命中；`GetVersion()` 返回 `0x00010008`；受 iOS 沙盒约束，非侧载环境如实返回 `.dlopenFailed` | **M3** |
| V5 | **JVM 启动（Zero）+ 最小字节码** | 真机/模拟器执行 JNI 字节码自检（含 `-Djava.class.path` 等必需参数；调试器按需 `process handle -s false SIGSEGV`/`SIGBUS`） | `JNI_CreateJavaVM` 返回 `JNI_OK`；日志输出 `java.version` 与 HelloWorld 文本；无 SIGBUS/SIGSEGV、无 W^X 违规；`jvmIntegrated` 置 true、`jniChainStatus == .verifiedOnDevice` | **M3** |

### 诚实边界声明

1. **代码链路 ≠ 真机已执行**：M3 交付「真实 JNI ABI 声明 + dlopen/dlsym + JNI_CreateJavaVM + 最小字节码执行」的完整原创代码链路；在真机 V4/V5 通过前，`jvmIntegrated` 恒为 false、`jniChainStatus == .codeReadyUnverified`，绝不把「已实现」包装成「已跑通」。
2. **本轮仍不能进游戏**：`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 因 `gameplaySubsystemsReady == false` 恒 false；M4（GL4ES/MetalANGLE 方块渲染与输入注入）、M5（`.minecraft` 版本 JSON / jar classpath / assets / 世界加载）仍未集成，合计仍为 8–16+ 人月量级。
3. **不引入未验证二进制**：不随包塞 44MB 级 JRE、不改 `project.yml` / workflow / 版本号、不添加第三方头文件或 `.a`/`.dylib`/`.framework`；`Runtime/Vendor/**` 保持纯文档骨架。
4. **参数与前置诚实**：`process handle -s false` 是 LLDB 命令而非 JVM 参数（§1.2(7)）；`-Djava.class.path` 与自定义主类须真机确认/提供，本版不臆造路径、不提供假的「一键运行游戏」按钮。
5. **许可证合规**：目标 JRE 的 `jre8-99f3f8b` 属 OpenJDK 8 派生，须在真机选型后完成 GPL-2.0-only vs GPL-2.0+Classpath Exception 法务复核并补齐 `Runtime/Vendor/JRE/` 的 `LICENSE`/`VERSION`/`SOURCE_URL`/`NOTICE` 四件套与 `docs/THIRD_PARTY_NOTICES.md`；Half-JIT 资产官方 SHA-256 仍未探明，禁止臆造或静默通过校验。
6. **洁净室原创**：全程未读取或拷贝 FCL Android / Pojav / Amethyst 源码；JNI ABI 声明完全依据公开的 JNI 1.8 规范独立撰写。

> **给主理人的一句话回报**：本设计把 M3 本体落到 6 个文件（新增 `JniAbi.swift` + `JvmLauncher.swift`，修改 `RuntimeCapability.swift` / `RuntimeBridge.swift` / `RuntimeSelfCheckView.swift` / `Runtime/README.md`），以 2 个有序任务交付纯原创、iOS 15 / Swift 5.9 可云端编译的真实 JNI 1.8 代码链路；按官方槽位表（4 reserved、`GetVersion=4`）一次写对 ABI，用 `...A` 非变参变体规避 Swift 变参限制，仅用 JDK 引导类完成版本探测与 HelloWorld 自检，并澄清 `process handle -s false` 属 LLDB 命令；`start()` 仍如实失败、`jvmIntegrated` 仅在真机真实执行字节码成功后置 true、`isGameRuntimeReady()` 恒 false，V4/V5 与 M4/M5 仍待真机验证。
