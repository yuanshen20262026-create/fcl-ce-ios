import Foundation
import Darwin

/// 内置图形库的静态规格（v0.3.6 R2.2，纯元数据，无加载行为）。
/// 顺序与 `Tools/graphics-bridge/src/fclce_graphics.m` 的 `kFclGraphicsLibraries` 完全一致，
/// 符号名取自 llvm-nm 实测导出符号（不带前导下划线，`dlsym` 自动匹配 Mach-O 的 `_` 前缀）。
struct GraphicsLibrarySpec: Equatable {
    /// 固定 id（与 C 探测输出、runtime-manifest.json 的 firstPartyBridge 口径一致）。
    let id: String
    /// 面向 UI 的展示名。
    let displayName: String
    /// 实测 SPDX 许可证。
    let license: String
    /// 相对 `Runtime/` 的路径。
    let relativePath: String
    /// 必需导出符号（探测时逐一 `dlsym`）。
    let requiredSymbols: [String]
    /// 在图形链中的角色说明。
    let role: String
}

/// Mach-O 平台标记（`LC_BUILD_VERSION` / `LC_VERSION_MIN_*` 解析结果）。
enum MachOPlatform: String, Equatable {
    case ios
    case macos
    case unknown

    /// 面向 UI 的展示名。
    var displayName: String {
        switch self {
        case .ios:
            return "iOS"
        case .macos:
            return "macOS"
        case .unknown:
            return "未知"
        }
    }
}

/// 单个内置图形库的探测结果（值语义）。
struct GraphicsLibraryProbeResult: Equatable {
    let id: String
    let displayName: String
    let relativePath: String
    let status: GraphicsLibraryLoadStatus

    /// 单行展示文本。
    func summary() -> String {
        return "\(id) · \(displayName) · Runtime/\(relativePath) · \(status.summary)"
    }
}

/// 图形库探测的 3 种结论（严格区分「文件缺失」「dlopen 失败」「已加载但符号缺失」）。
enum GraphicsLibraryLoadStatus: Equatable {
    /// 内置文件不存在。
    case missingFile
    /// dlopen 成功：`resolved` 个必需符号已解析、`total` 个必需符号、`missing` 为缺失符号名。
    case loaded(resolved: Int, total: Int, missing: [String])
    /// dlopen 失败（detail 已单行化并截断 120 字节）。
    case dlopenFailed(String)

    /// 单行摘要：`missing_file` / `loaded(5/5)` / `loaded(3/5,missing:x,y)` / `dlopen_failed(...)`。
    var summary: String {
        switch self {
        case .missingFile:
            return "missing_file"
        case .loaded(let resolved, let total, let missing):
            if missing.isEmpty {
                return "loaded(\(resolved)/\(total))"
            }
            return "loaded(\(resolved)/\(total),missing:\(missing.joined(separator: ",")))"
        case .dlopenFailed(let detail):
            return "dlopen_failed(\(detail))"
        }
    }
}

/// 单个 LWJGL native 的 Mach-O 平台判定（iOS / macOS / 未知）。
/// 事实依据：3 套 LWJGL（3.3.3 / 3.3.6 / 3.4.1）的 `libglfw*.dylib`、`libopenal.dylib`、
/// `libfreetype.dylib`、`libspirv-cross.dylib` 为 platform=macos（链接 Cocoa/AppKit/CoreServices），iOS 不可加载。
struct LwjglNativePlatformStatus: Equatable {
    let version: String
    let name: String
    let platform: MachOPlatform

    /// 单行展示文本（iOS 可加载 / macOS 构建不可加载 / 未知按不可加载处理）。
    func summary() -> String {
        switch platform {
        case .ios:
            return "LWJGL \(version) · \(name) · 平台=iOS（iOS 可加载，未真机验证）"
        case .macos:
            return "LWJGL \(version) · \(name) · 平台=macOS（⚠️ macOS 构建，iOS 不可加载）"
        case .unknown:
            return "LWJGL \(version) · \(name) · 平台=未知（无法判定，按 iOS 不可加载处理）"
        }
    }
}

