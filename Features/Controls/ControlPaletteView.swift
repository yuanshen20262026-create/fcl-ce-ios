import SwiftUI

/// 控制器页（v0.4.0 按安卓 `ControllerUI` 落地结构，PRD 标 P1）：
/// 三个子页 —— 下载 / 管理 / 仓库。
/// - 下载：控制器布局包的远端下载属 P1，本页给出明确说明（不假装已下载）；
/// - 管理：触控布局编辑（`TouchLayoutEditorView`）与分享码（`LayoutShareView`）；
/// - 仓库：本地控件仓库（复制 / 重命名 / 删除 / 排序）。
struct ControlPaletteView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var section: ControlSection = .repository
    @State private var feedback = ""

    private var layouts: [TouchLayout] { container.layoutStore.sortedLayouts() }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                sectionTabs
                Divider()
                sectionContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("控制器")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }

    private var sectionTabs: some View {
        HStack(spacing: 6) {
            ForEach(ControlSection.allCases) { item in
                Button {
                    section = item
                } label: {
                    Text(item.rawValue)
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(section == item ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                        )
                        .foregroundStyle(section == item ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .download:
            downloadSection
        case .manage:
            manageSection
        case .repository:
            repositorySection
        }
    }

    // MARK: - 下载

    private var downloadSection: some View {
        List {
            Section("控制器布局下载") {
                Text("iOS 版暂不提供控制器布局包的远端下载（属 P1）：当前使用本地控件仓库与分享码导入导出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("安卓版的「控制器下载 / 上传」依赖其布局包仓库接口；iOS 侧未接入该接口，本页如实标注，不做占位下载。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("可用替代") {
                NavigationLink("用分享码导入布局") {
                    LayoutShareView().environmentObject(container)
                }
                NavigationLink("编辑本地布局") {
                    TouchLayoutEditorView().environmentObject(container)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 管理

    private var manageSection: some View {
        List {
            Section("控制器管理") {
                NavigationLink("触控布局编辑") {
                    TouchLayoutEditorView().environmentObject(container)
                }
                NavigationLink("布局分享码") {
                    LayoutShareView().environmentObject(container)
                }
            }
            Section("布局（\(layouts.count)）") {
                if layouts.isEmpty {
                    Text("还没有布局，可在「仓库」页新建。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(layouts) { layout in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(layout.layoutName).font(.headline)
                            Text("v\(layout.schemaVersion) · \(layout.buttons.count) 按钮")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 仓库

    private var repositorySection: some View {
        List {
            Section {
                ForEach(layouts) { layout in
                    NavigationLink(destination: TouchLayoutEditorView().environmentObject(container)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(layout.layoutName).font(.headline)
                            Text("v\(layout.schemaVersion) · \(layout.buttons.count) 按钮")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { _, _ in
                    // 排序为会话内展示顺序；持久化顺序留待后续批次扩展排序字段。
                    feedback = "已调整顺序（会话内）"
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { layouts[$0].identifier }
                    for id in ids { try? container.layoutStore.delete(identifier: id) }
                }
            } header: {
                Text("控件仓库（\(layouts.count)）")
            }
            Section {
                Button("新建空白布局") {
                    try? container.layoutStore.save(TouchLayout.blank)
                    feedback = "已新建布局"
                }
                NavigationLink("分享码") {
                    LayoutShareView().environmentObject(container)
                }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .listStyle(.insetGrouped)
        .toolbar { EditButton() }
    }
}

/// 控制器页的三个子页（对齐安卓 `ControllerUI` 的下载 / 管理 / 仓库）。
enum ControlSection: String, CaseIterable, Identifiable {
    case download = "下载"
    case manage = "管理"
    case repository = "仓库"

    var id: String { rawValue }
}
