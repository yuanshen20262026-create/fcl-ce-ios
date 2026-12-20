import Foundation

/// 模组依赖解析与冲突判定（M-04~M-07/M-11/M-12）。
final class DependencyResolver {
    static let shared = DependencyResolver()

    /// 冲突项（Identifiable 便于 SwiftUI 列表）。
    struct Conflict: Identifiable, Hashable {
        var modIdentifier: String
        var reason: String
        var severity: String = "warning"
        var id: String { modIdentifier + "|" + reason }
    }

    /// 修复计划：缺失前置 + 冲突 + 建议渲染器。
    struct RepairPlan {
        var missingIdentifiers: [String] = []
        var conflicts: [Conflict] = []
        var suggestedRenderer: String? = nil
    }

    /// 分析一组模组的依赖闭包与冲突。
    func analyze(
        mods: [ModInfo],
        minecraftVersion: String,
        loader: LauncherProfile.LoaderFlavor
    ) -> RepairPlan {
        let known = Set(mods.map { $0.identifier.lowercased() })
        var missing: [String] = []
        var conflicts: [Conflict] = []

        for mod in mods {
            for dependency in mod.requiredBy where !known.contains(dependency.lowercased()) {
                if !missing.contains(dependency) { missing.append(dependency) }
            }
            for conflicting in mod.conflictingWith where known.contains(conflicting.lowercased()) {
                conflicts.append(Conflict(
                    modIdentifier: mod.identifier,
                    reason: "\(mod.preferredName) 与 \(conflicting) 冲突",
                    severity: "error"
                ))
            }
            if !mod.targetMinecraft.isEmpty
                && mod.targetMinecraft != minecraftVersion
                && mod.targetMinecraft != "all" {
                conflicts.append(Conflict(
                    modIdentifier: mod.identifier,
                    reason: "\(mod.preferredName) 面向 \(mod.targetMinecraft)，与当前 \(minecraftVersion) 不符",
                    severity: "warning"
                ))
            }
            if mod.loader != .plain && mod.loader != loader {
                conflicts.append(Conflict(
                    modIdentifier: mod.identifier,
                    reason: "\(mod.preferredName) 需要 \(mod.loader.displayName) 加载器",
                    severity: "error"
                ))
            }
        }

        return RepairPlan(
            missingIdentifiers: missing,
            conflicts: conflicts,
            suggestedRenderer: rendererSuggestion(for: mods)
        )
    }

    /// 导入前快检（M-11）：不合规返回错误，合规返回 nil。
    func preimportCheck(
        candidate: ModInfo,
        minecraftVersion: String,
        loader: LauncherProfile.LoaderFlavor
    ) -> FclError? {
        if candidate.loader != .plain && candidate.loader != loader {
            return FclError.make("LOADER_MISMATCH", "加载器不匹配：\(candidate.loader.displayName)")
        }
        if !candidate.targetMinecraft.isEmpty
            && candidate.targetMinecraft != minecraftVersion
            && candidate.targetMinecraft != "all" {
            return FclError.make("VERSION_MISMATCH", "游戏版本不匹配：\(candidate.targetMinecraft)")
        }
        return nil
    }

    /// 渲染器预设绑定建议（M-12）。
    func rendererSuggestion(for mods: [ModInfo]) -> String? {
        if mods.contains(where: { $0.loader == .optiFine }) { return "metalGL" }
        return nil
    }
}
