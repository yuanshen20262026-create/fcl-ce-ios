import SwiftUI

/// 主题色 / 透明度 / 动画 / 壁纸 / 缩放 / 内置动态壁纸 / 对比度自检（S-05~S-09）。
/// 静态壁纸 Picker 只列 `.gradient/.image/.system`；内置壁纸由专属卡片选择（静态四色预览，不额外起视频解码）。
struct ThemeSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.colorScheme) private var colorScheme
    @State private var draft: ThemeSettings
    @State private var saveMessage: String? = nil
    @State private var saveSucceeded: Bool = false
    @State private var showAssertions: Bool = false

    private static let contrastAssertions = ThemeContrast.assertions()

    init() {
        _draft = State(initialValue: .standard)
    }

    var body: some View {
        Form {
            Section("主题色") {
                TextField("主色（#RRGGBB）", text: $draft.primaryHex)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                Button("由主色生成辅色") {
                    draft.accentHex = ThemeStore.deriveAccent(from: draft.primaryHex)
                }
                Text("辅色：\(draft.accentHex)").font(.caption).foregroundStyle(.secondary)
                if let primaryDark = draft.primaryDarkHex, let accentDark = draft.accentDarkHex {
                    Text("暗色主色：\(primaryDark) · 暗色辅色：\(accentDark)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("外观") {
                Slider(value: $draft.opacity, in: 0.3...1.0) {
                    Text("透明度")
                }
                Slider(value: $draft.animationSpeed, in: 0.0...2.0) {
                    Text("动画速度")
                }
                Picker("壁纸（静态）", selection: staticKindSelection) {
                    ForEach(WallpaperKind.staticKinds, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
            }
            builtinWallpaperSection
            contrastSelfCheckSection
            Section("UI 缩放") {
                Picker("缩放档位", selection: $draft.uiScale) {
                    ForEach(UIScale.levels, id: \.value) { level in
                        Text("\(level.percent)%").tag(level.value)
                    }
                }
                Text("当前：\(UIScale.label(for: draft.uiScale))（映射系统动态字体级别 \(UIScale.level(for: draft.uiScale).systemName)，iOS 15 可用）；点「保存主题」后立即生效。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("保存主题") {
                    saveDraft()
                }
                if let message = saveMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(saveSucceeded ? Color.green : Color.orange)
                }
                Text("内置动态壁纸为循环静音播放；可在壁纸卡片选择后保存生效。iOS 15 的 Form 页面保留系统分组背景（已知限制）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("主题设置")
        .onAppear {
            draft = container.themeStore.settings
            saveMessage = nil
        }
    }

    // MARK: - 静态壁纸 Picker 绑定（内置壁纸不出现在 Picker 中）

    private var staticKindSelection: Binding<WallpaperKind> {
        Binding(
            get: { draft.wallpaperKind.isBuiltin ? .gradient : draft.wallpaperKind },
            set: { newValue in
                draft.wallpaperKind = newValue
                draft.builtinWallpaperID = nil
            }
        )
    }

    // MARK: - 内置动态壁纸

    private var builtinWallpaperSection: some View {
        Section("内置动态壁纸") {
            ForEach(BuiltinWallpaper.all) { wallpaper in
                wallpaperCard(wallpaper)
            }
            Text("点击卡片写入草稿（不落盘），点「保存主题」后生效；全应用仅根背景一路播放器，设置页为静态四色预览。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func wallpaperCard(_ wallpaper: BuiltinWallpaper) -> some View {
        let isDark = colorScheme == .dark
        let panelHex = isDark ? ThemeContrast.livePanelDarkHex : ThemeContrast.livePanelLightHex
        let titleHex = ThemeContrast.readableHex(
            preferred: isDark ? wallpaper.colorDarkHex : wallpaper.colorHex,
            background: panelHex,
            target: ThemeContrast.targetTextContrast
        )
        let detailHex = ThemeContrast.readableHex(
            preferred: isDark ? wallpaper.color2DarkHex : wallpaper.color2Hex,
            background: panelHex,
            target: ThemeContrast.targetTextContrast
        )
        let panelColor = ThemeColor(hex: panelHex) ?? .white
        let preferredAccent = ThemeColor(hex: isDark ? wallpaper.color2DarkHex : wallpaper.color2Hex) ?? .black
        let rawRatio = ThemeContrast.contrastRatio(preferredAccent, panelColor)
        let correctedRatio = ThemeContrast.contrastRatio(
            ThemeContrast.readableColor(
                preferred: preferredAccent,
                background: panelColor,
                targetContrast: ThemeContrast.targetTextContrast
            ),
            panelColor
        )
        let isSelected = draft.wallpaperKind == wallpaper.wallpaperKind
        return Button {
            selectBuiltinWallpaper(wallpaper)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(wallpaper.displayName)
                        .font(.headline)
                        .foregroundStyle(Color(themeHex: titleHex))
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color(themeHex: titleHex))
                    }
                }
                HStack(spacing: 4) {
                    ForEach(wallpaper.previewPalette(), id: \.self) { hex in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(themeHex: hex))
                            .frame(height: 14)
                    }
                }
                Text("主色 \(wallpaper.colorHex) / \(wallpaper.colorDarkHex) · 辅色 \(wallpaper.color2Hex) / \(wallpaper.color2DarkHex)")
                    .font(.caption2)
                    .foregroundStyle(Color(themeHex: detailHex))
                Text(String(
                    format: "辅色/面板对比度：原色 %.2f:1 → 校正后 %.2f:1（目标 7:1）",
                    rawRatio,
                    correctedRatio
                ))
                .font(.caption2)
                .foregroundStyle(Color(themeHex: detailHex))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(themeHex: panelHex), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("内置壁纸 \(wallpaper.displayName)，主色 \(wallpaper.colorHex)，辅色 \(wallpaper.color2Hex)")
    }

    private func selectBuiltinWallpaper(_ wallpaper: BuiltinWallpaper) {
        draft.primaryHex = wallpaper.colorHex
        draft.primaryDarkHex = wallpaper.colorDarkHex
        draft.accentHex = wallpaper.color2Hex
        draft.accentDarkHex = wallpaper.color2DarkHex
        draft.wallpaperKind = wallpaper.wallpaperKind
        draft.builtinWallpaperID = wallpaper.id
        saveMessage = "已选择「\(wallpaper.displayName)」，点「保存主题」后生效。"
        saveSucceeded = true
        Logging.structured("已选择内置壁纸（草稿，未落盘）", fields: [
            "id": wallpaper.id,
            "wallpaperKind": wallpaper.wallpaperKind.rawValue
        ])
    }

    // MARK: - 对比度自检

    private var contrastSelfCheckSection: some View {
        let passed = Self.contrastAssertions.filter { $0.passed }.count
        let total = Self.contrastAssertions.count
        return Section("对比度自检（纯函数）") {
            Text("\(passed)/\(total) 通过")
                .font(.subheadline.bold())
                .foregroundStyle(passed == total ? Color.green : Color.orange)
            DisclosureGroup("查看断言明细", isExpanded: $showAssertions) {
                ForEach(Self.contrastAssertions) { assertion in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(assertion.passed ? "✓" : "✗") \(assertion.name)")
                            .font(.caption)
                            .foregroundStyle(assertion.passed ? Color.secondary : Color.orange)
                        if !assertion.detail.isEmpty {
                            Text(assertion.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 保存（不再 try? 吞错）

    private func saveDraft() {
        do {
            try container.themeStore.apply(draft)
            saveSucceeded = true
            saveMessage = "主题已保存"
            Logging.structured("主题设置已保存", fields: [
                "wallpaperKind": draft.wallpaperKind.rawValue,
                "builtinWallpaperID": draft.builtinWallpaperID ?? "无",
                "primaryHex": draft.primaryHex,
                "accentHex": draft.accentHex,
                "uiScale": "\(draft.uiScale)（\(UIScale.label(for: draft.uiScale))）"
            ])
        } catch {
            saveSucceeded = false
            saveMessage = "保存失败：\(error.localizedDescription)"
            Logging.error("主题设置保存失败：\(error.localizedDescription)")
        }
    }
}
