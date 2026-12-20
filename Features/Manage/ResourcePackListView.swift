import SwiftUI
import UniformTypeIdentifiers

/// 资源包管理（R-01~R-04）：扫描、启停、多文件导入、删除。
struct ResourcePackListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""

    private var packs: [ResourcePack] { container.resourcePackStore.list() }

    var body: some View {
        List {
            Section {
                ForEach(packs) { pack in
                    HStack {
                        Image(systemName: pack.isEnabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(pack.isEnabled ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pack.displayName).font(.headline)
                            Text("\(pack.fileSize / 1024) KB · \(pack.sourceTag.isEmpty ? "本地" : pack.sourceTag)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("切换") { try? container.resourcePackStore.toggle(identifier: pack.identifier) }
                            .font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { packs[$0].identifier }
                    for id in ids { try? container.resourcePackStore.remove(identifier: id) }
                }
            } header: {
                Text("资源包（\(packs.count)）")
            }
            Section {
                Button("扫描资源包目录") {
                    container.resourcePackStore.scan()
                    feedback = "扫描完成"
                }
                Button("导入资源包 zip") { showImporter = true }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("资源包")
        .onAppear { container.resourcePackStore.scan() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                do {
                    let target = Paths.resourcePacksRoot.appendingPathComponent(url.lastPathComponent)
                    try AtomicFile.write(try Data(contentsOf: url), to: target)
                    container.resourcePackStore.scan()
                    feedback = "已导入：\(url.lastPathComponent)"
                } catch {
                    feedback = "导入失败：\(error.localizedDescription)"
                }
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure(let error):
                feedback = "选择失败：\(error.localizedDescription)"
            }
        }
    }
}
