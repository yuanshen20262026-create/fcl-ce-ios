# FCL-CE iOS 移植清单（v0.3.6）

| 项目 | 内容 |
|---|---|
| 文档版本 | v0.4.0（对应 IPA 0.4.0 / 构建 45）；上一版清单记录 v0.3.7 R3（IPA 0.3.7 / 构建 39）；期间 IPA 0.3.8 / 构建 41 未在本文留档（仅版本号递增，无功能行变化） |
| 日期 | 2026-12-27 |
| 适用代码 | `/workspace/FCL-iOS`（Swift 5.9，最低 iOS 15.0，GPL-3.0，洁净室原创启动器层） |
| 对齐基线 | `docs/ios-feature-parity-prd.md` 的 13 个功能域、151 项编号（L/V/D/M/W/B/R/SH/P/A/S/N/T） |
| 状态依据 | **逐项按当前代码事实判定**（读文件 / grep 确认路径），不照抄 PRD 的「可实现性」列 |
| 本轮范围 | **v0.4.0「全量对齐安卓版」**（对应 IPA 0.4.0 / 构建 45）：完成 PRD `docs/ios-android-full-parity-prd.md` 的 P0 全部条目 —— ① 版本清单三级回退（官方 `piston-meta` → BMCL 镜像 → 磁盘缓存）+ 四类过滤（正式版 / 快照 / 旧版 / 愚人节，默认只勾正式版）+ 不设 `100` 条上限 + 每版保留 `manifestURL`，安装器给出真实版本列表并可用真实版本 JSON 安装（消除 `placeholder`）；② 自绘三栏壳（`Features/Shell/ShellContainerView.swift`，宽 ≥ 700pt 三栏、iPhone 竖屏侧边栏 + 内容区、右列卡片折叠进启动页顶部；侧边栏严格 6 项 + 返回，账户 / 版本入口走右列卡片；不用 `NavigationSplitView`）；③ 三类账户登录全部打通（微软设备码 OAuth 五段交换 + 轮询取消 + `refreshToken` 持久化；外置 authlib-injector 真令牌 + 角色选择 + refresh；离线账户命名 + 本地皮肤编辑 Steve/Alex + 预览）；④ 启动 / 管理 / 下载 / 控制器 / 联机 / 设置 / 账户 / 版本逐页按安卓版分区化重做；⑤ `App/Info.plist` 0.4.0 / 45。**本版仍不能进游戏（`RuntimeBridge.start()` 恒失败不变）、未真机验证、云端 CI 未跑（本地 Linux 无 Xcode / `swiftc`，本轮仅静态审查）。** |
| 上一轮范围（历史留档，v0.3.6 R2.2） | **v0.3.6 R2.2「图形桥接通到 JNI 桥 + 库加载/符号解析 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用）」**：新增 `Tools/graphics-bridge/**`（第一方 C/ObjC JNI 桥源码 `fclce_bridge.m` / `fclce_graphics.m` + 编译期 OpenJDK 8u `jni.h`/`jni_md.h` + Java 8 自检类 `NativeBridge`/`InputSink`/`GraphicsBridgeProbe`），CI 新增步骤 `Build first-party JNI bridge dylib (R2.2)` 用 `xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" -dynamiclib -Os -fobjc-arc` 编译 `Runtime/bridge/libfclcebridge.dylib`（`-install_name @rpath/libfclcebridge.dylib`，导出 4 C 符号 + 5 JNI 函数（含 `nativeShutdown`）+ `JNI_OnLoad`，共 **10** 个）；`project.yml` 在 Debug/Release 均加 `OTHER_LDFLAGS: -Wl,-rpath,@executable_path/Runtime/renderers` 并在 CI 用 `otool -l` 校验；新增 `Runtime/GraphicsBridge.swift`（7 库 dlopen/dlsym 探测 + LWJGL natives Mach-O 平台解析 + 报告模型，纯静态不创建上下文）与 `Runtime/JniBridge.swift`（只读 dlopen 探测 `fclce_bridge_api_version`/`fclce_bridge_input_ready` + `InputEvent` → `(kind,code,x,y)` 编码；`push`/`snapshot`/`pushDemoEvents` **已移除**——`JLI_Launch` 同步返回前 JVM 已 `DestroyJavaVM`，探针 `main` 返回前调 `NativeBridge.nativeShutdown()` 清空 C 侧状态，Swift 侧推送本轮不可达；C 接口 `fclce_bridge_input_push`/`input_snapshot` 与 `JniInputPushOutcome` 保留为 R2.3 常驻 JVM 契约）；`Runtime/JliLauncher.swift` 新增 `JliLaunchMode` 与 `runGraphicsBridgeSelfCheck`（复用 `JLI_Launch` 与单 JVM 门闩，主类 `fclce.bridge.GraphicsBridgeProbe`、标记 `FCLCE_GRAPHICS_BRIDGE_OK`、追加 `--runtime-root=<Runtime>`），`BundledJavaRuntimeCatalog.graphicsBridgeProgramArguments`；`RuntimeBridge` 新增 `runGraphicsBridgeSelfCheck` / `probeGraphicsBridge`（均不改 `start()`/`status()`/`isGameRuntimeReady()`/`lastVerifiedJniResult`）；自检页新增「图形桥自检（R2.2：LWJGL / GL4ES / MetalANGLE）」卡片（本进程 dlopen 探测 + JVM 内图形桥自检两段按钮 + 固定说明，**不提供 Swift 推送按钮**）并与 JNI / JLI / 图形桥 JLI 一起**四按钮互斥**；CI 打包后校验新增桥存在性/大小/架构、**10** 个导出符号、3 个 Java class、主二进制 `LC_RPATH`；`App/Info.plist` 0.3.6 / 38；断言 +20（合计 206）。**明确不做**：不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalayer、不注入/不启动游戏、不调用任何 `gl*` 渲染入口。**本版仍不能进游戏、未真机验证；LWJGL 自带 `libglfw` 等为 macOS 构建、iOS 不可加载。** |
| 上一轮范围（历史留档） | **v0.3.5 R2.1「内置 JRE 进入 JNI/JLI 自检链路」**：新增 `Runtime/BundledJavaRuntime.swift`（`BundledJavaMajor` 8/17/21/25、内置部署计划 `bundled-java-<major>`、JVM/JLI 参数纯函数）与 `Runtime/JliLauncher.swift`（`dlopen(libjli, RTLD_GLOBAL)` → `JLI_Launch` → 最小主类 `fclce.Bootstrap`，stdout/stderr 重定向、单进程仅一次、7 类诚实错误）；新增 `Resources/JliSelfCheck/fclce/Bootstrap.class`（Java 8，major version 52；源码在 `Tools/jli-selfcheck/Bootstrap.java`，不进 app 包）并由 `project.yml` 以 `folder` 引用拷入 `FCL-CE.app/JliSelfCheck/`；`RuntimeBridge` 的 `defaultJniSelfCheckRequest(javaMajor:)` / `probeJniChain(javaMajor:)` 改用内置 JRE 部署计划与 `-Djava.home`，新增 `runJliBootstrapSelfCheck(javaMajor:completion:)`（仅日志，不改 `lastVerifiedJniResult` / `start()` / `status()` / `isGameRuntimeReady()`）；自检页新增「内置 JRE 启动自检（R2.1）」卡片；CI 打包后校验新增 `$APP/JliSelfCheck/fclce/Bootstrap.class` 存在且非空断言并打印大小；`App/Info.plist` 0.3.5 / 37；断言 +11（合计 186）。**本版仍不能进游戏、未真机验证：游戏启动/图形转译桥/输入注入桥未接通，模拟器/无 JIT 环境自检会失败。** |
| 本轮修订 | 2026-12-27 文档收口：新增 §17.7（v0.3.6 R2.2 图形桥 JNI/EGL 接入对照）；`README.md` / `docs/BUILD_IPA.md` / `docs/DISTRIBUTION.md` / `docs/RUNTIME_ASSETS.md`（新增 §2.4、§4.1.1、LWJGL natives 平台事实表）/ `docs/THIRD_PARTY_NOTICES.md`（新增构建期 OpenJDK JNI 头文件条目）/ `Resources/Disclaimers/NON_OFFICIAL.md` / `Runtime/README.md` / `Runtime/Vendor/JRE/README.md` / `docs/legal-openjdk-review.md`（仅末尾追加 R2.2 变更记录）同步当前状态（图形桥 JNI 探测/EGL 初始化自检/JVM 内 native→Java 输入回环自检已接入但未真机验证；未创建表面/上下文、未注入游戏、仍不能进游戏）；本清单 §18 断言口径改为 **206**（`UIScale` 11 + `PortingSelfCheck` 195，203 个 `check(` 调用点含 8 个失败兜底分支）；**功能统计口径不变（151 项：✅76 / 🟡57 / ⚠️13 / ❌5），R2.2 不把任何项升为 ✅（L-01 / SH-* / T-* 等仍 ⚠️）**。**QA 第 1 轮修复（同日）**：CI 桥编译命令补 `-dynamiclib`（全部文档/注释副本同步，全仓 `-dynamiclib` 7 处一致）；新增 `NativeBridge.nativeShutdown()`（导出符号 9 → **10**，Java 探针 `main` 返回前清空 C 侧状态）承认「JLI 返回即 `DestroyJavaVM`」，删除 `JniBridge` 的 `push`/`snapshot`/`pushDemoEvents` 与自检页 Swift 推送按钮（改固定说明；Swift 侧推送接口保留未启用、R2.3 常驻 JVM 后接通）；补 `graphicsBridgeProbeRunning` 使 probe / JNI / JLI / 图形桥 JLI 四按钮两两互斥与本文一致；`fclce_bridge_input_snapshot` 的类/方法缺失统一返回 -3、返回 0 表示合法空串；`eglInitialize` 失败分支不再调 `eglTerminate`；`JniBridge.probe` 文件存在性检查移入首次 `handle == nil` 分支；§18 编译验证补 `Build first-party JNI bridge dylib (R2.2)` 并把 `macos-latest` 改为 `macos-15`；`verify` 步开头补 `mkdir -p build` |
| 本轮修订（v0.4.0，仅追加） | 2027-01-02 文档收口：新增 §20（v0.4.0「全量对齐安卓版」组件级对照）；`V-03` / `A-02` / `A-04` 由 🟡 升 ✅（3 项），`A-05` / `A-06` 备注按当前实现更新（状态仍 🟡），统计口径 151 项 = **✅79 / 🟡54 / ⚠️13 / ❌5**；§14 分域表版本域 6→7、账户域 4→6；§18 补「v0.4.0 断言口径（CI +68，应用内 206 不变）」「v0.4.0 真机未验证」两段，并在编译验证段注明 CI 只在既有 `Protocol loopback self-test` step 的 `swiftc` 白名单追加文件（**不新增 step**）；`README.md` 顶部新增「最新版本状态（v0.4.0）」段并把原「当前状态（v0.3.6 R2.2）」标注为历史记录。**本轮本地 Linux 无 Xcode / `swiftc`，仅静态审查；云端 CI 与真机均未验证；`RuntimeBridge.start()` 仍恒失败，本版仍不能进游戏。** |
| 合规声明 | 社区非官方版，与 FCL-Team 官方无关；保留 FCL-Team 署名。官方地址：<https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5>。**v0.3.4 R1 起 IPA 内已含第三方二进制；OpenJDK GPL-2.0-only 与 GPL-3.0 兼容风险未消除、GPLv2 §3 义务未落实，仅侧载，详见 `docs/legal-openjdk-review.md` 第六节。** |

## 0. 状态图例

| 图例 | 含义 |
|---|---|
| ✅ | 已移植，且本轮（v0.3.4 R1）或既有云端 macOS 编译验证通过；启动器层功能行为完整（不含运行时执行） |
| 🟡 | 部分实现：仅有模型 / Store / 示例数据 / 占位 UI / 未接入口；或明细中明确写了「未实现」的缺口 |
| ⚠️ | 依赖游戏运行时（JVM / Metal / JIT / 输入注入 / 网络栈等），需真机；启动器层只到框架、模型或策略 |
| ❌ | iOS 不适用（Android 专属机制、体系差异或无对应 API），明确不做 |

> 「改动」列（表头沿用 v0.3.3 列名）：`是` = 该行在 v0.3.3 ~ v0.3.4 R1 有代码改动；`否` = 仍沿用既有实现。
> R1 只新增内置资产与清点/校验，不改任何功能行行为（仅 S-16 版本号递增），因此逐行状态与 §14 统计**均不变**。
>
> 「iOS 代码位置」列为真实文件路径；写「（无对应实现）」表示该功能点在当前仓库中没有任何对应代码（诚实标记缺口）。

---

## 1. 启动（Launch，L-01~L-12）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| L-01 | 启动游戏：命令行拼装、options.txt 生成、环境准备 | ⚠️ | `Features/Launch/LaunchView.swift`、`Core/Services/LaunchService.swift`、`Runtime/RuntimeBridge.swift` | 否 | JVM 参数拼装/预览为纯函数（`assembleJvmArguments`、`LaunchPreview`）；实际执行交 `RuntimeBridge.start()`（恒失败，禁静默成功）。options.txt 生成未实现 |
| L-02 | 首次启动极简引导 | ✅ | `Features/Launch/FirstRunGuideView.swift` | 否 | 三步（选实例→选渲染器→完成）写 `ConfigStore`（`activeProfileIdentifier` / `renderer`） |
| L-03 | 无账户启动引导 | ✅ | `Features/Launch/LaunchView.swift`（`accountCard`） | 否 | 无账户时显示引导文案；账户列表为空也允许启动（无账户启动） |
| L-04 | 启动进度遮罩 / 加载进度 | ✅ | `Features/Launch/LaunchProgressOverlay.swift`、`LaunchView.startLaunch()` | 否 | 自绘覆盖层 + 进度文案；收起为 1.6s 固定延时（无真实进度事件，因运行时未集成） |
| L-05 | 崩溃页长日志流式索引 + 虚拟滚动 | ✅ | `Features/Launch/CrashDiagnosisView.swift`、`Core/Services/DiagnosticsService.swift` | 否 | 偏移索引 `indexLines` + `LazyVStack` 截尾 500 行；v0.3.2 新增 `LogTailReader`（纯函数 `readNewLines(from:offset:)` 按字节偏移增量取行，文件截断/轮转自动从头读并标 `truncated`）与 `DiagnosticsService.logTail(channel:offset:)`；崩溃诊断页 `Timer`（0.8 秒）增量追加、「开始/暂停跟随」并显示「实时跟随中/已暂停」，离开页面停止。边界：每次轮询整读文件再按偏移切片（超大日志受单文件读取限制），非文件系统事件监听 |
| L-06 | 崩溃诊断规则库 + 人话提示 | ✅ | `Core/Services/DiagnosticsRuleService.swift`、`CrashDiagnosisView.swift` | 否 | 优先读 bundle 的 `diagnosis_rules.json`，缺失用内置兜底规则；`NSRegularExpression` 匹配输出结论 + 建议 |
| L-07 | 一键修复并重试（切渲染器/内存/Java） | ✅ | `CrashDiagnosisView.quickFix()` | 否 | 配置层原子改写（渲染器回自动、最大堆 ≤ 1024 MB）；「重启生效」依赖运行时 |
| L-08 | 稳定配置快照 + 一键回退 | ✅ | `Core/Models/LaunchSnapshot.swift`、`Core/Stores/LaunchSnapshotStore.swift`、`Core/Services/SnapshotRollbackService.swift`、`Features/Launch/CrashDiagnosisView.swift`、`Features/Launch/LaunchView.swift` | 否 | `LaunchSnapshot` 新增可选字段 `renderer/heapMinimumMB/heapMaximumMB/runtimeTag/wantsJit/jvmTuningPreset`，自定义 Codable 兼容旧 JSON；`LaunchView.startLaunch()` 启动前打快照；`CrashDiagnosisView.rollback()` 经纯函数 `SnapshotRollback.apply` 合并后原子写回 `ConfigStore`，空快照/坏值/写盘失败均给明确中文原因（`SNAPSHOT_EMPTY` 等） |
| L-09 | 导出反馈包（版本/设备/诊断/关键日志） | ✅ | `Core/Services/FeedbackBundleService.swift`、`Features/Settings/DiagnosticsExportView.swift`、`Features/Launch/CrashDiagnosisView.swift`、`Core/Views/ActivityShareSheet.swift` | 否 | 反馈包落 `cacheRoot` 后校验文件存在并弹 `ActivityShareSheet` 系统分享面板；生成/落盘失败明确中文原因；版本号读包内 `Info.plist` |
| L-10 | 诊断报告一键复制 | ✅ | `Core/Services/DiagnosticsService.swift`、`Features/Settings/DiagnosticsExportView.swift`、`Features/Launch/CrashDiagnosisView.swift` | 否 | 纯函数 `composeReport`（含版本/设备/诊断结论/脱敏日志尾部）+ `excerpt`（尾部 N 行）；日志页与崩溃页均有「复制诊断报告」按钮写 `UIPasteboard.general.string` 并提示字符数，空报告明确失败 |
| L-11 | 应用内固定非官方声明公告 | ✅ | `Features/Launch/AnnouncementView.swift`、`Features/Settings/AboutView.swift` | 否 | 本地内置非官方声明 + FCL-Team 署名 + 官方地址 + GPL-3.0 |
| L-12 | 运行时不可用时「仅启动器模式」降级提示 | ✅ | `Features/Launch/RuntimePlaceholderView.swift` | 否 | 降级提示卡 + 侧载/JIT 引导页（含 TrollStore / AltStore 路径） |

## 2. 版本（Versions，V-01~V-15）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| V-01 | 版本列表（搜索/筛选/收藏置顶/分类指示） | ✅ | `Features/Versions/VersionListView.swift`、`Core/Stores/ProfileStore.swift` | 否 | 列表 + 搜索 + 收藏筛选 + `sortedForDisplay` 收藏置顶；分类指示未做 |
| V-02 | 新建/重命名/复制/深度删除实例 | 🟡 | `VersionListView.swift`、`ProfileStore.swift` | 否 | 新建、删除已接；重命名、复制、深度删除（连目录）缺 |
| V-03 | 版本安装器（官方清单 / BMCL 镜像解析） | ✅ | `Core/Services/VersionCatalogService.swift`、`Core/Models/VersionCatalog.swift`、`Core/Services/VersionInstallService.swift`、`Features/Versions/VersionInstallView.swift` | 是 | **v0.4.0 升级（原 🟡：清单 URL 为 `placeholder`、无版本列表）**：`VersionCatalogService.loadCatalog` 三级回退（官方 `piston-meta.mojang.com/mc/game/version_manifest_v2.json` → BMCL 镜像 → 磁盘缓存），`VersionFilterEngine` 四类过滤（正式版 / 快照 / 旧版 / 愚人节，默认只勾正式版），不设 `100` 条上限，每条保留真实 `manifestURL` 与 `url`；`VersionInstallView` 提供版本列表（版本号 / 类型 / 日期）并用真实版本 JSON 安装（JSON + 父版本 JSON + jar + 库入队并可校验落盘 + 注册实例），`placeholder` 与 `.prefix(100)` 已全仓消除。**未真机验证**（真实网络下载链路）、云端 CI 未跑 |
| V-04 | 加载器安装 Forge/Fabric/NeoForge/Quilt/LiteLoader/OptiFine | 🟡 | `Core/Services/LoaderInstallService.swift` | 否 | 端点模板 + 元数据合成骨架（`apply` 返回带加载器标记的 meta）；未下载安装脚本/库 |
| V-05 | Fabric/Quilt 安装自动选 API | 🟡 | `LoaderInstallService.selectEndpoint(versionId:flavor:)` | 否 | 端点模板填充；未按目标版本元数据自动选 API 版本 |
| V-06 | 旧版 Legacy Fabric 加载器安装 | 🟡 | `LoaderInstallService.swift` | 否 | 只有 LiteLoader/其它端点模板；Legacy Fabric 旧协议分支未实现 |
| V-07 | 版本链解析 / 依赖库 / 资源校验 | 🟡 | `Core/Services/ManifestParser.swift`、`Runtime/ClasspathBuilder.swift`、`Runtime/AssetIndexLoader.swift` | 否 | 版本 JSON 解析 + Runtime 侧 classpath/asset 样例链路；完整依赖闭包求解与 SHA1 校验链未接入安装流程 |
| V-08 | 安装前校验（空间/权限/文件状态） | ✅ | `Core/Services/InstallPreflightService.swift` | 否 | 磁盘可用空间与目录可写预检，失败返回明确 `FclError` |
| V-09 | 原子写入（临时文件 + 原子移动） | ✅ | `Core/Utils/AtomicFile.swift` | 否 | 先写 `.tmp` 再替换；另有 `replaceDirectory` 供世界还原使用 |
| V-10 | 版本图标像素感知加载 / 识别 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| V-11 | 版本卡片快速切换 | 🟡 | `Features/Versions/VersionDetailView.swift` | 否 | 详情 + 收藏置顶有；卡片快速切换缺 |
| V-12 | 版本设置页（Java/内存/游戏目录/分辨率） | ✅ | `Features/Versions/VersionSettingsView.swift`、`Core/Models/LaunchOptions.swift` | 否 | 起始/最大堆、调优预设、渲染器、分辨率、全屏、目录名读写 `ConfigStore` |
| V-13 | Java 智能推荐 | ✅ | `Core/Services/JavaRecommendationService.swift`、`Features/Versions/VersionSettingsView.swift` | 否 | 版本设置页展示目标 MC 版本推荐 Java 主版本与说明；新增纯函数 `evaluate(targetVersion:configuredMajor:)`，已配置主版本不满足时给警告，可配置 Java 主版本（8...25，存 `LaunchOptions.javaMajorVersion`）。边界：本机 JRE 档案清单未接入（无本机运行时档案存储/探测），仅按公开版本要求 + 已配置主版本判定 |
| V-14 | Xms 与 Xmx 解耦 | ✅ | `LaunchOptions.swift`、`VersionSettingsView.swift` | 否 | `heapMinimumMB` / `heapMaximumMB` 独立 Stepper |
| V-15 | 版本列表会话级快照缓存 / 加载提速 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |

