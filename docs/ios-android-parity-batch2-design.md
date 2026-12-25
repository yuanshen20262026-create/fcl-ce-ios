# FCL-CE iOS 第二批安卓功能对齐设计（真实更新检查 / 内置动态壁纸 / 运行时深化）

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（Batch 2：增量 A 更新检查 + 增量 B 内置动态壁纸 + 增量 C 运行时深化） |
| 日期 | 2026-12-26 |
| 作者 | 高见远（Gao）· 架构师 |
| 项目 | FCL-CE iOS 版（`/workspace/FCL-iOS`），Swift + SwiftUI，最低 iOS 15，Swift 5.9 |
| 范围约束 | **本轮只落盘本设计文档**；不改任何现有 Swift 源码、不改 `project.yml`、不改版本号、不提交 git、不触碰 Android 仓库；视频资源复制与 `project.yml` 变更写入任务列表交工程师执行 |
| 上游依据 | `Runtime/RendererPolicy.swift`、`Runtime/RuntimeBridge.swift`、`Runtime/RuntimeCapability.swift`、`Runtime/MetalSurface.swift`、`Runtime/CubeRenderer.swift`、`Runtime/BlockScene.swift`、`Runtime/InputBridge.swift`、`Runtime/GameSurfaceHostingView.swift`、`Runtime/MinecraftDirectoryLayout.swift`、`Runtime/MinecraftVersionManifest.swift`、`Runtime/ClasspathBuilder.swift`、`Runtime/AssetIndexLoader.swift`、`Runtime/KeycodeMap.swift`、`Core/Services/UpdateCheckService.swift`、`Core/Services/DownloadMirrorService.swift`、`Features/Settings/UpdateNoticeView.swift`、`Core/Models/ThemeSettings.swift`、`Core/Stores/ThemeStore.swift`、`Core/Stores/ConfigStore.swift`、`Features/Settings/ThemeSettingsView.swift`、`App/ContentView.swift`、`App/FCLApp.swift`、`App/AppContainer.swift`、`Core/Utils/Paths.swift`、`Core/Utils/Logging.swift`、`Core/Models/FclError.swift`、`Features/Settings/RuntimeSelfCheckView.swift`、`Features/Settings/SettingsView.swift`、`App/Info.plist`、`project.yml`、`.github/workflows/build-ios.yml`、`docs/ios-runtime-m4m5-design.md`、`docs/ios-feature-parity-prd.md`（D-04 / S-01 / S-05~S-09） |
| 安卓侧参考（仅功能规格/颜色常量/算法语义） | `/workspace/FCL/FCL/src/main/java/com/tungsten/fcl/setting/BuiltinWallpaper.kt`、`.../ui/setting/BuiltinWallpaperDialog.kt`、`.../fcllibrary/component/theme/ThemeContrast.kt`、`.../upgrade/UpdateChecker.java`、`.../upgrade/RemoteVersion.java`、`/workspace/FCL/docs/version_map.json`（仅字段与常量核对，不拷贝业务源码） |
| 许可与署名 | GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创 |

> **一句话边界（先读）**：本轮补齐三个真实缺口——**A 真实更新检查**（多镜像回退 + iOS 平台过滤，拒绝把「永远已是最新」的骨架留在代码里）、**B 内置动态壁纸**（复用本项目 FCL-CE 自有的两段 mp4、补 WCAG 对比度自适应与全应用背景）、**C 运行时深化**（M5 从样例走向真实沙盒只读扫描、M4 自检立方体由 `InputBridge` 事件驱动旋转）。**不引入任何第三方二进制/第三方包**，不打包 JRE，不 `dlopen` 第三方库；`RuntimeBridge.start()` 仍恒 `.failure`、`status()` 仍恒 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`、`displayChainStatus` / `minecraftChainStatus` 仍恒 `.codeReadyUnverified`。**全部诚实边界不因新增功能而放宽**：扫描结果只读不写、旋转仅作用于 M4 自检、更新检查不自动安装。

---

## Part A：系统设计

### 1. 实现方案与框架选型

#### 1.1 总览：三个增量、零新增第三方依赖

| 增量 | 真实缺口 | 选型（全部 Apple 公开 API） | 关键理由 |
|---|---|---|---|
| A 更新检查 | `UpdateCheckService.check()` 硬编码返回「已是最新」且 `currentVersion = "0.2.6"` | `URLSession.shared.data(for:)` async/await（iOS 15+）+ `Codable` + 纯函数策略层 `UpdateCheckPolicy` | iOS 15 起 `URLSession` 原生 async/await 可用；不需要 Alamofire 等第三方网络库；镜像回退/平台过滤/版本比较全部抽为纯函数可在任何 macOS/Linux Swift 环境单测 |
| B 内置动态壁纸 | 只有 `.gradient/.image/.system`，无视频资源、无对比度工具 | `AVFoundation`（`AVQueuePlayer` + `AVPlayerLooper` + `AVPlayerLayer`）+ `UIViewRepresentable` + SwiftUI 材质（`.thinMaterial` / `Material`，iOS 15+） | `AVPlayerLooper` 是 Apple 官方无缝循环方案（iOS 10+），无需 `AVPlayerViewController` 全屏控件、不引入 `AVAudioSession` 干扰用户音乐；对比度算法按 WCAG 2.x 公式纯 Swift 独立实现（不依赖 UIKit，可单测） |
| C 运行时深化 | M5 只跑内置样例 Data；M4 立方体仅自动自转 | `FileManager`（只读）+ 复用既有 `VersionJsonLoader` / `ClasspathBuilder` / `AssetIndexLoader` / `MinecraftDirectoryLayout`；纯函数 `CubeInputMapper` + 既有 `InputBridge` 事件流 | 不新增解析器、不新增渲染通道、不改 `RuntimeBridge` 不变量；输入事件复用既有 `InputBridge.send()` / `addListener()`（沿用「未注入游戏」日志语义），不引入任何 native 注入 |

#### 1.2 增量 A 详细方案（真实更新检查）

**A-1 数据源与镜像清单（与安卓同一批 + gh-proxy 兜底）**

核对 `UpdateChecker.java` 与 `docs/version_map.json` 后确认现有镜像清单为 **jsDelivr CDN / fastly jsDelivr / raw.githubusercontent** 三通道（同一份 `docs/version_map.json`），另安卓 v0.2.3 起 APK **下载**使用 `https://gh-proxy.com/` 前缀镜像。iOS 侧设计候选顺序：

| 顺序 | 候选 URL | 来源 |
|---|---|---|
| 1 | `https://cdn.jsdelivr.net/gh/yuanshen20262026-create/FCL-CE@main/docs/version_map.json` | 安卓 `UPDATE_CHECK_MIRROR_JSDELIVR`（同一批） |
| 2 | `https://fastly.jsdelivr.net/gh/yuanshen20262026-create/FCL-CE@main/docs/version_map.json` | 安卓 `UPDATE_CHECK_MIRROR_FASTLY`（同一批） |
| 3 | `https://raw.githubusercontent.com/yuanshen20262026-create/FCL-CE/main/docs/version_map.json` | 安卓 `UPDATE_CHECK_URL`（同一批，作兜底） |
| 4 | `https://gh-proxy.com/https://raw.githubusercontent.com/yuanshen20262026-create/FCL-CE/main/docs/version_map.json` | 补充兜底（与安卓 v0.2.3 下载镜像同前缀域名，**仅作第 4 候选**，不替代前三个） |

- 语序按系统语言：`Locale.preferredLanguages.first?.hasPrefix("zh")` 为真（中文环境）时 `[1, 2, 3, 4]`；否则 `[1, 3, 2, 4]`（对齐安卓「英文环境 raw 优先」的排序语义）。
- **每个候选独立超时 6s**，**总预算 15s**（超出预算直接停止继续尝试并返回诚实的失败信息，避免用户等待 4×6s）。请求设置 `cachePolicy = .reloadIgnoringLocalCacheData`（绕过本地 URLCache，镜像边缘缓存滞后由 raw / gh-proxy 兜底吸收——这一点写入提示文案说明）。
- 载荷校验：`trim` 后必须以 `[` 开头（安卓同语义，防止把 403/404 错误页当版本表），且 `JSONDecoder` 解码为 `[RemoteVersionEntry]` 成功；`data` 为空/非 2xx/非 JSON 均换下一个候选。
- **任何候选都失败** → 返回 `.failure(FclError(code: "UPDATE_CHECK_FAILED", reason: "已尝试 N 个镜像均失败：<每个候选的失败原因摘要>", suggestion: "检查网络或稍后重试；也可浏览器手动打开发布页"))`。**绝不回退成成功、绝不假装「已是最新」**；日志用 `Logging.structured`（只记录镜像 host、耗时、失败类别，不记录任何凭据）。

**A-2 平台过滤（防止跨端污染，本轮最关键的正确性约束）**

`version_map.json` 单条结构（已核对 `docs/version_map.json`，30 条）：`type`(release/beta)、`versionCode`(Int)、`versionName`(String)、`date`(String)、`description`([{lang,text}])、`url`(APK，可缺省)、`ipaUrl`(iOS IPA，可缺省)。iOS 侧规则：

1. **iOS 候选判定**：`resolveIPAURL(entry)` 非空才算 iOS 条目——优先取 `ipaUrl`（非空且以 `.ipa` 结尾，大小写不敏感）；否则回退取 `url`（当 `url` 以 `.ipa` 结尾时）。**无 `.ipa` 的条目一律跳过**（典型的 `url` 指向 `.apk` 且无 `ipaUrl` 的条目，如 `versionCode=26/29` 等，绝不能拿来当 iOS 更新，反过来安卓侧同理——iOS 侧也绝不下发 APK 链接）。
2. **取最高 versionCode**：在 iOS 候选中按 `versionCode` 降序取第一条；同 `versionCode` 时按 `compareVersionNames` 降序、再按 `ipaUrl` 字典序升序（保证确定性，纯函数）。注意 `docs/version_map.json` 的 `ipaUrl` 存在断档（v0.2.9 条目无 `ipaUrl`），因此「最高 versionCode 的 iOS 条目」可能不是最高 `versionCode` 的总条目——必须**先过滤再取最大**，不得用总列表第一条硬算。
3. **是否为新版本**：见 A-3。

**A-3 版本比较（当前版本来自 `Bundle.main`，不再硬编码）**

- 读取：`Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String`（当前 `App/Info.plist` 为 `0.2.6`）与 `CFBundleVersion`（当前为 `1`）。**不改版本号**，只动态读取；解析失败时用 `"0.0.0"` 并在 `message` 中明确标注「无法读取当前版本」而非静默当作已是最新。
- 主比较键 = **点分数字 `versionName`**：`compareVersionNames("0.2.10", "0.2.6") == .orderedDescending`（按 `.` 切分、逐段按整数比较，缺失段视为 0；段内含非数字时先取前导数字，仍无法解析则按字符串比较并在日志记 warning）。依据：iOS `CFBundleVersion`（1）与安卓 `versionCode`（26/28/30）**不同源**，直接用 `versionCode > build` 会把 0.2.6 误判为「有更新」。
- `versionCode` 的使用方式：
  - 用于**候选排序**（先过滤再取最大 versionCode）；
  - 用于「versionName 相等」时的兜底：先按 versionName 等值在版本表中反查当前 `versionCode`（`resolvedCurrentVersionCode(entries:shortVersion:build:)`：匹配 `versionName == shortVersion` 的条目取其 `versionCode`，否则用 `Int(build)`）；仅当 `candidate.versionCode > currentCode` 时判为新版本，且该路径在 `message` 中附加说明「按版本表 versionCode 兜底判定」。
  - 若 `versionName` 与当前 `CFBundleShortVersionString` 完全相等且反查不到更大的 versionCode → **已是最新**（不因为 build 号不同而误报）。
- `currentVersion` / `latestVersion` 在 `UpdateNotice` 中同时保留字符串版本名与 `versionCode`（`versionCode` 为可选），便于 UI 与日志诊断。

**A-4 输出模型与四态 UI**

- `UpdateNotice`（扩展，保持 `Identifiable` / `Hashable`）：`identifier`、`currentVersion`、`currentVersionCode?`、`latestVersion`、`latestVersionCode?`、`title`、`message`（版本说明，按系统语言在 `description` 中优先 `zh`/`en`，缺省取第一条）、`documentURL`（保留现有 `distributionDocumentURL` 侧载文档链接）、`ipaURL?`（来自 `ipaUrl`，可空）、`isUpdateAvailable: Bool`、`releaseDate?`、`checkedAt: Date`。
- Service 签名：`func check(currentVersion: String? = nil, build: String? = nil) async -> Result<UpdateNotice, FclError>`（参数默认 `nil` 时内部读 `Bundle.main`，便于测试注入）。
- `UpdateNoticeView` 四态（本地 `enum Phase { case checking; case upToDate(UpdateNotice); case available(UpdateNotice); case failed(FclError) }`）：
  - `checking`：`ProgressView` +「正在检查更新（依次尝试 N 个镜像）…」；
  - `upToDate`：标题「已是最新版本」、当前/最新版本、说明、打开侧载文档；
  - `available`：标题「发现新版本 x.y.z」、当前 → 最新、版本说明、**IPA 下载链接（`Link`，系统浏览器打开）**、**侧载说明**（TrollStore 覆盖安装 / 17.0.1+ AltStore·SideStore 重签；**不自动安装、不调用 `itms-services`、不下载到沙盒**）、侧载文档链接、可选「复制 IPA 链接」按钮（`UIPasteboard`，仅用户主动点击）；
  - `failed`：橙色诚实失败卡片（错误码 + `reason` + `suggestion` +「重试」按钮）；**不得显示「已是最新」**。