/// 一次图形桥静态探测的完整报告（值语义）。
struct GraphicsBridgeReport: Equatable {
    let generatedAt: Date
    let runtimeRootPath: String
    let libraries: [GraphicsLibraryProbeResult]
    let lwjglNatives: [LwjglNativePlatformStatus]

    /// 主链（gl4es + metalangle_egl + metalangle_gles）是否都 dlopen 成功且必需符号齐全。
    var primaryChainLoadable: Bool {
        let primaryIdentifiers: [String] = ["gl4es", "metalangle_egl", "metalangle_gles"]
        for identifier in primaryIdentifiers {
            guard let library = libraries.first(where: { $0.id == identifier }) else {
                return false
            }
            switch library.status {
            case .loaded(let resolved, let total, let missing):
                if !missing.isEmpty || total <= 0 || resolved != total {
                    return false
                }
            case .missingFile, .dlopenFailed:
                return false
            }
        }
        return true
    }

    /// dlopen 成功的库数量。
    var loadedLibraryCount: Int {
        return libraries.filter { library -> Bool in
            if case .loaded = library.status {
                return true
            }
            return false
        }.count
    }

    private func nativeCount(for platform: MachOPlatform) -> Int {
        return lwjglNatives.filter { $0.platform == platform }.count
    }

    /// 摘要（含 primaryChainLoadable、已加载计数、LWJGL 平台分布与固定诚实句）。
    func summary() -> String {
        let timestamp = ISO8601DateFormatter().string(from: generatedAt)
        return "图形桥探测：primaryChainLoadable=\(primaryChainLoadable)"
            + " · 已加载库 \(loadedLibraryCount)/\(libraries.count)"
            + " · LWJGL natives \(lwjglNatives.count) 个（iOS 构建 \(nativeCount(for: .ios))"
            + " / macOS 构建 \(nativeCount(for: .macos))"
            + " / 未知 \(nativeCount(for: .unknown))）"
            + " · 生成时间=\(timestamp)"
            + "；未真机验证；未创建表面/GL 上下文；"
            + "LWJGL 自带 libglfw 为 macOS 构建、iOS 不可加载；本版仍不能进游戏"
    }

    /// 明细行：运行时根目录 1 行 + 每个库 1 行 + 每个 LWJGL native 1 行 + 固定诚实说明 1 行。
    func detailLines() -> [String] {
        var lines: [String] = []
        lines.append("运行时根目录：\(runtimeRootPath)")
        for library in libraries {
            lines.append("库 \(library.summary())")
        }
        for native in lwjglNatives {
            lines.append("LWJGL \(native.summary())")
        }
        lines.append("未真机验证；未创建表面/GL 上下文；LWJGL 自带 libglfw 为 macOS 构建、iOS 不可加载；本版仍不能进游戏")
        return lines
    }
}

/// 内置图形库目录与 Mach-O 平台解析（纯数据 + 纯函数；不 dlopen、不做任何渲染调用）。
enum GraphicsBridgeCatalog {
    /// LWJGL 三套内置版本（与 `EmbeddedRuntimeCatalog` 一致）。
    static let lwjglVersions: [String] = ["3.3.3", "3.3.6", "3.4.1"]

