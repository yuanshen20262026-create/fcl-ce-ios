# Vendor 第三方运行时依赖隔离规范

本目录**只存放第三方开源基础设施**（JRE / 图形栈 / 音频 / 系统库），与启动器业务代码物理隔离。

## 硬性规则

1. `Features/**`、`Core/**` **禁止**直接 import 或引用 `Runtime/Vendor/**` 的任何符号；只有 `Runtime/**` 可以触碰 Vendor。
2. 每个引入的组件必须占用独立子目录，例如 `JRE/`、`GL4ES/`、`MoltenVK/`、`SDL/`、`OpenALSoft/`。
3. 每个子目录必须包含以下四个文件，缺一不可：

| 文件 | 内容 |
|---|---|
| `LICENSE` | 上游完整许可证原文 |
| `VERSION` | 精确版本号与 commit hash |
| `SOURCE_URL` | 源码获取地址与构建说明 |
| `NOTICE` | 版权声明与修改点摘要 |

4. 引入新组件时，必须同步更新根目录 `docs/THIRD_PARTY_NOTICES.md`（组件名 / 版本 / 许可证 / 源码地址 / 修改点）。
5. 禁止复制粘贴、改写变量名或逐行翻译任何 FCL / FCL-Team / Pojav / Amethyst 的启动器业务源码。

## 当前状态（Batch E 骨架；v0.3.4 R1 起二进制由 CI 注入 IPA 的 `Runtime/`）

**本目录（`Runtime/Vendor/**`）仍然不含任何第三方二进制或源码，只有规范骨架。** 但请注意现状已经变化：**v0.3.4 R1 起，第三方运行时二进制由 CI 按固定 SHA-256 下载并注入 IPA 的 `Runtime/` 目录**（`Runtime/java_runtimes/`、`Runtime/lwjgl/`、`Runtime/renderers/`），**仓库不存二进制**，也不落在 `Runtime/Vendor/**`。清单、落点与校验值见 `docs/RUNTIME_ASSETS.md`。

已建立五类组件的**规范骨架**，每类各含 `README.md` / `VERSION` / `NOTICE` 三个文件，共 15 个：

- `JRE/` — arm64 / arm64e 开源 Java 运行时（OpenJDK 派生）
- `GL4ES/` — OpenGL ES 兼容层
- `MoltenVK/` — Vulkan → Metal 转译层
- `SDL/` — 窗口 / 输入 / 音频抽象（仍未引入）
- `OpenALSoft/` — 软件音频实现（R1 起随 LWJGL natives 的 `libopenal.dylib` 一并内置）

上述骨架中的 `VERSION` 均为 `PENDING`，`NOTICE` 为空声明；`LICENSE` 与 `SOURCE_URL` 需在选定具体组件/核实基线后补齐。**本目录不含任何第三方代码或二进制**；已内置的 12 项资产登记在 `docs/THIRD_PARTY_NOTICES.md`（含 GPL-3.0 合规说明与未落实义务），许可文本随包落盘在 `Runtime/licenses/`。