- 全部文案保留 D4 决策：**iOS 侧载版不做应用内自更新**，只给提示与链接。

**A-5 纯函数拆分（可单测）**：镜像候选生成、载荷校验/解码、iOS 候选过滤、最高版本选择、点分版本比较、当前 versionCode 反查、版本说明语言选择——全部放在无 I/O 的 `UpdateCheckPolicy`；`UpdateCheckService` 只负责网络、超时预算、日志与结果组装。

#### 1.3 增量 B 详细方案（内置动态壁纸 + 对比度自适应）

**B-1 资源与打包**

- 复制两份**本项目 FCL-CE 自有**视频资源到 iOS 仓库（来源注明为 FCL-CE 自研资源，非第三方素材）：
  - `/workspace/FCL/FCL/src/main/res/raw/wallpaper_moon.mp4`（1,333,589 B ≈ 1.27 MB）→ `Resources/Wallpapers/wallpaper_moon.mp4`
  - `/workspace/FCL/FCL/src/main/res/raw/wallpaper_dragon.mp4`（1,155,709 B ≈ 1.10 MB）→ `Resources/Wallpapers/wallpaper_dragon.mp4`
- `project.yml` 的 `resources:` 增加一项 `- path: Resources/Wallpapers`（**本轮唯一需要改动的配置**）。同时新增 `Resources/Wallpapers/PROVENANCE.md` 记录资源来源、字节数、所属项目与许可（GPL-3.0 / FCL-CE 自有）。
- **Bundle 查找路径的兼容处理**：XcodeGen 的 `resources: - path: Resources/Wallpapers` 默认把该目录内文件逐个加入 Resources build phase（**产物里通常落在 `.app` 根，而非 `Wallpapers/` 子目录**，具体取决于 XcodeGen 版本是否按 folder reference 处理）。因此 `BuiltinWallpaper.videoURL(in:)` 做**两级查找**：先 `bundle.url(forResource: name, withExtension: "mp4", subdirectory: "Wallpapers")`，失败再 `bundle.url(forResource: name, withExtension: "mp4")`；命中后 `Logging.structured` 记录命中的相对路径，两级都失败 → `Logging.error` 并让背景组件**降级为静态渐变**（诚实降级，绝不黑屏、不崩溃）。这一条列入「编译/运行时不确定点」。

**B-2 数据模型（`BuiltinWallpaper`）**

| 字段 | moon | dragon | 说明 |
|---|---|---|---|
| `id` | `"moon"` | `"dragon"` | 稳定持久化标识 |
| `displayName` | 「月下星轨」 | 「龙焰剑舞」 | 对应安卓 `wallpaper_moon_name` / `wallpaper_dragon_name` 语义（中文名自拟，原创） |
| `videoResourceName` | `wallpaper_moon` | `wallpaper_dragon` | 不带扩展名 |
| `videoFileExtension` | `mp4` | `mp4` | |
| `colorHex`（亮主色） | `#D81B60` | `#AB47BC` | 与安卓 `color` 同值 |
| `colorDarkHex`（暗主色） | `#A81856` | `#7B1FA2` | 与安卓 `colorDark` 同值 |
| `color2Hex`（亮辅色） | `#7E57C2` | `#EC407A` | 与安卓 `color2` 同值 |
| `color2DarkHex`（暗辅色） | `#5E35B1` | `#AD1457` | 与安卓 `color2Dark` 同值 |

`WallpaperKind` 扩展为 5 个 case（保持 `String, Codable, CaseIterable, Hashable`）：

```
case gradient        // 旧数据兼容
case image           // 旧数据兼容
case system          // 旧数据兼容
case builtinMoon     // 新增：内置壁纸 moon
case builtinDragon   // 新增：内置壁纸 dragon
```

- **Codable 向后兼容论证**：旧 `config.json` 里 `wallpaperKind` 的原始值只有 `"gradient"/"image"/"system"`，扩展 case 后这些原始值仍能逐字解码；`CaseIterable.allCases` 会多出两项，因此 `ThemeSettingsView` 的壁纸 Picker 必须改为不直接把 `allCases` 全量列出（内置壁纸由专门的「内置动态壁纸」区块选择，Picker 只列 `.gradient/.image/.system`），否则会出现 rawValue 直出的英文项。
- `ThemeSettings` 扩展（**新增字段一律 Optional，否则旧的 `config.json` 解码会因缺 key 失败**——Swift 合成的 `Decodable` 对非可选属性不会使用默认值）：
  - `primaryDarkHex: String? = nil`（暗色主色）
  - `accentDarkHex: String? = nil`（暗色辅色）
  - `builtinWallpaperID: String? = nil`（当前应用的内置壁纸 id，`"moon"` / `"dragon"`；与 `wallpaperKind` 冗余但便于面板可读性分支判定与未来扩展）
  - 既有 `primaryHex` = 亮主色（`colorHex`），`accentHex` = 亮辅色（`color2Hex`）；**不新增非可选字段、不改既有字段名/类型/默认值**。
- 选择内置壁纸时的写入（换装）：`primaryHex = colorHex`、`primaryDarkHex = colorDarkHex`、`accentHex = color2Hex`、`accentDarkHex = color2DarkHex`、`wallpaperKind = .builtinMoon/.builtinDragon`、`builtinWallpaperID = id`；由 `ThemeStore.applyBuiltinWallpaper(id:)` 一次写透并持久化。暗色模式取 `*DarkHex`（缺省回退亮色），亮色模式取亮色。

**B-3 播放层（原创 `LoopingVideoBackgroundView`）**

- 视图层级：`LoopingVideoBackgroundView: UIViewRepresentable` → `LoopingVideoPlayerView: UIView`（`override class var layerClass: AnyClass { AVPlayerLayer.self }`，避免 `UIViewRepresentable` 里手写 `layoutSubviews` 同步 layer frame 的坑；`playerLayer.videoGravity = .resizeAspectFill`）。
- 播放：`AVQueuePlayer()` + `AVPlayerLooper(player: queuePlayer, templateItem: AVPlayerItem(url: url))`；`isMuted = true`；`actionAtItemEnd = .none`（由 looper 负责循环）；**不设置 `AVAudioSession`**（不抢占/打断用户正在播放的音乐；仅静音播放画面）。
- 生命周期：
  - `makeUIView`：解析资源 → 配置播放器 → `play()`；资源缺失 → 记录 error 并让上层回退渐变（`configure` 返回 `false`）。
  - `updateUIView`：`resourceName` 变化才重建 looper；`isPaused` 变化时 `pause()/play()`。
  - `dismantleUIView`：`teardown()` —— `looper?.disableLooping()`、`queuePlayer?.pause()`、`queuePlayer?.removeAllItems()`、`playerLayer.player = nil`、`queuePlayer = nil`、`looper = nil`，并移除 `NotificationCenter` 观察者。**禁止持有强引用环**（通知闭包用 `[weak self]`）。
  - `UIApplication.didEnterBackgroundNotification` → `pause()`；`willEnterForegroundNotification` → 仅当未被显式 `isPaused` 时 `play()`。
  - `UIApplication.didReceiveMemoryWarningNotification` → `teardown()` 并标记 `needsRebuild = true`，回到前台/下次 `updateUIView` 重建（与 `MetalSurface` 的保守降级风格一致）。
- **不使用 `AVPlayerViewController`**（无系统全屏控件、无画中画/控制条）；只做无交互背景层（`isUserInteractionEnabled = false`）。
- 内存：每个播放器持有 1 个 `AVPlayerItem` + looper 的副本队列（通常 2 个 item）。设计上**全应用只保留 1 个根背景播放器**；设置页的壁纸卡片用**静态四色预览**而非第二个视频播放器（避免同时跑两路解码管线）。用户点「应用」后根背景自动切换，即为真实视频预览。

**B-4 WCAG 对比度自适应（原创 `ThemeContrast`）**

按安卓 `ThemeContrast.kt` 的**算法语义**（不拷代码）用 Swift 独立实现，纯值类型、不依赖 UIKit/Android：

- 常量：`minTextContrast = 4.5`（AA 正文）、`targetTextContrast = 7.0`（AAA 正文，为半透明面板下的视频明暗波动预留余量）、`livePanelLightHex = "#F2F4F4F4"`、`livePanelDarkHex = "#F2161616"`、`mixSteps = 20`。
- 公式：`linearize(c) = c <= 0.03928 ? c/12.92 : pow((c + 0.055)/1.055, 2.4)`；`luminance = 0.2126R + 0.7152G + 0.0722B`（sRGB 通道先 /255）；`contrast = (lighter + 0.05) / (darker + 0.05)`（1.0 ~ 21.0）。
- `composite(foreground, background)`：按前景 alpha 逐通道整数混色（alpha=255 直接返回前景；alpha=0 返回不透明背景）；`readableColor(preferred,background,targetContrast:)`：
  1. 背景按不透明处理（`background.opaque`，与安卓 `bg or 0xFF000000` 同语义）；
  2. 先 `composite(preferred, bg)`，若 `contrastRatio >= target` 直接返回（**优先保留原主题色**）；
  3. 否则在纯黑/纯白中取与背景对比度更高者为混色方向与兜底（**不能按亮度 0.5 二分会选错**，例如 `#777777` 背景上纯黑优于纯白）；
  4. 以 20 步线性混色 `mix(base, fallback, step/20)`（四舍五入 `+0.5`），返回首个达标色；
  5. 仍不达标返回兜底纯黑/纯白。
- 语义差异说明（诚实）：安卓面板色是 `#F2F4F4F4`（约 95% 不透明），`readableColor` 把背景当不透明计算，是「用 7:1 目标覆盖 95% 面板 + 视频波动」的保守近似；iOS 侧沿用同一近似并把它写进注释与文档。
- 使用点：内置壁纸生效时——（a）`ThemeSettingsView` 壁纸卡片/预览面板底色用 `livePanelLightHex / livePanelDarkHex`，其上的标题/说明/色值文字用 `readableColor(preferred: accent, background: panel, target: 7.0)`；（b）`ThemeBackgroundView` 在视频上方叠加可读性遮罩（见 B-5），面板内文字依旧按 7:1 校正；（c）`ThemeStore.readableAccentHex(for:isDark:)` 对外暴露给其它设置页展示使用（**不强行改造全站每个文字颜色**，避免大范围 UI 回归；范围与风险见「待明确事项」）。

**B-5 全应用背景与可读性保障**

- `ContentView` 改为 `ZStack`：最底层 `ThemeBackgroundView(settings: container.themeStore.settings).ignoresSafeArea()`，上层为原有 `TabView`（保持 8 个 Tab 与 `.environmentObject` 注入不变）。
- `ThemeBackgroundView` 按 `ThemeSettings` 分支：
  - `.gradient`（默认）/ 无法解析颜色 → `LinearGradient`（`primaryHex → accentHex`，按 `opacity` 调整不透明度）；
  - `.system` → `Color(.systemBackground)`；
  - `.image` → 资源存在则 `Image(backgroundImageName)` 铺满（`resizable().scaledToFill()`），缺失回退渐变；
  - `.builtinMoon/.builtinDragon` → `LoopingVideoBackgroundView(resourceName:)`；资源缺失/配置失败 → 回退该壁纸四色渐变 + error 日志。
- **可读性保障**：内置壁纸时在视频之上叠加一层按亮/暗外观变化的半透明遮罩（亮色：白 0.28；暗色：黑 0.35）并保持播放器 `isUserInteractionEnabled = false`；页面内既有卡片继续使用 `.thinMaterial`（已是代码库现状）；壁纸相关面板用 B-4 的高不透明度面板色 + `readableColor`。
- **Tab 栏 / 导航栏透明化**：`FCLApp.init()` 中配置 `UITabBarAppearance` / `UINavigationBarAppearance`（`configureWithTransparentBackground()`，`UITabBar.appearance().standardAppearance` 与 `scrollEdgeAppearance`（deployment target 15.0，可直接用）），让 `ScrollView` 类页面透出背景；`Form` 页面在 iOS 15 下仍会保留系统分组背景（iOS 16+ 才有 `.scrollContentBackground(.hidden)`，本轮禁用），这是**已知限制**，不宣称「所有页面全透明」。
- **全局可读性风险**：见「待明确事项 §6」。

**B-6 设置页交互**

`ThemeSettingsView` 新增「内置动态壁纸」Section：

