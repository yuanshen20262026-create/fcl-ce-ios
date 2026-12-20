import UIKit

/// Metal 画面承载视图的占位。T03 在此接入 CAMetalLayer / MetalKit 与渲染后端。
/// 本壳仅提供一块黑色承载视图，不创建任何 Metal 资源。
final class MetalSurface: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        configurePlaceholder()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configurePlaceholder()
    }

    /// T03：绑定具体渲染后端并提交帧。
    func attachRenderer(named name: String) {
        accessibilityLabel = "渲染表面（未集成）：\(name)"
    }

    private func configurePlaceholder() {
        backgroundColor = .black
        isUserInteractionEnabled = false
        accessibilityLabel = "渲染表面（未集成）"
    }
}
