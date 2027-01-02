import SwiftUI
import UIKit
import SceneKit

/// SceneKit 3D 皮肤预览 + 披风预览（A-05~A-07，D3 决策）。
/// v0.4.0：可传入本地皮肤图与模型（Steve / Alex）；无皮肤时显示占位角色并在界面标注「占位」。
struct SkinPreviewView: View {
    /// 展示的账户（nil 表示尚无账户）。
    let account: Account?
    /// 显式指定的皮肤图（皮肤编辑页实时预览用）；为 nil 时按账户本地皮肤文件读取。
    var previewImage: UIImage? = nil
    /// 显式指定的模型；为 nil 时用账户的 `skinModel`。
    var modelOverride: String? = nil

    private var model: String {
        modelOverride ?? account?.skinModel ?? "steve"
    }

    private var skin: UIImage? {
        if let previewImage { return previewImage }
        guard let account else { return nil }
        return SkinPreviewService.shared.loadLocalSkin(for: account.identifier)
    }

    private var isPlaceholder: Bool { skin == nil }

    var body: some View {
        ZStack {
            SkinSceneView(skin: skin, cape: nil, model: model)
                .edgesIgnoringSafeArea(.all)
            VStack {
                if isPlaceholder {
                    Text("占位角色（尚无本地皮肤）")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 12)
                }
                Spacer()
                Text("\(account?.playerName ?? "未选择账户") · \(model)")
                    .font(.caption)
                    .padding(8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding()
            }
        }
        .navigationTitle("皮肤预览")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 启动页用的定高皮肤预览卡片（不带导航标题；无皮肤时明确标注「占位」）。
struct SkinPreviewCard: View {
    let account: Account?
    var skinImage: UIImage? = nil
    var model: String = "steve"

    private var skin: UIImage? {
        if let skinImage { return skinImage }
        guard let account else { return nil }
        return SkinPreviewService.shared.loadLocalSkin(for: account.identifier)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            SkinSceneView(skin: skin, cape: nil, model: model)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 6) {
                Text(model)
                if skin == nil {
                    Text("· 占位")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 8)
        }
    }
}

/// 无账户时的皮肤占位说明（不伪造纹理）。
struct SkinPlaceholderNotice: View {
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.crop.square")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("占位")
                .font(.caption)
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// SCNView 的 SwiftUI 桥接（iOS 15 兼容）。
struct SkinSceneView: UIViewRepresentable {
    var skin: UIImage? = nil
    var cape: UIImage? = nil
    var model: String = "steve"

    /// 空皮肤的稳定标识（`ObjectIdentifier` 不能对每次新建的 UIImage 比较）。
    private static let emptySkinImage = UIImage()

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.backgroundColor = UIColor.systemGray5
        view.scene = SkinPreviewService.shared.buildScene(skin: skin, cape: cape, model: model)
        context.coordinator.lastSkinIdentifier = skinIdentifier
        context.coordinator.lastModel = model
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        let identifier = skinIdentifier
        guard context.coordinator.lastSkinIdentifier != identifier
            || context.coordinator.lastModel != model else { return }
        context.coordinator.lastSkinIdentifier = identifier
        context.coordinator.lastModel = model
        uiView.scene = SkinPreviewService.shared.buildScene(skin: skin, cape: cape, model: model)
    }

    private var skinIdentifier: ObjectIdentifier {
        ObjectIdentifier(skin ?? Self.emptySkinImage)
    }

    /// 记录上一次渲染使用的皮肤与模型，避免每次刷新都重建场景（会重置相机）。
    final class Coordinator {
        var lastSkinIdentifier: ObjectIdentifier?
        var lastModel: String = ""
    }
}
