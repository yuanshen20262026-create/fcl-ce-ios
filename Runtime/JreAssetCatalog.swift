import Foundation
import CryptoKit

/// JRE 解释器类型（独立设计）。
/// - `zero`：Zero 解释器版，不依赖 JIT，在 iOS 沙盒 W^X 约束下更保守；
/// - `halfjit`：Half-JIT 版，需真机侧载环境提供 JIT 能力，受 W^X 约束。
enum JreInterpreterKind: String, Codable, CaseIterable, Hashable {
    case zero
    case halfjit

    /// 面向 UI 的展示名。
    var displayName: String {
        switch self {
        case .zero: return "Zero 解释器"
        case .halfjit: return "Half-JIT"
        }
    }

    /// 是否需要 JIT 支持。
    var requiresJIT: Bool {
        return self == .halfjit
    }
}

/// 一条 JRE 运行时资产元数据（仅清单，不含任何二进制或下载行为）。
/// 所有字段为已探查的真实 release 事实或保守推导；未知字段一律留空，绝不臆造。
struct JreAsset: Codable, Hashable, Identifiable {
    /// 资产唯一标识（与文件名主干一致）。
    let identifier: String
    /// 上游 release 版本号。
    let version: String
    /// 压缩包文件名。
    let fileName: String
    /// 上游下载地址字符串（不在此处发起任何网络请求）。
    let downloadURLString: String
    /// 压缩包字节数；未探明时为 nil。
    let byteCount: Int64?
    /// 官方 SHA-256 小写十六进制摘要；未探明时为 nil（禁止臆造）。
    let sha256Hex: String?
    /// 目标 CPU 架构。
    let architecture: String
    /// 解释器类型。
    let interpreter: JreInterpreterKind
    /// 压缩包解压后的顶层目录名。
    let topLevelDirectory: String
    /// 关键 dylib 相对路径（相对 `topLevelDirectory`，仅收录已确认条目）。
    let keyDylibRelativePaths: [String]
    /// 归档条目数（已探明时填写）。
    let entryCount: Int?
    /// 诚实说明与平台约束。
    let notes: String

    var id: String { identifier }

    /// 可解析的下载地址（解析失败返回 nil，不使用强制解包）。
    var downloadURL: URL? {
        return URL(string: downloadURLString)
    }

    /// SHA-256 前 16 位展示串；未收录摘要时明确标示，不伪造。
    var shortSHA256: String {
        guard let sha256Hex = sha256Hex, !sha256Hex.isEmpty else {
            return "未收录（不臆造）"
        }
        return String(sha256Hex.prefix(16))
    }

    /// 字节数的可读展示串。
    var formattedByteCount: String {
        guard let byteCount = byteCount else {
            return "未探明"
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return "\(formatter.string(from: NSNumber(value: byteCount)) ?? "\(byteCount)") 字节"
    }
}

/// JRE 资产校验结论（纯值语义，不做任何 I/O）。
struct JreAssetVerification: Equatable {
    /// 是否同时通过字节数与 SHA-256 校验；未收录官方摘要时恒为 false。
    let isMatch: Bool
    /// 给定数据的实际 SHA-256 小写十六进制摘要。
    let actualSHA256Hex: String
    /// 清单中的预期 SHA-256（可能为 nil）。
    let expectedSHA256Hex: String?
    /// 给定数据的实际字节数。
    let actualByteCount: Int64
    /// 清单中的预期字节数（可能为 nil）。
    let expectedByteCount: Int64?
    /// 人类可读的校验结论，便于 UI 与日志诚实呈现。
    let reason: String
}

/// 沙盒部署路径规划（仅规划字符串/URL，不创建目录、不下载、不解压、不 dlopen）。
struct JreDeploymentPlan {
    /// 对应资产标识。
    let assetIdentifier: String
    /// 依据的 Application Support 根目录（来自 Paths.swift）。
    let supportRoot: URL
    /// 该 JRE 的部署根目录：`<support>/runtimes/<asset-id>/`。
    let runtimeRoot: URL
    /// 归档落盘位置：`<runtimeRoot>/<fileName>`。
    let archiveURL: URL
    /// 解压后顶层目录：`<runtimeRoot>/<topLevelDirectory>/`。
    let extractedRoot: URL
    /// 关键 dylib 的预期绝对路径列表（相对 extractedRoot 拼接）。
    let keyDylibURLs: [URL]
    /// 是否需要 JIT。
    let requiresJIT: Bool
    /// 真机侧载环境的加载与沙盒约束说明。
    let sandboxNotes: String
}

/// JRE 运行时资产清单（历史 M3 前置：元数据、校验与路径规划，保留为参考）。
/// 收录 PojavLauncherTeam/android-openjdk-build-multiarch `jre8-99f3f8b` release
/// 中与 Amethyst/Prisma 分发同源的两条真实 arm64 iOS 资产。
/// v0.3.4 R1 起 4 套 JRE（8/17/21/25）已随 IPA 内置到 `Runtime/java_runtimes/`，
/// 实际清点见 `EmbeddedRuntimeInventory.swift`；v0.3.5 R2.1 起内置 JRE 由 `BundledJavaRuntimeCatalog` +
/// `JliLauncher`/`JvmLauncher` 进入 JNI/JLI 自检链路（未真机验证）；本历史清单仍不下载、不解压。
enum JreAssetCatalog {
    static let releaseTag = "jre8-99f3f8b"
    static let sourceRepository = "PojavLauncherTeam/android-openjdk-build-multiarch"

