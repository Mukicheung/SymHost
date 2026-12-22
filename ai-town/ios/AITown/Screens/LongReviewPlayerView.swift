import AVFoundation
import AVKit
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 独立原生横屏成片播放器引擎

@MainActor
@Observable
final class LongFilmPlayer {
    let player = AVPlayer()

    var currentTime: Double = 0
    var duration: Double = 0
    var isPlaying: Bool = false
    var isBuffering: Bool = false
    var isLoaded: Bool = false
    var loadError: String?
    var playbackRate: Float = 1.0
    var pausedAtTimecode: Double = 0

    // 进度条拖拽状态（与用户主动暂停严格隔离，绝不误弹批注栏）
    var isScrubbing: Bool = false
    var scrubTime: Double = 0
    private var wasPlayingBeforeScrub: Bool = false

    private var currentURL: URL?
    private var pendingSeekTime: Double?
    private var pendingAutoPlay: Bool = false
    private var timeObserver: Any?
    private var statusObs: NSKeyValueObservation?
    private var timeControlObs: NSKeyValueObservation?
    private var bufferEmptyObs: NSKeyValueObservation?
    private var likelyKeepUpObs: NSKeyValueObservation?
    private var endObs: NSObjectProtocol?

    var onPlaybackEnded: (() -> Void)?

    static let speedSteps: [Float] = [1.0, 1.25, 1.5, 2.0, 0.5]

    var speedLabel: String {
        if abs(playbackRate - 1.0) < 0.01 { return "1.0x" }
        if abs(playbackRate - 1.25) < 0.01 { return "1.25x" }
        if abs(playbackRate - 1.5) < 0.01 { return "1.5x" }
        if abs(playbackRate - 2.0) < 0.01 { return "2.0x" }
        if abs(playbackRate - 0.5) < 0.01 { return "0.5x" }
        return String(format: "%.2gx", playbackRate)
    }

    func load(url: URL, fallbackDuration: Double = 0, seekTo: Double? = nil, autoPlay: Bool = true) {
        if currentURL == url, player.currentItem != nil {
            if let seekTo {
                seek(to: seekTo, exact: true)
            }
            if autoPlay {
                play()
            } else {
                pause(recordTimecode: true)
            }
            return
        }

        clearObservers()
        currentURL = url
        loadError = nil
        isLoaded = false
        isBuffering = true
        pendingSeekTime = seekTo
        pendingAutoPlay = autoPlay
        if fallbackDuration > 0 {
            duration = fallbackDuration
        }
        if let seekTo {
            currentTime = max(0, seekTo)
            pausedAtTimecode = max(0, seekTo)
        } else {
            currentTime = 0
            pausedAtTimecode = 0
        }

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 12
        player.automaticallyWaitsToMinimizeStalling = true
        player.replaceCurrentItem(with: item)

        statusObs = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let dur = observedItem.duration.seconds
            let errMsg = observedItem.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === observedItem else { return }
                switch status {
                case .readyToPlay:
                    self.isLoaded = true
                    if dur.isFinite, dur > 0 {
                        self.duration = dur
                    }
                    let targetSeek = self.pendingSeekTime
                    let shouldPlay = self.pendingAutoPlay
                    self.pendingSeekTime = nil
                    if let targetSeek, targetSeek > 0.03 {
                        let cm = CMTime(seconds: targetSeek, preferredTimescale: 600)
                        self.player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self else { return }
                                self.currentTime = targetSeek
                                self.pausedAtTimecode = targetSeek
                                self.isBuffering = false
                                if shouldPlay {
                                    self.play()
                                } else {
                                    self.player.pause()
                                    self.isPlaying = false
                                }
                            }
                        }
                    } else {
                        self.isBuffering = false
                        if shouldPlay {
                            self.play()
                        } else {
                            self.player.pause()
                            self.isPlaying = false
                        }
                    }
                case .failed:
                    self.isBuffering = false
                    self.isPlaying = false
                    self.loadError = errMsg ?? "视频流加载失败，请稍后重试"
                default:
                    break
                }
            }
        }

        timeControlObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avp, _ in
            let st = avp.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch st {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .playing:
                    self.isBuffering = false
                    if !self.isScrubbing {
                        self.isPlaying = true
                    }
                case .paused:
                    if !self.isScrubbing && !self.pendingAutoPlay {
                        self.isBuffering = false
                        self.isPlaying = false
                    }
                @unknown default:
                    break
                }
            }
        }

        bufferEmptyObs = item.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] observedItem, _ in
            let empty = observedItem.isPlaybackBufferEmpty
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === observedItem else { return }
                if empty && self.isPlaying {
                    self.isBuffering = true
                }
            }
        }

        likelyKeepUpObs = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] observedItem, _ in
            let ready = observedItem.isPlaybackLikelyToKeepUp
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === observedItem else { return }
                if ready {
                    self.isBuffering = false
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                let sec = t.seconds
                if sec.isFinite, sec >= 0 {
                    self.currentTime = sec
                }
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 {
                    self.duration = d
                }
            }
        }

        endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isPlaying = false
                self.isBuffering = false
                let endSec = self.duration > 0 ? self.duration : self.exactCurrentTime()
                self.currentTime = endSec
                self.pausedAtTimecode = endSec
                self.onPlaybackEnded?()
            }
        }

        if autoPlay && seekTo == nil {
            isPlaying = true
            player.play()
            player.rate = playbackRate
        }
    }

    func exactCurrentTime() -> Double {
        let s = player.currentTime().seconds
        if s.isFinite, s >= 0 {
            return s
        }
        return currentTime
    }

    func play() {
        let now = exactCurrentTime()
        if duration > 0.5, now >= duration - 0.15 {
            seek(to: 0, exact: true)
        }
        pendingAutoPlay = true
        isPlaying = true
        player.play()
        player.rate = playbackRate
    }

    func pause(recordTimecode: Bool = true) {
        pendingAutoPlay = false
        player.pause()
        isPlaying = false
        isBuffering = false
        if recordTimecode {
            let now = exactCurrentTime()
            currentTime = now
            pausedAtTimecode = now
        }
    }

    func seek(to seconds: Double, exact: Bool = true) {
        let upper = duration > 0 ? duration : max(seconds, 0)
        let clamped = max(0, min(upper, seconds))
        currentTime = clamped
        pausedAtTimecode = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        if exact {
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            let tol = CMTime(seconds: 0.08, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: tol, toleranceAfter: tol)
        }
    }

    func seekRelative(_ delta: Double) {
        let base = isScrubbing ? scrubTime : exactCurrentTime()
        seek(to: base + delta, exact: true)
    }

    func stepFrames(_ delta: Int, fps: Double) {
        pause(recordTimecode: true)
        let safeFPS = fps > 1 ? fps : 25.0
        let next = exactCurrentTime() + Double(delta) / safeFPS
        seek(to: next, exact: true)
    }

    func cycleSpeed() {
        let idx = Self.speedSteps.firstIndex(where: { abs($0 - playbackRate) < 0.02 }) ?? 0
        let next = Self.speedSteps[(idx + 1) % Self.speedSteps.count]
        playbackRate = next
        if isPlaying {
            player.rate = next
        }
    }

    func beginScrub() {
        guard !isScrubbing else { return }
        wasPlayingBeforeScrub = isPlaying
        isScrubbing = true
        scrubTime = exactCurrentTime()
        player.pause()
    }

    func updateScrub(to seconds: Double) {
        let upper = max(duration, 0.1)
        let clamped = max(0, min(upper, seconds))
        scrubTime = clamped
        currentTime = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        let tol = CMTime(seconds: 0.06, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: tol, toleranceAfter: tol)
    }

    func endScrub() {
        guard isScrubbing else { return }
        let target = scrubTime
        isScrubbing = false
        seek(to: target, exact: true)
        if wasPlayingBeforeScrub {
            play()
        } else {
            pausedAtTimecode = target
            isPlaying = false
        }
    }

    private func clearObservers() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        statusObs?.invalidate()
        statusObs = nil
        timeControlObs?.invalidate()
        timeControlObs = nil
        bufferEmptyObs?.invalidate()
        bufferEmptyObs = nil
        likelyKeepUpObs?.invalidate()
        likelyKeepUpObs = nil
        if let endObs {
            NotificationCenter.default.removeObserver(endObs)
            self.endObs = nil
        }
    }

    func tearDown() {
        clearObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentURL = nil
        isPlaying = false
        isBuffering = false
        isLoaded = false
        isScrubbing = false
    }
}

// MARK: - 原生 AVPlayerLayer 承载视图

private struct LongFilmSurface: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ uiView: LayerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        if uiView.playerLayer.videoGravity != .resizeAspect {
            uiView.playerLayer.videoGravity = .resizeAspect
        }
    }
}

// MARK: - 横屏成片审片主视图（横屏影院 + 暂停即弹非强制批注 + 竖屏完整审片）

struct LongReviewPlayerView: View {
    let shareToken: String
    let initialTitle: String
    var startInLandscape: Bool = false

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    @AppStorage("ff.pauseAutoPrompt") private var pauseAutoPrompt: Bool = true

    @State private var film = LongFilmPlayer()
    @State private var voice = VoiceInputController()

    @State private var detail: FFProjectDetail?
    @State private var selectedVersionId: String = ""
    @State private var comments: [FFComment] = []
    @State private var isApproved: Bool = false
    @State private var loadingDetail: Bool = true
    @State private var detailError: String?

    enum VideoQuality: String {
        case proxy1080
        case original4K
    }
    @State private var quality: VideoQuality = .proxy1080

    enum CommentFilter: String, CaseIterable {
        case all = "全部"
        case open = "待处理"
        case resolved = "已解决"
    }
    @State private var commentFilter: CommentFilter = .all

