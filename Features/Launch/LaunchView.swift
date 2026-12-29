import SwiftUI

/// 启动页（L-01~L-12）：实例/账户校验、启动预览、首启引导与诊断入口。
struct LaunchView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @EnvironmentObject private var container: AppContainer

    @State private var selectedProfileId: String = ""
    @State private var showFirstRun = false
    @State private var showCrash = false
    @State private var showProgress = false
    @State private var launchMessage = ""

    private let launchService = LaunchService.shared

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard
                    profileCard
                    accountCard
                    launchButton
                    RuntimePlaceholderView()
                    navigationLinks
                }
                .padding()
            }
            .navigationTitle("启动")
            .sheet(isPresented: $showFirstRun) {
                FirstRunGuideView().environmentObject(container)
            }
            .sheet(isPresented: $showCrash) {
                CrashDiagnosisView().environmentObject(container)
            }
            .overlay {
                if showProgress {
                    LaunchProgressOverlay(message: launchMessage)
                }
            }
        }
        .onAppear {
            if selectedProfileId.isEmpty {
                selectedProfileId = container.configStore.configuration.activeProfileIdentifier
                    ?? container.profileStore.list().first?.identifier ?? ""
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
            if container.profileStore.all.isEmpty {
                Text("还没有实例，请到「版本」页添加。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("选择实例", selection: $selectedProfileId) {
                    ForEach(container.profileStore.all) { profile in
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

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("账户", systemImage: "person.crop.circle")
            let accounts = container.accountStore.list()
            if accounts.isEmpty {
                Text("尚无账户，可无账户启动或使用离线账户（L-03）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("已选账户：\(accounts.first?.playerName ?? "无")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var launchButton: some View {
        VStack(spacing: 8) {
            Button(action: startLaunch) {
                Label("启动（仅启动器模式）", systemImage: "play.circle")
                    .frame(maxWidth: .infinity)
            }
            .disabled(selectedProfileId.isEmpty)
            HStack {
                Button("首次启动引导") { showFirstRun = true }
                Spacer()
                Button("崩溃诊断") { showCrash = true }
            }
            .font(.caption)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var navigationLinks: some View {
        NavigationLink("运行时自检") { RuntimeSelfCheckView() }
    }

    private func startLaunch() {
        launchMessage = "正在校验实例并拼装命令…"
        showProgress = true
        // L-08：启动前记录一份稳定配置快照（含渲染器/内存/运行时等字段，供崩溃页真正回退）。
        captureStableSnapshot()
        Task {
            let result = await launchService.launch(
                profileId: selectedProfileId,
                profiles: container.profileStore,
                options: container.configStore.configuration.launchOptions,
                accountStore: container.accountStore
            )
            await MainActor.run {
                switch result {
                case .success(.runtimeNotIntegrated):
                    launchMessage = "仅启动器模式：命令已拼装，未执行游戏（运行时未集成）"
                case .success(.jitGuidanceRequired(let text)):
                    launchMessage = "需要 JIT：\(text)"
                case .success(.nativeBridgeLaunchRequested(let text)):
                    launchMessage = text
                case .failure(let error):
                    launchMessage = "启动失败：\(error.reason)"
                }
                try? container.profileStore.markLaunched(identifier: selectedProfileId)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            showProgress = false
        }
    }

    /// 启动前打稳定配置快照（L-08）；落盘失败只记日志，不阻塞启动，但绝不静默（日志可查）。
    private func captureStableSnapshot() {
        guard !selectedProfileId.isEmpty else { return }
        let options = container.configStore.configuration.launchOptions
        let data = container.configStore.encodedConfiguration()
        do {
            _ = try container.snapshotStore.capture(
                profileId: selectedProfileId,
                configuration: data,
                rendererTag: options.renderer.rawValue,
                note: "启动前快照",
                options: options
            )
        } catch {
            Logging.error("稳定配置快照保存失败：\(error.localizedDescription)")
        }
    }
}
