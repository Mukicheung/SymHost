import AppIntents
import Foundation
import SwiftUI
import WidgetKit

// MARK: - Native Calm UI 2027 暖纸白 / 深炭墨与深邃宝石无边染色主题（零左侧彩条、零彩色外描边）

enum JewelRole: Equatable {
    case running   // 宝石钴蓝：正在运行
    case unread    // 熔金琥珀：未读新回复待阅
    case review    // 皇家靛紫：横屏/短视频成片待审
    case alert     // 高饱和朱红：主机离线或异常预警
    case calm      // 深岩钛灰：日常静默待命
}

struct CalmWidgetTheme {
    let dark: Bool

    init(_ scheme: ColorScheme) {
        self.dark = (scheme == .dark)
    }

    var canvas: Color {
        dark ? Color(red: 0.055, green: 0.055, blue: 0.063) // #0E0E10 深炭墨
             : Color(red: 0.961, green: 0.961, blue: 0.949) // #F5F5F2 暖纸白
    }

    var matteCard: Color {
        dark ? Color(red: 0.098, green: 0.098, blue: 0.116) // #19191E
             : Color.white.opacity(0.86)
    }

    var ink: Color {
        dark ? Color(red: 0.957, green: 0.957, blue: 0.965) // #F4F4F6
             : Color(red: 0.071, green: 0.071, blue: 0.078) // #121214
    }

    var sub: Color {
        dark ? Color(red: 0.565, green: 0.565, blue: 0.596) // #909098
             : Color(red: 0.408, green: 0.408, blue: 0.435) // #68686F
    }

    var track: Color {
        dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
    }

    var softFill: Color {
        dark ? Color.white.opacity(0.095) : Color.black.opacity(0.058)
    }

    var primaryPillFill: Color {
        dark ? Color(white: 0.94) : Color(red: 0.09, green: 0.09, blue: 0.11)
    }

    var primaryPillInk: Color {
        dark ? Color.black : Color.white
    }

    func base(_ role: JewelRole) -> Color {
        switch role {
        case .running:
            return dark ? Color(red: 0.102, green: 0.482, blue: 1.000) : Color(red: 0.000, green: 0.298, blue: 0.769)
        case .unread:
            return dark ? Color(red: 1.000, green: 0.584, blue: 0.000) : Color(red: 0.761, green: 0.341, blue: 0.000)
        case .review:
            return dark ? Color(red: 0.557, green: 0.322, blue: 1.000) : Color(red: 0.325, green: 0.141, blue: 0.780)
        case .alert:
            return dark ? Color(red: 1.000, green: 0.231, blue: 0.188) : Color(red: 0.851, green: 0.118, blue: 0.094)
        case .calm:
            return dark ? Color(red: 0.549, green: 0.565, blue: 0.608) : Color(red: 0.329, green: 0.341, blue: 0.376)
        }
    }

    func accentInk(_ role: JewelRole) -> Color {
        switch role {
        case .running:
            return dark ? Color(red: 0.455, green: 0.722, blue: 1.000) : Color(red: 0.000, green: 0.247, blue: 0.651)
        case .unread:
            return dark ? Color(red: 1.000, green: 0.710, blue: 0.265) : Color(red: 0.612, green: 0.267, blue: 0.000)
        case .review:
            return dark ? Color(red: 0.733, green: 0.596, blue: 1.000) : Color(red: 0.263, green: 0.098, blue: 0.659)
        case .alert:
            return dark ? Color(red: 1.000, green: 0.420, blue: 0.388) : Color(red: 0.722, green: 0.086, blue: 0.071)
        case .calm:
            return sub
        }
    }

    /// 核心焦点整卡无边通透染色（浅 13.5% / 深 20.5%）
    func heroCardFill(_ role: JewelRole) -> Color {
        role == .calm ? matteCard : base(role).opacity(dark ? 0.205 : 0.135)
    }

    /// 次级活跃卡无边通透染色（浅 7.0% / 深 10.5%）
    func secondaryCardFill(_ role: JewelRole) -> Color {
        role == .calm ? matteCard : base(role).opacity(dark ? 0.105 : 0.070)
    }

    /// 卡内语义胶囊底色（浅 16% / 深 25%）
    func pillFill(_ role: JewelRole) -> Color {
        role == .calm ? softFill : base(role).opacity(dark ? 0.25 : 0.16)
    }

    /// 配额余量语义角色：充足为钴蓝/主墨，低于 25% 转琥珀提醒，低于 10% 转朱红预警
    func quotaRole(remainingPct: Double) -> JewelRole {
        if remainingPct < 10 { return .alert }
        if remainingPct < 25 { return .unread }
        return .running
    }
}

private struct AdaptiveCanvasBg: View {
    @Environment(\.colorScheme) private var scheme
    var ambientRole: JewelRole = .calm

    var body: some View {
        let t = CalmWidgetTheme(scheme)
        ZStack {
            t.canvas
            if ambientRole != .calm {
                t.base(ambientRole).opacity(t.dark ? 0.185 : 0.125)
                LinearGradient(
                    colors: [
                        Color.white.opacity(t.dark ? 0.055 : 0.38),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .center
                )
            }
        }
    }
}

// MARK: - 时间线数据入口（融合共享快照与原位交互状态）

struct TownEntry: TimelineEntry {
    var date: Date
    var snap: TownSnapshot
    var ui: TownWidgetUIState
}

struct TownProvider: TimelineProvider {
    func placeholder(in context: Context) -> TownEntry {
        TownEntry(date: Date(), snap: .placeholder, ui: TownWidgetUIState())
    }

    func getSnapshot(in context: Context, completion: @escaping (TownEntry) -> Void) {
        let ui = TownWidgetUIState.load()
        let raw = TownSnapshot.load() ?? .placeholder
        completion(TownEntry(date: Date(), snap: raw.applying(uiState: ui), ui: ui))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TownEntry>) -> Void) {
        Task {
            let ui = TownWidgetUIState.load()
            // 若用户刚刚在 2 秒内点击了原位 Tab 切换或「已阅」，直接使用本地快照毫秒级渲染，避免网络等待拖慢交互手感
            let recentLocalTap = ui.optimisticReadAt.values.contains { Date().timeIntervalSince1970 - $0 < 2.2 }
            let raw: TownSnapshot
            if recentLocalTap, let cached = TownSnapshot.load() {
                raw = cached
            } else {
                raw = await TownShared.fetchFreshSnapshot() ?? TownSnapshot.load() ?? .empty
            }
            let effective = raw.applying(uiState: ui)
            let entry = TownEntry(date: Date(), snap: effective, ui: ui)
            let refreshInterval: TimeInterval = effective.runningCount > 0 ? 3 * 60 : 8 * 60
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(refreshInterval))))
        }
    }
}

