import AVFoundation
import Observation
import SwiftUI
import UIKit

// MARK: 刷片审片：上下滑换一期，左右滑换版本；右边一排按钮写意见、改一版、换包装、定版

/// 一个页面一个播放器：只放当前那一版
@MainActor
@Observable
final class ClipPlayer {
    let player = AVPlayer()
    var time: Double = 0
    var duration: Double = 0
    var playing = false
    var loading = false
    private var loaded: String?
    private var timeObs: Any?
    private var endObs: NSObjectProtocol?

    func load(_ path: String, _ b: Backend) async {
        guard loaded != path else { return }
        tearDown()
        loaded = path
        loading = true
        let item = await svPlayerItem(path, b)
        guard loaded == path else { return }
        player.replaceCurrentItem(with: item)
        player.automaticallyWaitsToMinimizeStalling = true
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.time = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 { self.duration = d }
                if self.player.timeControlStatus == .playing { self.loading = false }
            }
        }
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.player.seek(to: .zero)
                if self.playing { self.player.play() }
            }
        }
        if playing { player.play() }
    }

    /// 进度条（11-23 老板）：按下去不跳，左右拖才从当前位置按拖的距离挪，方便微调
    var scrubbing = false
    private var scrubFrom: Double = 0
    private var wasPlaying = false
    func beginScrub() {
        guard !scrubbing else { return }
        scrubbing = true; scrubFrom = time; wasPlaying = playing; player.pause()
    }
    func scrub(_ dx: Double, width: Double) {
        guard abs(dx) >= 1 else { return }
        let d = max(duration, 0.1)
        seek(min(d, max(0, scrubFrom + dx / max(1, width) * d)))
    }
    func endScrub() {
        scrubbing = false
        if wasPlaying { player.play() }
    }

    /// 播放器此刻的秒数（拿不到就用最后记下的）
    var now: Double {
        let s = player.currentTime().seconds
        return s.isFinite && s > 0 ? s : time
    }
    func play() { playing = true; player.play() }
    func pause() { playing = false; player.pause() }
    func toggle() { playing ? pause() : play() }
    func seek(_ t: Double) {
        time = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func tearDown() {
        if let timeObs { player.removeTimeObserver(timeObs) }
        if let endObs { NotificationCenter.default.removeObserver(endObs) }
        timeObs = nil; endObs = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        loaded = nil; time = 0; duration = 0
    }
}

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    var fill = false
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var pl: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> V {
        let v = V(); v.pl.player = player; v.pl.videoGravity = fill ? .resizeAspectFill : .resizeAspect; v.backgroundColor = .black; return v
    }
    func updateUIView(_ v: V, context: Context) {
        if v.pl.player !== player { v.pl.player = player }
        let g: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
        if v.pl.videoGravity != g { v.pl.videoGravity = g }
    }
}

struct ReviewFeed: View {
    /// 打开时的片单（按 id 去 Studio 里取最新数据）
    var ids: [String]
    var start: String? = nil
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var current: String?
    @AppStorage("sv.skin3") private var skinRaw = FeedSkin.review.rawValue   // 默认纯净审片态，右上角一键透视抖音/小红书安全区
    private var skin: FeedSkin { FeedSkin(rawValue: skinRaw) ?? .review }
    private var studio: Studio { .shared }

    var body: some View {
        let items = ids.compactMap { id in studio.items.first { $0.id == id } }
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle").font(.system(size: 44, weight: .light))
                    Text("片子都看完了").font(.title3.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { it in
                            ReviewPage(item: it, active: (current ?? items.first?.id) == it.id, skin: skin)
                                .containerRelativeFrame([.horizontal, .vertical])
                                .id(it.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden)
                .ignoresSafeArea()
            }
            topBar(items)
            if let t = studio.toast { SVToast(text: t).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 120) }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .animation(.easeInOut(duration: 0.2), value: skinRaw)
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if current == nil { current = start ?? ids.first }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// 顶上一行：左边干净关闭，右边序号 + 安全区透视切换（所有核心操作全部移到底部单手拇指区）
    private func topBar(_ items: [SVItem]) -> some View {
        let cur = current ?? items.first?.id
        let idx = items.firstIndex { $0.id == cur }
        return HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 38, height: 34)
            }
            .modifier(TopChip())
            .accessibilityIdentifier("feed-close")

            Spacer()