## 3. 下载（Download，D-01~D-16）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| D-01 | 下载页 8 标签（游戏/整合包/模组/蓝图/资源包/世界/光影/收藏） | ✅ | `Features/Download/DownloadHomeView.swift`、`Core/Services/SourceCatalogService.swift` | 否 | 8 标签容器切换真实可用；各标签内容由共享目录承载（当前为示例数据，见 D-12/D-13） |
| D-02 | 下载引擎（断点续传 / SHA1 校验 / 多线程队列） | ✅ | `Core/Services/DownloadService.swift` | 否 | `Range` 续传、SHA1 校验、队列、取消、进度流（URLSession）；串行执行 |
| D-03 | 下载源体系（官方 / 镜像 / BMCL / 默认） | ✅ | `Core/Models/DownloadSource.swift`、`DownloadMirrorService.swift`、`AppConfiguration` | 否 | 候选 URL 回退 + 配置持久化（`updateDownloadPreferences`） |
| D-04 | 更新检查走镜像源（jsDelivr/fastly/raw + gh-proxy） | ✅ | `Core/Services/UpdateCheckService.swift`、`UpdateCheckPolicy.swift`、`Features/Settings/UpdateNoticeView.swift` | 否 | 中文顺序 jsDelivr→fastly→raw→gh-proxy（有纯函数断言）；iOS 只做提示与侧载文档，不下载 APK |
| D-05 | CurseForge 免 key 镜像选路 | 🟡 | `DownloadMirrorService.candidates(for:)` | 否 | 通用镜像候选（jsDelivr / BMCL）已生成；未按 CurseForge 是否有 key 区分选路（缺口） |
| D-06 | CF 多候选 URL + 6 次重试 / Modrinth 4 次重试 | 🟡 | `DownloadMirrorService.swift` | 否 | 候选列表有；6 次 / 4 次重试退避未实现（缺口） |
| D-07 | Modrinth/CurseForge 下载测速择优 | 🟡 | `DownloadMirrorService.selectFastest(_:)` | 否 | 按缓存测速值排序；无并发实测探测（缺口） |
| D-08 | 测速结果全局缓存（TTL 10min） | ✅ | `DownloadMirrorService.swift` | 否 | `speedCache` + 600s TTL + `purgeExpired()` |
| D-09 | 模组/资源包镜像优先 + 前置依赖一键下载 | 🟡 | `Core/Services/DependencyResolver.swift`、`Features/Manage/ModDependencyView.swift` | 否 | 缺失前置汇总有；「一键补全」仅反馈文案，未真正入下载队列（缺口） |
| D-10 | 下载取消立即响应 | ✅ | `DownloadService.cancel(id:)` | 否 | 取消即取消 `URLSessionDataTask` 并标记，不写半成品 |
| D-11 | 全局下载管理面板 / 实时速度 | ✅ | `Features/Download/DownloadTaskPanelView.swift`、`Core/Stores/DownloadTaskStore.swift` | 否 | 统一任务面板展示状态与进度；实时速率字段未单列 |
| D-12 | 下载页搜索/聚合搜索/分类图标/收藏分组 | ✅ | `SourceCatalogService.filter(...)`、`Features/Download/SharedCatalogView.swift` | 否 | 搜索/分类/仅收藏/图标真实可用；**数据来自 `sampleEntries()` 示例** |
| D-13 | 蓝图下载标签数据源（CurseForge Worlds 类、默认词 schematic） | 🟡 | `SharedCatalogView.swift` | 否 | 复用共享页但数据源为示例；CurseForge Worlds 数据源未接（缺口） |
| D-14 | 下载页标签手动滑动不被瞬态宽度拉回 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| D-15 | 并行续传 / 磁盘缓存 / 远程查询缓存 | 🟡 | `DownloadService.swift` | 否 | 续传可用；分块并行下载、远程查询元数据磁盘缓存未实现（缺口） |
| D-16 | 中国大陆地区限制处理 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |

## 4. 模组（Mods，M-01~M-15）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| M-01 | 模组列表（扫描/增量加载/排序/搜索筛选） | 🟡 | `Features/Manage/ModListView.swift`、`Core/Stores/ModStore.swift`、`Core/Services/ModManifestParser.swift` | 否 | 列表/搜索/排序/启停写回与 `.disabled` 重命名落地；**新增「扫描 mods 目录」**（读 `.jar` / `.jar.disabled`，解析清单，未解析标「未解析」并保留索引条目）。仍缺口：增量加载未做（每次全量扫描合并索引） |
| M-02 | 模组详情 + 复选框可见性 | ✅ | `Features/Manage/ModInfoView.swift` | 否 | 详情卡 + 启用开关写回 `ModStore` |
| M-03 | 模组简介离线翻译 | ✅ | `Core/Services/ModTranslationService.swift`、`ModInfoView.swift` | 否 | 内置双语词表本地翻译 + 原文/译文切换 |
| M-04 | 智能冲突检测与修复建议 | ✅ | `DependencyResolver.analyze(...)`、`ModDependencyView.swift` | 否 | 纯函数分析 + 依赖/冲突页展示 |
| M-05 | 模组依赖图谱 2.0（三类清单本地解析） | ✅ | `Core/Services/ModManifestParser.swift`、`Core/Utils/ArchiveService.swift`、`Core/Stores/ModStore.swift`、`Features/Manage/ModDependencyView.swift` | 否 | 纯函数解析 `fabric.mod.json` / `quilt.mod.json` / `META-INF/mods.toml` / `META-INF/neoforge.mods.toml` / `mcmod.info`：提取 id/name/version/description/loaders/必需依赖（过滤 minecraft/forge/fabricloader 等平台 id）；`ModStore.scanDirectory` 写入 `ModInfo.requiredBy`，依赖页读取同一数据。边界：jar 内 deflate 读取复用系统 Compression（运行时 inflate 正确性待真机确认）；TOML 只解析清单子集；不解析依赖约束表达式语义 |
| M-06 | 依赖全自动补全（批量跳下载页） | 🟡 | `ModDependencyView.enqueueMissing()` | 否 | 汇总缺失前置并展示；点击仅反馈，未入队下载（缺口） |
| M-07 | 冲突静默自动修复（本地版本回滚 + 通知） | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| M-08 | 模组配置集 / 方案切换 + 修复前还原点 | ✅ | `Core/Models/ModPreset.swift`、`Core/Stores/ModPresetStore.swift`、`ModDependencyView.swift` | 否 | 方案按实例保存/切换；还原点未做 |
| M-09 | 导出模组清单（复制到剪贴板） | ✅ | `Core/Stores/ModStore.swift`（`exportManifest`）、`Features/Manage/ModListView.swift` | 否 | 模组页工具栏菜单与「操作」区新增「导出模组清单」：`exportManifest` 生成启用/禁用文本写入 `UIPasteboard.general.string` 并提示模组数与字符数；空列表明确提示不可导出（不静默） |
| M-10 | 模组检查更新 / 回滚 / 版本列表 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| M-11 | 导入前依赖与版本快检 | ✅ | `DependencyResolver.preimportCheck(...)`、`ModListView.quickImport()` | 否 | 校验加载器/版本并给出原因；导入为手输文件名（非真实文件扫描） |
| M-12 | 渲染器-模组预设绑定 / 兼容提示 | 🟡 | `DependencyResolver.rendererSuggestion(for:)` | 否 | 建议纯函数有；未绑定到渲染器设置页或预设（缺口） |
| M-13 | 损坏模组确认删除 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| M-14 | 模组收藏 / 中文名数据 / Emoji 过滤 | 🟡 | `ModStore.toggleFavorite(...)` | 否 | 收藏字段/接口有，UI 未接；中文名/Emoji 过滤未实现（缺口） |
| M-15 | 模组远程信息磁盘缓存 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |

## 5. 世界（Worlds，W-01~W-08）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| W-01 | 世界列表 / 详情（saves 扫描、level.dat） | ✅ | `Core/Services/WorldScanner.swift`、`Core/Stores/WorldStore.swift`、`Features/Manage/WorldListView.swift` | 否 | 世界页新增「重新扫描世界」：扫描 `saves/` 一级子目录，统计字节数/修改时间；`level.dat` 按 RFC 1952 剥 gzip 头尾后用系统 `Compression` 解 raw deflate，再按 NBT 读取 `Data.LevelName`/`Data.Version.Name`/`DataVersion`/`Difficulty`；失败回退目录名并标注名称来源；合并索引不丢失既有条目（来源区分「扫描」/「索引」）。边界：inflate 运行时正确性待真机确认；不做 region 区块校验；DataVersion 映射只列确定项 |
| W-02 | 世界导入 / 导出 | ✅ | `WorldListView.swift`（`importWorld` / `export`）、`Core/Utils/ArchiveService.swift` | 否 | 导入 zip 解包落 `saves/`；导出 `saves/<世界目录>` → `Paths.tempRoot/导出-<世界名>-<时间戳>.zip` 并弹 `ActivityShareSheet`；失败给明确中文原因 |
| W-03 | 下载世界自动安装（命名→缓存→saves） | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| W-04 | 损坏世界导入明确反馈 | ✅ | `WorldStore.importWorld(from:profileId:)` | 否 | 解包失败/索引写入失败均返回明确 `FclError`，UI 显示「导入失败：原因」 |
| W-05 | 世界一键备份（zip / 保留 N 份 / 还原 / 删除） | ✅ | `Core/Services/WorldBackupService.swift`、`WorldListView.swift` | 否 | 按实例备份目录、保留 5 份、还原不覆盖同名（追加「-还原N」）；删除走 `WorldStore.remove` |
| W-06 | 崩溃前自动世界快照 | 🟡 | `WorldBackupService.markSnapshotPending(...)`、`WorldStore.setSnapshotPending` | 否 | 打标接口与 UI「待快照」标记有；崩溃前自动触发与下次启动清标未接（缺口） |
| W-07 | 存档损坏诊断（区块/level.dat） | ✅ | `DiagnosticsRuleService` 兜底规则 `r-level-dat` | 否 | 命中 `level.dat` 损坏特征给出结论与从备份还原建议 |
| W-08 | 世界存档能力同步上游 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |

## 6. 蓝图（Blueprints，B-01~B-05）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| B-01 | 管理蓝图页（下载/导入/刷新/搜索/多选删除/重命名/详情） | 🟡 | `Features/Manage/BlueprintListView.swift` | 否 | 搜索/导入/收藏/删除；下载、刷新、重命名、详情、多选缺（缺口） |
| B-02 | 自动识别投影后缀（.litematic/.schematic/.schem/.nbt） | ✅ | `Core/Models/Blueprint.swift`（`format(from:)`）、`Core/Stores/BlueprintStore.swift` | 否 | 后缀集合识别；未知后缀保留原样标签 |
| B-03 | 下载蓝图自动导入（zip 解包 + 移除容器） | 🟡 | `BlueprintStore.importBlueprint(...)` | 否 | 解包 + 挑投影 + 清理 scratch 已实现；下载完成自动导入未接（缺口） |
| B-04 | 手动导入 zip 解包 | ✅ | `BlueprintStore.importBlueprint(...)`、`BlueprintListView.swift` | 否 | 系统文件面板选 zip，解包取投影落 `schematics/`，无投影给明确失败原因 |
| B-05 | 蓝图收藏与一键跳下载页 | 🟡 | `BlueprintStore.toggleFavorite(...)` | 否 | 收藏有；一键跳下载页缺（缺口） |

## 7. 资源包（Resource Packs，R-01~R-04）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| R-01 | 资源包管理页 | ✅ | `Core/Services/ResourcePackScanner.swift`、`Core/Stores/ResourcePackStore.swift`、`Features/Manage/ResourcePackListView.swift`、`Core/Models/ResourcePack.swift` | 否 | 扫描 `resourcepacks/` 下目录与 zip：读 `pack.mcmeta` 解析 `pack_format` 与 `description`（字符串 / `{"text"}` / `{"translate"}` 兜底）；zip 经 `ArchiveService.listEntries/readEntries` 读条目并标注 `pack.png`/`assets`（不解析图像）；合并索引保留 identifier/isEnabled/isFavorite 且不丢未在磁盘的索引条目；「重新扫描资源包」显示统计，空目录明确提示。边界：zip 仅读 `pack.mcmeta`（≤256KB），不校验版本真实兼容性，不做超大 pack.png 图标处理（见 R-04） |
| R-02 | 资源包下载 / 导入 / 删除 | 🟡 | `ResourcePackListView.swift`、`ResourcePackStore.swift` | 否 | 导入（文件面板）与删除可用；下载入口未接（缺口） |
| R-03 | 多文件选择导入 | 🟡 | `ResourcePackListView.swift` | 否 | 目前单文件选择，未开多选（缺口） |
| R-04 | 超大 pack.png 图标处理 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |

## 8. 光影（Shaders，SH-01~SH-11）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| SH-01 | 光影包管理页 | ✅ | `Core/Services/ShaderPackScanner.swift`、`Core/Stores/ShaderPackStore.swift`、`Features/Manage/ShaderPackListView.swift`、`Core/Models/ShaderPack.swift` | 否 | 扫描 `shaderpacks/` 下目录与 zip：判定是否含 `shaders/` 目录结构或 `shaders.properties`；从 `shaders/lang/zh_cn.lang`（回退 `en_us.lang`）读 `profile.*` 展示名（失败回退目录名/文件名）；兼容提示「包含 iris 特性，可能需要 Iris」/「OptiFine 风格」/「未发现 shaders 目录」；合并索引保留 identifier/isEnabled；「重新扫描光影包」显示统计与空目录提示。边界：只读结构/属性/语言文件（≤256KB），不解析 GLSL，不注入渲染 |
| SH-02 | 光影下载 / 导入 | 🟡 | `ShaderPackListView.swift` | 否 | 导入可用；下载源未接（缺口） |
| SH-03 | 光影管理 tab | ✅ | `Features/Manage/ManageHomeView.swift` | 否 | 管理页光影独立入口与计数 |
| SH-04 | 渲染器选择（GL4ES/VirGL/Zink/MobileGlues/SimpleFPEWrapper/OSMesa） | ⚠️ | `Features/Settings/RendererSettingsView.swift`、`Runtime/RendererPolicy.swift` | 否 | 选择与持久化已实现；渲染后端实际执行依赖运行时 |
| SH-05 | 渲染器兼容提示规则库（renderer_compat.json 3→6 条） | ✅ | `Resources/Rules/renderer_compat.json`、`Core/Services/RendererCompatRules.swift`、`Features/Settings/RendererSettingsView.swift` | 否 | 规则扩到 6 条，`renderer` id 全部取自现有枚举（`LaunchOptions.RendererChoice`：automatic/metalGL/metalVulkan；`RendererBackend`：gl4es/moltenVK/zink），每含 `note`/`recommended`/`minIOS`/`tags`；`RendererCompatRules.load(from:)` 从 Bundle 加载（失败回退内置静态 6 条），`match(rendererId:rules:)` 纯函数命中并在渲染器设置页展示 note、推荐标记与最低 iOS；未知渲染器回退「无规则，按默认策略」。边界：设置页只能选 3 个 RendererChoice，gl4es/moltenVK/zink 规则仅策略层可见；不驱动真实渲染 |
| SH-06 | 设备 GPU 智能推荐渲染器 | ✅ | `Runtime/RendererPolicy.recommended(for:hint:)` | 否 | 按运行时能力位/提示给推荐（纯函数）；真机 GPU 档位探测缺 |
| SH-07 | 渲染器托管模式 + 版本跟随 | ✅ | `RendererSettingsView.swift`（`smartAssist.rendererManaged` / `versionFollow`） | 否 | 开关持久化并写入 `ConfigStore` |
| SH-08 | 每版本渲染器覆盖 | ✅ | `Core/Models/LauncherProfile.swift`（`rendererOverride`）、`RendererSettingsView.swift` | 否 | 每实例覆盖字段与设置页展示；写入入口为 profile 字段（UI 编辑缺） |
| SH-09 | Vulkan 设备检测与能力补齐 | ⚠️ | `Runtime/RuntimeCapability.swift`、`RendererPolicy.swift` | 否 | 能力位判定框架；Vulkan 设备探测依赖真机 |
| SH-10 | 自定义 Vulkan 驱动加载 | ⚠️ | （无对应实现） | 否 | 属运行时，需真机 spike |
| SH-11 | 游戏内全屏 / 分辨率 / 帧率相关 | ⚠️ | `Core/Models/LaunchOptions.swift`（`fullscreen` / `resolution`） | 否 | 配置项可写；游戏内全屏/帧率需运行时承载 |

## 9. 整合包（Modpacks，P-01~P-08）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| P-01 | 整合包下载（Curse/Modrinth） | 🟡 | `Features/Download/SharedCatalogView.swift` | 否 | 共享下载页；整合包条目为示例数据，真实数据源未接（缺口） |
| P-02 | 本地整合包导入 | ✅ | `Features/Manage/ModpackListView.swift`、`Core/Services/ModpackService.swift` | 否 | 系统文件面板选 zip/json，按扩展名走清单安装或 MultiMC 导入 |
| P-03 | 整合包安装（依赖下载 + 实时进度） | 🟡 | `ModpackService.install(manifestData:displayName:)` | 否 | 解析清单 + 注册实例 + 标记已安装；依赖下载与实时进度未接（缺口） |
| P-04 | 整合包导出 | ✅ | `ModpackListView.export(_:)`、`ModpackService.export(manifest:mods:)` | 否 | 导出清单 JSON 到 `modpacks/` 后弹 `ActivityShareSheet` 系统分享；失败给明确原因 |
| P-05 | 整合包更新（指纹反查 + 自动补全确认） | 🟡 | `ModpackService.fingerprint(of:)` / `hasUpdate(manifest:newFingerprint:)` | 否 | 纯函数有；UI 确认更新流程缺（缺口） |
| P-06 | MultiMC 整合包导入 / 导出 | 🟡 | `ModpackService.importMultiMC(from:)` | 否 | 导入有；导出为 MultiMC 格式缺（缺口） |
| P-07 | 整合包描述对话框 / HTML | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| P-08 | 整合包启动 NPE 修复 | 🟡 | （无对应实现） | 否 | 启动前版本特定设置完整性校验未实现（缺口） |

