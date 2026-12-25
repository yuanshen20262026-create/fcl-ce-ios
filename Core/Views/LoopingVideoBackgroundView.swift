import SwiftUI
import UIKit
import AVFoundation

/// 循环静音视频背景播放视图（`AVPlayerLayer` 作为 backing layer，避免手工同步 layer frame）。
/// 仅作为无交互背景层：`AVQueuePlayer` + `AVPlayerLooper` 无缝循环、`isMuted = true`、
/// **不配置 `AVAudioSession`**（不打断用户正在播放的音乐）、不使用 `AVPlayerViewController`。
/// 生命周期：前后台暂停/恢复、内存警告释放并标记可重建、`teardown()` 完整释放。
final class LoopingVideoPlayerView: UIView {
    /// 以 `AVPlayerLayer` 作为 backing layer（QuartzCore / AVFoundation，iOS 15 可用）。
    override class var layerClass: AnyClass {
        return AVPlayerLayer.self
    }

    /// 安全转换：layerClass 已声明为 AVPlayerLayer，必然成功（与 `MetalSurface.metalLayer` 同一模式）。
    var playerLayer: AVPlayerLayer {
        return layer as! AVPlayerLayer
    }

    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private(set) var resourceName: String?
    /// 内存警告后需要重建播放器（回到前台/下次 updateUIView 时重建）。
    private(set) var needsRebuild: Bool = false
    private var fileExtension: String = "mp4"
    private var videoGravity: AVLayerVideoGravity = .resizeAspectFill
    private var sourceBundle: Bundle = .main
    private var isExplicitlyPaused: Bool = false
    private var isInBackground: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        // deinit 中避免再触碰 UIView.layer，仅释放播放器与 looper。
        looper?.disableLooping()
        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        queuePlayer = nil
        looper = nil
    }

    private func commonInit() {
        backgroundColor = .clear
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = UIColor.clear.cgColor
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(memoryWarningNotification),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
    }

    // MARK: - 配置

    /// 配置播放器并开始循环播放（静音）。
    /// - Returns: 资源与播放器是否就绪；资源缺失返回 false（上层保留渐变底，不黑屏、不崩溃）。
    @discardableResult
    func configure(
        resourceName: String,
        fileExtension: String = "mp4",
        gravity: AVLayerVideoGravity = .resizeAspectFill,
        bundle: Bundle = .main
    ) -> Bool {
        self.resourceName = resourceName
        self.fileExtension = fileExtension
        self.videoGravity = gravity
        self.sourceBundle = bundle
        playerLayer.videoGravity = gravity
        teardownPlayerOnly()

        guard let url = Self.resolveVideoURL(
            resourceName: resourceName,
            fileExtension: fileExtension,
            bundle: bundle
        ) else {
            needsRebuild = false
            Logging.error("内置壁纸资源缺失，降级为渐变背景：\(resourceName).\(fileExtension)")
            return false
        }

        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer()
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.preventsDisplaySleepDuringVideoPlayback = false
        // AVPlayerLooper(player:templateItem:) 为非可失败初始化器（iOS 10+ 公开 API）。
        let loop = AVPlayerLooper(player: player, templateItem: item)
        playerLayer.player = player
        queuePlayer = player
        looper = loop
        needsRebuild = false

        if isInBackground || isExplicitlyPaused {
            player.pause()
        } else {
            player.play()
        }
        Logging.structured("内置壁纸播放器已启动", fields: [
            "resource": resourceName,
            "file": url.lastPathComponent,
            "muted": "true"
        ])
        return true
    }

    /// 外部显式暂停/恢复（例如视图不可见）。
    func setPaused(_ paused: Bool) {
        isExplicitlyPaused = paused
        if paused {
            queuePlayer?.pause()
        } else if !isInBackground && !needsRebuild {
            queuePlayer?.play()
        }
    }

    /// 完整释放播放器与 looper（离开视图/内存警告时调用）。
    func teardown() {
        teardownPlayerOnly()
    }

    func pauseForBackground() {
        queuePlayer?.pause()
    }

    func resumeForForeground() {
        if needsRebuild, let name = resourceName {
            // 内存警告释放后回到前台重建（若仍在后台则不重建）。
            if !isInBackground {
                _ = configure(
                    resourceName: name,
                    fileExtension: fileExtension,
                    gravity: videoGravity,
                    bundle: sourceBundle
                )
            }
            return
        }
        guard !isExplicitlyPaused else { return }
        queuePlayer?.play()
    }

    func handleMemoryWarning() {
        guard queuePlayer != nil || looper != nil else { return }
        teardownPlayerOnly()
        needsRebuild = true
        Logging.structured("内置壁纸播放器因内存警告释放（可重建）", fields: [
            "resource": resourceName ?? "未知"
        ])
    }

    // MARK: - 通知

    @objc private func appDidEnterBackground() {
        isInBackground = true
        pauseForBackground()
    }

    @objc private func appWillEnterForeground() {
        isInBackground = false
        resumeForForeground()
    }

    @objc private func memoryWarningNotification() {
        handleMemoryWarning()
    }

    // MARK: - 资源查找（两级）

    /// 两级查找：先 `Wallpapers/` 子目录，再 Bundle 根目录（吸收 XcodeGen 资源落点差异）。
    static func resolveVideoURL(resourceName: String, fileExtension: String, bundle: Bundle) -> URL? {
        if let url = bundle.url(
            forResource: resourceName,
            withExtension: fileExtension,
            subdirectory: "Wallpapers"
        ) {
            Logging.structured("内置壁纸资源命中（Wallpapers 子目录）", fields: [
                "resource": "\(resourceName).\(fileExtension)"
            ])
            return url
        }
        if let url = bundle.url(forResource: resourceName, withExtension: fileExtension) {
            Logging.structured("内置壁纸资源命中（Bundle 根目录）", fields: [
                "resource": "\(resourceName).\(fileExtension)"
            ])
            return url
        }
        return nil
    }

    // MARK: - 私有实现

    private func teardownPlayerOnly() {
        looper?.disableLooping()
        queuePlayer?.pause()
        queuePlayer?.removeAllItems()
        playerLayer.player = nil
        queuePlayer = nil
        looper = nil
    }
}