1. 两张卡片（moon / dragon）：静态四色预览条 + 名称 + 四色色值 + 推荐对比度徽标（`ThemeContrast.contrastRatio(accent, panel)` 显示）；点击即把该壁纸写入 `draft`（不落盘），点「保存主题」才持久化。
2. 「保存主题」改为显示失败原因（不再 `try?` 静默）；成功/失败都写 `Logging`。
3. 对比度自检区：展示 `ThemeContrast.assertions()` 的结果（纯函数断言，见 B-7），一行「N/N 通过」。
4. 保留原有主色/辅色文本输入、透明度、动画速度、UI 缩放；壁纸 Picker 只列 `.gradient/.image/.system`（内置壁纸走上面的卡片）。

**B-7 可单测的纯函数断言（无 XCTest target 下的落地方式）**

当前 `project.yml` **没有测试 target**，且本轮规定唯一配置改动是 `resources`，因此不新增测试 target。设计改为：

- `ThemeContrast.assertions() -> [ThemeContrastAssertion]`：纯函数，返回一组具名的布尔断言，语义对齐安卓 `ThemeContrastTest`（关键断言）：
  1. 纯黑/纯白对比度 ≈ 21.0（误差 < 0.01）；同色对比度 = 1.0；
  2. `composite(alpha=0)` 返回不透明背景；`composite(alpha=255)` 返回前景；
  3. `readableColor` 在原色已达标（例如 `#000000` on `#FFFFFF`）时原样返回；
  4. 4 组壁纸四色（moon/dragon × 亮/暗）在 `#F2F4F4F4` / `#F2161616` 面板上按 `target=7.0` 校正后 `contrastRatio` ≥ 7.0（逐条断言，共 8 条）；
  5. `#777777` 背景的兜底方向为纯黑（与亮度 0.5 二分的错误实现区分开）；
  6. `luminance` 单调性：白 > 灰 > 黑。
- 这些断言在 `ThemeSettingsView` 的「对比度自检」区展示，同时是未来若加 XCTest target 时 `XCTAssertTrue(ThemeContrast.assertions().allSatisfy { $0.passed })` 的唯一真源（不复制断言逻辑）。
- 同理，增量 A 的 `UpdateCheckPolicy.assertions()` 覆盖：镜像候选顺序（中文/英文两种）、iOS 过滤（无 ipaUrl 的 `.apk` 条目被跳过）、最高 versionCode 选择、`0.2.10 > 0.2.6`、`0.2.6 == 0.2.6` 不误报、非法 payload 解码失败。展示在 `UpdateNoticeView` 底部折叠区（`DisclosureGroup`，iOS 15 可用）——默认收起，避免干扰用户。

#### 1.4 增量 C 详细方案（运行时深化）

**C-1 M5 真实沙盒扫描（只读、不写、不崩溃）**

新增 `Runtime/MinecraftLocalScanner.swift`：

- 输入：`MinecraftDirectoryLayout`（默认 `Paths.applicationSupportRoot/.minecraft`）、`PlatformContext`（默认 `.iosBeta`）、`FileManager`（默认 `.default`，可注入测试）。
- 流程：
  1. `FileManager.fileExists(atPath: versionsDirectory.path, isDirectory:)`；**目录不存在** → 返回 `LocalScanResult(versionsDirectoryExists: false, versions: [], ...)` 且 `honestNotice` 为「未发现 `.minecraft/versions` 目录：尚未部署真实版本，属正常状态（非错误）」；**不抛错、不崩溃、不创建目录**。
  2. `contentsOfDirectory(at:includingPropertiesForKeys:[.isDirectoryKey], options: [.skipsHiddenFiles])`，`do/catch` 失败 → 记入 `scanWarnings` 并返回空列表。
  3. 对每个子目录（按名称排序）：期望 JSON 路径 `layout.versionJsonURL(id)`；不存在 → 记 `scanWarnings` 并跳过该目录（不算版本）。
  4. 读取 `Data(contentsOf:)`（失败 → warning + 该版本 `parseError`）；`VersionJsonLoader.load(from:)`：
     - `.failure(error)` → 生成 `InstalledVersionSummary`（`parseError` 非空、`isFullyReady = false`），**继续扫下一个版本**；
     - `.success(manifest)` → `ClasspathBuilder.resolve(manifest:layout:platform:.iosBeta)` 得 `jars`/`natives`；检查 `layout.versionJarURL(manifest.id)` 是否存在（`clientJarExists`）；逐个检查 `jars[].localURL` 存在性（`presentJarCount` / `missingJarCount` / `librariesComplete = missingJarCount == 0`）。
  5. assetIndex：`manifest.assetIndex?.id` 为空 → `.noAssetIndexDeclared`；否则检查 `layout.assetIndexJsonURL(indexID)`（**新增** `MinecraftDirectoryLayout.assetIndexJsonURL(_:)` = `assets/indexes/<id>.json`，纯函数增量，不改既有方法）：不存在 → `.indexFileMissing`；存在则 `AssetIndexLoader.load(from:)` 计数对象 → `.indexFilePresent(objectCount:)` 或 `.indexParseFailed(reason:)`（解析失败是诚实结果，不算崩溃）。
  6. 产出 `LocalScanResult`，`summary()` 含版本数、其中「资源齐备」数、扫描告警数；`RuntimeSelfCheckView` 的 M5 卡片拆成两块：**「样例预览」**（保留既有内置样例链路，原有文案不变）与**「沙盒扫描结果」**（新：`Button("扫描本地 .minecraft（只读）")` 触发 + 无目录时显示诚实提示 + 每个版本一行摘要 + 告警列表）。
- 诚实标注：明确「只读扫描，不下载、不校验 SHA-1（可后续加）、不启动游戏；真实启动仍需真机侧载 + JRE/图形库（V9/V11）」。**`minecraftChainStatus` 仍恒 `.codeReadyUnverified`**，扫描成功也不置为 `.verifiedOnDevice`（扫描 ≠ 真机运行时验证）。

**C-2 M4 输入驱动方块旋转（可交互自检，仍不注入游戏）**

- 纯函数输入模型 `Runtime/CubeInputModel.swift`：
  - `struct CubeRotationState: Equatable { var yaw: Float; var pitch: Float; var isAutomatic: Bool }`，`static let automatic`（自动双轴自转，保持 M4 现状）、`static let identity`。
  - `struct CubeInputState: Equatable { var rotation: CubeRotationState = .automatic; var lastPointerX: Float? = nil; var lastPointerY: Float? = nil; mutating func handle(_ event: InputEvent) -> Bool }`（返回是否消费该事件）：
    - `keyDown("arrowLeft"/"arrowRight")` → `yaw ∓ 0.18`；`keyDown("arrowUp"/"arrowDown")` → `pitch ± 0.14`（pitch 夹在 ±1.2 rad，避免倒转）；
    - `pointerDown(x,y)` 记录锚点并置 `isAutomatic = false`；`pointerMove(x,y)` 用与上次锚点的归一化差值 × 2.2 累加 yaw/pitch 并更新锚点；`pointerUp` 清锚点；
    - `gamepadAxis(index=0, x, y)` 映射到 yaw/pitch（阈值 0.15 防抖）；`gyroscope` 本轮保守不消费（返回 `false`）；
    - 任何有效输入都置 `isAutomatic = false`；提供 `mutating func resetToAutomatic()`。
  - `keyDown` 符号用 `KeycodeMap` 既有归一化键符（`arrowUp/arrowDown/arrowLeft/arrowRight`，大小写不敏感匹配）。
- 渲染链路（保持单一渲染通道复用):
  - `BlockScene` 新增重载 `static func mvpColumnMajor(yaw: Float, pitch: Float, aspectRatio: Float) -> [Float]`（与既有 `mvpColumnMajor(timeSeconds:aspectRatio:)` 使用同一套透视/平移/`rotateX * rotateY` 组合，仅旋转角来源不同）；既有函数改为委托：`yaw = t*0.5, pitch = t*0.3`（**行为与输出逐位不变**，回归安全）。
  - `CubeRenderer` 增 `private var rotation: CubeRotationState = .automatic` 与 `func setRotation(_ state: CubeRotationState)`；`encode` 中 `rotation.isAutomatic ? BlockScene.mvpColumnMajor(timeSeconds: elapsed, aspectRatio: aspect) : BlockScene.mvpColumnMajor(yaw: rotation.yaw, pitch: rotation.pitch, aspectRatio: aspect)`。
  - `MetalSurface` 增 `var inputRotation: CubeRotationState = .automatic { didSet { cubeRenderer?.setRotation(inputRotation) } }`，并在 `buildPipeline()` 创建 `CubeRenderer` 后同步当前 `inputRotation`。
  - `GameSurfaceHostingView` 增 `var inputRotation: CubeRotationState = .automatic`，在 `makeUIView` / `updateUIView` 同步到 `MetalSurface`。
- `RuntimeSelfCheckView` 交互闭环（**不绕过 `InputBridge`**）：
  - `onAppear` 注册 `InputBridge.shared.addListener { event in ... }`（保存 `ListenerID`），`onDisappear` 注销；回调里 `cubeInputState.handle(event)`，变化时更新 `@State cubeRotation`；
  - 自检表面加 `DragGesture(minimumDistance: 0)`，把触点归一化到 0...1（用 `GeometryReader` 读取尺寸）后 `InputBridge.shared.send(.pointerDown/.pointerMove/.pointerUp)`；
  - 提供 4 个方向按钮（无障碍可达）发送 `.keyDown(symbol: "arrowLeft"/"arrowRight"/"arrowUp"/"arrowDown")` +「重置自动旋转」按钮发送重置（本地调用 `resetToAutomatic()` 并同步 `@State`）；
  - 文案更新为「M4 几何自检（可交互旋转）：事件经 `InputBridge` 分发，仅作用于本自检立方体，**未注入游戏**」，沿用 `InputBridge` 既有 `snapshot().summary()` 的「（未注入游戏）」后缀与日志语义。
- 不变量：`InputBridge.forwardingContract().injectionEnabled` 仍恒 `false`；不新增任何 native 注入符号；不改变 `RuntimeBridge` 的任何状态判定。

#### 1.5 架构模式与依赖方向

- 沿用单向依赖 `Features → Core → Runtime`：
  - 增量 A：`Features/Settings/UpdateNoticeView` → `Core/Services/UpdateCheckService` → `Core/Services/UpdateCheckPolicy` + `Core/Models/UpdateManifest`；纯函数层不依赖 SwiftUI。
  - 增量 B：`App/ContentView`、`Features/Settings/ThemeSettingsView` → `Core/Views/*`（SwiftUI/AVFoundation 包装）+ `Core/Stores/ThemeStore` → `Core/Models/BuiltinWallpaper` / `ThemeSettings` + `Core/Utils/ThemeContrast`（纯 Foundation）。
  - 增量 C：`Features/Settings/RuntimeSelfCheckView` → `Runtime/MinecraftLocalScanner`（依赖既有 `VersionJsonLoader`/`ClasspathBuilder`/`AssetIndexLoader`/`MinecraftDirectoryLayout`）与 `Runtime/CubeInputModel`（依赖既有 `InputEvent` 定义，**不反向依赖 Features**）；`Runtime/CubeRenderer` ← `MetalSurface` ← `GameSurfaceHostingView`。
- 纯函数层（`UpdateCheckPolicy`、`ThemeContrast`、`CubeInputModel`、`MinecraftLocalScanner` 的摘要计算）不依赖 UIKit/SwiftUI/AVFoundation，保证可脱离 UI 单测与云端编译。
- 无新增第三方包、无 bridging header、无 `.metal` 文件、无 `project.yml` 之外的新配置。

#### 1.6 iOS 15 / Swift 5.9 兼容白名单与黑名单

| 白名单（本轮允许使用） | 说明 |
|---|---|
| `URLSession.shared.data(for:)` / `data(from:)`（async/await） | iOS 15.0+ 公开 API |
| `JSONDecoder` / `Bundle.main.object(forInfoDictionaryKey:)` | Foundation |
| `AVFoundation`：`AVQueuePlayer`、`AVPlayerItem`、`AVPlayerLooper`（iOS 10+）、`AVPlayerLayer`、`AVLayerVideoGravity` | 仅 `AVFoundation`；**不使用** `AVPlayerViewController`（AVKit） |
| `UIViewRepresentable`、`UIView.layerClass`、`.thinMaterial` / `Material`、`LinearGradient`、`DisclosureGroup`、`ProgressView` | iOS 15 均可用 |
| `UITabBarAppearance` / `UINavigationBarAppearance`、`UITabBar.scrollEdgeAppearance` | iOS 13 / 15 公开 API（deployment target = 15.0，无需 `#available` 分支；仍建议保留 `if #available(iOS 15.0, *)` 防御书写） |
| `UIPasteboard.general.string`（仅「复制链接」按钮） | 公开 API |
| `FileManager.contentsOfDirectory(at:includingPropertiesForKeys:options:)`、`Data(contentsOf:)` | Foundation（只读） |

