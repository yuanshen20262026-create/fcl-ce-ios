import Foundation

/// M4 最小立方体几何自检场景（纯数据 + 确定性纯函数）。
/// 只绘制一个带深度测试的自转单色立方体，用于证明 Metal 管线可画带深度的几何体；
/// **不是 Minecraft 方块、不是游戏画面**。UI/日志/`accessibilityLabel` 均须如实标注。
enum BlockScene {
    /// 单个顶点 6 个 Float：position(3) + color(3)，stride = 24 字节。
    static let vertexStride: Int = 6 * MemoryLayout<Float>.stride
    /// 6 面 × 6 索引 = 36 个 UInt16 索引（逆时针绕序，背面剔除友好）。
    static let indexCount: Int = 36

    /// 6 面 24 顶点（每面独立法线朝向与可区分颜色，便于深度遮挡自检）。
    static let cubeVertices: [Float] = {
        let s: Float = 0.5
        // (颜色 RGB, 4 个逆时针角点)
        let faces: [([Float], [(Float, Float, Float)])] = [
            // +Z 正面
            ([0.85, 0.35, 0.30], [(-s, -s, s), (s, -s, s), (s, s, s), (-s, s, s)]),
            // -Z 背面
            ([0.30, 0.70, 0.85], [(s, -s, -s), (-s, -s, -s), (-s, s, -s), (s, s, -s)]),
            // +X 右面
            ([0.40, 0.80, 0.45], [(s, -s, s), (s, -s, -s), (s, s, -s), (s, s, s)]),
            // -X 左面
            ([0.90, 0.75, 0.30], [(-s, -s, -s), (-s, -s, s), (-s, s, s), (-s, s, -s)]),
            // +Y 顶面
            ([0.95, 0.95, 0.95], [(-s, s, s), (s, s, s), (s, s, -s), (-s, s, -s)]),
            // -Y 底面
            ([0.50, 0.45, 0.75], [(-s, -s, -s), (s, -s, -s), (s, -s, s), (-s, -s, s)])
        ]
        var flattened: [Float] = []
        flattened.reserveCapacity(24 * 6)
        for (color, corners) in faces {
            for corner in corners {
                flattened.append(corner.0)
                flattened.append(corner.1)
                flattened.append(corner.2)
                flattened.append(color[0])
                flattened.append(color[1])
                flattened.append(color[2])
            }
        }
        return flattened
    }()

    /// 36 个 UInt16 索引：每面 2 个三角形（v0,v1,v2）、（v0,v2,v3）。
    static let cubeIndices: [UInt16] = {
        var indices: [UInt16] = []
        indices.reserveCapacity(36)
        for face in 0..<6 {
            let base = UInt16(face * 4)
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        return indices
    }()

    /// 生成列主序 16 Float MVP：透视投影 × 双轴缓慢自转 × 相机后移。
    /// 纯函数，不依赖任何设备或时间源；相同输入必得相同输出。
    /// Metal NDC 深度区间为 [0, 1]，故透视矩阵将视空间 z=-near 映射到 0、z=-far 映射到 1。
    /// 本重载为既有行为（自动双轴自转：yaw = t × 0.5、pitch = t × 0.3），委托给旋转角重载，
    /// 输出与改前逐位一致（回归安全）。
    /// - Parameters:
    ///   - timeSeconds: 动画经过秒数。
    ///   - aspectRatio: drawable 宽高比（width / height），<= 0 时按 1 处理。
    /// - Returns: 列主序 4×4 矩阵展平的 16 个 Float。
    static func mvpColumnMajor(timeSeconds: Double, aspectRatio: Float) -> [Float] {
        let t = Float(timeSeconds)
        return mvpColumnMajor(yaw: t * 0.5, pitch: t * 0.3, aspectRatio: aspectRatio)
    }

    /// 生成列主序 16 Float MVP（旋转角由输入驱动或由时间驱动）。
    /// 与 `mvpColumnMajor(timeSeconds:aspectRatio:)` 使用同一套透视/平移/`rotateX * rotateY` 组合，
    /// 仅旋转角来源不同。
    /// - Parameters:
    ///   - yaw: 绕 Y 轴旋转角（弧度）。
    ///   - pitch: 绕 X 轴旋转角（弧度）。
    ///   - aspectRatio: drawable 宽高比（width / height），<= 0 时按 1 处理。
    /// - Returns: 列主序 4×4 矩阵展平的 16 个 Float。
    static func mvpColumnMajor(yaw: Float, pitch: Float, aspectRatio: Float) -> [Float] {
        let aspect = aspectRatio > 0 ? aspectRatio : 1.0
        let near: Float = 0.1
        let far: Float = 100.0
        let fovY: Float = 0.9  // 弧度（约 51.6°）
        let focal = 1.0 / tan(fovY / 2.0)

        // 透视投影（列主序）：m[col * 4 + row]
        let perspective: [Float] = [
            focal / aspect, 0, 0, 0,
            0, focal, 0, 0,
            0, 0, far / (near - far), -1,
            0, 0, far * near / (near - far), 0
        ]

        // 双轴旋转：Y 轴 yaw、X 轴 pitch。
        let angleY = yaw
        let angleX = pitch
        let cy = cos(angleY)
        let sy = sin(angleY)
        let cx = cos(angleX)
        let sx = sin(angleX)

        let rotateY: [Float] = [
            cy, 0, -sy, 0,
            0, 1, 0, 0,
            sy, 0, cy, 0,
            0, 0, 0, 1
        ]
        let rotateX: [Float] = [
            1, 0, 0, 0,
            0, cx, sx, 0,
            0, -sx, cx, 0,
            0, 0, 0, 1
        ]
        // 相机后移 3.2，保证立方体完整落在视锥内。
        let translate: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, -3.2, 1
        ]

        let modelView = multiplyColumnMajor(translate, multiplyColumnMajor(rotateX, rotateY))
        return multiplyColumnMajor(perspective, modelView)
    }

    /// 诚实标签（UI / 日志 / 无障碍文案统一使用）。
    static func honestLabel() -> String {
        return "M4 几何自检立方体（非 MC 方块 / 非游戏画面）"
    }

    /// 列主序 4×4 矩阵乘法：result = a * b。
    private static func multiplyColumnMajor(_ a: [Float], _ b: [Float]) -> [Float] {
        var result = [Float](repeating: 0, count: 16)
        for col in 0..<4 {
            for row in 0..<4 {
                var sum: Float = 0
                for k in 0..<4 {
                    sum += a[k * 4 + row] * b[col * 4 + k]
                }
                result[col * 4 + row] = sum
            }
        }
        return result
    }
}
