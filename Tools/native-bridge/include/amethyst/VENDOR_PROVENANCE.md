# Amethyst-iOS 固定来源上游头文件/辅助源码（R2.3 / T01）

- 上游：`AngelAuraMC/Amethyst-iOS` @ `f98c4133c72d39e06ceac42b57cc4477c52105fc`
- 归档：`https://codeload.github.com/AngelAuraMC/Amethyst-iOS/tar.gz/f98c4133c72d39e06ceac42b57cc4477c52105fc`
- 归档大小：39,914,906 字节；SHA-256：`b8cdd0bb8b541b3baf87b86f36a5cd9b8634455c512b80fd525696d8f2ffde5b`
- 许可：**GPL-3.0**，完整全文 `AMETHYST-LICENSE-GPL-3.0.txt`（35,156 字节，随 IPA 落到 `Runtime/licenses/AMETHYST-GPL-3.0.txt`）
- 本目录内 `.h` / `.c` / `.m` 文件均为**上游原样拷贝**，未修改；保留各自原始版权头与许可说明（Khronos EGL 为 MIT、GLFW 常量为 Zlib、GL4ES 为 MIT 等，随上游源码附带）。
- 第一方移植/改造产物位于 `Tools/native-bridge/src/` 与 `Tools/native-bridge/include/fclce_*.h`，每个文件头部标注「移植自 Amethyst-iOS commit f98c413」及修改点；衍生代码按 GPL-3.0 开源。
- 注意：`Natives/external/fishhook/` 在上游为 git submodule，固定 commit 归档中为空目录；本工程 R2.3 的 `fclce_hook_min.m` 使用第一方 `Tools/native-bridge/src/fclce_fishhook.c`（BSD-3-Clause，fishhook 兼容的最小 Mach-O 重绑定实现），不使用上游 submodule。
- 诚实边界：代码就绪、未真机验证，本版仍不能进游戏。