| 黑名单（本轮严禁） | 原因 |
|---|---|
| `@Observable`（iOS 17+）、`SwiftData`、Swift 6 严格并发 / `Sendable` 强制检查、`@MainActor` 强注解扩散 | 最低 iOS 15 / Swift 5.9 |
| iOS 16+ API：`.scrollContentBackground(.hidden)`、`NavigationStack`、`Charts`、`Grid` 等 | 部署目标 15.0 |
| `AVPlayerViewController`、画中画、`AVAudioSession` 配置 | 避免系统控件/打断用户音频 |
| 第三方包（Alamofire / Kingfisher / SwiftUIX / Cache 等） | 零第三方依赖红线 |
| 任何 `.a/.dylib/.framework/.xcframework`、JRE、GL 库 | 零第三方二进制红线 |
| 私有 API、`dlopen` 第三方库 | 合规红线 |
| 改版本号（`Info.plist` 0.2.6/1 保持不变）、改 `.github/workflows/**` | 本轮约束 |
| 除 `resources` 外的 `project.yml` 变更（含新增测试 target） | 本轮约束 |

#### 1.7 逐文件改动与理由（最小增量）

| 文件 | 改动 | 理由 |
|---|---|---|
| `project.yml` | 修改（`resources` 增 `Resources/Wallpapers`） | 不加入资源项，mp4 不会进入 `.app` 包 |
| `Resources/Wallpapers/wallpaper_moon.mp4` / `wallpaper_dragon.mp4` | **新增（复制）** | 内置壁纸视频，来自本项目 FCL-CE 自有资源 |
| `Resources/Wallpapers/PROVENANCE.md` | **新增** | 资源来源与 GPL-3.0 / 自有资源声明 |
| `Core/Models/UpdateManifest.swift` | **新增** | `version_map.json` 条目模型（`Decodable`，含 `ipaUrl`） |
| `Core/Services/UpdateCheckPolicy.swift` | **新增** | 镜像候选/平台过滤/最高版本选择/版本比较/说明语言选择/断言（纯函数） |
| `Core/Services/UpdateCheckService.swift` | 修改 | 真实拉取 + 镜像回退 + 超时预算 + `UpdateNotice` 扩展 + 诚实失败 |
| `Features/Settings/UpdateNoticeView.swift` | 修改 | 四态 UI + IPA 链接 + 侧载说明 + 重试 + 自检折叠区 |
| `Core/Models/BuiltinWallpaper.swift` | **新增** | 两套内置壁纸定义（四色与安卓同值）+ 资源查找（两级） |
| `Core/Models/ThemeSettings.swift` | 修改 | `WallpaperKind` 扩展 2 个 case + 3 个可选字段 + `displayName` |
| `Core/Utils/ThemeContrast.swift` | **新增** | WCAG 对比度 / alpha 合成 / `readableColor` 7:1 自适应 / 断言 |
| `Core/Stores/ThemeStore.swift` | 修改 | `applyBuiltinWallpaper(id:)`、面板色与可读辅色查询 |
| `Core/Views/LoopingVideoBackgroundView.swift` | **新增** | `UIViewRepresentable` + `AVPlayerLayer` + `AVQueuePlayer` + `AVPlayerLooper` 循环静音播放与生命周期 |
| `Core/Views/ThemeBackgroundView.swift` | **新增** | 根背景（渐变/系统/图片/内置视频）+ 可读性遮罩 + `Color(themeHex:)` |
| `App/ContentView.swift` | 修改 | 最底层铺 `ThemeBackgroundView`，TabView 浮于其上 |
| `App/FCLApp.swift` | 修改 | 透明 Tab/导航栏外观配置（iOS 15 公开 API） |
| `Features/Settings/ThemeSettingsView.swift` | 修改 | 内置壁纸选择/静态四色预览/对比度自检/保存失败提示 |
| `Runtime/MinecraftLocalScanner.swift` | **新增** | M5 真实沙盒只读扫描（版本摘要 + 完整性字段） |
| `Runtime/CubeInputModel.swift` | **新增** | 输入 → 旋转角纯函数模型（事件消费语义） |
| `Runtime/BlockScene.swift` | 修改 | 增 `mvpColumnMajor(yaw:pitch:aspectRatio:)` 重载；既有函数委托，行为不变 |
| `Runtime/CubeRenderer.swift` | 修改 | `setRotation` + 按旋转状态选择 MVP |
| `Runtime/MetalSurface.swift` | 修改 | `inputRotation` 透传到 `CubeRenderer` |
| `Runtime/GameSurfaceHostingView.swift` | 修改 | `inputRotation` 透传 |
| `Runtime/MinecraftDirectoryLayout.swift` | 修改 | 增 `assetIndexJsonURL(_:)`（`assets/indexes/<id>.json`） |
| `Features/Settings/RuntimeSelfCheckView.swift` | 修改 | M5 双区块（样例/沙盒扫描）；M4 输入驱动旋转（InputBridge 监听 + 拖拽/方向键/重置） |

> 不变更：`Runtime/RuntimeBridge.swift`、`Runtime/RuntimeCapability.swift`、`Runtime/RendererPolicy.swift`、`Runtime/InputBridge.swift`、`Runtime/KeycodeMap.swift`、`Core/Utils/Paths.swift`、`Core/Utils/Logging.swift`、`Core/Models/FclError.swift`、`App/Info.plist`、`.github/workflows/build-ios.yml`。**`RuntimeBridge` / `RuntimeCapability` 一行不改 → 所有既有不变量天然保持。**

---

### 2. 文件列表及相对路径

| 相对路径 | 状态 | 层 | 说明 |
|---|---|---|---|
| `project.yml` | **修改** | 构建配置 | `resources` 增加 `- path: Resources/Wallpapers`（本轮唯一配置变更） |
| `Resources/Wallpapers/wallpaper_moon.mp4` | **新增（复制）** | 资源 | 来自 `/workspace/FCL/FCL/src/main/res/raw/wallpaper_moon.mp4`（1,333,589 B） |
| `Resources/Wallpapers/wallpaper_dragon.mp4` | **新增（复制）** | 资源 | 来自 `/workspace/FCL/FCL/src/main/res/raw/wallpaper_dragon.mp4`（1,155,709 B） |
| `Resources/Wallpapers/PROVENANCE.md` | **新增** | 资源 | 资源来源、字节数、许可与署名 |
| `Core/Models/UpdateManifest.swift` | **新增** | Core | 版本表条目模型 |
| `Core/Services/UpdateCheckPolicy.swift` | **新增** | Core | 纯函数策略 + 断言 |
| `Core/Services/UpdateCheckService.swift` | 修改 | Core | 真实更新检查 + `UpdateNotice` 扩展 |
| `Features/Settings/UpdateNoticeView.swift` | 修改 | Features | 四态 UI、IPA 链接、侧载说明 |
| `Core/Models/BuiltinWallpaper.swift` | **新增** | Core | 内置壁纸定义 + 资源查找 |
| `Core/Models/ThemeSettings.swift` | 修改 | Core | `WallpaperKind` 扩展 + 可选暗色字段 |
| `Core/Utils/ThemeContrast.swift` | **新增** | Core | WCAG 对比度工具 + 断言 |
| `Core/Stores/ThemeStore.swift` | 修改 | Core | 壁纸换装 + 面板/可读色查询 |
| `Core/Views/LoopingVideoBackgroundView.swift` | **新增** | Core(UI) | 循环静音视频背景 |
| `Core/Views/ThemeBackgroundView.swift` | **新增** | Core(UI) | 全应用背景 + 遮罩 |
| `App/ContentView.swift` | 修改 | App | 根背景装配 |
| `App/FCLApp.swift` | 修改 | App | 透明 Tab/导航栏外观 |
| `Features/Settings/ThemeSettingsView.swift` | 修改 | Features | 壁纸选择/预览/自检/保存提示 |
| `Runtime/MinecraftLocalScanner.swift` | **新增** | Runtime | M5 沙盒只读扫描 |
| `Runtime/CubeInputModel.swift` | **新增** | Runtime | 输入 → 旋转角纯函数 |
| `Runtime/BlockScene.swift` | 修改 | Runtime | 旋转角 MVP 重载 |
| `Runtime/CubeRenderer.swift` | 修改 | Runtime | 接收旋转角 |
| `Runtime/MetalSurface.swift` | 修改 | Runtime | 透传旋转角 |
| `Runtime/GameSurfaceHostingView.swift` | 修改 | Runtime | 透传旋转角 |
| `Runtime/MinecraftDirectoryLayout.swift` | 修改 | Runtime | `assetIndexJsonURL(_:)` |
| `Features/Settings/RuntimeSelfCheckView.swift` | 修改 | Features | M5 双区块 + M4 交互旋转 |

统计：新增 11 个（含 2 个 mp4 + 1 个 PROVENANCE.md）、修改 10 个、复制 2 个二进制（自有资源，非第三方）。

---

### 3. 数据结构与接口（类图）

