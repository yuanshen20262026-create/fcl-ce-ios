import UIKit
import QuartzCore

/// Metal 画面承载视图（框架骨架）。
/// 只创建并配置 CAMetalLayer 承载层，不创建任何 Metal 资源、不提交任何帧。
final class MetalSurface: UIView {
    /// 用 CAMetalLayer 作为 backing layer（QuartzCore，iOS 15 可用）。
    override class var layerClass: AnyClass {
        return CAMetalLayer.self
    }

    /// 安全转换：layerClass 已声明为 CAMetalLayer，必然成功。
    private var metalLayer: CAMetalLayer {
        return layer as! CAMetalLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configurePlaceholder()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configurePlaceholder()
    }

    /// 绑定渲染后端名称（占位：仅记录，不创建渲染管线）。
    func attachRenderer(named name: String) {
        accessibilityLabel = "渲染表面（未集成）：\(name)"
        // TODO(runtime spike): 依据后端创建 MTLDevice / 渲染管线并提交帧。
    }

    /// 仅配置承载层属性，不涉及真实渲染。
    private func configurePlaceholder() {
        backgroundColor = .black
        isUserInteractionEnabled = false
        accessibilityLabel = "渲染表面（未集成）"
        metalLayer.contentsScale = UIScreen.main.scale
        metalLayer.isOpaque = true
        metalLayer.framebufferOnly = true
    }
}
