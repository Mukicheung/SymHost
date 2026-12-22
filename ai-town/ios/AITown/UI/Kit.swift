import Observation
import SwiftUI

// MARK: 导航：通知、搜索、首页卡片都通过它跳

@MainActor
@Observable
final class Router {
    static let shared = Router()
    enum Pending: Equatable { case open(String), fix(String), later(String) }
    var tab: RootView.Tab = .sessions
    var pending: Pending?
    var pendingDeepLink: URL?
    var sheet: SheetRoute?

    @ObservationIgnored var isReadyForDeepLink: (() -> Bool)?
    @ObservationIgnored var deepLinkHandler: ((URL) -> Void)?
    @ObservationIgnored private var drainTask: Task<Void, Never>?

    /// 统一接管系统通知横幅点击、灵动岛与桌面小组件深链：主动等待场景进入 active 且登录就绪后再安全跳转，不依赖被动视图观察
    func enqueueDeepLink(_ url: URL) {
        pendingDeepLink = url
        scheduleDrain()
    }

    func scheduleDrain() {
        guard pendingDeepLink != nil else { return }
        drainTask?.cancel()
        drainTask = Task { @MainActor [weak self] in
            for _ in 0..<60 {
                guard !Task.isCancelled, let self, let target = self.pendingDeepLink else { return }
                let appActive = UIApplication.shared.applicationState == .active
                let ready = self.isReadyForDeepLink?() ?? false
                if appActive, ready, let handler = self.deepLinkHandler {
                    self.pendingDeepLink = nil
                    try? await Task.sleep(nanoseconds: 45_000_000)
                    guard !Task.isCancelled else { return }
                    handler(target)
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }
}

/// 从底部弹出的半屏卡片（往上拖变全屏，往下拉关掉）
enum SheetRoute: Identifiable, Hashable {
    case town(TownRoute)
    case compose(String, String, String) // kind id, title, prompt
    var id: String {
        switch self {
        case .town(let r): return "t:\(r)"
        case .compose(let k, let t, _): return "c:" + k + t
        }
    }
}

struct SheetHost: ViewModifier {
    @Environment(Store.self) private var store
    @Bindable var router = Router.shared
    func body(content: Content) -> some View {
        content.sheet(item: $router.sheet) { r in
            switch r {
            case .town(let route):
                NavigationStack {
                    TownDestination(route: route, isSheet: true) { router.sheet = nil }
                        .navigationDestination(for: TownRoute.self) { TownDestination(route: $0, isSheet: false) }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(role: .close) { router.sheet = nil }
                                    .accessibilityIdentifier("sheet-close")
                            }
                        }
                }
                .presentationDetents(route.tall ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
                .environment(store)
            case .compose(let kid, let title, let prompt):
                if let k = store.hub?.kinds.first(where: { $0.id == kid }) {
                    ComposeView(kind: k, initialTitle: title, initialPrompt: prompt) { done in
                        router.sheet = nil
                        if done {
                            router.tab = .town
                            NavigationPush.shared.town = [.dispatch]
                        }
                    }
                    .environment(store)
                } else {
                    EmptyState(symbol: "paperplane", title: "派活中枢还没连上", detail: "过一会儿再试")
                        .presentationDetents([.medium])
                }
            }
        }
    }
}

extension TownRoute {
    /// 内容长的直接全屏
    var tall: Bool {
        switch self {
        case .ticket, .project, .settings, .city, .storage, .crew, .tickets, .islandHub: return true
        default: return false
        }
    }
}

extension View {
    func sheetHost() -> some View { modifier(SheetHost()) }
}

@MainActor func present(_ r: TownRoute) { Router.shared.sheet = .town(r) }

// MARK: 动效

enum Motion {
    /// 截图时关掉动效（AT_STILL=1）
    static let still = ProcessInfo.processInfo.environment["AT_STILL"] == "1"
    static let spring = Animation.spring(response: 0.55, dampingFraction: 0.86)
}

/// 进场：依次浮起。只在第一次出现时动，后台刷新不再动
struct Rise: ViewModifier {
    var index: Int
    var base: Double
    @State private var shown = Motion.still
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduce ? 0 : 18)
            .onAppear {
                guard !shown else { return }
                withAnimation(Motion.spring.delay(base + Double(min(index, 12)) * 0.045)) { shown = true }
            }
    }
}

extension View {
    func rise(_ index: Int = 0, base: Double = 0) -> some View { modifier(Rise(index: index, base: base)) }

    /// 滚动到才出现（只从下面进来时做）
    func reveal() -> some View {
        scrollTransition(topLeading: .identity, bottomTrailing: .interactive) { c, phase in
            c.opacity(Motion.still ? 1 : (phase.isIdentity ? 1 : 0.2))
                .offset(y: Motion.still ? 0 : (phase.isIdentity ? 0 : 26))
                .scaleEffect(Motion.still ? 1 : (phase.isIdentity ? 1 : 0.97))
        }
    }
}

/// 按下去缩一点
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == Press { static var press: Press { Press() } }

// MARK: 排版

enum K {
    /// 两侧留白
    static let side: CGFloat = 20
    static let gap: CGFloat = 12
}

/// 大页标题下面的灰字
struct Lede: View {
    var text: String
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(T.sub)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

/// 区里的小标题：标题 + 右边一行灰字
struct Head: View {
    var title: String
    var note: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(T.sub) }
        }
        .padding(.horizontal, 4)
        .padding(.top, 22)
        .padding(.bottom, 2)
    }
}

/// 三格数字（卡片顶上那排）
struct Stat3: View {
    var items: [(String, String, Tone?)] // 值、说明、颜色
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                if i > 0 { Rectangle().fill(T.line).frame(width: 0.5, height: 34) }
                VStack(spacing: 4) {
                    Text(it.0).font(.num(20, .bold)).foregroundStyle(it.2?.color ?? T.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(it.1).font(.caption).foregroundStyle(T.sub).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 14)
        .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// 主按钮（蓝色胶囊）和次按钮
struct PillButton: View {
    var title: String
    var symbol: String? = nil
    var primary = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(primary ? T.inkInverse : T.ink)
            .background(primary ? T.accent : T.elevated, in: Capsule())
        }
        .buttonStyle(.press)
    }
}

/// 机器的产品图（按节点元数据或 ID 动态匹配，零固定拓扑硬编码）
enum Product {
    static func image(_ id: String, kind: String = "", hint: String = "") -> String? {
        let h = hint.lowercased()
        if h.contains("mac-mini") { return "mac-mini" }
        if h.contains("mac-studio") { return "mac-studio" }
        if h.contains("rtx3090") || h.contains("3090") { return "rtx3090" }
        if h.contains("rtx5090") || h.contains("5090") { return "rtx5090" }
        let low = id.lowercased()
        let k = kind.lowercased()
        if k.hasPrefix("nas") || low.contains("synology") || low.contains("fnos") || low.contains("nas") {
            return nil
        }
        if low.contains("3090") { return "rtx3090" }
        if k == "gpu" || low.contains("5090") || low.contains("gpu") || low.contains("rtx") { return "rtx5090" }
        if low.contains("mini") || low.contains("air") { return "mac-mini" }
        return "mac-studio"
    }
    static let fullName: [String: String] = [
        "local": "本机工作站",
        "studio": "Mac Studio",
        "synology": "群晖",
        "fnos": "飞牛",
    ]
}