## 10. 账户（Accounts，A-01~A-09）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| A-01 | 离线账户 | ✅ | `Features/Accounts/AccountListView.swift`、`Core/Stores/AccountStore.swift` | 否 | 本地档案建模 + 添加/删除 + 选中标识 |
| A-02 | 微软 OAuth 设备码登录（实时进度 / 可取消） | ✅ | `Core/Services/AuthProtocol.swift`、`Core/Services/MicrosoftAuthService.swift`、`Core/Services/AuthService.swift`、`Features/Accounts/MicrosoftLoginView.swift` | 是 | **v0.4.0 升级（原 🟡：Xbox / MC 交换为 TODO）**：`AuthProtocol.swift` 为纯协议层（设备码申请、轮询令牌、Xbox Live / XSTS / Minecraft / 所有权 / 档案五段请求体与解析、XSTS `XErr` 人话映射 33/38/35/27、`slow_down` 间隔 +5、`expired_token`/`access_denied` 终止）；`MicrosoftAuthService` 五段各有阶段回调（`xbox/xsts/minecraft/ownership/profile`），轮询 `Task` 可取消（取消即停发请求），`refresh` 走 live 令牌对重跑四段；`refreshToken` 入 Keychain（`AccountStore`），`OAUTH_EXCHANGE_PENDING`/`REFRESH_PENDING` 占位失败已消除。**Client ID 由用户在设置页填写（包内不内嵌凭据）**；**未真机验证**（真实微软登录）、云端 CI 未跑 |
| A-03 | 外置登录 Yggdrasil / authlib-injector | ✅ | `Core/Services/YggdrasilAuthService.swift`、`AuthServerListView.swift`、`ExternalLoginView.swift` | 否 | 自定义认证服务器增删 + `/authserver/authenticate` 真实请求 + 角色列表 |
| A-04 | 外置服务器角色登录 / 令牌刷新 | ✅ | `Core/Services/YggdrasilAuthService.swift`、`Core/Services/AuthProtocol.swift`、`Features/Accounts/ExternalLoginView.swift` | 是 | **v0.4.0 升级（原 🟡：`refresh` 为占位 TODO）**：`YggdrasilAuthService.authenticate` 返回的 `accessToken` 落 `Account.accessToken`（非空可回读），`clientToken` 按账户生成（同服务器两账户不共用）；`refresh` 走真实 `/authserver/refresh` 请求并回写令牌；返回 2 个以上角色时 `ExternalLoginView` 给角色列表（名称 + UUID）单选完成，账号绑定 `authServer`。`AuthService.refresh(account:)` 按 kind 分派（`.offline` 直接成功 / `.microsoft` 走 live 令牌对 / `.external` 走 yggdrasil），不再返回常量失败。**未真机验证**（真实外置服务器）、云端 CI 未跑 |
| A-05 | 皮肤上传 / 重置 / 模型（Steve/Alex） | 🟡 | `Features/Accounts/SkinEditorView.swift`、`Core/Services/SkinPreviewService.swift`（`detectModel`）、`Core/Utils/Paths.swift`（`skinsRoot`） | 是 | **v0.4.0 补本地部分（Q-09 P0）**：`.fileImporter` 选 PNG → 校验 64×64 / 64×32 → 落 `skins/<账户标识>.png` → 切 Steve / Alex（写 `Account.skinModel`）→ 可重置（删本地皮肤文件并清字段）；`detectModel` 启发式仍在。**仍缺：上传至微软皮肤服务（P1，本版不做）**，故状态保持 🟡 |
| A-06 | 皮肤 3D 预览（动画 / 皮肤层 / 双指设置） | 🟡 | `Features/Accounts/SkinPreviewView.swift`、`SkinEditorView.swift`、`SkinPreviewService.buildScene` | 是 | **v0.4.0**：`SkinPreviewView` / `SkinPreviewCard` / `SkinEditorView` 均可传入本地皮肤图与模型（Steve / Alex）实时更新；**无皮肤时显示占位角色并在界面标注「占位」/「占位角色（尚无本地皮肤）」，不伪造纹理**。仍缺：动画与皮肤层切换、双指设置手势（保持 🟡） |
| A-07 | 披风管理 + 预览 | 🟡 | `SkinPreviewService.buildCharacterNode(skin:cape:)` | 否 | 披风几何/材质支持；管理界面与下载缓存缺（缺口，本版未动） |
| A-08 | 离线账户一次性合规提示 | ✅ | `Features/Accounts/OfflineNoticeView.swift` | 否 | `@AppStorage` 记住已读；声明不上传、遵守条款 |
| A-09 | 登录凭据仅本地存储（不上传） | ✅ | `Core/Services/KeychainStore.swift`、`Core/Stores/AccountStore.swift` | 否 | `KeychainStore`（`kSecClassGenericPassword`，service=bundle id（缺省 `com.fclce.ios.accounts`），account=`account:<identifier>`）存 accessToken；`AccountStore` 写入优先 Keychain、JSON 中已迁移账户 token 置空（`sanitizedForPersistence` 纯函数）；读取优先 Keychain、缺失回退旧 JSON 明文并自动迁移后重写清除明文；删除同步删 Keychain；失败不崩溃并回退 JSON 明文。边界：无签名/ad-hoc 环境 Keychain 可能失败（`errSecMissingEntitlement`）→ 明文回退；`Account` 仅有 accessToken 字段，refreshToken 未建模；真机迁移路径待验证 |

## 11. 设置（Settings，S-01~S-24）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| S-01 | 检查更新 / 更新说明 | ✅ | `Features/Settings/UpdateNoticeView.swift`、`Core/Services/UpdateCheckService.swift` | 否 | 四态（检查中/已是最新/发现新版本/检查失败），失败态绝不显示「已是最新」；含 IPA 链接复制与侧载文档 |
| S-02 | 导出日志 | 🟡 | `Features/Settings/DiagnosticsExportView.swift`、`Core/Services/DiagnosticsService.swift` | 否 | 诊断包（launcher+game 日志合并文本）仍仅落 `cacheRoot` 并提示文件名，未弹分享面板；反馈包已接 `ActivityShareSheet` 系统分享；诊断报告复制见 L-10 |
| S-03 | 清空模组缓存 | ✅ | `DiagnosticsExportView.swift` | 否 | 删除 `cacheRoot` 下 `mod-` 前缀文件 |
| S-04 | 语言切换（多语言 / 立即生效） | 🟡 | `Resources/Localizations/{en,zh-Hans}`、`AppConfiguration.preferredLanguageTag` | 否 | 本地化资源随包；无应用内切换入口，`preferredLanguageTag` 未被读取（缺口） |
| S-05 | UI 缩放（6 档） | ✅ | `Core/Utils/UIScale.swift`、`App/ContentView.swift`、`Features/Settings/ThemeSettingsView.swift` | 否 | 75/100/125/150/175/200% → `DynamicTypeSize`（iOS 15 可用）；默认 2=100%；Picker 百分比；断言见 `RuntimeSelfCheckView` |
| S-06 | 主题色（亮/暗/主/辅 4 色）+ 从背景取色 | ✅ | `Core/Models/ThemeSettings.swift`、`Core/Stores/ThemeStore.swift`、`ThemeSettingsView.swift` | 否 | 四色 + `deriveAccent` + WCAG 对比度校正（7:1）；「从背景取色」为纯色推导而非图像采样 |
| S-07 | 主题透明度 / 动画速度 | ✅ | `ThemeSettings.swift`、`Core/Views/ThemeBackgroundView.swift` | 否 | 透明度/动画速度持久化并影响背景渲染 |
| S-08 | 背景图（亮/暗）+ 自定义视频背景 + 音量 | ✅ | `ThemeBackgroundView.swift`、`Core/Views/LoopingVideoBackgroundView.swift` | 否 | 渐变/系统/图片/内置视频四分支；自定义视频与音量控制未做（部分缺口） |
| S-09 | 内置动态壁纸（两款 + 专属配色） | ✅ | `Core/Models/BuiltinWallpaper.swift`、`ThemeBackgroundView.swift`、`ThemeStore.applyBuiltinWallpaper(id:)` | 否 | 两款内置壁纸 + 四色 + 循环静音视频 + 可读性遮罩 |
| S-10 | 光标 / 菜单图标自定义 | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| S-11 | 忽略刘海/全屏输入/允许截图/自动退出/交换菜单 | 🟡 | `Features/Settings/SettingsView.swift`、`AppConfiguration` | 否 | 忽略刘海/允许截图/皮肤模型开关已接；全屏输入、自动退出、交换菜单无入口（缺口） |
| S-12 | 关闭皮肤模型开关 | ✅ | `SettingsView.swift`（`showSkinModel`） | 否 | 开关持久化；首页 3D 预览本身为占位 |
| S-13 | 智能托管 4 开关（自动修复/依赖补全/渲染托管/版本跟随） | 🟡 | `Core/Models/AppConfiguration.swift`（`SmartAssist`）、`RendererSettingsView.swift` | 否 | 渲染托管/版本跟随有开关；自动修复/依赖补全仅有模型字段，无入口（缺口） |
| S-14 | 版本列表源 / 文件下载源 / 下载线程 | 🟡 | `Core/Stores/ConfigStore.updateDownloadPreferences(...)` | 否 | 源/线程可持久化；设置页只展示文本，无可选控件（缺口） |
| S-15 | 设置项分组 / 行级复用 / 作用描述 | ✅ | `Features/Settings/SettingsView.swift` | 否 | `Form` 分组 + 描述文案 + 子页入口 |
| S-16 | 关于页（合规面板 / 构建与签名校验 / 构建哈希 / 官方地址） | ✅ | `Features/Settings/AboutView.swift` | 否 | 合规面板 + FCL-Team 署名 + 官方地址 + 不支持项；IPA 哈希/Commit 校验未做（见 T-13） |
| S-17 | 插件管理页 | ❌ | （无对应实现） | 否 | Android 插件 APK 体系无 iOS 对应，明确不做 |
| S-18 | 全局游戏设置（游戏内菜单卡片） | ⚠️ | `Runtime/RuntimeBridge.swift` | 否 | 游戏内菜单需运行时承载 |
| S-19 | 边缘手势抑制开关（系统手势排除区） | ❌ | （无对应实现） | 否 | Android API 29 专属，iOS 无对应 API |
| S-20 | 快捷输入 / 发送文本 | ⚠️ | `Runtime/InputBridge.swift` | 否 | 游戏内输入桥接依赖运行时 |
| S-21 | 内置文件管理器（含隐藏目录） | ✅ | `Features/Settings/FileBrowserView.swift` | 否 | 浏览 `Application Support/FCL-CE` 目录树 + 隐藏文件开关 |
| S-22 | 内置浏览器缓存 | 🟡 | （无对应实现） | 否 | 未引入 `WKWebView` 缓存（缺口） |
| S-23 | 游戏放大镜 / TTS 复述 | ⚠️ | （无对应实现） | 否 | 游戏内功能，依赖运行时 |
| S-24 | 录音权限请求 | ❌ | （无对应实现） | 否 | iOS 权限模型不同，无对应入口 |

## 12. 联机（Multiplayer，N-01~N-10）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| N-01 | 多人联机教程入口（开房 / 加入） | ✅ | `Features/Multiplayer/MultiplayerHomeView.swift` | **是（v0.3.3.1 更新说明）** | 教程页与入口说明按实际能力改写：红石主机侧隧道由纯 Swift 实现（中继 8080 控制 / 8000 数据 → 本机 `127.0.0.1:游戏端口`）；陶瓦为「iOS 特供兼容模式」（红石中继承载，仅 FCL-CE iOS 互通，非官方 Terracotta 协议，官方陶瓦网络不互通）；保留「启用多人联机（第三方）」开关（`AppConfiguration.thirdPartyMultiplayerEnabled`，旧 JSON 兼容）及诚实说明（第三方开源免费软件 + 遵守法律法规；iOS 特供兼容模式经红石中继转发、并非 P2P 直连、官方 P2P 技术未集成，仅 FCL-CE iOS 用户互通，联机体验取决于中继节点与各参与者网络状况）、红石/陶瓦入口与「导出联机日志」；游戏本体运行仍需运行时 |
| N-02 | 红石联机：局域网开房 / 加入 | ⚠️ | `Core/Services/MultiplayerService.swift`（`hostLAN` / `join`）、`RoomListView.swift` | 否 | 会话记录与地址复制可跑（`MultiplayerSessionStore` 落盘）；实际网络栈（真实开房/进服）依赖游戏运行时，仍 ⚠️ 需真机 |
| N-03 | 红石联机：节点列表（官方 API + 种子节点 + 自定义节点） | ✅ | `Core/Services/HongshiNodeService.swift`、`Core/Stores/RelayNodeStore.swift`、`Features/Multiplayer/RelayNodeListView.swift`、`Features/Multiplayer/HongshiRelayView.swift` | **是（本轮对齐安卓 HongshiRelay）** | 新增官方节点拉取（`URLSession` 请求 `https://hongshi.site/api/server/list`，超时 5 秒，解析 `{"显示名":"地址"}`）；解析失败/超时/空 → 回退内置种子 `hongshi.site:4396`（「官方 (hongshi.site)」）与 `cn.hongshi.site:4396`（「备用 (cn.hongshi.site)」）；默认端口 4396；自定义节点经 `normalizeNode` 校验并置顶；旧示例节点 `relay.fclce.example` 在加载时迁移移除并补齐真实种子（`RelayNodeStore.migrateLegacyNodes` 纯函数）；刷新按钮 + 状态反馈（成功条数 / 回退种子 / 失败原因）+ 空节点提示。边界：只拉列表与测速，不建隧道 |
| N-04 | 红石联机：节点 TCP 测速排序 + 刷新节点 | ✅ | `Core/Services/HongshiNodeService.swift`（`probeLatency` / `probeLatencies` / `sortByLatency`）、`MultiplayerService.probe(node:)`、`RelayNodeListView.swift`、`HongshiRelayView.swift` | **是（本轮补批量探测与刷新）** | `NWConnection` TCP 探测默认端口 4396、超时 1.2 秒（对齐安卓 `PROBE_TIMEOUT_MS`）；刷新时并发探测并按延迟升序排序，不可达（`latencyMs < 0`）排后不丢弃；「刷新官方节点」「测速并排序」入口与结果文案；断言覆盖排序（49 条中的排序/回退断言） |
| N-05 | 红石联机：端口探测 + 隧道启停 + 地址复制 | ✅ | `Core/Services/HongshiWireProtocol.swift`、`Core/Services/HongshiTunnelEngine.swift`、`Core/Services/HongshiTunnelService.swift`、`Core/Services/LocalPortProbe.swift`、`Features/Multiplayer/HongshiRelayView.swift` | **是（v0.3.3.1 纯 Swift 真实隧道）** | **v0.3.3.1 改 ✅**：纯 Swift 原创实现红石中继主机侧协议（不打包 `hongshic`）——`HongshiWireProtocol` 负责 JSON+`0x00` 控制帧编解码/流式分帧、`create_tunnel` 响应（state/port/uuid，缺字段报错）、控制事件（`new_joiner`/`heartbeat`/未知忽略）、数据握手行 `"<uuid> <join_id>\n"` 与 `200` 应答、首包 HTTP/TLS 扫描探测识别；`HongshiTunnelEngine`（Foundation+Network，串行队列）实现控制连接（`节点主机:8080`）、每个 joiner 独立数据连接（`节点主机:8000`）、首包非探测才连 `127.0.0.1:游戏端口` 并双向透传、控制断开失败清理与 `stop()` 全量取消。本地端口探测（62 候选、150ms 并发）；红石页状态行/启停/公网地址（运行态直接取值，可长按/按钮复制）/隧道日志（最近 200 行）/日志解析与诊断。**已验证**：纯函数断言 + CI `Tools/protocol-test` 用 `HongshiTunnelEngine` 对本地模拟中继（`mock_relay.py`）端到端通过（建隧道事件、数据握手、本地游戏端口收到 `ping-from-joiner`、回程 `pong-from-game`）；**边界**：公网节点现场连通与真实 Minecraft 客户端加入仍待真机，节点 4396 仅测速，隧道固定用节点主机名 + 8080/8000 |
| N-06 | 红石联机：失败人话化诊断 | ✅ | `Core/Services/HongshiDiagnostics.swift`、`Features/Multiplayer/HongshiRelayView.swift`、`MultiplayerService.diagnose(logLine:)`、`MultiplayerDiagnosisView.swift` | **是（v0.3.3.1 增加协议失败规则）** | 7 条通用规则 + 空日志兜底 + 未知错误首行截断 80 字加省略号（文案对齐安卓 `HongshiKernel.diagnoseFailure`）；v0.3.3.1 在其之前增加 5 条协议失败人话规则（`create_tunnel rejected`、`malformed create_tunnel response`、`relay refused the data pipe`、`data handshake failed`、`control connection closed`，避免 `relayed refused` 被通用 refused 误归类）；公网地址解析 `parseEndpoint(line:gamePort:)`：先剥 ANSI，匹配 IPv4/域名 + 端口，跳过回环/内网（127.*、10.*、192.168.*、169.254.*、172.16–31.*、localhost/0.0.0.0/::1）与本地游戏端口；红石页提供日志粘贴 → 解析地址与诊断展示 |
| N-07 | alliance / EasyTier 中继 | ⚠️ | `Core/Services/TerracottaService.swift`（EasyTier 状态标注） | 否（仅如实标注） | 官方 alliance / EasyTier 中继未集成（不打包第三方可执行文件），陶瓦页如实标注「EasyTier：未集成（官方陶瓦网络不互通）」，不编造版本号；真实官方 EasyTier 中继需真机 spike，保持 ⚠️（注：iOS 特供兼容模式走红石中继，不使用 EasyTier，见 N-09） |
| N-08 | 自定义服务器地址 | ✅ | `HongshiNodeService.normalizeNode(_:)`、`Features/Multiplayer/RelayNodeListView.swift` | **是（v0.3.3 改用 normalizeNode）** | 纯函数 `normalizeNode`：去 `http(s)://` 前缀与路径、去空白、无端口补 4396、host 不能为空、端口 1...65535、非法返回 nil；添加表单默认端口 4396，非法输入给明确中文提示；自定义节点置顶（`NodeKind.sortRank`：custom 0 / official 1 / seed 2）；仅自定义节点可删除；隧道只使用其主机名（固定 8080/8000） |
| N-09 | Terracotta 第三方联机开关 + 日志分享 | ✅ | `Core/Services/TerracottaRoomCode.swift`、`Core/Services/TerracottaService.swift`、`Features/Multiplayer/TerracottaView.swift`、`Core/Services/MultiplayerLogService.swift`、`Features/Multiplayer/MultiplayerHomeView.swift`、`Core/Models/AppConfiguration.swift`、`Core/Stores/ConfigStore.swift` | **是（v0.3.3.1 iOS 特供兼容模式真实可用）** | **⚠️ 标注：iOS 特供兼容模式，仅 FCL-CE iOS 互通，非官方 Terracotta/EasyTier 协议，官方陶瓦网络不互通。** **v0.3.3.1 改 ✅**：① 邀请码 `TerracottaRoomCode`（纯 Foundation + 自带 CRC32）格式 `FCLI1-<base64url(无填充) 的 host:port>-<CRC32("FCLI1-"+payload) 低 16 位 %04X>`（`payload` 为 base64url(无填充) 的 `host:port`，前缀 `FCLI1-` 参与校验）；支持解码 `FCLI1-…` 与裸 `host:port`；识别官方 `U/…` 等含 `/` 邀请码并明确提示不互通；错误区分空/格式非法/校验不符/官方码/地址非法。② 房主 `startHosting(node:portText:)` 经 `HongshiTunnelService.checkLaunch` → `.hostStarting` → 私有 `HongshiTunnelEngine` 建红石隧道 → `.running(address)` 时编码邀请码 → `.hostOK(code:)` 并记录 `hostAddress`；失败映射 `.relayFailed` + 人话诊断。③ 客人 `join(code:)` / `requestJoin` / `startJoining` 用解码校验 → `.guestConnecting` → `NWConnection` TCP 探测目标（4 秒超时）→ `.guestOK(address:)` / `.exception(.pingHostFail)`；成功态标题「已连到房间地址」仅表示房间地址 TCP 可达，不代表已进入游戏。④ 8 态状态机保留，失败 9 类（官方 6 类文案 + `invalidCode` / `unsupportedOfficialCode` / `relayFailed`）；`backToWaiting()` 停引擎/取消探测/清空地址回 `.waiting`；所有状态变化写 `MultiplayerLogService`。⑤ 元数据如实：「陶瓦兼容层：iOS 特供（红石中继承载，非官方 Terracotta 协议）」「EasyTier：未集成（官方陶瓦网络不互通）」；用户须知与联机首页如实说明经红石中继转发、并非 P2P 直连（官方 Terracotta P2P 技术未集成）。⑥ 视图：节点展示（列表首项；列表为空时提示未选择节点并禁用创建）、端口输入+`LocalPortProbe` 检测、一键创建/加入（无两步多余点击）、邀请码实时解码提示（合法绿/官方码红）、房主成功展示邀请码+公网地址+复制、客人成功展示「已连到房间地址」+地址复制与游戏内直接连接指引、异常人话+返回；离开页面复位活动态。边界：仍不集成官方 Terracotta/EasyTier；真实公网节点与 Minecraft 客户端加入待真机 |
| N-10 | 与账户体系联动（正版/外置凭据传递） | ✅ | `Core/Models/MultiplayerSession.swift`、`RoomListView.swift`（`accountId`） | 否 | 会话关联 `activeAccountIdentifier`（本轮不变） |

## 13. 工具（Controls / Misc，T-01~T-14）