            Menu {
                Picker("安全区预览", selection: $skinRaw) {
                    Label("纯净审片（无遮挡）", systemImage: "rectangle.portrait").tag(FeedSkin.review.rawValue)
                    Label("抖音安全区预览", systemImage: "music.note").tag(FeedSkin.douyin.rawValue)
                    Label("小红书安全区预览", systemImage: "book.closed").tag(FeedSkin.xhs.rawValue)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: skin == .review ? "viewfinder" : "eye.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text(skin == .review ? "安全区透视" : skin.name)
                        .font(.system(size: 12, weight: .semibold))
                    if let idx {
                        Text("· \(idx + 1)/\(items.count)")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }
                .padding(.horizontal, 12).frame(height: 34)
            }
            .modifier(TopChip())
            .accessibilityIdentifier("feed-skin")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func send(_ op: FeedOp, _ id: String?) { guard let id else { return }; FeedBus.shared.send(op, id) }
}

struct TopChip: ViewModifier {
    func body(content: Content) -> some View {
        content
            .glassEffect(.regular, in: Capsule())
            .contentShape(Capsule())
    }
}

/// 顶上「操作」菜单 → 当前这一条
enum FeedOp { case notes, record, voice, revise, style, publish, cover }
@MainActor
@Observable
final class FeedBus {
    static let shared = FeedBus()
    var op: FeedOp?
    var target: String?
    var tick = 0
    func send(_ o: FeedOp, _ id: String) { op = o; target = id; tick += 1 }
}

struct ReviewPage: View {
    var item: SVItem
    var active: Bool
    var skin: FeedSkin = .review
    @Environment(Store.self) private var store
    @State private var clip = ClipPlayer()
    @State private var ver: Int = 0
    @State private var sheet: Sheet?
    @State private var noteAt: Double = 0
    @State private var ask: Ask?
    @State private var scrubbing = false
    @State private var recordBGM: String?
    private var studio: Studio { .shared }

    enum Sheet: String, Identifiable { case notes, style, publish, record, voice, cover; var id: String { rawValue } }
    enum Ask: Identifiable { case revise(Int), publish, restyle(SVStyle); var id: String { switch self { case .revise: "r"; case .publish: "p"; case .restyle(let s): "s" + s.id } } }

    private var v: SVVersion? { item.versions.indices.contains(ver) ? item.versions[ver] : item.latest }

