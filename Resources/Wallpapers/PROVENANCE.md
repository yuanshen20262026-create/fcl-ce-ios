# 内置动态壁纸资源来源声明（PROVENANCE）

本目录下的两段视频是 **FCL-CE 项目自有素材**（本项目自研/自有的原创动画资源），
**不是第三方素材**，不涉及外部版权库；随本项目一并按 **GPL-3.0** 许可发布，
并保留 **FCL-Team** 署名与「社区非官方版」定位。

| 文件 | 字节数 | 说明 | 用途 |
|---|---|---|---|
| `wallpaper_moon.mp4` | 1,333,589 B（约 1.27 MiB） | 内置壁纸「月下星轨」（id `moon`） | iOS 内置动态壁纸（循环静音背景） |
| `wallpaper_dragon.mp4` | 1,155,709 B（约 1.10 MiB） | 内置壁纸「龙焰剑舞」（id `dragon`） | iOS 内置动态壁纸（循环静音背景） |

- 来源仓库与路径（FCL-CE 项目自有资源目录）：
  - `/workspace/FCL/FCL/src/main/res/raw/wallpaper_moon.mp4`
  - `/workspace/FCL/FCL/src/main/res/raw/wallpaper_dragon.mp4`
- 复制方式：逐字节复制（`cp -p`），**未重新编码、未裁剪、未修改内容**；复制前后 SHA-256 一致：
  - `wallpaper_moon.mp4`：`1df240e780c4127f3ea7c20b55c1678a9ffbf3dae9549ab527d8f125022b3a87`
  - `wallpaper_dragon.mp4`：`4947da727e09a72ebdf52cc5ac1f3ec2f6dc1624870d4ea1dfb8e8c8703c2a96`
- 打包方式：`project.yml` 的 `resources` 增加 `- path: Resources/Wallpapers`，由 XcodeGen 打入 `.app`。
- 许可与署名：GPL-3.0；FCL-Team 署名保留；FCL-CE 为社区非官方版（与本目录资源一并适用）。

说明：本目录不包含任何第三方二进制、JRE、图形库或闭源 SDK；仅上述两段本项目自有视频素材。
