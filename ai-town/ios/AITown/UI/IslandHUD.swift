import ActivityKit
import Observation
import SwiftUI
import UIKit
import WidgetKit

// MARK: - 顶部灵动岛下探式弹窗胶囊中心

@MainActor
@Observable
final class IslandBannerCenter {
    static let shared = IslandBannerCenter()

    struct Item: Identifiable, Equatable {
        enum Kind: Equatable {
            case work
            case done
            case wait
            case review
            case alert
        }
        var id = UUID()
        var kind: Kind
        var icon: String
        var title: String
        var subtitle: String
        var actionLabel: String?
        var deepLink: String?
    }

    var current: Item?
    private var dismissTask: Task<Void, Never>?

    var bannerEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "island.banner.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "island.banner.enabled") }
    }

    func present(_ item: Item, duration: TimeInterval = 4.6, force: Bool = false) {
        guard force || bannerEnabled else { return }
        dismissTask?.cancel()

        switch item.kind {
        case .done:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .alert:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .work, .wait, .review:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }

        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            current = item
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
            current = nil
        }
    }

    func triggerDemoBanner() {
        present(
            Item(
                kind: .done,
                icon: "checkmark.circle.fill",
                title: "「AI 小镇开发」本轮任务已交付",
                subtitle: "已完成全套灵动岛与 7 款小组件重构，点击查看详情",
                actionLabel: "查看",
                deepLink: "aitown://agy"
            ),
            duration: 5.0,
            force: true
        )
    }
}

// MARK: - 全局挂载在屏幕顶部的真液态玻璃 + 宝石柔光弹性胶囊视图（零彩色外描边）

struct IslandDropOverlay: View {
    @Environment(\.colorScheme) private var scheme
    @Bindable var center = IslandBannerCenter.shared
    var onOpenLink: (URL) -> Void

    private func jewelBase(for kind: IslandBannerCenter.Item.Kind) -> Color {
        let dark = (scheme == .dark)
        switch kind {
        case .done:
            return dark ? Color(red: 0.188, green: 0.820, blue: 0.345) : Color(red: 0.125, green: 0.502, blue: 0.220)
        case .work:
            return dark ? Color(red: 0.102, green: 0.482, blue: 1.000) : Color(red: 0.000, green: 0.298, blue: 0.769)
        case .wait:
            return dark ? Color(red: 1.000, green: 0.584, blue: 0.000) : Color(red: 0.761, green: 0.341, blue: 0.000)
        case .review:
            return dark ? Color(red: 0.557, green: 0.322, blue: 1.000) : Color(red: 0.325, green: 0.141, blue: 0.780)
        case .alert:
            return dark ? Color(red: 1.000, green: 0.231, blue: 0.188) : Color(red: 0.851, green: 0.118, blue: 0.094)
        }
    }

    private func jewelInk(for kind: IslandBannerCenter.Item.Kind) -> Color {
        let dark = (scheme == .dark)
        switch kind {
        case .done:
            return dark ? Color(red: 0.28, green: 0.90, blue: 0.44) : Color(red: 0.10, green: 0.45, blue: 0.19)
        case .work:
            return dark ? Color(red: 0.455, green: 0.722, blue: 1.000) : Color(red: 0.000, green: 0.247, blue: 0.651)
        case .wait:
            return dark ? Color(red: 1.000, green: 0.710, blue: 0.265) : Color(red: 0.612, green: 0.267, blue: 0.000)
        case .review:
            return dark ? Color(red: 0.733, green: 0.596, blue: 1.000) : Color(red: 0.263, green: 0.098, blue: 0.659)
        case .alert:
            return dark ? Color(red: 1.000, green: 0.420, blue: 0.388) : Color(red: 0.722, green: 0.086, blue: 0.071)
        }
    }

