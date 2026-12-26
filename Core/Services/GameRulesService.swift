import Foundation

/// 游戏规则类型（对齐安卓 `GameRules.kt` 的 RuleType）。
enum GameRuleType: String, Equatable {
    case boolean
    case integer
}

/// 游戏规则分组（对齐安卓 RuleGroup；标题为简体中文）。
enum GameRuleGroup: String, CaseIterable, Equatable {
    case timeWeather
    case mobSpawn
    case player
    case worldBlock
    case biomeRaid
    case advancedCommand

    var title: String {
        switch self {
        case .timeWeather: return "时间与天气"
        case .mobSpawn: return "生物与生成"
        case .player: return "玩家"
        case .worldBlock: return "世界与方块"
        case .biomeRaid: return "生物群系与袭击"
        case .advancedCommand: return "高级 / 命令与性能"
        }
    }
}

/// 单条规则定义（id / 类型 / 默认值 / 取值范围 / 分组 / 中文名）。
struct GameRuleDefinition: Equatable {
    let id: String
    let type: GameRuleType
    let defaultValue: String
    let minValue: Int
    let maxValue: Int
    let group: GameRuleGroup
    let displayName: String
}

/// 整数校验错误（对齐安卓 IntegerError）。
enum GameRuleIntegerError: String, Equatable {
    case none
    case empty
    case notInteger
    case outOfRange

    var message: String {
        switch self {
        case .none: return ""
        case .empty: return "不能为空"
        case .notInteger: return "不是合法整数"
        case .outOfRange: return "超出允许范围"
        }
    }
}

/// 整数校验结果。
struct GameRuleIntegerResult: Equatable {
    var value: Int? = nil
    var error: GameRuleIntegerError = .none

    var isValid: Bool { error == .none }
}

