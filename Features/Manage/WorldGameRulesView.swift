import SwiftUI
import UIKit

/// 世界游戏规则管理页（v0.3.2，对齐安卓 v0.3.2 `GameRulePage`）：
/// - 分组展示 45 条内置规则：布尔用 Toggle，整数用数字键盘 TextField（实时校验，失焦/保存前均校验）；
/// - 未知规则键保留展示，按 `inferType` 类型推断校验（true/false 或整数），非 String 标签只读展示原样保留；
/// - 底部「保存」：只把变更键写入 `Data.GameRules` 对应 StringTag → NBT → gzip → 压缩自检 →
///   同目录保留最新一份 `level.dat.bak` → 原子替换 `level.dat`，成功/失败都给明确中文反馈；
/// - `level.dat` 缺失或 `Data.GameRules` 缺失时显示明确空态并禁用保存（绝不写入任何文件）。
struct WorldGameRulesView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    let world: WorldInfo
    let profileId: String

    init(world: WorldInfo, profileId: String) {
        self.world = world
        self.profileId = profileId
    }

    /// 页面加载状态。
    private enum LoadState: Equatable {
        case loading
        case ready
        case unavailable(String)
    }

    @State private var loadState: LoadState = .loading
    @State private var worldRules: GameRulesService.WorldGameRules? = nil
    @State private var booleanValues: [String: Bool] = [:]
    @State private var integerValues: [String: String] = [:]
    @State private var unknownValues: [String: String] = [:]
    @State private var integerErrors: [String: String] = [:]
    @State private var unknownErrors: [String: String] = [:]
    @State private var initialValues: [String: String] = [:]
    @State private var feedback: String = ""
    @State private var feedbackIsError: Bool = false
    @State private var autoFilledDefaults: Set<String> = []

    private var levelDatURL: URL {
        Paths.savesDirectory(profileId: profileId)
            .appendingPathComponent(world.folderName, isDirectory: true)
            .appendingPathComponent("level.dat")
    }

    private var displayWorldName: String {
        let name = worldRules?.worldName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? world.worldName : name
    }

    private var hasValidationErrors: Bool {
        !integerErrors.isEmpty || !unknownErrors.isEmpty
    }

    var body: some View {
        NavigationView {
            content
                .navigationTitle("游戏规则")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") {
                            presentationMode.wrappedValue.dismiss()
                        }
                    }
                }
                .onAppear(perform: load)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch loadState {
        case .loading:
            ProgressView("读取 level.dat…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable(let reason):
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Label("无法编辑游戏规则", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("世界：\(world.worldName)（目录 \(world.folderName)）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("level.dat 缺失或 Data.GameRules 缺失时严格禁用保存，不会写入或改动任何文件。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        case .ready:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("世界：\(displayWorldName)").font(.headline)
                        Text("规则值读写 level.dat 中 Data.GameRules 的 StringTag；只替换被修改的键，未知键与非 String 标签原样保留。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !autoFilledDefaults.isEmpty {
                            Text("存档未写入的规则按默认值显示（\(autoFilledDefaults.count) 条），未改动则不会写入存档。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    ForEach(GameRuleGroup.allCases, id: \.self) { group in
                        ruleGroupSection(group)
                    }

                    if let rules = worldRules {
                        if !rules.unknownKeys.isEmpty {
                            unknownRulesSection(rules)
                        }
                        if !rules.preservedNonStringKeys.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("原样保留的非字符串标签（\(rules.preservedNonStringKeys.count)）")
                                    .font(.subheadline.bold())
                                Text(rules.preservedNonStringKeys.joined(separator: "、"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("这些键不是 StringTag，本页不改动也不删除，保存时原样写回。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    saveSection

                    if !feedback.isEmpty {
                        Text(feedback)
                            .font(.footnote)
                            .foregroundStyle(feedbackIsError ? Color.orange : Color.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
        }
    }

    private func ruleGroupSection(_ group: GameRuleGroup) -> some View {
        let groupRules = GameRulesService.rules.filter { $0.group == group }
        return VStack(alignment: .leading, spacing: 10) {
            Text(group.title)
                .font(.subheadline.bold())
            ForEach(groupRules, id: \.id) { definition in
                ruleRow(definition)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func ruleRow(_ definition: GameRuleDefinition) -> some View {
        if definition.type == .boolean {
            Toggle(isOn: boolBinding(definition)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(definition.displayName).font(.footnote)
                    Text("\(definition.id) · 默认 \(definition.defaultValue)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(definition.displayName).font(.footnote)
                Text("\(definition.id) · 默认 \(definition.defaultValue) · 范围 \(definition.minValue)~\(definition.maxValue)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                TextField(definition.defaultValue, text: intBinding(definition))
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    .font(.footnote)
                if let error = integerErrors[definition.id] {
                    Text("校验失败：\(error)")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private func boolBinding(_ definition: GameRuleDefinition) -> Binding<Bool> {
        Binding(
            get: {
                booleanValues[definition.id]
                    ?? (GameRulesService.parseBoolean(definition.defaultValue) ?? false)
            },
            set: { newValue in
                booleanValues[definition.id] = newValue
                feedback = ""
                feedbackIsError = false
            }
        )
    }

    private func intBinding(_ definition: GameRuleDefinition) -> Binding<String> {
        Binding(
            get: { integerValues[definition.id] ?? definition.defaultValue },
            set: { newValue in
                integerValues[definition.id] = newValue
                validateIntegerRow(definition)
                feedback = ""
                feedbackIsError = false
            }
        )
    }

    private func unknownBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { unknownValues[key] ?? "" },
            set: { newValue in
                unknownValues[key] = newValue
                validateUnknownRow(key)
                feedback = ""
                feedbackIsError = false
            }
        )
    }

    private func unknownRulesSection(_ rules: GameRulesService.WorldGameRules) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("未知规则（内置规则表之外的键，原样保留，\(rules.unknownKeys.count) 条）")
                .font(.subheadline.bold())
            Text("值只接受 true/false 或整数；不改动则按原值写回。")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(rules.unknownKeys, id: \.self) { key in
                VStack(alignment: .leading, spacing: 4) {
                    Text(key).font(.footnote)
                    TextField("值", text: unknownBinding(key))
                        .textFieldStyle(.roundedBorder)
                        .font(.footnote)
                    if let error = unknownErrors[key] {
                        Text("校验失败：\(error)")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var saveSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: save) {
                Text("保存到 level.dat")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(hasValidationErrors)
            Text("路径：\(levelDatURL.path)")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("保存会先在同目录保留最新一份 level.dat.bak，再原子替换 level.dat；失败时原文件保持不变。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 加载

    private func load() {
        switch GameRulesService.read(levelDatURL: levelDatURL) {
        case .failure(let error):
            worldRules = nil
            loadState = .unavailable("\(error.reason)（\(error.code)）")
            Logging.error("游戏规则读取失败（\(world.folderName)）：\(error.reason)")
        case .success(let rules):
            guard rules.hasGameRules else {
                worldRules = nil
                loadState = .unavailable("level.dat 缺少 Data.GameRules 复合标签（该世界尚未生成规则数据）")
                return
            }
            worldRules = rules
            populate(from: rules)
            loadState = .ready
        }
    }

    private func populate(from rules: GameRulesService.WorldGameRules) {
        var bools: [String: Bool] = [:]
        var ints: [String: String] = [:]
        var unknown: [String: String] = [:]
        var initial: [String: String] = [:]
        var defaults: Set<String> = []
        var intErrors: [String: String] = [:]
        var unkErrors: [String: String] = [:]

        for definition in GameRulesService.rules {
            let raw = rules.values[definition.id]
            if raw == nil { defaults.insert(definition.id) }
            switch definition.type {
            case .boolean:
                let value = GameRulesService.parseBoolean(raw)
                    ?? (GameRulesService.parseBoolean(definition.defaultValue) ?? false)
                bools[definition.id] = value
                initial[definition.id] = GameRulesService.formatBoolean(value)
            case .integer:
                let text: String
                if let raw = raw {
                    let trimmed = GameRulesService.displayText(raw)
                    let result = GameRulesService.validateInteger(trimmed, definition: definition)
                    if result.isValid {
                        text = trimmed
                    } else {
                        text = trimmed.isEmpty ? definition.defaultValue : trimmed
                        intErrors[definition.id] = result.error.message
                    }
                } else {
                    text = definition.defaultValue
                }
                ints[definition.id] = text
                initial[definition.id] = text
            }
        }
        for key in rules.unknownKeys {
            let raw = rules.values[key] ?? ""
            unknown[key] = raw
            initial["unknown:" + key] = raw
            if GameRulesService.inferType(raw) == nil {
                unkErrors[key] = "不是合法布尔或整数"
            }
        }

        booleanValues = bools
        integerValues = ints
        unknownValues = unknown
        initialValues = initial
        autoFilledDefaults = defaults
        integerErrors = intErrors
        unknownErrors = unkErrors
    }

    // MARK: - 校验 / 保存

    private func validateIntegerRow(_ definition: GameRuleDefinition) {
        let raw = integerValues[definition.id] ?? ""
        let result = GameRulesService.validateInteger(raw, definition: definition)
        if result.isValid {
            integerErrors.removeValue(forKey: definition.id)
        } else {
            integerErrors[definition.id] = result.error.message
        }
    }

    private func validateUnknownRow(_ key: String) {
        let raw = unknownValues[key] ?? ""
        if GameRulesService.inferType(raw) == nil {
            unknownErrors[key] = "不是合法布尔或整数"
        } else {
            unknownErrors.removeValue(forKey: key)
        }
    }

    private func buildChanges() -> [String: String] {
        var changes: [String: String] = [:]
        for definition in GameRulesService.rules {
            let current: String
            switch definition.type {
            case .boolean:
                current = GameRulesService.formatBoolean(
                    booleanValues[definition.id] ?? (GameRulesService.parseBoolean(definition.defaultValue) ?? false)
                )
            case .integer:
                current = GameRulesService.displayText(integerValues[definition.id])
            }
            if current != (initialValues[definition.id] ?? "") {
                changes[definition.id] = current
            }
        }
        for key in unknownValues.keys.sorted() {
            let current = GameRulesService.displayText(unknownValues[key])
            if current != (initialValues["unknown:" + key] ?? "") {
                changes[key] = current
            }
        }
        return changes
    }

    private func save() {
        guard let rules = worldRules, loadState == .ready else {
            feedback = "保存失败：当前没有可保存的规则数据"
            feedbackIsError = true
            return
        }
        let changes = buildChanges()
        guard !changes.isEmpty else {
            feedback = "没有改动，无需保存"
            feedbackIsError = false
            return
        }
        // 保存前对所有行再跑一次校验（含未失焦的输入）。
        for definition in GameRulesService.rules where definition.type == .integer {
            validateIntegerRow(definition)
        }
        for key in unknownValues.keys {
            validateUnknownRow(key)
        }
        guard !hasValidationErrors else {
            feedback = "保存失败：存在校验未通过的规则，请修正后再保存"
            feedbackIsError = true
            return
        }
        switch GameRulesService.save(changes: changes, rules: rules, levelDatURL: levelDatURL) {
        case .failure(let error):
            feedback = "保存失败：\(error.reason)（\(error.code)）"
            feedbackIsError = true
            Logging.error("游戏规则保存失败（\(world.folderName)）：\(error.reason)")
        case .success(let report):
            feedback = "已保存 \(report.changedKeys.count) 条规则（写入 \(report.bytesWritten) 字节）" +
                (report.backupPath.isEmpty ? "" : "，已保留最新 level.dat.bak")
            feedbackIsError = false
            Logging.structured("游戏规则已保存", fields: [
                "world": world.folderName,
                "changed": report.changedKeys.joined(separator: ","),
                "bytes": "\(report.bytesWritten)"
            ])
            reloadAfterSave()
            // 刷新世界索引（合并式扫描不丢失 identifier / 备份计数 / 待快照标记）。
            if !profileId.isEmpty {
                _ = container.worldStore.scanDirectory(profileId: profileId)
            }
        }
    }

    /// 保存成功后重新读取 level.dat，保证界面与磁盘一致（失败保留已经写盘的反馈）。
    private func reloadAfterSave() {
        let previousFeedback = feedback
        switch GameRulesService.read(levelDatURL: levelDatURL) {
        case .success(let rules):
            worldRules = rules
            populate(from: rules)
            loadState = rules.hasGameRules ? .ready : .unavailable("保存后读取 level.dat 缺少 Data.GameRules")
        case .failure(let error):
            loadState = .unavailable("保存后重新读取失败：\(error.reason)")
        }
        feedback = previousFeedback
        feedbackIsError = false
    }
}