| 编号 | 功能点 | 状态 | iOS 代码位置 | v0.3.3 改动 | 备注（验证方式 / 缺口） |
|---|---|---|---|---|---|
| T-01 | 触控布局编辑器（摇杆/按钮/方向控件） | ✅ | `Features/Controls/TouchLayoutEditorView.swift`、`Core/Models/TouchLayout.swift` | 否 | 归一化坐标画布 + 按钮/方向盘展示 + 属性编辑；拖拽移动未实现 |
| T-02 | 控制布局管理（复制/重命名/删除/排序/组显隐） | 🟡 | `Core/Stores/LayoutStore.swift`、`Features/Controls/ControlPaletteView.swift` | 否 | 复制/删除/按名排序有；重命名缺，拖动排序仅会话内（缺口） |
| T-03 | 控制器仓库（下载/上传/截图） | 🟡 | （无对应实现） | 否 | 未实现（缺口） |
| T-04 | 控制布局分享码 FCLCE1→FCLCE2（GZIP 短码 / 复制） | ✅ | `Core/Services/LayoutShareCodec.swift`、`Features/Controls/LayoutShareView.swift` | 否 | GZIP + URL 安全 Base64；兼容 FCLCE1/FCLCE2 前缀；复制按钮 |
| T-05 | 控制布局转换 FCL↔ZL（含摇杆默认值基准） | ✅ | `LayoutShareCodec.convertToZL(_:)` | 否 | 转换改 `schemaVersion=1` 并规范按钮键符；`sprintThreshold`/`sprintKeycode` 原值保留（自检覆盖） |
| T-06 | 摇杆上滑疾跑 | ✅ | `TouchLayout.swift`（`sprintThreshold` / `sprintKeycode` / `effective*`）、`TouchLayoutEditorView.swift` | 否 | 阈值 10%~100%（clamp，默认 0.8）+ 键值（默认 `leftctrl`，空白回退）；编辑器 Slider + 输入 + 常用候选；断言覆盖 |
| T-07 | 触控事件注入（触摸/键盘/手柄/陀螺仪） | ⚠️ | `Runtime/InputBridge.swift`、`Runtime/CubeInputModel.swift`、`Features/Settings/RuntimeSelfCheckView.swift` | 否 | 事件分发/契约与自检立方体交互已实现；注入游戏依赖运行时 |
| T-08 | 键码映射表（自研） | ⚠️ | `Runtime/KeycodeMap.swift` | 否 | 归一化键符 ↔ GLFW 键码表 + 反查表已实现；注入待真机 |
| T-09 | 仿基岩控制方案 | 🟡 | `TouchLayout.blank` | 否 | 仅空白模板，未提供基岩风格模板集（缺口） |
| T-10 | 执行 Jar 文件 / 运行历史 10 次 / 参数复用 | ⚠️ | `Core/Services/LaunchService.swift`、`Runtime/JvmLauncher.swift` | 否 | 参数预览/复用为纯函数；Jar 执行与 10 次历史依赖运行时 |
| T-11 | 任务管理器 / 下载任务列表 | ✅ | `Features/Download/DownloadTaskPanelView.swift` | 否 | 统一任务面板 + 刷新/清理入口 |
| T-12 | 鸿蒙 / 卓易通容器适配 | ❌ | （无对应实现） | 否 | iOS 无此场景 |
| T-13 | 构建完整性校验（签名指纹 / SHA-256 / Commit） | 🟡 | `Features/Settings/AboutView.swift` | 否 | 仅展示 ad-hoc 签名说明；IPA 哈希/Commit 校验未实现（缺口） |
| T-14 | 应用内更新下载 APK 并安装 | ❌ | （无对应实现） | 否 | iOS 不可自装，改为版本提示 + 侧载文档（见 S-01 / D-04） |

---

## 14. 分域统计表

> 统计口径：按上表 151 行逐行计数（同一行只计一个主状态）。

| 功能域 | 项数 | ✅ | 🟡 | ⚠️ | ❌ |
|---|---:|---:|---:|---:|---:|
| 启动（L） | 12 | 11 | 0 | 1 | 0 |
| 版本（V） | 15 | 7 | 8 | 0 | 0 |
| 下载（D） | 16 | 8 | 8 | 0 | 0 |
| 模组（M） | 15 | 7 | 8 | 0 | 0 |
| 世界（W） | 8 | 5 | 3 | 0 | 0 |
| 蓝图（B） | 5 | 2 | 3 | 0 | 0 |
| 资源包（R） | 4 | 1 | 3 | 0 | 0 |
| 光影（SH） | 11 | 6 | 1 | 4 | 0 |
| 整合包（P） | 8 | 2 | 6 | 0 | 0 |
| 账户（A） | 9 | 6 | 3 | 0 | 0 |
| 设置（S） | 24 | 11 | 7 | 3 | 3 |
| 联机（N） | 10 | 8 | 0 | 2 | 0 |
| 工具（T） | 14 | 5 | 4 | 3 | 2 |
| **合计** | **151** | **79** | **54** | **13** | **5** |

> 说明：上表数字由 151 行表格逐行统计得出（✅ 79 + 🟡 54 + ⚠️ 13 + ❌ 5 = 151）。
> **本轮 v0.4.0 状态变化：3 项 🟡 → ✅**（`V-03` 版本安装器 / `A-02` 微软设备码登录 / `A-04` 外置角色登录与刷新），故统计由 ✅76 / 🟡57 变为 **✅79 / 🟡54**（版本域 6→7，账户域 4→6）。其余 ⚠️/🟡 项不变：`L-01`、`SH-04/09/10/11`、`N-02/N-07`、`T-07/08/10` 等仍 ⚠️，`A-05`（皮肤上传 P1）/`A-06`（3D 动画与皮肤层）/`A-07`（披风管理）仍 🟡。**本轮 ✅ 表示「代码实现完成 + 本地静态审查通过」，不代表云端编译或真机验证通过（本地 Linux 沙箱无 Xcode / `swiftc`）。**
> **本轮 v0.3.4 R1 状态变化：0 项。** R1 只把运行时二进制打进 IPA（含清点与 CI 校验），不接通 JLI / 图形桥 / 输入桥，因此 L-01、SH-04/09/10/11、N-02、N-07、T-07/08/10 等 ⚠️ 项与 M-01、W-01 等 🟡 项**全部保持原状态**，统计仍为 ✅76 / 🟡57 / ⚠️13 / ❌5。R1 的内容见 §17.5。
> 上一轮 v0.3.3.1 状态变化（2 项，历史）：N-05 由 ⚠️ 改为 ✅（纯 Swift 红石主机侧协议真实隧道 + 本地模拟中继回环端到端验证）；N-09 由 🟡 改为 ✅（陶瓦 iOS 特供兼容模式）。

### 本轮 v0.3.4 R1 的移植点对应条目

| 本轮项 | 对应 PRD 编号 | 改动文件 | 状态与边界 |
|---|---|---|---|
| 版本号 0.3.4 / 36 | S-16 | `App/Info.plist` | ✅ 版本号与构建号递增（`0.3.3.1 / 35` → `0.3.4 / 36`） |
| 内置运行时资产（12 项） | 跨域（运行时基础设施；为 L-01 与 SH-04/SH-09/SH-10/SH-11 的前置条件，但不改变这些项的状态） | `.github/workflows/build-ios.yml` | ✅ CI 按固定 URL + 固定 SHA-256 下载并校验 19 次拉取（4 JRE + 3 LWJGL jar + 3 LWJGL natives + 9 渲染器文件），解压到 `runtime-build/runtime/`，打包时整体拷入 `FCL-CE.app/Runtime/`；逐项校验值与落点见 `docs/RUNTIME_ASSETS.md`。**边界：只打包，不加载**——不 `dlopen` 任何 `libjvm`/`libjli`/GL4ES/MetalANGLE/MoltenVK/OSMesa/virgl/LWJGL 符号 |
| 资产静态清单与只读清点 | 跨域 | `Runtime/EmbeddedRuntimeInventory.swift`（新增）、`Features/Settings/RuntimeSelfCheckView.swift` | ✅ `EmbeddedRuntimeCatalog` 恰好 12 项（4 JRE + 3 LWJGL + 5 渲染器），含 id / 版本 / 许可证 / 类别 / 落点 / 必备路径 / 来源 URL；`EmbeddedRuntimeInventoryInspector.inspect()` 递归统计文件数与字节数、校验必备路径、解析 JRE `release` 的 `JAVA_VERSION` 并判定一致性；**只读，不 dlopen、不启动任何进程**；自检页新增「内置运行时资产」卡片（仅在 `reloadAll` 刷新），诚实文案固定包含「未接通 JLI 启动与图形/输入桥，不能进游戏；未真机验证」（后续 R2.1 已接入最小 JLI 启动链路，见 §17.6） |
| 渲染/输入/启动诚实文案同步 | 跨域 | `Runtime/RuntimeBridge.swift`、`Runtime/RuntimeCapability.swift`、`Runtime/RendererPolicy.swift`、`Runtime/DisplayBridge.swift`、`Runtime/JvmLauncher.swift`、`Runtime/JreAssetCatalog.swift`、`Core/Services/RendererCompatRules.swift`、`Core/Services/LaunchService.swift`、`Resources/Rules/renderer_compat.json` | ✅ 全部由「未打包任何二进制」改为「原生库已随包内置（R1），桥接未接通」；`GraphicsTranslationChain.anyBinaryBundled` 如实改为 `true`，但 `integrated` **仍为 `.notIntegrated`**、`DisplayBindingContract.integrationStatus` 仍 `.notIntegrated`、`InputBridge` 仍 `injectionEnabled=false`；`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`（**能力位 ≠ 可运行，禁止静默成功**） |
| 侧载 entitlement 扩展 | 跨域（JIT/JVM 前置） | `FCL-CE.entitlements` | ✅ 新增 `com.apple.developer.kernel.extended-virtual-addressing`、`com.apple.developer.kernel.increased-memory-limit`（JVM 需更大虚拟地址空间与内存上限）；不加 `no-sandbox` 等越权权限；**仅在侧载 / TrollStore + ad-hoc 签名下可能被内核接受，未真机验证** |
| CI 打包后校验 | 跨域（CI） | `.github/workflows/build-ios.yml` | ✅ `Verify embedded runtime in IPA payload`：4 套 JRE 的 `release` `JAVA_VERSION` 一致性（`1.8.0_472` / `17.0.20` / `21.0.8` / `25.0.4`）+ `libjvm.dylib` + `libjli.dylib`（jre8 用 `lib/jli`，17/21/25 用 `lib`）+ 目录数恰好 4；3 套 LWJGL 的 jar + 4 个 natives；9 个渲染器文件；所有 Runtime Mach-O 仅 `arm64`/`arm64e` 且至少 1 个；`Lucida*.ttf` 必须为 0；`Runtime/**` 逐个 `ldid -S`；打印 `Runtime` 文件数/解压大小与 `Payload` 大小 |
| Lucida 专有字体剔除 | 法务（Bigelow & Holmes EULA 红线） | `.github/workflows/build-ios.yml` | ✅ 打包前 `find -type f -iname 'Lucida*.ttf' -delete`（同时清理 `.DS_Store` / `._*`），仍有残留即 `exit 1`；打包后复查数量为 0。**边界：删字体后的 AWT/Swing 字体回退行为未真机验证（当前无 JVM 启动，本版不可观测）** |
| 许可文本与 manifest 随包落盘 | 法务（GPLv2 §3 文本义务的部分履行） | `docs/runtime-assets/`（8 个文本）、`docs/RUNTIME_ASSETS.md`（新增）、`docs/THIRD_PARTY_NOTICES.md`、`.github/workflows/build-ios.yml` | ✅ `Runtime/licenses/` 内含 8 个许可文本 + `THIRD_PARTY_NOTICES.md` + `RUNTIME_ASSETS.md`；`Runtime/runtime-manifest.json`（`schemaVersion=1`、`release="v0.3.4-R1"`、12 条资产 + `renderersTotal`）。**边界：源码等价访问 / ≥3 年书面要约仍未落实（Gate 2 待办）；文件落盘 ≠ 合规通过** |
| 纯函数自检断言 | 跨域 | `Core/Utils/PortingSelfCheck.swift`、`Features/Settings/RuntimeSelfCheckView.swift` | ✅ 第 13 节新增 4 条（清单 12 项与分类、id 唯一与字段非空、`libjli` 路径与 `JAVA_VERSION` 预期、`parseRelease` 解析），断言合计 **175 条**（成功路径实执行口径：`UIScale` 11 + `PortingSelfCheck` 164；`PortingSelfCheck` 共 172 个 `check(` 调用点，其中 8 个失败兜底分支正常不执行） |
| 法务与文档（本梯队尾部补充） | 跨域 | `docs/RUNTIME_ASSETS.md`（新）、`docs/THIRD_PARTY_NOTICES.md`、`docs/legal-openjdk-review.md`（第六节追加）、`README.md`、`docs/BUILD_IPA.md`、`docs/DISTRIBUTION.md`、`Resources/Disclaimers/NON_OFFICIAL.md`、`Runtime/README.md`、`Runtime/Vendor/README.md`、`Runtime/Vendor/JRE/README.md` | ✅ 由「未打包第三方二进制 / JRE 不进 IPA」改为「R1 起 12 项资产随 IPA 内置」；用户 2026-12-26 明确选择「JRE 与渲染器全部内置」**覆盖 Gate 1.5**；GPL-2.0-only 与 GPL-3.0 兼容风险、GPLv2 §3 义务、Gate 1–3 其余项**全部仍待办，风险未消除**；仅侧载、不进 App Store |

> 结论：v0.3.4 R1 是**打包层增量**，不是可玩性增量。JLI 启动链、图形转译桥、输入注入桥、真实 `.minecraft` 安装**全部未接通**；`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false`、`displayChainStatus`/`minecraftChainStatus` 恒 `.codeReadyUnverified`。本清单**不宣称可玩、不宣称真机验证过**；IPA 解压后增加约 500MB 量级（产物名不变：artifact `FCL-CE-IPA`，包内 `FCL-CE.ipa`）。

### 上一轮 v0.3.3.1 的移植点对应条目（历史留档）

| 本轮项 | 对应 PRD 编号 | 改动文件 | 状态与边界 |
|---|---|---|---|
| 版本号 0.3.3.1 / 35 | S-16 | `App/Info.plist` | ✅ 版本号与构建号递增 |
| 红石主机侧线协议（纯 Swift） | N-05 | `Core/Services/HongshiWireProtocol.swift` | ✅ 控制消息 `JSON+0x00` 编码；流式分帧器（粘包/拆包/空帧跳过）；`create_tunnel` 响应（200 提取 port/uuid、非 200 拒绝、缺字段明确报错）；控制事件 `new_joiner`/`heartbeat`/未知；数据握手行；管道应答仅 `200`；HTTP/TLS 扫描探测识别（正常含 `0x00` 不误判）；建隧道日志格式 |
| 红石隧道引擎（真实 TCP 转发） | N-05 | `Core/Services/HongshiTunnelEngine.swift` | ✅ Foundation+Network、串行队列；`节点主机:8080` 控制连接、`节点主机:8000` 每 joiner 独立数据连接、`"<uuid> <join_id>\n"` 握手、10 秒首包超时、非探测才连本机 `127.0.0.1:游戏端口` 双向透传、控制断开/失败清理全部会话、`stop()` 全取消且停后不再触发业务事件；参数可注入；事件统一在串行队列回调。边界：公网节点现场连通需真机 |
| 红石隧道服务与页面 | N-05 / N-06 | `Core/Services/HongshiTunnelService.swift`、`Core/Services/HongshiDiagnostics.swift`、`Features/Multiplayer/HongshiRelayView.swift` | ✅ 状态 `idle/starting/running(address)/failed(reason)`；`checkLaunch` 校验；真实引擎启停；`logs` 保留最近 200 行并在页面展示；运行态公网地址直接展示/长按/按钮复制；协议失败 5 条人话诊断先于旧 7 条规则；删除「内核未集成/只会失败」旧文案 |
| 陶瓦 iOS 特供邀请码 | N-09 | `Core/Services/TerracottaRoomCode.swift` | ✅ 纯 Foundation + 自带 CRC32：`FCLI1-<base64url(host:port)>-<CRC32("FCLI1-"+payload) 低 16 位 %04X>`（payload 为 base64url(host:port)，前缀 `FCLI1-` 参与校验）；编码校验 host/端口；解码支持 `FCLI1-…` 与裸 `host:port`；识别官方陶瓦 `U/…` 等含 `/` 邀请码并提示不互通；错误区分空/格式非法/校验不符/官方码/地址非法 |
| 陶瓦 iOS 特供兼容模式服务与视图 | N-09 | `Core/Services/TerracottaService.swift`、`Features/Multiplayer/TerracottaView.swift` | ✅ 8 态语义保留；房主经私有 `HongshiTunnelEngine` 真实建隧道 → `.hostOK(code)` 记录公网地址；客人解码 + `NWConnection` TCP 探测（4 秒）→ `.guestOK(address)`（标题「已连到房间地址」，仅表示地址 TCP 可达）/ `.pingHostFail`；失败 9 类（官方 6 类 + `invalidCode`/`unsupportedOfficialCode`/`relayFailed`）；`backToWaiting()` 停引擎/取消探测/清空回 `.waiting`；`onDisappear` 复位活动态；节点展示（列表首项；空列表提示未选择节点并禁用创建）、端口检测、实时解码提示、一键创建/加入、复制邀请码/地址、异常人话与返回；用户须知如实说明经红石中继转发、并非 P2P 直连。**醒目标注：iOS 特供兼容模式，仅 FCL-CE iOS 互通，非官方 Terracotta/EasyTier 协议，官方陶瓦网络不互通** |
| 联机首页如实说明 | N-01 / N-09 | `Features/Multiplayer/MultiplayerHomeView.swift` | ✅ 教程与入口说明改为红石真实隧道、陶瓦 iOS 特供兼容模式（仅 iOS 互通）、进入游戏仍需运行时 |
| CI 协议回环自测 | N-05 / N-09 / CI | `Tools/protocol-test/mock_relay.py`、`Tools/protocol-test/main.swift`、`.github/workflows/build-ios.yml` | ✅ 本地模拟中继（控制/数据/游戏端口，`--ports` 写端口 JSON、`--result` 写 `{"ok":true,...}`，失败退出码非 0）；`main.swift` 纯函数断言 + 用 `HongshiTunnelEngine` 端到端验证创建事件/握手/本地游戏端口收到 `ping-from-joiner`/回程 `pong-from-game`；workflow 在 xcodebuild 之前 `swiftc` 编译运行，失败即中止；脚本与产物不进入 App target |
| 纯函数自检断言 | 跨域 | `Core/Utils/PortingSelfCheck.swift`、`Features/Settings/RuntimeSelfCheckView.swift` | ✅ 本轮新增 28 条，断言合计 171 条（按成功路径实执行计：`UIScale` 11 + `PortingSelfCheck` 160；`PortingSelfCheck` 共 168 个 `check(` 调用点，其中 8 个失败兜底分支正常不执行） |

### 上一轮 v0.3.3 的移植点对应条目（历史留档，已按 v0.3.3.1 修正状态结论）

| 本轮项 | 对应 PRD 编号 | 改动文件 | 状态与边界 |
|---|---|---|---|
| 版本号 0.3.3 / 34（历史） | S-16 | `App/Info.plist`（关于页读包内版本，无需改） | ✅ 构建号递增（当前为 0.3.3.1 / 35） |
| 红石节点服务（官方拉取 + 种子回退 + 延迟排序 + 自定义置顶） | N-03 / N-04 / N-08 | `Core/Services/HongshiNodeService.swift`、`Core/Models/RelayNode.swift`、`Core/Stores/RelayNodeStore.swift`、`Features/Multiplayer/RelayNodeListView.swift` | ✅ `URLSession` 拉 `https://hongshi.site/api/server/list`（5 秒超时）→ 解析 `显示名→地址`；失败/空 → 回退种子 `hongshi.site:4396`、`cn.hongshi.site:4396`；`normalizeNode` 纯函数（去 scheme/路径、去空白、补 4396、host 非空、端口 1~65535）；`NWConnection` 探测（4396，1.2 秒）并发批量 + 延迟升序（不可达排后不丢弃）；自定义置顶；旧示例节点 `relay.fclce.example` 加载时迁移移除。边界：仅节点与测速，不建隧道 |
| 红石隧道控制层（v0.3.3 历史；v0.3.3.1 已替换为真实实现） | N-05 | `Core/Services/HongshiTunnelService.swift`、`Core/Services/HongshiWireProtocol.swift`、`Core/Services/HongshiTunnelEngine.swift` | ✅ v0.3.3 时仅校验与降级；**v0.3.3.1 已改为纯 Swift 红石主机侧协议真实隧道**（状态 `idle/starting/running(address)/failed(reason)`、8080 控制 / 8000 数据、`create_tunnel` 地址回填、日志 200 行），本地模拟中继端到端验证通过；公网节点现场连通与真实 Minecraft 加入待真机 |
| 公网地址解析 + 失败诊断 | N-06 | `Core/Services/HongshiDiagnostics.swift` | ✅ `stripANSI`、`parseEndpoint(line:gamePort:)`（IPv4/域名 + 端口，跳过回环/内网与游戏端口）、`isLocal`、`diagnoseFailure`（v0.3.3.1 新增 5 条协议失败规则 + 原 7 规则 + 空日志兜底 + 首行 80 字截断）。边界：不做多行日志自动跟踪 |
| 本地端口探测 | N-05 | `Core/Services/LocalPortProbe.swift` | ✅ 候选端口 `25565 + 25560...25570 + 50000...50050` 去重 62 个；`NWConnection` 每端口 150ms 并发探测；有结果自动填入第一个并提示列表，无结果提示「未发现游戏 LAN 端口（请先在游戏内对局域网开放）」 |
| 红石联机页面 | N-01 / N-03 / N-05 / N-06 | `Features/Multiplayer/HongshiRelayView.swift` | ✅ 节点选择/刷新、端口输入与检测、真实隧道启停与状态行、运行态公网地址复制/长按、隧道日志区、日志粘贴解析与诊断、如实能力说明 |
| 陶瓦联机控制层（v0.3.3 历史；v0.3.3.1 iOS 特供兼容模式） | N-09 / N-07 | `Core/Services/TerracottaRoomCode.swift`、`Core/Services/TerracottaService.swift`、`Features/Multiplayer/TerracottaView.swift` | ✅ **陶瓦 iOS 特供兼容模式（仅 FCL-CE iOS 互通，非官方 Terracotta/EasyTier 协议，官方陶瓦网络不互通）**：8 态状态机 + 真实红石中继承载开房 + `FCLI1` 邀请码 + 客人 TCP 探测（4 秒）+ 9 类失败人话 + 异常/返回复位；元数据「陶瓦兼容层：iOS 特供（红石中继承载，非官方 Terracotta 协议）」「EasyTier：未集成（官方陶瓦网络不互通）」 |
| 第三方联机开关 + 联机日志导出 | N-09 / N-01 | `Core/Models/AppConfiguration.swift`、`Core/Stores/ConfigStore.swift`、`Core/Services/MultiplayerLogService.swift`、`Features/Multiplayer/MultiplayerHomeView.swift` | ✅ 开关 `thirdPartyMultiplayerEnabled: Bool?`（可选字段保旧 JSON）+ 用户须知；`logs/multiplayer.log` 记录操作事件；导出合并 `logs/launcher.log` 尾部（≤32KB/≤400 行）落 `Paths.tempRoot` 后弹 `ActivityShareSheet`，无日志明确失败；首页新增红石/陶瓦入口与如实说明 |
| 纯函数自检断言 | 跨域 | `Core/Utils/PortingSelfCheck.swift`、`Features/Settings/RuntimeSelfCheckView.swift` | ✅ v0.3.3 新增 45 条（旧记 49 条为误计）；v0.3.3.1 再新增 28 条，断言合计 171 条（按成功路径实执行计：`UIScale` 11 + `PortingSelfCheck` 160；`PortingSelfCheck` 168 个调用点含 8 个失败兜底分支不执行） |

