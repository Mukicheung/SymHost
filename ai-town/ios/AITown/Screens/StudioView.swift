import SwiftUI

// MARK: 短视频：首页一句结论 → 刷片审片 → 等你处理（左滑直接处理）→ 我在做 → 已定稿

struct StudioView: View {
    @Environment(Store.self) private var store
    @State private var feed: [String]?
    @State private var feedStart: String?
    @State private var activeFFRoute: FFRoute?
    @State private var showNew = false
    @State private var showPublished = false
    @State private var push: String?
    private var studio: Studio { .shared }
    private var ff: FinalFinalStore { .shared }

    var body: some View {
        let review = studio.toReview
        let wait = studio.waiting.filter { $0.stage != 5 || $0.run != nil }   // 看片的在上面的刷片卡里
        let hasShortVideoStudio = studio.isAvailable
        List {
            Section {
                ffProjectsBlock
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } header: {
                SectionTitle(
                    title: "本地视频审片",
                    tone: (ff.pendingCount > 0 || ff.uploadingCount > 0) ? .wait : .calm,
                    count: ff.projects.isEmpty ? nil : ff.projects.count,
                    trailing: ff.projects.isEmpty ? "" : ffSectionTrailingText
                )
                .textCase(nil)
            }

            if hasShortVideoStudio {
                Section {
                    hero(review)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } header: { verdict(review, wait).rise(0, base: 0.05) }

                Section {
                    NavigationLink(value: CloneHome()) {
                        HStack(spacing: 12) {
                            Image(systemName: "link.badge.plus").font(.body.weight(.semibold)).foregroundStyle(T.ink).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("解析复刻").font(.body.weight(.semibold))
                                Text("贴别人的抖音、小红书、B 站链接，拆完照着做一期").font(.caption).foregroundStyle(T.sub)
                            }
                        }
                    }
                    .accessibilityIdentifier("sv-clone")

                    if !studio.producerModels.isEmpty {
                        modelRow
                    }
                }

                Section {
                    ForEach(Array(wait.enumerated()), id: \.element.id) { i, e in
                        NavigationLink(value: e.id) { row(e) }
                            .rise(i, base: 0.15)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipe(e) }
                            .accessibilityIdentifier("wait-\(i)")
                    }
                    if wait.isEmpty {
                        Text(studio.loaded ? "没有要你改稿、配音的" : "正在读工作台…").foregroundStyle(T.sub)
                    }
                } header: { SectionTitle(title: "等你处理", tone: .wait, count: wait.count).textCase(nil) }
                  footer: { if !wait.isEmpty { Text("左滑一行能直接处理").font(.footnote) } }

                Section {
                    ForEach(studio.research.indices, id: \.self) { i in
                        let r = studio.research[i]
                        HStack(spacing: 12) {
                            ProgressView().controlSize(.small)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).lineLimit(2)
                                Text(r.step.isEmpty ? "查资料、写初稿" : r.step).font(.subheadline).foregroundStyle(T.sub)
                            }
                        }
                    }
                    ForEach(studio.doing) { e in
                        NavigationLink(value: e.id) { doingRow(e) }
                    }
                    if studio.doing.isEmpty && studio.research.isEmpty {
                        Text("现在没有在跑的").foregroundStyle(T.sub)
                    }
                } header: { SectionTitle(title: "我在做", tone: .work, count: studio.doing.count + studio.research.count).textCase(nil) }
                  footer: { Text("写稿、配音、做片都在网关后台跑，做完自动挪到上面").font(.footnote) }

                if !studio.settled.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showPublished) {
                            ForEach(studio.settled.prefix(30)) { e in
                                NavigationLink(value: e.id) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("第 \(e.no) 期 · \(e.title)").lineLimit(1)
                                        Text(e.next + "，点进去还能重新配音、换包装、改一版").font(.caption).foregroundStyle(T.sub).lineLimit(1)
                                    }
                                }
                            }
                        } label: { Text("已定稿 \(studio.settled.count) 期").foregroundStyle(T.sub) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .navigationTitle("审片")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if hasShortVideoStudio {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                        .accessibilityIdentifier("sv-new")
                } else {
                    Button {
                        Task { await FinalFinalStore.shared.loadProjects(store.backend, fresh: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新审片列表")
                }
            }
        }
        .navigationDestination(for: String.self) { EpisodeView(id: $0) }
        .navigationDestination(for: CloneHome.self) { _ in CloneView() }
        .navigationDestination(for: CloneRoute.self) { CloneDetail(id: $0.id) }
        .navigationDestination(item: $push) { EpisodeView(id: $0) }
        .refreshable { await refreshStudioAndFF(fresh: true) }
        .task {
            await refreshStudioAndFF(fresh: true)
            consumePendingFFTokenIfNeeded()
            while !Task.isCancelled {
                let waitNs: UInt64 = ff.uploadingCount > 0 ? 4_500_000_000 : 9_000_000_000
                try? await Task.sleep(nanoseconds: waitNs)
                if Task.isCancelled { break }
                guard Router.shared.tab == .studio, activeFFRoute == nil, feed == nil else { continue }
                await FinalFinalStore.shared.loadProjects(store.backend, fresh: true)
            }
        }
        .onAppear {
            consumePendingFFTokenIfNeeded()
            Task { await refreshStudioAndFF(fresh: true) }
        }
        .onChange(of: Router.shared.tab) { _, newTab in
            if newTab == .studio {
                Task { await refreshStudioAndFF(fresh: true) }
            }
        }
        .onChange(of: ff.pendingOpenToken) { _, _ in
            consumePendingFFTokenIfNeeded()
        }
        .sheet(isPresented: $showNew) { NewTopicSheet().environment(store) }
        .fullScreenCover(item: $activeFFRoute, onDismiss: {
            OrientationManager.shared.rotateToPortrait(lock: true)
            AgyWebController.shared.consumePendingJumpIfNeeded()
            Task { await FinalFinalStore.shared.loadProjects(store.backend, fresh: true) }
        }) { route in
            LongReviewPlayerView(
                shareToken: route.shareToken,
                initialTitle: route.title,
                startInLandscape: route.startInLandscape
            )
            .environment(store)
        }
        .fullScreenCover(item: Binding(get: { feed.map { FeedRoute(ids: $0, start: feedStart) } }, set: { if $0 == nil { feed = nil } })) { r in
            ReviewFeed(ids: r.ids, start: r.start).environment(store)
                .onDisappear { Task { await store.loadStudio() } }
        }
        .overlay(alignment: .bottom) {
            if let t = studio.toast ?? ff.toast {
                SVToast(text: t).padding(.bottom, 90)
            }
        }
    }

    struct CloneHome: Hashable {}
    struct FeedRoute: Identifiable { var ids: [String]; var start: String?; var id: String { ids.joined(separator: ",") + (start ?? "") } }
    struct FFRoute: Identifiable, Hashable {
        var shareToken: String
        var title: String
        var startInLandscape: Bool
        var id: String { "\(shareToken)-\(startInLandscape)" }
    }

    private var ffSectionTrailingText: String {
        var parts: [String] = []
        if ff.uploadingCount > 0 { parts.append("\(ff.uploadingCount) 条同步中") }
        if ff.pendingCount > 0 { parts.append("\(ff.pendingCount) 条待审") }
        else if ff.modifyingCount > 0 { parts.append("\(ff.modifyingCount) 条待修改") }
        return parts.isEmpty ? "全部已定稿" : parts.joined(separator: " · ")
    }

    private func refreshStudioAndFF(fresh: Bool) async {
        async let s: Void = store.loadStudio()
        async let f: Void = FinalFinalStore.shared.loadProjects(store.backend, fresh: fresh)
        _ = await (s, f)
    }

    private func consumePendingFFTokenIfNeeded() {
        guard let raw = FinalFinalStore.shared.pendingOpenToken?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return }
        FinalFinalStore.shared.pendingOpenToken = nil
        let matchedTitle = ff.projects.first(where: { $0.shareToken == raw })?.title ?? "横屏成片审片"
        activeFFRoute = FFRoute(shareToken: raw, title: matchedTitle, startInLandscape: false)
    }

    // MARK: - 横屏成片审片卡片

    @ViewBuilder
    private var ffProjectsBlock: some View {
        if !ff.projects.isEmpty {
            VStack(spacing: 12) {
                ForEach(Array(ff.projects.enumerated()), id: \.element.id) { index, project in
                    ffProjectCard(project, index: index)
                }
            }
        } else if !ff.loaded {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在同步横屏成片…")
                    .font(.subheadline)
                    .foregroundStyle(T.sub)
                Spacer()
            }
            .padding(16)
            .background(T.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let err = ff.error {
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(T.sub)
                Text(err)
                    .font(.subheadline)
                    .foregroundStyle(T.sub)
                    .lineLimit(2)
                Spacer()
                Button("重试") {
                    Task { await FinalFinalStore.shared.loadProjects(store.backend, fresh: true) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(T.runningInk)
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(T.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(T.runningInk.opacity(0.12))
                            .frame(width: 42, height: 42)
                        Image(systemName: "film.stack")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(T.runningInk)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地视频时间轴审片仓")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(T.ink)
                        Text("零外部依赖 · 逐帧打点 · Premiere 标记导出")
                            .font(.caption)
                            .foregroundStyle(T.sub)
                    }
                    Spacer()
                }

                Text("将 `.mp4 / .mov` 放入 Mac 的 `~/Movies/AITownReview` 即可在手机上逐帧打点审片、导出 Premiere 标记并一键发给 AI 修改；也可将本仓库拖给 AI，按 `AGENTS.md` 把此板块替换成你自己的专属业务面板。")
                    .font(.subheadline)
                    .foregroundStyle(T.sub)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await FinalFinalStore.shared.initLocalReviewDir(store.backend) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.badge.plus")
                        Text("初始化并刷新审片目录")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(T.inkInverse)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(T.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ff-init-review-dir")
            }
            .padding(18)
            .background(T.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func ffProjectCard(_ p: FFProject, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 主点击区：16:9 封面 + 标题（进竖屏审片，可一键转横屏）
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeFFRoute = FFRoute(shareToken: p.shareToken, title: p.title, startInLandscape: false)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        FFPosterImage(url: p.resolvedPosterURL)
                            .aspectRatio(16 / 9, contentMode: .fill)
                            .frame(maxWidth: .infinity)
                            .clipped()

                        // 底部柔和压暗以保证时长胶囊高可读
                        LinearGradient(
                            colors: [.clear, .clear, .black.opacity(0.56)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .allowsHitTesting(false)

                        // 左上角：定稿 / 新版本同步中 / 待修改 / 待审阅 状态标签
                        VStack {
                            HStack {
                                let amber = Color(red: 0.96, green: 0.62, blue: 0.12)
                                HStack(spacing: 4.5) {
                                    if p.isApproved {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.system(size: 10.5, weight: .bold))
                                        Text("已定稿")
                                    } else if p.isUploadingNewVersion {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .font(.system(size: 10, weight: .bold))
                                        Text("\(p.uploadingVersion) 同步中")
                                    } else if p.openCommentCount > 0 {
                                        Circle()
                                            .fill(amber)
                                            .frame(width: 6, height: 6)
                                        Text("待修改")
                                    } else {
                                        Circle()
                                            .fill(T.runningInk)
                                            .frame(width: 6, height: 6)
                                        Text("待审阅")
                                    }
                                }
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(
                                    p.isApproved ? T.doneGreen : (p.isUploadingNewVersion ? Color(red: 0.45, green: 0.78, blue: 1.0) : (p.openCommentCount > 0 ? amber : .white))
                                )
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(.black.opacity(0.68), in: Capsule())
                                .overlay(
                                    Capsule().stroke(
                                        p.isApproved ? T.doneGreen.opacity(0.45) : (p.openCommentCount > 0 && !p.isUploadingNewVersion ? amber.opacity(0.42) : .white.opacity(0.18)),
                                        lineWidth: 0.6
                                    )
                                )

                                Spacer()
                            }
                            Spacer()

                            // 右下角：时长胶囊
                            HStack {
                                Spacer()
                                if p.latestDuration > 0 {
                                    Text(FFAPI.formatTimecode(p.latestDuration))
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(.black.opacity(0.72), in: Capsule())
                                }
                            }
                        }
                        .padding(10)
                    }
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipped()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(p.title)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(T.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if !p.clientName.isEmpty {
                            Text(p.clientName)
                                .font(.caption)
                                .foregroundStyle(T.sub)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ff-card-\(index)")

            // 底部元信息 + 右下角液态玻璃「横屏看」快捷入口（独立 Button，零手势冲突）
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    if !p.latestVersion.isEmpty {
                        Text(p.latestVersion)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(T.runningInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(T.runningInk.opacity(0.13), in: Capsule())
                            .lineLimit(1)
                    }

                    if p.isUploadingNewVersion {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(T.runningInk)
                            Text("\(p.uploadingVersion) 上传中")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(T.runningInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(T.runningInk.opacity(0.10), in: Capsule())
                        .lineLimit(1)
                    } else if p.openCommentCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "text.bubble.fill")
                                .font(.system(size: 10))
                            Text("\(p.openCommentCount) 条待改")
                                .font(.caption.weight(.semibold).monospacedDigit())
                        }
                        .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.12))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color(red: 0.96, green: 0.62, blue: 0.12).opacity(0.14), in: Capsule())
                        .lineLimit(1)
                    } else if p.totalCommentCount > 0 {
                        Text("\(p.totalCommentCount) 条已解决")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(T.doneGreen)
                            .lineLimit(1)
                    } else if p.versionCount > 1 {
                        Text("新版待审 · 共 \(p.versionCount) 版")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(T.doneGreen)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    activeFFRoute = FFRoute(shareToken: p.shareToken, title: p.title, startInLandscape: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.landscape.rotate")
                            .font(.system(size: 12, weight: .semibold))
                        Text("横屏看")
                            .font(.caption.weight(.bold))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .glassEffect(.regular.tint(T.fresh).interactive(), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("ff-landscape-quick-\(index)")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 13)
        }
        .background(T.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // 一句结论
    private func verdict(_ review: [SVItem], _ wait: [SVEpisode]) -> some View {
        let n = studio.doing.count + studio.research.count
        return HStack(spacing: 10) {
            Circle().fill(review.isEmpty && wait.isEmpty ? T.fresh : T.accent).frame(width: 8.5, height: 8.5)
            Group {
                if review.isEmpty && wait.isEmpty {
                    Text("没有等你的").bold() + Text(n > 0 ? "，\(n) 期在做" : "").foregroundStyle(T.sub)
                } else {
                    Text([review.isEmpty ? nil : "\(review.count) 条片子等你看", wait.isEmpty ? nil : "\(wait.count) 期等你处理"].compactMap { $0 }.joined(separator: "，")).bold()
                    + Text(n > 0 ? "，\(n) 期在做" : "").foregroundStyle(T.sub)
                }
            }
            .font(.title3).foregroundStyle(T.ink)
        }
        .textCase(nil)
        .padding(.top, 4).padding(.bottom, 6)
        .accessibilityIdentifier("sv-verdict")
    }

    private var modelRow: some View {
        let cur = studio.producerModels.first(where: { $0.id == studio.producerModel })
        return Menu {
            ForEach(studio.producerModels) { opt in
                Button {
                    Task { await studio.setProducerModel(opt.id, store.backend) }
                } label: {
                    if opt.id == studio.producerModel {
                        Label("\(opt.label) · \(opt.desc)", systemImage: "checkmark")
                    } else {
                        Text("\(opt.label) · \(opt.desc)")
                    }
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "cpu").font(.body.weight(.semibold)).foregroundStyle(T.ink).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("视频制作模型").font(.body.weight(.semibold)).foregroundStyle(T.ink)
                    Text("与桌面端同步").font(.caption).foregroundStyle(T.sub).lineLimit(1)
                }
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Text(cleanStudioModelLabel(studio.producerModelLabel))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(T.sub)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(T.faint)
                }
            }
        }
        .accessibilityIdentifier("sv-model")
    }

    private func cleanStudioModelLabel(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "读取中" }
        if s.lowercased().contains("opus") { return "Gemini 4 Carbon" }
        if s.lowercased().contains("sonnet") { return "Gemini 4 Neon" }
        return s
    }

    // 刷片卡：三张封面叠着
    private func hero(_ review: [SVItem]) -> some View {
        let all = studio.items
        let list = review.isEmpty ? all : review
        return Button {
            feedStart = nil
            feed = list.map(\.id)
        } label: {
            HStack(spacing: 16) {
                if !list.isEmpty {
                    ZStack {
                        ForEach(Array(list.prefix(3).enumerated().reversed()), id: \.element.id) { i, it in
                            SVImage(path: SV.file(it.latest?.poster ?? ""))
                                .frame(width: 66, height: 117)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(T.card, lineWidth: 2))
                                .rotationEffect(.degrees(Double(i) * 6))
                                .offset(x: CGFloat(i) * 14)
                        }
                    }
                    .frame(width: 104, height: 128, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(review.isEmpty ? "刷一遍所有片子" : "刷片审片").font(.title3.weight(.bold)).foregroundStyle(T.ink)
                    Text(review.isEmpty ? "\(all.count) 期出过片，都看过了" : "\(review.count) 条等你看").font(.subheadline.weight(.semibold)).foregroundStyle(review.isEmpty ? T.fresh : T.accent)
                    Text("上下滑换一期，左右滑换版本，暂停在哪秒意见就记在哪秒").font(.caption).foregroundStyle(T.sub).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle().fill(T.ink).frame(width: 38, height: 38)
                    Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(T.inkInverse).offset(x: 1)
                }
            }
            .padding(16)
            .background(T.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.press)
        .disabled(all.isEmpty)
        .accessibilityIdentifier("sv-feed")
    }

    private func stageTag(_ e: SVEpisode) -> String {
        if e.run != nil { return "在做" }
        return ["", "等稿", "改稿", "配音", "开做", "看片"][min(5, max(0, e.stage))]
    }

    private func row(_ e: SVEpisode) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(stageTag(e)).font(.caption.weight(.bold)).foregroundStyle(e.tone.color).frame(width: 30, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.title).font(.body).lineLimit(2)
                Text("第 \(e.no) 期 · \(e.next)").font(.subheadline).foregroundStyle(T.sub).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private func doingRow(_ e: SVEpisode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(e.title).font(.body).lineLimit(1)
            HStack(spacing: 8) {
                Text("第 \(e.no) 期 · \(e.run?.text ?? "")").font(.subheadline).foregroundStyle(T.sub).lineLimit(1)
                Spacer()
            }
            Meter(value: (e.run?.progress ?? 0) * 100, tone: .work)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func swipe(_ e: SVEpisode) -> some View {
        switch e.stage {
        case 5:
            Button { feedStart = e.id; feed = [e.id] } label: { Label("看片", systemImage: "play.fill") }.tint(.blue)
        case 3:
            Button { Task { await aiMake(e) } } label: { Label("AI 配音开做", systemImage: "waveform") }.tint(.blue)
        case 4:
            Button { Task { await make(e) } } label: { Label("开做", systemImage: "film") }.tint(.blue)
        default:
            Button { push = e.id } label: { Label("去改稿", systemImage: "square.and.pencil") }.tint(.blue)
        }
    }

    private func aiMake(_ e: SVEpisode) async {
        do {
            _ = try await store.backend.post(SV.make, ["id": e.id, "voice": "豆包B", "ai": true])   // 一键用老板自己的 AI 声音
            studio.say("第 \(e.no) 期开始 AI 配音，配完自动做片")
            await store.loadStudio()
        } catch { studio.say(error.localizedDescription) }
    }
    private func make(_ e: SVEpisode) async {
        do {
            _ = try await store.backend.post(SV.make, ["id": e.id])
            studio.say("第 \(e.no) 期开始做片")
            await store.loadStudio()
        } catch { studio.say(error.localizedDescription) }
    }
}

// MARK: 新做一期：标题 + 你的思路

struct NewTopicSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var idea = ""
    @State private var sending = false
    @FocusState private var focus: Bool
    private var studio: Studio { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("标题，比如：iCloud 照片不等于备份", text: $title).focused($focus) } header: { Text("标题") }
                Section {
                    TextField("想讲什么、站什么立场、开头怎么切、哪几个点必须讲、有没有参考链接", text: $idea, axis: .vertical).lineLimit(6...14)
                } header: { Text("你的思路") } footer: { Text("我只查这一期要用的资料，查完按你的思路写初稿，一般 10 分钟左右，写好出现在「等你处理」") }
            }
            .navigationTitle("新做一期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("写文案") { Task { await go() } }.fontWeight(.semibold)
                        .disabled(title.trimmingCharacters(in: .whitespaces).count < 3 || sending)
                }
            }
            .onAppear { focus = true }
        }
        .presentationDetents([.large])
    }

    private func go() async {
        sending = true; defer { sending = false }
        do {
            _ = try await store.backend.post(SV.new, ["title": title, "idea": idea])
            studio.say("开始查资料、写初稿了")
            dismiss()
            await store.loadStudio()
        } catch { studio.say(error.localizedDescription) }
    }
}