    /// Zero 解释器资产：无需 JIT，合法规避 iOS W^X 冲突，作为默认候选。
    static let jre8Zero = JreAsset(
        identifier: "jre8-zero-aarch64-ios",
        version: releaseTag,
        fileName: "jre8-zero-aarch64-ios.tar.xz",
        downloadURLString: "https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch/releases/download/jre8-99f3f8b/jre8-zero-aarch64-ios.tar.xz",
        byteCount: 43_884_960,
        sha256Hex: "d1ab7ea3860d0a50878a6786cafbb1336a3f44381538cb5a5d6c897a36a72559",
        architecture: "arm64",
        interpreter: .zero,
        topLevelDirectory: "java-8-openjdk",
        keyDylibRelativePaths: [
            "lib/server/libjvm.dylib",
            "lib/jli/libjli.dylib",
            "lib/libjava.dylib",
            "lib/server/libffi.8.dylib"
        ],
        entryCount: 132,
        notes: "arm64 iOS Mach-O 动态库（Zero 解释器），libjvm.dylib 约 6.9MB，归档共 132 条目、30+ 个 .dylib。无需 JIT；仍需在真机侧载环境经 dlopen 加载，受 iOS 沙盒 W^X 约束。"
    )

    /// Half-JIT 资产：同 release，需 JIT；官方 SHA-256 未探明，故留空待真机侧校验。
    static let jre8HalfJIT = JreAsset(
        identifier: "jre8-halfjit-aarch64-ios",
        version: releaseTag,
        fileName: "jre8-halfjit-aarch64-ios.tar.xz",
        downloadURLString: "https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch/releases/download/jre8-99f3f8b/jre8-halfjit-aarch64-ios.tar.xz",
        byteCount: 44_683_860,
        sha256Hex: nil,
        architecture: "arm64",
        interpreter: .halfjit,
        topLevelDirectory: "java-8-openjdk",
        keyDylibRelativePaths: [
            "lib/server/libjvm.dylib",
            "lib/jli/libjli.dylib",
            "lib/libjava.dylib",
            "lib/server/libffi.8.dylib"
        ],
        entryCount: nil,
        notes: "arm64 iOS Mach-O 动态库（Half-JIT），需真机侧载环境提供 JIT；清单未收录官方 SHA-256，禁止臆造或静默通过校验。加载方式同为 dlopen，受 iOS 沙盒 W^X 与 JIT 约束。"
    )

    /// 已收录的全部资产（固定顺序：zero 在前，halfjit 在后）。
    static let all: [JreAsset] = [jre8Zero, jre8HalfJIT]

    /// 默认候选资产（Zero 解释器）。
    static var defaultAsset: JreAsset { return jre8Zero }

    /// 按标识查询资产。
    static func asset(withIdentifier identifier: String) -> JreAsset? {
        return all.first { $0.identifier == identifier }
    }