    var body: some View {
        let dark = (scheme == .dark)
        ZStack(alignment: .top) {
            if let item = center.current {
                let base = jewelBase(for: item.kind)
                let bright = jewelInk(for: item.kind)

                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(base.opacity(dark ? 0.22 : 0.14))
                            .frame(width: 34, height: 34)
                        Image(systemName: item.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(bright)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(T.ink)
                            .lineLimit(1)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle)
                                .font(.caption)
                                .foregroundStyle(T.sub)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    if let label = item.actionLabel {
                        Button {
                            let link = item.deepLink
                            center.dismiss()
                            if let link, let url = URL(string: link) {
                                onOpenLink(url)
                            }
                        } label: {
                            Text(label)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(bright)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(base.opacity(dark ? 0.24 : 0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            center.dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(T.sub)
                                .frame(width: 26, height: 26)
                                .background(Color.primary.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(
                        colors: [base.opacity(dark ? 0.14 : 0.08), Color.clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule()
                )
                .glassEffect(.regular.interactive(), in: Capsule())
                .padding(.horizontal, 14)
                .padding(.top, 56)
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9, anchor: .top)))
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onEnded { v in
                            if v.translation.height < -12 {
                                center.dismiss()
                            }
                        }
                )
                .onTapGesture {
                    let link = item.deepLink
                    center.dismiss()
                    if let link, let url = URL(string: link) {
                        onOpenLink(url)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(center.current != nil)
    }
}

// MARK: - 「灵动岛、弹窗与桌面小组件」总控抽屉弹窗（含三态仪器预览与 7 款组件矩阵）

struct IslandControlSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var islandEnabled = LiveBridge.islandEnabled
    @State private var bannerEnabled = IslandBannerCenter.shared.bannerEnabled
    @State private var previewMode = 0 // 0 运行中 3/5 · 1 完成三键 · 2 等你确认
    @State private var previewWidgetFamily = 1 // 0 小号三态 · 1 中号双栏 · 2 配额审片 · 3 大号总控
    @State private var previewMediumTab = 0
    @State private var activeIslandCount = 0
    @State private var feedbackText: String?

    var body: some View {
        Page {
            // 1. 灵动岛三态精密仪器预览卡
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        HStack(spacing: 8) {
                            Image(systemName: "menubar.dock.rectangle")
                                .font(.headline)
                                .foregroundStyle(T.ink)
                            Text("灵动岛与锁屏实时活动")
                                .font(.headline)
                                .foregroundStyle(T.ink)
                        }
                        Spacer()
                        Tag(
                            text: ActivityAuthorizationInfo().areActivitiesEnabled ? "系统已授权" : "系统未开启",
                            tone: ActivityAuthorizationInfo().areActivitiesEnabled ? .work : .wait
                        )
                    }

                    Text("双轨环形进度仪 + 离散光学步骤轨道 + 多路并行徽标；任务交付后自动展示两行真结论，并提供「看回复 / 听播报 / 已阅收岛」三键闭环。")
                        .font(.caption)
                        .foregroundStyle(T.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    Picker("预览状态", selection: $previewMode) {
                        Text("运行中 3/5").tag(0)
                        Text("已完成三键").tag(1)
                        Text("等你拍板").tag(2)
                    }
                    .pickerStyle(.segmented)

                    liveIslandPreviewCard

                    HStack(spacing: 10) {
                        Button {
                            let ok = LiveBridge.triggerPreviewActivity(from: store, mode: previewMode)
                            refreshActiveCount()
                            withAnimation {
                                feedbackText = ok ? "已按当前所选状态点亮灵动岛（退回桌面或锁屏即可体验）" : "请在系统设置 → AI 小镇 中允许「实时活动」"
                            }
                        } label: {
                            Label("点亮灵动岛实测", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(T.inkInverse)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(T.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        if activeIslandCount > 0 {
                            Button {
                                LiveBridge.endAllActivities()
                                refreshActiveCount()
                                withAnimation { feedbackText = "已收起当前灵动岛活动" }
                            } label: {
                                Text("收起 (\(activeIslandCount))")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(T.ink)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 2. 桌面四尺寸无边宝石小组件实况预览（与灵动岛同屏直视）
            SectionTitle(title: "桌面小组件实况预览（可切换尺寸与页签）")
            Picker("预览尺寸", selection: $previewWidgetFamily) {
                Text("小号三态").tag(0)
                Text("中号双栏").tag(1)
                Text("配额审片").tag(2)
                Text("大号总控").tag(3)
            }
            .pickerStyle(.segmented)

            if previewWidgetFamily == 0 {
                liveSmallTrioPreview
            } else if previewWidgetFamily == 1 {
                liveMediumWidgetPreview
            } else if previewWidgetFamily == 2 {
                liveQuotaReviewPreview
            } else {
                liveLargeWidgetPreview
            }

            // 3. 顶部胶囊弹窗与开关设置
            SectionTitle(title: "动态提醒与弹窗")
            Card {
                VStack(spacing: 14) {
                    Toggle(isOn: $islandEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动上岛追踪运行中任务")
                                .font(.subheadline.weight(.medium))
                            Text("Antigravity 对话、语音朗读或做片开始时自动挂上灵动岛")
                                .font(.caption)
                                .foregroundStyle(T.sub)
                        }
                    }
                    .tint(T.fresh)
                    .onChange(of: islandEnabled) { _, v in
                        LiveBridge.islandEnabled = v
                        if v { LiveBridge.update(from: store) } else { LiveBridge.endAllActivities() }
                        refreshActiveCount()
                    }

                    Divider2(inset: 0)

                    Toggle(isOn: $bannerEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("顶部液态玻璃胶囊提醒")
                                .font(.subheadline.weight(.medium))
                            Text("后台对话交付、横屏新片待审或有审批单时从顶部滑出宝石柔光胶囊")
                                .font(.caption)
                                .foregroundStyle(T.sub)
                        }
                    }
                    .tint(T.fresh)
                    .onChange(of: bannerEnabled) { _, v in
                        IslandBannerCenter.shared.bannerEnabled = v
                    }

                    Divider2(inset: 0)

                    Button {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 280_000_000)
                            IslandBannerCenter.shared.triggerDemoBanner()
                        }
                    } label: {
                        HStack {
                            Label("立即弹一条顶部液态玻璃胶囊试试手感", systemImage: "bell.badge.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(T.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(T.faint)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            SectionTitle(title: "桌面与锁屏小组件矩阵（共 7 款）")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    widgetRow(icon: "square.fill", title: "桌面小号 · 反重力速览", desc: "整卡宝石状态场：支持多任务 1/N 原位轮换、新回复一键已阅、空闲自动切换订阅配额看板")
                    Divider2(inset: 34)
                    widgetRow(icon: "rectangle.split.2x1.fill", title: "桌面中号 · 工作台双栏实况", desc: "左看焦点数字与主机算力状态，右栏零启动原位切换「对话」与「配额·审片」")
                    Divider2(inset: 34)
                    widgetRow(icon: "gauge.with.dots.needle.67percent", title: "专属小组件 · 配额与审片盯盘（小号/中号）", desc: "实时盯盘订阅配额看板 5h/周余量，并一键直跳视频审片直达播放器")
                    Divider2(inset: 34)
                    widgetRow(icon: "square.split.2x2.fill", title: "桌面大号 · 总控驾驶舱", desc: "订阅配额看板 + 视频审片直达 + 核心对话一键全已阅 + 主机算力状态")
                    Divider2(inset: 34)
                    widgetRow(icon: "lock.rectangle.on.rectangle.fill", title: "锁屏精密三件套（任务圆环 + 5h 配额圆环 + 刻度情报条）", desc: "熄屏常亮抬眼即见 5h 实时配额余量、离散步骤刻度与新回复真结论")

                    Button {
                        LiveBridge.forceReloadWidgets(from: store)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation { feedbackText = "已同步最新双池配额与审片快照，并刷新全部 7 款小组件" }
                    } label: {
                        Label("立即同步并刷新桌面与锁屏小组件", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(T.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
            }
        }
        .overlay(alignment: .bottom) {
            ToastView(text: $feedbackText)
                .padding(.bottom, 16)
        }
        .onAppear {
            refreshActiveCount()
            if let shot = ProcessInfo.processInfo.environment["AT_SHOT"], shot.hasPrefix("island:") {
                let sub = String(shot.dropFirst("island:".count))
                switch sub {
                case "small": previewWidgetFamily = 0; previewMode = 0
                case "medium": previewWidgetFamily = 1; previewMode = 0
                case "quota": previewWidgetFamily = 2; previewMode = 1
                case "large": previewWidgetFamily = 3; previewMode = 1
                default: break
                }
            }
        }
    }

    private var liveIslandPreviewCard: some View {
        let isDone = (previewMode == 1)
        let isConfirm = (previewMode == 2)
        let base: Color = isDone
            ? Color(red: 0.188, green: 0.820, blue: 0.345)
            : (isConfirm ? Color(red: 1.0, green: 0.584, blue: 0.0) : Color(red: 0.102, green: 0.482, blue: 1.0))
        let bright: Color = isDone
            ? Color(red: 0.188, green: 0.820, blue: 0.345)
            : (isConfirm ? Color(red: 1.0, green: 0.714, blue: 0.282) : Color(red: 0.455, green: 0.722, blue: 1.0))

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                HStack(spacing: 6) {
                    ZStack {
                        if isDone {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(bright)
                        } else {
                            Circle().stroke(Color.white.opacity(0.16), lineWidth: 2)
                                .frame(width: 16, height: 16)
                            Circle().trim(from: 0, to: 0.62)
                                .stroke(bright, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 16, height: 16)
                            Image(systemName: isConfirm ? "hand.raised.fill" : "sparkles")
                                .font(.system(size: 7.5, weight: .bold))
                                .foregroundStyle(bright)
                        }
                    }
                    Text("本机 · 反重力")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(white: 0.62))
                    if !isDone {
                        Text("+1 并行")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(bright)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(base.opacity(0.22), in: Capsule())
                    }
                }
                Spacer()
                if isDone {
                    Text("完成 · 1m24s")
                        .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(bright)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2)
                        .background(base.opacity(0.20), in: Capsule())
                } else {
                    HStack(spacing: 5) {
                        Text(isConfirm ? "等你确认" : "改写代码")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(bright)
                        Text("3/5")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(bright)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(base.opacity(0.24), in: Capsule())
                        Text("01:12")
                            .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color(white: 0.60))
                    }
                }
            }

            Text(sampleConvTitle)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 8) {
                if isDone {
                    Text("已完成通知点击闪退修复与 7 款宝石小组件重构，正在打包 v3.24 OTA。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(white: 0.85))
                        .lineLimit(2)
                    HStack(spacing: 7) {
                        Text("看回复 ↗")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(bright)
                            .padding(.horizontal, 10.5)
                            .padding(.vertical, 4.5)
                            .background(base.opacity(0.24), in: Capsule())
                        HStack(spacing: 3) {
                            Image(systemName: "speaker.wave.2.fill").font(.system(size: 9.5))
                            Text("听播报")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        Spacer()
                        Text("✓ 已阅")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(white: 0.65))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(Color.white.opacity(0.09), in: Capsule())
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(isConfirm ? "等待你确认 OTA 发布版本号与目标设备" : sampleConvFocus)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(white: 0.84))
                            .lineLimit(1)
                        Spacer()
                        Text(isConfirm ? "去拍板 ↗" : "进对话 ↗")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(bright)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(base.opacity(0.24), in: Capsule())
                    }
                    SegmentedStepTrack(
                        done: 3,
                        total: 5,
                        activeFill: base,
                        currentGlow: bright,
                        trackFill: Color.white.opacity(0.13),
                        isRunning: true,
                        height: 5
                    )
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(14)
        .background(Color(red: 0.04, green: 0.04, blue: 0.048), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var liveSmallTrioPreview: some View {
        let dark = (scheme == .dark)
        let canvas = dark ? Color(red: 0.055, green: 0.055, blue: 0.063) : Color(red: 0.961, green: 0.961, blue: 0.949)
        let cobaltBase = dark ? Color(red: 0.102, green: 0.482, blue: 1.0) : Color(red: 0.0, green: 0.298, blue: 0.769)
        let cobaltInk = dark ? Color(red: 0.455, green: 0.722, blue: 1.0) : Color(red: 0.0, green: 0.247, blue: 0.651)
        let amberBase = dark ? Color(red: 1.0, green: 0.584, blue: 0.0) : Color(red: 0.761, green: 0.341, blue: 0.0)
        let amberInk = dark ? Color(red: 1.0, green: 0.710, blue: 0.265) : Color(red: 0.612, green: 0.267, blue: 0.0)
        let fiveRem = store.hub?.fiveRemaining ?? store.widgetSnapshot["quota"]["fiveRemainingPct"].double ?? 84
        let weekRem = store.hub?.weeklyRemaining ?? store.widgetSnapshot["quota"]["weeklyRemainingPct"].double ?? 91

        return HStack(spacing: 10) {
            // 小号 A：运行态钴蓝场
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Circle().fill(cobaltBase).frame(width: 5, height: 5)
                    Text("正在运行").font(.system(size: 10, weight: .bold)).foregroundStyle(cobaltInk)
                    Spacer()
                    Text("1/2 ›")
                        .font(.system(size: 8.8, weight: .bold, design: .rounded))
                        .foregroundStyle(cobaltInk)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(cobaltBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                }
                Spacer(minLength: 2)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("3/5").font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(T.ink)
                    Text("改写代码").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(cobaltInk)
                }
                Text(sampleConvTitle).font(.system(size: 12, weight: .bold)).foregroundStyle(T.ink).lineLimit(1)
                Text(sampleConvFocus).font(.system(size: 9.8)).foregroundStyle(T.sub).lineLimit(1)
                Spacer(minLength: 2)
                SegmentedStepTrack(done: 3, total: 5, activeFill: cobaltBase, currentGlow: cobaltInk, trackFill: Color.primary.opacity(0.09), isRunning: true, height: 4)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
            .background {
                ZStack {
                    canvas
                    cobaltBase.opacity(dark ? 0.185 : 0.125)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            // 小号 B：新回复琥珀场 / 双池余量场
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Circle().fill(amberBase).frame(width: 5, height: 5)
                    Text("新回复").font(.system(size: 10, weight: .bold)).foregroundStyle(amberInk)
                    Spacer()
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 8.8, weight: .bold))
                        .foregroundStyle(amberInk)
                }
                Spacer(minLength: 2)
                Text("客户端交互走查录屏")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(T.ink)
                    .lineLimit(1)
                Text("V1 走查录屏已同步至本地审片目录并附带时间点批注")
                    .font(.system(size: 10))
                    .foregroundStyle(T.ink.opacity(0.82))
                    .lineLimit(3)
                Spacer(minLength: 2)
                HStack {
                    Text("5h \(Int(fiveRem.rounded()))% · 周 \(Int(weekRem.rounded()))%")
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(T.sub)
                    Spacer()
                    Text("✓ 已阅")
                        .font(.system(size: 9.2, weight: .bold))
                        .foregroundStyle(amberInk)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(amberBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
            .background {
                ZStack {
                    canvas
                    amberBase.opacity(dark ? 0.185 : 0.125)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var liveQuotaReviewPreview: some View {
        let dark = (scheme == .dark)
        let canvas = dark ? Color(red: 0.055, green: 0.055, blue: 0.063) : Color(red: 0.961, green: 0.961, blue: 0.949)
        let matte = dark ? Color(red: 0.098, green: 0.098, blue: 0.116) : Color.white.opacity(0.86)
        let cobaltBase = dark ? Color(red: 0.102, green: 0.482, blue: 1.0) : Color(red: 0.0, green: 0.298, blue: 0.769)
        let cobaltInk = dark ? Color(red: 0.455, green: 0.722, blue: 1.0) : Color(red: 0.0, green: 0.247, blue: 0.651)
        let indigoBase = dark ? Color(red: 0.557, green: 0.322, blue: 1.0) : Color(red: 0.325, green: 0.141, blue: 0.780)
        let indigoInk = dark ? Color(red: 0.733, green: 0.596, blue: 1.0) : Color(red: 0.263, green: 0.098, blue: 0.659)
        let fiveRem = store.hub?.fiveRemaining ?? store.widgetSnapshot["quota"]["fiveRemainingPct"].double ?? 84
        let weekRem = store.hub?.weeklyRemaining ?? store.widgetSnapshot["quota"]["weeklyRemainingPct"].double ?? 91
        let ffList = FinalFinalStore.shared.projects
        let reviewCnt = max(Studio.shared.toReview.count + FinalFinalStore.shared.pendingCount, 1)

        return HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                Text("订阅配额看板").font(.system(size: 10, weight: .bold)).foregroundStyle(cobaltInk)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Int(fiveRem.rounded()))%").font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(T.ink)
                    Text("5h").font(.system(size: 10, weight: .semibold)).foregroundStyle(T.sub)
                }
                SegmentedStepTrack(done: 0, total: 0, continuousProgress: fiveRem / 100.0, activeFill: cobaltBase, currentGlow: cobaltInk, trackFill: Color.primary.opacity(0.09), isRunning: false, height: 4)
                Text("本周 \(Int(weekRem.rounded()))%").font(.system(size: 9.8, weight: .semibold, design: .rounded)).foregroundStyle(T.ink.opacity(0.85))
                Spacer(minLength: 2)
                Text("今日 \(store.widgetSnapshot["todayTokensText"].string ?? "2,640 万")")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(T.sub)
            }
            .padding(9.5)
            .frame(width: 118)
            .background(matte, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 5.5) {
                HStack {
                    Text("视频审片直达").font(.system(size: 11, weight: .bold)).foregroundStyle(T.ink)
                    Spacer()
                    Text("待审 \(reviewCnt)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(indigoInk)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 1.5)
                        .background(indigoBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                }
                ForEach(0..<2, id: \.self) { idx in
                    let pTitle = idx < ffList.count ? ffList[idx].title : (idx == 0 ? "客户端交互走查录屏" : "产品功能演示样片")
                    let pVer = idx < ffList.count ? (ffList[idx].latestVersion.isEmpty ? "V1" : ffList[idx].latestVersion) : (idx == 0 ? "V1" : "V2")
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4.5) {
                            Text(pVer)
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(idx == 0 ? indigoInk : T.sub)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(idx == 0 ? indigoBase.opacity(dark ? 0.25 : 0.16) : Color.primary.opacity(0.06), in: Capsule())
                            Text(pTitle).font(.system(size: 11, weight: .bold)).foregroundStyle(T.ink).lineLimit(1)
                        }
                        Text(idx == 0 ? "待你审阅 · 点击直进横屏播放器" : "点击打开横屏审片台查看批注")
                            .font(.system(size: 9.5))
                            .foregroundStyle(idx == 0 ? indigoInk : T.sub)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(idx == 0 ? indigoBase.opacity(dark ? 0.205 : 0.135) : matte, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(13)
        .background(canvas, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var liveLargeWidgetPreview: some View {
        let dark = (scheme == .dark)
        let canvas = dark ? Color(red: 0.055, green: 0.055, blue: 0.063) : Color(red: 0.961, green: 0.961, blue: 0.949)
        let matte = dark ? Color(red: 0.098, green: 0.098, blue: 0.116) : Color.white.opacity(0.86)
        let cobaltBase = dark ? Color(red: 0.102, green: 0.482, blue: 1.0) : Color(red: 0.0, green: 0.298, blue: 0.769)
        let cobaltInk = dark ? Color(red: 0.455, green: 0.722, blue: 1.0) : Color(red: 0.0, green: 0.247, blue: 0.651)
        let amberBase = dark ? Color(red: 1.0, green: 0.584, blue: 0.0) : Color(red: 0.761, green: 0.341, blue: 0.0)
        let amberInk = dark ? Color(red: 1.0, green: 0.710, blue: 0.265) : Color(red: 0.612, green: 0.267, blue: 0.0)
        let indigoBase = dark ? Color(red: 0.557, green: 0.322, blue: 1.0) : Color(red: 0.325, green: 0.141, blue: 0.780)
        let indigoInk = dark ? Color(red: 0.733, green: 0.596, blue: 1.0) : Color(red: 0.263, green: 0.098, blue: 0.659)
        let fiveRem = store.hub?.fiveRemaining ?? store.widgetSnapshot["quota"]["fiveRemainingPct"].double ?? 84
        let weekRem = store.hub?.weeklyRemaining ?? store.widgetSnapshot["quota"]["weeklyRemainingPct"].double ?? 91
        let reviewCnt = max(Studio.shared.toReview.count + FinalFinalStore.shared.pendingCount, 1)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("AI 小镇总控").font(.system(size: 14.5, weight: .bold)).foregroundStyle(T.ink)
                    Text("1 项在跑 · 1 条新回复 · 今日 \(store.widgetSnapshot["todayTokensText"].string ?? "2,640 万")")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(T.sub)
                }
                Spacer()
                Text("全已阅")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(amberInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(amberBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                Text("+ 新对话")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(T.inkInverse)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(T.ink, in: Capsule())
            }

            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("订阅配额看板").font(.system(size: 9.5, weight: .bold)).foregroundStyle(T.sub)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("5h \(Int(fiveRem.rounded()))%").font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(T.ink)
                        Text("周 \(Int(weekRem.rounded()))%").font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(T.sub)
                    }
                    SegmentedStepTrack(done: 0, total: 0, continuousProgress: fiveRem / 100.0, activeFill: cobaltBase, currentGlow: cobaltInk, trackFill: Color.primary.opacity(0.09), isRunning: false, height: 4)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(matte, in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))

                VStack(alignment: .leading, spacing: 3.5) {
                    HStack {
                        Text("视频审片直达").font(.system(size: 9.5, weight: .bold)).foregroundStyle(indigoInk)
                        Spacer()
                        Text("待审 \(reviewCnt)").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(indigoInk)
                    }
                    Text(FinalFinalStore.shared.projects.first.map { "\($0.latestVersion) · \($0.title)" } ?? "V1 · 客户端交互走查录屏")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(T.ink)
                        .lineLimit(1)
                    Text("点击直进横屏审片播放器")
                        .font(.system(size: 9.2))
                        .foregroundStyle(T.sub)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(indigoBase.opacity(dark ? 0.205 : 0.135), in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Circle().fill(cobaltBase).frame(width: 5.5, height: 5.5)
                    Text(sampleConvTitle).font(.system(size: 12.5, weight: .bold)).foregroundStyle(T.ink).lineLimit(1)
                    Spacer()
                    Text("步骤 3/5")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(cobaltInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(cobaltBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                }
                Text(sampleConvFocus).font(.system(size: 10.8)).foregroundStyle(T.ink.opacity(0.84)).lineLimit(1)
                SegmentedStepTrack(done: 3, total: 5, activeFill: cobaltBase, currentGlow: cobaltInk, trackFill: Color.primary.opacity(0.09), isRunning: true, height: 4)
            }
            .padding(9.5)
            .background(cobaltBase.opacity(dark ? 0.205 : 0.135), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            HStack(spacing: 6) {
                ForEach(["Dev Workstation|CPU 18%|0.18", "Linux Build Node|CPU 11%|0.11"], id: \.self) { raw in
                    let parts = raw.split(separator: "|").map(String.init)
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 3.5) {
                            Circle().fill(parts[0] == "Dev Workstation" ? cobaltBase : T.ink.opacity(0.75)).frame(width: 4.5, height: 4.5)
                            Text(parts[0]).font(.system(size: 9.8, weight: .bold)).foregroundStyle(T.ink)
                        }
                        Text(parts[1]).font(.system(size: 8.8, weight: .semibold, design: .monospaced)).foregroundStyle(T.sub)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.09))
                                Capsule().fill(parts[0] == "Dev Workstation" ? cobaltBase : T.ink.opacity(0.5))
                                    .frame(width: max(3, g.size.width * CGFloat(Double(parts[2]) ?? 0.1)))
                            }
                        }
                        .frame(height: 2.5)
                    }
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(matte, in: RoundedRectangle(cornerRadius: 10.5, style: .continuous))
                }
            }
        }
        .padding(14)
        .background(canvas, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var liveMediumWidgetPreview: some View {
        let dark = (scheme == .dark)
        let canvas = dark ? Color(red: 0.055, green: 0.055, blue: 0.063) : Color(red: 0.961, green: 0.961, blue: 0.949)
        let matte = dark ? Color(red: 0.098, green: 0.098, blue: 0.116) : Color.white.opacity(0.86)
        let cobaltBase = dark ? Color(red: 0.102, green: 0.482, blue: 1.0) : Color(red: 0.0, green: 0.298, blue: 0.769)
        let cobaltInk = dark ? Color(red: 0.455, green: 0.722, blue: 1.0) : Color(red: 0.0, green: 0.247, blue: 0.651)
        let amberBase = dark ? Color(red: 1.0, green: 0.584, blue: 0.0) : Color(red: 0.761, green: 0.341, blue: 0.0)
        let amberInk = dark ? Color(red: 1.0, green: 0.710, blue: 0.265) : Color(red: 0.612, green: 0.267, blue: 0.0)
        let indigoBase = dark ? Color(red: 0.557, green: 0.322, blue: 1.0) : Color(red: 0.325, green: 0.141, blue: 0.780)
        let indigoInk = dark ? Color(red: 0.733, green: 0.596, blue: 1.0) : Color(red: 0.263, green: 0.098, blue: 0.659)

        let convs = store.widgetSnapshot["conversations"].array
        let runningN = max(store.widgetSnapshot["runningConvs"].int, 1)
        let hostsRaw = store.widgetSnapshot["hosts"].array
        let fiveRem = store.hub?.fiveRemaining ?? store.widgetSnapshot["quota"]["fiveRemainingPct"].double ?? 84
        let weekRem = store.hub?.weeklyRemaining ?? store.widgetSnapshot["quota"]["weeklyRemainingPct"].double ?? 91
        let reviewCnt = Studio.shared.toReview.count + FinalFinalStore.shared.pendingCount

        return HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("正在运行")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(cobaltInk)
                        HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                            Text("\(runningN)")
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundStyle(T.ink)
                            Text("项")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(T.sub)
                        }
                    }
                    Spacer()
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(cobaltInk)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                Spacer(minLength: 2)
                ForEach(0..<max(1, min(4, hostsRaw.isEmpty ? 1 : hostsRaw.count)), id: \.self) { hi in
                    let hName = hi < hostsRaw.count ? hostsRaw[hi]["name"].str : "本机工作站"
                    let hMet = hi < hostsRaw.count ? hostsRaw[hi]["metric"].str : "CPU 24%"
                    HStack(spacing: 4) {
                        Circle().fill(hi == 0 ? cobaltBase : T.ink.opacity(0.75)).frame(width: 4.5, height: 4.5)
                        Text(hName)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(T.ink)
                        Spacer(minLength: 2)
                        Text(hMet.replacingOccurrences(of: "CPU ", with: "").replacingOccurrences(of: "GPU ", with: ""))
                            .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                            .foregroundStyle(T.sub)
                    }
                }
            }
            .padding(9.5)
            .frame(width: 110)
            .background(cobaltBase.opacity(dark ? 0.105 : 0.07), in: RoundedRectangle(cornerRadius: 14.5, style: .continuous))

            VStack(alignment: .leading, spacing: 5.5) {
                HStack(spacing: 5) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { previewMediumTab = 0 }
                    } label: {
                        Text("对话")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(previewMediumTab == 0 ? T.inkInverse : T.sub)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(previewMediumTab == 0 ? T.ink : Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.snappy(duration: 0.2)) { previewMediumTab = 1 }
                    } label: {
                        Text("配额·审片\(reviewCnt > 0 ? " \(reviewCnt)" : "")")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(previewMediumTab == 1 ? T.inkInverse : (reviewCnt > 0 ? indigoInk : T.sub))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(previewMediumTab == 1 ? T.ink : (reviewCnt > 0 ? indigoBase.opacity(dark ? 0.24 : 0.14) : Color.primary.opacity(0.06)), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()
                    Text("+ 新对话")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(T.ink)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }

                if previewMediumTab == 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("5h 余 \(Int(fiveRem.rounded()))% · 周余 \(Int(weekRem.rounded()))%")
                                .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(T.ink)
                            Spacer()
                            Text("订阅配额看板")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(cobaltInk)
                        }
                        SegmentedStepTrack(
                            done: 0,
                            total: 0,
                            continuousProgress: fiveRem / 100.0,
                            activeFill: cobaltBase,
                            currentGlow: cobaltInk,
                            trackFill: Color.primary.opacity(0.09),
                            isRunning: false,
                            height: 4
                        )
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6.5)
                    .background(matte, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(FinalFinalStore.shared.projects.first.map { "\($0.title) · \($0.latestVersion)" } ?? "客户端交互走查录屏 · V1")
                                .font(.system(size: 11.2, weight: .bold))
                                .foregroundStyle(T.ink)
                                .lineLimit(1)
                            Text("点击直接打开横屏播放器逐帧审阅")
                                .font(.system(size: 9.8))
                                .foregroundStyle(T.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("待审 \(max(reviewCnt, 1))")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(indigoInk)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(indigoBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6.5)
                    .background(indigoBase.opacity(dark ? 0.205 : 0.135), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    // 第 1 张：运行态钴蓝无边整卡 + 分段步骤轨
                    VStack(alignment: .leading, spacing: 3.5) {
                        HStack(spacing: 4.5) {
                            Circle().fill(cobaltBase).frame(width: 5.5, height: 5.5)
                            Text(convs.first?["title"].string ?? "AI 小镇灵动岛与小组件重构")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(T.ink)
                                .lineLimit(1)
                            Spacer()
                            Text("3/5")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(cobaltInk)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(cobaltBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                        }
                        Text(convs.first?["focus"].string ?? "正在合成深邃宝石染色与分段步骤轨道")
                            .font(.system(size: 10))
                            .foregroundStyle(T.ink.opacity(0.78))
                            .lineLimit(1)
                        SegmentedStepTrack(
                            done: 3,
                            total: 5,
                            activeFill: cobaltBase,
                            currentGlow: cobaltInk,
                            trackFill: Color.primary.opacity(0.09),
                            isRunning: true,
                            height: 3.5
                        )
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(cobaltBase.opacity(dark ? 0.205 : 0.135), in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))

                    // 第 2 张：未读新回复熔金琥珀整卡 + 原位已阅胶囊
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 4.5) {
                                Circle().fill(amberBase).frame(width: 5.5, height: 5.5)
                                Text(convs.count > 1 ? convs[1]["title"].str : "REST API 分页与缓存重构")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(T.ink)
                                    .lineLimit(1)
                            }
                            Text(convs.count > 1 ? convs[1]["focus"].str : "已完成游标分页接口重构与集成测试回归")
                                .font(.system(size: 10))
                                .foregroundStyle(T.ink.opacity(0.78))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Text("已阅")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(amberInk)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4.5)
                            .background(amberBase.opacity(dark ? 0.25 : 0.16), in: Capsule())
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(amberBase.opacity(dark ? 0.205 : 0.135), in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                }
            }
        }
        .padding(13)
        .background(canvas, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var sampleConvTitle: String {
        let arr = store.widgetSnapshot["conversations"].array
        return arr.first?["title"].string ?? "AI 小镇灵动岛与小组件重构"
    }

    private var sampleConvFocus: String {
        let arr = store.widgetSnapshot["conversations"].array
        let f = arr.first?["focus"].str ?? ""
        return f.isEmpty ? "正在合成深邃宝石无边染色与光学分段步骤轨道" : f
    }

    private func refreshActiveCount() {
        activeIslandCount = Activity<TownJobAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }.count
    }

    private func widgetRow(icon: String, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(T.sub)
                .frame(width: 22, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(T.ink)
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(T.sub)
            }
        }
    }
}
