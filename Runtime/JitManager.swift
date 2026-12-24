import Foundation
import UIKit
import Darwin

/// JIT 能力探测结果（原创流程模型）。
enum JitCapability: String {
    case available
    case needsExternalHelper
    case requiresSideload
    case unknown

    /// 是否可直接使用 JIT（仅 .available 为可用）。
    var isUsable: Bool {
        return self == .available
    }
}

/// 可执行内存页探测明细（只申请与释放，绝不写入或执行映射页）。
enum ExecutableMemoryProbe: Equatable {
    case rwxMappable
    case mmapDenied(Int32)
    case mprotectDenied(Int32)
    case unknown

    /// 面向 UI 与日志的可读说明。
    var detail: String {
        switch self {
        case .rwxMappable:
            return "RWX 可执行内存页可映射（MAP_JIT 或 mprotect 成功，未写入/执行）"
        case .mmapDenied(let code):
            return "mmap 被拒（errno=\(code)）"
        case .mprotectDenied(let code):
            return "mprotect(RWX) 被拒（errno=\(code)）"
        case .unknown:
            return "可执行内存探测结果未知"
        }
    }
}

/// JIT 真实探测报告：集中保存 sysctl、进程标志与可执行内存页探测证据。
struct JitProbeReport {
    /// 保守降级后的能力判定。
    var capability: JitCapability = .unknown
    /// kern.hv_vmm_present（不可用为 nil）。
    var hvVmmPresent: Int? = nil
    /// kern.osrelease（不可用为 nil）。
    var osRelease: String? = nil
    /// hw.machine（不可用为 nil）。
    var machine: String? = nil
    /// kinfo_proc.kp_proc.p_flag（读取失败为 nil）。
    var processFlags: Int32? = nil
    /// CS_DEBUGGED（0x10000000）。
    var csDebugged: Bool = false
    /// P_TRACED（0x00000800）。
    var pTraced: Bool = false
    /// 可执行内存页探测结果。
    var executableMemory: ExecutableMemoryProbe = .unknown
    /// 诚实结论：不臆测侧载渠道。
    var conclusion: String = ""
    /// 探测时间。
    var probedAt: Date = Date()

    /// 人类可读的探测明细摘要。
    func summary() -> String {
        let flags = processFlags.map { String(format: "0x%08x", $0) } ?? "不可用"
        let hv = hvVmmPresent.map { "\($0)" } ?? "不可用"
        return [
            "判定=\(capability.rawValue)",
            "hv_vmm_present=\(hv)",
            "osRelease=\(osRelease ?? "不可用")",
            "machine=\(machine ?? "不可用")",
            "p_flag=\(flags)",
            "CS_DEBUGGED=\(csDebugged)",
            "P_TRACED=\(pTraced)",
            "executableMemory=\(executableMemory.detail)"
        ].joined(separator: "；")
    }
}

/// JIT 探测与引导（M2 真实探测）。
/// 本类只做能力判定与 URL scheme 跳转，绝不注入 JIT、不提权、不调用 ptrace、
/// 不加载动态库；mmap/mprotect 页只申请与释放，绝不写入或跳转执行任何机器码。
final class JitManager {
    static let shared = JitManager()
    private init() {}

    /// TrollStore 2.0.12+ 自动 JIT 的 URL scheme。
    private let trollStoreJITScheme = "apple-magnifier://enable-jit"

    /// Darwin 公开进程标志位（与 <sys/proc.h> 的 CS_DEBUGGED / P_TRACED 一致）。
    /// 直接以常量值比较，避免 Swift Darwin overlay 对 C 宏导入的 SDK 差异。
    private let csDebuggedFlag: Int32 = 0x10000000 // CS_DEBUGGED
    private let pTracedFlag: Int32 = 0x00000800     // P_TRACED

    /// MAP_JIT（<sys/mman.h>，iOS 14+ 公开常量 0x0800）。
    private let mapJITFlag: Int32 = 0x0800

    /// 探测当前 JIT 能力（委托真实探测）。
    func probe() -> JitCapability {
        return probeDetailed().capability
    }

    /// 真实 JIT 探测：sysctl + 进程标志 + 可执行内存页申请/立即释放。
    /// 任何异常均保守降级，绝不伪造「可用」。
    func probeDetailed() -> JitProbeReport {
        let hvVmmPresent = sysctlInt("kern.hv_vmm_present")
        let osRelease = sysctlString("kern.osrelease")
        let machine = sysctlString("hw.machine")
        let processFlags = readProcessFlags()
        let csDebugged = processFlags.map { ($0 & csDebuggedFlag) != 0 } ?? false
        let pTraced = processFlags.map { ($0 & pTracedFlag) != 0 } ?? false
        let executableMemory = probeExecutableMemory()

        let capability: JitCapability
        let conclusion: String
        switch executableMemory {
        case .rwxMappable:
            capability = .available
            conclusion = "可执行内存页探测成功（RWX 可映射），当前进程具备 JIT 内存能力；仅凭此探针无法区分 TrollStore 自动 JIT 与外接电脑 JIT。"
        case .mmapDenied(let code), .mprotectDenied(let code):
            if csDebugged || pTraced {
                capability = .needsExternalHelper
                conclusion = "检测到调试/追踪标志（CS_DEBUGGED=\(csDebugged)、P_TRACED=\(pTraced)），但 RWX 页探测仍被拒（errno=\(code)）；按保守策略需外接电脑 JIT 辅助并保证映射权限。"
            } else {
                capability = .requiresSideload
                conclusion = "RWX 可执行内存探测被拒（errno=\(code)），未检测到调试标志；按保守策略需侧载获取 JIT。"
            }
        case .unknown:
            capability = .requiresSideload
            conclusion = "可执行内存探测结果未知，保守按需侧载处理。"
        }

        let report = JitProbeReport(
            capability: capability,
            hvVmmPresent: hvVmmPresent,
            osRelease: osRelease,
            machine: machine,
            processFlags: processFlags,
            csDebugged: csDebugged,
            pTraced: pTraced,
            executableMemory: executableMemory,
            conclusion: conclusion,
            probedAt: Date()
        )
        Logging.structured("JIT 真实探测完成", fields: ["result": report.summary()])
        if capability == .available {
            Logging.note("JIT 能力探测：\(conclusion)")
        } else {
            Logging.error("JIT 能力保守降级：\(conclusion)")
        }
        return report
    }

