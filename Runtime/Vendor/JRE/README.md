# JRE（占位骨架，未集成）

arm64 / arm64e 开源 Java 运行时（OpenJDK 派生），用于承载 Minecraft Java 版字节码。

> **当前状态：未集成。** 本目录只有规范骨架，无任何二进制、源码或补丁。
> 在真机 spike 选定具体发行版之前，不得把任何 JRE 产物合入本目录。

## 引入时必办清单

1. 在 `VERSION` 填入精确版本与 commit hash。
2. 在 `NOTICE` 写明发行方版权、许可证类型、本地补丁与构建脚本位置。
3. 将上游完整 `LICENSE` 原文放入本目录（GPL-2.0+Classpath Exception 等，以实际选型为准）。
4. 在 `SOURCE_URL` 记录源码地址与可复现的构建步骤。
5. 同步更新 `docs/THIRD_PARTY_NOTICES.md` 的组件登记表。

## 合规要点

- 优先选择带 Classpath Exception 的分支，避免链接专有代码时的许可冲突。
- 任何本地修改都必须公开源码并保留上游署名。
- 本目录属 `Runtime/Vendor/**`，`Features/**` 与 `Core/**` 禁止直接引用。