private extension TownSnapshot {
    var runningConvs: [ConvItem] { conversations.filter(\.running) }
    var unreadConvs: [ConvItem] { conversations.filter { !$0.running && $0.answered } }
    var focusCandidates: [ConvItem] {
        let active = runningConvs + unreadConvs
        return active.isEmpty ? Array(conversations.prefix(1)) : active
    }
    var runningConv: ConvItem? { runningConvs.first }
    var unreadConv: ConvItem? { unreadConvs.first }
    var effectiveUnread: Int { max(unreadCount, unreadConvs.count) }
    var effectiveHosts: [HostItem] { hosts.isEmpty ? TownSnapshot.empty.hosts : hosts }
    var effectiveReviewTotal: Int { max(toReviewCount, ffPendingCount + svPendingCount) }
    var primaryFFReview: FFItem? { ffItems.first }

    var reviewDeepLinkURL: URL {
        if let ff = primaryFFReview, !ff.shareToken.isEmpty {
            return URL(string: "aitown://review/\(ff.shareToken)")!
        }
        return URL(string: "aitown://studio")!
    }

    func smallAmbientRole() -> JewelRole {
        if topIsProblem && runningCount == 0 && effectiveUnread == 0 { return .alert }
        if runningConv != nil { return .running }
        if unreadConv != nil { return .unread }
        if effectiveReviewTotal > 0 || ffUploadingCount > 0 { return .review }
        return .calm
    }
}

// MARK: - 1. 桌面小号：整卡自适应宝石状态场 + 多任务原位轮换 + 空闲双池配额表盘

struct TownSmallView: View {
    @Environment(\.colorScheme) private var scheme
    var snap: TownSnapshot
    var ui: TownWidgetUIState

    private var activeFocusPool: [TownSnapshot.ConvItem] {
        snap.runningConvs + snap.unreadConvs
    }

    private var currentFocusConv: TownSnapshot.ConvItem? {
        guard !activeFocusPool.isEmpty else { return nil }
        let idx = abs(ui.smallFocusOffset) % activeFocusPool.count
        return activeFocusPool[idx]
    }

    private var currentFocusIndexText: String? {
        guard activeFocusPool.count > 1 else { return nil }
        let idx = (abs(ui.smallFocusOffset) % activeFocusPool.count) + 1
        return "\(idx)/\(activeFocusPool.count)"
    }

    private var destURL: URL {
        if let c = currentFocusConv {
            return URL(string: "aitown://agy/c/\(c.id)")!
        }
        if snap.effectiveReviewTotal > 0 || snap.ffUploadingCount > 0 {
            return snap.reviewDeepLinkURL
        }
        if snap.effectiveFiveRemaining != nil {
            return URL(string: "aitown://dispatch")!
        }
        if let latest = snap.conversations.first {
            return URL(string: "aitown://agy/c/\(latest.id)")!
        }
        return URL(string: "aitown://agy")!
    }

