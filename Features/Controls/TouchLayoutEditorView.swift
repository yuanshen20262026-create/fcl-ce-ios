import SwiftUI

/// 触控布局编辑器（T-01/T-06/T-09）：归一化坐标按钮/方向控件编辑 + 疾跑开关/阈值/键值。
struct TouchLayoutEditorView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var layout: TouchLayout
    @State private var feedback = ""

    /// 疾跑键值常用候选（纯输入便捷项，允许自定义）。
    private static let commonKeycodes: [String] = [
        "leftctrl", "leftshift", "leftalt", "e", "r", "f", "q"
    ]

    init() {
        _layout = State(initialValue: TouchLayout.blank)
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 12) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.gray.opacity(0.15))
                    ForEach(layout.buttons) { button in
                        Button(button.caption) {
                            feedback = "按钮：\(button.caption) → \(button.keySymbol)"
                        }
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.blue.opacity(0.7)))
                        .foregroundStyle(.white)
                        .position(
                            x: CGFloat(button.centerX) * geo.size.width,
                            y: CGFloat(button.centerY) * geo.size.height
                        )
                    }
                    ForEach(layout.directionPads) { pad in
                        Circle()
                            .fill(Color.green.opacity(0.4))
                            .frame(width: CGFloat(pad.radius) * geo.size.width,
                                   height: CGFloat(pad.radius) * geo.size.width)
                            .position(
                                x: CGFloat(pad.centerX) * geo.size.width,
                                y: CGFloat(pad.centerY) * geo.size.height
                            )
                    }
                }
                .frame(height: 260)

                Form {
                    Section("布局名称") {
                        TextField("名称", text: $layout.layoutName)
                    }
                    Section("选项") {
                        Toggle("摇杆上滑疾跑", isOn: $layout.sprintOnSwipe)
                        Stepper("画布缩放：\(layout.canvasScale, specifier: "%.1f")",
                                value: $layout.canvasScale, in: 0.5...2.0, step: 0.1)
                    }
                    Section("摇杆上滑疾跑（阈值与键值）") {
                        Text("触发阈值：\(Int((layout.effectiveSprintThreshold * 100).rounded()))%（10%~100%，默认 80%）")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Slider(value: thresholdBinding, in: 0.1...1.0, step: 0.05) {
                            Text("疾跑阈值")
                        }
                        TextField("疾跑键值（默认 leftctrl）", text: rawKeycodeBinding)
                            .textFieldStyle(.roundedBorder)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        Picker("常用键值", selection: effectiveKeycodeBinding) {
                            ForEach(keycodeOptions, id: \.self) { key in
                                Text(key).tag(key)
                            }
                        }
                        .pickerStyle(.menu)
                        Text("生效键值：\(layout.effectiveSprintKeycode)；空白自动回退 leftctrl。保存布局后随 JSON 与分享码一并保留。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        Button("保存布局") { save() }
                    }
                    if !feedback.isEmpty {
                        Section { Text(feedback).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("布局编辑")
    }

    // MARK: - 疾跑阈值 / 键值绑定（T-06）

    /// 阈值滑块绑定：读写均夹紧到 0.1...1.0。
    private var thresholdBinding: Binding<Float> {
        Binding(
            get: { layout.effectiveSprintThreshold },
            set: { newValue in
                layout.sprintThreshold = min(1.0, max(0.1, newValue))
            }
        )
    }

    /// 键值输入框绑定：保留用户输入原值（可为空，保存/生效时再回退默认）。
    private var rawKeycodeBinding: Binding<String> {
        Binding(
            get: { layout.sprintKeycode ?? TouchLayout.defaultSprintKeycode },
            set: { newValue in
                layout.sprintKeycode = newValue
            }
        )
    }

    /// 常用键值 Picker 绑定：展示已生效值，选择后写回原值。
    private var effectiveKeycodeBinding: Binding<String> {
        Binding(
            get: { layout.effectiveSprintKeycode },
            set: { newValue in
                layout.sprintKeycode = newValue
            }
        )
    }

    /// 常用候选 + 当前自定义值（避免 Picker 选中项不在候选中导致空白）。
    private var keycodeOptions: [String] {
        let current = layout.effectiveSprintKeycode
        var options = Self.commonKeycodes
        if !options.contains(current) {
            options.insert(current, at: 0)
        }
        return options
    }

    private func save() {
        try? container.layoutStore.save(layout)
        feedback = "已保存：\(layout.layoutName)（疾跑阈值 \(Int((layout.effectiveSprintThreshold * 100).rounded()))% · 键值 \(layout.effectiveSprintKeycode)）"
    }
}
