import Foundation
import UIKit
import SceneKit

/// 皮肤 / 披风纹理加载与 Steve/Alex 模型判定（A-05~A-07，D3 决策；v0.4.0 补本地皮肤落盘）。
/// 独立于游戏运行时，用 SceneKit 原创实现 3D 预览。
/// 说明：本地皮肤只来自用户在本机选择的 PNG（落 `Paths.skinsRoot`），不联网、不进包。
final class SkinPreviewService {
    static let shared = SkinPreviewService()

    // MARK: - 本地皮肤存取

    /// 某个账户本地皮肤文件路径（`skins/<identifier>.png`）。
    func skinFileURL(for identifier: String) -> URL {
        Paths.skinFileURL(accountId: identifier)
    }

    /// 保存本地皮肤（仅接受可解码的 PNG 数据），返回保存后的文件名。
    func saveLocalSkin(data: Data, for identifier: String) -> Result<String, FclError> {
        guard let image = UIImage(data: data), image.cgImage != nil else {
            return .failure(FclError.make(
                "SKIN_INVALID_IMAGE",
                "所选文件不是可用的 PNG 图片",
                suggestion: "请选择 64×64 或 64×32 的 Minecraft 皮肤 PNG"
            ))
        }
        let png = image.pngData() ?? data
        let target = skinFileURL(for: identifier)
        do {
            try FileManager.default.createDirectory(
                at: Paths.skinsRoot,
                withIntermediateDirectories: true,
                attributes: nil
            )
            try AtomicFile.write(png, to: target)
            return .success(target.lastPathComponent)
        } catch {
            return .failure(FclError.make(
                "SKIN_SAVE_FAILED",
                "皮肤保存失败：\(error.localizedDescription)",
                underlying: error
            ))
        }
    }

    /// 读取本地皮肤；不存在或损坏返回 nil（界面此时显示占位并标注「占位」）。
    func loadLocalSkin(for identifier: String) -> UIImage? {
        let target = skinFileURL(for: identifier)
        guard let data = AtomicFile.readIfExists(from: target) else { return nil }
        return UIImage(data: data)
    }

    /// 删除本地皮肤（重置为占位角色）。
    @discardableResult
    func deleteLocalSkin(for identifier: String) -> Bool {
        let target = skinFileURL(for: identifier)
        guard FileManager.default.fileExists(atPath: target.path) else { return true }
        return (try? AtomicFile.remove(at: target)) != nil
    }

    // MARK: - 模型判定

    /// 皮肤模型判定。
    /// - 64×32：旧版皮肤只有宽臂 → `steve`；
    /// - 64×64：现代皮肤，采样右臂外侧第 4 列像素（透明 → 窄臂 `alex`，不透明 → `steve`）；
    /// - 其它尺寸：无从判定 → `alex`（页面提供 Steve/Alex 手动切换，可覆盖本启发式结果）。
    func detectModel(from texture: UIImage) -> String {
        guard let cg = texture.cgImage else { return "steve" }
        if cg.width == 64 && cg.height == 32 { return "steve" }
        guard cg.width == 64 && cg.height == 64 else { return "alex" }
        if let alpha = pixelAlpha(in: cg, x: 54, y: 20), alpha == 0 {
            return "alex"
        }
        return "steve"
    }

    /// 读取指定像素的 alpha（坐标按图片左上角为原点，内部处理位图上下翻转）。
    private func pixelAlpha(in image: CGImage, x: Int, y: Int) -> UInt8? {
        let width = 64
        let height = 64
        let bytesPerPixel = 4
        let byteCount = width * height * bytesPerPixel
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: byteCount)
        buffer.initialize(repeating: 0, count: byteCount)
        defer { buffer.deallocate() }
        guard let context = CGContext(
            data: buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * bytesPerPixel,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        // CGContext 原点在左下角：把左上角坐标翻转到缓冲区行号。
        let row = height - 1 - y
        return buffer[(row * width + x) * bytesPerPixel + 3]
    }

    // MARK: - 场景构造

    /// 构造一个带皮肤纹理的方块角色几何（头 + 躯干 + 双臂，臂宽随模型变化）。
    func buildCharacterNode(skin: UIImage?, cape: UIImage?, model: String = "steve") -> SCNNode {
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

        // 手臂：Alex 为 3 像素窄臂，Steve 为 4 像素宽臂（仅几何宽度的可见差异）。
        let armWidth: CGFloat = model.lowercased() == "alex" ? 0.11 : 0.15
        let arm = SCNBox(width: armWidth, height: 0.55, length: 0.18, chamferRadius: 0.02)
        arm.firstMaterial = material(for: skin, fallbackColor: .systemTeal)
        let leftArm = SCNNode(geometry: arm)
        leftArm.position = SCNVector3(-0.28, 0.1, 0)
        root.addChildNode(leftArm)
        let rightArm = SCNNode(geometry: arm)
        rightArm.position = SCNVector3(0.28, 0.1, 0)
        root.addChildNode(rightArm)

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
    func buildScene(skin: UIImage?, cape: UIImage?, model: String = "steve") -> SCNScene {
        let scene = SCNScene()
        let character = buildCharacterNode(skin: skin, cape: cape, model: model)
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
        // 注意：`UIImage?` 与 `UIColor` 不能直接 `??`（类型不同），必须分支赋值。
        if let image {
            material.diffuse.contents = image
        } else {
            material.diffuse.contents = fallbackColor
        }
        return material
    }
}