    var body: some View {
        let t = CalmWidgetTheme(scheme)
        let role = currentFocusConv.map { $0.running ? JewelRole.running : JewelRole.unread } ?? snap.smallAmbientRole()

        VStack(alignment: .leading, spacing: 6) {
            // 顶栏：宝石语义铭牌 + 多任务轮换按钮 + 桌面一键刷新
            HStack(spacing: 4) {
                Circle()
                    .fill(role == .calm ? t.ink.opacity(0.65) : t.base(role))
                    .frame(width: 5.5, height: 5.5)
                Text(headerTitle(for: role))
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(role == .calm ? t.sub : t.accentInk(role))
                    .lineLimit(1)

                Spacer(minLength: 2)

                if let cycleText = currentFocusIndexText {
                    Button(intent: CycleSmallFocusIntent()) {
                        HStack(spacing: 1.5) {
                            Text(cycleText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7.5, weight: .bold))
                        }
                        .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.accentInk(role))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2.5)
                        .background(t.pillFill(role), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button(intent: RefreshTownWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(role == .calm ? t.sub : t.accentInk(role))
                        .frame(width: 21, height: 21)
                        .background(t.softFill, in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 中段四级智能状态场
            if let conv = currentFocusConv {
                if conv.running {
                    Spacer(minLength: 0)
                    if conv.stepTotal > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("\(conv.stepDone)/\(conv.stepTotal)")
                                .font(.system(size: 23, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(t.ink)
                                .contentTransition(.numericText())
                            Text(conv.stageTag.isEmpty ? "步骤推进中" : conv.stageTag)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(t.accentInk(.running))
                                .lineLimit(1)
                        }
                    }
                    Text(conv.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(t.ink)
                        .lineLimit(1)
                    Text(conv.focus.isEmpty ? "正在执行推理与工具调用…" : conv.focus)
                        .font(.system(size: 10.5))
                        .foregroundStyle(t.sub)
                        .lineLimit(conv.stepTotal > 0 ? 1 : 2)
                    Spacer(minLength: 0)

                    SegmentedStepTrack(
                        done: conv.stepDone,
                        total: conv.stepTotal,
                        continuousProgress: conv.stepTotal > 0 ? nil : 0.25,
                        activeFill: t.base(.running),
                        currentGlow: t.accentInk(.running),
                        trackFill: t.track,
                        isRunning: true,
                        height: 4.5
                    )
                } else {
                    // 未读新回复：熔金琥珀场 + 真实结论摘要 + 原位「已阅」按钮
                    Spacer(minLength: 0)
                    Text(conv.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(t.ink)
                        .lineLimit(1)
                    Text(conv.resultSummary.isEmpty ? conv.focus : conv.resultSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(t.ink.opacity(0.84))
                        .lineLimit(3)
                    Spacer(minLength: 0)

                    HStack(spacing: 4) {
                        Text("\(snap.machinesOnline)/\(max(snap.machinesTotal, 1)) 主机")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(t.sub)
                        Spacer(minLength: 2)
                        Button(intent: MarkConvReadIntent(convID: conv.id)) {
                            HStack(spacing: 2.5) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("已阅")
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(t.accentInk(.unread))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(t.pillFill(.unread), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if snap.effectiveReviewTotal > 0 || snap.ffUploadingCount > 0 {
                // 成片待审：皇家靛紫场 + 视频审片直达
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(max(snap.effectiveReviewTotal, snap.ffUploadingCount))")
                        .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.ink)
                        .contentTransition(.numericText())
                    Text(snap.ffUploadingCount > 0 && snap.effectiveReviewTotal == 0 ? "部上传中" : "部成片待审")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(t.accentInk(.review))
                }
                if let ff = snap.primaryFFReview {
                    HStack(spacing: 4) {
                        Text(ff.versionLabel)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(t.accentInk(.review))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(t.pillFill(.review), in: Capsule())
                        Text(ff.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(t.ink)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            } else if let fiveRem = snap.effectiveFiveRemaining {
                // 日常静默态：自动切换为订阅配额看板微仪表，告别空白留白
                let qRole = t.quotaRole(remainingPct: fiveRem)
                let weekRem = snap.effectiveWeeklyRemaining ?? fiveRem
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Int(fiveRem.rounded()))%")
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.ink)
                        .contentTransition(.numericText())
                    Text("5h 余量")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(t.sub)
                }
                SegmentedStepTrack(
                    done: 0,
                    total: 0,
                    continuousProgress: fiveRem / 100.0,
                    activeFill: t.base(qRole),
                    currentGlow: t.accentInk(qRole),
                    trackFill: t.track,
                    isRunning: false,
                    height: 5
                )
                HStack(spacing: 4) {
                    Text("周余 \(Int(weekRem.rounded()))%")
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.ink.opacity(0.85))
                    if !snap.fiveResetCountdownText.isEmpty {
                        Text("·")
                            .foregroundStyle(t.sub)
                        Text(snap.fiveResetCountdownText)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(t.sub)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Text(snap.todayTokensText == "0" ? "系统就绪" : snap.todayTokensText)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(t.ink)
                    .lineLimit(1)
                Text(snap.conversations.first?.title ?? "点击开启新对话")
                    .font(.system(size: 11))
                    .foregroundStyle(t.sub)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }

            // 底栏遥测（未读态已在上方集成已阅栏，不重复堆叠）
            if currentFocusConv == nil || currentFocusConv?.running == true {
                HStack(spacing: 4) {
                    if snap.topIsProblem && !snap.topIssue.isEmpty {
                        Circle().fill(t.base(.alert)).frame(width: 5, height: 5)
                        Text(snap.topIssue)
                            .foregroundStyle(t.accentInk(.alert))
                    } else if let fiveRem = snap.effectiveFiveRemaining, currentFocusConv != nil {
                        Text("5h \(Int(fiveRem.rounded()))%")
                        if let wRem = snap.effectiveWeeklyRemaining {
                            Text("· 周 \(Int(wRem.rounded()))%")
                        }
                    } else {
                        Text("\(snap.machinesOnline)/\(max(snap.machinesTotal, 1)) 在线")
                        if snap.todayTokensText != "0" && snap.todayTokensText != "—" {
                            Text("· \(snap.todayTokensText)")
                        }
                    }
                }
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(t.sub)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(destURL)
    }

    private func headerTitle(for role: JewelRole) -> String {
        if let conv = currentFocusConv {
            if conv.running {
                return snap.runningCount > 1 ? "\(snap.runningCount) 项在跑" : (conv.waitingConfirm ? "等你确认" : "正在运行")
            }
            return snap.effectiveUnread > 1 ? "\(snap.effectiveUnread) 条新回复" : "新回复"
        }
        if role == .review { return "审片工作台" }
        if role == .alert { return "系统提醒" }
        return snap.effectiveFiveRemaining != nil ? snap.planLabel : "AI 小镇"
    }
}

struct TownSmallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.small", provider: TownProvider()) { e in
            let role = (e.snap.runningConvs + e.snap.unreadConvs).first.map {
                $0.running ? JewelRole.running : JewelRole.unread
            } ?? e.snap.smallAmbientRole()
            TownSmallView(snap: e.snap, ui: e.ui)
                .padding(13)
                .containerBackground(for: .widget) {
                    AdaptiveCanvasBg(ambientRole: role)
                }
        }
        .contentMarginsDisabled()
        .configurationDisplayName("反重力速览")
        .description("自适应宝石状态场：优先追踪运行中步骤与未读新回复（支持原位轮换与一键已阅），空闲时展示订阅配额余量。")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 2. 桌面中号：左遥测算力舱 + 右原位零启动双页签（「对话」/「配额·审片」）

struct TownMediumView: View {
    @Environment(\.colorScheme) private var scheme
    var snap: TownSnapshot
    var ui: TownWidgetUIState

    private var leftRole: JewelRole {
        if snap.topIsProblem { return .alert }
        if snap.runningCount > 0 { return .running }
        if snap.effectiveUnread > 0 { return .unread }
        if snap.effectiveReviewTotal > 0 { return .review }
        return .calm
    }

    var body: some View {
        let t = CalmWidgetTheme(scheme)
        let tab = ui.mediumTab

        HStack(spacing: 9) {
            // 左舱：焦点数字锚点 + 右上圆钮直刷 + 四机负载微矩阵
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 4) {
                    Link(destination: URL(string: snap.runningCount > 0 || snap.effectiveUnread > 0 ? "aitown://agy" : "aitown://dispatch")!) {
                        VStack(alignment: .leading, spacing: 1) {
                            if snap.runningCount > 0 {
                                Text("正在运行")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(t.accentInk(.running))
                                HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                                    Text("\(snap.runningCount)")
                                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(t.ink)
                                        .contentTransition(.numericText())
                                    Text("项")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(t.sub)
                                }
                            } else if snap.effectiveUnread > 0 {
                                Text("新回复")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(t.accentInk(.unread))
                                HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                                    Text("\(snap.effectiveUnread)")
                                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(t.ink)
                                        .contentTransition(.numericText())
                                    Text("条")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(t.sub)
                                }
                            } else if let fiveRem = snap.effectiveFiveRemaining {
                                Text("5h 余量")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(t.sub)
                                Text("\(Int(fiveRem.rounded()))%")
                                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(t.ink)
                                    .contentTransition(.numericText())
                            } else {
                                Text("今日吞吐")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(t.sub)
                                Text(snap.todayTokensText == "0" ? "就绪" : snap.todayTokensText)
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(t.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                    }

                    Spacer(minLength: 2)

                    Button(intent: RefreshTownWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(leftRole == .calm ? t.sub : t.accentInk(leftRole))
                            .frame(width: 22, height: 22)
                            .background(t.softFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                // 四台主力机在线与负载微轨
                Link(destination: URL(string: "aitown://town")!) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(snap.effectiveHosts.prefix(4)) { h in
                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(!h.online ? t.sub.opacity(0.32) : (h.busy ? t.base(.running) : t.ink.opacity(0.78)))
                                        .frame(width: 4.5, height: 4.5)
                                    Text(h.name)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(t.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(compactHostMetric(h))
                                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                                        .foregroundStyle(h.busy ? t.accentInk(.running) : t.sub)
                                        .lineLimit(1)
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(t.track)
                                        if h.online && h.loadPct > 0 {
                                            Capsule()
                                                .fill(h.loadPct >= 80 ? t.base(.unread) : (h.busy ? t.base(.running) : t.ink.opacity(0.45)))
                                                .frame(width: max(3, g.size.width * CGFloat(h.loadPct) / 100.0))
                                        }
                                    }
                                }
                                .frame(height: 2)
                            }
                        }
                    }
                }
            }
            .padding(9.5)
            .frame(width: 108)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(t.secondaryCardFill(leftRole), in: RoundedRectangle(cornerRadius: 14.5, style: .continuous))

            // 右栏：原位零启动 Tab 切换（0 对话 · 1 配额与审片）
            VStack(alignment: .leading, spacing: 5.5) {
                HStack(spacing: 5) {
                    HStack(spacing: 3) {
                        Button(intent: SwitchWidgetTabIntent(family: "medium", tab: 0)) {
                            Text("对话")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(tab == 0 ? t.primaryPillInk : t.sub)
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 2.5)
                                .background(tab == 0 ? t.primaryPillFill : t.softFill, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button(intent: SwitchWidgetTabIntent(family: "medium", tab: 1)) {
                            HStack(spacing: 3) {
                                Text("配额·审片")
                                if snap.effectiveReviewTotal > 0 {
                                    Text("\(snap.effectiveReviewTotal)")
                                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(tab == 1 ? t.primaryPillInk : t.accentInk(.review))
                                }
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(tab == 1 ? t.primaryPillInk : t.sub)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 2.5)
                            .background(tab == 1 ? t.primaryPillFill : (snap.effectiveReviewTotal > 0 ? t.pillFill(.review) : t.softFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 2)

                    Link(destination: URL(string: "aitown://agy/new")!) {
                        HStack(spacing: 2) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .bold))
                            Text("新对话")
                        }
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(t.ink)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(t.softFill, in: Capsule())
                    }
                }

                if tab == 1 {
                    mediumQuotaAndReviewPane(theme: t)
                } else if snap.conversations.isEmpty {
                    Spacer(minLength: 0)
                    Text("主机在线待命，点击右上角开启新对话")
                        .font(.caption)
                        .foregroundStyle(t.sub)
                    Spacer(minLength: 0)
                } else {
                    ForEach(Array(snap.conversations.prefix(2).enumerated()), id: \.element.id) { idx, c in
                        mediumConvRow(c, rank: idx, theme: t)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .widgetURL(URL(string: "aitown://agy")!)
    }

    @ViewBuilder
    private func mediumConvRow(_ c: TownSnapshot.ConvItem, rank: Int, theme t: CalmWidgetTheme) -> some View {
        let role: JewelRole = c.running ? .running : (c.answered ? .unread : .calm)
        let cardFill = rank == 0 ? t.heroCardFill(role) : t.secondaryCardFill(role)

        HStack(spacing: 6) {
            Link(destination: URL(string: "aitown://agy/c/\(c.id)")!) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4.5) {
                        if role != .calm {
                            Circle()
                                .fill(t.base(role))
                                .frame(width: 5.5, height: 5.5)
                        }
                        Text(c.title)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(t.ink)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if c.running && c.stepTotal > 0 {
                            Text("\(c.stepDone)/\(c.stepTotal)")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(t.accentInk(.running))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(t.pillFill(.running), in: Capsule())
                        } else if c.running && !c.stageTag.isEmpty {
                            Text(c.stageTag)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(t.accentInk(.running))
                        } else if !c.answered && !c.timeNote.isEmpty {
                            Text(c.timeNote)
                                .font(.system(size: 9))
                                .foregroundStyle(t.sub)
                        }
                    }

                    Text(c.running ? (c.focus.isEmpty ? "正在执行…" : c.focus) : (c.resultSummary.isEmpty ? c.focus : c.resultSummary))
                        .font(.system(size: 10))
                        .foregroundStyle(role == .calm ? t.sub : t.ink.opacity(0.78))
                        .lineLimit(1)

                    if c.running && c.stepTotal > 0 {
                        SegmentedStepTrack(
                            done: c.stepDone,
                            total: c.stepTotal,
                            activeFill: t.base(.running),
                            currentGlow: t.accentInk(.running),
                            trackFill: t.track,
                            isRunning: true,
                            height: 3.5
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if c.answered && !c.running {
                Button(intent: MarkConvReadIntent(convID: c.id)) {
                    Text("已阅")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(t.accentInk(.unread))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 4.5)
                        .background(t.pillFill(.unread), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
    }

    @ViewBuilder
    private func mediumQuotaAndReviewPane(theme t: CalmWidgetTheme) -> some View {
        let fiveRem = snap.effectiveFiveRemaining ?? 100
        let weekRem = snap.effectiveWeeklyRemaining ?? 100
        let qRole = t.quotaRole(remainingPct: fiveRem)

        VStack(alignment: .leading, spacing: 5.5) {
            // 上卡：官方双池配额实时条
            Link(destination: URL(string: "aitown://dispatch")!) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("5h 余 \(Int(fiveRem.rounded()))%")
                            .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(t.ink)
                        Text("· 周余 \(Int(weekRem.rounded()))%")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(t.sub)
                        Spacer(minLength: 2)
                        if !snap.fiveResetCountdownText.isEmpty {
                            Text(snap.fiveResetCountdownText)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(t.accentInk(qRole))
                        }
                    }
                    SegmentedStepTrack(
                        done: 0,
                        total: 0,
                        continuousProgress: fiveRem / 100.0,
                        activeFill: t.base(qRole),
                        currentGlow: t.accentInk(qRole),
                        trackFill: t.track,
                        isRunning: false,
                        height: 4
                    )
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(t.matteCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // 下卡：视频审片直达
            Link(destination: snap.reviewDeepLinkURL) {
                let hasReview = snap.effectiveReviewTotal > 0 || snap.ffUploadingCount > 0
                let rRole: JewelRole = hasReview ? .review : .calm
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(hasReview ? t.base(.review) : t.ink.opacity(0.45))
                            .frame(width: 5.5, height: 5.5)
                        Text(ffHeadlineTitle)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(t.ink)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(ffHeadlineBadge)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(hasReview ? t.accentInk(.review) : t.sub)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(t.pillFill(rRole), in: Capsule())
                    }
                    Text(ffHeadlineSub)
                        .font(.system(size: 10))
                        .foregroundStyle(t.sub)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(t.heroCardFill(rRole), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var ffHeadlineTitle: String {
        if let ff = snap.primaryFFReview {
            return "\(ff.title) · \(ff.versionLabel)"
        }
        return snap.effectiveReviewTotal > 0 ? "审片工作台" : "成片全部定稿"
    }

    private var ffHeadlineBadge: String {
        if snap.ffUploadingCount > 0 { return "上传中" }
        if snap.effectiveReviewTotal > 0 { return "待审 \(snap.effectiveReviewTotal)" }
        if snap.ffOpenCommentsTotal > 0 { return "待改 \(snap.ffOpenCommentsTotal)" }
        return "已清零"
    }

    private var ffHeadlineSub: String {
        if snap.ffUploadingCount > 0 { return "新版本正在后台传输，点击查看审片台" }
        if snap.effectiveReviewTotal > 0 { return "点击直接打开横屏播放器逐帧审阅" }
        if snap.ffOpenCommentsTotal > 0 { return "共 \(snap.ffModifyingCount) 部正片等待剪辑改完回传" }
        return snap.nextTime.isEmpty ? "今日吞吐 \(snap.todayTokensText)" : "下一班 \(snap.nextTime) \(snap.nextName)"
    }

    private func compactHostMetric(_ h: TownSnapshot.HostItem) -> String {
        if !h.online {
            return (h.id == "5090" || h.id == "3090") ? "休眠" : "离线"
        }
        return h.metric
            .replacingOccurrences(of: "CPU ", with: "")
            .replacingOccurrences(of: "GPU ", with: "")
    }
}

struct TownMediumWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.medium", provider: TownProvider()) { e in
            TownMediumView(snap: e.snap, ui: e.ui)
                .padding(13)
                .containerBackground(for: .widget) { AdaptiveCanvasBg() }
        }
        .contentMarginsDisabled()
        .configurationDisplayName("工作台双栏实况")
        .description("左看焦点计数与主机算力状态；右支持桌面原位切换「对话」（含一键已阅）与「配额·审片」。")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 3. 桌面大号：全屋总控驾驶舱（双池配额 + 横屏审片 + 核心对话 + 多机硬件矩阵）

struct TownLargeView: View {
    @Environment(\.colorScheme) private var scheme
    var snap: TownSnapshot
    var ui: TownWidgetUIState

    private var headlineSubtitle: String {
        var parts: [String] = []
        if snap.runningCount > 0 { parts.append("\(snap.runningCount) 项在跑") }
        if snap.effectiveUnread > 0 { parts.append("\(snap.effectiveUnread) 条新回复") }
        if snap.todayTokensText != "0" && snap.todayTokensText != "—" {
            let bill = snap.todayCostText.isEmpty ? "" : " (\(snap.todayCostText))"
            parts.append("今日 \(snap.todayTokensText)\(bill)")
        }
        return parts.isEmpty ? "主机算力在线就绪" : parts.prefix(3).joined(separator: " · ")
    }

    var body: some View {
        let t = CalmWidgetTheme(scheme)

        VStack(alignment: .leading, spacing: 8) {
            // 1. 顶栏总控头（34pt）
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("AI 小镇总控")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(t.ink)
                    Text(headlineSubtitle)
                        .font(.system(size: 10.2, weight: .medium).monospacedDigit())
                        .foregroundStyle(t.sub)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if snap.effectiveUnread > 0 {
                    Button(intent: MarkAllUnreadConvsIntent()) {
                        Text("全已阅")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(t.accentInk(.unread))
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 5.5)
                            .background(t.pillFill(.unread), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button(intent: RefreshTownWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(t.ink)
                        .frame(width: 27, height: 27)
                        .background(t.softFill, in: Circle())
                }
                .buttonStyle(.plain)

                Link(destination: URL(string: "aitown://agy/new")!) {
                    HStack(spacing: 2.5) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                        Text("新对话")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(t.primaryPillInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(t.primaryPillFill, in: Capsule())
                }
            }

            // 2. 双拼核心业务舱：左 订阅配额看板 · 右 视频审片直达（60pt）
            HStack(spacing: 7) {
                largeQuotaPod(theme: t)
                largeReviewPod(theme: t)
            }

            // 3. 中段核心会话区（2 张高密度无边宝石卡）
            if snap.conversations.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("当前无活跃会话")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(t.ink)
                    Text("点击右上角「+ 新对话」直接向工作站发起任务")
                        .font(.caption)
                        .foregroundStyle(t.sub)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(t.matteCard, in: RoundedRectangle(cornerRadius: 13.5, style: .continuous))
            } else {
                ForEach(Array(snap.conversations.prefix(2).enumerated()), id: \.element.id) { idx, c in
                    largeConvCard(c, rank: idx, theme: t)
                }
            }

            Spacer(minLength: 0)

            // 4. 底栏：四台主力主机硬件级负载矩阵（每格独立深链 aitown://machine/<id>）
            HStack(spacing: 6) {
                ForEach(snap.effectiveHosts.prefix(4)) { h in
                    Link(destination: URL(string: "aitown://machine/\(h.id)")!) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(!h.online ? t.sub.opacity(0.32) : (h.busy ? t.base(.running) : t.ink.opacity(0.75)))
                                    .frame(width: 5, height: 5)
                                Text(h.id == "m6" ? "M6" : h.name)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(t.ink)
                                    .lineLimit(1)
                            }
                            Text(h.online ? h.metric : ((h.id == "5090" || h.id == "3090") ? "休眠" : "离线"))
                                .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                                .foregroundStyle(h.busy ? t.accentInk(.running) : t.sub)
                                .lineLimit(1)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(t.track)
                                    if h.online && h.loadPct > 0 {
                                        Capsule()
                                            .fill(h.loadPct >= 80 ? t.base(.unread) : (h.busy ? t.base(.running) : t.ink.opacity(0.5)))
                                            .frame(width: max(3.5, g.size.width * CGFloat(h.loadPct) / 100.0))
                                    }
                                }
                            }
                            .frame(height: 3)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(t.matteCard, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
        }
        .widgetURL(URL(string: "aitown://agy")!)
    }

    @ViewBuilder
    private func largeQuotaPod(theme t: CalmWidgetTheme) -> some View {
        let fiveRem = snap.effectiveFiveRemaining ?? 100
        let weekRem = snap.effectiveWeeklyRemaining ?? 100
        let qRole = t.quotaRole(remainingPct: fiveRem)

        Link(destination: URL(string: "aitown://dispatch")!) {
            VStack(alignment: .leading, spacing: 4.5) {
                HStack(spacing: 4) {
                    Text(snap.planLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(t.sub)
                    Spacer(minLength: 2)
                    Text(snap.fiveResetCountdownText.isEmpty ? "实时同源" : snap.fiveResetCountdownText)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(qRole == .running ? t.sub : t.accentInk(qRole))
                        .lineLimit(1)
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("5h \(Int(fiveRem.rounded()))%")
                        .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.ink)
                        .contentTransition(.numericText())
                    Text("周 \(Int(weekRem.rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.sub)
                }

                SegmentedStepTrack(
                    done: 0,
                    total: 0,
                    continuousProgress: fiveRem / 100.0,
                    activeFill: t.base(qRole),
                    currentGlow: t.accentInk(qRole),
                    trackFill: t.track,
                    isRunning: false,
                    height: 4
                )
            }
            .padding(.horizontal, 9.5)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(qRole == .running ? t.matteCard : t.secondaryCardFill(qRole), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    @ViewBuilder
    private func largeReviewPod(theme t: CalmWidgetTheme) -> some View {
        let hasReview = snap.effectiveReviewTotal > 0 || snap.ffUploadingCount > 0
        let role: JewelRole = hasReview ? .review : .calm

        Link(destination: snap.reviewDeepLinkURL) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(hasReview ? t.base(.review) : t.ink.opacity(0.45))
                        .frame(width: 5.5, height: 5.5)
                    Text("视频审片直达")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(hasReview ? t.accentInk(.review) : t.sub)
                    Spacer(minLength: 2)
                    if snap.ffUploadingCount > 0 {
                        Text("上传中")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(t.accentInk(.review))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(t.pillFill(.review), in: Capsule())
                    } else if snap.effectiveReviewTotal > 0 {
                        Text("待审 \(snap.effectiveReviewTotal)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(t.accentInk(.review))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(t.pillFill(.review), in: Capsule())
                    } else if snap.ffOpenCommentsTotal > 0 {
                        Text("\(snap.ffOpenCommentsTotal) 待改")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(t.sub)
                    }
                }

                if let ff = snap.primaryFFReview {
                    Text("\(ff.versionLabel) · \(ff.title)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(t.ink)
                        .lineLimit(1)
                    Text(hasReview ? "点击直进横屏审片播放器" : (ff.openCommentCount > 0 ? "已提 \(ff.openCommentCount) 条时间码批注" : "已定稿通过"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(t.sub)
                        .lineLimit(1)
                } else {
                    Text(snap.effectiveReviewTotal > 0 ? "\(snap.effectiveReviewTotal) 条成片等你审阅" : "成片全部定稿")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(t.ink)
                        .lineLimit(1)
                    Text(snap.nextTime.isEmpty ? "视频审片队列已清空" : "下班 \(snap.nextTime) \(snap.nextName)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(t.sub)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9.5)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(t.heroCardFill(role), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    @ViewBuilder
    private func largeConvCard(_ c: TownSnapshot.ConvItem, rank: Int, theme t: CalmWidgetTheme) -> some View {
        let role: JewelRole = c.running ? .running : (c.answered ? .unread : .calm)
        let fill = rank == 0 ? t.heroCardFill(role) : t.secondaryCardFill(role)

        HStack(spacing: 8) {
            Link(destination: URL(string: "aitown://agy/c/\(c.id)")!) {
                VStack(alignment: .leading, spacing: 4.5) {
                    HStack(spacing: 5.5) {
                        if role != .calm {
                            Circle()
                                .fill(t.base(role))
                                .frame(width: 6, height: 6)
                        }
                        Text(c.title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(t.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if c.running {
                            HStack(spacing: 4) {
                                if !c.stageTag.isEmpty {
                                    Text(c.stageTag)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(t.accentInk(.running))
                                }
                                if c.stepTotal > 0 {
                                    Text("步骤 \(c.stepDone)/\(c.stepTotal)")
                                        .font(.system(size: 9.8, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(t.accentInk(.running))
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 1.5)
                                        .background(t.pillFill(.running), in: Capsule())
                                }
                            }
                        } else if c.answered {
                            Text("新回复")
                                .font(.system(size: 9.8, weight: .bold))
                                .foregroundStyle(t.accentInk(.unread))
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 1.5)
                                .background(t.pillFill(.unread), in: Capsule())
                        } else {
                            Text(c.timeNote)
                                .font(.system(size: 10))
                                .foregroundStyle(t.sub)
                        }
                    }

                    Text(c.running ? (c.focus.isEmpty ? "正在后台推进任务…" : c.focus) : (c.resultSummary.isEmpty ? c.focus : c.resultSummary))
                        .font(.system(size: 11.2))
                        .foregroundStyle(role == .calm ? t.sub : t.ink.opacity(0.84))
                        .lineLimit(c.running && c.stepTotal > 0 ? 1 : 2)

                    if c.running && c.stepTotal > 0 {
                        SegmentedStepTrack(
                            done: c.stepDone,
                            total: c.stepTotal,
                            activeFill: t.base(.running),
                            currentGlow: t.accentInk(.running),
                            trackFill: t.track,
                            isRunning: true,
                            height: 4.5
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if c.answered && !c.running {
                Button(intent: MarkConvReadIntent(convID: c.id)) {
                    VStack(spacing: 2) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                        Text("已阅")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(t.accentInk(.unread))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(t.pillFill(.unread), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(9.5)
        .background(fill, in: RoundedRectangle(cornerRadius: 13.5, style: .continuous))
    }
}

struct TownLargeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.large", provider: TownProvider()) { e in
            TownLargeView(snap: e.snap, ui: e.ui)
                .padding(14)
                .containerBackground(for: .widget) { AdaptiveCanvasBg() }
        }
        .contentMarginsDisabled()
        .configurationDisplayName("总控驾驶舱")
        .description("一屏总览订阅配额看板、视频审片直达、实时对话（支持一键已阅）与主机算力状态。")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: - 4. 专属小组件：订阅配额看板与视频审片直达（支持小号 / 中号）

struct QuotaReviewWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    var snap: TownSnapshot

    var body: some View {
        let t = CalmWidgetTheme(scheme)
        if family == .systemSmall {
            smallQuotaDial(theme: t)
        } else {
            mediumQuotaReviewConsole(theme: t)
        }
    }

    @ViewBuilder
    private func smallQuotaDial(theme t: CalmWidgetTheme) -> some View {
        let fiveRem = snap.effectiveFiveRemaining ?? 100
        let weekRem = snap.effectiveWeeklyRemaining ?? 100
        let rescueRem = snap.quotaRescueRemaining ?? 100
        let qRole = t.quotaRole(remainingPct: fiveRem)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(snap.planLabel)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(t.accentInk(qRole))
                Spacer(minLength: 2)
                Button(intent: RefreshTownWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(t.sub)
                        .frame(width: 20, height: 20)
                        .background(t.softFill, in: Circle())
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Int(fiveRem.rounded()))%")
                        .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.ink)
                        .contentTransition(.numericText())
                    Text("5h 余量")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(t.sub)
                }
                SegmentedStepTrack(
                    done: 0,
                    total: 0,
                    continuousProgress: fiveRem / 100.0,
                    activeFill: t.base(qRole),
                    currentGlow: t.accentInk(qRole),
                    trackFill: t.track,
                    isRunning: false,
                    height: 5
                )
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack {
                    Text("本周余量")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(t.sub)
                    Spacer()
                    Text("\(Int(weekRem.rounded()))%")
                        .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(t.ink)
                }
                SegmentedStepTrack(
                    done: 0,
                    total: 0,
                    continuousProgress: weekRem / 100.0,
                    activeFill: t.ink.opacity(0.62),
                    currentGlow: t.ink,
                    trackFill: t.track,
                    isRunning: false,
                    height: 3.5
                )
            }

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Text(snap.fiveResetCountdownText.isEmpty ? "救急 \(Int(rescueRem.rounded()))%" : snap.fiveResetCountdownText)
                if !snap.todayCostText.isEmpty {
                    Text("· \(snap.todayCostText)")
                }
            }
            .font(.system(size: 9.2, weight: .medium, design: .monospaced))
            .foregroundStyle(t.sub)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "aitown://dispatch")!)
    }

    @ViewBuilder
    private func mediumQuotaReviewConsole(theme t: CalmWidgetTheme) -> some View {
        let fiveRem = snap.effectiveFiveRemaining ?? 100
        let weekRem = snap.effectiveWeeklyRemaining ?? 100
        let qRole = t.quotaRole(remainingPct: fiveRem)

        HStack(spacing: 9) {
            // 左半舱：订阅配额余量 + 今日吞吐账单
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(snap.planLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(t.accentInk(qRole))
                    Spacer()
                    Button(intent: RefreshTownWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(t.sub)
                            .frame(width: 20, height: 20)
                            .background(t.softFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Link(destination: URL(string: "aitown://dispatch")!) {
                    VStack(alignment: .leading, spacing: 4.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(Int(fiveRem.rounded()))%")
                                .font(.system(size: 23, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(t.ink)
                            Text("5h")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(t.sub)
                        }
                        SegmentedStepTrack(
                            done: 0,
                            total: 0,
                            continuousProgress: fiveRem / 100.0,
                            activeFill: t.base(qRole),
                            currentGlow: t.accentInk(qRole),
                            trackFill: t.track,
                            isRunning: false,
                            height: 4
                        )
                        HStack {
                            Text("本周 \(Int(weekRem.rounded()))%")
                                .font(.system(size: 9.8, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(t.ink.opacity(0.85))
                            Spacer(minLength: 2)
                            if !snap.fiveResetCountdownText.isEmpty {
                                Text(snap.fiveResetCountdownText)
                                    .font(.system(size: 8.8))
                                    .foregroundStyle(t.sub)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                Text("今日 \(snap.todayTokensText)\(snap.todayCostText.isEmpty ? "" : " · \(snap.todayCostText)")")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(t.sub)
                    .lineLimit(1)
            }
            .padding(9.5)
            .frame(width: 120)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(qRole == .running ? t.matteCard : t.secondaryCardFill(qRole), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            // 右半舱：视频审片直达（点击任意项目直接进入播放器）
            VStack(alignment: .leading, spacing: 5.5) {
                HStack(spacing: 4) {
                    Text("视频审片直达")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(t.ink)
                    Spacer(minLength: 2)
                    if snap.effectiveReviewTotal > 0 {
                        Text("待审 \(snap.effectiveReviewTotal)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(t.accentInk(.review))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(t.pillFill(.review), in: Capsule())
                    } else if snap.ffOpenCommentsTotal > 0 {
                        Text("待改 \(snap.ffOpenCommentsTotal)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(t.sub)
                    }
                }

                if snap.ffItems.isEmpty {
                    Spacer(minLength: 0)
                    Link(destination: URL(string: "aitown://studio")!) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(snap.effectiveReviewTotal > 0 ? "\(snap.effectiveReviewTotal) 条短视频成片待审" : "当前成片已全部定稿")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(t.ink)
                            Text("点击打开审片工作台查看历史定稿版本")
                                .font(.system(size: 10))
                                .foregroundStyle(t.sub)
                        }
                        .padding(9.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(t.matteCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    Spacer(minLength: 0)
                } else {
                    ForEach(Array(snap.ffItems.prefix(2).enumerated()), id: \.element.id) { idx, item in
                        let isActionable = (item.state == "pending" || item.state == "uploading")
                        let rRole: JewelRole = isActionable ? .review : .calm
                        let fill = idx == 0 ? t.heroCardFill(rRole) : t.secondaryCardFill(rRole)
                        Link(destination: URL(string: "aitown://review/\(item.shareToken)")!) {
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 4.5) {
                                    Text(item.versionLabel)
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .foregroundStyle(isActionable ? t.accentInk(.review) : t.sub)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(t.pillFill(rRole), in: Capsule())
                                    Text(item.title)
                                        .font(.system(size: 11.2, weight: .bold))
                                        .foregroundStyle(t.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                }
                                Text(ffItemStatusText(item))
                                    .font(.system(size: 9.6))
                                    .foregroundStyle(isActionable ? t.accentInk(.review) : t.sub)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .widgetURL(snap.reviewDeepLinkURL)
    }

    private func ffItemStatusText(_ item: TownSnapshot.FFItem) -> String {
        switch item.state {
        case "uploading": return "正在后台上传新版 · 点击进入审片台"
        case "pending": return "待你审阅 · 点击直进横屏播放器"
        case "modifying": return "已提 \(item.openCommentCount) 条批注 · 等剪辑回传新版"
        default: return "已定稿通过 · 点击回看成片"
        }
    }
}

struct QuotaReviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.quota_review", provider: TownProvider()) { e in
            QuotaReviewWidgetView(snap: e.snap)
                .padding(13)
                .containerBackground(for: .widget) { AdaptiveCanvasBg() }
        }
        .contentMarginsDisabled()
        .configurationDisplayName("配额与审片盯盘")
        .description("实时盯盘订阅配额看板 5h/周真实余量，并一键直跳视频审片直达播放器。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - 5. 锁屏精密三件套（任务/步骤表盘 + 5h 官方配额表盘 + 离散刻度实况矩形条）

struct WaitingCircularView: View {
    var snap: TownSnapshot

    var body: some View {
        if let run = snap.runningConv, run.stepTotal > 0 {
            Gauge(value: Double(run.stepDone), in: 0...Double(max(1, run.stepTotal))) {
                Text(snap.runningCount > 1 ? "\(snap.runningCount)在跑" : "步骤")
                    .font(.system(size: 8.5, weight: .semibold))
            } currentValueLabel: {
                Text("\(run.stepDone)/\(run.stepTotal)")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .widgetURL(URL(string: "aitown://agy/c/\(run.id)")!)
        } else {
            let (count, label, isRunning, isHighlight): (Int, String, Bool, Bool) = {
                if snap.runningCount > 0 { return (snap.runningCount, "在跑", true, true) }
                if snap.effectiveUnread > 0 { return (snap.effectiveUnread, "新回复", false, true) }
                if snap.effectiveReviewTotal > 0 { return (snap.effectiveReviewTotal, "待审", false, true) }
                return (snap.waiting, "就绪", false, false)
            }()

            ZStack {
                AccessoryWidgetBackground()
                if isRunning {
                    Circle()
                        .strokeBorder(style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [3, 3.2]))
                } else if isHighlight {
                    Circle()
                        .strokeBorder(lineWidth: 2.2)
                } else {
                    Circle()
                        .strokeBorder(lineWidth: 1.5)
                        .opacity(0.32)
                }
                VStack(spacing: -1.5) {
                    Text("\(count)")
                        .font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    Text(label)
                        .font(.system(size: 8.5, weight: .semibold))
                }
            }
            .widgetAccentable()
            .widgetURL(
                snap.runningCount > 0 || snap.effectiveUnread > 0
                    ? URL(string: "aitown://agy")!
                    : (snap.effectiveReviewTotal > 0 ? snap.reviewDeepLinkURL : URL(string: "aitown://town")!)
            )
        }
    }
}

struct WaitingCircularWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.waiting", provider: TownProvider()) { e in
            WaitingCircularView(snap: e.snap)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("任务与待审表盘")
        .description("运行中显示步骤进度圆环，完成后实时显示未读新回复数或待审成片数。")
        .supportedFamilies([.accessoryCircular])
    }
}

struct QuotaCircularView: View {
    var snap: TownSnapshot

    var body: some View {
        if let fiveRem = snap.effectiveFiveRemaining {
            let clamped = min(max(fiveRem, 0), 100)
            Gauge(value: clamped, in: 0...100) {
                Text("5h")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
            } currentValueLabel: {
                Text("\(Int(clamped.rounded()))%")
                    .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .widgetURL(URL(string: "aitown://dispatch")!)
        } else {
            let total = Double(max(snap.machinesTotal, 1))
            let online = Double(min(max(snap.machinesOnline, 0), Int(total)))
            Gauge(value: online, in: 0...total) {
                Text("主机")
                    .font(.system(size: 8, weight: .semibold))
            } currentValueLabel: {
                Text("\(Int(online))/\(Int(total))")
                    .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .widgetURL(URL(string: "aitown://town")!)
        }
    }
}

struct QuotaCircularWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.quota", provider: TownProvider()) { e in
            QuotaCircularView(snap: e.snap)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("5 小时配额表盘")
        .description("锁屏常驻显示订阅配额看板 5 小时池实时剩余百分比。")
        .supportedFamilies([.accessoryCircular])
    }
}

struct NextRectangularView: View {
    var snap: TownSnapshot

    var body: some View {
        if let run = snap.runningConv {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text(run.title)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if run.stepTotal > 0 {
                        Text("\(run.stepDone)/\(run.stepTotal)")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                    } else if snap.runningCount > 1 {
                        Text("×\(snap.runningCount)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                }
                .widgetAccentable()

                Text(run.stageTag.isEmpty ? (run.focus.isEmpty ? "正在执行任务…" : run.focus) : "\(run.stageTag) · \(run.focus)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if run.stepTotal >= 2 && run.stepTotal <= 10 {
                    HStack(spacing: 2.5) {
                        ForEach(0..<run.stepTotal, id: \.self) { idx in
                            Capsule()
                                .fill(idx < run.stepDone ? Color.primary : Color.primary.opacity(idx == run.stepDone ? 0.45 : 0.18))
                                .frame(maxWidth: .infinity)
                                .frame(height: 3)
                        }
                    }
                    .widgetAccentable()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "aitown://agy/c/\(run.id)")!)
        } else if let unread = snap.unreadConv {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Circle().frame(width: 5.5, height: 5.5)
                    Text("新回复 · \(unread.title)")
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                }
                .widgetAccentable()

                Text(unread.resultSummary.isEmpty ? unread.focus : unread.resultSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "aitown://agy/c/\(unread.id)")!)
        } else if let ff = snap.primaryFFReview, (snap.effectiveReviewTotal > 0 || snap.ffUploadingCount > 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 10.5))
                    Text("\(snap.ffUploadingCount > 0 ? "上传中" : "待审") · \(ff.title)")
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                }
                .widgetAccentable()

                Text("\(ff.versionLabel) · 共 \(max(snap.effectiveReviewTotal, 1)) 部待审阅")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(snap.reviewDeepLinkURL)
        } else if let fiveRem = snap.effectiveFiveRemaining {
            let weekRem = snap.effectiveWeeklyRemaining ?? fiveRem
            VStack(alignment: .leading, spacing: 2) {
                Text("5h 剩 \(Int(fiveRem.rounded()))% · 周剩 \(Int(weekRem.rounded()))%")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
                    .widgetAccentable()
                    .lineLimit(1)
                Text(snap.nextTime.isEmpty ? "今日吞吐 \(snap.todayTokensText)" : "今日 \(snap.todayTokensText) · \(snap.nextTime) \(snap.nextName)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "aitown://dispatch")!)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("工作台就绪")
                    .font(.system(size: 13, weight: .bold))
                Text("\(snap.machinesOnline)/\(max(snap.machinesTotal, 1)) 台主机在线")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "aitown://town")!)
        }
    }
}

struct NextRectangularWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.next", provider: TownProvider()) { e in
            NextRectangularView(snap: e.snap)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("反重力与审片情报条")
        .description("运行中显示离散步骤刻度，完成后显示一句话真结论或待审成片，空闲时显示 5h/周双池余量。")
        .supportedFamilies([.accessoryRectangular])
    }
}