/// 游戏规则管理服务（v0.3.2，对齐安卓 v0.3.2 `GameRules.kt` / `GameRuleNbt`）。
/// 世界存档 `level.dat` 为 gzip 压缩的 NBT，规则位于 `Data.GameRules`（Compound；
/// 每条 key = 规则 id → StringTag，如 `"true"` / `"false"` / `"3"`）。
/// 能力边界：
/// - 只修改变更的规则键对应的 StringTag，其余条目（含未知键与未知标签类型）原样保留并保序；
/// - 不提供「恢复默认」批量写入（Android 有 resetDefaults；iOS 侧仅展示默认值、由用户逐项改回）；
/// - 写入路径：NBT 序列化 → gzip → 压缩自检 → 先写 `level.dat.bak`（保留最新一份）→ 原子替换 `level.dat`；
///   任一步失败都返回明确 `FclError`，原 `level.dat` 不被破坏。
enum GameRulesService {
    /// 内置规则表（45 条，与安卓 `GameRuleDefinitions.rules` 的 id / 类型 / 默认值 / 范围 / 分组一致）。
    static let rules: [GameRuleDefinition] = [
        // 时间与天气
        GameRuleDefinition(id: "doDaylightCycle", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .timeWeather, displayName: "昼夜循环"),
        GameRuleDefinition(id: "doWeatherCycle", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .timeWeather, displayName: "天气循环"),
        GameRuleDefinition(id: "doFireTick", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .timeWeather, displayName: "火焰蔓延"),
        GameRuleDefinition(id: "randomTickSpeed", type: .integer, defaultValue: "3", minValue: 0, maxValue: 65536, group: .timeWeather, displayName: "随机刻速度"),
        GameRuleDefinition(id: "snowAccumulationHeight", type: .integer, defaultValue: "1", minValue: 0, maxValue: 16, group: .timeWeather, displayName: "积雪高度"),

        // 生物与生成
        GameRuleDefinition(id: "doMobSpawning", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "生物生成"),
        GameRuleDefinition(id: "doMobLoot", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "生物掉落物"),
        GameRuleDefinition(id: "doInsomnia", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "幻翼生成"),
        GameRuleDefinition(id: "doPatrolSpawning", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "巡逻队生成"),
        GameRuleDefinition(id: "doTraderSpawning", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "流浪商人生成"),
        GameRuleDefinition(id: "doWardenSpawning", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "监守者生成"),
        GameRuleDefinition(id: "mobGriefing", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .mobSpawn, displayName: "生物破坏"),
        GameRuleDefinition(id: "maxEntityCramming", type: .integer, defaultValue: "24", minValue: 0, maxValue: 1000, group: .mobSpawn, displayName: "实体挤压上限"),

        // 玩家
        GameRuleDefinition(id: "keepInventory", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .player, displayName: "死亡保留物品栏"),
        GameRuleDefinition(id: "naturalRegeneration", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "自然恢复生命"),
        GameRuleDefinition(id: "fallDamage", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "摔落伤害"),
        GameRuleDefinition(id: "fireDamage", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "火焰伤害"),
        GameRuleDefinition(id: "drowningDamage", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "溺水伤害"),
        GameRuleDefinition(id: "freezeDamage", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "冰冻伤害"),
        GameRuleDefinition(id: "pvp", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "玩家互相伤害"),
        GameRuleDefinition(id: "doImmediateRespawn", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .player, displayName: "立即重生"),
        GameRuleDefinition(id: "showDeathMessages", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "显示死亡消息"),
        GameRuleDefinition(id: "announceAdvancements", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "公告进度"),
        GameRuleDefinition(id: "playersSleepingPercentage", type: .integer, defaultValue: "100", minValue: 0, maxValue: 100, group: .player, displayName: "入睡玩家比例"),
        GameRuleDefinition(id: "spectatorsGenerateChunks", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .player, displayName: "旁观者加载区块"),
        GameRuleDefinition(id: "disableElytraMovementCheck", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .player, displayName: "禁用鞘翅移动检测"),

        // 世界与方块
        GameRuleDefinition(id: "doTileDrops", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "方块掉落物"),
        GameRuleDefinition(id: "doEntityDrops", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "实体掉落物"),
        GameRuleDefinition(id: "doVinesSpread", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "藤蔓蔓延"),
        GameRuleDefinition(id: "waterSourceConversion", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "水源转换"),
        GameRuleDefinition(id: "lavaSourceConversion", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "熔岩源转换"),
        GameRuleDefinition(id: "blockExplosionDropDecay", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "方块爆炸掉落衰减"),
        GameRuleDefinition(id: "mobExplosionDropDecay", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "生物爆炸掉落衰减"),
        GameRuleDefinition(id: "tntExplosionDropDecay", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .worldBlock, displayName: "TNT 爆炸掉落衰减"),

        // 生物群系与袭击
        GameRuleDefinition(id: "universalAnger", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .biomeRaid, displayName: "通用愤怒"),
        GameRuleDefinition(id: "forgiveDeadPlayers", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .biomeRaid, displayName: "原谅死亡玩家"),
        GameRuleDefinition(id: "disableRaids", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .biomeRaid, displayName: "禁用袭击"),

        // 高级 / 命令与性能
        GameRuleDefinition(id: "commandBlockOutput", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .advancedCommand, displayName: "命令方块输出"),
        GameRuleDefinition(id: "sendCommandFeedback", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .advancedCommand, displayName: "命令反馈"),
        GameRuleDefinition(id: "logAdminCommands", type: .boolean, defaultValue: "true", minValue: 0, maxValue: 0, group: .advancedCommand, displayName: "记录管理员命令"),
        GameRuleDefinition(id: "reducedDebugInfo", type: .boolean, defaultValue: "false", minValue: 0, maxValue: 0, group: .advancedCommand, displayName: "精简调试信息"),
        GameRuleDefinition(id: "maxCommandChainLength", type: .integer, defaultValue: "65536", minValue: 0, maxValue: Int.max, group: .advancedCommand, displayName: "命令链长度上限"),
        GameRuleDefinition(id: "maxCommandForkCount", type: .integer, defaultValue: "65536", minValue: 0, maxValue: Int.max, group: .advancedCommand, displayName: "命令分叉上限"),
        GameRuleDefinition(id: "commandModificationBlockLimit", type: .integer, defaultValue: "32768", minValue: 1, maxValue: Int.max, group: .advancedCommand, displayName: "命令修改方块上限"),
        GameRuleDefinition(id: "spawnRadius", type: .integer, defaultValue: "10", minValue: 0, maxValue: 1000, group: .advancedCommand, displayName: "出生点半径")
    ]

    /// 规则 id → 定义（查表用）。
    static let rulesById: [String: GameRuleDefinition] = {
        var map: [String: GameRuleDefinition] = [:]
        for rule in rules { map[rule.id] = rule }
        return map
    }()

    // MARK: - 纯函数：规则值解析 / 校验