    // 交互浮层状态
    @State private var showControls: Bool = true
    @State private var showPauseBar: Bool = false
    @State private var pauseBarDismissed: Bool = false
    @State private var showCommentsDrawer: Bool = false
    @State private var controlsHideTask: Task<Void, Never>?

    // 批注输入状态与参考图片/参考视频草稿
    struct DraftRefAttachment: Identifiable {
        let id: String = UUID().uuidString
        var kind: String // "image" | "video"
        var filename: String
        var thumbnail: UIImage?
        var duration: Double
        var uploading: Bool
        var failed: Bool
        var serverAttachment: FFAttachment?
    }

    private struct VideoPreviewItem: Identifiable {
        let id: String
        let title: String
        let url: URL
    }

    private struct ImagePreviewItem: Identifiable {
        let id: String
        let image: UIImage
    }

    @State private var commentText: String = ""
    @State private var draftAttachments: [DraftRefAttachment] = []
    @State private var showPhotoPicker: Bool = false
    @State private var showAttachSourceDialog: Bool = false
    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var previewImageItem: ImagePreviewItem?
    @State private var previewVideoItem: VideoPreviewItem?
    @State private var submittingComment: Bool = false
    @FocusState private var isCommentFocused: Bool

    // 同步 PR / 发送给 AI / 反馈状态
    @State private var syncingPR: Bool = false
    @State private var sendingToAI: Bool = false
    @State private var showSendToAIDialog: Bool = false
    @State private var approvingToggle: Bool = false
    @State private var hudToast: String?
    @State private var hudToastTask: Task<Void, Never>?
    @State private var seekFlash: SeekFlash?
    @State private var seekFlashTask: Task<Void, Never>?

    private struct SeekFlash: Equatable {
        let isRight: Bool
        let text: String
        let id: Int
    }

    private var activeTitle: String {
        detail?.project.title ?? initialTitle
    }

    private var versions: [FFVersion] {
        detail?.versions ?? []
    }

    private var activeVersion: FFVersion? {
        if let hit = versions.first(where: { $0.id == selectedVersionId }) {
            return hit
        }
        return versions.first(where: { $0.isDefault }) ?? versions.last
    }

    private var versionComments: [FFComment] {
        guard let vid = activeVersion?.id else { return comments }
        return comments
            .filter { $0.versionId == vid || $0.versionId.isEmpty }
            .sorted { a, b in
                if abs(a.timecodeSec - b.timecodeSec) > 0.001 { return a.timecodeSec < b.timecodeSec }
                return (a.createdAt ?? .distantPast) < (b.createdAt ?? .distantPast)
            }
    }

    private var openVersionComments: [FFComment] {
        versionComments.filter { !$0.resolved }
    }

    private var filteredComments: [FFComment] {
        switch commentFilter {
        case .all: return versionComments
        case .open: return versionComments.filter { !$0.resolved }
        case .resolved: return versionComments.filter { $0.resolved }
        }
    }

    private var activeTimecodeForComment: Double {
        if film.isPlaying {
            return film.exactCurrentTime()
        }
        return film.pausedAtTimecode > 0.001 ? film.pausedAtTimecode : film.currentTime
    }

    private var canSwitchQuality: Bool {
        guard let v = activeVersion else { return false }
        return v.hasProxy && v.hasOriginal
    }

    private var qualityShortLabel: String {
        guard let v = activeVersion else { return quality == .proxy1080 ? "1080P" : "4K" }
        if quality == .proxy1080 && v.hasProxy { return "1080P" }
        return v.originalShortBadge
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            ZStack {
                Color.black.ignoresSafeArea()

                if isLandscape {
                    landscapeBody(geo: geo)
                } else {
                    portraitBody(geo: geo)
                }

                // 顶部轻弹提示（不阻挡任何操作）
                if let hudToast {
                    VStack {
                        Text(hudToast)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .glassEffect(.regular, in: Capsule())
                            .padding(.top, isLandscape ? 58 : 66)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(90)
                }
            }
            .confirmationDialog("发送审片意见给 AI 修改", isPresented: $showSendToAIDialog, titleVisibility: .visible) {
                ForEach(aiSendCandidateConversations) { cand in
                    Button(cand.isCurrentlyOpen ? "直接发到当前对话：\(cand.shortTitle)" : "发到近期对话：\(cand.shortTitle)") {
                        Task { await dispatchCommentsDirectlyToAI(targetConvId: cand.id, targetTitle: cand.title) }
                    }
                }
                Button("新开对话并立即发送给 AI 修改") {
                    Task { await dispatchCommentsDirectlyToAI(targetConvId: nil, targetTitle: "审片修改 · \(activeTitle)") }
                }
                if let openCand = aiSendCandidateConversations.first(where: \.isCurrentlyOpen) {
                    Button("填入《\(openCand.shortTitle)》输入框（再补两句）") {
                        prefillCommentsDraftAndJump(targetConvId: openCand.id, targetTitle: openCand.title)
                    }
                }
                Button("填入新对话输入框（再补两句）") {
                    prefillCommentsDraftAndJump(targetConvId: nil, targetTitle: "新对话")
                }
                Button("取消", role: .cancel) {}
            }
            .onChange(of: isLandscape) { _, nowLandscape in
                if nowLandscape {
                    if !film.isPlaying && pauseAutoPrompt && !pauseBarDismissed {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            showPauseBar = true
                        }
                    } else if film.isPlaying {
                        scheduleControlsAutoHide()
                    }
                } else {
                    showCommentsDrawer = false
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $pickedPhotoItems,
            maxSelectionCount: 4,
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: pickedPhotoItems) { _, newItems in
            if !newItems.isEmpty {
                handlePickedPhotosItems(newItems)
            }
        }
        .confirmationDialog("添加参考图片或视频", isPresented: $showAttachSourceDialog, titleVisibility: .visible) {
            Button("粘贴剪贴板图片") {
                pasteImageFromSystemClipboard()
            }
            Button("从相册选择图片或视频") {
                showPhotoPicker = true
            }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(item: $previewImageItem) { item in
            ImageLightbox(image: item.image)
        }
        .sheet(item: $previewVideoItem) { item in
            NavigationStack {
                VideoPlayer(player: AVPlayer(url: item.url))
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle(item.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("关闭") {
                                previewVideoItem = nil
                            }
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
        .task(id: shareToken) {
            await loadProjectDetail()
        }
        .onAppear {
            configureAudioSessionForPlayback()
            UIApplication.shared.isIdleTimerDisabled = true
            if startInLandscape {
                OrientationManager.shared.rotateToLandscape(.landscapeRight)
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 160_000_000)
                    if !OrientationManager.shared.isCurrentlyLandscape {
                        OrientationManager.shared.rotateToLandscape(.landscapeRight)
                    }
                }
            } else {
                OrientationManager.shared.allowLandscape()
            }
            film.onPlaybackEnded = { [self] in
                withAnimation(.easeOut(duration: 0.2)) {
                    showControls = true
                }
            }
        }
        .onDisappear {
            controlsHideTask?.cancel()
            hudToastTask?.cancel()
            seekFlashTask?.cancel()
            if voice.recording { voice.cancel() }
            film.tearDown()
            UIApplication.shared.isIdleTimerDisabled = false
            OrientationManager.shared.rotateToPortrait(lock: true)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - 横屏影院模式

    private func landscapeBody(geo: GeometryProxy) -> some View {
        // 外层 GeometryReader 已自动扣除横屏左右灵动岛安全区，这里只需轻量视觉边距，绝不二次叠加安全区
        let sideEdge: CGFloat = 12
        let isKeyboardOpen = isCommentFocused

        return ZStack {
            // 底层：视频画布 + 手势 + 顶栏/底栏（忽略键盘安全区，确保键盘弹起时视频画面稳如磐石不挤压）
            ZStack {
                LongFilmSurface(player: film.player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                    .ignoresSafeArea()

                // 影片加载/错误状态
                if loadingDetail && activeVersion == nil {
                    ProgressView("加载成片…")
                        .tint(.white)
                        .foregroundStyle(.white.opacity(0.85))
                } else if let err = detailError ?? film.loadError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.75))
                        Text(err)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button("重试") {
                            Task { await loadProjectDetail() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .glassEffect(.regular, in: Capsule())
                    }
                }

                // 视频手势交互层：左 1/3 双击 -5s · 中间单击呼出/隐藏控制栏 · 右 1/3 双击 +5s
                videoTapGestureLayer(isLandscape: true)

                // 双击快进/快退弧形反馈
                if let flash = seekFlash {
                    seekFlashOverlay(flash)
                }

                // 拖拽大号时间码 / 缓冲圈 / 画面正中 62x62 液态玻璃播放大圆钮（抽屉展开时隐藏）
                if !showCommentsDrawer {
                    centerStageOverlay(isLandscape: true, isKeyboardOpen: isKeyboardOpen)
                }

                // 顶栏与常规底栏（键盘未弹起、抽屉未打开、且用户未主动点「收起」清空画面时显示）
                VStack(spacing: 0) {
                    if !isKeyboardOpen && !showCommentsDrawer && (showControls || showPauseBar || (!film.isPlaying && !pauseBarDismissed)) {
                        landscapeTopBar(sideInset: sideEdge)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Spacer(minLength: 0)

                    // 常规进度条与播控底栏：
                    // - 当暂停批注浮舱打开时，进度条上移一点紧贴浮舱上方（非键盘态）方便老板微调帧；
                    // - 当浮舱未打开且控制栏可见时，显示完整专业底栏；
                    // - 当用户点「收起」安静看画面（pauseBarDismissed && !showControls）时完全清空，仅右下角留极轻巧「写意见」胶囊。
                    if !isKeyboardOpen && !showCommentsDrawer {
                        if showPauseBar {
                            landscapeCompactScrubberForPause(sideInset: sideEdge)
                                .padding(.bottom, 74)
                                .transition(.opacity)
                        } else if showControls {
                            landscapeBottomControlBar(sideInset: sideEdge)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        } else if !film.isPlaying && pauseBarDismissed {
                            HStack {
                                Spacer()
                                Button {
                                    reopenPauseBar()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "text.bubble")
                                            .font(.system(size: 12, weight: .semibold))
                                        Text("写意见")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(.white.opacity(0.88))
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .background(.black.opacity(0.45), in: Capsule())
                                    .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.6))
                                }
                                .buttonStyle(.press)
                            }
                            .padding(.horizontal, sideEdge)
                            .padding(.bottom, 16)
                            .transition(.opacity)
                        }
                    }
                }
            }
            .ignoresSafeArea(.keyboard)

            // 右侧滑出式批注抽屉（贴齐物理右缘与上下缘，仅内容层退让一次右侧圆角/灵动岛安全区，杜绝最右透底缝隙）
            if showCommentsDrawer {
                HStack(spacing: 0) {
                    Color.black.opacity(0.32)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                                showCommentsDrawer = false
                            }
                        }

                    landscapeCommentsDrawer(width: min(340, geo.size.width * 0.45))
                }
                .ignoresSafeArea(.keyboard)
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(40)
            }

            // 暂停即弹、绝不强制的底部液态玻璃批注浮舱（正常响应键盘避让，键盘弹起时贴合键盘顶缘绝不被挡！）
            if showPauseBar && !showCommentsDrawer {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    landscapePauseCommentBar(sideInset: sideEdge)
                        .padding(.bottom, isKeyboardOpen ? 8 : max(12, geo.safeAreaInsets.bottom > 0 ? 10 : 14))
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(50)
            }
        }
    }