    /// 计算给定文件数据的 SHA-256 小写十六进制摘要。
    /// 纯函数：仅依赖 CryptoKit（`SHA256.hash(data:)`，iOS 13+ 可用），不触碰文件系统与网络。
    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 纯函数：校验给定文件数据的摘要是否与预期十六进制串一致（大小写不敏感）。
    /// 预期串为空时返回 false，禁止静默成功。
    static func verifySHA256(data: Data, expectedHex: String?) -> Bool {
        guard let expectedHex = expectedHex, !expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return sha256Hex(of: data).lowercased() == expectedHex.lowercased()
    }

    /// 纯函数：对给定文件数据执行资产字节数与 SHA-256 双重校验。
    /// 未收录官方摘要的资产（如 halfjit）恒返回 `isMatch=false` 并说明原因。
    static func verify(data: Data, matches asset: JreAsset) -> JreAssetVerification {
        let actualHex = sha256Hex(of: data)
        let actualBytes = Int64(data.count)

        guard let expectedHex = asset.sha256Hex, !expectedHex.isEmpty else {
            return JreAssetVerification(
                isMatch: false,
                actualSHA256Hex: actualHex,
                expectedSHA256Hex: nil,
                actualByteCount: actualBytes,
                expectedByteCount: asset.byteCount,
                reason: "清单未收录 \(asset.identifier) 的官方 SHA-256，禁止臆造或静默通过；需真机侧获取可信摘要后再校验。"
            )
        }

        let sizeOK = asset.byteCount.map { $0 == actualBytes } ?? true
        let hashOK = actualHex.lowercased() == expectedHex.lowercased()

        let reason: String
        if sizeOK && hashOK {
            reason = "字节数与 SHA-256 均匹配 \(asset.identifier)。"
        } else if !sizeOK && !hashOK {
            reason = "字节数与 SHA-256 均不匹配 \(asset.identifier)，拒绝使用该资产。"
        } else if !sizeOK {
            let expected = asset.byteCount.map { "\($0)" } ?? "未知"
            reason = "字节数不匹配 \(asset.identifier)（实际 \(actualBytes)，预期 \(expected)），拒绝使用该资产。"
        } else {
            reason = "SHA-256 不匹配 \(asset.identifier)，拒绝使用该资产。"
        }

        return JreAssetVerification(
            isMatch: sizeOK && hashOK,
            actualSHA256Hex: actualHex,
            expectedSHA256Hex: expectedHex,
            actualByteCount: actualBytes,
            expectedByteCount: asset.byteCount,
            reason: reason
        )
    }

    /// 沙盒部署路径规划：基于 `Paths.applicationSupportRoot` 生成 `<support>/runtimes/<asset-id>/`。
    /// 纯规划，不落盘、不下载，也不代表 JVM 可被拉起。
    static func deploymentPlan(
        for asset: JreAsset,
        supportRoot: URL = Paths.applicationSupportRoot
    ) -> JreDeploymentPlan {
        let runtimeRoot = supportRoot
            .appendingPathComponent("runtimes", isDirectory: true)
            .appendingPathComponent(asset.identifier, isDirectory: true)
        let archiveURL = runtimeRoot.appendingPathComponent(asset.fileName)
        let extractedRoot = runtimeRoot.appendingPathComponent(asset.topLevelDirectory, isDirectory: true)
        let dylibURLs = asset.keyDylibRelativePaths.map { extractedRoot.appendingPathComponent($0) }
        return JreDeploymentPlan(
            assetIdentifier: asset.identifier,
            supportRoot: supportRoot,
            runtimeRoot: runtimeRoot,
            archiveURL: archiveURL,
            extractedRoot: extractedRoot,
            keyDylibURLs: dylibURLs,
            requiresJIT: asset.interpreter.requiresJIT,
            sandboxNotes: "v0.3.4 R1 起 JRE 已随 IPA 内置（Runtime/java_runtimes/java-*-openjdk，含 libjvm.dylib / libjli.dylib），本 M3 规划路径仅作历史参考；v0.3.5 R2.1 起内置 JRE 已进入 JNI/JLI 自检链路（未真机验证）；v0.3.6 R2.2 起图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通，本版仍不能进游戏、未真机验证。加载仍受 iOS 沙盒 W^X 与 JIT 约束。"
        )
    }
}