    /// 纯函数：布尔文本解析（大小写与首尾空白容错），非法返回 nil。
    static func parseBoolean(_ raw: String?) -> Bool? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    /// 纯函数：布尔值 → 存档文本（"true" / "false"）。
    static func formatBoolean(_ value: Bool) -> String {
        value ? "true" : "false"
    }

    /// 纯函数：布尔翻转（无法解析时按默认值翻转）。
    static func toggledBoolean(_ raw: String?, defaultValue: String) -> String {
        let current = parseBoolean(raw) ?? parseBoolean(defaultValue) ?? false
        return formatBoolean(!current)
    }

    /// 纯函数：整数校验（空 / 非整数 / 超出规则范围分别返回对应错误）。
    static func validateInteger(_ raw: String?, definition: GameRuleDefinition) -> GameRuleIntegerResult {
        let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty {
            return GameRuleIntegerResult(value: nil, error: .empty)
        }
        guard let parsed = Int(text) else {
            return GameRuleIntegerResult(value: nil, error: .notInteger)
        }
        if parsed < definition.minValue || parsed > definition.maxValue {
            return GameRuleIntegerResult(value: parsed, error: .outOfRange)
        }
        return GameRuleIntegerResult(value: parsed, error: .none)
    }

    /// 纯函数：未知规则值的类型推断（仅识别严格 true/false 或十进制整数文本）。
    static func inferType(_ raw: String?) -> GameRuleType? {
        if parseBoolean(raw) != nil { return .boolean }
        let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty, Int(text) != nil { return .integer }
        return nil
    }