    // 横屏顶栏：关闭 | 标题·版本选择 | 1080P/4K | 暂停弹批注开关 | 意见(N) | 切竖屏
    private func landscapeTopBar(sideInset: CGFloat) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    closePlayer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 34)
                        .glassEffect(.regular, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-close")

                // 项目名 + 版本切换 Menu
                Menu {
                    ForEach(versions) { v in
                        Button {
                            selectVersion(v)
                        } label: {
                            let labelText = "\(v.displayLabel) · \(FFAPI.formatTimecode(v.duration))"
                            if v.id == activeVersion?.id {
                                Label(labelText, systemImage: "checkmark")
                            } else {
                                Text(labelText)
                            }
                        }
                    }
                    Divider()
                    Button {
                        Task { await toggleApprove() }
                    } label: {
                        Label(isApproved ? "取消定稿" : "标记为已定稿", systemImage: isApproved ? "arrow.uturn.backward" : "checkmark.seal.fill")
                    }
                    if let url = detail?.project.shareWebURL {
                        Button {
                            UIPasteboard.general.string = url.absoluteString
                            showHUD("已复制审片链接")
                        } label: {
                            Label("复制审片链接", systemImage: "link")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(activeTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let v = activeVersion {
                            Text("·")
                                .foregroundStyle(.white.opacity(0.45))
                            Text(v.displayLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(T.runningInk)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        if isApproved {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(T.doneGreen)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .glassEffect(.regular, in: Capsule())
                    .contentShape(Capsule())
                }
                .layoutPriority(0)

                Spacer(minLength: 6)

                // 画质切换 1080P / 4K
                Button {
                    toggleQuality()
                } label: {
                    HStack(spacing: 4) {
                        Text(qualityShortLabel)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .lineLimit(1)
                        if quality == .original4K && activeVersion?.hasOriginal == true {
                            Text("原画")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(T.runningInk)
                                .lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .glassEffect(.regular, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .layoutPriority(2)
                .disabled(!canSwitchQuality)
                .opacity(canSwitchQuality ? 1 : 0.65)
                .accessibilityIdentifier("ff-quality")

                // 暂停弹批注快捷开关
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    pauseAutoPrompt.toggle()
                    if !pauseAutoPrompt && showPauseBar {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
                            showPauseBar = false
                        }
                    }
                    showHUD(pauseAutoPrompt ? "已开启：暂停自动弹批注" : "已关闭：暂停不自动弹批注")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: pauseAutoPrompt ? "text.bubble.fill" : "text.bubble")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(pauseAutoPrompt ? T.runningInk : .white.opacity(0.55))
                        Text("暂停批注")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(pauseAutoPrompt ? .white : .white.opacity(0.62))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .glassEffect(.regular, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .layoutPriority(2)
                .accessibilityIdentifier("ff-pause-prompt-toggle")

                // 意见抽屉按钮
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isCommentFocused = false
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        showCommentsDrawer.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 12, weight: .semibold))
                        Text("意见(\(versionComments.count))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .glassEffect(.regular, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .layoutPriority(2)
                .accessibilityIdentifier("ff-comments-drawer-btn")

                // 切竖屏按钮
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isCommentFocused = false
                    showCommentsDrawer = false
                    OrientationManager.shared.rotateToPortrait(lock: false)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.portrait.rotate")
                            .font(.system(size: 12, weight: .semibold))
                        Text("竖屏")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .glassEffect(.regular, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .layoutPriority(2)
                .accessibilityIdentifier("ff-rotate")
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.72), .black.opacity(0.28), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        )
    }

    // 暂停浮舱打开时，紧贴其上方的极简进度条（可随时拖帧、看批注打点，不拥挤）
    private func landscapeCompactScrubberForPause(sideInset: CGFloat) -> some View {
        HStack(spacing: 10) {
            Text(FFAPI.formatTimecode(film.isScrubbing ? film.scrubTime : film.currentTime))
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 44, alignment: .trailing)

            timelineScrubber()

            Text(FFAPI.formatTimecode(film.duration))
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 44, alignment: .leading)
        }
        .padding(.horizontal, sideInset + 4)
        .padding(.vertical, 4)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        )
    }

    // 横屏常规底部播控栏（播放中呼出或暂停但未展开浮舱时显示）
    private func landscapeBottomControlBar(sideInset: CGFloat) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(FFAPI.formatTimecode(film.isScrubbing ? film.scrubTime : film.currentTime))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 46, alignment: .trailing)

                timelineScrubber()

                Text(FFAPI.formatTimecode(film.duration))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 46, alignment: .leading)
            }

            HStack(spacing: 10) {
                Button {
                    togglePlayPause()
                } label: {
                    Image(systemName: film.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 34)
                        .glassEffect(.regular, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-play-pause")

                // -1 帧 / +1 帧
                HStack(spacing: 2) {
                    Button {
                        stepFrame(-1)
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "backward.frame.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("-1帧")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 32)
                    }
                    .buttonStyle(.press)

                    Rectangle()
                        .fill(.white.opacity(0.18))
                        .frame(width: 0.5, height: 16)

                    Button {
                        stepFrame(1)
                    } label: {
                        HStack(spacing: 2) {
                            Text("+1帧")
                                .font(.caption2.weight(.semibold))
                            Image(systemName: "forward.frame.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 32)
                    }
                    .buttonStyle(.press)
                }
                .glassEffect(.regular, in: Capsule())

                // 倍速循环
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    film.cycleSpeed()
                    showHUD("播放速度 \(film.speedLabel)")
                    if film.isPlaying { scheduleControlsAutoHide() }
                } label: {
                    Text(film.speedLabel)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .glassEffect(.regular, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-speed")

                Spacer(minLength: 8)

                // 手动「写意见」入口
                Button {
                    openManualPauseCommentBar()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 12, weight: .semibold))
                        Text("写意见")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(T.fresh, in: Capsule())
                }
                .buttonStyle(.press)
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.65), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        )
    }

    // MARK: - 老板核心体验：横屏紧凑单行「暂停批注浮舱」（暂停即弹、绝不强弹键盘、右侧常驻明显「收起」与「继续」）

    private var canSubmitDraftComment: Bool {
        let hasText = !commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasReadyOrUploadingAtt = draftAttachments.contains { !$0.failed }
        let anyUploading = draftAttachments.contains { $0.uploading }
        return (hasText || hasReadyOrUploadingAtt) && !anyUploading && !submittingComment
    }

    @ViewBuilder
    private var draftAttachmentsStripView: some View {
        if !draftAttachments.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(draftAttachments) { item in
                        ZStack(alignment: .topTrailing) {
                            ZStack(alignment: .bottomLeading) {
                                if let thumb = item.thumbnail {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 54, height: 54)
                                        .clipped()
                                } else {
                                    Color.white.opacity(0.12)
                                        .frame(width: 54, height: 54)
                                        .overlay {
                                            Image(systemName: item.kind == "video" ? "video.fill" : "photo")
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.6))
                                        }
                                }

                                if item.kind == "video" {
                                    Text(item.duration > 0 ? "▶ \(FFAPI.formatTimecode(item.duration))" : "▶ 视频")
                                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1.5)
                                        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4))
                                        .padding(3)
                                }

                                if item.uploading {
                                    Color.black.opacity(0.55)
                                        .overlay {
                                            ProgressView().controlSize(.mini).tint(.white)
                                        }
                                } else if item.failed {
                                    Color.red.opacity(0.55)
                                        .overlay {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.white)
                                        }
                                }
                            }
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(item.failed ? T.coral : .white.opacity(0.18), lineWidth: 0.8)
                            )

                            Button {
                                draftAttachments.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                            .offset(x: 4, y: -4)
                        }
                        .padding(.top, 4)
                        .padding(.trailing, 4)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 62)
        }
    }

    private var attachMediaButton: some View {
        Button {
            handleTapAttachButton()
        } label: {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82))
                .frame(width: 28, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel("粘贴图片或从相册添加参考图与视频")
        .accessibilityIdentifier("ff-comment-attach")
    }

    private func landscapePauseCommentBar(sideInset: CGFloat) -> some View {
        let canSend = canSubmitDraftComment

        return VStack(alignment: .leading, spacing: 6) {
            draftAttachmentsStripView
            Group {
            if voice.recording {
                // 单行语音录制态（零遮挡）
                HStack(spacing: 10) {
                    timecodeBadge(activeTimecodeForComment)

                    Circle()
                        .fill(T.coral)
                        .frame(width: 8, height: 8)

                    Text("正在听修改意见 \(voice.seconds)s")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)

                    // 紧凑声波
                    HStack(spacing: 2.5) {
                        ForEach(Array(voice.bars.suffix(10).enumerated()), id: \.offset) { _, h in
                            Capsule()
                                .fill(T.runningInk)
                                .frame(width: 2.5, height: max(5, h * 20))
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        voice.cancel()
                        configureAudioSessionForPlayback()
                    } label: {
                        Text("取消")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.press)

                    Button {
                        finishVoiceTranscription()
                    } label: {
                        Text("说完了")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(T.fresh, in: Capsule())
                    }
                    .buttonStyle(.press)
                }
                .padding(.horizontal, 12)
                .frame(height: 54)
                .glassEffect(.regular, in: Capsule())
            } else {
                // 标准单行液态玻璃批注浮舱（高 54pt，左右避让安全区）
                HStack(spacing: 8) {
                    // 左端：精准时间码胶囊 + -1帧/+1帧微调
                    HStack(spacing: 3) {
                        Button {
                            stepFrame(-1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 22, height: 32)
                        }
                        .buttonStyle(.plain)

                        Text(FFAPI.formatTimecode(activeTimecodeForComment))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.25))

                        Button {
                            stepFrame(1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 22, height: 32)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 36)
                    .background(.white.opacity(0.12), in: Capsule())

                    // 中间：原生文本框 + 语音按钮
                    HStack(spacing: 6) {
                        TextField(
                            voice.transcribing ? "正在转写语音…" : "在此帧记修改意见…",
                            text: $commentText
                        )
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .tint(T.runningInk)
                        .focused($isCommentFocused)
                        .submitLabel(.send)
                        .onSubmit {
                            submitCommentAndResume()
                        }
                        .accessibilityIdentifier("ff-comment-input")

                        attachMediaButton

                        Button {
                            startVoiceInput()
                        } label: {
                            Group {
                                if voice.transcribing {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "mic.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.8))
                                }
                            }
                            .frame(width: 30, height: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .disabled(voice.transcribing)
                        .accessibilityLabel("语音输入修改意见")
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .frame(height: 38)
                    .background(.white.opacity(0.12), in: Capsule())

                    // 皇家深海宝蓝「发送并播」按钮
                    Button {
                        submitCommentAndResume()
                    } label: {
                        HStack(spacing: 4) {
                            if submittingComment {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            Text("发送并播")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(canSend ? .white : .white.opacity(0.45))
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(
                            canSend ? T.fresh : Color.white.opacity(0.12),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.press)
                    .disabled(!canSend)
                    .accessibilityIdentifier("ff-comment-send")

                    // 分隔细线，清晰区分「写意见」与右侧「零阻碍脱身区」
                    Rectangle()
                        .fill(.white.opacity(0.18))
                        .frame(width: 0.7, height: 22)

                    // 常驻脱身按钮 1：「收起」—— 干净收掉浮舱，保持安静暂停看无遮挡纯画面
                    Button {
                        dismissPauseBarKeepingPaused()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                            Text("收起")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 11)
                        .frame(height: 36)
                        .background(.white.opacity(0.16), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.6))
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("ff-pause-dismiss")

                    // 常驻脱身按钮 2：「继续」—— 高对比白底黑字胶囊，一点立刻收起浮舱并继续播
                    Button {
                        userResume()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("继续")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 13)
                        .frame(height: 36)
                        .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("ff-pause-resume")
                }
                .padding(.horizontal, 10)
                .frame(height: 54)
                .glassEffect(.regular.tint(.black.opacity(0.36)), in: Capsule())
            }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ff-pause-bar")
        .padding(.horizontal, sideInset)
    }

    // MARK: - 横屏右侧滑出式批注抽屉

    private func landscapeCommentsDrawer(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            // 抽屉顶栏
            HStack(spacing: 8) {
                Text("批注意见")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                Text("\(versionComments.count)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(T.runningInk)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        showCommentsDrawer = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.press)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // 顶部生产力双神键：「发送给 AI 修改」+「同步 PR」
            HStack(spacing: 8) {
                Button {
                    sendCommentsToAI()
                } label: {
                    HStack(spacing: 5) {
                        if sendingToAI {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(sendingToAI ? "正在发送…" : "发送给 AI 修改")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(T.fresh, in: Capsule())
                }
                .buttonStyle(.press)
                .disabled(sendingToAI)
                .accessibilityIdentifier("ff-send-to-ai")

                Button {
                    Task { await syncCommentsToPR() }
                } label: {
                    HStack(spacing: 5) {
                        if syncingPR {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath.circle")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text("同步 PR")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.press)
                .disabled(syncingPR)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider().overlay(.white.opacity(0.12))

            // 批注列表
            if versionComments.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "text.bubble")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.white.opacity(0.35))
                    Text("这一版还没有批注")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("暂停画面即可直接记录当前时间码意见")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(versionComments) { c in
                            commentRowCard(c, compact: true)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.48), ignoresSafeAreaEdges: [.top, .bottom, .trailing])
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: [.top, .bottom, .trailing])
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(.white.opacity(0.16))
                .frame(width: 0.6)
                .ignoresSafeArea(edges: [.top, .bottom])
        }
    }

    // MARK: - 竖屏完整审片模式

    private func portraitBody(geo: GeometryProxy) -> some View {
        let videoH = max(210, min(geo.size.width * 9 / 16, geo.size.height * 0.36))

        return VStack(spacing: 0) {
            // 1. 竖屏顶栏
            portraitTopBar

            // 2. Edge-to-Edge 16:9 原生视频画面
            ZStack {
                Color.black
                LongFilmSurface(player: film.player)

                if loadingDetail && activeVersion == nil {
                    ProgressView("加载成片…")
                        .tint(.white)
                        .foregroundStyle(.white.opacity(0.8))
                } else if let err = detailError ?? film.loadError {
                    VStack(spacing: 10) {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("重试") {
                            Task { await loadProjectDetail() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .glassEffect(.regular, in: Capsule())
                    }
                }

                videoTapGestureLayer(isLandscape: false)

                if let flash = seekFlash {
                    seekFlashOverlay(flash)
                }

                centerStageOverlay(isLandscape: false, isKeyboardOpen: false)
            }
            .frame(width: geo.size.width, height: videoH)
            .clipped()

            // 3. 粗进度条（带评论打点）+ 专业播控条
            portraitTransportBar

            Divider().overlay(.white.opacity(0.10))

            // 4. 中半屏原生滚动批注区
            portraitCommentsSection

            // 5. 底部悬浮液态玻璃批注输入舱（暂停时右侧常驻高对比「继续」按钮，丝滑零阻滞）
            portraitComposerDock
        }
        .background(Color.black)
    }

    private var portraitTopBar: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    closePlayer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-close")

                // 标题 + 版本菜单
                Menu {
                    ForEach(versions) { v in
                        Button {
                            selectVersion(v)
                        } label: {
                            let labelText = "\(v.displayLabel) · \(FFAPI.formatTimecode(v.duration))"
                            if v.id == activeVersion?.id {
                                Label(labelText, systemImage: "checkmark")
                            } else {
                                Text(labelText)
                            }
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(activeTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if isApproved {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(T.doneGreen)
                            }
                        }
                        if let v = activeVersion {
                            HStack(spacing: 3) {
                                Text(v.displayLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(T.runningInk)
                                    .lineLimit(1)
                                if versions.count > 1 {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 1080P / 4K
                Button {
                    toggleQuality()
                } label: {
                    Text(qualityShortLabel)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .glassEffect(.regular, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .disabled(!canSwitchQuality)
                .opacity(canSwitchQuality ? 1 : 0.65)
                .accessibilityIdentifier("ff-quality")

                // 醒目「横屏」切换按钮（一点真横屏！）
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isCommentFocused = false
                    OrientationManager.shared.rotateToLandscape(.landscapeRight)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.landscape.rotate")
                            .font(.system(size: 12, weight: .semibold))
                        Text("横屏")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(T.fresh, in: Capsule())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-rotate")

                // 更多菜单
                Menu {
                    Button {
                        Task { await toggleApprove() }
                    } label: {
                        Label(isApproved ? "取消定稿" : "标记已定稿", systemImage: isApproved ? "arrow.uturn.backward" : "checkmark.seal.fill")
                    }

                    Button {
                        Task { await syncCommentsToPR() }
                    } label: {
                        Label("同步批注到 Premiere Pro", systemImage: "arrow.triangle.2.circlepath.circle")
                    }

                    Button {
                        sendCommentsToAI()
                    } label: {
                        Label("发送给 AI 修改", systemImage: "sparkles")
                    }
                    .disabled(sendingToAI)

                    Divider()

                    Button {
                        pauseAutoPrompt.toggle()
                        showHUD(pauseAutoPrompt ? "横屏暂停自动弹批注已开启" : "横屏暂停自动弹批注已关闭")
                    } label: {
                        Label(
                            pauseAutoPrompt ? "横屏暂停弹批注：开" : "横屏暂停弹批注：关",
                            systemImage: pauseAutoPrompt ? "checkmark.circle.fill" : "circle"
                        )
                    }

                    if let url = detail?.project.shareWebURL {
                        Button {
                            UIPasteboard.general.string = url.absoluteString
                            showHUD("已复制审片链接")
                        } label: {
                            Label("复制审片链接", systemImage: "link")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular, in: Circle())
                        .contentShape(Circle())
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color.black)
    }

    private var portraitTransportBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(FFAPI.formatTimecode(film.isScrubbing ? film.scrubTime : film.currentTime))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 44, alignment: .trailing)

                timelineScrubber()

                Text(FFAPI.formatTimecode(film.duration))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 44, alignment: .leading)
            }
            .padding(.horizontal, 14)

            HStack(spacing: 8) {
                Button {
                    togglePlayPause()
                } label: {
                    Image(systemName: film.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 32)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-play-pause")

                Button {
                    stepFrame(-1)
                } label: {
                    Text("-1帧")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(.white.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.press)

                Button {
                    stepFrame(1)
                } label: {
                    Text("+1帧")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(.white.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.press)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    film.cycleSpeed()
                } label: {
                    Text(film.speedLabel)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(.white.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-speed")

                Spacer(minLength: 4)

                // 竖屏中亦暴露暂停弹批注快捷开关（与横屏一致，便于设置与单测）
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    pauseAutoPrompt.toggle()
                    showHUD(pauseAutoPrompt ? "暂停自动弹批注：开" : "暂停自动弹批注：关")
                } label: {
                    Image(systemName: pauseAutoPrompt ? "text.bubble.fill" : "text.bubble")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(pauseAutoPrompt ? T.runningInk : .white.opacity(0.45))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-pause-prompt-toggle")
            }
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 8)
        .background(Color(red: 0.06, green: 0.06, blue: 0.07))
    }

    private var portraitCommentsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // 分段筛选：全部 / 待处理 / 已解决
                HStack(spacing: 4) {
                    ForEach(CommentFilter.allCases, id: \.self) { f in
                        let selected = commentFilter == f
                        let badgeNum: Int = {
                            switch f {
                            case .all: return versionComments.count
                            case .open: return openVersionComments.count
                            case .resolved: return versionComments.count - openVersionComments.count
                            }
                        }()
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                commentFilter = f
                            }
                        } label: {
                            Text("\(f.rawValue) \(badgeNum)")
                                .font(.caption.weight(selected ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(selected ? .black : .white.opacity(0.75))
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(selected ? Color.white : Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    sendCommentsToAI()
                } label: {
                    HStack(spacing: 4) {
                        if sendingToAI {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(sendingToAI ? "发送中…" : "发送给 AI 修改")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(T.fresh, in: Capsule())
                }
                .buttonStyle(.press)
                .disabled(sendingToAI)
                .accessibilityIdentifier("ff-send-to-ai")

                Button {
                    Task { await syncCommentsToPR() }
                } label: {
                    Group {
                        if syncingPR {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath.circle")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.press)
                .disabled(syncingPR)
                .accessibilityLabel("同步批注到 Premiere Pro")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if filteredComments.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "text.bubble")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.white.opacity(0.28))
                    Text(commentFilter == .all ? "还没有修改意见" : "当前筛选下没有意见")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                    Text("暂停画面记下这一秒的问题，或点右上角「横屏」进影院审片")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.42))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredComments) { c in
                            commentRowCard(c, compact: false)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var portraitComposerDock: some View {
        let canSend = canSubmitDraftComment

        return VStack(spacing: 4) {
            draftAttachmentsStripView
            if let voiceErr = voice.errorText {
                Text(voiceErr)
                    .font(.caption2)
                    .foregroundStyle(T.coral)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            if voice.recording {
                HStack(spacing: 10) {
                    timecodeBadge(activeTimecodeForComment)
                    Circle().fill(T.coral).frame(width: 8, height: 8)
                    Text("正在听 \(voice.seconds)s")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    Spacer()
                    Button("取消") {
                        voice.cancel()
                        configureAudioSessionForPlayback()
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))

                    Button {
                        finishVoiceTranscription()
                    } label: {
                        Text("说完了")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(T.fresh, in: Capsule())
                    }
                    .buttonStyle(.press)
                }
                .padding(.horizontal, 12)
                .frame(height: 52)
                .glassEffect(.regular, in: Capsule())
                .padding(.horizontal, 12)
            } else {
                HStack(spacing: 7) {
                    timecodeBadge(activeTimecodeForComment)

                    HStack(spacing: 4) {
                        TextField(
                            voice.transcribing ? "正在转写语音…" : "在此帧记修改意见…",
                            text: $commentText
                        )
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .tint(T.runningInk)
                        .focused($isCommentFocused)
                        .submitLabel(.send)
                        .onSubmit {
                            submitCommentAndResume()
                        }
                        .accessibilityIdentifier("ff-comment-input")

                        attachMediaButton

                        Button {
                            startVoiceInput()
                        } label: {
                            Group {
                                if voice.transcribing {
                                    ProgressView().controlSize(.small).tint(.white)
                                } else {
                                    Image(systemName: "mic.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.75))
                                }
                            }
                            .frame(width: 28, height: 30)
                        }
                        .buttonStyle(.press)
                        .disabled(voice.transcribing)
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 5)
                    .frame(height: 38)
                    .background(.white.opacity(0.12), in: Capsule())

                    Button {
                        submitCommentAndResume()
                    } label: {
                        Group {
                            if submittingComment {
                                ProgressView().controlSize(.mini).tint(.white)
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 14, weight: .bold))
                            }
                        }
                        .foregroundStyle(canSend ? .white : .white.opacity(0.45))
                        .frame(width: 36, height: 36)
                        .background(canSend ? T.fresh : Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.press)
                    .disabled(!canSend)
                    .accessibilityIdentifier("ff-comment-send")

                    // 暂停时常驻右侧高对比白色「继续」胶囊，随时零阻碍继续播放
                    if !film.isPlaying {
                        Button {
                            userResume()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("继续")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 11)
                            .frame(height: 36)
                            .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("ff-pause-resume")
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 54)
                .glassEffect(.regular.tint(.black.opacity(0.36)), in: Capsule())
                .padding(.horizontal, 12)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ff-pause-bar")
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color(red: 0.05, green: 0.05, blue: 0.06))
    }

    // MARK: - 共享组件：手势区、正中圆钮、进度条、批注行

    private func videoTapGestureLayer(isLandscape: Bool) -> some View {
        HStack(spacing: 0) {
            // 左 1/3：双击 -5s / 单击切控栏
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    performSkip(-5)
                }
                .onTapGesture(count: 1) {
                    handleVideoSingleTap(isLandscape: isLandscape)
                }

            // 中 1/3：横屏单击呼出/隐藏控制栏（不误停视频），竖屏单击切换播/停
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    handleCenterSingleTap(isLandscape: isLandscape)
                }

            // 右 1/3：双击 +5s / 单击切控栏
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    performSkip(5)
                }
                .onTapGesture(count: 1) {
                    handleVideoSingleTap(isLandscape: isLandscape)
                }
        }
    }

    @ViewBuilder
    private func centerStageOverlay(isLandscape: Bool, isKeyboardOpen: Bool) -> some View {
        if film.isScrubbing {
            HStack(spacing: 6) {
                Text(FFAPI.formatTimecode(film.scrubTime))
                    .foregroundStyle(.white)
                Text("/")
                    .foregroundStyle(.white.opacity(0.45))
                Text(FFAPI.formatTimecode(film.duration))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .font(.system(size: isLandscape ? 32 : 24, weight: .bold).monospacedDigit())
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: Capsule())
            .allowsHitTesting(false)
        } else if film.isBuffering && film.isLoaded {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
                .padding(18)
                .glassEffect(.regular, in: Circle())
                .allowsHitTesting(false)
        } else if !isKeyboardOpen && !showCommentsDrawer {
            if !film.isPlaying && activeVersion != nil {
                // 暂停态：正中醒目 62×62 液态玻璃「▶ 继续播放」大圆钮，一点即收起批注条并续播！
                Button {
                    userResume()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: 2)
                        .frame(width: 62, height: 62)
                        .glassEffect(.regular, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 14, y: 4)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-center-play")
            } else if isLandscape && showControls && film.isPlaying {
                // 横屏播放中呼出控制栏时，正中浮现大暂停圆钮方便单指轻点暂停
                Button {
                    userPause()
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 62, height: 62)
                        .glassEffect(.regular, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.8))
                        .shadow(color: .black.opacity(0.32), radius: 12, y: 4)
                }
                .buttonStyle(.press)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
    }

    private func seekFlashOverlay(_ flash: SeekFlash) -> some View {
        HStack {
            if flash.isRight { Spacer() }
            VStack(spacing: 4) {
                Image(systemName: flash.isRight ? "goforward.5" : "gobackward.5")
                    .font(.system(size: 24, weight: .semibold))
                Text(flash.text)
                    .font(.caption.weight(.bold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .frame(width: 86, height: 86)
            .glassEffect(.regular, in: Circle())
            .padding(.horizontal, 44)
            if !flash.isRight { Spacer() }
        }
        .allowsHitTesting(false)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    // 带彩色评论标记点的可拖拽粗进度条
    private func timelineScrubber() -> some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let d = max(film.duration, 0.1)
            let shownTime = film.isScrubbing ? film.scrubTime : film.currentTime
            let progress = min(1, max(0, shownTime / d))
            let trackH: CGFloat = film.isScrubbing ? 7 : 4.5

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.24))
                    .frame(height: trackH)

                Capsule()
                    .fill(Color.white)
                    .frame(width: max(trackH, w * progress), height: trackH)

                // 彩色评论时间轴打点
                ForEach(versionComments) { c in
                    let p = min(1, max(0, c.timecodeSec / d))
                    Circle()
                        .fill(c.resolved ? T.doneGreen.opacity(0.85) : Color(red: 1.0, green: 0.72, blue: 0.16))
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.black.opacity(0.65), lineWidth: 1))
                        .offset(x: min(w - 8, max(0, w * p - 4)))
                }

                // 拖拽圆柄
                Circle()
                    .fill(Color.white)
                    .frame(width: film.isScrubbing ? 16 : 12, height: film.isScrubbing ? 16 : 12)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .offset(x: min(w - 12, max(0, w * progress - (film.isScrubbing ? 8 : 6))))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if !film.isScrubbing {
                            cancelControlsAutoHide()
                            film.beginScrub()
                        }
                        let ratio = min(1, max(0, val.location.x / w))
                        film.updateScrub(to: ratio * d)
                    }
                    .onEnded { val in
                        let ratio = min(1, max(0, val.location.x / w))
                        film.updateScrub(to: ratio * d)
                        withAnimation(.easeOut(duration: 0.16)) {
                            film.endScrub()
                        }
                        if film.isPlaying {
                            scheduleControlsAutoHide()
                        }
                    }
            )
        }
        .frame(height: 30)
    }

    private func timecodeBadge(_ sec: Double) -> some View {
        Text(FFAPI.formatTimecode(sec))
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.25))
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(.white.opacity(0.12), in: Capsule())
    }

    private func commentRowCard(_ c: FFComment, compact: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                film.seek(to: c.timecodeSec, exact: true)
            } label: {
                Text(FFAPI.formatTimecode(c.timecodeSec))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(c.resolved ? T.doneGreen : Color(red: 1.0, green: 0.78, blue: 0.25))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        (c.resolved ? T.doneGreen.opacity(0.16) : Color.white.opacity(0.12)),
                        in: Capsule()
                    )
            }
            .buttonStyle(.press)

            VStack(alignment: .leading, spacing: 5) {
                Text(c.body)
                    .font(compact ? .footnote : .subheadline)
                    .foregroundStyle(c.resolved ? .white.opacity(0.45) : .white)
                    .strikethrough(c.resolved, color: .white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                if !c.attachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(c.attachments) { att in
                                Button {
                                    openCommentAttachmentPreview(att)
                                } label: {
                                    ZStack {
                                        FFPosterImage(url: att.resolvedThumbURL, maxWidth: 420)
                                            .frame(width: c.attachments.count == 1 ? 148 : 96, height: c.attachments.count == 1 ? 92 : 68)
                                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                    .stroke(.white.opacity(0.14), lineWidth: 0.7)
                                            )

                                        if att.isVideo {
                                            ZStack {
                                                Circle()
                                                    .fill(.black.opacity(0.68))
                                                    .frame(width: 28, height: 28)
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .offset(x: 1)
                                            }
                                            if att.duration > 0 {
                                                VStack {
                                                    Spacer()
                                                    HStack {
                                                        Spacer()
                                                        Text(FFAPI.formatTimecode(att.duration))
                                                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                                            .foregroundStyle(.white)
                                                            .padding(.horizontal, 4.5)
                                                            .padding(.vertical, 1.5)
                                                            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4))
                                                            .padding(4)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .frame(width: c.attachments.count == 1 ? 148 : 96, height: c.attachments.count == 1 ? 92 : 68)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    Text(c.author)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.48))
                    if c.resolved {
                        Text("已解决")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(T.doneGreen)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                film.seek(to: c.timecodeSec, exact: true)
            }

            HStack(spacing: 6) {
                Button {
                    Task { await toggleCommentResolved(c) }
                } label: {
                    Image(systemName: c.resolved ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(c.resolved ? T.doneGreen : .white.opacity(0.45))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.resolved ? "取消已解决" : "标为已解决")

                Button {
                    Task { await deleteComment(c) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.38))
                        .frame(width: 24, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除批注")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 9 : 11)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 交互逻辑

    private func handleVideoSingleTap(isLandscape: Bool) {
        if isCommentFocused {
            isCommentFocused = false
            return
        }
        if isLandscape {
            withAnimation(.easeOut(duration: 0.2)) {
                showControls.toggle()
            }
            if showControls && film.isPlaying {
                scheduleControlsAutoHide()
            } else {
                cancelControlsAutoHide()
            }
        } else {
            togglePlayPause()
        }
    }

    private func handleCenterSingleTap(isLandscape: Bool) {
        if isCommentFocused {
            isCommentFocused = false
            return
        }
        if isLandscape {
            withAnimation(.easeOut(duration: 0.2)) {
                showControls.toggle()
            }
            if showControls && film.isPlaying {
                scheduleControlsAutoHide()
            } else {
                cancelControlsAutoHide()
            }
        } else {
            togglePlayPause()
        }
    }

    private func togglePlayPause() {
        if film.isPlaying {
            userPause()
        } else {
            userResume()
        }
    }

    /// 用户主动暂停：按设置弹出非强制批注浮舱，但绝不强弹系统键盘！
    private func userPause() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        film.pause(recordTimecode: true)
        cancelControlsAutoHide()
        pauseBarDismissed = false
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            showControls = true
            if pauseAutoPrompt {
                showPauseBar = true
            }
        }
    }

    /// 用户点击「继续」或正中 ▶ 大圆钮：立刻收起键盘与浮舱并恢复播放
    private func userResume() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isCommentFocused = false
        if voice.recording {
            voice.cancel()
        }
        configureAudioSessionForPlayback()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            showPauseBar = false
            pauseBarDismissed = false
        }
        film.play()
        scheduleControlsAutoHide()
    }

    /// 用户点浮舱「收起」：干净收起批注条但保持安静暂停，把 100% 干净画面还给老板！
    private func dismissPauseBarKeepingPaused() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isCommentFocused = false
        if voice.recording {
            voice.cancel()
            configureAudioSessionForPlayback()
        }
        cancelControlsAutoHide()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            showPauseBar = false
            pauseBarDismissed = true
            showControls = false
        }
    }

    private func reopenPauseBar() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pauseBarDismissed = false
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            showPauseBar = true
            showControls = true
        }
    }

    private func openManualPauseCommentBar() {
        if film.isPlaying {
            film.pause(recordTimecode: true)
        }
        cancelControlsAutoHide()
        pauseBarDismissed = false
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            showPauseBar = true
            showControls = true
        }
    }

    private func stepFrame(_ delta: Int) {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        let fps = activeVersion?.fps ?? 25.0
        film.stepFrames(delta, fps: fps)
    }

    private func performSkip(_ delta: Double) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        film.seekRelative(delta)
        let id = (seekFlash?.id ?? 0) + 1
        withAnimation(.easeOut(duration: 0.16)) {
            seekFlash = SeekFlash(isRight: delta > 0, text: delta > 0 ? "+5秒" : "-5秒", id: id)
        }
        seekFlashTask?.cancel()
        seekFlashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                if self.seekFlash?.id == id {
                    self.seekFlash = nil
                }
            }
        }
    }

    private func scheduleControlsAutoHide() {
        controlsHideTask?.cancel()
        controlsHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            if self.film.isPlaying && !self.film.isScrubbing && !self.showPauseBar && !self.showCommentsDrawer {
                withAnimation(.easeOut(duration: 0.28)) {
                    self.showControls = false
                }
            }
        }
    }

    private func cancelControlsAutoHide() {
        controlsHideTask?.cancel()
        controlsHideTask = nil
    }

    private func closePlayer() {
        isCommentFocused = false
        if voice.recording { voice.cancel() }
        film.tearDown()
        OrientationManager.shared.rotateToPortrait(lock: true)
        dismiss()
    }

    // MARK: - 语音输入集成（复用 MediaKit.VoiceInputController）

    private func startVoiceInput() {
        isCommentFocused = false
        if film.isPlaying {
            film.pause(recordTimecode: true)
        }
        voice.start()
    }

    private func finishVoiceTranscription() {
        let pre = commentText
        voice.stopAndTranscribe(store: store, preText: pre) { txt in
            let clean = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                commentText = commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? clean
                    : (commentText + " " + clean)
            }
            configureAudioSessionForPlayback()
        }
    }

    private func configureAudioSessionForPlayback() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: - 数据与业务操作

    private func loadProjectDetail() async {
        loadingDetail = true
        detailError = nil
        do {
            let loaded = try await FinalFinalStore.shared.loadDetail(shareToken: shareToken, store.backend)
            detail = loaded
            isApproved = loaded.project.isApproved
            comments = loaded.comments

            let picked = loaded.versions.first(where: { $0.id == selectedVersionId })
                ?? loaded.versions.first(where: { $0.isDefault })
                ?? loaded.versions.last

            if let v = picked {
                selectedVersionId = v.id
                quality = v.hasProxy ? .proxy1080 : .original4K
                playVersion(v, quality: quality, seekTo: nil, autoPlay: true)
            }
            loadingDetail = false
        } catch {
            detailError = error.localizedDescription
            loadingDetail = false
        }
    }

    private func selectVersion(_ v: FFVersion) {
        guard v.id != selectedVersionId else { return }
        selectedVersionId = v.id
        let nextQ: VideoQuality = (quality == .proxy1080 && v.hasProxy) ? .proxy1080 : (v.hasOriginal ? .original4K : .proxy1080)
        quality = nextQ
        playVersion(v, quality: nextQ, seekTo: 0, autoPlay: true)
        showHUD("已切换至 \(v.displayLabel)")
    }

    private func toggleQuality() {
        guard let v = activeVersion, canSwitchQuality else { return }
        let sec = film.exactCurrentTime()
        let wasPlaying = film.isPlaying
        let nextQ: VideoQuality = (quality == .proxy1080) ? .original4K : .proxy1080
        quality = nextQ
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        playVersion(v, quality: nextQ, seekTo: sec, autoPlay: wasPlaying)
        showHUD(nextQ == .original4K ? "已切至 \(v.originalFullTitle)" : "已切至 \(v.proxyFullTitle)")
    }

    private func playVersion(_ v: FFVersion, quality q: VideoQuality, seekTo: Double?, autoPlay: Bool) {
        let url: URL? = {
            switch q {
            case .proxy1080: return v.resolvedProxyURL ?? v.resolvedMP4URL
            case .original4K: return v.resolvedMP4URL ?? v.resolvedProxyURL
            }
        }()
        guard let url else {
            film.loadError = "当前版本暂无可播放的视频流"
            return
        }
        configureAudioSessionForPlayback()
        film.load(url: url, fallbackDuration: v.duration, seekTo: seekTo, autoPlay: autoPlay)
        if autoPlay {
            scheduleControlsAutoHide()
        }
    }

    /// 发送批注：乐观落点 -> 清空收起浮舱 -> 自动继续播放（若此前为暂停态）
    private func submitCommentAndResume() {
        let trimmed = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        let readyServerAtts = draftAttachments.compactMap(\.serverAttachment)
        let attIds = readyServerAtts.map(\.id)
        guard (!trimmed.isEmpty || !attIds.isEmpty), !submittingComment, let v = activeVersion else { return }

        let fallbackBody = attIds.isEmpty ? "" : (readyServerAtts.contains(where: \.isVideo) ? "（参考视频）" : "（参考图片）")
        let displayBody = trimmed.isEmpty ? fallbackBody : trimmed

        let wasPaused = !film.isPlaying || showPauseBar
        let tc = activeTimecodeForComment
        let reqId = UUID().uuidString
        let optimistic = FFComment(
            id: "local-\(reqId)",
            versionId: v.id,
            author: FFAPI.defaultAuthor,
            timecodeSec: tc,
            body: displayBody,
            attachments: readyServerAtts,
            resolved: false,
            createdAt: Date()
        )

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            comments.append(optimistic)
            commentText = ""
            draftAttachments = []
            isCommentFocused = false
            showPauseBar = false
            pauseBarDismissed = false
        }

        if wasPaused {
            configureAudioSessionForPlayback()
            film.play()
            scheduleControlsAutoHide()
            showHUD("已记 \(FFAPI.formatTimecode(tc)) · 继续播放")
        } else {
            showHUD("已记 \(FFAPI.formatTimecode(tc))")
        }

        submittingComment = true
        Task {
            defer { submittingComment = false }
            do {
                let serverComment = try await FinalFinalStore.shared.postComment(
                    shareToken: shareToken,
                    versionId: v.id,
                    timecodeSec: tc,
                    body: trimmed,
                    attachmentIds: attIds,
                    optimisticAttachments: readyServerAtts,
                    author: FFAPI.defaultAuthor,
                    clientRequestId: reqId,
                    store.backend
                )
                if let idx = comments.firstIndex(where: { $0.id == optimistic.id }) {
                    comments[idx] = serverComment
                }
            } catch {
                comments.removeAll { $0.id == optimistic.id }
                if commentText.isEmpty {
                    commentText = trimmed
                }
                showHUD("提交失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 剪贴板贴图、相册选图片/视频与附件全屏预览

    private func handleTapAttachButton() {
        if film.isPlaying {
            film.pause(recordTimecode: true)
        }
        cancelControlsAutoHide()
        if UIPasteboard.general.hasImages {
            showAttachSourceDialog = true
        } else {
            showPhotoPicker = true
        }
    }

    private func pasteImageFromSystemClipboard() {
        guard let img = UIPasteboard.general.image else {
            showHUD("剪贴板中暂无图片")
            return
        }
        if draftAttachments.count >= 6 {
            showHUD("单条批注最多附带 6 个参考附件")
            return
        }
        queueImageAttachmentUpload(image: img, filename: "clipboard.jpg")
    }

    private func queueImageAttachmentUpload(image: UIImage, filename: String) {
        let thumb = Self.makeThumbnail(from: image, maxEdge: 420)
        let thumbData = thumb.jpegData(compressionQuality: 0.76)
        let fullImg = Self.makeThumbnail(from: image, maxEdge: 2560)
        guard let uploadData = fullImg.jpegData(compressionQuality: 0.86) else {
            showHUD("图片编码失败")
            return
        }
        let item = DraftRefAttachment(
            kind: "image",
            filename: filename,
            thumbnail: thumb,
            duration: 0,
            uploading: true,
            failed: false,
            serverAttachment: nil
        )
        let itemId = item.id
        draftAttachments.append(item)
        let w = Int(fullImg.size.width * fullImg.scale)
        let h = Int(fullImg.size.height * fullImg.scale)

        Task {
            do {
                let uploaded = try await FinalFinalStore.shared.uploadReferenceAttachment(
                    shareToken: shareToken,
                    data: uploadData,
                    kind: "image",
                    filename: filename,
                    mimeType: "image/jpeg",
                    width: w,
                    height: h,
                    duration: 0,
                    thumbJPEG: thumbData,
                    store.backend
                )
                if let idx = draftAttachments.firstIndex(where: { $0.id == itemId }) {
                    draftAttachments[idx].serverAttachment = uploaded
                    draftAttachments[idx].uploading = false
                }
            } catch {
                if let idx = draftAttachments.firstIndex(where: { $0.id == itemId }) {
                    draftAttachments[idx].uploading = false
                    draftAttachments[idx].failed = true
                }
                showHUD("贴图上传失败：\(error.localizedDescription)")
            }
        }
    }

    private func handlePickedPhotosItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        let remain = max(0, 6 - draftAttachments.count)
        guard remain > 0 else {
            showHUD("单条批注最多附带 6 个参考附件")
            pickedPhotoItems = []
            return
        }
        let slice = Array(items.prefix(remain))
        pickedPhotoItems = []

        for pickerItem in slice {
            let isMovie = pickerItem.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
            if isMovie {
                queueVideoPickerItemUpload(pickerItem)
            } else {
                Task {
                    if let data = try? await pickerItem.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data) {
                        queueImageAttachmentUpload(image: uiImg, filename: "reference.jpg")
                    } else {
                        showHUD("读取所选图片失败")
                    }
                }
            }
        }
    }

    private struct PickedMovieFile: Transferable {
        let url: URL
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(contentType: .movie) { movie in
                SentTransferredFile(movie.url)
            } importing: { received in
                let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
                let dst = FileManager.default.temporaryDirectory.appendingPathComponent("ff_ref_\(UUID().uuidString).\(ext)")
                try? FileManager.default.removeItem(at: dst)
                try FileManager.default.copyItem(at: received.file, to: dst)
                return PickedMovieFile(url: dst)
            }
        }
    }

    private func queueVideoPickerItemUpload(_ pickerItem: PhotosPickerItem) {
        let placeholder = DraftRefAttachment(
            kind: "video",
            filename: "reference.mp4",
            thumbnail: nil,
            duration: 0,
            uploading: true,
            failed: false,
            serverAttachment: nil
        )
        let itemId = placeholder.id
        draftAttachments.append(placeholder)

        Task {
            var tempURLs: [URL] = []
            defer {
                for u in tempURLs { try? FileManager.default.removeItem(at: u) }
            }
            do {
                guard let picked = try await pickerItem.loadTransferable(type: PickedMovieFile.self) else {
                    throw BackendError.other("读取所选视频失败")
                }
                tempURLs.append(picked.url)

                let asset = AVURLAsset(url: picked.url)
                let durCM = (try? await asset.load(.duration)) ?? .zero
                let durSec = durCM.seconds.isFinite ? max(0, durCM.seconds) : 0

                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 640, height: 640)
                var thumbImg: UIImage?
                if let cg = try? gen.copyCGImage(at: CMTime(seconds: min(0.25, max(0, durSec * 0.15)), preferredTimescale: 600), actualTime: nil) {
                    thumbImg = UIImage(cgImage: cg)
                }
                if let idx = draftAttachments.firstIndex(where: { $0.id == itemId }) {
                    draftAttachments[idx].thumbnail = thumbImg
                    draftAttachments[idx].duration = durSec
                }

                // 统一转封装/压制为 H.264 MP4（兼容所有网页浏览器秒播且大幅提速外网 5G 上传）
                let finalURL: URL
                let outMP4 = FileManager.default.temporaryDirectory.appendingPathComponent("ff_enc_\(UUID().uuidString).mp4")
                if let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) {
                    tempURLs.append(outMP4)
                    try await exporter.export(to: outMP4, as: .mp4)
                    finalURL = outMP4
                } else {
                    finalURL = picked.url
                }

                let videoData = try Data(contentsOf: finalURL)
                let thumbData = thumbImg.flatMap { Self.makeThumbnail(from: $0, maxEdge: 420).jpegData(compressionQuality: 0.76) }
                let uploaded = try await FinalFinalStore.shared.uploadReferenceAttachment(
                    shareToken: shareToken,
                    data: videoData,
                    kind: "video",
                    filename: "reference.mp4",
                    mimeType: "video/mp4",
                    width: Int(thumbImg?.size.width ?? 1280),
                    height: Int(thumbImg?.size.height ?? 720),
                    duration: durSec,
                    thumbJPEG: thumbData,
                    store.backend
                )
                if let idx = draftAttachments.firstIndex(where: { $0.id == itemId }) {
                    draftAttachments[idx].serverAttachment = uploaded
                    draftAttachments[idx].uploading = false
                }
            } catch {
                if let idx = draftAttachments.firstIndex(where: { $0.id == itemId }) {
                    draftAttachments[idx].uploading = false
                    draftAttachments[idx].failed = true
                }
                showHUD("参考视频上传失败：\(error.localizedDescription)")
            }
        }
    }

    private static func makeThumbnail(from image: UIImage, maxEdge: CGFloat) -> UIImage {
        let w = max(image.size.width, 1)
        let h = max(image.size.height, 1)
        let longest = max(w, h)
        guard longest > maxEdge else { return image }
        let ratio = maxEdge / longest
        let target = CGSize(width: max(1, (w * ratio).rounded()), height: max(1, (h * ratio).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private func openCommentAttachmentPreview(_ att: FFAttachment) {
        if film.isPlaying {
            film.pause(recordTimecode: true)
        }
        if att.isVideo {
            guard let url = att.resolvedURL else {
                showHUD("参考视频地址无效")
                return
            }
            previewVideoItem = VideoPreviewItem(
                id: att.id,
                title: att.filename.isEmpty ? "参考视频" : att.filename,
                url: url
            )
        } else {
            guard let fullURL = att.resolvedURL ?? att.resolvedThumbURL else { return }
            if let cached = FFImageCache.shared.cached(for: fullURL) {
                previewImageItem = ImagePreviewItem(id: att.id, image: cached)
                return
            }
            showHUD("正在加载高清参考图…")
            Task {
                if let loaded = await FFImageCache.shared.load(url: fullURL, maxWidth: 2560) {
                    previewImageItem = ImagePreviewItem(id: att.id, image: loaded)
                } else {
                    showHUD("参考图加载失败")
                }
            }
        }
    }

    private func toggleCommentResolved(_ c: FFComment) async {
        guard let idx = comments.firstIndex(where: { $0.id == c.id }) else { return }
        let nextVal = !c.resolved
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.18)) {
            comments[idx].resolved = nextVal
        }
        do {
            try await FinalFinalStore.shared.toggleResolve(
                shareToken: shareToken,
                commentId: c.id,
                versionId: c.versionId,
                resolved: nextVal,
                store.backend
            )
        } catch {
            if let cur = comments.firstIndex(where: { $0.id == c.id }) {
                comments[cur].resolved = !nextVal
            }
            showHUD("更新失败：\(error.localizedDescription)")
        }
    }

    private func deleteComment(_ c: FFComment) async {
        guard let idx = comments.firstIndex(where: { $0.id == c.id }) else { return }
        let removed = comments.remove(at: idx)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        do {
            try await FinalFinalStore.shared.deleteComment(
                shareToken: shareToken,
                commentId: c.id,
                versionId: c.versionId,
                wasResolved: c.resolved,
                store.backend
            )
            showHUD("已删除该条批注")
        } catch {
            comments.insert(removed, at: min(idx, comments.count))
            showHUD("删除失败：\(error.localizedDescription)")
        }
    }

    private func toggleApprove() async {
        guard !approvingToggle else { return }
        approvingToggle = true
        defer { approvingToggle = false }
        let next = !isApproved
        do {
            try await FinalFinalStore.shared.toggleApprove(shareToken: shareToken, approved: next, store.backend)
            isApproved = next
            showHUD(next ? "已标记为定稿" : "已恢复为待审阅")
        } catch {
            showHUD("定稿状态更新失败：\(error.localizedDescription)")
        }
    }

    private func syncCommentsToPR() async {
        guard let v = activeVersion, !syncingPR else { return }
        syncingPR = true
        defer { syncingPR = false }
        do {
            let count = try await FinalFinalStore.shared.syncToPR(
                shareToken: shareToken,
                versionId: v.id,
                includeResolved: false,
                store.backend
            )
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if let customMsg = FinalFinalStore.shared.lastSyncMessage, !customMsg.isEmpty {
                showHUD(customMsg)
            } else {
                showHUD(count > 0 ? "已同步 \(count) 条批注到 Premiere Pro" : "已同步至 Premiere Pro")
            }
        } catch {
            showHUD("同步 PR 失败：\(error.localizedDescription)")
        }
    }

    private struct AISendCandidate: Identifiable {
        let id: String
        let title: String
        let isCurrentlyOpen: Bool

        var shortTitle: String {
            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.count <= 18 { return clean.isEmpty ? "对话" : clean }
            return String(clean.prefix(18)) + "…"
        }
    }

    private var aiSendCandidateConversations: [AISendCandidate] {
        let ctrl = AgyWebController.shared
        var out: [AISendCandidate] = []
        var seen = Set<String>()

        // 1. 优先：用户进入审片前在工作台正打开着的对话
        for route in ctrl.navPath.reversed() {
            if case .chat(let cid, let rTitle) = route, !cid.isEmpty, !seen.contains(cid) {
                let realTitle = ctrl.conversations.first(where: { $0.id == cid })?.title ?? rTitle
                out.append(AISendCandidate(id: cid, title: realTitle, isCurrentlyOpen: true))
                seen.insert(cid)
                break
            }
        }

        // 2. 其次：标题或摘要与当前视频名相关、或最近活跃的前 2 条非归档对话
        let activeConvs = ctrl.conversations.filter { !$0.archived && !seen.contains($0.id) }
        let projKey = activeTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = activeConvs.filter { c in
            guard projKey.count >= 2 else { return false }
            let hay = (c.title + " " + c.summary).lowercased()
            return hay.contains(projKey) || hay.contains(shareToken.lowercased())
        }
        for c in (matched + activeConvs) {
            if out.count >= 3 { break }
            if seen.insert(c.id).inserted {
                out.append(AISendCandidate(id: c.id, title: c.title, isCurrentlyOpen: false))
            }
        }
        return out
    }

    private func buildCommentsPromptPayload() -> String? {
        let targets = openVersionComments.isEmpty ? versionComments : openVersionComments
        guard !targets.isEmpty else {
            showHUD("当前版本还没有批注，先暂停记一条吧")
            return nil
        }
        let verLabel = activeVersion?.displayLabel ?? "当前版本"
        var lines: [String] = []
        lines.append("请帮我根据以下横屏成片审片意见修改视频《\(activeTitle)》（版本：\(verLabel)）：")
        lines.append("")
        var hasAnyRef = false
        for (i, c) in targets.enumerated() {
            let refNote: String = {
                guard !c.attachments.isEmpty else { return "" }
                hasAnyRef = true
                let imgCnt = c.attachments.filter { !$0.isVideo }.count
                let vidCnt = c.attachments.filter { $0.isVideo }.count
                var parts: [String] = []
                if imgCnt > 0 { parts.append("\(imgCnt)张参考图") }
                if vidCnt > 0 { parts.append("\(vidCnt)段参考视频") }
                return " [附 \(parts.joined(separator: "+"))]"
            }()
            lines.append("\(i + 1). [\(FFAPI.formatTimecode(c.timecodeSec))] \(c.body)\(refNote)")
        }
        if hasAnyRef {
            lines.append("")
            lines.append("注：部分意见附带了参考图片或参考视频，请在审片工作台查看对应时间码附件。")
        }
        if let webURL = detail?.project.shareWebURL?.absoluteString {
            lines.append("")
            lines.append("审片链接：\(webURL)")
        }
        return lines.joined(separator: "\n")
    }

    /// 点击「发送给 AI 修改」：支持一键直接发给当前/近期对话或新开对话立即开改，也支持预填输入框再补两句
    private func sendCommentsToAI() {
        guard !sendingToAI else { return }
        guard buildCommentsPromptPayload() != nil else { return }
        if film.isPlaying {
            film.pause(recordTimecode: false)
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if AgyWebController.shared.conversations.isEmpty && !store.demo {
            Task {
                await AgyWebController.shared.refreshList(store: store, silent: true, force: true)
                showSendToAIDialog = true
            }
        } else {
            showSendToAIDialog = true
        }
    }

    private func prefillCommentsDraftAndJump(targetConvId: String?, targetTitle: String) {
        guard let draftPayload = buildCommentsPromptPayload() else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let ctrl = AgyWebController.shared
        ctrl.injectExternalDraft(draftPayload, for: targetConvId)
        if let cid = targetConvId, !cid.isEmpty {
            ctrl.pendingJumpAfterModal = .chat(id: cid, title: targetTitle)
        } else {
            ctrl.pendingJumpAfterModal = .newChat
        }
        showCommentsDrawer = false
        closePlayer()
    }

    private func dispatchCommentsDirectlyToAI(targetConvId: String?, targetTitle: String) async {
        guard !sendingToAI, let prompt = buildCommentsPromptPayload() else { return }
        if store.demo {
            prefillCommentsDraftAndJump(targetConvId: targetConvId, targetTitle: targetTitle)
            return
        }
        sendingToAI = true
        defer { sendingToAI = false }
        showHUD("正在发送审片意见给 AI…")

        var payload: [String: Any] = [
            "text": prompt,
            "quotes": [String](),
            "annotations": [[String: String]](),
            "imagePaths": [String](),
        ]
        if let cid = targetConvId, !cid.isEmpty {
            payload["id"] = cid
        } else {
            payload["model"] = "MODEL_PLACEHOLDER_M437"
            if let firstCwd = store.claudeProjects.first?.cwd, !firstCwd.isEmpty {
                payload["cwd"] = firstCwd
            }
        }

        do {
            let res = try await store.backend.post(API.agyNativeSend, payload)
            if res["ok"].exists && !res["ok"].bool {
                throw BackendError.other(res["error"].str.isEmpty ? "AI 会话发送失败" : res["error"].str)
            }
            let finalId = res["id"].str.isEmpty ? (targetConvId ?? "") : res["id"].str
            guard !finalId.isEmpty else {
                throw BackendError.other("未返回目标对话 ID")
            }
            AgyWebController.shared.syncRunningState(id: finalId, running: true)
            Task {
                await AgyWebController.shared.refreshList(store: store, silent: true, force: true)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            AgyWebController.shared.pendingJumpAfterModal = .chat(id: finalId, title: targetTitle)
            showCommentsDrawer = false
            closePlayer()
        } catch {
            showHUD("发送失败：\(error.localizedDescription)")
        }
    }

    private func showHUD(_ message: String) {
        hudToastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            hudToast = message
        }
        hudToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                if self.hudToast == message {
                    self.hudToast = nil
                }
            }
        }
    }
}
