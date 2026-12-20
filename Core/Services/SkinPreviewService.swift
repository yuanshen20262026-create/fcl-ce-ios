import Foundation
import UIKit
import SceneKit

/// 皮肤 / 披风纹理加载与 Steve/Alex 模型判定（A-05~A-07，D3 决策）。
/// 独立于游戏运行时，用 SceneKit 原创实现 3D 预览。
final class SkinPreviewService {
    static let shared = SkinPreviewService()

    /// 皮肤模型判定（公开规范：64x64 纹理且第二层手臂像素特征）。
    func detectModel(from texture: UIImage) -> String {
        guard let cg = texture.cgImage else { return "steve" }
        // Alex 模型典型为 64x64 且袖口区域为 3 像素宽；此处用宽度启发式（独立简化实现）。
        return cg.width >= 64 && cg.height == 32 ? "steve" : "alex"
    }

    /// 构造一个带皮肤纹理的方块角色几何（简化人形：头 + 躯干）。
    func buildCharacterNode(skin: UIImage?, cape: UIImage?) -> SCNNode {
        let root = SCNNode()

        let head = SCNBox(width: 0.5, height: 0.5, length: 0.5, chamferRadius: 0.02)
        head.firstMaterial = material(for: skin, fallbackColor: .systemBrown)
        let headNode = SCNNode(geometry: head)
        headNode.position = SCNVector3(0, 0.7, 0)
        root.addChildNode(headNode)

        let body = SCNBox(width: 0.4, height: 0.6, length: 0.2, chamferRadius: 0.02)
        body.firstMaterial = material(for: skin, fallbackColor: .systemBlue)
        let bodyNode = SCNNode(geometry: body)
        bodyNode.position = SCNVector3(0, 0.1, 0)
        root.addChildNode(bodyNode)

        if let cape {
            let capeGeometry = SCNPlane(width: 0.4, height: 0.6)
            let capeMaterial = SCNMaterial()
            capeMaterial.diffuse.contents = cape
            capeMaterial.isDoubleSided = true
            capeGeometry.firstMaterial = capeMaterial
            let capeNode = SCNNode(geometry: capeGeometry)
            capeNode.position = SCNVector3(0, 0.1, -0.13)
            root.addChildNode(capeNode)
        }
        return root
    }

    /// 构造预览场景（相机 + 环境光 + 角色）。
    func buildScene(skin: UIImage?, cape: UIImage?) -> SCNScene {
        let scene = SCNScene()
        let character = buildCharacterNode(skin: skin, cape: cape)
        scene.rootNode.addChildNode(character)

        let camera = SCNCamera()
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0.5, 2.2)
        scene.rootNode.addChildNode(cameraNode)

        let light = SCNLight()
        light.type = .ambient
        light.intensity = 800
        let lightNode = SCNNode()
        lightNode.light = light
        scene.rootNode.addChildNode(lightNode)
        return scene
    }

    private func material(for image: UIImage?, fallbackColor: UIColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = image ?? fallbackColor
        return material
    }
}