    /// 按档位给出引导文案。
    func guidance(for capability: JitCapability) -> String {
        switch capability {
        case .available:
            return "JIT 已可用。"
        case .needsExternalHelper:
            return "请在电脑上运行 AltJIT / pymobiledevice3 开启 JIT（iOS 17.0.1+）。"
        case .requiresSideload:
            return "请用 TrollStore 安装本应用以获得自动 JIT（支持 iOS 14.0β2–16.6.1 / 16.7RC / 17.0）。"
        case .unknown:
            return "无法判断 JIT 状态，请查阅 docs/DISTRIBUTION.md。"
        }
    }

    /// 对应档位的引导 URL（TrollStore 档返回自动 JIT scheme）。
    func guideURL(for capability: JitCapability) -> URL? {
        switch capability {
        case .requiresSideload:
            return URL(string: trollStoreJITScheme)
        case .needsExternalHelper:
            return URL(string: "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5")
        case .available, .unknown:
            return nil
        }
    }

    /// 尝试通过 URL scheme 触发系统 JIT 引导（仅跳转，不注入 JIT）。
    /// - Returns: 是否存在可发起的引导 URL；实际跳转结果由 completion 回报。
    @discardableResult
    func openSystemJITGuide(completion: ((Bool) -> Void)? = nil) -> Bool {
        guard let url = guideURL(for: probe()) else {
            completion?(false)
            return false
        }
        UIApplication.shared.open(url, options: [:]) { success in
            completion?(success)
        }
        return true
    }

    // MARK: - 系统探测原语（公开 Darwin API，异常即保守降级）

    /// 通过 sysctlbyname 读取整数型 sysctl 键值。
    private func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let status = name.withCString { cName -> Int32 in
            sysctlbyname(cName, &value, &size, nil, 0)
        }
        guard status == 0, size == MemoryLayout<Int32>.size else {
            return nil
        }
        return Int(value)
    }

    /// 通过 sysctlbyname 读取字符串型 sysctl 键值。
    private func sysctlString(_ name: String) -> String? {
        var size: Int = 0
        let queryStatus = name.withCString { cName -> Int32 in
            sysctlbyname(cName, nil, &size, nil, 0)
        }
        guard queryStatus == 0, size > 0, size < 4096 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        let readStatus = name.withCString { cName -> Int32 in
            sysctlbyname(cName, &buffer, &size, nil, 0)
        }
        guard readStatus == 0 else {
            return nil
        }
        return String(cString: buffer)
    }

    /// 通过 sysctl([CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]) 读取 p_flag。
    private func readProcessFlags() -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let status = withUnsafeMutablePointer(to: &mib) { mibPointer -> Int32 in
            mibPointer.withMemoryRebound(to: Int32.self, capacity: 4) { rebound in
                sysctl(rebound, u_int(4), &info, &size, nil, 0)
            }
        }
        guard status == 0, size >= MemoryLayout<kinfo_proc>.size else {
            return nil
        }
        return info.kp_proc.p_flag
    }

    /// 探测可执行内存页是否可映射：
    /// 1) 先尝试 mmap(MAP_PRIVATE|MAP_ANON|MAP_JIT, PROT_READ|PROT_WRITE|PROT_EXEC)；
    /// 2) 失败则退化为 mmap(RW) + mprotect(RWX)；
    /// 3) 立即 munmap，绝不写入或执行映射页。
    private func probeExecutableMemory() -> ExecutableMemoryProbe {
        let pageSize = Int(getpagesize())
        guard pageSize > 0 else {
            return .unknown
        }
        let rwx = PROT_READ | PROT_WRITE | PROT_EXEC
        let jitFlags = MAP_PRIVATE | MAP_ANON | mapJITFlag

        let first = mmap(nil, pageSize, rwx, jitFlags, -1, 0)
        if first != MAP_FAILED {
            munmap(first, pageSize)
            return .rwxMappable
        }

        let rw = mmap(nil, pageSize, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)
        guard rw != MAP_FAILED else {
            return .mmapDenied(errno)
        }
        defer { munmap(rw, pageSize) }

        if mprotect(rw, pageSize, rwx) == 0 {
            return .rwxMappable
        }
        return .mprotectDenied(errno)
    }
}