    /// 7 个内置图形库，固定顺序：gl4es → metalangle_egl → metalangle_gles → moltenvk → osmesa → glapi → virgl。
    static let libraries: [GraphicsLibrarySpec] = [
        GraphicsLibrarySpec(
            id: "gl4es",
            displayName: "GL4ES 1.1.4（OpenGL 1.x/2.x → GLES）",
            license: "MIT",
            relativePath: "renderers/libgl4es_114.dylib",
            requiredSymbols: [
                "gl4es_GetProcAddress",
                "glGetString",
                "glCreateShader",
                "glDrawArrays",
                "glViewport"
            ],
            role: "老版本 Minecraft 的 OpenGL 兼容层（依赖 MetalANGLE 的 libEGL / libGLESv2，走 @rpath）"
        ),
        GraphicsLibrarySpec(
            id: "metalangle_egl",
            displayName: "MetalANGLE libEGL（EGL 前端）",
            license: "BSD-3-Clause",
            relativePath: "renderers/libEGL.framework/libEGL",
            requiredSymbols: [
                "eglGetDisplay",
                "eglInitialize",
                "eglQueryString",
                "eglGetProcAddress",
                "eglCreateContext",
                "eglMakeCurrent",
                "eglTerminate"
            ],
            role: "EGL 显示/初始化入口（R2.2 只做初始化探测，不创建上下文）"
        ),
        GraphicsLibrarySpec(
            id: "metalangle_gles",
            displayName: "MetalANGLE libGLESv2（GLES → Metal）",
            license: "BSD-3-Clause",
            relativePath: "renderers/libGLESv2.framework/libGLESv2",
            requiredSymbols: [
                "glGetString",
                "glCreateShader",
                "glCompileShader",
                "glUseProgram",
                "glDrawArrays",
                "glReadPixels",
                "glViewport"
            ],
            role: "GLES 调用 → Metal 转译（本版只做符号探测，未调用任何 gl* 渲染入口）"
        ),
        GraphicsLibrarySpec(
            id: "moltenvk",
            displayName: "MoltenVK（Vulkan → Metal）",
            license: "Apache-2.0",
            relativePath: "renderers/libMoltenVK.dylib",
            requiredSymbols: [
                "vkCreateInstance",
                "vkEnumeratePhysicalDevices",
                "vkCreateDevice",
                "vkGetInstanceProcAddr",
                "vkQueueSubmit"
            ],
            role: "Vulkan 后端转译（Khronos 已弃用、社区维护；本版只做符号探测）"
        ),
        GraphicsLibrarySpec(
            id: "osmesa",
            displayName: "Mesa OSMesa（软件渲染 / Zink）",
            license: "MIT",
            relativePath: "renderers/libOSMesa.8.dylib",
            requiredSymbols: [
                "OSMesaCreateContextExt",
                "OSMesaMakeCurrent",
                "OSMesaDestroyContext",
                "OSMesaGetProcAddress",
                "OSMesaGetIntegerv"
            ],
            role: "离屏软件渲染后端（依赖 @rpath/libglapi.0.dylib 与 @loader_path/libMoltenVK.dylib）"
        ),
        GraphicsLibrarySpec(
            id: "glapi",
            displayName: "Mesa glapi（GL 入口分发表）",
            license: "MIT",
            relativePath: "renderers/libglapi.0.dylib",
            requiredSymbols: [
                "glapi_get_proc_address",
                "glapi_new_nop_table"
            ],
            role: "OSMesa 的 GL 符号分发层（被 OSMesa 以 @rpath 依赖）"
        ),
        GraphicsLibrarySpec(
            id: "virgl",
            displayName: "virglrenderer（virtio-gpu 测试服务）",
            license: "MIT",
            relativePath: "renderers/libvirgl_test_server.dylib",
            requiredSymbols: [
                "virgl_renderer_init",
                "virgl_renderer_get_cap_set",
                "virgl_renderer_execute"
            ],
            role: "虚拟化 GPU 后端（实验性，本版只做符号探测）"
        )
    ]

    /// Mach-O 头解析所需的固定常量（来自 `<mach-o/loader.h>` 公开 ABI 值）。
    private static let machoMagic64: UInt32 = 0xfeedfacf
    private static let loadCommandBuildVersion: UInt32 = 0x32
    private static let loadCommandVersionMinMacOSX: UInt32 = 0x24
    private static let loadCommandVersionMinIPhoneOS: UInt32 = 0x25
    private static let platformMacOS: UInt32 = 1
    private static let platformIOS: UInt32 = 2