```mermaid
classDiagram
direction LR

%% ===== 增量 A：更新检查 =====
class RemoteVersionEntry {
  <<struct>>
  +String type
  +Int versionCode
  +String versionName
  +String? date
  +[UpdateDescriptionEntry]? description
  +String? url
  +String? ipaUrl
}
class UpdateDescriptionEntry {
  <<struct>>
  +String lang
  +String text
}
class UpdateCheckPolicy {
  <<utility>>
  +String canonicalVersionMapURL
  +String jsDelivrMirrorURL
  +String fastlyMirrorURL
  +String ghProxyPrefix
  +[URL] mirrorURLs(prefersChinese) [URL]
  +Result~[RemoteVersionEntry], UpdateCheckPolicyFailure~ decodePayload(Data) Result
  +String? resolveIPAURL(RemoteVersionEntry) String?
  +RemoteVersionEntry? selectBestCandidate([RemoteVersionEntry]) RemoteVersionEntry?
  +ComparisonResult compareVersionNames(String, String) ComparisonResult
  +Int? resolvedCurrentVersionCode([RemoteVersionEntry], String, Int) Int?
  +Bool isUpdateAvailable(candidate, entries, currentShortVersion, currentBuild) Bool
  +String releaseNotes([UpdateDescriptionEntry]?, prefersChinese) String
  +(String, Int) readAppVersion(Bundle) (String, Int)
  +[UpdateCheckAssertion] assertions() [UpdateCheckAssertion]
}
class UpdateCheckService {
  +UpdateCheckService shared
  +String distributionDocumentURL
  +String versionMapURL
  +check(currentVersion: String?, build: String?) async Result~UpdateNotice, FclError~
  -fetchVersionMap(prefersChinese) async Result~VersionMapFetch, FclError~
  -evaluate(entries, mirror, current, build) UpdateNotice
}
class UpdateNotice {
  <<struct>>
  +String identifier
  +String currentVersion
  +Int? currentVersionCode
  +String latestVersion
  +Int? latestVersionCode
  +String title
  +String message
  +String documentURL
  +String? ipaURL
  +Bool isUpdateAvailable
  +String? releaseDate
  +Date? checkedAt
  +id String
}
class UpdateNoticeView {
  <<View>>
  -Phase phase
  +body View
  -runCheck() Void
}
class UpdateNoticeViewPhase {
  <<enumeration>>
  checking
  upToDate(UpdateNotice)
  available(UpdateNotice)
  failed(FclError)
}

%% ===== 增量 B：内置动态壁纸 =====
class BuiltinWallpaper {
  <<struct>>
  +String id
  +String displayName
  +String videoResourceName
  +String videoFileExtension
  +String colorHex
  +String colorDarkHex
  +String color2Hex
  +String color2DarkHex
  +BuiltinWallpaper moon
  +BuiltinWallpaper dragon
  +[BuiltinWallpaper] all
  +find(String) BuiltinWallpaper?
  +videoURL(Bundle) URL?
  +previewPalette() [String]
}
class WallpaperKind {
  <<enumeration>>
  gradient
  image
  system
  builtinMoon
  builtinDragon
  +displayName String
  +builtinWallpaperID String?
  +isBuiltin Bool
}
class ThemeSettings {
  <<struct>>
  +String primaryHex
  +String accentHex
  +String? primaryDarkHex
  +String? accentDarkHex
  +Double opacity
  +Double animationSpeed
  +WallpaperKind wallpaperKind
  +String? builtinWallpaperID
  +Int uiScale
  +String? backgroundImageName
  +ThemeSettings standard
}
class ThemeColor {
  <<struct>>
  +Int red
  +Int green
  +Int blue
  +Int alpha
  +init?(hex: String)
  +hexString() String
  +opaque() ThemeColor
  +ThemeColor black
  +ThemeColor white
}
class ThemeContrast {
  <<utility>>
  +Double minTextContrast
  +Double targetTextContrast
  +String livePanelLightHex
  +String livePanelDarkHex
  +Double luminance(ThemeColor) Double
  +Double contrastRatio(ThemeColor, ThemeColor) Double
  +ThemeColor composite(foreground, background) ThemeColor
  +ThemeColor mix(from, to, ratio) ThemeColor
  +ThemeColor readableColor(preferred, background, targetContrast) ThemeColor
  +String readableHex(preferred: String, background: String, target: Double) String
  +[ThemeContrastAssertion] assertions() [ThemeContrastAssertion]
}
class ThemeStore {
  -ConfigStore configStore
  +ThemeSettings settings
  +apply(ThemeSettings) throws
  +applyBuiltinWallpaper(String) throws BuiltinWallpaper
  +panelBackgroundHex(isDark) String
  +readableAccentHex(isDark, target) String
  +parseHex(String)
  +deriveAccent(String) String
}
class LoopingVideoPlayerView {
  <<UIView>>
  -AVQueuePlayer? queuePlayer
  -AVPlayerLooper? looper
  -String? resourceName
  +layerClass AnyClass
  +playerLayer AVPlayerLayer
  +configure(resourceName, ext, gravity, bundle) Bool
  +setPaused(Bool) Void
  +teardown() Void
  +pauseForBackground() Void
  +resumeForForeground() Void
  +handleMemoryWarning() Void
}
class LoopingVideoBackgroundView {
  <<UIViewRepresentable>>
  +String resourceName
  +String fileExtension
  +Bool isPaused
  +makeUIView(Context) LoopingVideoPlayerView
  +updateUIView(LoopingVideoPlayerView, Context) Void
  +dismantleUIView(LoopingVideoPlayerView, Coordinator) Void
}
class ThemeBackgroundView {
  <<View>>
  +ThemeSettings settings
  +Bool showsReadabilityOverlay
  +body View
  -builtinBackground(BuiltinWallpaper) some View
  -gradientBackground some View
  -readabilityOverlay some View
}
class FCLApp {
  <<App>>
  +init()
  -configureTransparentChrome() Void
}
class ContentView {
  <<View>>
  +body View
}

%% ===== 增量 C：运行时深化 =====
class MinecraftLocalScanner {
  <<utility>>
  +scan(layout, platform, fileManager) LocalScanResult
  -scanVersion(id, layout, platform, fileManager) InstalledVersionSummary
  -assetIndexStatus(manifest, layout, fileManager) AssetIndexStatus
}
class LocalScanResult {
  <<struct>>
  +String versionsDirectoryPath
  +Bool versionsDirectoryExists
  +[InstalledVersionSummary] versions
  +[String] scanWarnings
  +Date scannedAt
  +summary() String
  +honestNotice() String
}
class InstalledVersionSummary {
  <<struct>>
  +String id
  +String? versionType
  +String jsonPath
  +Bool clientJarExists
  +Int expectedJarCount
  +Int presentJarCount
  +Int missingJarCount
  +Bool librariesComplete
  +Int nativesCount
  +AssetIndexStatus assetIndexStatus
  +String? parseError
  +[String] warnings
  +isFullyReady Bool
  +summaryLine() String
}
class AssetIndexStatus {
  <<enumeration>>
  noAssetIndexDeclared
  indexFileMissing(indexID: String)
  indexFilePresent(indexID: String, objectCount: Int?)
  indexParseFailed(indexID: String, reason: String)
}
class MinecraftDirectoryLayout {
  <<struct>>
  +URL minecraftRoot
  +assetIndexJsonURL(String) URL
}
class CubeRotationState {
  <<struct>>
  +Float yaw
  +Float pitch
  +Bool isAutomatic
  +CubeRotationState automatic
  +CubeRotationState identity
}
class CubeInputState {
  <<struct>>
  +CubeRotationState rotation
  +Float? lastPointerX
  +Float? lastPointerY
  +handle(InputEvent) Bool
  +resetToAutomatic() Void
}
class BlockScene {
  <<utility>>
  +mvpColumnMajor(timeSeconds: Double, aspectRatio: Float) [Float]
  +mvpColumnMajor(yaw: Float, pitch: Float, aspectRatio: Float) [Float]
  +honestLabel() String
}
class CubeRenderer {
  -CubeRotationState rotation
  +setRotation(CubeRotationState) Void
  +encode(encoder, drawableSize) Bool
}
class MetalSurface {
  <<UIView>>
  +CubeRotationState inputRotation
  +MetalRenderMode renderMode
}
class GameSurfaceHostingView {
  <<UIViewRepresentable>>
  +String rendererName
  +MetalRenderMode renderMode
  +CubeRotationState inputRotation
  +MetalSurfaceTelemetry? telemetry
}
class RuntimeSelfCheckView {
  <<View>>
  -CubeInputState cubeInputState
  -CubeRotationState cubeRotation
  -ListenerID? inputListenerID
  -LocalScanResult? localScanResult
  +m5MinecraftCard some View
  +m4RenderChainCard some View
  -runLocalScan() Void
  -registerInputListener() Void
}
class InputBridge {
  +addListener((InputEvent) -> Void) ListenerID
  +removeListener(ListenerID) Void
  +send(InputEvent) Void
}

%% ===== 关系 =====
UpdateCheckService ..> UpdateCheckPolicy : 纯函数策略
UpdateCheckService ..> RemoteVersionEntry : 解码
RemoteVersionEntry *-- UpdateDescriptionEntry : description
UpdateCheckService ..> UpdateNotice : 产出
UpdateNoticeView ..> UpdateCheckService : check()
UpdateNoticeView ..> UpdateNotice : 展示
UpdateNoticeView ..> UpdateNoticeViewPhase : 四态

BuiltinWallpaper ..> WallpaperKind : builtinMoon/builtinDragon
ThemeSettings *-- WallpaperKind : 持有
ThemeStore ..> ThemeSettings : 读写
ThemeStore ..> BuiltinWallpaper : applyBuiltinWallpaper(id)
ThemeStore ..> ThemeContrast : 可读色/面板色
ThemeContrast *-- ThemeColor : 值类型
LoopingVideoBackgroundView ..> LoopingVideoPlayerView : 创建/销毁
ThemeBackgroundView --> LoopingVideoBackgroundView : 内置壁纸分支
ThemeBackgroundView ..> BuiltinWallpaper : 资源解析
ContentView *-- ThemeBackgroundView : 根背景
FCLApp ..> ContentView : 入口
ThemeSettingsView ..> BuiltinWallpaper : 选择/预览
ThemeSettingsView ..> ThemeContrast : 对比度自检
ThemeSettingsView ..> ThemeStore : apply

MinecraftLocalScanner ..> MinecraftDirectoryLayout : 路径
MinecraftLocalScanner ..> LocalScanResult : 产出
LocalScanResult *-- InstalledVersionSummary : 版本摘要
InstalledVersionSummary *-- AssetIndexStatus : 状态
MinecraftLocalScanner ..> VersionJsonLoader : load(from:)
MinecraftLocalScanner ..> ClasspathBuilder : resolve(...)
MinecraftLocalScanner ..> AssetIndexLoader : load(from:)
CubeInputState *-- CubeRotationState : 持有
CubeInputState ..> InputEvent : 消费
BlockScene ..> CubeRotationState : yaw/pitch
CubeRenderer *-- CubeRotationState : 当前旋转
MetalSurface *-- CubeRenderer : cubeSelfCheck 模式
MetalSurface ..> CubeRotationState : inputRotation
GameSurfaceHostingView ..> MetalSurface : 透传
RuntimeSelfCheckView ..> InputBridge : addListener/send
RuntimeSelfCheckView ..> CubeInputState : handle(event)
RuntimeSelfCheckView --> GameSurfaceHostingView : inputRotation
RuntimeSelfCheckView ..> MinecraftLocalScanner : scan()
```

---

### 4. 程序调用流程（时序图）

#### 4.1 更新检查（镜像回退 + 平台过滤 + 四态）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant V as UpdateNoticeView
    participant S as UpdateCheckService
    participant P as UpdateCheckPolicy
    participant N as URLSession
    participant M as 镜像(jsDelivr/fastly/raw/gh-proxy)
    participant L as Logging

    U->>V: 进入「检查更新」
    V->>V: phase = .checking（ProgressView）
    V->>S: await check()
    S->>P: readAppVersion(Bundle.main)
    P-->>S: (short="0.2.6", build=1)
    S->>P: mirrorURLs(prefersChinese)
    P-->>S: [jsDelivr, fastly, raw, gh-proxy]（中文序）
    S->>S: deadline = now + 15s
    loop 依次尝试候选（每候选 timeoutInterval=6s）
        S->>N: data(for: URLRequest(url: candidate, cachePolicy: .reloadIgnoringLocalCacheData))
        alt 2xx 且 trim 以 "[" 开头
            N-->>S: (Data, HTTPURLResponse)
            S->>P: decodePayload(data)
            alt 解码成功且非空
                P-->>S: .success([RemoteVersionEntry])
                Note over S: 命中镜像，跳出循环
            else 解码失败 / 空数组
                P-->>S: .failure(...)
                S->>L: structured("更新检查镜像载荷无效", mirror=host)
            end
        else 超时 / 网络错误 / 非 2xx
            N-->>S: error（或 status）
            S->>L: structured("更新检查镜像失败", mirror=host, reason=类别)
        end
        S->>S: 检查 deadline 是否已过（超时预算 15s）
    end
    alt 全部候选失败或超预算
        S->>L: error("更新检查失败：N 个镜像均失败")
        S-->>V: .failure(FclError UPDATE_CHECK_FAILED, reason+suggestion)
        V->>V: phase = .failed（橙色卡片 + 重试，绝不显示「已是最新」）
    else 命中候选
        S->>P: selectBestCandidate(entries)
        P->>P: 过滤 resolveIPAURL != nil（跳过只有 .apk 的条目）
        P-->>S: candidate（iOS 候选中 versionCode 最高）
        S->>P: isUpdateAvailable(candidate, entries, "0.2.6", 1)
        P->>P: compareVersionNames(candidate.versionName, current) → 0.2.10 > 0.2.6
        P-->>S: true
        S->>P: releaseNotes(candidate.description, prefersChinese)
        P-->>S: "…v0.2.10 修复…"（zh 优先）
        S-->>V: .success(UpdateNotice(isUpdateAvailable=true, ipaURL=…0.2.10.ipa, …))
        V->>V: phase = .available（显示 IPA 链接 + 侧载说明，不自动安装）
    end
    U->>V: 点击 IPA 链接 / 复制链接
    V->>V: Link(系统浏览器) / UIPasteboard.general.string
```

#### 4.2 壁纸选择 → 换装 → 全应用播放

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant TV as ThemeSettingsView
    participant TS as ThemeStore
    participant CS as ConfigStore
    participant TC as ThemeContrast
    participant BW as BuiltinWallpaper
    participant CV as ContentView
    participant TB as ThemeBackgroundView
    participant LV as LoopingVideoBackgroundView
    participant PV as LoopingVideoPlayerView
    participant AV as AVQueuePlayer/AVPlayerLooper
    participant L as Logging

    U->>TV: 进入「主题设置」
    TV->>TS: 读取 settings（AppContainer.themeStore）
    TV->>TC: assertions()
    TC-->>TV: [断言] → 显示「N/N 通过」
    U->>TV: 点击 moon 卡片（静态四色预览）
    TV->>BW: find("moon")
    BW-->>TV: color #D81B60 / colorDark #A81856 / color2 #7E57C2 / color2Dark #5E35B1
    TV->>TC: readableHex(preferred: color2Hex, background: livePanelLightHex, target: 7.0) 等 4 组
    TC-->>TV: 可读前景色（面板文字 7:1 达标）
    TV->>TV: 更新 draft（wallpaperKind=.builtinMoon, primaryHex/accentHex + 暗色字段）
    U->>TV: 点击「保存主题」
    TV->>TS: try apply(draft)（失败 → 显示错误 + Logging.error，不静默）
    TS->>CS: updateTheme(draft) → save → AtomicFile 写 config.json
    CS-->>TS: 成功 / 抛错
    TS-->>TV: 成功（settings 已 @Published 更新）
    Note over TV,CV: AppContainer.themeStore 在根视图共享，ContentView 观察 themeStore.settings
    CV->>CV: body 重新求值
    CV->>TB: ThemeBackgroundView(settings: themeStore.settings)
    TB->>BW: videoURL(in: Bundle.main)
    alt Resources 查找命中（subdirectory "Wallpapers" 或根）
        BW-->>TB: URL(.../wallpaper_moon.mp4)
        TB->>LV: LoopingVideoBackgroundView(resourceName: "wallpaper_moon")
        LV->>PV: makeUIView → configure(...)
        PV->>AV: AVQueuePlayer + AVPlayerLooper(templateItem: AVPlayerItem(url:))
        PV->>AV: isMuted = true; playerLayer.videoGravity = .resizeAspectFill; play()
        PV-->>LV: true（就绪）
        LV->>L: structured("内置壁纸播放器已启动", resource=wallpaper_moon)
    else 资源缺失
        BW-->>TB: nil → 回退四色渐变
        TB->>L: error("内置壁纸资源缺失，降级为渐变背景")
    end
    TB->>TB: 叠加载亮/暗遮罩（亮 0.28 白 / 暗 0.35 黑）
    TB->>TB: 上层 TabView 浮于背景（ScrollView 透出；Form 页保留系统背景）
    Note over PV: 进入后台 → pause()；回前台 → play()；内存警告 → teardown() 降级；离开 → teardown() 释放
```