### 上一轮 v0.3.2 的移植点对应条目（历史留档）

| 本轮项 | 对应 PRD 编号 | 改动文件 | 状态与边界 |
|---|---|---|---|
| 版本号 0.3.2 / 33 | S-16 | `App/Info.plist`（关于页读包内版本，无需改） | ✅ 构建号递增 |
| 世界游戏规则管理 + 完整 NBT 读写/gzip 写回 | W-01（扩展，对应安卓 v0.3.2） | `Core/Utils/NBTCodec.swift`、`Core/Utils/GzipCodec.swift`、`Core/Services/GameRulesService.swift`、`Features/Manage/WorldGameRulesView.swift`、`Features/Manage/WorldListView.swift` | ✅ 45 条规则（分组/类型/默认值/中文名对齐安卓）、未知键保留与类型推断、变更键只替换对应 StringTag、NBT→gzip→压缩自检→`level.dat.bak`→原子替换；缺失/gzip 或 NBT 失败/缺 GameRules 给空态并禁用保存。边界：不提供「恢复默认」批量按钮；`COMPRESSION_ZLIB` 运行时 inflate 待真机；不做 region 校验 |
| 资源包目录真实扫描 | R-01（兼 R-02） | `Core/Services/ResourcePackScanner.swift`、`Core/Utils/ArchiveService.swift`（`listEntries`）、`Core/Stores/ResourcePackStore.swift`、`Core/Models/ResourcePack.swift`、`Features/Manage/ResourcePackListView.swift` | ✅ 目录 + zip 扫描、`pack.mcmeta` 解析、图标仅标注、合并保序保留启用状态、空目录提示。边界：仅读 `pack.mcmeta`，不解析 pack.png 图像 |
| 光影包目录真实扫描 | SH-01（兼 SH-02） | `Core/Services/ShaderPackScanner.swift`、`Core/Stores/ShaderPackStore.swift`、`Core/Models/ShaderPack.swift`、`Features/Manage/ShaderPackListView.swift` | ✅ 目录 + zip 扫描、shaders 结构判定、`profile.*` 展示名、iris/OptiFine/缺目录提示。边界：只读结构与语言文件，不解析 GLSL、不渲染 |
| 渲染器兼容规则库真实读取（6 条） | SH-05 | `Resources/Rules/renderer_compat.json`、`Core/Services/RendererCompatRules.swift`、`Features/Settings/RendererSettingsView.swift` | ✅ Bundle 加载 + 静态兜底 + 命中/回退 + 设置页展示 note/推荐标记。边界：不驱动真实渲染后端 |
| 日志实时尾部轮询 | L-05 | `Core/Services/DiagnosticsService.swift`（`LogTailReader` / `logTail`）、`Features/Launch/CrashDiagnosisView.swift` | ✅ 0.8 秒增量读取、截断/轮转从头读、截尾 500 行、开始/暂停 + 状态文案、离开页面停止。边界：整文件读取后切片，非文件监听 |
| 账户凭据迁移 Keychain | A-09 | `Core/Services/KeychainStore.swift`、`Core/Stores/AccountStore.swift` | ✅ Keychain 主存 + JSON 置空 + 旧明文自动迁移 + 降级回退。边界：无签名环境 Keychain 可能失败；refreshToken 未建模 |
| 纯函数自检断言 | 跨域 | `Core/Utils/PortingSelfCheck.swift`、`Features/Settings/RuntimeSelfCheckView.swift` | ✅ 本轮新增 44 条，断言合计 98 条（`UIScale` 11 + `PortingSelfCheck` 87） |

### 上一轮 v0.3.1 的移植点对应条目（历史留档）

| 本轮项 | 对应 PRD 编号 | 改动文件 | 状态与边界 |
|---|---|---|---|
| 版本号 0.3.1 / 32 | S-16 | `App/Info.plist`（关于页读包内版本，无需改） | ✅ 构建号递增 |
| 稳定配置快照回退真正生效 | L-08 | `Core/Models/LaunchSnapshot.swift`、`Core/Stores/LaunchSnapshotStore.swift`、`Core/Stores/ConfigStore.swift`、`Core/Services/SnapshotRollbackService.swift`、`Features/Launch/CrashDiagnosisView.swift`、`Features/Launch/LaunchView.swift` | ✅ 旧快照 JSON 兼容；空快照/坏值/写盘失败明确失败 |
| 诊断与反馈闭环 | L-09、L-10（兼 S-02） | `Core/Services/DiagnosticsService.swift`、`Features/Settings/DiagnosticsExportView.swift`、`Features/Launch/CrashDiagnosisView.swift` | ✅ 反馈包弹系统分享；诊断报告纯函数 + 剪贴板复制 |
| 模组清单本地解析 | M-05（兼 M-01） | `Core/Services/ModManifestParser.swift`、`Core/Utils/ArchiveService.swift`、`Core/Stores/ModStore.swift`、`Features/Manage/ModListView.swift`、`Features/Manage/ModDependencyView.swift` | ✅ 纯函数解析 5 类清单；jar 读取 deflate 运行时正确性待真机；增量加载与实机下载未做 |
| 导出模组清单到剪贴板 | M-09 | `Features/Manage/ModListView.swift` | ✅ 空列表明确提示 |
| Java 智能推荐 UI 入口 | V-13 | `Core/Services/JavaRecommendationService.swift`、`Core/Models/LaunchOptions.swift`、`Features/Versions/VersionSettingsView.swift` | ✅ 目标版本推荐 + 已配置主版本警告；本机 JRE 档案清单未接入 |
| 世界目录真实扫描 + level.dat 解析 | W-01 | `Core/Services/WorldScanner.swift`、`Core/Models/WorldInfo.swift`、`Core/Stores/WorldStore.swift`、`Features/Manage/WorldListView.swift` | ✅ 扫描 + gzip/NBT 解析 + 回退目录名 + 来源区分；inflate 待真机 |
| 纯函数自检断言 | 跨域 | `Core/Utils/PortingSelfCheck.swift`、`Features/Settings/RuntimeSelfCheckView.swift` | ✅ 断言总数 51 条（`UIScale` 11 + `PortingSelfCheck` 40），本轮新增 24 条 |

### 上一轮 v0.3.0 的移植点（历史留档）

| 上一轮项 | 对应 PRD 编号 | 文件 |
|---|---|---|
| 版本号 0.3.0 / 31 + 关于页读包内版本 | S-16、L-09 | `App/Info.plist`、`Features/Settings/AboutView.swift`、`Core/Services/FeedbackBundleService.swift` |
| UI 缩放 6 档真正生效 | S-05 | `Core/Utils/UIScale.swift`、`Core/Models/ThemeSettings.swift`、`App/ContentView.swift`、`Features/Settings/ThemeSettingsView.swift` |
| 摇杆上滑疾跑阈值与键值 | T-06、T-05、T-04、T-01 | `Core/Models/TouchLayout.swift`、`Core/Services/LayoutShareCodec.swift`、`Features/Controls/TouchLayoutEditorView.swift` |
| 世界导出 + 系统分享面板 | W-02 | `Core/Views/ActivityShareSheet.swift`、`Features/Manage/WorldListView.swift` |
| 整合包导出真实分享 | P-04 | `Features/Manage/ModpackListView.swift`、`Core/Views/ActivityShareSheet.swift` |

---

## 15. 剩余缺口 Top 12（按影响面排序）

1. **官方陶瓦 / EasyTier 网络不互通**（N-07）：官方 Terracotta 依赖 EasyTier / TUN（iOS 无 VPNService，且不打包第三方可执行文件），官方 alliance / EasyTier 中继未集成；本版多人联机可用的是**纯 Swift 红石中继隧道**（N-05 ✅）与陶瓦 **iOS 特供兼容模式**（N-09 ✅，仅 FCL-CE iOS 互通，非官方协议，官方陶瓦网络不互通）。边界：公网节点现场连通与真实 Minecraft 客户端加入仍待真机验证；游戏本体运行仍需运行时。
2. **版本安装链路仍是占位**（V-03/V-04/V-05/V-07）：清单 URL 含 `placeholder`，加载器只合成元数据；无法真正装出一个可切换的版本。这是「版本域」最大的功能缺口。
3. **下载页条目仍为示例数据**（D-01/D-12/D-13/P-01/M-01）：`SourceCatalogService.sampleEntries()` 只返回 2 条示例；真实数据源（Mojang / Modrinth / CurseForge）未接入。
4. **模组扫描无增量加载**（M-01）：`mods/` 扫描为每次全量合并索引（资源包/光影本轮已改为真实目录扫描，但同样为全量）。
5. **微软 OAuth 令牌交换未完成**（A-02）：`AuthService` 仅 `ASWebAuthenticationSession` 起停，Xbox Live / Minecraft token 交换为 TODO。
6. **模组/整合包依赖自动下载未接线**（M-06/D-09/P-03）：缺失前置能算出来，但没有真的入下载队列。
7. **重试与地区策略缺失**（D-05/D-06/D-07/D-16）：无 6 次/4 次重试、无并发实测测速、无大陆地区自动切源。
8. **多语言切换无入口**（S-04）：`preferredLanguageTag` 未被读取，资源仅有 en/zh-Hans。
9. **启动器完整性校验未做**（T-13）：无 IPA 哈希/Commit 校验。
10. **动画/自定义视频背景与图标自定义**（S-08/S-10）：只有静态图分支，没有自定义视频与音量；无菜单图标/光标自定义入口。
11. **资源包/光影包图标与渲染未接**（R-04/SH-02）：`pack.png` 仅标注不解析（图标不显示），光影不注入渲染、下载源未接。
12. **账户 refreshToken 与真机 Keychain 迁移未验证**（A-09 边界）：`Account` 仅 accessToken；无签名环境 Keychain 可能失败并回退 JSON 明文。

## 16. 运行时待真机清单（⚠️ 项汇总，共 13 项）

⚠️ 项逐条对应（共 13 项，与表格一致）：

| 领域 | 待真机项 | 数量 | 说明 |
|---|---|---:|---|
| 启动 | L-01 | 1 | JVM 参数拼装已就绪；R2.1 起内置 JRE 进入 JNI/JLI 自检链路（未真机验证）；真实游戏启动仍待接通图形/输入桥后由 `RuntimeBridge.start()` 承载 |
| 光影 | SH-04 / SH-09 / SH-10 / SH-11 | 4 | GL4ES/VirGL/Zink/Vulkan 后端执行、Vulkan 设备探测、自定义驱动加载、游戏内全屏/帧率 |
| 设置 | S-18 / S-20 / S-23 | 3 | 游戏内菜单、输入桥接、放大镜/TTS |
| 联机 | N-02 / N-07 | 2 | 局域网开房/加入（真实网络栈）；官方 alliance / EasyTier 中继未集成（iOS 特供兼容模式走红石中继，不使用 EasyTier） |
| 工具 | T-07 / T-08 / T-10 | 3 | 触控/键盘/手柄/陀螺仪注入、键码映射注入、Jar 执行与运行历史 |
| **合计** | — | **13** | — |

> 另：N-05 已改 ✅（纯 Swift 红石主机侧协议 + CI 本地模拟中继回环端到端通过），但**公网节点现场连通、真实 Minecraft 客户端经隧道加入、真机 NWConnection 行为**仍需真机确认，不计入 ⚠️ 统计；陶瓦 iOS 特供兼容模式（N-09 ✅）的真实公网开房/加入同样以真机为准。

> 另：模组加载执行（M-01 等）与 `level.dat` NBT 解析（W-01 等）虽在表中记为 🟡（启动器层数据/扫描能力缺口），其「真实生效」同样需真机运行时，但主状态按启动器层缺口计 🟡。

> 结论：**本轮交付的是启动器层 + 已内置的运行时二进制（R1）+ 内置 JRE 的 JNI/JLI 自检链路（R2.1，未真机验证），云端 macOS 编译与打包后校验可验证；「进游戏」仍依赖接通游戏启动 + 图形桥 + 输入注入并真机验证，本清单不宣称可玩。**

---

## 17. 安卓 v0.3.0（FCL 上游 1.3.5.4 + 后续提交）iOS 侧对照

安卓 v0.3.0 同步了上游 FCL 的 8 项修复/改进。逐项给出 iOS 对等状态：

| # | 安卓 v0.3.0 上游同步项（上游 commit） | iOS 对等状态 | iOS 依据 / 缺口 |
|---|---|---|---|
| 1 | 版本数据更新：`assets/game/versions.txt` 追加 14 条（`bd9db94`） | 🟡 未对等 | iOS 无内置版本目录数据；版本列表来自本地实例索引（`ProfileStore`），安装页手输版本号（`VersionInstallView`）；远端 `version_manifest_v2` 拉取函数存在（`DownloadService.fetchCatalog`）但未被 UI 调用 |
| 2 | 版本列表贴顶时新增条目不可见：筛选变化后回到顶部（`599cf8d`） | 🟡 未对等 | `VersionListView` 为 SwiftUI `List`，无显式 `scrollTo` 复位逻辑；iOS 侧「筛选结果变化」的滚动位置依赖系统默认行为，无回归断言 |
| 3 | #2107 详情页请求失败错误态被 loading 覆盖（`34bf3e4`） | 🟡 部分对等 | iOS 侧没有远端模组/版本详情页（目录为示例数据，无请求态）；**错误态纪律**已在 `UpdateNoticeView` 落地（四态，失败态绝不显示「已是最新」）并有 `UpdateCheckPolicy.assertions()` 覆盖 |
| 4 | #2096 首页皮肤预览 EGL 重建与帧循环恢复（`dd959f6`） | ⚠️ 不适用（机制）+ 🟡 缺口（体验） | iOS 用 SceneKit 而非 EGL，无 `releaseRenderThread` / 0 尺寸 NaN 投影问题；但 `SkinPreviewView` 纹理传入为 nil（占位角色），真实皮肤预览仍未接入（见 A-06） |
| 5 | #2115 游戏内日志窗口 RecyclerView 重写（`d2e6fea`） | ⚠️ 依赖运行时 | 游戏内日志窗口属运行时承载；iOS 侧只有启动器日志/诊断页（`CrashDiagnosisView`、`DiagnosticsService`），无游戏内日志窗口 |
| 6 | 移除返回桌面 Intent（`8756404`） | ❌ iOS 不适用 | Android `finishAffinity()` / `DEVICE_POWER` 权限问题仅 Android 存在 |
| 7 | #2122/#2124 下载页切换后分页状态与结果错乱（`6bd5606`） | 🟡 未对等 | iOS 下载页目前无分页/搜索请求竞态（目录为示例数据、`DownloadService` 为单一队列）；接入真实数据源时需补请求守卫（等价 `searchRequestId`）与分页隔离 |
| 8 | #2099 native 致命错误转发到游戏日志（`c3080bb`） | ⚠️ 依赖运行时 | `crash_log_hook.c` 属 native 层；iOS 侧可用信号处理 + `stderr` 重定向到日志替代，但需真机 spike，本轮未实现 |

> 结论：安卓 v0.3.0 的 8 项上游同步中，**没有一项可以直接「搬代码」**：3 项属 Android/运行时专属（#2115、返回桌面、#2099 待真机替代），2 项依赖 iOS 侧尚未存在的远端详情/分页状态机（#2107、#2122），2 项涉及列表滚动与版本数据源（`599cf8d`、`bd9db94`），1 项与 EGL 无关但暴露皮肤预览占位缺口（#2096）。iOS 本轮按自身节奏完成启动器层 5 项移植（UI 缩放、疾跑阈值/键值、世界导出、整合包导出分享、版本号与关于页），未宣称与安卓 v0.3.0 逐条对等。

---

## 17.1 安卓 v0.3.1 iOS 侧对照

安卓 v0.3.1 聚焦蓝图域修复（蓝图收藏类型映射、分类解包、预置 schematic 重置分页、改名补后缀、单源路由）。iOS 侧当前只有本地蓝图索引（`Core/Stores/BlueprintStore.swift`、`Features/Manage/BlueprintListView.swift`：后缀识别/zip 解包导入/收藏切换/删除），**没有远程蓝图收藏与分类体系**，逐项对等状态如下：

| # | 安卓 v0.3.1 修复项 | iOS 对等状态 | iOS 依据 / 缺口 |
|---|---|---|---|
| 1 | 蓝图收藏被存成 MOD 的类型映射 bug（`favoriteType()` 缺 BLUEPRINT） | ❌ 无对应机制 | iOS 无远程收藏类型枚举（`Blueprint.isFavorite` 是本地索引布尔值，`BlueprintStore.toggleFavorite` / `BlueprintListView` 正常），不存在 MOD/BLUEPRINT 混存问题 |
| 2 | 新增共享映射 `DownloadFavoriteTypeMapping.kt` | ❌ 无对应实现 | iOS 下载页为示例数据（`SourceCatalogService.sampleEntries()`），无收藏分类映射；接真实数据源时再建统一映射 |
| 3 | 旧收藏若为 MOD 且 CF classId=17 自动按蓝图打开并纠正（`FavoriteManager.repairType`） | ❌ 无对应实现 | iOS 无持久化远程收藏与 CF classId 字段，无需数据迁移；本地蓝图条目导入即归蓝图列表 |
| 4 | 世界/蓝图 CF 分类筛选 `CategoryIndented` 未解包导致分类无效 | 🟡 未接（当前无缺口） | iOS 下载页分类/搜索为示例条目上的本地 `filter`，未请求 CF 分类树；接真实 CF 数据源时需同样处理分类解包 |
| 5 | 蓝图预置 schematic 时重置 `pageOffset` | 🟡 未接（无分页状态） | iOS 下载页无分页状态机；后续接分页时需在预置条件变化时重置偏移 |
| 6 | 蓝图改名漏后缀自动补回 | 🟡 缺口（B-01） | iOS 蓝图管理尚未支持重命名（B-01 🟡 已列缺口），无此 bug 面；后续补重命名时需保证后缀不丢 |
| 7 | 单源模式非 CF 条目不再路由到 null 聚合仓库 | ❌ 无对应实现 | iOS 无 CF/单源仓库切换与 null 聚合仓库路由；下载源仅为镜像候选（`DownloadMirrorService`） |

> 结论：安卓 v0.3.1 的 7 项修复均属安卓远程收藏/分类/分页/仓库路由链路，iOS 侧对应模块尚未实现（示例数据 + 本地索引），**没有可搬运的代码**；iOS 本轮按自身节奏完成启动器层 6 项移植（见 §14），并保持蓝图域 🟡 现状（B-01 🟡 / B-05 🟡：收藏有，一键跳下载页缺）。

---

## 17.2 安卓 v0.3.2（世界游戏规则管理）iOS 侧对照

安卓 v0.3.2 新增世界详情页底部「游戏规则管理」入口与 `GameRulePage`（分组展示 45 条规则、
布尔开关 + 整数校验、未知键类型推断与保留、恢复默认、页面内返回按钮）、`GameRuleNbt`
（只替换目标 StringTag 写回、失败回滚并 Toast）、`GameRules.kt` 纯逻辑与中英文本地化
（versionCode 33 / 0.3.2）。

