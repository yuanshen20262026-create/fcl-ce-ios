import Foundation
import CoreGraphics

/// 组件集成状态（M4/M5 共享契约）：严格区分「代码链路已实现未真机验证」与「真机已验证」。
/// 本轮所有 Vendor 依赖与显示桥/输入转发契约均为 `.notIntegrated`，绝不误报已集成。
enum IntegrationStatus: String, Equatable {
    case notIntegrated
    case codeReadyUnverified
    case verifiedOnDevice

    /// 面向 UI 与日志的诚实展示文案。
    var displayText: String {
        switch self {
        case .notIntegrated:
            return "未集成（R1 原生库已随包内置；R2.2 图形桥已接入 dlopen/符号探测与 MetalANGLE EGL 初始化探测（未真机验证），但表面/GL 上下文与输入注入未接通）"
        case .codeReadyUnverified:
            return "代码链路已实现，须真机验证（R1 原生库已内置；R2.2 图形桥探测已接入，未创建表面/GL 上下文、未注入游戏，未真机验证）"
        case .verifiedOnDevice:
            return "真机已验证"
        }
    }
}

/// 显示 surface 的不透明句柄描述（纯值类型，不封装任何 native 指针）。
/// `token` 仅为契约层的逻辑标识，不对应任何已解析的 JNI/LWJGL 全局引用。
struct DisplaySurfaceHandle: Equatable {
    var token: UInt64 = 0
    var layerClassName: String = "CAMetalLayer"
    var isCAMetalLayer: Bool = true

    /// 人类可读摘要。
    func summary() -> String {
        return "handle=\(token) layer=\(layerClassName) isCAMetalLayer=\(isCAMetalLayer)"
    }
}

/// 显示桥绑定契约（纯声明）：描述将来真机应绑定什么，绝不 dlopen / dlsym / 调用 native。
struct DisplayBindingContract: Equatable {
    var surfaceHandle: DisplaySurfaceHandle
    var drawableSize: CGSize
    var contentsScale: Double
    var pixelFormat: String
    var sizeSyncRequired: Bool
    var foregroundBackgroundLifecycleRequired: Bool
    var requiredNativeSymbolNames: [String]
    var integrationStatus: IntegrationStatus = .notIntegrated

    /// 诚实说明：明确仅契约声明、未绑定 LWJGL 窗口与 UIView/CAMetalLayer、未创建游戏表面/GL 上下文、未注入游戏。
    func honestNote() -> String {
        return "仅契约声明：未绑定 LWJGL 窗口 / 未绑定 UIView 与 CAMetalLayer / 未创建游戏表面与 GL 上下文；R2.2 已接入第一方 JNI 桥的 7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检（均在 JVM 内执行、未真机验证），但图形表面与输入注入仍未接通（内置 JRE 已进入 JNI/JLI 自检链路（R2.1，未真机验证））；本版仍不能进游戏"
    }

    /// 人类可读摘要。
    func summary() -> String {
        return "status=\(integrationStatus.rawValue) surface=\(surfaceHandle.summary()) " +
            "drawable=\(Int(drawableSize.width))x\(Int(drawableSize.height)) scale=\(contentsScale) " +
            "format=\(pixelFormat) sizeSync=\(sizeSyncRequired) lifecycle=\(foregroundBackgroundLifecycleRequired) " +
            "nativeSymbols=\(requiredNativeSymbolNames.count)"
    }
}

/// 显示桥状态机（仅声明；本轮代码中不会出现 `.boundOnDevice`）。
enum DisplayBridgeState: Equatable {
    case contractDeclared
    case awaitingNativeBinding
    case boundOnDevice
    case failedOnDevice(String)

    /// 面向 UI 的诚实展示文案。
    var displayText: String {
        switch self {
        case .contractDeclared:
            return "契约已声明（未绑定 native）"
        case .awaitingNativeBinding:
            return "等待真机 native 绑定"
        case .boundOnDevice:
            return "真机已绑定（需真机证据）"
        case .failedOnDevice(let reason):
            return "真机绑定失败：\(reason)"
        }
    }
}

