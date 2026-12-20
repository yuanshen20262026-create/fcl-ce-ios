# 第三方声明（THIRD_PARTY_NOTICES）

## 当前版本

**本壳未引入任何第三方运行时依赖。**

- 未集成任何 JRE / JVM 组件。
- 未集成 GL4ES / MoltenVK / SDL / OpenAL-Soft / SPIRV-Cross 等图形或音频库。
- `Runtime/Vendor/**` 目前只有目录规范说明（`README.md`），无实际二进制或源码。
- 使用的 CryptoKit / SwiftUI / UIKit / Foundation / os.log 均为 Apple 系统框架，不属于需要在此列举的第三方分发组件。

## 未来引入组件时必须登记

一旦 T03 引入第三方运行时，必须在此表逐项登记，并在 `Runtime/Vendor/<组件>/` 下附 `LICENSE`、`VERSION`、`SOURCE_URL`、`NOTICE` 四个文件：

| 组件名 | 版本 / commit | 许可证 | 源码地址 | 修改点 |
|---|---|---|---|---|
| （待 T03 填写） | | | | |

登记要求：

1. 组件名与版本必须与 `Runtime/Vendor/<组件>/VERSION` 一致。
2. 许可证原文必须完整保留在对应 `LICENSE` 文件中。
3. 任何本地补丁都必须在 `NOTICE` 与「修改点」列逐条说明。
4. 项目自身为 GPL-3.0；引入组件不得与 GPL-3.0 分发义务冲突（LGPL 组件建议动态链接）。
5. 保留 FCL-Team 及所有上游作者署名。

项目许可：GPL-3.0。社区非官方版，与 FCL-Team 官方无关。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