    var body: some View {
        GeometryReader { g in
            let vb = g.size.height - skin.bar(Screen.insets.bottom)   // 视频区下沿
            ZStack(alignment: .top) {
                Color.black
                ZStack {
                    TabView(selection: $ver) {
                        ForEach(Array(item.versions.enumerated()), id: \.element.id) { i, vv in
                            ZStack {
                                Color.black
                                if i == ver {
                                    PlayerSurface(player: clip.player, fill: skin != .review)
                                } else if !vv.poster.isEmpty {
                                    SVImage(path: SV.file(vv.poster)).aspectRatio(9 / 16, contentMode: skin == .review ? .fit : .fill)
                                }
                            }
                            .clipped()
                            .ignoresSafeArea()
                            .tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { clip.toggle() }
                    .accessibilityIdentifier("feed-video")

                    if clip.scrubbing {
                        (Text(SV.mmss(clip.time)).foregroundColor(.white) + Text(" / " + SV.mmss(clip.duration)).foregroundColor(.white.opacity(0.6)))
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                            .shadow(color: .black.opacity(0.5), radius: 8)
                            .allowsHitTesting(false)
                    } else if !clip.playing && active {
                        Image(systemName: "play.fill").font(.system(size: skin == .review ? 54 : 64)).foregroundStyle(.white.opacity(skin == .review ? 0.85 : 0.45))
                            .shadow(radius: 8).allowsHitTesting(false)
                    } else if clip.loading && active {
                        ProgressView().tint(.white).allowsHitTesting(false)
                    }
                }
                .frame(width: g.size.width, height: vb)
                .clipped()

                switch skin {
                case .review: reviewChrome
                case .douyin: DouyinChrome(title: item.title, clip: clip, videoBottom: vb, onComment: { openNotes() }, onShare: { perform(.publish) })
                case .xhs: XHSChrome(title: item.title, clip: clip, videoBottom: vb, onComment: { openNotes() }, onShare: { perform(.publish) })
                }
            }
        }
        .ignoresSafeArea()
        .task(id: "\(active)-\(ver)-\(v?.out ?? "")") { await sync() }
        .onAppear { if ver == 0 { ver = max(0, item.versions.count - 1) } }
        .onDisappear { clip.tearDown() }
        .onChange(of: FeedBus.shared.tick) { _, _ in
            if FeedBus.shared.target == item.id, let op = FeedBus.shared.op { perform(op) }
        }
        .sheet(item: $sheet) { s in sheetView(s) }
        .confirmationDialog(askTitle, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) { askButtons }
    }

    /// 11-23 老板：批注都记成 0:00 —— 直接问播放器现在在第几秒，不靠每 0.2 秒刷新的那个值
    private func openNotes() { clip.pause(); noteAt = clip.now; sheet = .notes }

    /// 顶上「操作」菜单和右边按钮共用
    private func perform(_ op: FeedOp) {
        switch op {
        case .notes: openNotes()
        case .record:
            if item.running != nil { studio.say("这期正在做下一版，做完再录"); return }
            clip.pause(); sheet = .record
        case .revise:
            let n = v?.newNotes ?? 0
            if item.running != nil { studio.say("下一版已经在做了"); return }
            if n == 0 { openNotes(); studio.say("先写一条意见"); return }
            ask = .revise(n)
        case .style: clip.pause(); sheet = .style
        case .publish: clip.pause(); sheet = .publish
        case .cover: clip.pause(); sheet = .cover
        case .voice:   // 在做下一版时也能打开：只换配乐照样能出（后台另出一版），换声音面板里再拦
            clip.pause(); sheet = .voice
        }
    }

    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .notes:
            if let v { NotesSheet(item: item, version: v, at: noteAt, clip: clip) { t in clip.seek(t); clip.play(); sheet = nil } .environment(store) }
        case .style:
            TemplatePicker(current: item.style) { s in sheet = nil; ask = .restyle(s) }.environment(store)
        case .publish:
            if let v { PublishSheet(item: item, version: v, hint: skin).environment(store) }
        case .cover:
            if let v { CoverSheet(item: item, version: v).environment(store) }
        case .record:
            RecordFromFeed(item: item, bgm: recordBGM).environment(store)
        case .voice:
            if let v { VoiceBGMSheet(item: item, version: v) { b in recordBGM = b; Task { try? await Task.sleep(nanoseconds: 600_000_000); sheet = .record } }.environment(store) }
        }
    }

    @ViewBuilder private var askButtons: some View {
        switch ask {
        case .revise(let n): Button("按 \(n) 条意见改，出下一版") { Task { await revise() } }
        case .publish: Button("定这一版") { Task { await publish() } }
        case .restyle(let s): Button(item.running == nil ? "用「\(s.name)」从头做一版" : "停掉在做的，用「\(s.name)」重做", role: item.running == nil ? nil : .destructive) { Task { await restyle(s) } }
        case nil: EmptyView()
        }
        Button("取消", role: .cancel) {}
    }