    /// 纯函数：解析 `mach_header_64` + load commands，返回 Mach-O 平台标记。
    /// - magic `0xfeedfacf`（小端）；`ncmds` 在 offset 16、`sizeofcmds` 在 offset 20；load commands 从 32 开始；
    /// - `LC_BUILD_VERSION`（0x32）优先，platform 在 `cmd + 8`（1=macos、2=ios）；
    /// - 未出现时回退 `LC_VERSION_MIN_IPHONEOS`（0x25→ios）/ `LC_VERSION_MIN_MACOSX`（0x24→macos）；
    /// - 非法 magic 或截断数据返回 nil（不做任何越界读）。
    static func parseMachOPlatform(_ data: Data) -> MachOPlatform? {
        let bytes = [UInt8](data)
        guard bytes.count >= 32 else { return nil }

        func readUInt32(at offset: Int) -> UInt32? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            let value = UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
                | (UInt32(bytes[offset + 3]) << 24)
            return value
        }

        guard readUInt32(at: 0) == machoMagic64 else { return nil }
        guard let commandCount = readUInt32(at: 16), let commandBytes = readUInt32(at: 20) else {
            return nil
        }

        // load commands 区域上界：min(32 + sizeofcmds, 实际字节数)，越界即按截断处理。
        let commandsEnd = min(32 + Int(commandBytes), bytes.count)
        var offset = 32
        var index: UInt32 = 0
        var fallback: MachOPlatform? = nil

        while index < commandCount {
            guard offset + 8 <= commandsEnd else { break }
            guard let command = readUInt32(at: offset), let commandSize = readUInt32(at: offset + 4) else {
                break
            }
            let size = Int(commandSize)
            guard size >= 8, offset + size <= commandsEnd else {
                // 结构截断或 cmdsize 非法：不做猜测，直接结束解析。
                break
            }
            if command == loadCommandBuildVersion {
                guard offset + 12 <= commandsEnd, let platformValue = readUInt32(at: offset + 8) else {
                    break
                }
                switch platformValue {
                case platformMacOS:
                    return .macos
                case platformIOS:
                    return .ios
                default:
                    return .unknown
                }
            }
            if command == loadCommandVersionMinIPhoneOS, fallback == nil {
                fallback = .ios
            }
            if command == loadCommandVersionMinMacOSX, fallback == nil {
                fallback = .macos
            }
            offset += size
            index += 1
        }
        return fallback
    }

    /// 从磁盘读取文件前 64KB 并解析 Mach-O 平台；读失败/不存在返回 nil。
    static func machOPlatform(at url: URL) -> MachOPlatform? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let data: Data?
        do {
            data = try handle.read(upToCount: 65536)
        } catch {
            return nil
        }
        guard let fileData = data, !fileData.isEmpty else { return nil }
        return parseMachOPlatform(fileData)
    }

    /// 扫描 `lwjgl/<ver>/natives/` 下所有 `.dylib`（按文件名排序），逐个判定 Mach-O 平台。
    /// 目录不存在即跳过（返回空数组）。
    static func lwjglNativePlatforms(
        runtimeRoot: URL,
        fileManager: FileManager = .default
    ) -> [LwjglNativePlatformStatus] {
        var results: [LwjglNativePlatformStatus] = []
        for version in lwjglVersions {
            let nativesDirectory = runtimeRoot
                .appendingPathComponent("lwjgl", isDirectory: true)
                .appendingPathComponent(version, isDirectory: true)
                .appendingPathComponent("natives", isDirectory: true)
            let names = (try? fileManager.contentsOfDirectory(atPath: nativesDirectory.path)) ?? []
            let dylibs = names.filter { $0.hasSuffix(".dylib") }.sorted()
            for name in dylibs {
                let fileURL = nativesDirectory.appendingPathComponent(name)
                let platform = machOPlatform(at: fileURL) ?? .unknown
                results.append(LwjglNativePlatformStatus(version: version, name: name, platform: platform))
            }
        }
        return results
    }

    /// 把任意字符串压成单行 ASCII 并截断到 `limit` 字节（供 dlopen/dlerror 细节展示）。
    static func singleLine(_ text: String, limit: Int = 120) -> String {
        var ascii: [UInt8] = []
        for byte in Array(text.utf8) {
            if byte < 0x20 || byte == 0x7f {
                ascii.append(0x20)
            } else if byte < 0x80 {
                ascii.append(byte)
            } else {
                ascii.append(0x3F)
            }
        }
        if ascii.count > limit {
            ascii = Array(ascii.prefix(max(limit, 0)))
        }
        return String(decoding: ascii, as: UTF8.self)
    }
}