| 能力点 | 安卓 v0.3.2 | iOS v0.3.2 对等状态 | iOS 依据 / 差异（诚实边界） |
|---|---|---|---|
| 游戏规则管理入口 | 世界详情页底部「游戏规则管理」入口 | ✅ 对等 | `WorldListView` 每个世界行新增「游戏规则」按钮 → `WorldGameRulesView`（sheet + 页面内「关闭」返回按钮） |
| 规则表（45 条 / 分组 / 类型 / 默认值 / 范围） | `GameRules.kt` `GameRuleDefinitions` | ✅ 对等（id/类型/默认值/范围/分组一致） | `GameRulesService.rules`（45 条，6 分组，中文名）；纯 Swift 实现，未复制 Kotlin 代码 |
| 布尔开关 / 整数校验 | `FCLSwitch` + `IntegerError`（EMPTY/NOT_INTEGER/OUT_OF_RANGE） | ✅ 对等 | Toggle + 数字键盘 TextField；`validateInteger` 返回 `empty/notInteger/outOfRange`，实时校验并在保存前全量复校验，非法禁用保存 |
| 未知规则键推断与保留 | `GameRuleNbt.unknownKeys` + `GameRuleLogic.inferType` | ✅ 对等 | 未知 StringTag 键可编辑（仅接受 true/false 或整数），非 String 标签只读列出并原样写回；条目顺序与值保持 |
| 写回方式 | `GameRuleNbt` 只替换目标 StringTag，gzip 写回 `level.dat`，失败回滚 + Toast | ✅ 同思路（实现为完整 NBT 树往返 + 先写临时文件原子替换） | `GameRulesService.save`：变更键只替换对应 StringTag → NBT 序列化 → gzip → 压缩自检 → 先落 `level.dat.bak`（保留最新一份）→ 原子替换 `level.dat`；失败返回明确原因且原文件不被破坏 |
| 恢复默认 | 有「恢复默认」按钮（批量写默认值） | ❌ 未提供 | iOS 仅展示每条规则默认值与「未写入按默认显示」提示，需用户逐项改回；本清单如实标注差异 |
| 本地化 | 中/英文字符串资源 | 🟡 界面中文硬编码 | iOS 页面文案为简体中文硬编码（与现有启动器页面一致），未接 `Localizable.strings`（S-04 同类缺口） |
| 交互细节 | 即时提交/离开页前提交挂起编辑 | ✅ 等价 | iOS 采用显式「保存到 level.dat」按钮；保存成功后重读 `level.dat` 并调用 `WorldStore.scanDirectory` 刷新索引（合并式不丢条目） |

> 结论：安卓 v0.3.2 的游戏规则管理在 iOS 侧**已实现同等核心能力**（入口、45 条规则、布尔/整数编辑与校验、未知键保留、gzip 写回与失败不破坏原文件），差异仅「恢复默认」按钮与本地化资源，已在上表与本清单逐项标注。

---

## 17.3 安卓 v0.3.3 iOS 侧对照

安卓 v0.3.3 为 **版本号对齐版**（v0.3.2 → v0.3.3 / versionCode 34），APK 内容与 v0.3.2 功能一致
（无功能改动；APK `/workspace/FCL-CE-0.3.3.apk`，333,835,079 字节，
SHA-256 `b9d2291b8577c524b030f58e150614b36c2e99960012433c35f60c1789adbe38`；安卓单测 18 类 / 116 项 / 0 失败）。

但 FCL-CE iOS 侧本轮按自身节奏同步了安卓既有的「多人联机（红石 + 陶瓦）」启动器层能力（对齐安卓
`HongshiRelay` / `HongshiKernel` / `HongshiDialog`、`TerracottaState` / `Terracotta` / `MultiplayerDialog` /
`MultiplayerUI` 与 `terracotta_*`、`hongshi_*` 文案），逐项对等状态如下：

| 能力点 | 安卓实现（只读参考） | iOS 对等状态 | iOS 依据 / 差异（诚实边界） |
|---|---|---|---|
| 官方节点拉取 + 超时 + 种子兜底 | `HongshiRelay.fetchNodes`（`NODE_LIST_URL`，5 秒超时，`SEED_NODES`） | ✅ 对等 | `HongshiNodeService.fetchOfficialNodes`（`URLSession`，5 秒超时）；`parseOfficialNodes` 解析 `{"显示名":"地址"}`；失败/空 → `resolveNodes` 回退 `hongshi.site:4396` / `cn.hongshi.site:4396` |
| 节点 TCP 延迟排序（不可达排后） | `HongshiRelay.sortByLatency` / `probeLatency`（4396 / 1200ms） | ✅ 对等 | `probeLatency`（`NWConnection`，4396，1.2 秒）+ `probeLatencies` 并发批量 + `sortByLatency` 纯函数（不可达排后不丢弃） |
| 自定义节点置顶 | `fetchNodes` 把 `自定义 (<addr>)` 放最前 | ✅ 对等 | `NodeKind.sortRank`（custom 0 / official 1 / seed 2）在 `RelayNodeStore.list()` 排序；自定义地址经 `normalizeNode` 校验 |
| 自定义地址宽松解析 | `HongshiRelay.normalizeNode`（去 scheme/路径） | ✅ 对等并加强 | 另校验 host 非空、无端口补 4396、端口 1...65535（非法返回 nil） |
| 端口探测（LAN 已开放） | `HongshiKernel.detectOpenGamePorts`（25565 + 25560~25570 + 50000~50050） | ✅ 对等 | `LocalPortProbe.candidatePorts()`（去重 62 个）+ 并发 `NWConnection` 探测（每端口 150ms）；有结果回填第一个 |
| 隧道启动（`hongshic`） | `HongshiKernel.start`（`-t node -p port --game-host 127.0.0.1`）+ `HongshiDialog` 状态/地址 | ✅ 纯 Swift 协议实现（v0.3.3.1） | `HongshiTunnelEngine` + `HongshiWireProtocol` 原创实现红石主机侧协议（8080 控制 / 8000 数据 → 本机 `127.0.0.1:游戏端口`），不打包 `hongshic`；`HongshiTunnelService` 状态 `idle/starting/running(address)/failed(reason)`；本地模拟中继回环端到端通过；公网节点与真实客户端待真机 |
| 公网地址解析 | `HongshiRelay.parseEndpoint` / `isLocal` | ✅ 对等 | `HongshiDiagnostics.parseEndpoint`（剥 ANSI、IPv4/域名 + 端口、跳过回环/内网与游戏端口）+ `isLocal` |
| 失败人话诊断 | `HongshiKernel.diagnoseFailure`（7 规则 + 80 字截断） | ✅ 对等 | `HongshiDiagnostics.diagnoseFailure`（中文文案对齐安卓，空日志兜底） |
| 陶瓦状态模型 | `TerracottaState`（8 态 + Exception 6 类型） | ✅ 模型对等 | `TerracottaState`（8 态）+ `TerracottaFailure`（官方 6 类文案 + `invalidCode` / `unsupportedOfficialCode` / `relayFailed` 共 9 类） |
| 陶瓦开房 / 加入流程 | `Terracotta` + `TerracottaVPNService` + `MultiplayerDialog` | ✅ iOS 特供兼容模式（非官方协议） | `TerracottaService` 房主经私有 `HongshiTunnelEngine` 建红石隧道 → `.hostOK(code)`；客人 `TerracottaRoomCode` 解码 + `NWConnection` TCP 探测 4 秒 → `.guestOK(address)`（仅房间地址 TCP 可达）/ `.pingHostFail`；**仅 FCL-CE iOS 互通，非官方 Terracotta/EasyTier 协议，官方陶瓦网络不互通** |
| 邀请码输入校验 | `Terracotta.parseRoomCode`（识别 legacy / PCL2CE / scaffolding） | ✅ iOS 特供码（不互通官方码） | `TerracottaRoomCode`：`FCLI1-<base64url(host:port)>-<CRC32 低 16 位 %04X>` 编解码 + 校验；支持裸 `host:port`；官方 `U/…` 等含 `/` 邀请码明确提示不互通；错误区分空/格式/校验/官方码/地址 |
| 用户须知与开关 | `terracotta_confirm` / `terracotta_status_uninitialized_desc` | ✅ 对等（诚实表述） | 联机首页「启用多人联机（第三方）」开关（`AppConfiguration.thirdPartyMultiplayerEnabled`，旧 JSON 兼容）+ 须知文案：保留第三方开源免费软件与遵守法律法规提示，并如实说明 iOS 特供兼容模式经红石中继转发、并非 P2P 直连（官方 P2P 技术未集成）、仅 FCL-CE iOS 用户互通；未开启时陶瓦页给出提示并禁用操作 |
| 内核元数据 | `Terracotta.getMetadata`（Terracotta / EasyTier 版本） | 🟡 诚实标注 | 不编造版本号：显示「陶瓦兼容层：iOS 特供（红石中继承载，非官方 Terracotta 协议）」「EasyTier：未集成（官方陶瓦网络不互通）」 |
| 日志导出分享 | `terracotta_export_log_share`（Multiplayer Core log） | ✅ 启动器层 | `MultiplayerLogService`：`logs/launcher.log` 尾部 + `logs/multiplayer.log` 操作记录合并落 `Paths.tempRoot` → `ActivityShareSheet`；无日志明确失败 |

> 结论（v0.3.3.1 更新）：安卓 v0.3.3 本身无功能改动（仅版本号 0.3.3 / 34）；iOS 在 v0.3.3 启动器层基础上，
> v0.3.3.1 将多人联机做成**真正可用**：红石主机侧协议由纯 Swift 原创实现并经本地模拟中继端到端验证（N-05 ✅），
> 陶瓦以「iOS 特供兼容模式」复用红石中继实现开房/加入（N-09 ✅，**仅 FCL-CE iOS 互通，非官方 Terracotta/EasyTier
> 协议，官方陶瓦网络不互通**）；节点/测速/端口探测/地址解析/失败诊断/日志导出保持真实可用。
> 仍需真机确认的边界：公网节点现场连通、真实 Minecraft 客户端经隧道加入、游戏本体运行时（JVM/Metal/JIT/输入注入）。

---

## 17.4 v0.3.3.1 iOS 特供版（多人联机真正可用）对照

| 能力点 | v0.3.3.1 实现 | 验证方式 / 诚实边界 |
|---|---|---|
| 红石主机侧协议 | `Core/Services/HongshiWireProtocol.swift`：控制消息 `JSON+0x00`、流式分帧（粘包/拆包/空帧）、`create_tunnel` 响应（200/拒绝/缺字段）、控制事件（`new_joiner`/`heartbeat`/未知）、数据握手行、管道应答 `200`、HTTP/TLS 扫描探测识别 | ✅ 纯函数断言（自检 14 条 + CI `main.swift` 断言）；按主理人本地模拟中继逐帧实测行为原创实现，不打包 `hongshic` |
| 红石隧道引擎 | `Core/Services/HongshiTunnelEngine.swift`：仅 Foundation+Network、串行队列、控制连接保持、每 joiner 独立数据连接、首包非探测才连 `127.0.0.1:游戏端口` 双向透传、首包超时 10 秒、控制断开失败清理、`stop()` 全取消 | ✅ CI `Tools/protocol-test` 本地模拟中继端到端通过（创建事件、`<uuid> <join_id>\n`、游戏端口收到 `ping-from-joiner`、回程 `pong-from-game`）；边界：真实公网节点与真实 Minecraft 客户端加入待真机 |
| 红石控制层与页面 | `HongshiTunnelService`（`idle/starting/running(address)/failed(reason)`、`logs` 200 行、真实引擎启停、协议失败诊断）、`HongshiRelayView`（状态/按钮/日志区/运行态地址复制） | ✅ 状态语义与校验断言；页面按真实状态展示，删除旧「未集成」文案 |
| 陶瓦 iOS 特供兼容模式 | `TerracottaRoomCode`（`FCLI1-<base64url(host:port)>-<CRC32("FCLI1-"+payload) 低 16 位 %04X>`，payload 为 base64url(host:port)、前缀参与校验）+ `TerracottaService`（房主红石隧道 → `hostOK(code)`；客人解码 + TCP 探测 4 秒 → `guestOK(address)`/`pingHostFail`，成功标题「已连到房间地址」仅表示地址 TCP 可达）+ `TerracottaView`（节点/端口检测/邀请码实时提示/一键创建加入/复制/异常/返回复位；空节点提示未选择并禁用创建） | ✅ 房间码往返/篡改/官方码/裸地址断言 + 状态机断言；**醒目标注：仅 FCL-CE iOS 互通，非官方 Terracotta/EasyTier 协议，官方陶瓦网络不互通**；真实公网开房/加入待真机 |
| 程序化验证 | CI `Protocol loopback self-test`（`swiftc` 编译 `HongshiWireProtocol` + `HongshiTunnelEngine` + `TerracottaRoomCode` + `Tools/protocol-test/main.swift`，运行 `mock_relay.py`）+ 原有 `build-ios.yml` 构建 IPA | ✅ 协议自测失败即中止构建；`Tools/protocol-test` 不进入 App target |
| 纯函数断言 | 自检合计 **171 条**（按成功路径实执行计：`UIScale` 11 + `PortingSelfCheck` 160；`PortingSelfCheck` 共 168 个 `check(` 调用点，其中 8 个失败兜底分支正常不执行；v0.3.3.1 新增 28 条：红石线协议 14、协议失败诊断 5、房间码 12（替换旧格式检查 12）、陶瓦状态机/失败映射/元数据 10、旧 12.3 降级断言 -1、红石状态语义 1（净增 1-1=0）） | ✅ 确定性纯函数，无网络/无 IO |

> 结论：v0.3.3.1 只做「多人联机真正可用」增量，不改动其它模块；官方陶瓦 / EasyTier 网络依旧不互通，
> 本清单不宣称已与官方陶瓦互通，也不宣称 IPA 可直接进游戏。
>
> **QA 第 1 轮复核最小修正（2026-12-26）**：① 联机首页开关说明与陶瓦用户须知删除与红石中继架构矛盾的「P2P 直连/不经中继」误导陈述，改为「通过红石中继服务器转发流量（并非 P2P 直连，官方 Terracotta 的 P2P 技术未集成），仅 FCL-CE iOS 用户互通」；② 自检断言统一按成功路径实执行口径计为 **171**（`UIScale` 11 + `PortingSelfCheck` 160；168 个调用点含 8 个失败兜底分支不执行），v0.3.3 历史实为 143（旧记 147 为误计），本轮净增 +28；③ 房间码校验公式对齐实现 `CRC32("FCLI1-" + payload)`；④ 自检页分区标签改为 v0.3.3.1 真实能力描述（红石隧道协议 / 联机房间码 / 地址解析与诊断 / 端口候选 / 陶瓦特供状态机 / 联机日志）；⑤ 客人成功态标题改为「已连到房间地址」，如实限定为房间地址 TCP 可达、进入游戏仍需在 Minecraft「多人游戏 → 直接连接」输入地址；⑥ 陶瓦房主空节点回退改为提示未选择并禁用创建。功能状态统计保持 151 项（✅76 / 🟡57 / ⚠️13 / ❌5）不变。**（口径更新：v0.3.4 R1 起断言合计 **175**，见 §18；本节以上 171 为 v0.3.3.1 当时口径，保留为历史记录。）**

---

## 17.5 v0.3.4 R1（内置运行时资产）对照

| 能力点 | v0.3.4 R1 事实 | 对应 PRD 编号与状态 | 验证方式 / 诚实边界 |
|---|---|---|---|
| OpenJDK 派生 JRE 8/17/21/25 | 4 套 JRE 已随 IPA 内置到 `Runtime/java_runtimes/java-{8,17,21,25}-openjdk/`，含 `lib/server/libjvm.dylib` 与 `libjli.dylib`（jre8 在 `lib/jli/`，17/21/25 在 `lib/`）；CI 校验 `release` 的 `JAVA_VERSION` 与目录数恰好 4 | L-01 ⚠️（不变）；V-13 ✅ 不变（Java 推荐仍只按版本要求计算，不读内置 JRE） | 仅打包与清点：`Runtime/EmbeddedRuntimeInventory.swift` 只读统计 + 自检断言 13.1–13.4 + CI 打包后校验。**未接通 JLI 启动**（无 `JLI_Launch` / `JLI_CreateJavaVM` 调用路径；后续 R2.1 已接入最小启动链路，见 §17.6），`JvmLauncher` 仍是 JNI 静态自检链，`RuntimeBridge.start()` 恒失败 |
| LWJGL 3.3.3 / 3.3.6 / 3.4.1 | 3 套 jar + iOS natives（`liblwjgl` / `libglfw` / `liblwjgl_opengl` / `libopenal`）已内置到 `Runtime/lwjgl/<ver>/` | T-10 ⚠️（不变）、S-18 ⚠️（不变） | 仅打包：未加入任何 classpath，未 `dlopen`，`ClasspathBuilder` 仍只用样例 JSON 推导路径，不读内置资产 |
| 渲染库（GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virglrenderer） | 5 类渲染组件 9 个文件已内置到 `Runtime/renderers/`（含 `libEGL.framework` / `libGLESv2.framework`） | SH-04 / SH-09 / SH-10 / SH-11 ⚠️（**全部不变**）、SH-05 ✅（规则注文案同步，行为不变） | 仅打包：`RendererPolicy.chain(for:)` 的 `integrated` 仍 `.notIntegrated`（`anyBinaryBundled` 如实改 `true`）；M4 立方体自检是纯 Metal 代码路径，不是这些库、不是游戏画面；渲染器设置页 6 条兼容规则注文案同步为「已内置、桥未接通」 |
| 输入桥（触摸/键鼠/手柄/陀螺仪） | 未变更：`InputBridge` 仅事件分发管线与契约映射 | S-20 ⚠️、T-07 / T-08 ⚠️（不变） | `DisplayInputForwardingContract` 仍 `injectionStatus` 未注入、`injectionEnabled=false`；R1 未碰输入链路 |
| 真实 `.minecraft` 安装与加载 | 未变更：版本安装链路仍占位（V-03/V-04），M5 仍是纯函数 + 样例数据 | V-03 / V-04 / V-05 / V-07 🟡（不变）、W-01 🟡（不变） | 内置 JRE 不改变这一缺口；`LaunchService.previewGameCommand` 仍输出样例命令行预览 |
| 局域网 / 公网联机 | 未变更（v0.3.3.1 的红石隧道 ✅ 与陶瓦 iOS 特供 ✅ 保持） | N-02 ⚠️、N-07 ⚠️（**仍不可玩**：进游戏仍需运行时） | 联机只解决「两台设备之间转发 TCP」，进游戏本身仍需 JVM + 图形 + 输入，因此 N-02/N-07 不因 R1 升级 |
| 侧载权限（entitlements） | 新增 `extended-virtual-addressing`、`increased-memory-limit`；`ldid -SFCL-CE.entitlements` 注入；`Runtime/**` 逐个 `ldid -S` | 跨域（JIT/JVM 前置） | **未真机验证**：两项内核 entitlement 是否被侧载环境接受、JVM 堆能否申请到，均待真机 |
| Lucida 专有字体 | CI 打包前强制删除全部 `Lucida*.ttf`，打包后复查为 0（残留即中止构建） | 法务红线（非 PRD 编号） | 已在 CI 强制；删除后字体回退行为待真机（当前无 JVM 启动，不可观测） |
| 许可文本与 manifest | `Runtime/licenses/`（8 个文本 + `THIRD_PARTY_NOTICES.md` + `docs/RUNTIME_ASSETS.md`）与 `Runtime/runtime-manifest.json`（`release="v0.3.4-R1"`） | 法务（非 PRD 编号） | 落盘 ≠ 合规：GPLv2 §3 源码/要约未落实、GPL-2.0-only 与 GPL-3.0 兼容风险未消除（`docs/legal-openjdk-review.md` 第六节） |
| 功能统计 | **不变**：151 项 = ✅76 / 🟡57 / ⚠️13 / ❌5 | — | R1 无任何 ⚠️/🟡 项升为 ✅；断言口径 171 → **175**（+4，成功路径实执行） |

> 一句话：**R1 解决的是「包里有没有运行时」，没解决「运行时能不能跑」。** N-02 / SH-* / T-* / L-01 等依赖运行时的项全部保持 ⚠️ 或 🟡，本版不能进游戏、未真机验证。

---

## 17.6 v0.3.5 R2.1（内置 JRE 进入 JNI/JLI 自检链路）对照

