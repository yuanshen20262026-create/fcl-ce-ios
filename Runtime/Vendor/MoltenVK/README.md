# MoltenVK（占位骨架，未集成）

Vulkan → Metal 转译层（Khronos MoltenVK），用于在 iOS 上承载 Vulkan 渲染路径。

> **当前状态：未集成。** 本目录只有规范骨架，无任何二进制、源码或补丁。

## 引入时必办清单

1. 在 `VERSION` 填入精确版本与 commit hash。
2. 在 `NOTICE` 写明版权、许可证、本地补丁与构建步骤。
3. 放入上游完整 `LICENSE` 原文与 `SOURCE_URL`。
4. 同步更新 `docs/THIRD_PARTY_NOTICES.md`。

## 合规要点

- MoltenVK 采用 Apache-2.0 等许可，改动需保留声明；以实际版本为准。
- 仅在 `Runtime/**` 内引用；`Features/**`、`Core/**` 禁止触碰。
