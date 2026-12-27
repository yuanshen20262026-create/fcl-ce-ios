import Foundation

/// 渲染后端选择（原创策略）：仅给推荐，不创建任何渲染资源。
enum RendererBackend: String, CaseIterable {
    /// 由运行时按设备自动选择（真机 spike 后生效）。
    case auto
    /// OpenGL ES 兼容层（GL4ES）。
    case gl4es
    /// Vulkan → Metal 兼容层（MoltenVK）。
    case moltenVK
    /// Vulkan 原生 → Metal（Zink，实验性）。
    case zink
    /// 纯软件渲染（降级兜底）。
    case software
}

/// Vendor 组件依赖需求（M4 结构化转译链）：按法务复核实测 SPDX 登记，状态恒 `.notIntegrated`。
struct VendorComponentRequirement: Equatable {
    var name: String
    var spdxLicense: String
    var sourceURL: String
    var status: IntegrationStatus = .notIntegrated
    var complianceNote: String

    /// 人类可读摘要。
    func summary() -> String {
        return "\(name) [\(spdxLicense)] \(status.displayText) \(complianceNote)"
    }
}

/// 图形转译链的有序节点（纯数据，不 dlopen、不链接任何二进制）。
struct GraphicsChainNode: Equatable {
    var order: Int32
    var stageName: String
    var apiFrom: String
    var apiTo: String
    var vendor: VendorComponentRequirement? = nil
    var status: IntegrationStatus = .notIntegrated

    /// 节点说明（含未接通桥接/原生库已随包内置事实）。
    func note() -> String {
        var text = "\(order). \(stageName)：\(apiFrom) → \(apiTo)（\(status.displayText)）"
        if let vendor = vendor {
            text += "；Vendor=\(vendor.name) \(vendor.spdxLicense)"
        } else {
            text += "；无第三方 Vendor 依赖"
        }
        return text
    }
}

/// 结构化图形转译链（M4）：内建结论 `integrated=.notIntegrated`（转译桥未接通；R2.2 图形桥只做库加载/符号探测）。
/// v0.3.4 R1 起原生库已随包内置，`anyBinaryBundled=true` 如实反映打包事实，但仍不等于可运行。
struct GraphicsTranslationChain: Equatable {
    var backend: RendererBackend
    var nodes: [GraphicsChainNode]
    var vendorRequirements: [VendorComponentRequirement]
    var integrated: IntegrationStatus = .notIntegrated
    var anyBinaryBundled: Bool = true

    /// 诚实说明：原生库已随包内置（R1），但转译桥未接通、未集成；与 M4 纯 Metal 几何自检是两条链路。
    func honestNote() -> String {
        return "渲染库原生库已随包内置（R1：GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virgl）；R2.2 图形桥已对 7 个库做 dlopen/符号探测并对 MetalANGLE EGL 做初始化探测（未真机验证；未创建表面/GL 上下文、未注入游戏），但图形转译桥与 integrated 仍 .notIntegrated；M4 几何自检为纯 Metal 代码路径（非游戏画面 / 非 MC 方块）；须真机侧载验证，本版仍不能进游戏、未真机验证"
    }

    /// 人类可读摘要。
    func summary() -> String {
        let stageList = nodes.map { $0.stageName }.joined(separator: " → ")
        return "backend=\(backend.rawValue) chain=[\(stageList)] vendors=\(vendorRequirements.count) " +
            "integrated=\(integrated.rawValue) anyBinaryBundled=\(anyBinaryBundled)"
    }
}

/// 渲染后端选择策略：按能力位给推荐，并以结构化转译链如实表达集成状态。
final class RendererPolicy {
    static let shared = RendererPolicy()
    private init() {}

    /// 按能力快照与提示串推荐后端（保持 M2 既有契约不变）。
    /// - Parameters:
    ///   - capability: 当前运行时能力快照。
    ///   - hint: 用户或模组包给出的后端提示（RendererBackend.rawValue），可为空。
    /// - Returns: 推荐后端；图形能力不可用时一律降级为 .software。
    func recommended(for capability: RuntimeCapability, hint: String? = nil) -> RendererBackend {
        guard capability.graphics else {
            return .software
        }
        if let hint = hint, let backend = RendererBackend(rawValue: hint) {
            return backend
        }
        return .auto
    }