| 能力点 | v0.3.5 R2.1 事实 | 对应 PRD 编号与状态 | 验证方式 / 诚实边界 |
|---|---|---|---|
| 内置 JRE 选择与部署计划 | `Runtime/BundledJavaRuntime.swift`：`BundledJavaMajor`（8/17/21/25，默认 21）、`BundledJavaRuntimeCatalog.runtimes/runtime(for:)/locate/deploymentPlan(for:)`；`assetIdentifier=bundled-java-<major>`、`extractedRoot=<bundle>/Runtime/java_runtimes/java-<major>-openjdk`、`keyDylibURLs` 含 `libjvm.dylib` + `libjli.dylib`（8 用 `lib/jli`，17/21/25 用 `lib`）、`requiresJIT=true`；`locate` 检查 `release`/`libjvm`/`libjli` 存在，否则 nil | L-01 ⚠️（不变）；跨域（运行时基础设施） | 纯路径规划 + 存在性检查，不下载、不解压；自检断言 14.1–14.3；**未真机验证**（真机需 TrollStore/StikDebug 侧载并开启 JIT/TX） |
| JNI 自检接入内置 JRE | `RuntimeBridge.defaultJniSelfCheckRequest(javaMajor:verifyArchiveSHA256:)` 与 `probeJniChain(javaMajor:)` 改用内置部署计划；`jvmArguments` 在既有 `minimalSelfCheckArguments()` 后追加 `-Djava.home=<内置 JRE 根>`（不重复、过滤空串）；`JvmLauncher` 静态探测现在真实检查包内 `libjvm`/`libjli` 是否存在（不再是「Documents 未部署」）；`runJniSelfCheck` 仍仅 `.succeeded` 才缓存真机证据 | L-01 ⚠️（不变）；跨域 | 自检断言 14.3–14.5；**仍未真机验证**；模拟器/无 JIT 会失败；不改变 `start()` 恒失败、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 false |
| JLI 最小主类自检 | `Runtime/JliLauncher.swift`：`dlopen(libjli, RTLD_NOW\|RTLD_GLOBAL)` + `dlsym("JLI_Launch")` → 恢复 `SIGSEGV/SIGBUS/SIGPIPE/SIGILL/SIGFPE` 为 `SIG_DFL` → stdout/stderr 重定向临时文件（限 8KB 读取）→ `JLI_Launch(14 参数：标准 OpenJDK ABI，argc/argv/jargc/jargv/appclassc/appclassv/fullversion/dotversion + pname/lname/javaargs/cpwildcard/javaw/ergo，非 16 参数变体)` → 仅返回码 0 且输出含 `FCLCE_BOOTSTRAP_OK` 判成功；单进程仅允许真正调用一次（与 JNI 链路共享进程级门闩 `JvmProcessGate`，失败后不重置），之后返回 `alreadyLaunched`；后台串行队列 + 超时门闩 + 主队列回调；`JliSelfCheckResult` 含 javaVersion/realJavaHome/vmName/rawOutput(≤2000)/returnCode/error/timestamp/summary()/logFields()；`JliLaunchError` 7 类中文诚实原因（含未真机验证、仍不能进游戏） | 跨域（L-01 前置）；⚠️ 不变 | 自检断言 14.4、14.6–14.8；**未真机验证**：真机需侧载并开启 JIT/TX；模拟器/无 JIT 会失败，UI 如实显示失败原因，不兜底成成功 |
| 最小 Java 自检主类 | 新增 `Tools/jli-selfcheck/Bootstrap.java`（package `fclce`，仅 Java 8 API，打印 `FCLCE_BOOTSTRAP_OK java.version=<...> java.home=<...> vm=<...>`，正常返回不调用 `System.exit`；仓库保留源码但不进 app 包）与 `Resources/JliSelfCheck/fclce/Bootstrap.class`（`javac --release 8 -d Resources/JliSelfCheck Tools/jli-selfcheck/Bootstrap.java`，major version 52）；`project.yml` 以 `- path: Resources/JliSelfCheck type: folder` 整体拷入 `FCL-CE.app/JliSelfCheck/`（该目录只含 `fclce/Bootstrap.class`） | 跨域 | CI 打包后校验断言 `$APP/JliSelfCheck/fclce/Bootstrap.class` 存在且非空并打印字节数（汇总输出）；本地 `javap -verbose` 确认 major 52；**未真机验证** |
| 自检页与文案 | `Features/Settings/RuntimeSelfCheckView.swift` 新增「内置 JRE 启动自检（R2.1）」卡片（8/17/21/25 选择 + 包内可用标记、JNI 自检按钮、JLI 最小主类自检按钮、运行中 ProgressView 与禁用、结果/错误展示、固定脚注「未真机验证，本版仍不能进游戏」）；`RuntimeUnavailability` / `JNI 证据` / `JvmLauncher` / `RuntimeCapability` / `EmbeddedRuntimeInventory` / `DisplayBridge` 等当前状态文案统一为「内置 JRE 已进入 JNI/JLI 自检链路（R2.1），但游戏启动/图形/输入桥未接通，且未真机验证，本版仍不能进游戏」 | 跨域 | 断言 +11；`RuntimeBridge.start()` 仍恒失败、`status()` 仍 `.notIntegrated`、`isGameRuntimeReady()` 仍 `false`；JLI 结果不写入 `lastVerifiedJniResult` |
| 法务/版本 | `App/Info.plist` 0.3.5 / 37；R1 已内置 12 项第三方资产的许可/风险状态**不变**（GPL-2.0-only 与 GPL-3.0 兼容风险、GPLv2 §3 义务仍未消除、仅侧载不进 App Store）；`Bootstrap.java/class` 为本项目原创，非第三方组件 | S-16 ✅ 版本号递增 | `docs/legal-openjdk-review.md` 历史记录不改；对外发布前仍须律师书面意见与 Gate 2 |
| 功能统计 | **不变**：151 项 = ✅76 / 🟡57 / ⚠️13 / ❌5 | — | R2.1 无任何 ⚠️/🟡 项升为 ✅；断言口径 175 → **186**（+11，成功路径实执行） |

> 一句话：**R2.1 解决的是「内置 JRE 有没有进入可执行自检代码路径」，没有解决「游戏能不能跑」。** 自检通过也仅代表最小 JVM 启动链路在真机侧载 + JIT/TX 环境下可能可执行，**游戏启动、图形转译桥、输入注入桥仍未接通**；本版仍不能进游戏、未真机验证。

---

## 17.7 v0.3.6 R2.2（图形桥 JNI/EGL 接入）对照

| 组件 | 文件 | 状态 | 断言 / 验证 |
|---|---|---|---|
| 第一方 JNI 桥 C API | `Tools/graphics-bridge/include/fclce_bridge.h`（`FCLCE_BRIDGE_API_VERSION 1`；`fclce_bridge_api_version` / `input_push` / `input_ready` / `input_snapshot`；`input_ready` 仅 JVM 存活期间为 1，`nativeShutdown` 后恒 0；`input_snapshot` 返回 0 = 合法空串、-1 无 VM/入参非法、-2 JNI 异常、-3 类或方法缺失） | 🟡 代码已实现、**未真机验证**（Linux 沙箱无法编译 .m，仅做 `clang -fsyntax-only -x objective-c` 语法校验） | CI `Build first-party JNI bridge dylib (R2.2)` 用 `xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" -dynamiclib -Os -fobjc-arc -install_name @rpath/libfclcebridge.dylib` 编译并 `nm -gU` 校验 **10** 个导出符号（4 C API + 5 JNI 函数含 `nativeShutdown` + `JNI_OnLoad`）；`PortingSelfCheck` 15.7 |
| 7 库 dlopen/符号探测 | `Tools/graphics-bridge/src/fclce_graphics.m`（`fclce_graphics_probe`：gl4es → metalangle_egl → metalangle_gles → moltenvk → osmesa → glapi → virgl，`dlopen(RTLD_NOW\|RTLD_LOCAL)` → dlsym 统计 → `dlclose`，单行 ASCII，`"; "` 分隔，dlopen 失败 `dlopen_failed(<单行截断 120>)`，缺符号 `symbols_incomplete n/n missing=<首个>`） | 🟡 未真机验证（**只 dlopen/dlsym/dlclose，不调用任何 `gl*`**） | 断言 15.1（目录 7 项/id 顺序/符号覆盖 8 个已核实关键符号）、15.2（状态摘要 4 形态单行）；CI 导出符号校验 |
| MetalANGLE EGL 初始化探测 | 同上（`fclce_graphics_egl_probe`：`eglGetDisplay(EGL_DEFAULT_DISPLAY)` → 失败且 `eglGetPlatformDisplayEXT` 可用则试 ANGLE+Metal 平台 → `eglInitialize` → `eglQueryString(VERSION/VENDOR/CLIENT_APIS)` → `eglTerminate` → `dlclose`；自研类型与 EGL 常量，不引第三方 EGL 头） | 🟡 未真机验证；**不创建 EGLContext/surface，不调用 `eglCreateContext`/`eglMakeCurrent`** | 断言 15.2；Java 侧 `FCLCE_EGL_PROBE` 行 + 判定「`egl` 以 `egl=ok` 开头」；诚实边界：模拟器/无 JIT 会失败 |
| JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用） | `Tools/graphics-bridge/src/fclce_bridge.m`（`JNI_OnLoad` 存 JavaVM；`ensure_sink` 缓存 `fclce/bridge/InputSink` 全局引用与 `onEvent(IIFF)V`/`snapshot()Ljava/lang/String;`/`reset()V`；`nativeInputSelfTest` reset → 4 事件 → snapshot；`nativeShutdown`（JNI 导出）在 Java `main` 返回前 `DeleteGlobalRef` + 清 `gFclceVm`，使 JLI 返回后 `input_ready()==0`、`input_push()` 返回 -1（不再对已销毁 JavaVM 调 `GetEnv`/`AttachCurrentThread`）；`AttachCurrentThread`/`DetachCurrentThread` 成对） | 🟡 未真机验证；**仅写入 Java 侧 `InputSink`，不进游戏**；Swift 侧推送在 `JLI_Launch` 返回前 JVM 已 `DestroyJavaVM` 的链路上**不可达**（C 接口保留供 R2.3 常驻 JVM） | 断言 15.4（`JniInputEventCodec` 全量映射）、15.5（`JniInputPushOutcome` / `JniBridgeLoadStatus` 全分支诚实文案，含「JLI 自检返回前 JVM 已销毁」与 `R2.3` 字样）；Java `InputSink` 计数 + `snapshot()` = `count=N last=<lastEvent>` |
| Java 8 自检类 | `Tools/graphics-bridge/java/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.java` → `Resources/JliSelfCheck/fclce/bridge/*.class`（`javac --release 8`，major 52，`javap -verbose` 复核） | ✅ 字节码已在沙箱编译并复核为 major 52 | CI 打包后校验 3 个 class 存在且非空；`GraphicsBridgeProbe` 打印 `FCLCE_GRAPHICS_PROBE` / `FCLCE_EGL_PROBE` / `FCLCE_INPUT_PROBE`，全绿才打印 `FCLCE_GRAPHICS_BRIDGE_OK primary=gl4es+metalangle egl=ok input=ok`，否则 `FCLCE_GRAPHICS_BRIDGE_FAIL stage=probe`；**不调用 `System.exit`** |
| Swift 静态探测与 Mach-O 平台解析 | `Runtime/GraphicsBridge.swift`（`GraphicsLibrarySpec` / `GraphicsBridgeCatalog.libraries`（7 项，顺序与 C 侧一致）/ `parseMachOPlatform`（`LC_BUILD_VERSION` 0x32 → platform 1=macos、2=ios，回退 `LC_VERSION_MIN_*` 0x24/0x25，非法/截断返回 nil）/ `lwjglNativePlatforms`（扫 `lwjgl/<ver>/natives/*.dylib`）/ `GraphicsBridgeReport.summary()`+`detailLines()` / `GraphicsBridgeProbe.probe`） | 🟡 未真机验证（只在后台队列做 `dlopen/dlsym/dlclose`，**不调用 EGL/GL**） | 断言 15.3（Mach-O 解析 4 条：LC_BUILD_VERSION / 回退 / 错 magic / 截断）、15.6（report summary + detailLines）、15.9（LWJGL 平台文案） |
| Swift↔JNI 桥封装（只读探测） | `Runtime/JniBridge.swift`（`probe(runtimeRoot:)` 只读调 `fclce_bridge_api_version` / `fclce_bridge_input_ready`；文件存在性只在首次 `handle == nil` 分支检查；`NSLock` 保护句柄；`unsafeBitCast` 前判 nil；`deinit` 不 dlclose；`JniInputEventCodec` 编码枚举与 `JniInputPushOutcome` 保留为 R2.3 契约） | 🟡 未真机验证；**已删除 `push`/`snapshot`/`pushDemoEvents`**，自检页无 Swift 推送按钮 | 断言 15.4 / 15.5（编码与状态文案为纯函数）；`loaded.displayText` 明写「输入回环仅 JVM 存活期间有效、JLI 返回前 JVM 已销毁、Swift 侧不可推送、R2.3 常驻 JVM」 |
| JLI 图形桥模式 | `Runtime/JliLauncher.swift`（`JliLaunchMode.bootstrap/.graphicsBridge`；`execute(mainClass:marker:mode:...)` 共用；`runGraphicsBridgeSelfCheck` 主类 `fclce.bridge.GraphicsBridgeProbe`、标记 `FCLCE_GRAPHICS_BRIDGE_OK`、extra `--runtime-root=<Runtime>`；共享 `JvmProcessGate` 单进程一次性）；`BundledJavaRuntimeCatalog.graphicsBridgeProgramArguments` | 🟡 未真机验证；`JliLaunchError.launchReturned` 文案改为通用（含两种标记），仍含「未真机验证」「不能进游戏」 | 断言 14.6（7 类错误文案不变）、15.7（参数纯函数）、15.8（模式枚举 + 结果 mode 默认与日志字段） |
| 自检页与文案 | `Features/Settings/RuntimeSelfCheckView.swift`：新增「图形桥自检（R2.2：LWJGL / GL4ES / MetalANGLE）」卡片（本进程 dlopen 探测按钮 + JVM 内图形桥自检按钮 + 固定说明「Swift 侧输入推送仅在 JVM 存活期间可用……本版不提供 Swift 推送按钮……R2.3 再接通」+ 固定脚注）；probe / JNI / JLI / 图形桥 JLI **四按钮两两互斥**（`.disabled` 与三个函数守卫均含 `graphicsBridgeProbeRunning`、`graphicsBridgeJliRunning`、`jliRunning`、`jniRunning`）；`RuntimeBridge` / `RuntimeUnavailability` / `RuntimeCapability` / `JvmLauncher` / `DisplayBridge` / `RendererPolicy` / `EmbeddedRuntimeInventory` / `JreAssetCatalog` / `LaunchService` / `RendererCompatRules` 文案统一为「R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用，未真机验证），表面/GL 上下文与游戏输入注入未接通，本版仍不能进游戏」 | ✅ 文案与页面结构（云端编译验证） | 不改 `RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 false、`lastVerifiedJniResult` 仅在真 JNI 自检成功时缓存 |
| 构建配置与 CI | `project.yml`（Debug/Release 均 `OTHER_LDFLAGS: ["$(inherited)", "-Wl,-rpath,@executable_path/Runtime/renderers"]`）；`.github/workflows/build-ios.yml`（新步骤名 `Build first-party JNI bridge dylib (R2.2)`；manifest `release="v0.3.6-R2.2"` + `firstPartyBridge`；打包后校验桥/符号/Java class/LC_RPATH；汇总打印实际 Mach-O 数，不硬编码 170 断言） | ✅ 工作流已改，**未在云端跑过** | `otool -l "$BIN" > build/app_load_commands.txt` + `grep -q "Runtime/renderers"`；`nm -gU` 重定向到文件后逐符号文本 grep（避免 pipefail/SIGPIPE） |
| 版本与法务 | `App/Info.plist` 0.3.6 / 38；`docs/RUNTIME_ASSETS.md` §1/§2.4/§4；`docs/THIRD_PARTY_NOTICES.md` 构建期 OpenJDK JNI 头文件条目；`Tools/graphics-bridge/include/PROVENANCE.md` | ✅ 文档已同步 | 12 项第三方资产清单与 SHA-256 **未变**、未新增第三方二进制；GPL-2.0-only 与 GPL-3.0 兼容风险、GPLv2 §3 义务**均未消除**；仅侧载、不进 App Store |
| 功能统计 | **不变**：151 项 = ✅76 / 🟡57 / ⚠️13 / ❌5 | — | R2.2 不把任何项升为 ✅（L-01 / SH-04 / SH-09 / SH-10 / SH-11 / T-10 / S-18 / S-20 等仍 ⚠️）；断言口径 186 → **206**（+20，成功路径实执行） |

> 一句话：**R2.2 解决的是「图形桥能不能被加载/探测、EGL 能不能被初始化到探测级别、输入能不能在 JVM 内 native→Java 回环（`nativeInputSelfTest`）」，没有解决「游戏能不能把画面画出来、能不能进游戏」。** Swift 侧推送接口已导出但本轮未启用（`JLI_Launch` 返回前 JVM 已 `DestroyJavaVM`，探针 `main` 返回前先调 `nativeShutdown()` 清空 C 状态；R2.3 常驻 JVM 后接通）。明确不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalayer、不注入游戏；**LWJGL 自带 `libglfw` 等为 macOS 构建、iOS 不可加载**，GLFW 窗口路径待后续；本版**仍不能进游戏、未真机验证**。

---

## 18. 验证方式说明

- **编译验证**：GitHub Actions `build-ios.yml`（`macos-15`）依次运行 `Protocol loopback self-test`（`swiftc` + `mock_relay.py` 本地模拟中继端到端；**v0.4.0：同一 step 的 `swiftc` 文件列表追加 `Core/Models/VersionCatalog.swift`、`Core/Services/AuthProtocol.swift`、`Core/Models/ShellModels.swift` 与 `Tools/protocol-test/parity-selftest.swift`，不新增 step**）→ `Fetch embedded runtime assets (pinned SHA-256)`（R1 新增：4 JRE + 3 LWJGL jar + 3 natives + 9 渲染器文件，共 19 次固定 SHA-256 校验下载）→ `Build first-party JNI bridge dylib (R2.2)`（R2.2 新增：`xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" -dynamiclib -Os -fobjc-arc -install_name @rpath/libfclcebridge.dylib` 编译两条 `.m` 到 `runtime-build/runtime/bridge/libfclcebridge.dylib`，`nm -gU` 校验 10 个导出符号）→ `xcodegen generate` + `xcodebuild archive`（禁签名）+ `ldid` 注入与 `Runtime/**` 逐个 `ldid -S` + 打包 `FCL-CE.ipa` → `Verify embedded runtime in IPA payload`（R1 新增：`JAVA_VERSION` 一致性、`libjvm`/`libjli`、jar/natives、9 个渲染器文件、arm64、`Lucida*.ttf` 为 0；R2.1 新增：`$APP/JliSelfCheck/fclce/Bootstrap.class` 存在且非空并打印字节数；R2.2 新增：`Runtime/bridge/libfclcebridge.dylib` 存在/非空/架构与 10 个导出符号、3 个图形桥 Java class、App 主二进制 `LC_RPATH Runtime/renderers`）。产物 artifact 名 `FCL-CE-IPA`（不变），包内 `FCL-CE.ipa`。**v0.4.0 未在云端跑过（本地 Linux 沙箱无 Xcode / `swiftc`，本轮仅静态审查）。**
- **纯函数断言**：`ThemeContrast.assertions()`、`UpdateCheckPolicy.assertions()`、`UIScale.assertions()`、`PortingSelfCheck.assertions()` 在设置页 / 运行时自检页直接展示，全部确定性、无外部依赖。当前合计 **206 条**（按成功路径实执行计：`UIScale` 11 + `PortingSelfCheck` 195；`PortingSelfCheck` 共 **203** 个 `check(` 调用点，其中 8 个失败兜底分支正常不执行；v0.3.6 R2.2 新增 20 条（第 15 节图形桥：图形库目录 7 项与 id 顺序 1、路径/符号非空且各自不重复且覆盖 8 个已核实关键符号 1、`GraphicsLibraryLoadStatus.summary` 四形态单行 1、`parseMachOPlatform` 的 LC_BUILD_VERSION / 回退 LC_VERSION_MIN_* / 错 magic / 截断 4、`JniInputEventCodec` 的 pointer 三态 / keyDown+keyUp / 未知键符 -1 / gamepadButton / gyroscope 5、`JniInputPushOutcome` 与 `JniBridgeLoadStatus` 全分支诚实文案 2、`GraphicsBridgeReport.summary()` 与 `detailLines()` 2、`graphicsBridgeProgramArguments` 1、`JliLaunchMode` 与 `JliSelfCheckResult.mode` 2、`LwjglNativePlatformStatus.summary` 1）；v0.3.5 R2.1 新增 11 条（第 14 节内置 JRE 启动链路：主版本枚举与默认值、四套元数据 id/目录/版本/libjvm+libjli 路径、内置部署计划 bundled/requiresJIT/keyDylibURLs/sandboxNotes、`jliLaunchArguments` 固定顺序且不含 argv[0] 与过滤空 extra、`jliArgv` 前置 argv[0]、`jvmArguments` 过滤空串与追加 `-Djava.home`、不重复 `-Djava.home`、classpath/mainClass 追加、`JliLaunchError` 7 类诚实原因、Bootstrap 输出解析含空格路径、`JliSelfCheckResult` 成功/失败摘要与日志字段）；v0.3.4 R1 新增 4 条（第 13 节内置运行时资产：清单 12 项与分类、id 唯一/字段非空/JRE 必备路径、`libjli` 路径与 `JAVA_VERSION` 预期、`parseRelease` 解析）；v0.3.3.1 新增 28 条：红石主机侧协议 14、协议失败诊断 5、房间码 12（替换旧格式检查 12）、陶瓦状态机/失败映射/元数据 10、旧 12.3 降级断言 -1、红石状态语义 +1）。历史（按同一成功路径口径）：v0.3.4 R1 = 175、v0.3.3.1 = 171、v0.3.3 新增 45 条（合计 143；旧文档记「新增 49 / 合计 147」为高估 4 的误计，旧版 `PortingSelfCheck` 136 个调用点含 4 个失败兜底分支，成功路径 132 + `UIScale` 11 = 143）、v0.3.2 新增 44 条（合计 98）、v0.3.1 新增 24 条（合计 51；该版文档所记 40 条为误计，实为 43，脚本已复核）。
- **打包后资产校验（R1/R2.1/R2.2）**：除编译外，CI 还对 `Payload/FCL-CE.app/Runtime` 实测校验 JRE 版本/关键库、LWJGL jar 与 natives、渲染器文件、Mach-O 架构（仅 arm64/arm64e）、Lucida 字体数为 0，并校验 `Payload/FCL-CE.app/JliSelfCheck/fclce/Bootstrap.class` 存在且非空（打印字节数）；**R2.2 新增**：`Runtime/bridge/libfclcebridge.dylib` 存在/非空/架构、`nm -gU` **10** 个导出符号（5 JNI 函数含 `nativeShutdown` + `JNI_OnLoad` + 4 C API）、`JliSelfCheck/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.class` 三者存在且非空、App 主二进制 `otool -l` 含 `LC_RPATH Runtime/renderers`，并打印实际 Runtime Mach-O 数量（R1 为 170，本版预期 171，不硬编码断言）。**这验证的是「包里有什么、链接元数据对不对」，不等于「运行时能跑」**——R2.1/R2.2 自检代码路径**未经真机验证**，游戏启动、图形表面/GL 上下文与输入注入仍未接通，`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`。
- **协议端到端**：`Tools/protocol-test/mock_relay.py` 本地模拟中继（控制/数据/游戏三个本地端口）+ `Tools/protocol-test/main.swift` 驱动 `HongshiTunnelEngine` 真实 TCP 握手与转发；**这验证的是协议实现与本地回环行为，不等同于公网节点现场连通或真实 Minecraft 客户端加入**（仍待真机）。
- **真机未验证（R2.2 新增项）**：第一方 JNI 桥 dylib 能否在真机侧载环境下被 `System.load`、7 个渲染库在 iOS 上 `dlopen` 是否成功（含 `@rpath` 依赖解析）、MetalANGLE 的 `eglGetDisplay(EGL_DEFAULT_DISPLAY)` / `eglInitialize` 是否能在无窗口环境下成功、`AttachCurrentThread` 后的事件回环是否稳定，**全部未在真机验证**；LWJGL `libglfw` 等为 macOS 构建、iOS 不可加载，GLFW 窗口路径待后续。
- **真机未验证**：运行时（JVM/Metal/JIT/输入注入）、真实公网红石中继节点连通与 Minecraft 客户端加入、真实陶瓦 iOS 特供互通（两台真机）、ZIP `deflate` 与 `level.dat` gzip 的 `COMPRESSION_ZLIB` inflate 兼容性、真实网络认证/下载链路、`UIActivityViewController` 在 iPad 的 popover 表现，均需真机验证，本清单不视为已完成。
- **v0.4.0 断言口径（新增，仅 CI）**：`Protocol loopback self-test` 步骤的 `swiftc` 文件列表追加 3 个纯 Foundation 文件（`Core/Models/VersionCatalog.swift`、`Core/Services/AuthProtocol.swift`、`Core/Models/ShellModels.swift`）与 `Tools/protocol-test/parity-selftest.swift`，**不新增 step**；`main.swift` 调用 `ParitySelfTest.run()` 并把计数并入总汇总。`parity-selftest.swift` 共 **84** 个 `expect(` 调用点（其中 16 个为互斥失败兜底分支，成功路径实执行 **68** 项），覆盖面：渠道归一 / 四类标签 / 过滤器可叠加 / 默认只勾正式版 / 空过滤器不静默全量 / `pending`+`unobfuscated`→快照 / `old_beta`+`old_alpha`→旧版 / 愚人节识别（`23w13a_or_b`、`15w14a`、`24w14potato`）/ `publishedAt` 倒序 / 不做 `100` 条截断（150 条全返回）/ 保留 `manifestURL`；设备码请求体与响应解析、轮询 `authorization_pending`/`slow_down`（+5）/`expired_token`/`access_denied`、Xbox / XSTS（`uhs` 不一致报错、`XErr` 33/38/35/27 人话）、Minecraft 登录、所有权与档案解析；外置 `authenticate`/`refresh`/`validate` 请求体与解析；壳层 `ShellPage` 6 项与 `isSidebarItem`、`ShellLayoutMode.resolve(width:)` 699/700 边界、`ShellRoute.destination(.manage, hasSelectedProfile: false)`。**应用内断言口径仍为 206**（`UIScale` 11 + `PortingSelfCheck` 195，本轮未改 `PortingSelfCheck`）。
- **v0.4.0 真机未验证（如实标注）**：微软设备码真实登录与 `refresh` 全链路、外置 authlib-injector 真实服务器 `authenticate`/`refresh`、官方 → BMCL → 缓存三级回退的真实网络行为、真实版本 JSON 下载与 jar/库入队落盘、Keychain 双令牌（`accessToken` + `refreshToken`）在无签名侧载环境下的降级路径、SceneKit 皮肤纹理加载与占位切换的真机渲染表现、三栏/竖屏折叠在 iPad 与 iPhone 各尺寸的实际布局、`.fileImporter` 选图与 `files` 权限，**全部未在真机验证**；本版 `RuntimeBridge.start()` 仍恒失败，**仍不能进游戏**。

