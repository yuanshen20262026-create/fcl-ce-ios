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

        // 11. v0.3.2：gzip/NBT 往返、游戏规则逻辑、资源包/光影扫描、渲染器规则、日志尾部、Keychain JSON。

        // 11.1 gzip 往返 + CRC32 标准向量（不依赖 Keychain / 文件系统）。
        let gzipSource = Data("FCL-CE level.dat 自检 0123456789".utf8)
        let gzipped = GzipCodec.gzip(gzipSource)
        let gzipHeaderBytes: [UInt8] = gzipped.map { Array($0.prefix(3)) } ?? []
        check(
            "gzip 压缩产出 RFC1952 头（1F 8B 08）",
            gzipped != nil && gzipHeaderBytes == [0x1F, 0x8B, 0x08],
            gzipped.map { "\($0.count) 字节" } ?? "nil"
        )
        let gzipRoundTrip = gzipped.flatMap { GzipCodec.gunzip($0) }
        check(
            "gzip 压缩→解压往返还原原文",
            gzipRoundTrip == gzipSource,
            "原文 \(gzipSource.count) 字节"
        )
        check(
            "CRC32 标准向量 123456789 == 0xCBF43926",
            GzipCodec.crc32(Data("123456789".utf8)) == 0xCBF43926,
            String(format: "0x%08X", GzipCodec.crc32(Data("123456789".utf8)))
        )

        // 11.2 NBT 序列化→解析往返（12 类标签 + 未知键 + 顺序）。
        let nbtTestDocument = NBTDocument(
            rootName: "FCLCE",
            root: [
                NBTEntry(name: "Data", value: .compound([
                    NBTEntry(name: "LevelName", value: .string("规则世界")),
                    NBTEntry(name: "DataVersion", value: .int(3465)),
                    NBTEntry(name: "Difficulty", value: .byte(2)),
                    NBTEntry(name: "ShortValue", value: .short(-12)),
                    NBTEntry(name: "LongValue", value: .long(9_000_000_000)),
                    NBTEntry(name: "FloatValue", value: .float(1.5)),
                    NBTEntry(name: "DoubleValue", value: .double(2.25)),
                    NBTEntry(name: "ByteArray", value: .byteArray([1, 2, 3])),
                    NBTEntry(name: "IntArray", value: .intArray([-1, 2])),
                    NBTEntry(name: "LongArray", value: .longArray([5, -6])),
                    NBTEntry(name: "ListValue", value: .list(elementType: 8, items: [.string("a"), .string("b")])),
                    NBTEntry(name: "GameRules", value: .compound([
                        NBTEntry(name: "doDaylightCycle", value: .string("true")),
                        NBTEntry(name: "customUnknown", value: .string("42")),
                        NBTEntry(name: "customByte", value: .byte(7))
                    ]))
                ])),
                NBTEntry(name: "OrderCheck", value: .string("last"))
            ]
        )
        let nbtBytes = NBTCodec.serialize(nbtTestDocument)
        let reparsedNBT = NBTCodec.parse(nbtBytes)
        check("NBT 序列化→解析往返（12 类标签）", reparsedNBT == nbtTestDocument, "\(nbtBytes.count) 字节")
        check(
            "NBT 往返后再次序列化字节一致",
            reparsedNBT.map { NBTCodec.serialize($0) } == nbtBytes,
            reparsedNBT == nil ? "解析失败" : "字节一致"
        )
        let nbtKeyOrder = reparsedNBT?.root.map { $0.name } ?? []
        check("NBT 保留 Compound 条目顺序", nbtKeyOrder == ["Data", "OrderCheck"], nbtKeyOrder.joined(separator: ","))
        check("非法 NBT 返回 nil", NBTCodec.parse(Data([0x00, 0x01, 0x02, 0x03])) == nil, "非 NBT 输入")

        // 11.3 游戏规则纯逻辑（布尔解析/翻转、整数校验、类型推断）。
        check("内置游戏规则表 45 条", GameRulesService.rules.count == 45, "\(GameRulesService.rules.count)")
        check(
            "布尔解析容错大小写与空白",
            GameRulesService.parseBoolean(" TRUE ") == true
                && GameRulesService.parseBoolean("false") == false
                && GameRulesService.parseBoolean("maybe") == nil
                && GameRulesService.parseBoolean(nil) == nil,
            "TRUE / false / maybe / nil"
        )
        check(
            "布尔翻转与格式化",
            GameRulesService.formatBoolean(true) == "true"
                && GameRulesService.formatBoolean(false) == "false"
                && GameRulesService.toggledBoolean("true", defaultValue: "true") == "false"
                && GameRulesService.toggledBoolean("bad", defaultValue: "false") == "true",
            "true→false / 非法值按默认翻转"
        )
        let randomTickDefinition = GameRulesService.rulesById["randomTickSpeed"] ?? GameRuleDefinition(
            id: "randomTickSpeed", type: .integer, defaultValue: "3", minValue: 0, maxValue: 0, group: .timeWeather, displayName: "随机刻速度"
        )
        let intEmpty = GameRulesService.validateInteger("  ", definition: randomTickDefinition)
        let intNotInt = GameRulesService.validateInteger("12a", definition: randomTickDefinition)
        let intOutOfRange = GameRulesService.validateInteger("70000", definition: randomTickDefinition)
        let intValid = GameRulesService.validateInteger("64", definition: randomTickDefinition)
        check("整数校验：空串拒绝", intEmpty.error == .empty && !intEmpty.isValid && intEmpty.value == nil, intEmpty.error.rawValue)
        check("整数校验：非整数拒绝", intNotInt.error == .notInteger && intNotInt.value == nil, intNotInt.error.rawValue)
        check("整数校验：超出规则范围拒绝", intOutOfRange.error == .outOfRange && intOutOfRange.value == 70000, "\(intOutOfRange.value ?? -1)")
        check("整数校验：合法值通过", intValid.error == .none && intValid.isValid && intValid.value == 64, "\(intValid.value ?? -1)")
        check(
            "未知规则值类型推断",
            GameRulesService.inferType("true") == .boolean
                && GameRulesService.inferType(" 42 ") == .integer
                && GameRulesService.inferType("abc") == nil,
            "true / 42 / abc"
        )

        // 11.4 世界 GameRules 提取 / 写回保留未知键与顺序 / 空态判定。
        let rulesDocument = NBTDocument(rootName: "", root: [
            NBTEntry(name: "Data", value: .compound([
                NBTEntry(name: "LevelName", value: .string("规则世界")),
                NBTEntry(name: "GameRules", value: .compound([
                    NBTEntry(name: "doDaylightCycle", value: .string("true")),
                    NBTEntry(name: "customUnknown", value: .string("42")),
                    NBTEntry(name: "customByte", value: .byte(7))
                ]))
            ]))
        ])
        let extractedRules = GameRulesService.extract(from: rulesDocument)
            ?? GameRulesService.WorldGameRules(document: rulesDocument)
        check(
            "提取 Data.GameRules 值、未知键与非字符串标签",
            extractedRules.hasGameRules
                && extractedRules.worldName == "规则世界"
                && extractedRules.values["doDaylightCycle"] == "true"
                && extractedRules.unknownKeys == ["customUnknown"]
                && extractedRules.preservedNonStringKeys == ["customByte"],
            "未知键=\(extractedRules.unknownKeys.joined(separator: ",")) 保留=\(extractedRules.preservedNonStringKeys.joined(separator: ","))"
        )
        let updatedDocument = GameRulesService.apply(
            changes: ["keepInventory": "true", "customUnknown": "43"],
            to: extractedRules
        )
        let updatedRules = GameRulesService.extract(from: updatedDocument)
            ?? GameRulesService.WorldGameRules(document: updatedDocument)
        check(
            "写回只替换目标 StringTag 且保留未知键",
            updatedRules.values["keepInventory"] == "true"
                && updatedRules.values["customUnknown"] == "43"
                && updatedRules.values["doDaylightCycle"] == "true"
                && updatedRules.preservedNonStringKeys == ["customByte"],
            "keepInventory=\(updatedRules.values["keepInventory"] ?? "nil")"
        )
        let updatedGameRulesEntries = NBTCodec.compoundEntries(
            named: "GameRules",
            in: NBTCodec.compoundEntries(named: "Data", in: updatedDocument.root) ?? []
        ) ?? []
        let updatedKeyOrder = updatedGameRulesEntries.map { $0.name }
        check(
            "写回保留原有键顺序并在末尾追加新键",
            updatedKeyOrder == ["doDaylightCycle", "customUnknown", "customByte", "keepInventory"],
            updatedKeyOrder.joined(separator: ",")
        )
        let rulesGzip = GzipCodec.gzip(NBTCodec.serialize(updatedDocument))
        let rulesUnzipped = rulesGzip.flatMap { GzipCodec.gunzip($0) }
        check(
            "游戏规则写回后 gzip 往返 NBT 一致",
            rulesUnzipped.flatMap { NBTCodec.parse($0) } == updatedDocument,
            rulesGzip.map { "\($0.count) 字节" } ?? "gzip 失败"
        )
        check(
            "规则变更集校验（非法布尔/整数报错、合法通过）",
            !GameRulesService.validate(changes: ["pvp": "maybe"]).isEmpty
                && !GameRulesService.validate(changes: ["randomTickSpeed": "99999"]).isEmpty
                && !GameRulesService.validate(changes: ["unknownKey": "abc"]).isEmpty
                && GameRulesService.validate(changes: ["pvp": "false", "randomTickSpeed": "12"]).isEmpty,
            "maybe / 99999 / abc / 合法"
        )
        let noGameRulesDocument = NBTDocument(rootName: "", root: [
            NBTEntry(name: "Data", value: .compound([NBTEntry(name: "LevelName", value: .string("无规则"))]))
        ])
        let noGameRules = GameRulesService.extract(from: noGameRulesDocument)
            ?? GameRulesService.WorldGameRules(document: noGameRulesDocument)
        check(
            "缺少 Data.GameRules 判定为空态",
            noGameRules.hasGameRules == false && noGameRules.values.isEmpty,
            "hasGameRules=\(noGameRules.hasGameRules)"
        )
        check("缺少 Data 复合标签返回 nil", GameRulesService.extract(from: NBTDocument(rootName: "", root: [])) == nil, "无 Data")

        // 11.5 资源包 pack.mcmeta 解析 + 旧 JSON 兼容。
        let metaString = ResourcePackScanner.parseMCMeta(Data("{\"pack\":{\"pack_format\":15,\"description\":\"原版增强\"}}".utf8))
        check(
            "pack.mcmeta 解析 pack_format 与字符串描述",
            metaString?.packFormat == 15 && metaString?.description == "原版增强",
            metaString?.description ?? "nil"
        )
        let metaText = ResourcePackScanner.parseMCMeta(Data("{\"pack\":{\"pack_format\":34,\"description\":{\"text\":\"纹理包\"}}}".utf8))
        check(
            "pack.mcmeta 对象描述取 text",
            metaText?.packFormat == 34 && metaText?.description == "纹理包",
            metaText?.description ?? "nil"
        )
        let metaTranslate = ResourcePackScanner.parseMCMeta(Data("{\"pack\":{\"pack_format\":8,\"description\":{\"translate\":\"pack.foo\"}}}".utf8))
        check("pack.mcmeta 对象描述回退 translate", metaTranslate?.description == "pack.foo", metaTranslate?.description ?? "nil")
        check("非法 pack.mcmeta 返回 nil", ResourcePackScanner.parseMCMeta(Data("not json".utf8)) == nil, "非 JSON")
        let legacyPackJSON = """
        {"displayName":"旧资源包","fileName":"old.zip","fileSize":1024,"identifier":"p-old","isEnabled":false,"isFavorite":false,"sourceTag":"索引","versionLabel":"1.0"}
        """
        let legacyPack = try? JSONDecoder().decode(ResourcePack.self, from: Data(legacyPackJSON.utf8))
        check(
            "旧资源包 JSON（缺 v0.3.2 新字段）可解码并保留 isEnabled",
            legacyPack != nil && legacyPack?.isEnabled == false && legacyPack?.packFormat == nil && legacyPack?.isDirectory == nil,
            legacyPack == nil ? "解码失败" : "已解码"
        )

        // 11.6 光影包判定（shaders 目录 / iris / optifine / profile 名）。
        let shaderIris = ShaderPackScanner.analyze(
            entryNames: ["shaders/", "shaders/iris.properties", "shaders/lang/zh_cn.lang"],
            propertiesText: "profile.0=Iris 示例\n",
            langText: "profile.1=梦幻光影\n"
        )
        check(
            "光影判定：识别 shaders 目录与 iris 特性",
            shaderIris.hasShaders && shaderIris.features.contains("iris") && shaderIris.note.contains("Iris"),
            shaderIris.note
        )
        check("光影判定：读取 profile.* 展示名", shaderIris.profileName == "梦幻光影", shaderIris.profileName)
        let shaderOptifine = ShaderPackScanner.analyze(
            entryNames: ["shaders.properties"],
            propertiesText: "optifine=true\n",
            langText: ""
        )
        check(
            "光影判定：OptiFine 风格提示",
            shaderOptifine.hasShaders && shaderOptifine.features.contains("optifine") && shaderOptifine.note.contains("OptiFine"),
            shaderOptifine.note
        )
        let shaderInvalid = ShaderPackScanner.analyze(entryNames: ["readme.txt"], propertiesText: "", langText: "")
        check(
            "光影判定：无 shaders 目录标未发现",
            !shaderInvalid.hasShaders && shaderInvalid.note.contains("未发现 shaders 目录"),
            shaderInvalid.note
        )
        let legacyShaderJSON = """
        {"compatibilityNote":"旧提示","displayName":"旧光影","fileName":"old-shader.zip","fileSize":2048,"identifier":"s-old","isEnabled":true,"sourceTag":"索引"}
        """
        let legacyShader = try? JSONDecoder().decode(ShaderPack.self, from: Data(legacyShaderJSON.utf8))
        check(
            "旧光影 JSON（缺 v0.3.2 新字段）可解码并保留 isEnabled",
            legacyShader != nil && legacyShader?.isEnabled == true && legacyShader?.isDirectory == nil,
            legacyShader == nil ? "解码失败" : "已解码"
        )

        // 11.7 渲染器兼容规则（解析 / 命中 / 未知渲染器回退）。
        let rendererJSON = "{\"renderer\":\"metalGL\",\"note\":\"兼容\",\"recommended\":true}"
        let partialRule = try? JSONDecoder().decode(RendererCompatRule.self, from: Data(rendererJSON.utf8))
        check(
            "渲染器规则解析（缺可选字段用默认值）",
            partialRule?.renderer == "metalGL" && partialRule?.recommended == true && partialRule?.minIOS == nil,
            partialRule?.note ?? "nil"
        )
        check("渲染器内置兜底规则 6 条", RendererCompatRules.fallbackRules.count == 6, "\(RendererCompatRules.fallbackRules.count)")
        let ruleRendererIDs = Set(RendererCompatRules.fallbackRules.map { $0.renderer })
        let knownRendererIDs = Set(LaunchOptions.RendererChoice.allCases.map { $0.rawValue })
            .union(Set(RendererBackend.allCases.map { $0.rawValue }))
        check(
            "渲染器规则 id 均来自现有渲染器枚举（不造新 id）",
            ruleRendererIDs.isSubset(of: knownRendererIDs),
            ruleRendererIDs.sorted().joined(separator: ",")
        )
        let matchedRenderer = RendererCompatRules.match(rendererId: "automatic", rules: RendererCompatRules.fallbackRules)
        check(
            "渲染器规则命中 automatic 且标记推荐",
            matchedRenderer.rule != nil && matchedRenderer.recommended && matchedRenderer.note.contains("策略层"),
            matchedRenderer.source
        )
        let unknownRenderer = RendererCompatRules.match(rendererId: "unknown-renderer", rules: RendererCompatRules.fallbackRules)
        check(
            "未知渲染器回退无规则默认策略",
            unknownRenderer.rule == nil && unknownRenderer.source == "none" && unknownRenderer.note == "无规则，按默认策略",
            unknownRenderer.note
        )

        // 11.8 日志尾部增量读取（偏移推进 / 截断回退 / 无新增）。
        let tailData1 = Data("line1\nline2\n".utf8)
        let tailFirst = LogTailReader.readNewLines(from: tailData1, offset: 0)
        check(
            "日志尾部读取：从头读两行并推进偏移",
            tailFirst.lines == ["line1", "line2"]
                && tailFirst.newOffset == UInt64(tailData1.count)
                && !tailFirst.truncated,
            "offset=\(tailFirst.newOffset)"
        )
        let tailData2 = Data("line1\nline2\nline3\n".utf8)
        let tailSecond = LogTailReader.readNewLines(from: tailData2, offset: tailFirst.newOffset)
        check(
            "日志尾部读取：从偏移增量只返回新增行",
            tailSecond.lines == ["line3"]
                && tailSecond.newOffset == UInt64(tailData2.count)
                && !tailSecond.truncated,
            tailSecond.lines.joined(separator: ",")
        )
        let tailTruncated = LogTailReader.readNewLines(from: Data("reset\n".utf8), offset: 9999)
        check(
            "日志尾部读取：偏移越界视为截断并从头读",
            tailTruncated.truncated && tailTruncated.lines == ["reset"] && tailTruncated.newOffset == 6,
            "truncated=\(tailTruncated.truncated)"
        )
        let tailNoNew = LogTailReader.readNewLines(from: tailData2, offset: UInt64(tailData2.count))
        check(
            "日志尾部读取：无新增返回空行集",
            tailNoNew.lines.isEmpty && tailNoNew.newOffset == UInt64(tailData2.count),
            "空"
        )

        // 11.9 Keychain 持久化纯函数（不调用任何 SecItem 接口）。
        let secretToken = "SECRET-ACCESS-TOKEN-0xDEADBEEF"
        let keychainAccount = Account(
            identifier: "acc-keychain",
            playerName: "Steve",
            kind: .offline,
            accessToken: secretToken,
            tokenExpiresAt: Date(timeIntervalSince1970: 0)
        )
        let sanitizedAccounts = AccountStore.sanitizedForPersistence([keychainAccount], keychainBacked: ["acc-keychain"])
        let sanitizedJSON = (try? JSONEncoder().encode(sanitizedAccounts))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        check(
            "已迁移账户 JSON 序列化不含明文令牌",
            !sanitizedJSON.isEmpty && !sanitizedJSON.contains(secretToken) && sanitizedAccounts.first?.accessToken == "",
            "JSON 长度 \(sanitizedJSON.count)"
        )
        let fallbackAccounts = AccountStore.sanitizedForPersistence([keychainAccount], keychainBacked: [])
        let fallbackJSON = (try? JSONEncoder().encode(fallbackAccounts))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        check(
            "Keychain 不可用回退：未迁移账户保留明文（边界）",
            fallbackJSON.contains(secretToken),
            "回退 JSON 含令牌"
        )
        let legacyAccountJSON = """
        {"identifier":"acc-legacy","playerName":"Alex","kind":"offline","accessToken":"legacy-plain-token","tokenExpiresAt":"2026-01-01T00:00:00Z"}
        """
        let legacyAccountDecoder = JSONDecoder()
        legacyAccountDecoder.dateDecodingStrategy = .iso8601
        let legacyAccount = try? legacyAccountDecoder.decode(Account.self, from: Data(legacyAccountJSON.utf8))
        check(
            "旧账户 JSON（含明文令牌）可解码以支持自动迁移",
            legacyAccount != nil && legacyAccount?.accessToken == "legacy-plain-token" && legacyAccount?.identifier == "acc-legacy",
            legacyAccount == nil ? "解码失败" : "已解码"
        )

        // 12. v0.3.3 多人联机（红石节点/隧道 + 公网地址解析/失败诊断 + 端口探测 + 陶瓦状态机）纯函数断言。

        // 12.1 节点地址规范化（对齐安卓 HongshiRelay.normalizeNode + 端口校验）
        check(
            "节点规范化：无端口补默认 4396",
            HongshiNodeService.normalizeNode("hongshi.site") == "hongshi.site:4396",
            HongshiNodeService.normalizeNode("hongshi.site") ?? "nil"
        )
        check(
            "节点规范化：去 http:// 前缀与路径",
            HongshiNodeService.normalizeNode("http://hongshi.site/api/server/list") == "hongshi.site:4396",
            HongshiNodeService.normalizeNode("http://hongshi.site/api/server/list") ?? "nil"
        )
        check(
            "节点规范化：保留显式端口并去 https:// 前缀与查询串",
            HongshiNodeService.normalizeNode("https://relay.example.com:8080/x?y=1") == "relay.example.com:8080",
            HongshiNodeService.normalizeNode("https://relay.example.com:8080/x?y=1") ?? "nil"
        )
        check(
            "节点规范化：空白输入返回 nil",
            HongshiNodeService.normalizeNode("   ") == nil,
            "nil"
        )
        check(
            "节点规范化：端口 0 / 超界 / 非数字均非法",
            HongshiNodeService.normalizeNode("hongshi.site:0") == nil
                && HongshiNodeService.normalizeNode("hongshi.site:65536") == nil
                && HongshiNodeService.normalizeNode("hongshi.site:abc") == nil,
            "非法端口均返回 nil"
        )

        // 12.2 官方节点列表 JSON 解析与回退（对齐安卓 fetchNodes 的 mapTypeOf 映射）
        let officialJSON = #"{"广州": "gz.hongshi.site", "备用": "cn.hongshi.site:4396", "空值": "   ", "非字符串": 12}"#
        let officialNodes = HongshiNodeService.parseOfficialNodes(Data(officialJSON.utf8))
        check(
            "官方节点解析：有效条目 2 个且端口补默认 4396",
            officialNodes.count == 2
                && officialNodes.contains { $0.displayName == "广州" && $0.host == "gz.hongshi.site" && $0.port == 4396 && $0.kind == .official }
                && officialNodes.contains { $0.displayName == "备用" && $0.host == "cn.hongshi.site" && $0.port == 4396 },
            "解析 \(officialNodes.count) 个"
        )
        check(
            "官方节点解析：非法 JSON 返回空",
            HongshiNodeService.parseOfficialNodes(Data("not-json".utf8)).isEmpty,
            "空"
        )
        check(
            "官方节点解析：全部空地址返回空",
            HongshiNodeService.parseOfficialNodes(Data(#"{"a": " ", "b": ""}"#.utf8)).isEmpty,
            "空"
        )
        let fallbackOutcome = HongshiNodeService.resolveNodes(responseData: nil)
        check(
            "官方节点回退：响应缺失 → 内置种子 2 个（hongshi.site / cn.hongshi.site）",
            fallbackOutcome.source == .seedFallback
                && fallbackOutcome.nodes.count == 2
                && fallbackOutcome.nodes.contains { $0.host == "hongshi.site" && $0.port == 4396 && $0.kind == .seed }
                && fallbackOutcome.nodes.contains { $0.host == "cn.hongshi.site" && $0.port == 4396 && $0.kind == .seed },
            fallbackOutcome.source.rawValue
        )
        let officialOutcome = HongshiNodeService.resolveNodes(responseData: Data(#"{"广州":"gz.hongshi.site"}"#.utf8))
        check(
            "官方节点裁决：有效响应优先于种子",
            officialOutcome.source == .official
                && officialOutcome.nodes.count == 1
                && officialOutcome.nodes.first?.host == "gz.hongshi.site",
            officialOutcome.source.rawValue
        )
        let latencyInput = [
            RelayNode(identifier: "slow", host: "a.example", port: 4396, kind: .official, latencyMs: -1, isAvailable: false, displayName: "A"),
            RelayNode(identifier: "fast", host: "b.example", port: 4396, kind: .official, latencyMs: 40, isAvailable: true, displayName: "B"),
            RelayNode(identifier: "mid", host: "c.example", port: 4396, kind: .official, latencyMs: 120, isAvailable: true, displayName: "C"),
            RelayNode(identifier: "slow2", host: "d.example", port: 4396, kind: .official, latencyMs: -1, isAvailable: false, displayName: "D")
        ]
        let sortedLatency = HongshiNodeService.sortByLatency(latencyInput).map { $0.identifier }
        check(
            "节点排序：延迟升序且不可达排后不丢弃",
            sortedLatency == ["fast", "mid", "slow", "slow2"],
            sortedLatency.joined(separator: ",")
        )
        let legacyNodes = [
            RelayNode(identifier: "seed-primary", host: "relay.fclce.example", port: 25565, kind: .seed, displayName: "社区主节点（示例）"),
            RelayNode(identifier: "custom-1", host: "my.relay.example", port: 4396, kind: .custom, displayName: "我的节点")
        ]
        let migratedNodes = RelayNodeStore.migrateLegacyNodes(legacyNodes)
        check(
            "节点迁移：移除旧示例节点并补齐真实种子，保留自定义",
            !migratedNodes.contains { $0.host == "relay.fclce.example" }
                && migratedNodes.contains { $0.host == "my.relay.example" && $0.kind == .custom }
                && migratedNodes.contains { $0.host == "hongshi.site" && $0.port == 4396 && $0.kind == .seed }
                && migratedNodes.contains { $0.host == "cn.hongshi.site" && $0.port == 4396 && $0.kind == .seed },
            "迁移后 \(migratedNodes.count) 个节点"
        )

        // 12.3 红石隧道控制层（启动参数 / 校验 / 状态语义）
        let expectedArgs = ["-t", "hongshi.site:4396", "-p", "25565", "--game-host", "127.0.0.1"]
        let launchArgs = HongshiTunnelService.launchArguments(node: "hongshi.site:4396", port: 25565)
        check(
            "红石启动参数：对齐安卓 -t/-p/--game-host 127.0.0.1",
            launchArgs == expectedArgs,
            launchArgs.joined(separator: " ")
        )
        let sampleNode = RelayNode(
            identifier: "seed-primary",
            host: "hongshi.site",
            port: 4396,
            kind: .seed,
            displayName: "官方 (hongshi.site)"
        )
        var nilNodeRejected = false
        if case .invalid = HongshiTunnelService.checkLaunch(node: nil, portText: "25565") { nilNodeRejected = true }
        check("红石启动校验：未选节点 → 不通过", nilNodeRejected, "未选节点")
        var emptyPortRejected = false
        if case .invalid = HongshiTunnelService.checkLaunch(node: sampleNode, portText: "  ") { emptyPortRejected = true }
        var outOfRangePortRejected = false
        if case .invalid = HongshiTunnelService.checkLaunch(node: sampleNode, portText: "65536") { outOfRangePortRejected = true }
        check(
            "红石启动校验：空端口与越界端口均不通过",
            emptyPortRejected && outOfRangePortRejected,
            "空/越界端口校验"
        )
        var readyOK = false
        if case .ready(let readyNode, let readyPort) = HongshiTunnelService.checkLaunch(node: sampleNode, portText: " 25565 ") {
            readyOK = readyNode == "hongshi.site:4396" && readyPort == 25565
        }
        check("红石启动校验：合法节点 + 端口通过并归一化地址", readyOK, "ready")
        let idleTunnelState = HongshiTunnelState.idle
        let startingTunnelState = HongshiTunnelState.starting
        let runningTunnelState = HongshiTunnelState.running(address: "hongshi.site:25599")
        let failedTunnelState = HongshiTunnelState.failed(reason: "节点超时")
        check(
            "红石状态语义：starting/running 为活动态，failed 为失败态，公网地址入状态行",
            !idleTunnelState.isActive && startingTunnelState.isActive && runningTunnelState.isActive
                && !runningTunnelState.isBlocking && failedTunnelState.isBlocking && !failedTunnelState.isActive
                && runningTunnelState.summary.contains("hongshi.site:25599"),
            runningTunnelState.summary
        )

        // 12.3.1 红石主机侧线协议（纯函数断言）
        let controlJSON = "{\"event\":\"create_tunnel\",\"mode\":\"frp:tcp\"}"
        let controlFrame = HongshiWireProtocol.encodeControlMessage(controlJSON)
        check(
            "红石线协议：控制消息 = UTF-8 JSON + 0x00 终止符",
            controlFrame.last == 0x00
                && String(data: Data(controlFrame.dropLast()), encoding: .utf8) == controlJSON,
            "\(controlFrame.count) 字节"
        )
        let jsonA = "{\"event\":\"heartbeat\"}"
        let jsonB = "{\"event\":\"unknown\"}"
        let frameA = HongshiWireProtocol.encodeControlMessage(jsonA)
        let frameB = HongshiWireProtocol.encodeControlMessage(jsonB)
        var stickyParser = HongshiFrameParser()
        let stickyFrames = stickyParser.append(frameA + frameB)
        check(
            "红石分帧器：一次收到粘包两帧可按 0x00 拆出",
            stickyFrames.count == 2
                && stickyFrames[0] == Data(frameA.dropLast())
                && stickyFrames[1] == Data(frameB.dropLast())
                && stickyParser.bufferedByteCount == 0,
            "\(stickyFrames.count) 帧"
        )
        var splitParser = HongshiFrameParser()
        let splitFirst = splitParser.append(Data(frameA.prefix(5)))
        let splitSecond = splitParser.append(Data(frameA.dropFirst(5)) + frameB + Data([0x00]))
        check(
            "红石分帧器：拆包重装并跳过连续空帧",
            splitFirst.isEmpty
                && splitSecond.count == 2
                && splitSecond[0] == Data(frameA.dropLast())
                && splitSecond[1] == Data(frameB.dropLast())
                && splitParser.bufferedByteCount == 0,
            "首段 \(splitFirst.count) 帧 / 次段 \(splitSecond.count) 帧"
        )
        let okTunnelJSON = Data("{\"state\":200,\"port\":25599,\"uuid\":\"11111111-1111-1111-1111-111111111111\"}".utf8)
        switch HongshiWireProtocol.parseTunnelResponse(okTunnelJSON) {
        case .success(let response):
            check(
                "create_tunnel 响应解析：state=200 提取 port/uuid",
                response.state == 200 && response.port == 25599
                    && response.uuid == "11111111-1111-1111-1111-111111111111"
                    && response.isAccepted,
                "\(response.port ?? -1) / \(response.uuid ?? "nil")"
            )
        case .failure(let error):
            check("create_tunnel 响应解析：state=200 提取 port/uuid", false, "\(error)")
        }
        switch HongshiWireProtocol.parseTunnelResponse(Data("{\"state\":403,\"error\":\"quota\"}".utf8)) {
        case .success(let response):
            check(
                "create_tunnel 响应解析：state!=200 视为拒绝并保留错误信息",
                response.state == 403 && response.port == nil && response.uuid == nil
                    && !response.isAccepted && response.errorMessage == "quota",
                "state=\(response.state)"
            )
        case .failure(let error):
            check("create_tunnel 响应解析：state!=200 视为拒绝并保留错误信息", false, "\(error)")
        }
        func isMissingField(_ result: Result<HongshiTunnelResponse, HongshiWireError>, _ field: String) -> Bool {
            if case .failure(let error) = result, error == .missingField(field) { return true }
            return false
        }
        let missingPortResult = HongshiWireProtocol.parseTunnelResponse(Data("{\"state\":200,\"uuid\":\"u-1\"}".utf8))
        let missingUUIDResult = HongshiWireProtocol.parseTunnelResponse(Data("{\"state\":200,\"port\":25599}".utf8))
        check(
            "create_tunnel 响应解析：缺 port/uuid 返回明确缺字段错误",
            isMissingField(missingPortResult, "port") && isMissingField(missingUUIDResult, "uuid"),
            "缺字段"
        )
        var invalidJSONRejected = false
        if case .failure(let error) = HongshiWireProtocol.parseTunnelResponse(Data("not-json".utf8)),
           error == .invalidJSON {
            invalidJSONRejected = true
        }
        check("create_tunnel 响应解析：非法 JSON 明确失败", invalidJSONRejected, "invalidJSON")
        let joinerEvent = HongshiWireProtocol.parseControlEvent(
            Data("{\"event\":\"new_joiner\",\"join_id\":\"join-1\",\"address\":\"198.51.100.7:45678\"}".utf8)
        )
        check(
            "控制事件解析：new_joiner 提取 join_id 与 address",
            joinerEvent == .newJoiner(joinId: "join-1", address: "198.51.100.7:45678"),
            "new_joiner"
        )
        let heartbeatEvent = HongshiWireProtocol.parseControlEvent(Data("{\"event\":\"heartbeat\"}".utf8))
        let unknownEvent = HongshiWireProtocol.parseControlEvent(Data("{\"event\":\"something_else\"}".utf8))
        check(
            "控制事件解析：heartbeat、未知事件与非法 JSON 归为忽略态",
            heartbeatEvent == .heartbeat
                && unknownEvent == .unknown(event: "something_else")
                && HongshiWireProtocol.parseControlEvent(Data("not-json".utf8)) == .unknown(event: nil),
            "heartbeat/unknown"
        )
        check(
            "数据握手行：\"<uuid> <join_id>\\n\"",
            HongshiWireProtocol.dataHandshake(uuid: "u-1", joinId: "j-2") == Data("u-1 j-2\n".utf8),
            "dataHandshake"
        )
        check(
            "数据管道应答：仅 200（可带 CRLF）为成功，其它应答拒绝",
            HongshiWireProtocol.parsePipeReply(line: "200\r\n")
                && HongshiWireProtocol.parsePipeReply(line: "200\n")
                && !HongshiWireProtocol.parsePipeReply(line: "201\r\n")
                && !HongshiWireProtocol.parsePipeReply(line: ""),
            "200/201"
        )
        let httpProbes = [
            "GET / HTTP/1.1", "POST /x", "HEAD /", "PUT /a", "DELETE /", "OPTIONS *",
            "CONNECT host:443", "TRACE /", "PATCH /", "HTTP/1.1 200", "PRI * HTTP/2.0"
        ]
        let tlsClientHello = Data([0x16, 0x03, 0x01, 0x00, 0x50])
        check(
            "扫描探测识别：HTTP 方法/协议前缀与 TLS ClientHello 0x16 0x03 均判为探测",
            httpProbes.allSatisfy { HongshiWireProtocol.looksLikeScanProbe(Data($0.utf8)) }
                && HongshiWireProtocol.looksLikeScanProbe(tlsClientHello),
            "\(httpProbes.count + 1) 类探测"
        )
        let normalFirstChunk = Data([0x10, 0x00, 0x04, 0x47, 0x45, 0x54, 0x20, 0x00])
        check(
            "扫描探测识别：正常首包含 0x00 不误判，空数据不判探测",
            !HongshiWireProtocol.looksLikeScanProbe(normalFirstChunk)
                && !HongshiWireProtocol.looksLikeScanProbe(Data())
                && !HongshiWireProtocol.looksLikeScanProbe(Data("SGET ".utf8)),
            "正常首包/空包"
        )
        let createdLog = HongshiWireProtocol.formatTunnelCreatedLog(
            endpoint: "hongshi.site",
            port: 25599,
            uuid: "11111111-1111-1111-1111-111111111111"
        )
        check(
            "隧道建立日志包含公网地址与 uuid",
            createdLog.contains("hongshi.site:25599") && createdLog.contains("11111111-1111-1111-1111-111111111111"),
            createdLog
        )

        // 12.4 公网地址解析 + 失败诊断（对齐安卓 parseEndpoint / isLocal / diagnoseFailure）
        let ansiSample = "\u{001B}[32maddress\u{001B}[0m"
        check(
            "ANSI 去色：去除颜色转义",
            HongshiDiagnostics.stripANSI(ansiSample) == "address",
            HongshiDiagnostics.stripANSI(ansiSample)
        )
        check(
            "公网地址解析：带前缀文本中提取 IPv4:端口",
            HongshiDiagnostics.parseEndpoint(line: "your public address is 103.45.67.89:12345", gamePort: 25565) == "103.45.67.89:12345",
            HongshiDiagnostics.parseEndpoint(line: "your public address is 103.45.67.89:12345", gamePort: 25565) ?? "nil"
        )
        check(
            "公网地址解析：带 ANSI 转义仍可解析",
            HongshiDiagnostics.parseEndpoint(line: "\u{001B}[33m103.45.67.89:12345\u{001B}[0m", gamePort: 25565) == "103.45.67.89:12345",
            "ANSI"
        )
        check(
            "公网地址解析：跳过回环地址",
            HongshiDiagnostics.parseEndpoint(line: "listen 127.0.0.1:12345", gamePort: 25565) == nil,
            "nil"
        )
        check(
            "公网地址解析：跳过 192.168 / 10 / 172.16 内网地址",
            HongshiDiagnostics.parseEndpoint(line: "192.168.1.9:12345", gamePort: 25565) == nil
                && HongshiDiagnostics.parseEndpoint(line: "10.1.2.3:12345", gamePort: 25565) == nil
                && HongshiDiagnostics.parseEndpoint(line: "172.16.5.6:12345", gamePort: 25565) == nil,
            "nil"
        )
        check(
            "公网地址解析：跳过端口等于本地游戏端口",
            HongshiDiagnostics.parseEndpoint(line: "103.45.67.89:25565", gamePort: 25565) == nil,
            "nil"
        )
        check(
            "公网地址解析：识别域名:端口",
            HongshiDiagnostics.parseEndpoint(line: "connect relay.example.com:4396", gamePort: 25565) == "relay.example.com:4396",
            "域名"
        )
        check(
            "本地/内网判定：172.16 内网为真、172.32 为假、localhost/::1 为真",
            HongshiDiagnostics.isLocal("172.16.0.1")
                && !HongshiDiagnostics.isLocal("172.32.0.1")
                && HongshiDiagnostics.isLocal("localhost")
                && HongshiDiagnostics.isLocal("::1"),
            "isLocal"
        )
        check(
            "失败诊断：空日志给出无输出提示",
            HongshiDiagnostics.diagnoseFailure(log: "   ") == "隧道连接失败：内核无输出，请检查节点地址或更换节点后重试",
            "空日志"
        )
        check(
            "失败诊断：connection refused → 节点拒绝连接",
            HongshiDiagnostics.diagnoseFailure(log: "dial tcp: connection refused").contains("节点拒绝连接"),
            HongshiDiagnostics.diagnoseFailure(log: "dial tcp: connection refused")
        )
        check(
            "失败诊断：i/o timeout → 连接节点超时",
            HongshiDiagnostics.diagnoseFailure(log: "read tcp: i/o timeout").contains("连接节点超时"),
            HongshiDiagnostics.diagnoseFailure(log: "read tcp: i/o timeout")
        )
        check(
            "失败诊断：no such host → 无法解析节点域名",
            HongshiDiagnostics.diagnoseFailure(log: "lookup node: no such host").contains("无法解析节点域名"),
            HongshiDiagnostics.diagnoseFailure(log: "lookup node: no such host")
        )
        check(
            "失败诊断：权限 / 端口占用 / 鉴权三条规则",
            HongshiDiagnostics.diagnoseFailure(log: "permission denied").contains("权限不足")
                && HongshiDiagnostics.diagnoseFailure(log: "listen tcp: address already in use").contains("端口被占用")
                && HongshiDiagnostics.diagnoseFailure(log: "401 unauthorized").contains("鉴权失败"),
            "三条规则"
        )
        let longUnknown = String(repeating: "x", count: 120)
        let longDiagnosis = HongshiDiagnostics.diagnoseFailure(log: longUnknown)
        check(
            "失败诊断：未知错误截断首行 80 字并加省略号",
            longDiagnosis == "隧道连接失败：" + String(repeating: "x", count: 80) + "…",
            longDiagnosis
        )
        // v0.3.3.1 协议失败人话规则（先于通用 7 条规则判断）
        let protoRejected = HongshiDiagnostics.diagnoseFailure(log: "create_tunnel rejected: 403 quota")
        check(
            "失败诊断（协议）：create_tunnel rejected 给节点/中继提示",
            protoRejected.contains("拒绝创建隧道") && protoRejected.contains("create_tunnel rejected"),
            protoRejected
        )
        let malformedResponse = HongshiDiagnostics.diagnoseFailure(
            log: "malformed create_tunnel response: missing field uuid"
        )
        check(
            "失败诊断（协议）：malformed create_tunnel response 提示响应不完整",
            malformedResponse.contains("不完整") && malformedResponse.contains("malformed create_tunnel response"),
            malformedResponse
        )
        let pipeRefused = HongshiDiagnostics.diagnoseFailure(log: "relay refused the data pipe j-1: reply=403")
        check(
            "失败诊断（协议）：relay refused the data pipe 先于通用 refused 规则",
            pipeRefused.contains("拒绝建立数据通道") && !pipeRefused.contains("节点拒绝连接"),
            pipeRefused
        )
        let handshakeFailed = HongshiDiagnostics.diagnoseFailure(log: "data handshake failed for j-1: EOF")
        check(
            "失败诊断（协议）：data handshake failed 提示握手失败",
            handshakeFailed.contains("握手失败") && handshakeFailed.contains("data handshake failed"),
            handshakeFailed
        )
        let controlClosed = HongshiDiagnostics.diagnoseFailure(log: "control connection closed: EOF")
        check(
            "失败诊断（协议）：control connection closed 提示控制连接断开",
            controlClosed.contains("控制连接已断开") && controlClosed.contains("control connection closed"),
            controlClosed
        )

        // 12.5 本地端口探测候选（对齐安卓 detectOpenGamePorts）
        let candidates = LocalPortProbe.candidatePorts()
        check(
            "端口候选：去重有序 62 个（25565 起、50050 止）",
            candidates.count == 62
                && candidates.first == 25565
                && candidates.last == 50050
                && Set(candidates).count == candidates.count
                && candidates.contains(25560)
                && candidates.contains(50000),
            "共 \(candidates.count) 个"
        )

        // 12.6 陶瓦 iOS 特供邀请码（TerracottaRoomCode）+ 状态机 + 失败文案
        func decodedAddress(_ raw: String) -> String? {
            if case .success(let address) = TerracottaRoomCode.decode(raw) { return address }
            return nil
        }
        func decodeError(_ raw: String) -> TerracottaCodeError? {
            if case .failure(let error) = TerracottaRoomCode.decode(raw) { return error }
            return nil
        }
        check(
            "房间码 CRC32 标准向量：123456789 == 0xCBF43926",
            TerracottaRoomCode.crc32(Data("123456789".utf8)) == 0xCBF43926,
            String(format: "0x%08X", TerracottaRoomCode.crc32(Data("123456789".utf8)))
        )
        let encodedRoom = TerracottaRoomCode.encode(endpoint: "relay.example.com:25599")
        let roomPayload = TerracottaRoomCode.base64URLEncode(Data("relay.example.com:25599".utf8))
        check(
            "房间码编码：FCLI1-<base64url>-<4 位大写十六进制校验>",
            encodedRoom != nil && encodedRoom!.hasPrefix("FCLI1-") && encodedRoom!.count > 10
                && encodedRoom!.suffix(5) == "-" + TerracottaRoomCode.checksum(payload: roomPayload),
            encodedRoom ?? "nil"
        )
        if let encodedRoom = encodedRoom {
            check(
                "房间码往返：解码还原规范化的 host:port",
                decodedAddress(encodedRoom) == "relay.example.com:25599",
                encodedRoom
            )
            var tampered = encodedRoom
            let lastChar = tampered.removeLast()
            tampered.append(lastChar == "0" ? "1" : "0")
            check(
                "房间码篡改：校验不符返回 checksumMismatch",
                decodeError(tampered) == .checksumMismatch,
                tampered
            )
        } else {
            check("房间码往返：解码还原规范化的 host:port", false, "编码失败")
            check("房间码篡改：校验不符返回 checksumMismatch", false, "编码失败")
        }
        let dashedEndpoint = "relay>.test:4396"
        let dashedPayload = TerracottaRoomCode.base64URLEncode(Data(dashedEndpoint.utf8))
        check(
            "房间码 base64url 含 '-' 时按最后一个 '-' 切分仍可往返",
            dashedPayload.contains("-")
                && TerracottaRoomCode.encode(endpoint: dashedEndpoint).flatMap { decodedAddress($0) } == dashedEndpoint,
            dashedPayload
        )
        check(
            "房间码解码：直接粘贴 host:port 可接受并去首尾空白",
            decodedAddress("  103.45.67.89:25599  ") == "103.45.67.89:25599",
            "host:port"
        )
        check(
            "房间码解码：空输入为 empty",
            decodeError("   ") == .empty,
            "empty"
        )
        check(
            "房间码解码：FCLI1 结构残缺/非法字符为 invalidFormat",
            decodeError("FCLI1-abc") == .invalidFormat
                && decodeError("FCLI1-@@@-0000") == .invalidFormat
                && decodeError("完全不是地址") == .invalidFormat,
            "invalidFormat"
        )
        check(
            "房间码解码：官方陶瓦邀请码（U/…）明确提示不互通",
            decodeError("U/ABCD-EFGH-IJKL-MNOP") == .unsupportedOfficialCode
                && TerracottaCodeError.unsupportedOfficialCode.message.contains("官方陶瓦邀请码")
                && TerracottaCodeError.unsupportedOfficialCode.message.contains("无法接入"),
            TerracottaCodeError.unsupportedOfficialCode.message
        )
        check(
            "房间码解码：其它含 / 的第三方邀请码同样判为不互通",
            decodeError("PCL2CE/ABC/DEF") == .unsupportedOfficialCode,
            "PCL2CE/"
        )
        check(
            "房间码编码：非法 host / 端口 0 / 端口 65536 返回 nil",
            TerracottaRoomCode.encode(endpoint: "bad host:1234") == nil
                && TerracottaRoomCode.encode(endpoint: "host:0") == nil
                && TerracottaRoomCode.encode(endpoint: "host:65536") == nil
                && TerracottaRoomCode.encode(endpoint: ":25565") == nil,
            "非法地址"
        )
        let badAddressPayload = TerracottaRoomCode.base64URLEncode(Data("host:99999".utf8))
        let badAddressCode = "FCLI1-\(badAddressPayload)-\(TerracottaRoomCode.checksum(payload: badAddressPayload))"
        check(
            "房间码解码：校验通过但内嵌地址端口越界 → invalidAddress",
            decodeError(badAddressCode) == .invalidAddress,
            badAddressCode
        )

        // 12.6.1 陶瓦状态机（真实 host / guest 状态流转与复位）
        check(
            "陶瓦状态机：requestHost → hostScanning → startHosting → hostStarting",
            TerracottaService.reduce(.waiting, event: .requestHost) == .hostScanning
                && TerracottaService.reduce(.hostScanning, event: .startHosting) == .hostStarting,
            "hostScanning → hostStarting"
        )
        check(
            "陶瓦状态机：hostReady(code) → hostOK(code)",
            TerracottaService.reduce(.hostStarting, event: .hostReady(code: "FCLI1-x-0000"))
                == .hostOK(code: "FCLI1-x-0000"),
            "hostOK"
        )
        check(
            "陶瓦状态机：邀请码通过 → guestStarting → guestConnecting",
            TerracottaService.reduce(.waiting, event: .joinAccepted) == .guestStarting
                && TerracottaService.reduce(.guestStarting, event: .beginConnecting) == .guestConnecting,
            "guestStarting → guestConnecting"
        )
        check(
            "陶瓦状态机：guestConnected(address) → guestOK(address)",
            TerracottaService.reduce(.guestConnecting, event: .guestConnected(address: "relay.example.com:25599"))
                == .guestOK(address: "relay.example.com:25599"),
            "guestOK"
        )
        check(
            "陶瓦状态机：fail(.relayFailed) → exception",
            TerracottaService.reduce(.hostStarting, event: .fail(.relayFailed)) == .exception(.relayFailed),
            "exception(.relayFailed)"
        )
        check(
            "陶瓦状态机：backToWaiting 从 hostOK/guestOK/exception 复位 waiting",
            TerracottaService.reduce(.hostOK(code: "FCLI1-x-0000"), event: .backToWaiting) == .waiting
                && TerracottaService.reduce(.guestOK(address: "a:1"), event: .backToWaiting) == .waiting
                && TerracottaService.reduce(.exception(.relayFailed), event: .backToWaiting) == .waiting,
            "waiting"
        )
        check(
            "陶瓦状态机：dismissException 仅异常态复位，其它状态保持",
            TerracottaService.reduce(.exception(.invalidCode), event: .dismissException) == .waiting
                && TerracottaService.reduce(.waiting, event: .dismissException) == .waiting
                && TerracottaService.reduce(.hostOK(code: "c"), event: .dismissException) == .hostOK(code: "c"),
            "dismissException"
        )
        check(
            "陶瓦状态活动态：host/guest 进行与运行态为 true，waiting/exception 为 false",
            TerracottaState.hostScanning.isActive && TerracottaState.hostStarting.isActive
                && TerracottaState.hostOK(code: "c").isActive && TerracottaState.guestStarting.isActive
                && TerracottaState.guestConnecting.isActive && TerracottaState.guestOK(address: "a:1").isActive
                && !TerracottaState.waiting.isActive && !TerracottaState.exception(.relayFailed).isActive,
            "isActive"
        )
        check(
            "陶瓦失败映射：官方码 → unsupportedOfficialCode，其它解码错误 → invalidCode",
            TerracottaService.failure(for: .unsupportedOfficialCode) == .unsupportedOfficialCode
                && TerracottaService.failure(for: .checksumMismatch) == .invalidCode
                && TerracottaService.failure(for: .invalidAddress) == .invalidCode
                && TerracottaService.failure(for: .empty) == .invalidCode,
            "failure(for:)"
        )
        check(
            "陶瓦失败文案与元数据：9 类失败均有人话，特供模式如实标注",
            TerracottaFailure.allCases.count == 9
                && TerracottaFailure.allCases.allSatisfy { !$0.message.isEmpty }
                && TerracottaFailure.relayFailed.message.contains("红石中继")
                && TerracottaFailure.unsupportedOfficialCode.message.contains("官方陶瓦邀请码")
                && TerracottaFailure.invalidCode.message.contains("FCLI1-")
                && TerracottaService.terracottaKernelStatus.contains("iOS 特供")
                && TerracottaService.terracottaKernelStatus.contains("红石中继")
                && TerracottaService.terracottaKernelStatus.contains("非官方 Terracotta 协议")
                && TerracottaService.easyTierStatus.contains("官方陶瓦网络不互通"),
            "\(TerracottaFailure.allCases.count) 类失败"
        )

        // 12.7 第三方联机开关的配置 JSON 兼容（旧 JSON 缺字段 → nil）
        var legacyConfig = AppConfiguration.standard
        legacyConfig.thirdPartyMultiplayerEnabled = nil
        let legacyConfigData = (try? JSONEncoder().encode(legacyConfig)) ?? Data()
        let legacyConfigDecoded = try? JSONDecoder().decode(AppConfiguration.self, from: legacyConfigData)
        check(
            "旧配置 JSON（无第三方联机开关字段）可解码为 nil",
            legacyConfigDecoded != nil && legacyConfigDecoded?.thirdPartyMultiplayerEnabled == nil,
            legacyConfigDecoded == nil ? "解码失败" : "thirdPartyMultiplayerEnabled=nil"
        )
        var enabledConfig = AppConfiguration.standard
        enabledConfig.thirdPartyMultiplayerEnabled = true
        let enabledConfigData = (try? JSONEncoder().encode(enabledConfig)) ?? Data()
        let enabledConfigDecoded = try? JSONDecoder().decode(AppConfiguration.self, from: enabledConfigData)
        check(
            "第三方联机开关 JSON 往返为 true",
            enabledConfigDecoded?.thirdPartyMultiplayerEnabled == true,
            "true"
        )

        // 12.8 联机日志合并与尾部截断（导出联机日志）
        check(
            "联机日志合并：两段皆空返回 nil，有内容则含对应分段标题",
            MultiplayerLogService.composeLog(launcherTail: nil, events: nil) == nil
                && (MultiplayerLogService.composeLog(launcherTail: "launcher-line", events: nil)?.contains("[launcher.log 尾部]") ?? false)
                && (MultiplayerLogService.composeLog(launcherTail: nil, events: "event-line")?.contains("[联机操作记录]") ?? false),
            "composeLog"
        )
        let tailSource = Data((1...10).map { "line\($0)" }.joined(separator: "\n").utf8)
        let tailResult = MultiplayerLogService.tailText(from: tailSource, maxBytes: 32, maxLines: 3)
        check(
            "联机日志尾部：按字节/行数截断且保留末行",
            tailResult?.contains("line10") ?? false,
            tailResult ?? "nil"
        )

        // 13. v0.3.4 R1：内置运行时资产清单（纯函数，无文件 IO）。

        // 13.1 清单恰好 12 项且分类为 4 JRE + 3 LWJGL + 5 渲染器。
        let runtimeAssets = EmbeddedRuntimeCatalog.expectedAssets
        let runtimeJireCount = runtimeAssets.filter { $0.kind == .jre }.count
        let runtimeLwjglCount = runtimeAssets.filter { $0.kind == .lwjgl }.count
        let runtimeRendererCount = runtimeAssets.filter { $0.kind == .renderer }.count
        check(
            "内置运行时清单恰好 12 项（4 JRE + 3 LWJGL + 5 渲染器）",
            runtimeAssets.count == 12
                && runtimeJireCount == 4
                && runtimeLwjglCount == 3
                && runtimeRendererCount == 5,
            "共 \(runtimeAssets.count) 项：JRE \(runtimeJireCount) / LWJGL \(runtimeLwjglCount) / 渲染器 \(runtimeRendererCount)"
        )

        // 13.2 id 唯一、license 与 source 非空、requiredPaths 非空、JRE 均含 libjvm.dylib 与 release。
        let runtimeIDs = runtimeAssets.map { $0.id }
        let runtimeJREs = runtimeAssets.filter { $0.kind == .jre }
        let runtimeFieldsValid = runtimeAssets.allSatisfy { asset in
            !asset.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !asset.license.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !asset.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !asset.relativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !asset.requiredPaths.isEmpty
        }
        let runtimeJREDylibsValid = runtimeJREs.allSatisfy { asset in
            asset.requiredPaths.contains("lib/server/libjvm.dylib")
                && asset.requiredPaths.contains("release")
        }
        check(
            "内置运行时清单 id 唯一、字段非空且 JRE 均含 release 与 libjvm.dylib",
            Set(runtimeIDs).count == runtimeIDs.count
                && runtimeFieldsValid
                && runtimeJREs.count == 4
                && runtimeJREDylibsValid,
            "id=\(runtimeIDs.joined(separator: ","))"
        )

        // 13.3 jre8 的 jli 路径为 lib/jli/libjli.dylib；jre17/21/25 为 lib/libjli.dylib。
        let jre8JliPath = EmbeddedRuntimeCatalog.jre8.requiredPaths.first { $0.hasSuffix("libjli.dylib") }
        let jre17JliPath = EmbeddedRuntimeCatalog.jre17.requiredPaths.first { $0.hasSuffix("libjli.dylib") }
        let jre21JliPath = EmbeddedRuntimeCatalog.jre21.requiredPaths.first { $0.hasSuffix("libjli.dylib") }
        let jre25JliPath = EmbeddedRuntimeCatalog.jre25.requiredPaths.first { $0.hasSuffix("libjli.dylib") }
        let expectedJREVersions = runtimeJREs.map { EmbeddedRuntimeCatalog.expectedJavaVersion(for: $0) ?? "" }
        check(
            "内置 JRE 的 libjli 路径与 JAVA_VERSION 预期正确（8 用 lib/jli，17/21/25 用 lib）",
            jre8JliPath == "lib/jli/libjli.dylib"
                && jre17JliPath == "lib/libjli.dylib"
                && jre21JliPath == "lib/libjli.dylib"
                && jre25JliPath == "lib/libjli.dylib"
                && expectedJREVersions == ["1.8.0_472", "17.0.20", "21.0.8", "25.0.4"],
            "jli=\(jre8JliPath ?? "nil") / \(jre17JliPath ?? "nil")；版本=\(expectedJREVersions.joined(separator: ","))"
        )

        // 13.4 parseRelease：解析 KEY="VALUE"、忽略注释、支持无引号值。
        let releaseSample = """
        # comment line
        IMPLEMENTOR="OpenJDK"

        JAVA_VERSION="21.0.8"
        OS_ARCH=aarch64
        """
        let parsedRelease = EmbeddedRuntimeCatalog.parseRelease(releaseSample)
        check(
            "parseRelease 解析引号值、无引号值并忽略注释与空行",
            parsedRelease["JAVA_VERSION"] == "21.0.8"
                && parsedRelease["IMPLEMENTOR"] == "OpenJDK"
                && parsedRelease["OS_ARCH"] == "aarch64"
                && parsedRelease["# comment line"] == nil
                && parsedRelease.count == 3,
            "keys=\(parsedRelease.keys.sorted().joined(separator: ","))"
        )

        // 14. v0.3.5 R2.1：内置 JRE 启动链路（BundledJavaRuntime / JLI 参数 / 自检结果模型）。

        // 14.1 主版本枚举与默认值。
        let bundledMajors = BundledJavaMajor.allCases.map { $0.rawValue }
        check(
            "内置 JRE 主版本恰好 8/17/21/25 且默认 21",
            bundledMajors == [8, 17, 21, 25] && BundledJavaMajor.default == .java21,
            "majors=\(bundledMajors.map { String($0) }.joined(separator: ",")) default=\(BundledJavaMajor.default.rawValue)"
        )

        // 14.2 四套元数据：id / 目录 / libjvm / libjli（8 用 lib/jli）/ 预期版本。
        let bundledRuntimes = BundledJavaRuntimeCatalog.runtimes
        let bundledIDsOK = bundledRuntimes.map { $0.assetId } == ["jre8", "jre17", "jre21", "jre25"]
        let bundledDirsOK = bundledRuntimes.map { $0.relativeDirectory } == [
            "java_runtimes/java-8-openjdk",
            "java_runtimes/java-17-openjdk",
            "java_runtimes/java-21-openjdk",
            "java_runtimes/java-25-openjdk"
        ]
        let bundledVersionsOK = bundledRuntimes.map { $0.expectedVersion } == ["1.8.0_472", "17.0.20", "21.0.8", "25.0.4"]
        let bundledDylibPathsOK = bundledRuntimes.allSatisfy { $0.libjvmRelativePath == "lib/server/libjvm.dylib" }
            && BundledJavaRuntimeCatalog.runtime(for: .java8).libjliRelativePath == "lib/jli/libjli.dylib"
            && BundledJavaRuntimeCatalog.runtime(for: .java17).libjliRelativePath == "lib/libjli.dylib"
            && BundledJavaRuntimeCatalog.runtime(for: .java21).libjliRelativePath == "lib/libjli.dylib"
            && BundledJavaRuntimeCatalog.runtime(for: .java25).libjliRelativePath == "lib/libjli.dylib"
        check(
            "内置 JRE 四套元数据 id/目录/版本与 libjvm+libjli 路径正确（8 用 lib/jli）",
            bundledRuntimes.count == 4 && bundledIDsOK && bundledDirsOK && bundledVersionsOK && bundledDylibPathsOK,
            bundledRuntimes.map { "\($0.assetId):\($0.libjliRelativePath)" }.joined(separator: " | ")
        )

        // 14.3 内置 deploymentPlan：assetIdentifier / requiresJIT / notes / keyDylibURLs。
        let bundledPlan = BundledJavaRuntimeCatalog.deploymentPlan(for: .java21)
        let bundledPlanPaths = bundledPlan.keyDylibURLs.map { $0.path }
        check(
            "内置 JRE 部署计划标记 bundled、requiresJIT=true 且关键 dylib 含 libjvm+libjli",
            bundledPlan.assetIdentifier == "bundled-java-21"
                && bundledPlan.requiresJIT
                && bundledPlan.extractedRoot.path.hasSuffix("Runtime/java_runtimes/java-21-openjdk")
                && bundledPlanPaths.contains { $0.hasSuffix("/java_runtimes/java-21-openjdk/lib/server/libjvm.dylib") }
                && bundledPlanPaths.contains { $0.hasSuffix("/java_runtimes/java-21-openjdk/lib/libjli.dylib") }
                && bundledPlan.sandboxNotes.contains("R2.1")
                && bundledPlan.sandboxNotes.contains("未真机验证")
                && bundledPlan.sandboxNotes.contains("不能进游戏"),
            "assetId=\(bundledPlan.assetIdentifier) dylibs=\(bundledPlanPaths.count)"
        )

        // 14.4 JLI 参数固定顺序、不含 argv[0]、过滤空 extra。
        let jliArgs = BundledJavaRuntimeCatalog.jliLaunchArguments(
            classpathDirectory: "/App/JliSelfCheck",
            mainClass: "fclce.Bootstrap",
            javaHome: "/App/Runtime/java_runtimes/java-21-openjdk",
            extra: ["-Dsun.stdout.encoding=UTF-8", "", "  ", "-Xss1m", "-Djava.home=/duplicate"]
        )
        let expectedJliArgs = [
            "-Djava.home=/App/Runtime/java_runtimes/java-21-openjdk",
            "-Xmx256m",
            "-cp",
            "/App/JliSelfCheck",
            "fclce.Bootstrap",
            "-Dsun.stdout.encoding=UTF-8",
            "-Xss1m"
        ]
        check(
            "jliLaunchArguments 固定顺序且不含 argv[0]、过滤空 extra 且不重复 -Djava.home",
            jliArgs == expectedJliArgs && !jliArgs.contains("fclce-jli"),
            jliArgs.joined(separator: " ")
        )
        let jliArgv = BundledJavaRuntimeCatalog.jliArgv(
            classpathDirectory: "/App/JliSelfCheck",
            mainClass: "fclce.Bootstrap",
            javaHome: "/App/Runtime/java_runtimes/java-21-openjdk"
        )
        check(
            "jliArgv 仅前置 argv[0]=fclce-jli 且其余与参数列表一致",
            jliArgv.first == "fclce-jli"
                && Array(jliArgv.dropFirst()) == Array(expectedJliArgs.prefix(5)),
            "argc=\(jliArgv.count)"
        )

        // 14.5 jvmArguments 过滤空串、追加 -Djava.home 且不重复。
        let appendedHomeArgs = BundledJavaRuntimeCatalog.jvmArguments(
            baseline: ["-Xms512m", "", "-Xmx1024m"],
            javaHome: "/App/Runtime/java_runtimes/java-21-openjdk",
            classpath: nil,
            mainClass: nil
        )
        check(
            "jvmArguments 过滤空串并追加 -Djava.home",
            appendedHomeArgs == ["-Xms512m", "-Xmx1024m", "-Djava.home=/App/Runtime/java_runtimes/java-21-openjdk"],
            appendedHomeArgs.joined(separator: " ")
        )
        let dedupHomeArgs = BundledJavaRuntimeCatalog.jvmArguments(
            baseline: ["-Djava.home=/old/home", "-Xmx512m"],
            javaHome: "/new/home",
            classpath: nil,
            mainClass: nil
        )
        check(
            "jvmArguments baseline 已含 -Djava.home 时不重复追加",
            dedupHomeArgs == ["-Djava.home=/old/home", "-Xmx512m"]
                && dedupHomeArgs.filter { $0.hasPrefix("-Djava.home=") }.count == 1,
            dedupHomeArgs.joined(separator: " ")
        )
        let classpathArgs = BundledJavaRuntimeCatalog.jvmArguments(
            baseline: ["-Xmx256m"],
            javaHome: "/home",
            classpath: "/App/JliSelfCheck",
            mainClass: "fclce.Bootstrap"
        )
        check(
            "jvmArguments 提供 classpath/mainClass 时追加 -cp/classpath/主类",
            classpathArgs == ["-Xmx256m", "-Djava.home=/home", "-cp", "/App/JliSelfCheck", "fclce.Bootstrap"],
            classpathArgs.joined(separator: " ")
        )

        // 14.6 JLI 错误模型：7 类失败均有中文诚实说明（含未真机验证 / 不能进游戏）。
        let jliErrors: [JliLaunchError] = [
            .libjliNotFound("/x/libjli.dylib"),
            .dlopenFailed("/x/libjli.dylib", "invalid library"),
            .symbolNotFound("JLI_Launch"),
            .alreadyLaunched,
            .invalidArguments("缺少自检主类"),
            .launchReturned(1),
            .timeout
        ]
        check(
            "JliLaunchError 全部 7 类均有中文诚实说明（含未真机验证/不能进游戏）",
            jliErrors.count == 7
                && jliErrors.allSatisfy { !$0.reason.isEmpty && $0.reason.contains("未真机验证") && $0.reason.contains("不能进游戏") },
            "7 类错误"
        )

        // 14.7 Bootstrap 输出解析（含空格路径）。
        let parsedBootstrap = JliLauncher.parseBootstrapFields(
            from: "FCLCE_BOOTSTRAP_OK java.version=21.0.8 java.home=/var/containers/App Runtime/java-21-openjdk vm=OpenJDK 64-Bit Server VM\n"
        )
        check(
            "Bootstrap 输出解析 java.version/java.home/vm（含空格路径）",
            parsedBootstrap.javaVersion == "21.0.8"
                && parsedBootstrap.javaHome == "/var/containers/App Runtime/java-21-openjdk"
                && parsedBootstrap.vmName == "OpenJDK 64-Bit Server VM",
            "\(parsedBootstrap.javaVersion ?? "nil") / \(parsedBootstrap.javaHome ?? "nil") / \(parsedBootstrap.vmName ?? "nil")"
        )

        // 14.8 JliSelfCheckResult 成功/失败摘要与日志字段如实区分。
        let jliSuccess = JliSelfCheckResult(
            outcome: .succeeded,
            javaMajor: .java21,
            javaVersion: "21.0.8",
            realJavaHome: "/App Runtime/java-21-openjdk",
            vmName: "OpenJDK 64-Bit Server VM",
            rawOutput: "FCLCE_BOOTSTRAP_OK java.version=21.0.8",
            returnCode: 0,
            error: nil,
            timestamp: Date(timeIntervalSince1970: 0)
        )
        let jliFailure = JliSelfCheckResult.failure(javaMajor: .java21, error: .launchReturned(139), returnCode: 139)
        check(
            "JliSelfCheckResult 摘要/日志字段如实区分成功与失败",
            jliSuccess.summary().contains("结论=succeeded")
                && jliSuccess.logFields()["outcome"] == "succeeded"
                && jliFailure.summary().contains("结论=failed")
                && jliFailure.logFields()["returnCode"] == "139"
                && jliFailure.logFields()["errorReason"]?.isEmpty == false,
            jliFailure.logFields()["errorReason"] ?? "nil"
        )

        // 15. v0.3.6 R2.2：图形桥（JNI 桥目录/状态模型 · Mach-O 平台解析 · 输入事件编码 · JLI 图形模式）。
        // 全部为纯函数断言：不 dlopen、不读文件、不创建表面/GL 上下文。

        // 15.1 图形库目录：恰好 7 项、id 与顺序固定、路径/符号非空且各自不重复、覆盖已核实关键符号。
        let graphicsLibraries = GraphicsBridgeCatalog.libraries
        let graphicsIDs = graphicsLibraries.map { $0.id }
        check(
            "图形库目录恰好 7 项且 id/顺序固定（gl4es→metalangle_egl→metalangle_gles→moltenvk→osmesa→glapi→virgl）",
            graphicsLibraries.count == 7
                && graphicsIDs == ["gl4es", "metalangle_egl", "metalangle_gles", "moltenvk", "osmesa", "glapi", "virgl"],
            graphicsIDs.joined(separator: ",")
        )
        let graphicsPathsUnique = Set(graphicsLibraries.map { $0.relativePath }).count == graphicsLibraries.count
        let graphicsSymbolListsUnique = graphicsLibraries.allSatisfy { spec in
            Set(spec.requiredSymbols).count == spec.requiredSymbols.count
        }
        let graphicsFieldsNonEmpty = graphicsLibraries.allSatisfy { spec in
            !spec.id.isEmpty
                && !spec.displayName.isEmpty
                && !spec.license.isEmpty
                && spec.relativePath.hasPrefix("renderers/")
                && !spec.requiredSymbols.isEmpty
                && spec.requiredSymbols.allSatisfy { !$0.isEmpty }
                && !spec.role.isEmpty
        }
        let allGraphicsSymbols = Set(graphicsLibraries.flatMap { $0.requiredSymbols })
        let verifiedKeySymbols: Set<String> = [
            "gl4es_GetProcAddress",
            "eglGetDisplay",
            "eglInitialize",
            "glGetString",
            "vkCreateInstance",
            "OSMesaMakeCurrent",
            "glapi_get_proc_address",
            "virgl_renderer_init"
        ]
        check(
            "图形库路径与符号非空且各自不重复，符号表覆盖已核实关键符号（gl4es/EGL/GLES/MoltenVK/OSMesa/glapi/virgl）",
            graphicsFieldsNonEmpty
                && graphicsPathsUnique
                && graphicsSymbolListsUnique
                && verifiedKeySymbols.isSubset(of: allGraphicsSymbols),
            "符号总数=\(allGraphicsSymbols.count) 路径唯一=\(graphicsPathsUnique)"
        )

        // 15.2 GraphicsLibraryLoadStatus.summary 四种形态如实表达（且均为单行）。
        let statusMissingText = GraphicsLibraryLoadStatus.missingFile.summary
        let statusLoadedText = GraphicsLibraryLoadStatus.loaded(resolved: 5, total: 5, missing: []).summary
        let statusIncompleteText = GraphicsLibraryLoadStatus
            .loaded(resolved: 3, total: 5, missing: ["glDrawArrays", "glViewport"]).summary
        let statusDlopenFailedText = GraphicsLibraryLoadStatus
            .dlopenFailed("dlopen(libEGL, 2): tried: '/x/libEGL' (no such file)").summary
        check(
            "GraphicsLibraryLoadStatus.summary 四种形态如实表达且为单行（missing_file/loaded/loaded+missing/dlopen_failed）",
            statusMissingText == "missing_file"
                && statusLoadedText == "loaded(5/5)"
                && statusIncompleteText == "loaded(3/5,missing:glDrawArrays,glViewport)"
                && statusDlopenFailedText.hasPrefix("dlopen_failed(")
                && statusDlopenFailedText.hasSuffix(")")
                && [statusMissingText, statusLoadedText, statusIncompleteText, statusDlopenFailedText]
                    .allSatisfy { !$0.contains("\n") && !$0.contains("\r") },
            "\(statusMissingText) | \(statusLoadedText) | \(statusIncompleteText) | \(statusDlopenFailedText)"
        )

        // 15.3 parseMachOPlatform：合成 mach_header_64 + load commands（小端字节序、纯内存 Data、无 IO）。
        func makeUInt32LE(_ value: UInt32) -> [UInt8] {
            return [
                UInt8(value & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 24) & 0xFF)
            ]
        }
        func makeMachO(magic: UInt32, commands: [(cmd: UInt32, size: UInt32, payload: [UInt32])]) -> Data {
            var bytes: [UInt8] = []
            bytes.append(contentsOf: makeUInt32LE(magic))                                   // 0  magic
            bytes.append(contentsOf: makeUInt32LE(0x0100000C))                              // 4  cputype (arm64)
            bytes.append(contentsOf: makeUInt32LE(0))                                       // 8  cpusubtype
            bytes.append(contentsOf: makeUInt32LE(2))                                       // 12 filetype
            bytes.append(contentsOf: makeUInt32LE(UInt32(commands.count)))                  // 16 ncmds
            let sizeOfCommands = commands.reduce(UInt32(0)) { $0 + $1.size }
            bytes.append(contentsOf: makeUInt32LE(sizeOfCommands))                          // 20 sizeofcmds
            bytes.append(contentsOf: makeUInt32LE(0))                                       // 24 flags
            bytes.append(contentsOf: makeUInt32LE(0))                                       // 28 reserved
            for command in commands {
                bytes.append(contentsOf: makeUInt32LE(command.cmd))
                bytes.append(contentsOf: makeUInt32LE(command.size))
                for value in command.payload {
                    bytes.append(contentsOf: makeUInt32LE(value))
                }
                let written = 8 + command.payload.count * 4
                if Int(command.size) > written {
                    bytes.append(contentsOf: [UInt8](repeating: 0, count: Int(command.size) - written))
                }
            }
            return Data(bytes)
        }
        let iosBuildVersionData = makeMachO(
            magic: 0xfeedfacf,
            commands: [(cmd: 0x32, size: 24, payload: [2, 0x000F0000, 0x000F0000, 0])]
        )
        let macOSBuildVersionData = makeMachO(
            magic: 0xfeedfacf,
            commands: [(cmd: 0x32, size: 24, payload: [1, 0x000D0000, 0x000D0000, 0])]
        )
        check(
            "parseMachOPlatform 解析 LC_BUILD_VERSION（0x32）：platform=2→iOS、platform=1→macOS",
            GraphicsBridgeCatalog.parseMachOPlatform(iosBuildVersionData) == .ios
                && GraphicsBridgeCatalog.parseMachOPlatform(macOSBuildVersionData) == .macos,
            "ios=\(GraphicsBridgeCatalog.parseMachOPlatform(iosBuildVersionData)?.rawValue ?? "nil") macOS=\(GraphicsBridgeCatalog.parseMachOPlatform(macOSBuildVersionData)?.rawValue ?? "nil")"
        )
        let iosMinVersionData = makeMachO(
            magic: 0xfeedfacf,
            commands: [(cmd: 0x25, size: 16, payload: [0x000C0000, 0x000C0000])]
        )
        let macOSMinVersionData = makeMachO(
            magic: 0xfeedfacf,
            commands: [(cmd: 0x24, size: 16, payload: [0x000B0000, 0x000B0000])]
        )
        check(
            "parseMachOPlatform 回退 LC_VERSION_MIN_IPHONEOS（0x25）→iOS、LC_VERSION_MIN_MACOSX（0x24）→macOS",
            GraphicsBridgeCatalog.parseMachOPlatform(iosMinVersionData) == .ios
                && GraphicsBridgeCatalog.parseMachOPlatform(macOSMinVersionData) == .macos,
            "ios=\(GraphicsBridgeCatalog.parseMachOPlatform(iosMinVersionData)?.rawValue ?? "nil") macOS=\(GraphicsBridgeCatalog.parseMachOPlatform(macOSMinVersionData)?.rawValue ?? "nil")"
        )
        let wrongMagicData = makeMachO(
            magic: 0xbadc0ffe,
            commands: [(cmd: 0x32, size: 24, payload: [2, 0x000F0000, 0x000F0000, 0])]
        )
        check(
            "parseMachOPlatform 非法 magic 返回 nil（不猜测平台）",
            GraphicsBridgeCatalog.parseMachOPlatform(wrongMagicData) == nil,
            "nil=\(GraphicsBridgeCatalog.parseMachOPlatform(wrongMagicData) == nil)"
        )
        let truncatedHeaderData = Data(iosBuildVersionData.prefix(24))
        let truncatedCommandData = Data(iosBuildVersionData.prefix(40))
        check(
            "parseMachOPlatform 截断数据返回 nil（头部不足 32 字节 / load command 被截断均不越界）",
            GraphicsBridgeCatalog.parseMachOPlatform(truncatedHeaderData) == nil
                && GraphicsBridgeCatalog.parseMachOPlatform(truncatedCommandData) == nil
                && GraphicsBridgeCatalog.parseMachOPlatform(Data()) == nil,
            "header=\(truncatedHeaderData.count)B command=\(truncatedCommandData.count)B"
        )

        // 15.4 JniInputEventCodec.encode：事件 → (kind, code, x, y)。
        let pointerDownEncoded = JniInputEventCodec.encode(.pointerDown(x: 0.5, y: 0.5))
        let pointerMoveEncoded = JniInputEventCodec.encode(.pointerMove(x: 0.25, y: 0.75))
        let pointerUpEncoded = JniInputEventCodec.encode(.pointerUp(x: 0.5, y: 0.5))
        check(
            "JniInputEventCodec pointer 三态映射到 kind=2/3/4 且坐标原样保留",
            pointerDownEncoded == JniInputEvent(kind: 2, code: 0, x: 0.5, y: 0.5)
                && pointerMoveEncoded == JniInputEvent(kind: 3, code: 0, x: 0.25, y: 0.75)
                && pointerUpEncoded == JniInputEvent(kind: 4, code: 0, x: 0.5, y: 0.5),
            "kind=\(pointerDownEncoded.kind)/\(pointerMoveEncoded.kind)/\(pointerUpEncoded.kind)"
        )
        let spaceGLFWCode = KeycodeMap.shared.glfwCode(for: "space") ?? -1
        let keyDownEncoded = JniInputEventCodec.encode(.keyDown(symbol: "space"))
        let keyUpEncoded = JniInputEventCodec.encode(.keyUp(symbol: "space"))
        check(
            "JniInputEventCodec keyDown/keyUp 用 KeycodeMap 的 GLFW 键码且 kind=0/1",
            spaceGLFWCode > 0
                && keyDownEncoded == JniInputEvent(kind: 0, code: Int32(spaceGLFWCode), x: 0, y: 0)
                && keyUpEncoded == JniInputEvent(kind: 1, code: Int32(spaceGLFWCode), x: 0, y: 0),
            "space=\(spaceGLFWCode)"
        )
        let unknownKeyEncoded = JniInputEventCodec.encode(.keyDown(symbol: "fclce-no-such-key-symbol"))
        check(
            "JniInputEventCodec 未知键符 code 回退 -1（不猜测键码）",
            unknownKeyEncoded == JniInputEvent(kind: 0, code: -1, x: 0, y: 0),
            "code=\(unknownKeyEncoded.code)"
        )
        let gamepadPressedEncoded = JniInputEventCodec.encode(.gamepadButton(index: 3, pressed: true))
        let gamepadReleasedEncoded = JniInputEventCodec.encode(.gamepadButton(index: 3, pressed: false))
        check(
            "JniInputEventCodec gamepadButton 映射到 kind=5 且 pressed 编成 1/0",
            gamepadPressedEncoded == JniInputEvent(kind: 5, code: 3, x: 1, y: 0)
                && gamepadReleasedEncoded == JniInputEvent(kind: 5, code: 3, x: 0, y: 0),
            "pressed=\(gamepadPressedEncoded.x) released=\(gamepadReleasedEncoded.x)"
        )
        let gyroscopeEncoded = JniInputEventCodec.encode(.gyroscope(x: 0.125, y: 0.5, z: 0.875))
        check(
            "JniInputEventCodec gyroscope 映射到 kind=7 且忽略 y、x/z 落到 (x,y)",
            gyroscopeEncoded == JniInputEvent(kind: 7, code: 0, x: 0.125, y: 0.875),
            "x=\(gyroscopeEncoded.x) y=\(gyroscopeEncoded.y)"
        )

        // 15.5 displayText 诚实性：所有分支都含「未真机验证」「不能进游戏」。
        let pushOutcomes: [JniInputPushOutcome] = [
            .pushed,
            .notReady,
            .failed("fclce_bridge_input_push 返回 -2")
        ]
        check(
            "JniInputPushOutcome 全部分支（pushed/notReady/failed）displayText 含未真机验证与不能进游戏",
            pushOutcomes.allSatisfy { $0.displayText.contains("未真机验证") && $0.displayText.contains("不能进游戏") },
            pushOutcomes.map { $0.displayText }.joined(separator: " | ")
        )
        let bridgeLoadStatuses: [JniBridgeLoadStatus] = [
            .missing,
            .loaded(apiVersion: 1, inputReady: true),
            .loaded(apiVersion: 1, inputReady: false),
            .failed("dlopen 失败：libfclcebridge.dylib")
        ]
        check(
            "JniBridgeLoadStatus 全部分支（missing/loaded/failed）displayText 含未真机验证与不能进游戏，且 loaded 文案交代 JVM 已销毁/不可推送",
            bridgeLoadStatuses.allSatisfy { $0.displayText.contains("未真机验证") && $0.displayText.contains("不能进游戏") }
                && bridgeLoadStatuses[1].isInputReady
                && !bridgeLoadStatuses[2].isInputReady
                && bridgeLoadStatuses[1].isLoaded
                && !bridgeLoadStatuses[0].isLoaded
                && bridgeLoadStatuses[1].displayText.contains("输入回环就绪=是")
                && bridgeLoadStatuses[2].displayText.contains("输入回环就绪=否")
                && bridgeLoadStatuses[1].displayText.contains("JLI 自检返回前 JVM 已销毁")
                && bridgeLoadStatuses[1].displayText.contains("R2.3"),
            bridgeLoadStatuses.map { $0.displayText }.joined(separator: " | ")
        )

        // 15.6 GraphicsBridgeReport：primaryChainLoadable 判定、summary 诚实句、detailLines 覆盖范围。
        func makeGraphicsProbeResult(_ id: String, _ status: GraphicsLibraryLoadStatus) -> GraphicsLibraryProbeResult {
            let relativePath = GraphicsBridgeCatalog.libraries.first { $0.id == id }?.relativePath
                ?? "renderers/unknown.dylib"
            return GraphicsLibraryProbeResult(id: id, displayName: id, relativePath: relativePath, status: status)
        }
        let reportLibraries: [GraphicsLibraryProbeResult] = [
            makeGraphicsProbeResult("gl4es", .loaded(resolved: 5, total: 5, missing: [])),
            makeGraphicsProbeResult("metalangle_egl", .loaded(resolved: 7, total: 7, missing: [])),
            makeGraphicsProbeResult("metalangle_gles", .loaded(resolved: 7, total: 7, missing: [])),
            makeGraphicsProbeResult("moltenvk", .loaded(resolved: 5, total: 5, missing: [])),
            makeGraphicsProbeResult("osmesa", .loaded(resolved: 5, total: 5, missing: [])),
            makeGraphicsProbeResult("glapi", .loaded(resolved: 2, total: 2, missing: [])),
            makeGraphicsProbeResult("virgl", .loaded(resolved: 3, total: 3, missing: []))
        ]
        let reportNatives: [LwjglNativePlatformStatus] = [
            LwjglNativePlatformStatus(version: "3.3.3", name: "liblwjgl.dylib", platform: .ios),
            LwjglNativePlatformStatus(version: "3.3.3", name: "libglfw.dylib", platform: .macos)
        ]
        let healthyReport = GraphicsBridgeReport(
            generatedAt: Date(timeIntervalSince1970: 0),
            runtimeRootPath: "/App/Runtime",
            libraries: reportLibraries,
            lwjglNatives: reportNatives
        )
        let brokenReport = GraphicsBridgeReport(
            generatedAt: Date(timeIntervalSince1970: 0),
            runtimeRootPath: "/App/Runtime",
            libraries: [makeGraphicsProbeResult("gl4es", .missingFile)] + Array(reportLibraries.dropFirst()),
            lwjglNatives: reportNatives
        )
        let partialReport = GraphicsBridgeReport(
            generatedAt: Date(timeIntervalSince1970: 0),
            runtimeRootPath: "/App/Runtime",
            libraries: [
                makeGraphicsProbeResult("gl4es", .loaded(resolved: 4, total: 5, missing: ["glViewport"]))
            ] + Array(reportLibraries.dropFirst()),
            lwjglNatives: reportNatives
        )
        check(
            "GraphicsBridgeReport.summary 含 primaryChainLoadable 判定与未真机验证/不能进游戏",
            healthyReport.primaryChainLoadable
                && !brokenReport.primaryChainLoadable
                && !partialReport.primaryChainLoadable
                && healthyReport.summary().contains("primaryChainLoadable=true")
                && brokenReport.summary().contains("primaryChainLoadable=false")
                && healthyReport.summary().contains("已加载库 7/7")
                && healthyReport.summary().contains("未真机验证")
                && healthyReport.summary().contains("不能进游戏"),
            healthyReport.summary()
        )
        let healthyDetailLines = healthyReport.detailLines()
        check(
            "GraphicsBridgeReport.detailLines 覆盖运行时根 + 7 库 + LWJGL natives + 诚实说明且含 macOS 警告",
            healthyDetailLines.count == 1 + reportLibraries.count + reportNatives.count + 1
                && healthyDetailLines.contains { $0.contains("macOS 构建") && $0.contains("iOS 不可加载") }
                && healthyDetailLines.contains { $0.contains("未真机验证") },
            "行数=\(healthyDetailLines.count)"
        )

        // 15.7 graphicsBridgeProgramArguments：空/空白 → []；正常 → --runtime-root=<trim 后路径>。
        let emptyArguments = BundledJavaRuntimeCatalog.graphicsBridgeProgramArguments(runtimeRoot: "")
        let blankArguments = BundledJavaRuntimeCatalog.graphicsBridgeProgramArguments(runtimeRoot: " \n\t ")
        let trimmedArguments = BundledJavaRuntimeCatalog.graphicsBridgeProgramArguments(runtimeRoot: " /x/Runtime ")
        check(
            "graphicsBridgeProgramArguments 空/空白返回空数组，正常值去空白后拼 --runtime-root=",
            emptyArguments.isEmpty
                && blankArguments.isEmpty
                && trimmedArguments == ["--runtime-root=/x/Runtime"],
            trimmedArguments.joined(separator: " ")
        )

        // 15.8 JliLaunchMode 与 JliSelfCheckResult.mode（默认 .bootstrap、图形模式可区分）。
        let launchModes: [JliLaunchMode] = [.bootstrap, .graphicsBridge]
        check(
            "JliLaunchMode 两种模式 rawValue 为 bootstrap / graphicsBridge",
            launchModes.map { $0.rawValue } == ["bootstrap", "graphicsBridge"]
                && JliLaunchMode(rawValue: "graphicsBridge") == .graphicsBridge
                && JliLaunchMode(rawValue: "bootstrap") == .bootstrap,
            launchModes.map { $0.rawValue }.joined(separator: ",")
        )
        let defaultModeResult = JliSelfCheckResult.failure(javaMajor: .java21, error: .timeout)
        let graphicsModeResult = JliSelfCheckResult.failure(
            javaMajor: .java21,
            error: .launchReturned(1),
            returnCode: 1,
            mode: .graphicsBridge
        )
        check(
            "JliSelfCheckResult 默认 mode=.bootstrap，图形模式 summary/logFields 含 graphicsBridge",
            defaultModeResult.mode == .bootstrap
                && graphicsModeResult.mode == .graphicsBridge
                && graphicsModeResult.summary().contains("graphicsBridge")
                && graphicsModeResult.logFields()["mode"] == "graphicsBridge"
                && defaultModeResult.logFields()["mode"] == "bootstrap",
            "\(graphicsModeResult.logFields()["mode"] ?? "nil") / \(defaultModeResult.logFields()["mode"] ?? "nil")"
        )

        // 15.9 LwjglNativePlatformStatus.summary：iOS 可加载 vs macOS 构建不可加载。
        let iosNativeStatus = LwjglNativePlatformStatus(version: "3.4.1", name: "liblwjgl.dylib", platform: .ios)
        let macOSNativeStatus = LwjglNativePlatformStatus(version: "3.4.1", name: "libglfw.dylib", platform: .macos)
        let unknownNativeStatus = LwjglNativePlatformStatus(version: "3.4.1", name: "libunknown.dylib", platform: .unknown)
        check(
            "LwjglNativePlatformStatus.summary 区分 iOS 可加载 / macOS 构建（iOS 不可加载）/ 未知",
            iosNativeStatus.summary().contains("iOS 可加载")
                && !iosNativeStatus.summary().contains("iOS 不可加载")
                && macOSNativeStatus.summary().contains("macOS 构建")
                && macOSNativeStatus.summary().contains("iOS 不可加载")
                && unknownNativeStatus.summary().contains("未知")
                && unknownNativeStatus.summary().contains("iOS 不可加载"),
            "\(iosNativeStatus.summary()) | \(macOSNativeStatus.summary())"
        )

        return results
    }
}
