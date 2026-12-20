import SwiftUI

/// 模组详情（M-02/M-03）：复选框启停 + 简介离线翻译切换。
struct ModInfoView: View {
    @EnvironmentObject private var container: AppContainer
    let mod: ModInfo

    @State private var showTranslation = true
    @State private var isActive: Bool

    init(mod: ModInfo) {
        self.mod = mod
        _isActive = State(initialValue: mod.isActive)
    }

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }

    private var displayedSummary: String {
        let raw = mod.summary.isEmpty ? "该模组暂无简介。" : mod.summary
        return showTranslation ? ModTranslationService.shared.translate(raw) : raw
    }

    var body: some View {
        List {
            Section {
                Toggle("启用模组", isOn: $isActive)
            }
            Section("信息") {
                infoRow("名称", mod.preferredName)
                infoRow("版本", mod.versionLabel)
                infoRow("加载器", mod.loader.displayName)
                infoRow("目标版本", mod.targetMinecraft)
                infoRow("来源", mod.sourceTag.isEmpty ? "本地" : mod.sourceTag)
            }
            Section("简介") {
                Text(displayedSummary).font(.footnote)
                Toggle("显示中文译文", isOn: $showTranslation)
                    .font(.caption)
            }
            Section("依赖") {
                if mod.requiredBy.isEmpty {
                    Text("无前置依赖").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(mod.requiredBy, id: \.self) { dep in
                        Text(dep).font(.footnote)
                    }
                }
            }
        }
        .navigationTitle(mod.preferredName)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: isActive) { newValue in
            var updated = mod
            updated.isActive = newValue
            try? container.modStore.upsert(updated, profileId: profileId)
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
    }
}