---

## 19. v0.3.7 R3（T04–T05：patched Java 启动器 / `.minecraft` 协同 / 输入桥全链路 / 游戏启动 UI）变更记录（仅末尾追加）

| 组件 | 文件 / 落点 | 状态 | 验证与诚实边界 |
|---|---|---|---|
| patched Java 启动器与 GLFW | `Tools/native-bridge/scripts/build-java-bridge.sh`、`Tools/native-bridge/java/fclce/launch/FclLaunchConfig.java`、`Tools/native-bridge/scripts/fetch-amethyst.sh` | 🟡 代码就绪、**未真机验证** | CI `Setup JDK 8 for patched Java launchers (R3)` + `Build patched Java launchers (R3)` 用 Temurin 8 `javac -source 8 -target 8 -XDignore.symbol.file` 产出 `fclce-pojav-glfw.jar` / `fclce-pojav-launcher.jar` / `patchjna_agent.jar` / `libs_caciocavallo{,17}/`，无空 class、major 52、`javap -s` 校验 `CallbackBridge.nativeClipboard (ILjava/lang/String;)Ljava/lang/String;`、`nativeSetGrabbing (ZFF)V`、`nativeIsGrabbing ()Z` 与 C 侧 `JNIEXPORT` 一一对应；第一方补丁同步修正 patched `GLFW.java` 调用点与移除 `AmethystAccountJNI`/`AngelAuraAmethyst` 加载 |
| `.minecraft` / 账户 / 启动参数协同 | `Runtime/MinecraftDirectoryLayout.swift`（R3 扩展）、`Core/Services/LaunchService.swift`、`Core/Services/AuthService.swift`、`Core/Models/Account.swift` | 🟡 代码就绪、**未真机验证** | `AME_HOME=Paths.applicationSupportRoot`、`GAME_DIR=AME_HOME/.minecraft` 与 `MinecraftDirectoryLayout.defaultLayout` 一致；`AME_HOME/Library/Application Support/minecraft` 软链、`AME_HOME/accounts/<username>.json`（0600，匹配 `MinecraftAccount.load` 且省略 xuid）、Caciocavallo 预检、`assembleNativeArgs` 含 `-Dorg.lwjgl.opengl.libname=libgl4es_114.dylib`、`-Djava.system.class.loader=net.kdt.pojavlaunch.PojavClassLoader` 与 `-cp` 前置两个 patched jar；token 仅注入账户文件/JVM 参数，绝不进日志与预览 |
| 输入桥全链路 | `Runtime/GameSurfaceInputController.swift`（新）、`Runtime/KeycodeMap.swift`（修大小写 + 补 GLFW 键码）、`Runtime/InputBridge.swift`（新增 `attachGameInputSink`，保留 `injectionEnabled=false` 旧契约） | 🟡 代码就绪、**未真机验证** | `InputEvent` → `GameSurfaceInputController` → `NativeSurfaceRegistry.fclce_amethyst_input_*` → `CallbackBridge_nativeSend*` → `GLFW_invoke_*` → Minecraft 输入队列；`KeycodeMap.glfwCode(for:)` 同时支持 camelCase 与大小写无关匹配；主线程串行回调 |
| 游戏启动 UI 与运行时桥接 | `Features/Game/GameSurfaceView.swift`、`Runtime/RuntimeBridge.swift`、`Features/Launch/LaunchView.swift` | 🟡 代码就绪、**未真机验证** | 游戏页承载 `GameSurfaceHostingView(.nativeBridgeGame)` + 虚拟摇杆/触控/快捷键/退出按钮；`RuntimeBridge.startGame` 与 `start(command:environment:)` 走 `JliGameLauncher` 常驻 JLI → `PojavLauncher.main`，前置校验失败如实返回错误与脱敏日志；`RuntimeBridge.status()` 仍 `.notIntegrated`、`isGameRuntimeReady()` 仍 false，能力位不升 `.verifiedOnDevice` |
| CI 与许可 | `.github/workflows/build-ios.yml`、`docs/THIRD_PARTY_NOTICES.md`、`docs/RUNTIME_ASSETS.md`、`docs/NATIVE_BRIDGE_PORT_PLAN.md` | ✅ 工作流与文档已改，**未在云端跑过** | 打包把 jar 放入 `$APP/Runtime/bridge/`；manifest 增 `nativeBridge` 段；载荷校验新 jar、`libfclceamethyst.dylib` 与导出符号、`PojavLauncher.class`、major 52；版本号仍 `0.3.7/39`；许可末尾追加 Amethyst/PojavLauncher/Boardwalk/Caciocavallo/LWJGL3/lwjglx 等署名，历史段未改 |
| 断言与统计 | 全仓 | **不变** | 纯函数断言仍 **206**（`UIScale` 11 + `PortingSelfCheck` 195，203 个 `check(` 调用点含 8 个失败兜底分支）；功能统计仍 151 项 = ✅76 / 🟡57 / ⚠️13 / ❌5，R3 不把任何 ⚠️/🟡 升为 ✅ |

> **真机门禁（引用方案 §6.3，本轮不代执行）**：先过 R2.3 门禁（侧载 + JIT、`FCLCE_EGL_SELFTEST_OK` 且 `gl_version`/`gl_renderer` 非空、JVM 常驻且日志脱敏），再过 R3 门禁 4–8（导入 `.minecraft` 与账户、MC ≤1.16.5 + Java 8 + GL4ES 出现主菜单/世界、`eglSwapBuffers` 持续成帧、摇杆/破坏放置/快捷键生效、退出与后台恢复不崩溃且无未脱敏凭据）。**只有 4–8 全部通过，才允许把 `RuntimeBridge` 能力位与文档由「未真机验证、本版仍不能进游戏」升级为「该设备已验证可进游戏」**。当前所有新文案均诚实标注「未真机验证、不能进游戏」，律师书面复核前不得对外发布或商用。

### QA Round 1 修复补记（v0.3.7 R3，仅末尾追加）

| 项 | 修复 | 口径 |
|---|---|---|
| P1×2 | `GameSurfaceView.swift` `Task { await RuntimeBridge.shared.stop() }`；`RuntimeBridge.swift` `switch result` 避免 `Result.map ??` | 消除 Swift 5.9 必然编译错误 |
| P2×4 | 从 `xawt_fake.m` 编 `libawt_xawt.dylib` 并拷入 4 套 JRE `lib/`；退出按钮文案如实说明仅协作式停止常驻 JVM；`-Djava.library.path` 按 `-D<key>=` 覆盖避免重复；悬空软链按 `attributesOfItem(.symbolicLink)` 判定并补建 `.minecraft` | **未真机验证、本版仍不能进游戏** |
| P3×7 | `pojav*` 与 C 定义双向校验；`GLFW.java` 静态块同步 `System.loadLibrary("fclceamethyst")`；`KeycodeMap` 340..347 修饰键与 `glfw_keycodes.h`/patched `GLFW.java` 对齐；0600 直接 `open+fchmod` 写入；载荷补 `_fclce_amethyst_input_cursor` 等符号；`${JAVAC}`；§6.3 门禁 5 记录 Java 8 `-Djava.system.class.loader` 与 `libawt_xawt.dylib` 待真机确认 | 断言仍 **206**（203 `check(`）、版本仍 `0.3.7/39`、能力位不变 |

> CI JDK 8 来源更正（仅末尾追加，不改写上文历史段）：`actions/setup-java@v4` 的 Temurin 在 macOS arm64 不提供 JDK 8（最低 11），`Setup JDK 8 for patched Java launchers (R3)` 改为 `actions/setup-java@v5` + `distribution: zulu`（Zulu 8 支持 macOS ARM64），`build-java-bridge.sh` 与 manifest `jdk` 同步改为 Zulu 8；`javac -source 8 -target 8 -XDignore.symbol.file`、major 52 校验与「未真机验证，本版仍不能进游戏」口径不变。

---

## 20. v0.4.0「全量对齐安卓版」（仅末尾追加，不改写上文历史段）

> 需求与裁决：`docs/ios-android-full-parity-prd.md`（含 §5.1 主理人裁决）；设计与任务：`docs/ios-android-full-parity-design.md`（T01–T05）。**本版仍不能进游戏**（`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false` 均未改动），**未真机验证，云端 CI 未跑**。

| 组件 | 文件 / 落点 | 状态 | 验证与诚实边界 |
|---|---|---|---|
| 版本清单模型（纯 Foundation） | `Core/Models/VersionCatalog.swift`（`VersionChannel` / `VersionTag` / `VersionFilter` / `GameVersionEntry` / `VersionCatalogSource` / `VersionCatalogSnapshot` / `VersionFilterEngine`：渠道归一、四类标签、可叠加过滤、愚人节识别、`publishedAt` 倒序、**不截断**、保留 `manifestURL`） | ✅ 已实现，**仅静态审查**（本地无 `swiftc`） | CI `parity-selftest.swift` 断言覆盖；`GameVersionEntry.manifestURL` 非空 |
| 壳层模型（纯 Foundation） | `Core/Models/ShellModels.swift`（`ShellPage` 6 项 + `isSidebarItem` / `ShellLayoutMode.resolve(width:)` 699/700 边界 / `ShellRoute.destination(_:hasSelectedProfile:)`：管理页无选中实例 → 版本页 + 「尚无选中实例」） | ✅ 已实现，**仅静态审查** | CI 断言覆盖三处；侧边栏不含 `.account` / `.version` |
| 认证协议层（纯 Foundation） | `Core/Services/AuthProtocol.swift`（设备码申请 / 轮询 / Xbox Live / XSTS / Minecraft / 所有权 / 档案的请求体与响应解析；`XErr` 33/38/35/27 人话映射；`TokenPollOutcome` 的 `slow_down +5`、`expired_token`、`access_denied`；外置 `authenticate` / `refresh` / `validate`） | ✅ 已实现，**仅静态审查** | CI 断言覆盖请求体与解析全分支；**未真机验证**（真实微软 / 外置服务器不可在沙箱访问） |
| 微软设备码登录 | `Core/Services/MicrosoftAuthService.swift`（五段阶段回调 `xbox/xsts/minecraft/ownership/profile`、轮询 `Task` 可取消、`refresh` 走 live 令牌对重跑、Client ID 未配置给引导不静默失败）、`Features/Accounts/MicrosoftLoginView.swift`（验证码可复制 / 打开浏览器 / 「等待浏览器确认…」/ 取消即停） | ✅ 已实现，**未真机验证** | 令牌只入 `AccountStore`/Keychain，**不进任何 `Logging` 调用与断言输出**；包内不内嵌 Client ID |
| 外置 authlib-injector 登录 | `Core/Services/YggdrasilAuthService.swift`（真实 `authenticate` / `refresh`，`clientToken` 按账户生成不共用）、`Features/Accounts/ExternalLoginView.swift`（服务器只读 + 用户名 / 密码 + 2 个以上角色单选完成） | ✅ 已实现，**未真机验证** | `accessToken` 落 `Account.accessToken` 非空可回读；`refresh` 不再占位 TODO |
| 账户存储与 Keychain | `Core/Models/Account.swift`（`refreshToken` / `clientToken` / `skinFile` / `skinModel` 可选字段，旧 `accounts.json` 可解码）、`Core/Services/KeychainStore.swift`（三条新方法，无签名环境降级返回 `false`/`nil` 不崩溃）、`Core/Stores/AccountStore.swift`（`sanitizedForPersistence` 同时清空 `accessToken` 与 `refreshToken`；删除同步清两条 Keychain 项） | ✅ 已实现，**仅静态审查** | 无签名侧载环境 Keychain 失败回退 JSON 明文；**真机迁移路径未验证** |
| 自绘三栏壳 | `Features/Shell/ShellContainerView.swift`、`Features/Shell/ShellRightColumn.swift`、`App/ContentView.swift`（根视图**无 `TabView`**、无 `NavigationSplitView`；宽 ≥ 700pt 三栏、iPhone 竖屏侧边栏 + 内容区、右列折叠进启动页顶部卡片区；切页淡入 + 上滑约 30pt / 250ms；保留 `.dynamicTypeSize` 六档缩放） | ✅ 已实现，**未真机验证** | 侧边栏严格 6 项 + 返回；账户 / 版本入口走右列卡片（点击 → 账户页 / 版本页，版本卡齿轮 → 实例设置） |
| 启动页 | `Features/Launch/LaunchView.swift`（公告卡可隐藏并持久化 `ConfigStore.hideAnnouncement` + 皮肤预览区 + 窄屏折叠卡片条；启动按钮长按选渲染器；`fullScreenCover` 仍走 `GameSurfaceView`） | ✅ 已实现，**未真机验证** | 无皮肤时标注「占位」，不伪造纹理；诚实边界文案未删 |
| 账户页 | `Features/Accounts/AccountListView.swift`（左列 30% 创建列 + 右列 70% 卡片列表）、`CreateAccountDialog.swift`（离线 / 微软 / 外置三种内容，不共用一张表单）、`SkinEditorView.swift`、`SkinPreviewView.swift`、`ExternalLoginView.swift`、`MicrosoftLoginView.swift` | ✅ 已实现，**未真机验证** | 卡片含选中圆点 / 头像 / 名称 / 副标题 / 刷新 / 复制 UUID / 编辑改名 / 皮肤 / 删除；离线默认名不再是 `PlayerN` |
| 版本页与安装确认 | `Features/Versions/VersionListView.swift`（左列 5 控件 + 右列分类 Tab，**「安装版本」已移出本页**）、`VersionInstallView.swift`（版本号 / 类型 / 日期 + 加载器单选，非原版项标注「仅合成元数据，真实安装器 P1」+ 进度 + 失败原因） | ✅ 已实现，**未真机验证** | 真实版本列表来自 `VersionCatalogService`，安装用真实版本 JSON，`placeholder` 已消除 |
| 下载 / 管理 / 设置 / 联机 / 控制器 | `Features/Download/DownloadHomeView.swift`（8 个等宽标签，「游戏」标签 = `VersionCatalogListView`）、`SharedCatalogView.swift`、`Features/Manage/ManageHomeView.swift`（8 分区）、`Features/Settings/SettingsView.swift`（4 分区，启动器分区含 **微软 Client ID 输入**）、`Features/Multiplayer/MultiplayerHomeView.swift`（左列三入口 + 开关 + 两份教程 + 红石节点区 + 导出日志，既有 7 项功能全保留）、`Features/Controls/ControlPaletteView.swift`（3 子页） | ✅ 已实现，**未真机验证** | 设置「关于」保留 FCL-Team 署名、官方地址 `https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5`、GPL-3.0 与「社区非官方版」声明；「插件」分区写明 iOS 无插件体系 |
| 版本号与 CI | `App/Info.plist`（`CFBundleShortVersionString = 0.4.0`、`CFBundleVersion = 45`；`FCLCEBuildChannel` 与 `fclce` URL scheme 未变）、`.github/workflows/build-ios.yml`（只在现有 `Protocol loopback self-test` step 的 `swiftc` 白名单追加 3 个纯 Foundation 文件 + `parity-selftest.swift`，**不新增 step**） | ✅ 已改，**未在云端跑过** | 已有 206 项应用内断言与协议回环断言未删；`project.yml` 未改（`Features/` / `Core/` 目录自动纳入） |
| 断言与统计 | 全仓 | 应用内 **206 不变**；CI 新增 **68**（成功路径） | `parity-selftest.swift` 84 个 `expect(` 调用点（16 个互斥失败分支）；功能统计 151 项 → **✅79 / 🟡54 / ⚠️13 / ❌5**（V-03、A-02、A-04 由 🟡 升 ✅） |

> 一句话：**v0.4.0 解决的是「版本清单/安装、三类账户登录、安卓版逐页布局与三栏壳的启动器层对齐」，没有解决「游戏能不能进」**——`RuntimeBridge.start()` 仍恒失败、`status()` 仍 `.notIntegrated`，本版**未真机验证、云端 CI 未跑**，所有 ✅ 仅表示「代码实现完成 + 本地静态审查通过」。