    /// 纯函数：展示文本（去掉首尾空白，nil 视为空串）。
    static func displayText(_ raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - level.dat 读取 / 写回

    /// 从 `level.dat` 解析出的规则文档（保留原始 NBT 树与未知键）。
    struct WorldGameRules: Equatable {
        var document: NBTDocument
        var worldName: String = ""
        var hasGameRules: Bool = false
        /// `Data.GameRules` 中所有 StringTag 值（含未知键）。
        var values: [String: String] = [:]
        /// StringTag 但不在内置规则表里的键名（保序）。
        var unknownKeys: [String] = []
        /// 非 StringTag 的未知条目（原样保留、不可编辑）。
        var preservedNonStringKeys: [String] = []
    }

    /// 写回报告。
    struct WriteReport: Equatable {
        var levelDatPath: String = ""
        var backupPath: String = ""
        var changedKeys: [String] = []
        var bytesWritten: Int = 0
    }

    /// 纯函数：从 NBT 文档提取 `Data.GameRules`；缺少 `Data` 返回 nil。
    static func extract(from document: NBTDocument) -> WorldGameRules? {
        guard let dataEntries = NBTCodec.compoundEntries(named: "Data", in: document.root) else {
            return nil
        }
        let worldName = NBTCodec.stringValue(named: "LevelName", in: dataEntries) ?? ""
        guard let gameRulesEntries = NBTCodec.compoundEntries(named: "GameRules", in: dataEntries) else {
            return WorldGameRules(document: document, worldName: worldName, hasGameRules: false)
        }
        var values: [String: String] = [:]
        var unknown: [String] = []
        var preserved: [String] = []
        for entry in gameRulesEntries {
            if case .string(let value) = entry.value {
                values[entry.name] = value
                if rulesById[entry.name] == nil {
                    unknown.append(entry.name)
                }
            } else {
                preserved.append(entry.name)
            }
        }
        return WorldGameRules(
            document: document,
            worldName: worldName,
            hasGameRules: true,
            values: values,
            unknownKeys: unknown,
            preservedNonStringKeys: preserved
        )
    }

    /// 纯函数：把变更写回 `Data.GameRules` 对应 StringTag（只替换目标键，其它条目顺序与内容不变）。
    static func apply(changes: [String: String], to rules: WorldGameRules) -> NBTDocument {
        var document = rules.document
        var dataEntries = NBTCodec.compoundEntries(named: "Data", in: document.root) ?? []
        var gameRulesEntries = NBTCodec.compoundEntries(named: "GameRules", in: dataEntries) ?? []
        for key in changes.keys.sorted() {
            guard let value = changes[key] else { continue }
            NBTCodec.setString(value, named: key, in: &gameRulesEntries)
        }
        NBTCodec.setCompound(gameRulesEntries, named: "GameRules", in: &dataEntries)
        NBTCodec.setCompound(dataEntries, named: "Data", in: &document.root)
        return document
    }

    /// 纯函数：保存前校验变更集；空数组表示全部合法。
    static func validate(changes: [String: String]) -> [String] {
        var errors: [String] = []
        for key in changes.keys.sorted() {
            let raw = changes[key] ?? ""
            if let definition = rulesById[key] {
                switch definition.type {
                case .boolean:
                    if parseBoolean(raw) == nil {
                        errors.append("\(definition.displayName)（\(key)）只能为 true 或 false")
                    }
                case .integer:
                    let result = validateInteger(raw, definition: definition)
                    if !result.isValid {
                        var message = "\(definition.displayName)（\(key)）\(result.error.message)"
                        if result.error == .outOfRange {
                            message += "（\(definition.minValue)~\(definition.maxValue)）"
                        }
                        errors.append(message)
                    }
                }
            } else {
                if displayText(raw).isEmpty || inferType(raw) == nil {
                    errors.append("未知规则 \(key) 的值只能为 true/false 或整数")
                }
            }
        }
        return errors
    }

    /// 读取 `level.dat`：解 gzip → 解析 NBT → 提取 `Data.GameRules`。
    static func read(levelDatURL: URL) -> Result<WorldGameRules, FclError> {
        guard let raw = AtomicFile.readIfExists(from: levelDatURL) else {
            return .failure(FclError.make("GAME_RULES_NO_LEVEL_DAT", "找不到 level.dat（无法读取游戏规则）"))
        }
        guard let inflated = GzipCodec.gunzip(raw) else {
            return .failure(FclError.make("GAME_RULES_DECOMPRESS_FAILED", "level.dat 解压失败（可能不是合法 gzip）"))
        }
        guard let document = NBTCodec.parse(inflated) else {
            return .failure(FclError.make("GAME_RULES_NBT_FAILED", "level.dat NBT 解析失败"))
        }
        guard let extracted = extract(from: document) else {
            return .failure(FclError.make("GAME_RULES_NO_DATA", "level.dat 缺少 Data 复合标签"))
        }
        return .success(extracted)
    }

    /// 写回 `level.dat`：校验 → 只替换目标 StringTag → NBT → gzip → 压缩自检 → 先写 `level.dat.bak` → 原子替换。
    /// 任一步失败都返回明确 `FclError`，原 `level.dat` 不被破坏。
    static func save(
        changes: [String: String],
        rules: WorldGameRules,
        levelDatURL: URL
    ) -> Result<WriteReport, FclError> {
        guard rules.hasGameRules else {
            return .failure(FclError.make("GAME_RULES_EMPTY", "该世界 level.dat 缺少 Data.GameRules，无法保存"))
        }
        let errors = validate(changes: changes)
        guard errors.isEmpty else {
            return .failure(FclError.make("GAME_RULES_INVALID", errors.joined(separator: "；")))
        }
        guard !changes.isEmpty else {
            return .failure(FclError.make("GAME_RULES_NO_CHANGES", "没有需要保存的规则改动"))
        }
        let updatedDocument = apply(changes: changes, to: rules)
        let nbtData = NBTCodec.serialize(updatedDocument)
        guard let gzipData = GzipCodec.gzip(nbtData) else {
            return .failure(FclError.make("GAME_RULES_COMPRESS_FAILED", "level.dat 压缩失败"))
        }
        guard GzipCodec.gunzip(gzipData) == nbtData else {
            return .failure(FclError.make("GAME_RULES_COMPRESS_CHECK_FAILED", "压缩自检失败（解压结果与写入内容不一致），未写入 level.dat"))
        }
        let backupURL = levelDatURL.deletingLastPathComponent().appendingPathComponent("level.dat.bak")
        let original = AtomicFile.readIfExists(from: levelDatURL)
        do {
            if let original = original, !original.isEmpty {
                try AtomicFile.write(original, to: backupURL)
            }
            try AtomicFile.write(gzipData, to: levelDatURL)
        } catch {
            return .failure(FclError.make("GAME_RULES_WRITE_FAILED", "写入 level.dat 失败（原文件保持不变）", underlying: error))
        }
        return .success(WriteReport(
            levelDatPath: levelDatURL.path,
            backupPath: original == nil ? "" : backupURL.path,
            changedKeys: changes.keys.sorted(),
            bytesWritten: gzipData.count
        ))
    }
}