#### 4.3 M5 真实沙盒扫描与 M4 输入驱动旋转

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant SC as RuntimeSelfCheckView
    participant MS as MinecraftLocalScanner
    participant FM as FileManager(只读)
    participant LAY as MinecraftDirectoryLayout
    participant VJL as VersionJsonLoader
    participant CPB as ClasspathBuilder
    participant AIL as AssetIndexLoader
    participant IB as InputBridge
    participant CI as CubeInputState
    participant GSH as GameSurfaceHostingView
    participant MSF as MetalSurface
    participant CR as CubeRenderer
    participant BS as BlockScene
    participant L as Logging

    %% M5 扫描
    U->>SC: 点击「扫描本地 .minecraft（只读）」
    SC->>MS: scan(layout: .defaultLayout, platform: .iosBeta)
    MS->>FM: fileExists(versionsDirectory, isDirectory)
    alt versions 目录不存在
        FM-->>MS: false
        MS-->>SC: LocalScanResult(versionsDirectoryExists=false, versions=[], 诚实提示)
        SC->>SC: 显示「尚未部署真实版本，属正常状态（非错误）」
    else 目录存在
        FM-->>MS: true
        MS->>FM: contentsOfDirectory(versions, sorted)
        FM-->>MS: [versionDir...]（含读取权限不足等错误 → scanWarnings）
        loop 每个 <id>/<id>.json
            MS->>FM: Data(contentsOf: jsonURL)
            alt 读取/解析失败
                MS->>VJL: load(from:)
                VJL-->>MS: .failure(MinecraftDataError)
                MS->>MS: 记录 parseError + warning，继续下一个版本
            else 解析成功
                VJL-->>MS: MinecraftVersionManifest(id, type, assetIndex, …)
                MS->>CPB: resolve(manifest, layout, .iosBeta)
                CPB-->>MS: ClasspathResolution(jars, natives, clientJarURL, warnings)
                MS->>FM: fileExists(clientJarURL) + 逐个 fileExists(jars[].localURL)
                FM-->>MS: clientJarExists / presentJarCount / missingJarCount
                MS->>LAY: assetIndexJsonURL(indexID)
                MS->>FM: fileExists(assets/indexes/<id>.json)
                alt 存在
                    MS->>AIL: load(from: assetIndex Data)
                    AIL-->>MS: objectCount 或 indexParseFailed
                else 不存在
                    MS->>MS: .indexFileMissing(indexID)
                end
            end
        end
        MS-->>SC: LocalScanResult(versions:[InstalledVersionSummary])
        SC->>L: structured("M5 沙盒扫描完成", fields: versionCount/readyCount/warningCount)
        SC->>SC: 显示「沙盒扫描结果」区块（逐版本摘要 + 告警 + 诚实标注）
    end
    Note over SC: 样例预览区块保留不变；minecraftChainStatus 仍恒 .codeReadyUnverified

    %% M4 输入驱动旋转
    U->>SC: 切换「M4 几何自检立方体」并拖拽 / 点方向键
    SC->>IB: addListener { event in … }（onAppear）
    SC->>IB: send(.pointerDown/.pointerMove/.pointerUp) 或 .keyDown("arrowLeft"…)
    IB->>L: note("输入事件分发（未注入游戏）：…")
    IB-->>SC: 回调 InputEvent
    SC->>CI: handle(event)
    CI-->>SC: true + rotation(yaw/pitch, isAutomatic=false)
    SC->>GSH: GameSurfaceHostingView(inputRotation: rotation)
    GSH->>MSF: updateUIView → inputRotation = rotation
    MSF->>CR: setRotation(rotation)
    loop CADisplayLink renderFrame
        MSF->>CR: encode(encoder, drawableSize)
        CR->>BS: mvpColumnMajor(yaw:pitch:aspectRatio:)
        BS-->>CR: 16 Float 列主序 MVP
        CR-->>MSF: true → present/commit
    end
    U->>SC: 离开自检页
    SC->>IB: removeListener(id)（onDisappear）