/// 输入转发命令（契约映射产出，不注入游戏）。
struct DisplayInputCommand: Equatable {
    var symbol: String = ""
    var glfwCode: Int? = nil
    var eventKind: String = ""
    var x: Float = 0
    var y: Float = 0

    /// 人类可读摘要。
    func summary() -> String {
        let code = glfwCode.map { "\($0)" } ?? "nil"
        return "\(eventKind)(symbol=\(symbol),glfwCode=\(code),x=\(x),y=\(y))"
    }
}

/// 输入转发契约（纯映射，未注入游戏）：`injectionEnabled` 恒 false。
struct DisplayInputForwardingContract: Equatable {
    var requiredNativeInputSymbols: [String]
    var injectionEnabled: Bool = false
    var injectionStatus: String = "仅契约映射，未注入游戏"

    /// 把 `InputEvent` 纯映射为契约命令；不调用任何 native 注入接口。
    /// 使用 `KeycodeMap` 把逻辑键符转换为 GLFW 公开键码，未知键符的 `glfwCode` 为 nil。
    func map(_ event: InputEvent) -> DisplayInputCommand? {
        switch event {
        case .keyDown(let symbol):
            return DisplayInputCommand(
                symbol: symbol,
                glfwCode: KeycodeMap.shared.glfwCode(for: symbol),
                eventKind: "keyDown",
                x: 0,
                y: 0
            )
        case .keyUp(let symbol):
            return DisplayInputCommand(
                symbol: symbol,
                glfwCode: KeycodeMap.shared.glfwCode(for: symbol),
                eventKind: "keyUp",
                x: 0,
                y: 0
            )
        case .pointerDown(let x, let y):
            return DisplayInputCommand(eventKind: "pointerDown", x: x, y: y)
        case .pointerMove(let x, let y):
            return DisplayInputCommand(eventKind: "pointerMove", x: x, y: y)
        case .pointerUp(let x, let y):
            return DisplayInputCommand(eventKind: "pointerUp", x: x, y: y)
        case .gamepadButton(let index, let pressed):
            return DisplayInputCommand(
                symbol: "\(index)",
                glfwCode: nil,
                eventKind: pressed ? "gamepadButtonPressed" : "gamepadButtonReleased",
                x: 0,
                y: 0
            )
        case .gamepadAxis(let index, let x, let y):
            return DisplayInputCommand(
                symbol: "\(index)",
                glfwCode: nil,
                eventKind: "gamepadAxis",
                x: x,
                y: y
            )
        case .gyroscope(let x, _, let z):
            return DisplayInputCommand(
                symbol: "",
                glfwCode: nil,
                eventKind: "gyroscope",
                x: x,
                y: z
            )
        }
    }

    /// 诚实说明：明确未注入游戏、未调用 native 注入接口（R2.2 的输入回环只在 JVM 内 native→Java，不进游戏；Swift 侧推送本轮未启用）。
    func honestNote() -> String {
        return "仅契约映射，injectionEnabled=false；未调用任何 native 注入接口、未注入游戏（R2.2 的 JVM 内 native→Java 输入回环自检仅写 Java 侧 InputSink，未真机验证，本版仍不能进游戏）"
    }
}

/// 显示桥协议（纯声明）：真机 V7/V8 阶段才可能有具体实现。
/// 本轮不提供任何 conforming 的 native 实现，仅用 `DisplayBridgeProposal` 描述契约。
protocol DisplayBridge: AnyObject {
    func currentContract() -> DisplayBindingContract
    func state() -> DisplayBridgeState
    func inputContract() -> DisplayInputForwardingContract
    func syncSize(_ size: CGSize, _ contentsScale: Double)
    func onForeground()
    func onBackground()
}

/// 显示桥静态契约探测提案（供 RuntimeBridge.probeM4Chain 与自检页展示）。
struct DisplayBridgeProposal {
    var state: DisplayBridgeState = .contractDeclared
    var contract: DisplayBindingContract
    var inputContract: DisplayInputForwardingContract

    /// 人类可读摘要。
    func summary() -> String {
        return "displayBridge=\(state.displayText) \(contract.summary()) " +
            "inputInjection=\(inputContract.injectionEnabled) nativeInputSymbols=\(inputContract.requiredNativeInputSymbols.count)"
    }
}
