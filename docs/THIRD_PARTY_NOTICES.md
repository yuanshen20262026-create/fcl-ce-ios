# 第三方声明（THIRD_PARTY_NOTICES）

## 当前版本

**本工程未引入任何第三方运行时依赖，也未打包任何第三方二进制。**

- 未集成任何 JRE / JVM 组件。
- 未集成 GL4ES / MoltenVK / SDL / OpenAL-Soft / SPIRV-Cross 等图形或音频库。
- `Runtime/Vendor/**` 目前只有五类组件的规范骨架（`README.md` / `VERSION` / `NOTICE`），无实际二进制或源码。
- 使用的 Foundation / SwiftUI / Combine / UIKit / QuartzCore / CryptoKit / Network / SceneKit / Compression / AuthenticationServices / os.log 均为 Apple 系统框架，随 SDK 提供，不属于需要在此列举的第三方分发组件。

## 运行时依赖清单模板（Batch E）

下表为**待真机 spike 选型后填写**的登记模板。任何第三方运行时组件在进入 `Runtime/Vendor/**` 前必须逐项登记，否则不得合入或分发。

| 组件名 | 版本 / commit | 许可证 | 源码地址 | 修改点 | 目录 |
|---|---|---|---|---|---|
| JRE（OpenJDK 派生） | 待定 | 待定（预期 GPL-2.0+CPE） | 待定 | 无 | `Runtime/Vendor/JRE` |
| GL4ES | 待定 | 待定 | 待定 | 无 | `Runtime/Vendor/GL4ES` |
| MoltenVK | 待定 | 待定（预期 Apache-2.0） | 待定 | 无 | `Runtime/Vendor/MoltenVK` |
| SDL | 待定 | 待定（预期 zlib） | 待定 | 无 | `Runtime/Vendor/SDL` |
| OpenAL Soft | 待定 | 待定（预期 LGPL-2.0） | 待定 | 无 | `Runtime/Vendor/OpenALSoft` |

> 上表「预期许可证」仅为发布前法务复核参考，最终以实际选型的组件许可证为准。

## 登记要求

1. 组件名与版本必须与 `Runtime/Vendor/<组件>/VERSION` 完全一致。
2. 许可证原文必须完整保留在对应目录的 `LICENSE` 文件中（选型后补齐）。
3. 任何本地补丁都必须在 `NOTICE` 与「修改点」列逐条说明。
4. 引入新组件时同步更新本表，并确认其许可证与本项目 GPL-3.0 分发义务不冲突：
   - LGPL 组件（如 OpenAL Soft）建议**动态链接**，避免静态并入影响许可。
   - GPL 组件须随分发提供对应源码或获取途径。
5. 保留 FCL-Team 及所有上游作者署名；不得删改任何上游版权声明。

## GPL-3.0 合规说明

- 本项目自身为 **GPL-3.0** 开源：衍生作品须以同许可证开源，并保留版权与署名。
- 本工程为**社区非官方版**，与 FCL-Team 官方无关；启动器层为洁净室原创实现。
- 对外统一表述为「自研启动器 + 开源运行时（选型后）」，不使用「移植了某启动器」的表述。
- 即便运行时以开源依赖形式引入，分发的 IPA 仍须遵守 GPL-3.0 及上游各组件许可证。

项目许可：GPL-3.0。社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
