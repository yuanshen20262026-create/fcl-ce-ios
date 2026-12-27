# 构建期使用的 OpenJDK JNI 头文件（来源 / 许可 / 使用范围）

本目录仅存放 **编译期** 使用的 JNI 头文件（第一方 C/ObjC 桥接代码 `Tools/graphics-bridge/src/*.m` 需要
`jni.h` / `jni_md.h` 才能声明 JNI 导出函数）。**这些头文件不进 IPA、不随 App 分发**，只随仓库留存。

| 文件 | 来源（固定 URL） | 上游路径 | 版权头 | 许可证 |
|---|---|---|---|---|
| `jni.h` | `https://raw.githubusercontent.com/openjdk/jdk8u/master/jdk/src/share/javavm/export/jni.h` | `openjdk/jdk8u` → `jdk/src/share/javavm/export/jni.h` | `Copyright (c) 1996, 2013, Oracle and/or its affiliates. All rights reserved.` + `DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.`（原样保留，未删改） | `GPL-2.0-only WITH Classpath-exception-2.0` |
| `jni_md.h`（macOS / iOS 变体） | `https://raw.githubusercontent.com/openjdk/jdk8u/master/jdk/src/macosx/javavm/export/jni_md.h` | `openjdk/jdk8u` → `jdk/src/macosx/javavm/export/jni_md.h` | 同上（原样保留，未删改） | `GPL-2.0-only WITH Classpath-exception-2.0` |

- **未做任何修改**：两个文件的版权头、许可声明与正文与上游逐字节一致（`jni.h` 74698 字节 / `jni_md.h` 1575 字节，取自 `openjdk/jdk8u` 分支 master，2026-12-27 拉取）。
- **仅编译期**：CI 用 `xcrun --sdk iphoneos clang -ITools/graphics-bridge/include ...` 把它们作为头文件引用；
  `Tools/` 目录不被 `project.yml` 的 target 引用，因此**不会进入 `FCL-CE.app`**。
- **许可文本**：GPLv2 全文与 Classpath Exception 已随 `docs/runtime-assets/GPLv2-OpenJDK.txt`、
  `docs/runtime-assets/ASSEMBLY_EXCEPTION.txt` 收录并在 `docs/THIRD_PARTY_NOTICES.md` 登记。
- 归属说明：JNI 头文件的权利人为 Oracle / OpenJDK 贡献者；本项目未修改、未重新许可，只在构建时按 GPLv2 + CPE 引用。
