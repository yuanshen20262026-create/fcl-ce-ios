import SwiftUI

/// 启动页：展示数据目录状态、实例选择，以及运行时未集成提示。
struct LaunchView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @StateObject private var profileStore = ProfileStore()
    @State private var selectedProfileId: String = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard
                    profileCard
                    RuntimePlaceholderView()
                }
                .padding()
            }
            .navigationTitle("启动")
        }
        .onAppear {
            if selectedProfileId.isEmpty {
                selectedProfileId = profileStore.list().first?.identifier ?? ""
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("启动器数据", systemImage: "internaldrive")
            Text(bootstrap.isReady ? "数据目录已就绪" : bootstrap.preparationMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("实例", systemImage: "square.stack.3d.up")
            if profileStore.all.isEmpty {
                Text("还没有实例，请到「版本」页添加。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("选择实例", selection: $selectedProfileId) {
                    ForEach(profileStore.all) { profile in
                        Text(profile.title).tag(profile.identifier)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
