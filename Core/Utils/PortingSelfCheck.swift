import Foundation

/// v0.3.0 启动器层移植自检（纯函数断言，无外部依赖）：
/// - UI 缩放六档映射（委托 `UIScale.assertions()`）；
/// - 摇杆上滑疾跑阈值 clamp / 键值回退（T-06）；
/// - 旧布局 JSON（缺 v0.3.0 新字段）可解码；
/// - 分享码往返与 FCL↔ZL 转换保留疾跑字段。
/// 结果沿用 `ThemeContrastAssertion` 承载，展示风格与主题页「对比度自检」一致。
enum PortingSelfCheck {
    static func assertions() -> [ThemeContrastAssertion] {
        var results: [ThemeContrastAssertion] = UIScale.assertions()

        func check(_ name: String, _ condition: Bool, _ detail: String = "") {
            results.append(ThemeContrastAssertion(name: name, passed: condition, detail: detail))
        }

        // 1. 疾跑阈值：区间内原样、越界夹紧、缺省 0.8。
        var layout = TouchLayout.blank
        layout.sprintThreshold = 0.35
        check(
            "疾跑阈值区间内原样返回",
            abs(layout.effectiveSprintThreshold - 0.35) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )
        layout.sprintThreshold = 0.05
        check(
            "疾跑阈值下限夹紧到 0.1",
            abs(layout.effectiveSprintThreshold - 0.1) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )
        layout.sprintThreshold = 1.5
        check(
            "疾跑阈值上限夹紧到 1.0",
            abs(layout.effectiveSprintThreshold - 1.0) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )
        layout.sprintThreshold = nil
        check(
            "疾跑阈值缺省回退 0.8",
            abs(layout.effectiveSprintThreshold - 0.8) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )

        // 2. 疾跑键值：空白回退 leftctrl，其余去空白小写。
        layout.sprintKeycode = ""
        check("疾跑键值空串回退 leftctrl", layout.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode, layout.effectiveSprintKeycode)
        layout.sprintKeycode = "   "
        check("疾跑键值纯空白回退 leftctrl", layout.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode, layout.effectiveSprintKeycode)
        layout.sprintKeycode = " F "
        check("疾跑键值去空白并小写", layout.effectiveSprintKeycode == "f", layout.effectiveSprintKeycode)
        layout.sprintKeycode = nil
        check("疾跑键值缺省回退 leftctrl", layout.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode, layout.effectiveSprintKeycode)

        // 3. 旧布局 JSON（无 sprintThreshold / sprintKeycode）仍可解码并回退默认。
        let legacyJSON = """
        {"canvasScale":1,"directionPads":[],"identifier":"legacy-layout","layoutName":"旧布局","schemaVersion":2,"sprintOnSwipe":true,"buttons":[]}
        """
        let legacy = try? TouchLayout.deserialize(Data(legacyJSON.utf8))
        check("旧布局 JSON（缺疾跑新字段）可解码", legacy != nil, legacy == nil ? "解码失败" : "已解码")
        let legacyThreshold = legacy?.effectiveSprintThreshold ?? -1
        check(
            "旧布局缺阈值时回退 0.8",
            abs(legacyThreshold - 0.8) < 0.0001,
            String(format: "%.2f", Double(legacyThreshold))
        )
        let legacyKeycode = legacy?.effectiveSprintKeycode ?? "nil"
        check(
            "旧布局缺键值时回退 leftctrl",
            legacy?.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode,
            legacyKeycode
        )

        // 4. 分享码往返保留疾跑字段。
        var shared = TouchLayout.blank
        shared.sprintThreshold = 0.4
        shared.sprintKeycode = "r"
        let code = LayoutShareCodec.shared.encode(shared)
        check("分享码编码非空", !code.isEmpty, "长度 \(code.count)")
        let decoded = try? LayoutShareCodec.shared.decode(code)
        let decodedThreshold = decoded?.effectiveSprintThreshold ?? -1
        check(
            "分享码往返保留疾跑阈值",
            abs(decodedThreshold - 0.4) < 0.0001,
            String(format: "%.2f", Double(decodedThreshold))
        )
        check(
            "分享码往返保留疾跑键值",
            decoded?.effectiveSprintKeycode == "r",
            decoded?.effectiveSprintKeycode ?? "nil"
        )

        // 5. FCL→ZL 转换保留疾跑字段（含阈值与键值）。
        let converted = LayoutShareCodec.shared.convertToZL(shared)
        check(
            "ZL 转换保留疾跑阈值",
            abs(converted.effectiveSprintThreshold - 0.4) < 0.0001,
            String(format: "%.2f", Double(converted.effectiveSprintThreshold))
        )
        check("ZL 转换保留疾跑键值", converted.effectiveSprintKeycode == "r", converted.effectiveSprintKeycode)

        // 6. v0.3.1 L-08：稳定快照回退纯函数 + 旧快照 JSON 兼容解码。
        var baseOptions = LaunchOptions.standard
        baseOptions.renderer = .metalGL
        baseOptions.heapMaximumMB = 2048
        let snapshot = LaunchSnapshot(
            identifier: "check-snapshot",
            profileIdentifier: "p1",
            capturedAt: Date(timeIntervalSince1970: 0),
            configurationBlob: Data(),
            rendererTag: "metalVulkan",
            note: "自检",
            renderer: "metalVulkan",
            heapMinimumMB: 512,
            heapMaximumMB: 4096,
            runtimeTag: "java-17",
            wantsJit: false,
            jvmTuningPreset: "lowMemory"
        )
        switch SnapshotRollback.apply(snapshot: snapshot, to: baseOptions) {
        case .success(let applied):
            check("快照回退写回渲染器", applied.options.renderer == .metalVulkan, applied.options.renderer.rawValue)
            check(
                "快照回退写回内存/运行时/JIT",
                applied.options.heapMaximumMB == 4096
                    && applied.options.heapMinimumMB == 512
                    && applied.options.runtimeTag == "java-17"
                    && applied.options.wantsJit == false,
                "max=\(applied.options.heapMaximumMB) runtime=\(applied.options.runtimeTag) jit=\(applied.options.wantsJit)"
            )
            check(
                "快照回退记录写回字段列表",
                applied.fieldLabels.count >= 5,
                applied.fieldLabels.joined(separator: ",")
            )
        case .failure(let error):
            check("快照回退写回渲染器", false, error.reason)
            check("快照回退写回内存/运行时/JIT", false, error.reason)
            check("快照回退记录写回字段列表", false, error.reason)
        }
        let emptySnapshot = LaunchSnapshot(identifier: "empty-snapshot", profileIdentifier: "p1")
        switch SnapshotRollback.apply(snapshot: emptySnapshot, to: baseOptions) {
        case .success:
            check("空快照回退明确失败", false, "不应成功")
        case .failure(let error):
            check("空快照回退明确失败", error.code == "SNAPSHOT_EMPTY", error.code)
        }
        let legacySnapshotJSON = """
        {"capturedAt":"2026-01-01T00:00:00Z","configurationBlob":"","identifier":"legacy-snapshot","note":"","profileIdentifier":"p1","rendererTag":"automatic"}
        """
        let legacySnapshotDecoder = JSONDecoder()
        legacySnapshotDecoder.dateDecodingStrategy = .iso8601
        let legacySnapshot = try? legacySnapshotDecoder.decode(LaunchSnapshot.self, from: Data(legacySnapshotJSON.utf8))
        check(
            "旧快照 JSON（缺 v0.3.1 新字段）仍可解码",
            legacySnapshot != nil && legacySnapshot?.identifier == "legacy-snapshot" && legacySnapshot?.renderer == nil,
            legacySnapshot == nil ? "解码失败" : "已解码"
        )

        // 7. v0.3.1 L-10：诊断报告纯函数（版本/结论/脱敏/截尾）。
        let report = DiagnosticsService.composeReport(
            versionText: "0.3.1（构建 32）",
            deviceModel: "iPhone",
            systemVersion: "15.0",
            conclusions: ["内存不足：调低最大堆"],
            logExcerpt: "line1\nline2 token=abc123",
            generatedAt: "2026-01-01T00:00:00Z"
        )
        check(
            "诊断报告包含版本与结论",
            report.contains("0.3.1（构建 32）") && report.contains("内存不足：调低最大堆"),
            "长度 \(report.count)"
        )
        check(
            "诊断报告脱敏凭据",
            !report.contains("abc123") && report.contains("[已脱敏]"),
            report.contains("abc123") ? "未脱敏" : "已脱敏"
        )
        let excerpt = DiagnosticsService.excerpt("a\nb\nc\nd", maxLines: 2)
        check("诊断日志只截取尾部 N 行", excerpt == "c\nd", excerpt.replacingOccurrences(of: "\n", with: "⏎"))

        // 8. v0.3.1 M-05：模组清单本地解析（fabric / forge toml / mcmod.info）。
        let fabricJSON = """
        {"schemaVersion":1,"id":"examplemod","version":"1.2.3","name":"Example Mod","description":"示例模组","depends":{"fabricloader":">=0.15.0","minecraft":"~1.20.1","fabric-api":">=0.92.0"}}
        """
        let fabricParsed = ModManifestParser.parseManifest(path: "fabric.mod.json", text: fabricJSON)
        check(
            "fabric.mod.json 解析 id/版本",
            fabricParsed?.modId == "examplemod" && fabricParsed?.version == "1.2.3",
            fabricParsed?.modId ?? "nil"
        )
        check(
            "fabric.mod.json 依赖过滤平台标识",
            fabricParsed?.requiredDependencies == ["fabric-api@>=0.92.0"],
            (fabricParsed?.requiredDependencies ?? []).joined(separator: ",")
        )
        let forgeToml = """
        modLoader="javafml"
        loaderVersion="[47,)"
        license="MIT"

        [[mods]]
        modId="jei"
        version="15.2.0.27"
        displayName="Just Enough Items"
        description='''
        JEI 示例描述
        '''

        [[dependencies.jei]]
        modId="minecraft"
        mandatory=true
        versionRange="[1.20.1,1.21)"

        [[dependencies.jei]]
        modId="some-api"
        mandatory=true
        versionRange="[2.0,)"

        [[dependencies.jei]]
        modId="optional-lib"
        mandatory=false
        versionRange="[1.0,)"
        """
        let tomlParsed = ModManifestParser.parseManifest(path: "META-INF/mods.toml", text: forgeToml)
        check(
            "mods.toml 解析 modId/名称/版本/多行描述",
            tomlParsed?.modId == "jei"
                && tomlParsed?.name == "Just Enough Items"
                && tomlParsed?.version == "15.2.0.27"
                && (tomlParsed?.description.contains("JEI 示例描述") ?? false),
            "\(tomlParsed?.modId ?? "nil") / \(tomlParsed?.version ?? "nil")"
        )
        check(
            "mods.toml 只保留必需依赖并过滤平台项",
            tomlParsed?.requiredDependencies == ["some-api@[2.0,)"],
            (tomlParsed?.requiredDependencies ?? []).joined(separator: ",")
        )
        let mcmodJSON = """
        [{"modid":"oldmod","name":"Old Mod","version":"1.0","description":"旧格式","dependencies":["forge","other-lib"]}]
        """
        let mcmodParsed = ModManifestParser.parseManifest(path: "mcmod.info", text: mcmodJSON)
        check(
            "mcmod.info 解析 id 与必需依赖",
            mcmodParsed?.modId == "oldmod" && mcmodParsed?.requiredDependencies == ["other-lib"],
            (mcmodParsed?.requiredDependencies ?? []).joined(separator: ",")
        )
        check(
            "未知清单内容返回 nil（不伪造）",
            ModManifestParser.parseManifest(path: "fabric.mod.json", text: "not json") == nil,
            "非法文本"
        )

        // 9. v0.3.1 V-13：Java 推荐判定纯函数。
        let javaOK = JavaRecommendationService.shared.evaluate(targetVersion: "1.20.1", configuredMajor: 17)
        check(
            "Java 推荐：1.20.1 需 17 且已配置满足",
            javaOK.requiredMajor == 17 && javaOK.isSatisfied && !javaOK.hasWarning,
            javaOK.summary
        )
        let javaBad = JavaRecommendationService.shared.evaluate(targetVersion: "1.21", configuredMajor: 17)
        check(
            "Java 推荐：1.21 需 21 且配置 17 给警告",
            javaBad.requiredMajor == 21 && !javaBad.isSatisfied && javaBad.hasWarning,
            javaBad.summary
        )
        let javaUnset = JavaRecommendationService.shared.evaluate(targetVersion: "1.16.5", configuredMajor: nil)
        check(
            "Java 推荐：未配置主版本仅给推荐值",
            javaUnset.requiredMajor == 8 && javaUnset.configuredMajor == nil && !javaUnset.hasWarning,
            javaUnset.summary
        )

        // 10. v0.3.1 W-01：level.dat NBT 解析（手工构造最小 NBT）、gzip 非法输入与回退。
        var nbt: [UInt8] = []
        func appendString(_ value: String) {
            let bytes = Array(value.utf8)
            nbt.append(UInt8((bytes.count >> 8) & 0xFF))
            nbt.append(UInt8(bytes.count & 0xFF))
            nbt.append(contentsOf: bytes)
        }
        func appendInt(_ value: Int32) {
            nbt.append(UInt8(truncatingIfNeeded: value >> 24))
            nbt.append(UInt8(truncatingIfNeeded: value >> 16))
            nbt.append(UInt8(truncatingIfNeeded: value >> 8))
            nbt.append(UInt8(truncatingIfNeeded: value))
        }
        nbt.append(10)
        appendString("")
        nbt.append(10)
        appendString("Data")
        nbt.append(8)
        appendString("LevelName")
        appendString("测试世界")
        nbt.append(3)
        appendString("DataVersion")
        appendInt(3465)
        nbt.append(1)
        appendString("Difficulty")
        nbt.append(2)
        nbt.append(10)
        appendString("Version")
        nbt.append(8)
        appendString("Name")
        appendString("1.20.1")
        nbt.append(0)
        nbt.append(0)
        nbt.append(0)
        let parsedNBT = WorldScanner.parseLevelDat(Data(nbt))
        check(
            "level.dat NBT 解析世界名与数据版本",
            parsedNBT?.worldName == "测试世界" && parsedNBT?.dataVersion == 3465,
            "name=\(parsedNBT?.worldName ?? "nil") dataVersion=\(parsedNBT?.dataVersion.map { String($0) } ?? "nil")"
        )
        check(
            "level.dat NBT 解析版本名与难度",
            parsedNBT?.minecraftVersion == "1.20.1" && parsedNBT?.difficulty == 2,
            "version=\(parsedNBT?.minecraftVersion ?? "nil") difficulty=\(parsedNBT?.difficulty ?? -1)"
        )
        check("非法 level.dat 返回 nil", WorldScanner.parseLevelDat(Data([0x00, 0x01, 0x02, 0x03])) == nil, "非 NBT 输入")
        check("非法 gzip 返回 nil", WorldScanner.gunzip(Data([0x1F, 0x8B, 0x08, 0x00])) == nil, "截断输入")
        let resolvedUnknown = WorldScanner.resolveDisplay(folderName: "World1", summary: nil, levelDatPresent: true)
        check(
            "level.dat 解析失败回退目录名",
            resolvedUnknown.name == "World1" && resolvedUnknown.source == "目录名",
            "\(resolvedUnknown.name)/\(resolvedUnknown.source)"
        )
        check(
            "DataVersion 3465 映射 1.20.1",
            WorldScanner.minecraftVersion(dataVersion: 3465) == "1.20.1",
            WorldScanner.minecraftVersion(dataVersion: 3465)
        )

        return results
    }
}
