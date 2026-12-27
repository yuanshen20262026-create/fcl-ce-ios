# 社区非官方版声明

FCL-CE（iOS）是社区开发的非官方版本，与 FCL-Team 官方无关。

- 原项目署名：FCL-Team
- 本项目为独立洁净室实现的启动器，遵循 GPL-3.0 开源
- 官方发布地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
- 本应用通过侧载（TrollStore / AltStore）安装，不通过 App Store 分发
- 本应用内置第三方运行时资产（v0.3.4 R1 起，12 项清单与 SHA-256 自 R1 起未变；R2.2 仅新增本项目原创的第一方 JNI 桥与构建期 OpenJDK JNI 头文件）：4 套 OpenJDK 派生 JRE（8/17/21/25，GPL-2.0-only + Classpath Exception）、3 套 LWJGL（3.3.3/3.3.6/3.4.1，BSD-3-Clause）、5 类渲染库（GL4ES·MIT / MetalANGLE·BSD-3-Clause / MoltenVK·Apache-2.0 / Mesa OSMesa·Zink·MIT / virglrenderer·MIT）；许可与声明文本随包置于 `Runtime/licenses/`，清单见 `docs/RUNTIME_ASSETS.md`
- 上述第三方组件的版权归各自权利人所有；OpenJDK 与本项目 GPL-3.0 的许可兼容性、GPLv2 源码提供义务仍在复核与落实中
- **当前为「启动器 + 已内置运行时资产 + 内置 JRE 自检链路（R2.1）+ 图形桥 JNI 探测/EGL 初始化自检与 JVM 内输入回环自检（R2.2；Swift 侧推送本轮未启用）」模式**：内置 JRE 已进入 JNI/JLI 自检链路（未真机验证，模拟器/无 JIT 会失败）；R2.2 起第一方 JNI 桥（`Runtime/bridge/libfclcebridge.dylib`，本项目原创）只做 7 个内置渲染库的 dlopen/符号探测、MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检（**Swift 侧推送接口已导出但本轮未启用：JLI 返回前 JVM 已销毁**；**不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、不注入游戏、不启动游戏，同样未真机验证**）；游戏启动、图形表面与转译渲染、输入注入仍未接通，**不能进游戏**，也**未在任何真机验证**；LWJGL 自带 `libglfw` 等为 macOS 构建、iOS 不可加载
- 运行时为社区自带物，与 FCL-Team 官方无关；若需法律层面的正式意见，请咨询专业开源律师

本声明随应用内置展示，不依赖远程接口。