    /// 纯净审片模式：左下精简标题版本、底下带锚点进度条 + 单手大拇指四键底栏
    private var reviewChrome: some View {
        let pendingNotes = v?.newNotes ?? 0
        let totalNotes = v?.notes.count ?? 0
        let nearestNote = (v?.notes ?? []).min(by: { abs($0.t - clip.time) < abs($1.t - clip.time) })
            .flatMap { abs($0.t - clip.time) <= 1.2 ? $0 : nil }

        return VStack(spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .bottom, spacing: 10) {
                    info
                    Button { perform(.style) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "paintpalette")
                            Text("换包装")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("act-style")
                }

                if let nearestNote {
                    HStack(spacing: 6) {
                        Text(SV.mmss(nearestNote.t))
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.orange)
                        Text(nearestNote.text)
                            .font(.caption)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.65), in: Capsule())
                }
            }
            .padding(.horizontal, 16)

            scrubber.padding(.top, 10)

            // 单手大拇指热区四键底栏
            HStack(spacing: 8) {
                dockBtn("text.bubble.fill", "打点意见", badge: totalNotes, id: "act-notes") { perform(.notes) }
                dockBtn("waveform", "配音配乐", id: "act-voice") { perform(.voice) }
                dockBtn("photo.artframe", "封面墙", id: "act-cover") { perform(.cover) }

                if pendingNotes > 0 && item.running == nil {
                    Button { perform(.revise) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("按\(pendingNotes)条改")
                        }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("act-revise")
                } else {
                    let decided = item.decided > 0 && item.decided == v?.version
                    dockBtn(decided ? "checkmark.seal.fill" : "checkmark.seal", decided ? "已定版" : "定版导出", highlight: true, id: "act-publish") {
                        perform(.publish)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, max(20, Screen.insets.bottom))
        }
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.72), .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
                .frame(height: 290)
                .allowsHitTesting(false)
        }
    }

    private func dockBtn(_ symbol: String, _ title: String, badge: Int = 0, highlight: Bool = false, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(highlight ? Color(.systemBackground) : .white)
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(highlight ? Color.white : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                        .background(Color.orange, in: Capsule())
                        .offset(x: 3, y: -4)
                }
            }
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    private var askTitle: String {
        switch ask {
        case .revise: return "交给我按意见改？做好会出现在这里"
        case .publish: return "定这一版？定了以后照样能改"
        case .restyle: return item.running == nil ? "换个包装，从头做一版？现在这版留着" : "这期正在做下一版，要停掉它换包装吗？"
        case nil: return ""
        }
    }

    private func sync() async {
        guard let v else { return }
        if active {
            await clip.load(SV.video(v.out, lan: store.backend.isLAN), store.backend)
            clip.play()
        } else {
            clip.pause()
        }
    }

    // 左下：期号、标题、版本、包装、在做的下一版
    private var info: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("第 \(item.no) 期").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
            Text(item.title).font(.headline).foregroundStyle(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                chip(item.versions.count > 1 ? "第 \(v?.version ?? 1) 版 / 共 \(item.versions.count) 版" : "第 \(v?.version ?? 1) 版")
                if !item.styleName.isEmpty { chip(item.styleName) }
                if item.decided > 0 && item.decided == v?.version { chip("定稿版", tone: .blue) }
            }
            if let r = item.running {
                Label("第 \(r.version) 版在做：\(r.text)", systemImage: "hammer").font(.caption.weight(.medium)).foregroundStyle(Color(red: 0.45, green: 0.7, blue: 1))
            } else if item.versions.count > 1 {
                Text("左右滑看其他版本").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ s: String, tone: Color? = nil) -> some View {
        Text(s).font(.caption.weight(.medium)).lineLimit(1)
            .foregroundStyle(tone ?? .white.opacity(0.9))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.white.opacity(0.16), in: Capsule())
    }

    // 右边一排
    private var actions: some View {
        VStack(spacing: 8) {
            side("text.bubble.fill", "意见", badge: v?.notes.count ?? 0, id: "act-notes") { perform(.notes) }
            side("mic.fill", "录人声", id: "act-record") { perform(.record) }
            side("waveform", "换声音", id: "act-voice") { perform(.voice) }
            side("arrow.triangle.2.circlepath", "改一版", id: "act-revise") { perform(.revise) }
            side("paintpalette.fill", "换包装", id: "act-style") { perform(.style) }
            side("photo.artframe", "封面", id: "act-cover") { perform(.cover) }
            side(item.decided > 0 && item.decided == v?.version ? "checkmark.seal.fill" : "checkmark.seal", item.decided > 0 && item.decided == v?.version ? "已定稿" : "定稿", id: "act-publish") { perform(.publish) }
        }
        .padding(.bottom, 4)
    }

    private func side(_ symbol: String, _ title: String, badge: Int = 0, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 24, weight: .medium))
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(.black.opacity(0.28)))   // 白底片子上也看得清
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)").font(.caption2.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(Color.orange, in: Capsule()).offset(x: 4, y: -2)
                        }
                    }
                Text(title).font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 5, y: 1)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    // 进度条：拖动定位，意见的位置画成小点
    private var scrubber: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let d = max(clip.duration, 0.1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: clip.scrubbing ? 6 : 3)
                    Capsule().fill(.white).frame(width: g.size.width * min(1, clip.time / d), height: clip.scrubbing ? 6 : 3)
                    ForEach(v?.notes ?? []) { n in
                        Circle().fill(n.sent ? Color.white.opacity(0.6) : Color.orange).frame(width: 7, height: 7)
                            .offset(x: g.size.width * min(1, n.t / d) - 3.5)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { x in clip.beginScrub(); clip.scrub(x.translation.width, width: g.size.width) }
                    .onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { clip.endScrub() } })
            }
            .frame(height: 22)
            HStack {
                Text(SV.mmss(clip.time)); Spacer(); Text(SV.mmss(clip.duration))
            }
            .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(clip.scrubbing ? 0.95 : 0.55))
        }
        .padding(.horizontal, 16)
    }

    // 动作
    private func revise() async {
        guard let v else { return }
        do {
            _ = try await store.backend.post(SV.revise, ["id": item.id, "task": v.task])
            studio.say("交给我改了，做好出第 \(v.version + 1) 版")
            await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }
    private func publish() async {
        do {
            _ = try await store.backend.post(SV.save, ["id": item.id, "final_v": v?.version ?? item.latest?.version ?? 1])
            studio.say("定稿了，以后要改照样能改")
            await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }
    private func restyle(_ s: SVStyle) async {
        do {
            let r = try await store.backend.post(SV.restyle, ["id": item.id, "style": s.id])
            studio.say(r["stopped"].array.isEmpty ? "改用「\(s.name)」从头做了" : "原来那版停了，改用「\(s.name)」从头做")
            await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }
}

// MARK: 意见：按秒记，点时间跳过去

struct NotesSheet: View {
    var item: SVItem
    var version: SVVersion
    var at: Double
    var clip: ClipPlayer? = nil
    var onSeek: (Double) -> Void
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var stamp: Double = 0
    @State private var notes: [SVNote] = []
    @State private var text = ""
    @State private var sending = false
    @State private var confirmRevise = false
    @State private var voice = VoiceInputController()
    @FocusState private var focus: Bool
    private var studio: Studio { .shared }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    if notes.isEmpty {
                        Text("这一版还没有意见。暂停在哪一秒，意见就记在哪一秒。").font(.subheadline).foregroundStyle(T.sub)
                    }
                    ForEach(notes) { n in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Button { onSeek(n.t) } label: {
                                Text(SV.mmss(n.t)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.blue)
                            }
                            .buttonStyle(.borderless)
                            Text(n.text).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                            if n.sent { Tag(text: "已改") }
                        }
                        .swipeActions(edge: .trailing) {
                            if !n.sent { Button(role: .destructive) { Task { await del(n) } } label: { Label("删掉", systemImage: "trash") } }
                        }
                    }
                }
                .listStyle(.plain)
                composer
            }
            .navigationTitle("第 \(version.version) 版的意见")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                if notes.contains(where: { !$0.sent }) && item.running == nil {
                    ToolbarItem(placement: .confirmationAction) { Button("按意见改") { confirmRevise = true }.fontWeight(.semibold) }
                }
            }
            .confirmationDialog("按 \(notes.filter { !$0.sent }.count) 条意见改，出第 \(version.version + 1) 版？", isPresented: $confirmRevise, titleVisibility: .visible) {
                Button("交给我改") { Task { await revise() } }
                Button("取消", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { notes = version.notes; focus = version.notes.isEmpty; stamp = at > 0.05 ? at : (clip?.now ?? at) }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let err = voice.errorText {
                Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 16)
            }
            if voice.recording {
                HStack(spacing: 10) {
                    Circle().fill(Color.red).frame(width: 9, height: 9)
                    Text("\(SV.mmss(stamp)) · 正在听修改意见 \(voice.seconds)s")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Spacer()
                    Button("取消") { voice.cancel() }.font(.subheadline).foregroundStyle(T.sub)
                    Button {
                        voice.stopAndTranscribe(store: store) { txt in
                            text = text.isEmpty ? txt : (text + " " + txt)
                        }
                    } label: {
                        Text("说完了").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(Color.blue, in: Capsule())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    Text(SV.mmss(stamp)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.orange)
                        .padding(.bottom, 9)
                        .onTapGesture { if let c = clip { stamp = c.now } }
                    TextField(voice.transcribing ? "正在转写语音…" : "这一秒哪里要改（可点右侧语音说）", text: $text, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($focus)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityIdentifier("note-input")
                    Button {
                        focus = false
                        voice.toggle(store: store) { txt in
                            text = text.isEmpty ? txt : (text + " " + txt)
                        }
                    } label: {
                        Group {
                            if voice.transcribing { ProgressView().controlSize(.small) }
                            else { Image(systemName: "mic.fill").font(.system(size: 16, weight: .medium)).foregroundStyle(T.sub) }
                        }
                        .frame(width: 34, height: 36)
                    }
                    .buttonStyle(.plain)
                    Button { Task { await add() } } label: {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color(.systemGray3) : .blue, in: Circle())
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                    .accessibilityIdentifier("note-send")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .background(.bar)
    }

    private func add() async {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        sending = true; defer { sending = false }
        do {
            let t = stamp > 0.05 ? stamp : (clip?.now ?? stamp)
            let r = try await store.backend.post(SV.note, ["id": item.id, "task": version.task, "t": t, "text": s])
            withAnimation(Motion.spring) { notes = r["notes"].array.map(SVNote.init).sorted { $0.t < $1.t } }
            text = ""
            await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }
    private func del(_ n: SVNote) async {
        do {
            let r = try await store.backend.post(SV.note, ["id": item.id, "task": version.task, "op": "del", "cid": n.id])
            withAnimation(Motion.spring) { notes = r["notes"].array.map(SVNote.init).sorted { $0.t < $1.t } }
            await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }
    private func revise() async {
        do {
            _ = try await store.backend.post(SV.revise, ["id": item.id, "task": version.task])
            studio.say("交给我改了，做好出第 \(version.version + 1) 版")
            dismiss()
            await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }
}

// MARK: 换包装：自由发挥 / 选一个模板

struct TemplatePicker: View {
    var current: String
    var onPick: (SVStyle) -> Void
    @Environment(\.dismiss) private var dismiss
    private var studio: Studio { .shared }
    private let cols = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { onPick(SVStyle(JSON(any: ["id": "free", "name": "自由发挥"]))) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("自由发挥").font(.title2.weight(.bold))
                                Spacer()
                                if current.isEmpty || current == "free" { Tag(text: "现在用的", tone: .work) }
                            }
                            Text("不套模板，按这期内容自己设计画面").font(.subheadline).foregroundStyle(T.sub)
                        }
                        .foregroundStyle(T.ink)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(T.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("tpl-free")

                    Text("或者选一个模板").font(.headline).foregroundStyle(T.sub).padding(.top, 8).padding(.horizontal, 4)
                    LazyVGrid(columns: cols, spacing: 18) {
                        ForEach(studio.styles.filter { $0.id != "free" }) { s in
                            Button { onPick(s) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack {
                                        if s.cover {
                                            SVImage(path: SV.cover(s.id))
                                        } else {
                                            Rectangle().fill(Color(.tertiarySystemFill))
                                            Text(s.name).font(.headline).multilineTextAlignment(.center).padding(10).foregroundStyle(T.sub)
                                        }
                                    }
                                    .aspectRatio(9 / 13, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(current == s.id ? Color.blue : .clear, lineWidth: 3))
                                    HStack(spacing: 4) {
                                        if s.pick == "keep" { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.blue) }
                                        Text(s.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    }
                                    Text(current == s.id ? "现在用的" : s.desc).font(.caption).foregroundStyle(T.sub).lineLimit(2)
                                }
                                .foregroundStyle(T.ink)
                            }
                            .buttonStyle(.press)
                        }
                    }
                }
                .padding(.horizontal, K.side)
                .padding(.bottom, 30)
            }
            .background(T.bg)
            .navigationTitle("换个包装")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

struct SVToast: View {
    var text: String
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.black.opacity(0.78), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 0.5))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(Motion.spring, value: text)
            .allowsHitTesting(false)
    }
}


// MARK: 录人声：提词器录完 → 上传、识别、放进这期 → 用人声重做（画面沿用上一版）

struct RecordFromFeed: View {
    var item: SVItem
    var bgm: String? = nil
    @Environment(Store.self) private var store
    @State private var script: String?
    private var studio: Studio { .shared }
    var body: some View {
        Group {
            if let script {
                Recorder(script: script) { url in
                    Task {
                        do {
                            try await studio.submitRecording(id: item.id, url: url, name: "App 录音.m4a", revoice: !item.versions.isEmpty, bgm: bgm, store.backend) { studio.say($0) }
                            studio.say("用你的声音重做了，做好出第 \((item.latest?.version ?? 0) + 1) 版")
                            await studio.load(store.backend)
                        } catch { studio.say(error.localizedDescription) }
                    }
                }
            } else {
                ProgressView("在拿这期的稿子…").task {
                    let d = try? await store.backend.get(SV.topic(item.id))
                    script = d?["script"].str ?? ""
                }
            }
        }
    }
}