    /// 后端的可读说明（同步「原生库已随包内置（R1），转译桥未接通」诚实文案）。
    func note(for backend: RendererBackend) -> String {
        switch backend {
        case .auto:
            return "自动选择（渲染库已随包内置（R1）；R2.2 图形桥已接入库加载/符号探测与 EGL 初始化探测（未真机验证），但转译桥未接通、未集成；须真机验证，本版仍不能进游戏）"
        case .gl4es:
            return "GL4ES 兼容层（MIT，libgl4es_114.dylib 已随包内置（R1）；R2.2 图形桥已接入 dlopen/符号探测（未真机验证），转译桥未接通，须真机验证）"
        case .moltenVK:
            return "MoltenVK 转译（Apache-2.0，libMoltenVK.dylib 已随包内置（R1）；Khronos 已弃用、社区维护；R2.2 已接入符号探测、未真机验证；转译桥未接通）"
        case .zink:
            return "Zink 实验后端（Mesa OSMesa 已随包内置（R1）；R2.2 已接入符号探测、未真机验证；转译桥未接通，需真机验证）"
        case .software:
            return "软件渲染降级（仅启动器模式；渲染库已随包内置（R1），R2.2 仅接入库加载/符号探测，转译桥未接通）"
        }
    }

    /// 按后端返回 OpenGL → GL4ES → MetalANGLE / MoltenVK → Metal 的有序节点与 Vendor 依赖清单。
    /// 所有节点与依赖均为 `.notIntegrated`（转译桥未接通；R2.2 只做 dlopen/符号探测与 EGL 初始化探测）；原生库随包内置使 `anyBinaryBundled=true`。
    func chain(for backend: RendererBackend) -> GraphicsTranslationChain {
        let gl4es = VendorComponentRequirement(
            name: "GL4ES",
            spdxLicense: "MIT",
            sourceURL: "https://github.com/ptitSeb/gl4es",
            status: .notIntegrated,
            complianceNote: "保留版权声明与 MIT 全文；二进制已随包内置（R1，见 docs/RUNTIME_ASSETS.md）"
        )
        let metalANGLE = VendorComponentRequirement(
            name: "MetalANGLE",
            spdxLicense: "BSD-3-Clause",
            sourceURL: "https://github.com/kakashidinho/metalangle",
            status: .notIntegrated,
            complianceNote: "实测 BSD-3-Clause（非 T03 所记 BSD-2.0）；保留三条款与非背书声明；二进制已随包内置（R1）"
        )
        let moltenVK = VendorComponentRequirement(
            name: "MoltenVK",
            spdxLicense: "Apache-2.0",
            sourceURL: "https://github.com/KhronosGroup/MoltenVK",
            status: .notIntegrated,
            complianceNote: "Khronos 已弃用、社区维护；保留 LICENSE + NOTICE + 专利条款；二进制已随包内置（R1）"
        )

        let openGLNode = GraphicsChainNode(
            order: 1,
            stageName: "OpenGL-ES-API",
            apiFrom: "LWJGL/OpenGL ES 契约",
            apiTo: "OpenGL ES 2.0/3.0 调用",
            vendor: nil,
            status: .notIntegrated
        )
        let gl4esNode = GraphicsChainNode(
            order: 2,
            stageName: "GL4ES",
            apiFrom: "OpenGL ES 2.0/3.0",
            apiTo: "OpenGL ES（兼容层）",
            vendor: gl4es,
            status: .notIntegrated
        )
        let angleNode = GraphicsChainNode(
            order: 3,
            stageName: "MetalANGLE",
            apiFrom: "OpenGL ES",
            apiTo: "Metal（ANGLE 后端）",
            vendor: metalANGLE,
            status: .notIntegrated
        )
        let moltenVKNode = GraphicsChainNode(
            order: 4,
            stageName: "MoltenVK",
            apiFrom: "Vulkan 1.x",
            apiTo: "Metal（Vulkan 转译）",
            vendor: moltenVK,
            status: .notIntegrated
        )
        let metalNode = GraphicsChainNode(
            order: 5,
            stageName: "Metal",
            apiFrom: "Metal 公共 API",
            apiTo: "CAMetalLayer 帧提交",
            vendor: nil,
            status: .notIntegrated
        )
        let softwareNode = GraphicsChainNode(
            order: 1,
            stageName: "SoftwareFallback",
            apiFrom: "CPU 光栅化契约",
            apiTo: "仅启动器模式",
            vendor: nil,
            status: .notIntegrated
        )

        var nodes: [GraphicsChainNode]
        var vendors: [VendorComponentRequirement]
        switch backend {
        case .auto, .gl4es:
            nodes = [openGLNode, gl4esNode, angleNode, moltenVKNode, metalNode]
            vendors = [gl4es, metalANGLE, moltenVK]
        case .moltenVK:
            nodes = [openGLNode, moltenVKNode, metalNode]
            vendors = [moltenVK]
        case .zink:
            nodes = [openGLNode, angleNode, moltenVKNode, metalNode]
            vendors = [metalANGLE, moltenVK]
        case .software:
            nodes = [softwareNode]
            vendors = []
        }

        return GraphicsTranslationChain(
            backend: backend,
            nodes: nodes,
            vendorRequirements: vendors,
            integrated: .notIntegrated,
            anyBinaryBundled: true
        )
    }
}
