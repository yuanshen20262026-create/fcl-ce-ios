import SwiftUI
import UIKit
import SceneKit

/// SceneKit 3D 皮肤预览 + 披风预览（A-05~A-07，D3 决策）。
/// 独立于游戏运行时，使用 UIViewRepresentable 承载 SCNView。
struct SkinPreviewView: View {
    let account: Account

    var body: some View {
        ZStack {
            SkinSceneView()
                .edgesIgnoringSafeArea(.all)
            VStack {
                Spacer()
                Text("\(account.playerName) · \(account.skinModel)")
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

/// SCNView 的 SwiftUI 桥接（iOS 15 兼容）。
struct SkinSceneView: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.backgroundColor = UIColor.systemGray5
        view.scene = SkinPreviewService.shared.buildScene(skin: nil, cape: nil)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        // 预览为占位角色；真实皮肤纹理加载在用户提供纹理后接入。
    }
}
