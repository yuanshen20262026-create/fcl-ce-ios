import SwiftUI

/// 启动进度遮罩（L-04）：自绘进度覆盖层。
struct LaunchProgressOverlay: View {
    var message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .edgesIgnoringSafeArea(.all)
            VStack(spacing: 14) {
                ProgressView()
                    .progressViewStyle(.circular)
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(40)
        }
    }
}