/// SwiftUI 包装：循环静音视频背景。
struct LoopingVideoBackgroundView: UIViewRepresentable {
    /// 视频资源名（不带扩展名，如 `wallpaper_moon`）。
    var resourceName: String
    /// 扩展名（默认 `mp4`）。
    var fileExtension: String = "mp4"
    /// 是否显式暂停（后台/不可见时由系统通知或外部控制）。
    var isPaused: Bool = false

    func makeUIView(context: Context) -> LoopingVideoPlayerView {
        let view = LoopingVideoPlayerView()
        let configured = view.configure(
            resourceName: resourceName,
            fileExtension: fileExtension,
            gravity: .resizeAspectFill,
            bundle: .main
        )
        if !configured {
            Logging.error("循环背景视图配置失败，保留透明层（上层渐变可见）")
        }
        view.setPaused(isPaused)
        return view
    }

    func updateUIView(_ uiView: LoopingVideoPlayerView, context: Context) {
        if uiView.resourceName != resourceName || uiView.needsRebuild {
            let configured = uiView.configure(
                resourceName: resourceName,
                fileExtension: fileExtension,
                gravity: .resizeAspectFill,
                bundle: .main
            )
            if !configured {
                Logging.error("循环背景视图重建失败，保留透明层（上层渐变可见）")
            }
        }
        uiView.setPaused(isPaused)
    }

    static func dismantleUIView(_ uiView: LoopingVideoPlayerView, coordinator: Coordinator) {
        let name = uiView.resourceName ?? "未知"
        uiView.teardown()
        Logging.structured("内置壁纸播放器已释放", fields: ["resource": name])
    }
}