/// 图形桥静态探测（v0.3.6 R2.2）：对 7 个内置图形库只做 `dlopen → dlsym → dlclose`，
/// 并读取 LWJGL natives 的 Mach-O 平台标记。
/// **不调用任何 EGL/GL 函数、不创建任何上下文或表面、不注入游戏**：
/// EGL 初始化探测在 JVM 内由第一方 C 桥（fclce_graphics_egl_probe）执行。
/// 注意：`dlopen` 第三方库可能耗时，调用方应在后台队列执行（本类型自身不切队列）。
enum GraphicsBridgeProbe {
    /// 执行一次静态探测（纯本地文件/dyld 操作，无网络）。
    static func probe(runtimeRoot: URL, fileManager: FileManager = .default) -> GraphicsBridgeReport {
        var results: [GraphicsLibraryProbeResult] = []
        for spec in GraphicsBridgeCatalog.libraries {
            let status = loadStatus(for: spec, runtimeRoot: runtimeRoot, fileManager: fileManager)
            results.append(GraphicsLibraryProbeResult(
                id: spec.id,
                displayName: spec.displayName,
                relativePath: spec.relativePath,
                status: status
            ))
        }
        let natives = GraphicsBridgeCatalog.lwjglNativePlatforms(
            runtimeRoot: runtimeRoot,
            fileManager: fileManager
        )
        return GraphicsBridgeReport(
            generatedAt: Date(),
            runtimeRootPath: runtimeRoot.path,
            libraries: results,
            lwjglNatives: natives
        )
    }

    /// 单个库的探测：文件不存在 → missingFile；dlopen 失败 → dlopenFailed；成功 → 统计缺失符号后 dlclose。
    private static func loadStatus(
        for spec: GraphicsLibrarySpec,
        runtimeRoot: URL,
        fileManager: FileManager
    ) -> GraphicsLibraryLoadStatus {
        let url = runtimeRoot.appendingPathComponent(spec.relativePath)
        guard fileManager.fileExists(atPath: url.path) else {
            return .missingFile
        }
        guard let handle = url.path.withCString({ dlopen($0, RTLD_NOW | RTLD_LOCAL) }) else {
            let detail = staticDlError() ?? "dlerror 未返回可读信息"
            return .dlopenFailed(GraphicsBridgeCatalog.singleLine(detail, limit: 120))
        }
        var missing: [String] = []
        for symbol in spec.requiredSymbols {
            if dlsym(handle, symbol) == nil {
                missing.append(symbol)
            }
        }
        _ = dlclose(handle)
        let total = spec.requiredSymbols.count
        return .loaded(resolved: total - missing.count, total: total, missing: missing)
    }

    /// 取最近的 dlerror 文本（无错误返回 nil）。
    private static func staticDlError() -> String? {
        guard let pointer = dlerror() else { return nil }
        let message = String(cString: pointer)
        return message.isEmpty ? nil : message
    }
}
