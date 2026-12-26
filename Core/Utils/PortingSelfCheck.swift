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

        return results
    }
}
