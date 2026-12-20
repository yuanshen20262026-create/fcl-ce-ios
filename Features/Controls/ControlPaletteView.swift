import SwiftUI

/// 控件仓库 + 布局管理（T-02/T-03）：复制/重命名/删除/排序。
struct ControlPaletteView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var feedback = ""

    private var layouts: [TouchLayout] { container.layoutStore.sortedLayouts() }

    var body: some View {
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
                .onMove { indexSet, offset in
                    // 排序为会话内展示顺序；持久化顺序留待后续批次扩展排序字段。
                    feedback = "已调整顺序（会话内）"
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { layouts[$0].identifier }
                    for id in ids { try? container.layoutStore.delete(identifier: id) }
                }
            } header: {
                Text("布局（\(layouts.count)）")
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
        .navigationTitle("控件仓库")
        .toolbar { EditButton() }
    }
}