```

---

### 5. Anything UNCLEAR（设计假设）

1. **`version_map.json` 中 `ipaUrl` 并非每条都有**（已核对：v0.2.9、v0.2.6 等条目无 `ipaUrl`）。因此「iOS 更新」的语义是「最高 versionCode 且带 `ipaUrl` 的条目」，可能出现「安卓已发 0.2.9 但 iOS 最新仍是 0.2.8」的情况——这是数据本身的事实，iOS 侧不应把无 IPA 的条目当作可下载版本；`UpdateNotice.message` 可通过 `releaseNotes` 展示该条目说明，如用户已是最新 iOS 版本则显示「已是最新」并附文档链接。
2. **iOS `CFBundleVersion` 与安卓 `versionCode` 不同源**（Info.plist 为 `1`，安卓为 26/28/30），因此版本比较主键必须是 `versionName`（点分数字），`versionCode` 只用于候选排序与等名兜底；已在 A-3 写明。
3. **`gh-proxy.com` 只验证过是安卓 v0.2.3 下载镜像前缀**，`UpdateChecker.java` 当前版本表镜像不含它；本设计将其列为第 4 候选兜底，不覆盖前三个已核对候选。
4. **XcodeGen 资源落点**：`resources: - path: Resources/Wallpapers` 是否在 `.app` 内保留 `Wallpapers/` 子目录取决于 XcodeGen 对目录的默认处理（folder reference vs group）；本设计用「两级查找 + 失败降级」吸收此不确定，QA 编译后可从 `.app` 目录树确认实际落点（并入「编译不确定点」）。
5. **`AVPlayerLooper` 的 Swift 签名**：`AVPlayerLooper(player:templateItem:)` 在 iOS 10+ 可用，Swift 侧为非可失败初始化器（部分 Xcode 版本 SDK 注释为可选返回的老签名被弃用）；工程师若遇到可选签名，按 `guard let looper = AVPlayerLooper(...)` 兼容写法处理，二者都不影响行为。
6. **`Form` 页面在 iOS 15 无法透明**（`.scrollContentBackground` 是 iOS 16+），因此「全应用视频背景」在系统设置/表单页会被系统分组背景遮住——属已知限制，不修改每个页面移除 `Form`；可读性风险与兜底见「待明确事项」。
7. **未读取真实 `.minecraft` 的 SHA-1 对象校验**：本轮扫描只校验「文件是否存在 + libraries 数量」，不逐个校验 asset objects 的 SHA-1（性能与首次扫描耗时考量）；需要时可在后续批次复用 `AssetIndexLoader.verify(entry:dataProvider:)` 扩展。
8. **本轮不新增 XCTest target**：纯函数断言以 `ThemeContrast.assertions()` / `UpdateCheckPolicy.assertions()` 形式随代码发布并在 UI 展示；未来若允许改 `project.yml` 加测试 target，可直接对这两个函数做 `XCTAssertTrue(allSatisfy)`。

---

## Part B：任务分解

### 6. Required Packages

**本轮无任何第三方包/二进制**，只用 Apple 公开系统框架（沿用现有 `project.yml`：`SWIFT_VERSION: 5.9`、`IPHONEOS_DEPLOYMENT_TARGET: 15.0`，仅 `resources` 增加一项）：

```
- Foundation (系统框架): URLSession async/await (iOS 15+)、Codable、FileManager、Bundle、Locale、Date
- AVFoundation (系统框架): AVQueuePlayer、AVPlayerItem、AVPlayerLooper (iOS 10+)、AVPlayerLayer、AVLayerVideoGravity
- SwiftUI (系统框架): UIViewRepresentable、Material(.thinMaterial)、LinearGradient、DisclosureGroup、ProgressView、Link
- UIKit (系统框架): UIView、layerClass、UITabBarAppearance、UINavigationBarAppearance、UIPasteboard、UIApplication 通知
- Metal / QuartzCore (既有，不新增): MetalSurface / CubeRenderer / BlockScene（仅透传旋转角）
```

---

### 7. Task List（按实现顺序，5 个任务）

#### T01 · 项目基础设施：壁纸资源打包 + 来源声明

- **Priority**: P0
- **Dependencies**: 无（本轮「项目基础设施」任务：唯一配置变更 + 资源落地）
- **Source Files**:
  - `project.yml`（修改：`resources` 增 `- path: Resources/Wallpapers`）
  - `Resources/Wallpapers/wallpaper_moon.mp4`（新增：复制 `/workspace/FCL/FCL/src/main/res/raw/wallpaper_moon.mp4`，1,333,589 B）
  - `Resources/Wallpapers/wallpaper_dragon.mp4`（新增：复制 `/workspace/FCL/FCL/src/main/res/raw/wallpaper_dragon.mp4`，1,155,709 B）
  - `Resources/Wallpapers/PROVENANCE.md`（新增：来源/字节数/许可/署名）
- **实现要点**：
  1. 逐字节复制（`cp -p`），复制后校验字节数与源文件一致，写入 `PROVENANCE.md`；**不修改视频内容、不转码、不裁剪**。
  2. `project.yml` 仅新增一行资源项，不动其它任何键；不变更版本号、workflow。
  3. `PROVENANCE.md` 写明：资源归属 FCL-CE 项目（本项目自研素材，非第三方素材），GPL-3.0，保留 FCL-Team 署名，源路径 `/workspace/FCL/FCL/src/main/res/raw/`，用途「iOS 内置动态壁纸」。
- **验收**：`xcodegen generate --spec project.yml` 成功；`.app` 内可找到两个 mp4（根目录或 `Wallpapers/` 子目录任一即可，由 T04 的两级查找吸收）；仓库无其它配置变更。

#### T02 · 增量 A：真实更新检查（策略纯函数 + 服务 + 四态 UI）

- **Priority**: P0
- **Dependencies**: 无
- **Source Files**:
  - `Core/Models/UpdateManifest.swift`（新增）
  - `Core/Services/UpdateCheckPolicy.swift`（新增）
  - `Core/Services/UpdateCheckService.swift`（修改）
  - `Features/Settings/UpdateNoticeView.swift`（修改）
- **实现要点**：
  1. `UpdateManifest.swift`：`RemoteVersionEntry`（`type/versionCode/versionName/date/description/url/ipaUrl`，`ipaUrl` 用 `CodingKeys` 映射，`decodeIfPresent` 容忍缺省）+ `UpdateDescriptionEntry(lang,text)`，全部 `Decodable, Equatable`。
  2. `UpdateCheckPolicy.swift`：按 §1.2 A-5 实现全部纯函数——`mirrorURLs(prefersChinese:)`（4 候选，中文 `[jsDelivr, fastly, raw, gh-proxy]` / 非中文 `[jsDelivr, raw, fastly, gh-proxy]`）、`decodePayload(_:)`（trim 后必须 `[` 开头 + `JSONDecoder`，空/非法返回 `.failure`）、`resolveIPAURL`（`ipaUrl` 优先且需 `.ipa` 结尾，否则 `url` 为 `.ipa` 时回退，否则 `nil`）、`selectBestCandidate`（先过滤再按 versionCode 降序、确定性 tie-break）、`compareVersionNames`（点分数字）、`resolvedCurrentVersionCode`、`isUpdateAvailable`（versionName 主比较，等名才用 versionCode 兜底）、`releaseNotes(prefersChinese:)`、`readAppVersion(bundle:)`、`assertions()`。
  3. `UpdateCheckService.swift`：`check(currentVersion: String? = nil, build: String? = nil) async -> Result<UpdateNotice, FclError>`；`URLRequest.timeoutInterval = 6`、总预算 15s（用 `Date` 比较，无计时器）、`cachePolicy = .reloadIgnoringLocalCacheData`；每个候选失败都 `Logging.structured`（host + 失败类别 + 耗时）；全部失败返回 `FclError("UPDATE_CHECK_FAILED", ...)`；`UpdateNotice` 扩展字段（`currentVersionCode/latestVersionCode/ipaURL/isUpdateAvailable/releaseDate/checkedAt`），保留 `distributionDocumentURL`；**禁止**把失败包装成「已是最新」。
  4. `UpdateNoticeView.swift`：本地 `Phase` 四态；`.task { await runCheck() }` + 重试按钮；`available` 态 `Link` 到 `ipaURL`、显示侧载说明（TrollStore / AltStore·SideStore 重签，不自动安装）、可选复制链接；`failed` 态橙色错误卡片；底部 `DisclosureGroup("纯函数自检")` 展示 `UpdateCheckPolicy.assertions()`。
- **验收**：macOS 云端编译通过；`assertions()` 全绿（覆盖 0.2.10 检出 0.2.6、同版本不误报、无 ipaUrl 的 .apk 条目被跳过、非法 payload 失败）；无第三方依赖；不自动下载/安装。

#### T03 · 增量 B 数据层：内置壁纸模型 + WCAG 对比度 + 主题扩展

- **Priority**: P0
- **Dependencies**: T01
- **Source Files**:
  - `Core/Models/BuiltinWallpaper.swift`（新增）
  - `Core/Utils/ThemeContrast.swift`（新增）
  - `Core/Models/ThemeSettings.swift`（修改）
  - `Core/Stores/ThemeStore.swift`（修改）
- **实现要点**：
  1. `BuiltinWallpaper.swift`：`moon` / `dragon` 四色严格取 §1.3 B-2 表（与安卓常量同值）；`videoURL(in:)` 两级查找（`subdirectory: "Wallpapers"` → 根）并对结果 `Logging.structured`；`previewPalette()`；`WallpaperKind` 扩展（`builtinMoon`/`builtinDragon`、`displayName`、`builtinWallpaperID`、`isBuiltin`）。
  2. `ThemeContrast.swift`：`ThemeColor`（解析 `#RRGGBB` 与 `#AARRGGBB`、`hexString` 输出大写 `#RRGGBB`/保留 alpha、`opaque`）、`luminance`、`contrastRatio`、`composite`、`mix`、`readableColor`（20 步混色，黑/白按实际对比度择优，7:1 目标）、`readableHex` 便捷重载、`assertions()`（§1.3 B-7 的 6 类断言，至少 8 条壁纸配色断言）。**不 import UIKit**。
  3. `ThemeSettings.swift`：`WallpaperKind` 增 2 case；`ThemeSettings` 增 `primaryDarkHex: String?`、`accentDarkHex: String?`、`builtinWallpaperID: String?`（**全部 Optional，保持旧 `config.json` 可解码**）；`WallpaperKind.displayName`。
  4. `ThemeStore.swift`：`applyBuiltinWallpaper(id:) throws -> BuiltinWallpaper`（写四色 + kind + id → `apply` 持久化；id 未知抛 `FclError`）；`panelBackgroundHex(isDark:) -> String`（内置壁纸生效返回 `#F2F4F4F4` / `#F2161616`，否则返回中性色）；`readableAccentHex(isDark:target:) -> String`（取 `accentDarkHex ?? accentHex` 或 `accentHex` 作为 preferred，`readableHex` 校正）；保留 `parseHex`/`deriveAccent` 原实现不变。
- **验收**：编译通过；旧格式 `config.json`（仅 `gradient/image/system`）可正常解码；`ThemeContrast.assertions()` 全绿；`ThemeStore` 无 UIKit/AV 依赖。

#### T04 · 增量 B 视图层：循环视频背景 + 全应用背景 + 设置页选择，并做回归确认

- **Priority**: P0
- **Dependencies**: T01、T03
- **Source Files**:
  - `Core/Views/LoopingVideoBackgroundView.swift`（新增）
  - `Core/Views/ThemeBackgroundView.swift`（新增）
  - `App/ContentView.swift`（修改）
  - `App/FCLApp.swift`（修改）
  - `Features/Settings/ThemeSettingsView.swift`（修改）
- **实现要点**：
  1. `LoopingVideoBackgroundView.swift`：`LoopingVideoPlayerView: UIView`（`layerClass = AVPlayerLayer.self`）+ `UIViewRepresentable`；`AVQueuePlayer` + `AVPlayerLooper`、`isMuted = true`、`videoGravity = .resizeAspectFill`、`isUserInteractionEnabled = false`；前后台/内存警告通知（`[weak self]`）；`dismantleUIView` 调 `teardown()` 完整释放；**不创建 `AVPlayerViewController`、不配置 `AVAudioSession`**；资源缺失 `configure` 返回 `false` 由上层降级。
  2. `ThemeBackgroundView.swift`：四分支（渐变/系统/图片/内置视频）+ 遮罩（亮 0.28 白 / 暗 0.35 黑）；内置视频资源缺失回退该壁纸四色渐变 + `Logging.error`；`Color(themeHex:)` 扩展（解析失败回退 `.clear` 并记 warning 一次）。
  3. `ContentView.swift`：`ZStack { ThemeBackgroundView(...).ignoresSafeArea(); TabView {...}.background(Color.clear) }`，保持原有 8 个 Tab、`environmentObject` 注入不变；确保 `.environmentObject(container)` 仍在最外层。
  4. `FCLApp.swift`：`init()` 调用 `configureTransparentChrome()`（`UITabBarAppearance.configureWithTransparentBackground()`、`scrollEdgeAppearance`、`UINavigationBarAppearance` 透明化，`if #available(iOS 15.0, *)` 防御书写）。
  5. `ThemeSettingsView.swift`：壁纸 Picker 只列 `.gradient/.image/.system`；新增「内置动态壁纸」Section（两张静态四色预览卡片 + 名称 + 四色 + `contrastRatio` 徽标，点击写入 `draft`）；新增「对比度自检」Section（`ThemeContrast.assertions()`）；「保存主题」不再 `try?` 吞错——成功/失败都展示结果并 `Logging`；文案删除「动态壁纸当前用静态渐变占位」，改为「内置动态壁纸为循环静音播放；可在壁纸卡片选择后保存生效」。
  6. **回归确认**：默认 `.gradient` 时根背景为渐变，8 个 Tab 功能与既有卡片材质不变；`Form` 页仍为系统背景（已知限制，写入注释）。
- **验收**：编译通过；`dismantleUIView` 可验证释放（日志 + 播放器置 nil）；切后台暂停/回前台恢复；视频缺失时降级渐变不崩溃；不新增第三方包。

#### T05 · 增量 C：M5 真实沙盒扫描 + M4 输入驱动旋转

- **Priority**: P0
- **Dependencies**: 无（仅复用既有 Runtime 类型；建议在 T01–T04 之后批量执行以便统一编译验证）
- **Source Files**:
  - `Runtime/MinecraftLocalScanner.swift`（新增）
  - `Runtime/CubeInputModel.swift`（新增）
  - `Runtime/MinecraftDirectoryLayout.swift`（修改：`assetIndexJsonURL(_:)`）
  - `Runtime/BlockScene.swift`（修改：`mvpColumnMajor(yaw:pitch:aspectRatio:)`）
  - `Runtime/CubeRenderer.swift`（修改：`setRotation` + 按状态选 MVP）
  - `Runtime/MetalSurface.swift`（修改：`inputRotation`）
  - `Runtime/GameSurfaceHostingView.swift`（修改：`inputRotation`）
  - `Features/Settings/RuntimeSelfCheckView.swift`（修改：M5 双区块 + M4 交互）
- **实现要点**：
  1. `MinecraftLocalScanner`：按 §1.4 C-1 实现；目录不存在返回空 + `honestNotice`；每个版本 `VersionJsonLoader` → `ClasspathBuilder` → 文件存在性检查 → `assetIndexStatus`；所有失败都进 `warnings`/`parseError`，**不抛错、不崩溃、不写文件**；结果按 id 排序确定性。
  2. `CubeInputModel`：`CubeRotationState` + `CubeInputState.handle(_:)`（方向键 / 指针拖动 / 手柄轴；pitch 夹 ±1.2 rad；有效输入置 `isAutomatic=false`；`resetToAutomatic()`）；符号匹配大小写不敏感（`arrowUp` 等来自 `KeycodeMap`）。
  3. `BlockScene`：新增旋转角重载，既有 `mvpColumnMajor(timeSeconds:aspectRatio:)` 委托实现（**输出必须与改前逐位一致**）；`CubeRenderer.setRotation` + `encode` 分支；`MetalSurface.inputRotation`（`didSet` 同步 + `buildPipeline` 后同步）；`GameSurfaceHostingView.inputRotation` 透传。
  4. `RuntimeSelfCheckView`：M5 卡片拆「样例预览」（原逻辑不动）与「沙盒扫描结果」（按钮 + 摘要 + 告警 + 诚实标注）；M4 卡片注册 `InputBridge` 监听（`onAppear` 注册、`onDisappear` 注销，防重复注册）、`DragGesture` 发送 `.pointerDown/.pointerMove/.pointerUp`（归一化坐标）、4 个方向按钮发送 `.keyDown`、重置按钮；文案明确「仅作用于自检立方体，未注入游戏」。
  5. **不变量核对**：不修改 `RuntimeBridge.swift` / `RuntimeCapability.swift` / `InputBridge.swift`；`forwardingContract().injectionEnabled == false`；`displayChainStatus`/`minecraftChainStatus` 恒 `.codeReadyUnverified`。
- **验收**：编译通过；沙盒无 `.minecraft` 时不崩溃并给出诚实提示；`BlockScene` 既有 MVP 输出不变；拖拽/方向键使立方体朝输入方向旋转；`InputBridge` 仍仅本地分发、日志仍带「未注入游戏」。

---

### 8. Shared Knowledge（跨文件约定）

| 约定 | 内容 |
|---|---|
| iOS 15 / Swift 5.9 白名单 | 只用 §1.6 白名单 API；`URLSession` async/await、`AVQueuePlayer`/`AVPlayerLooper`/`AVPlayerLayer`、SwiftUI `.thinMaterial`/`DisclosureGroup`/`LinearGradient`、`UITabBarAppearance`；`if #available(iOS 15.0, *)` 可选防御 |
| iOS 15 / Swift 5.9 黑名单 | ❌ `@Observable`、❌ `SwiftData`、❌ Swift 6 严格并发/`Sendable` 强制、❌ iOS 16+ API（`.scrollContentBackground`、`NavigationStack`）、❌ `AVPlayerViewController`、❌ 私有 API、❌ 第三方包/二进制、❌ 改版本号/改 workflow |
| 唯一配置变更 | `project.yml` 只增 `resources: - path: Resources/Wallpapers`；不新增 target、不改签名/bundle id/版本号 |
| Codable 向后兼容 | `ThemeSettings` 新增字段**必须 Optional**（非可选新增字段会让旧 `config.json` 解码整个失败）；`WallpaperKind` 只能**追加** case，不能重命名/删除旧 case；`RemoteVersionEntry` 所有非必填字段用 `decodeIfPresent`；`UpdateNotice` 新增字段给出默认值 |
| 持久化 key | 主题：`config.json` 内 `theme.wallpaperKind`（既有）、`theme.builtinWallpaperID`、`theme.primaryDarkHex`、`theme.accentDarkHex`（新增，与既有 `primaryHex`/`accentHex` 并列）；**不使用 UserDefaults**；文件写入统一走 `ConfigStore.save` + `AtomicFile` |
| 版本读取 | 当前版本一律读 `Bundle.main`（`CFBundleShortVersionString` / `CFBundleVersion`），**禁止硬编码 "0.2.6"**；版本比较主键 = 点分 `versionName`，`versionCode` 仅排序与等名兜底 |
| 更新镜像顺序 | 固定 4 候选：`cdn.jsdelivr.net` → `fastly.jsdelivr.net` → `raw.githubusercontent.com` → `gh-proxy.com/https://raw.githubusercontent.com/...`（中文/英文仅调整 2/3 顺序）；每候选 6s、总预算 15s；载荷 trim 后必须 `[` 开头 |
| 平台隔离红线 | iOS 只认 `ipaUrl`（或回退 `.ipa` 结尾 `url`）；**绝不**把 `.apk` 链接、APK 平台条目下发给 iOS UI；iOS 也**绝不**自动下载/安装 IPA |
| 禁止静默成功 | 更新检查全失败 → `.failure(FclError "UPDATE_CHECK_FAILED")` 且 UI 显示失败态，**不得显示「已是最新」**；`ThemeStore.apply` 失败 → 显示错误 + `Logging.error`（不再 `try?` 吞掉）；壁纸视频缺失 → 降级渐变 + `Logging.error`；沙盒扫描失败 → 进 `warnings`/`parseError` 并在 UI 显示；`RuntimeBridge.start()` 仍恒 `.failure`、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false`、`displayChainStatus`/`minecraftChainStatus` 恒 `.codeReadyUnverified` |
| 日志与隐私 | 统一 `Logging.note` / `Logging.structured` / `Logging.error`（`channel: .launcher`）；日志字段只用 host/版本号/计数/耗时，不落盘任何令牌、不记录完整网络响应；actors 一律脱敏 |
| 主线程契约 | 网络请求与沙盒扫描在 `async` 任务中执行，UI 状态更新回到主线程；`InputBridge` 监听回调已在主线程（`dispatchOnMain`）；`AVPlayer` 生命周期操作（play/pause/teardown）在主线程；SwiftUI `@State` 只在主线程改 |
| 输入语义 | `InputBridge.send()` 的事件**仅用于 M4 自检渲染与统计**，日志与 UI 文案必须保留「未注入游戏」；不得新增 native 注入符号；`forwardingContract().injectionEnabled` 恒 `false` |
| 沙盒路径约定 | `.minecraft` 根 `Paths.applicationSupportRoot/.minecraft`；`versions/<id>/<id>.json`、`versions/<id>/<id>.jar`、`libraries/<relativePath>`、`assets/indexes/<indexID>.json`（新增 `assetIndexJsonURL`）、`assets/objects/<hash前2位>/<hash>`；扫描**只读**，不创建任何目录 |
| 合规与署名 | 两段 mp4 为**本项目 FCL-CE 自有资源**（非第三方素材），允许在 iOS 仓库复用并在 `PROVENANCE.md` 注明来源；GPL-3.0；保留 FCL-Team 署名与「社区非官方版」；洁净室原创，不拷贝 FCL Android / Pojav / Amethyst 业务源码（仅核对颜色常量与算法语义） |
| 可读性约定 | 内置壁纸生效：面板底色用 `#F2F4F4F4`（亮）/ `#F2161616`（暗），其上文字/图标用 `ThemeContrast.readableColor(preferred:background:targetContrast: 7.0)`；背景视频上加亮/暗遮罩；页面卡片沿用 `.thinMaterial` |

---

### 9. Task Dependency Graph

```mermaid
graph LR
    T01["T01 基础设施：壁纸资源 + project.yml<br/>project.yml · 2×mp4 · PROVENANCE.md"]
    T02["T02 增量 A：真实更新检查<br/>UpdateManifest · UpdateCheckPolicy · UpdateCheckService · UpdateNoticeView"]
    T03["T03 增量 B 数据层<br/>BuiltinWallpaper · ThemeContrast · ThemeSettings · ThemeStore"]
    T04["T04 增量 B 视图层<br/>LoopingVideoBackgroundView · ThemeBackgroundView · ContentView · FCLApp · ThemeSettingsView"]
    T05["T05 增量 C：运行时深化<br/>MinecraftLocalScanner · CubeInputModel · BlockScene · CubeRenderer · MetalSurface · GameSurfaceHostingView · MinecraftDirectoryLayout · RuntimeSelfCheckView"]

    T01 --> T03
    T03 --> T04
    T01 --> T04

    style T01 fill:#e6f0ff,stroke:#3366aa
    style T02 fill:#e6ffe6,stroke:#339933
    style T03 fill:#fff4e6,stroke:#cc8800
    style T04 fill:#fff4e6,stroke:#cc8800
    style T05 fill:#f0e6ff,stroke:#7744aa
```

> T02 与 T05 相互独立、且不依赖 T01/T03/T04，可并行；T01→T03→T04 为资源/配置→数据层→视图层的唯一必要链（共 5 个任务，无单文件任务，无长线性链）。

---

## 待明确事项与诚实边界

### 1. 编译不确定点（云端 `macos-latest` QA 阶段重点核对）

| # | 不确定点 | 设计中的处理 | QA 核对方式 |
|---|---|---|---|
| C1 | `AVPlayerLooper(player:templateItem:)` 的 Swift 签名（是否可失败）在个别 Xcode/SDK 版本可能有差异 | 设计为非可失败初始化；若 SDK 为可选返回，用 `guard let` 兼容，行为不变 | 编译日志若报 optional，按 `guard let` 调整（不改设计语义） |
| C2 | `LoopingVideoPlayerView` 里 `override class var layerClass: AnyClass { AVPlayerLayer.self }` + `layer as! AVPlayerLayer` 的强制转换在 Swift 5.9 是否告警 | 与既有 `MetalSurface.metalLayer`（`layer as! CAMetalLayer`）写法一致，已在该文件通过编译；沿用同一模式 | 编译通过且无 warning |
| C3 | `UIViewRepresentable` 的 `dismantleUIView` 静态方法签名（`static func dismantleUIView(_ uiView:Coordinator:)`）与 `MetalSurface` 的 `GameSurfaceHostingView` 一致 | 完全照搬 `GameSurfaceHostingView.dismantleUIView` 的签名模式 | 编译通过 |
| C4 | `Bundle.url(forResource:withExtension:subdirectory:)` 的资源实际落点（根 or `Wallpapers/`） | 两级查找（先 `Wallpapers/` 再根）+ 失败降级渐变 + 结构化日志 | 编译后检查 `.app` 内 mp4 路径；真机/模拟器查看日志 |
| C5 | `URLSession.shared.data(for:)` / `data(from:)` 的 iOS 15 可用性 | 两者均为 iOS 15.0+ 公开 API；统一用 `URLRequest(date:)`→`data(for:)`，不依赖 `data(from:)` | 编译通过（若 `URLSession` async 需 `import Foundation` 即可） |
| C6 | `CFBundleShortVersionString` / `CFBundleVersion` 读取（`Bundle.main.object(forInfoDictionaryKey:) as? String`） | 读取后 `Int(build) ?? 1`，失败时降级字符串 `"0.0.0"` 并在提示中文案标注，不静默 | 断言 `readAppVersion(Bundle.main)` 返回 `("0.2.6", 1)` |
| C7 | `UITabBar.scrollEdgeAppearance` 属性在 iOS 15 的可用性 | deployment target 已为 15.0，可直接赋值；仍用 `if #available(iOS 15.0, *)` 包裹以兼容旧 SDK 头 | 编译通过 |
| C8 | `Locale.preferredLanguages.first?.hasPrefix("zh")` 在模拟器/CI 的默认值 | 纯函数 `mirrorURLs(prefersChinese:)` 已注入布尔，语言检测只是默认值来源 | 断言中文/英文两种候选顺序 |
| C9 | `MinecraftLocalScanner` 中 `FileManager.contentsOfDirectory` 返回顺序与 `Data(contentsOf:)` 错误类型 | 排序后再构造摘要，保证确定性；`do/catch` 包装所有文件操作 | 断言空目录/缺目录/坏 JSON 三条路径不崩溃 |

### 2. 真机验证项（沙箱无 Xcode / 无真机，本轮不宣称已验证）

| # | 验证点 | 成功判据 |
|---|---|---|
| V-A1 | 真实网络下 4 个镜像可达性与载荷可解码 | 至少一个镜像返回可解析 `version_map.json`；命中镜像与耗时记入日志 |
| V-A2 | 平台过滤与版本判定 | 当前 0.2.6 构建应检出 `versionName=0.2.10` 且 `ipaURL` 指向 `FCL-CE-0.2.10.ipa`；无 `ipaUrl` 的 `.apk` 条目不出现；测试注入 `0.2.10` 后显示「已是最新」 |
| V-A3 | 失败诚实性 | 断网/全部镜像不可达时显示失败卡片与重试，不显示「已是最新」 |
| V-B1 | 两段视频在真机/模拟器循环播放（无黑帧、无卡顿、无控件） | `AVPlayerLooper` 无缝循环；切后台暂停、回前台恢复；`dismantle` 后无播放实例残留 |
| V-B2 | 视频体积与包体 | `FCL-CE.ipa` 体积增加约 2.4 MB（两段 mp4 合计 2,489,298 B，未压缩）；下载/安装耗时无明显退化（待 QA 实测） |
| V-B3 | 可读性 | 亮/暗模式下内置壁纸面板文字对比度 ≥ 7:1（断言已覆盖）；全应用背景上各 Tab 卡片文字可读、无「文字溶进视频」；`Form` 页为系统背景（已知限制） |
| V-B4 | 内存与能耗 | 根背景视频 + 自检页 Metal 同时运行时无内存警告；`didReceiveMemoryWarning` 后播放器被释放并可恢复；灭屏/长时间停留无异常耗电（待真机） |
| V-C1 | 沙盒扫描（真实 `.minecraft`） | 放入真实 `versions/<id>/<id>.json` + jar 后扫描输出正确版本摘要；缺 jar/缺 assetIndex 时如实标 `missing`；目录不存在时显示诚实提示 |
| V-C2 | M4 交互旋转 | 拖拽与方向键使立方体按输入方向旋转；离开页面后监听器数回落（`InputBridge.snapshot().listenerCount`）；日志仍显示「未注入游戏」 |
| V-C3 | 不变量回归 | `RuntimeBridge.start()` 仍 `.failure`；`status()` 仍 `.notIntegrated`；`isGameRuntimeReady() == false`；`displayChainStatus`/`minecraftChainStatus` 仍 `.codeReadyUnverified` |

### 3. 视频资源与包体

- 两个 mp4 合计 **2,489,298 B ≈ 2.37 MiB**（moon 1,333,589 B / dragon 1,155,709 B），未重新编码；IPA 增大约 2.4 MB（zip 对 mp4 基本无压缩）。
- 若 QA 发现 IPA 体积不可接受，后续可选方案（本轮不做）：H.264 baseline 重编码降码率、或改用 2s 循环短片 + 静帧首帧；**本轮不裁剪现有素材**，避免与安卓侧资源不一致。

### 4. 全应用视频背景的可读性风险与兜底

| 风险 | 说明 | 兜底 |
|---|---|---|
| R1 前景文字溶进视频 | 视频明暗随帧变化，浅色模式下白底文字或深色模式下浅色文字可能瞬时对比不足 | ① 视频上加遮罩（亮 0.28 白 / 暗 0.35 黑）；② 面板底色用 `#F2F4F4F4` / `#F2161616`（约 95% 不透明）；③ 面板文字用 `ThemeContrast.readableColor(..., target: 7.0)` 混色校正；④ 页面卡片继续保持 `.thinMaterial` |
| R2 `Form` 页面不透明 | iOS 15 无法隐藏 Form 的 systemGroupedBackground（iOS 16+ 才有 `.scrollContentBackground(.hidden)`） | 接受为已知限制：设置页等 Form 页面显示系统背景，不影响可读性；根背景仍对 `ScrollView` 页面与 Tab 栏透出。**不宣称「全应用每页都透出视频」** |
| R3 `TabView` 默认背景遮挡 | iOS 15 的 `UITabBarController` 可能有自身背景 | `FCLApp.init()` 配置 `UITabBarAppearance` 透明 + `scrollEdgeAppearance`；`ContentView` 里 TabView `.background(Color.clear)` |
| R4 视频解码耗电/发热 | 全应用常驻一路视频解码（约 720p 级） | 播放器单实例、静音、无交互；切后台立即 `pause()`；内存警告 `teardown()`；提供「壁纸：系统/渐变」一键退回静态背景 |
| R5 双播放器叠加 | 若设置页再起一路预览播放器会翻倍解码 | 设计规定设置页只用**静态四色预览**；全应用仅根背景 1 个播放器 |
| R6 资源缺失/解码失败 | `Bundle` 找不到 mp4 或 `AVPlayerItem` 失败 | `configure` 返回 `false` → 上层回退该壁纸四色渐变 + `Logging.error`，不黑屏、不崩溃、不假装成功 |

### 5. 更新检查的边界与风险

- 镜像边缘缓存可能滞后（jsDelivr/fastly 会缓存旧 `version_map.json`）：设计以 `raw` 与 `gh-proxy` 作为兜底候选，并在提示文案中说明「如未见新版本可稍后重试或直接查看发布页」。
- `version_map.json` 的 `ipaUrl` 断档（v0.2.9 无 IPA）会导致「安卓最新 0.2.10 / iOS 上一条带 IPA 的条目」并存；iOS 只看带 IPA 的条目，是正确且刻意的行为，不视为 bug。
- 不验证 IPA 的 SHA-256、不校验签名、不做后台轮询：本轮只在用户主动进入「检查更新」时执行一次（避免启动即联网的隐私与耗电问题）。

### 6. 运行时不变量与诚实边界（本轮不得放宽）

1. **不宣称游戏可玩**：`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false`、`displayChainStatus` / `minecraftChainStatus` 恒 `.codeReadyUnverified`；本轮**不修改** `RuntimeBridge.swift` / `RuntimeCapability.swift`。
2. **扫描 ≠ 已运行动真机**：`MinecraftLocalScanner` 只读扫描沙盒文件存在性与数量，不能把 `.verifiedOnDevice` 置位；真实启动仍待 V9/V11 真机 + 合规 JRE/图形库。
3. **自检旋转 ≠ 输入注入**：`InputBridge` 事件仅驱动 M4 自检立方体，日志与 UI 持续标注「未注入游戏」；`forwardingContract().injectionEnabled` 恒 `false`。
4. **零第三方二进制 / 零第三方包**：本轮唯一的二进制新增是 **本项目 FCL-CE 自有素材**两个 mp4（已在 `PROVENANCE.md` 注明来源与 GPL-3.0），不引入 JRE/GL 库/SDK/第三方 SDK；不 `dlopen` 任何库。
5. **洁净室原创**：安卓侧仅用于核对字段名（`version_map.json` 的 `versionCode/versionName/description/url/ipaUrl`）、颜色常量（四色十六进制）与算法语义（WCAG 相对亮度/对比度/混色步骤数/7:1 目标）；Swift 侧全部独立实现，不拷贝 Kotlin/Java 业务源码。
6. **不改版本号 / 不提交 git / 不改 workflow / 只落盘本设计文档（设计阶段）**。

---

> **给主理人的一句话回报**：第二批安卓对齐设计已落盘 `docs/ios-android-parity-batch2-design.md`——A 用「4 候选镜像回退（jsDelivr/fastly/raw/gh-proxy，6s/15s 预算）+ `ipaUrl` 平台过滤 + 点分版本名主比较」把硬编码骨架换成真实更新检查与四态 UI（失败绝不假装已是最新）；B 用「FCL-CE 自有两段 mp4 复制到 `Resources/Wallpapers` 并改 `project.yml` 唯一资源项 + 原创 `AVQueuePlayer`/`AVPlayerLooper` 循环静音背景 + 独立 Swift 版 `ThemeContrast`（7:1 混色）+ 四色换装与可读性遮罩」落地内置动态壁纸；C 新增只读 `MinecraftLocalScanner`（版本摘要/缺件/assetIndex 状态，目录不存在时诚实返回空）与 `CubeInputState` 纯函数 + `BlockScene`/`CubeRenderer` 旋转角重载，让 M4 自检立方体由 `InputBridge` 事件驱动旋转但仍「未注入游戏」。共 5 个有序任务（T01 基础设施 → T02 更新检查 ∥ T05 运行时深化；T01 → T03 → T04），零第三方包/零第三方二进制（两个 mp4 为本项目自有素材并注明来源），`RuntimeBridge`/`RuntimeCapability` 一行不改以保住全部不变量；编译不确定点（`AVPlayerLooper` 签名、`AVPlayerLayer` 布局、`Bundle` 资源落点、`URLSession` async 可用性、`CFBundleShortVersionString` 读取）与全应用视频背景可读性风险及兜底均已列明，待 QA 云端编译与真机验证。
