import SwiftUI

/// 触控布局编辑器（T-01/T-06/T-09）：归一化坐标按钮/方向控件编辑 + 疾跑开关。
struct TouchLayoutEditorView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var layout: TouchLayout
    @State private var feedback = ""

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

    private func save() {
        try? container.layoutStore.save(layout)
        feedback = "已保存：\(layout.layoutName)"
    }
}
