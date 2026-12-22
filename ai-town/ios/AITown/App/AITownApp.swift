import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct AITownApp: App {
    @UIApplicationDelegateAdaptor(AITownAppDelegate.self) private var appDelegate
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase
    @State private var bgWatchTask: Task<Void, Never>?

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
        .onChange(of: phase) { _, p in
            switch p {
            case .active:
                bgWatchTask?.cancel()
                bgWatchTask = nil
                if store.loggedIn {
                    Task { await store.refreshActiveFirst(activeTab: Router.shared.tab) }
                    store.startPolling()
                    AgyWebController.shared.startBackgroundPreSync(store: store)
                }
            case .background:
                store.stopPolling()
                AgyWebController.shared.stopBackgroundPreSync()
                LiveBridge.update(from: store, inBackground: true)
                AITownApp.scheduleRefresh()
                startBackgroundIslandLeaseIfNeeded()
            default: break
            }
        }
    }

    /// 退到桌面或锁屏时：若有正在运行的 Antigravity 任务或后台正在播放语音，申请后台任务租约持续刷新灵动岛真实进度与收尾状态
    @MainActor
    private func startBackgroundIslandLeaseIfNeeded() {
        bgWatchTask?.cancel()
        guard store.loggedIn, !store.demo else { return }
        guard LiveBridge.hasRunningWork(store) || AgySpeechPlayer.shared.isActive else { return }

        var bgID: UIBackgroundTaskIdentifier = .invalid
        bgID = UIApplication.shared.beginBackgroundTask(withName: "aitown.live.island") {
            if bgID != .invalid {
                UIApplication.shared.endBackgroundTask(bgID)
                bgID = .invalid
            }
        }

        bgWatchTask = Task { @MainActor in
            defer {
                if bgID != .invalid {
                    UIApplication.shared.endBackgroundTask(bgID)
                    bgID = .invalid
                }
            }
            var rounds = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if Task.isCancelled { break }
                await store.loadWidgetSnapshot()
                LiveBridge.update(from: store, inBackground: true)
                rounds += 1
                // 若任务已全部跑完且未在后台朗读语音，立即干净释放后台租约省电
                if !LiveBridge.hasRunningWork(store) && !AgySpeechPlayer.shared.isActive {
                    break
                }
                // 非语音常驻态下最多巡检约 28 秒，在系统后台预算内安全收尾
                if !AgySpeechPlayer.shared.isActive && rounds >= 7 {
                    break
                }
            }
        }
    }

    /// 在后台定期拉取最新快照，同步更新灵动岛与 6 款桌面/锁屏小组件
    static func scheduleRefresh() {
        let r = BGAppRefreshTaskRequest(identifier: "com.example.aitown.refresh")
        r.earliestBeginDate = Date(timeIntervalSinceNow: 10 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    static func backgroundRefresh(_ task: BGAppRefreshTask) {
        scheduleRefresh()
        let work = Task { @MainActor in
            let s = Store()
            if s.loggedIn && !s.demo {
                await s.loadWidgetSnapshot()
                await s.loadHub()
                await s.loadClaude()
                LiveBridge.update(from: s, inBackground: true)
            }
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("aitown.appearance") private var appearanceRaw: String = AppAppearance.system.rawValue
    @Bindable private var router = Router.shared
    @Bindable private var nav = NavigationPush.shared
    @Bindable private var agy = AgyWebController.shared
    @State private var studioPath = NavigationPath()
    @State private var query = ""

    enum Tab: Hashable { case town, studio, dispatch, sessions, usage, search }

    private var isSubpagePushed: Bool {
        switch router.tab {
        case .sessions:
            return !agy.navPath.isEmpty
        case .studio:
            return !studioPath.isEmpty
        case .town, .usage, .dispatch, .search:
            return !nav.town.isEmpty
        }
    }

    var body: some View {
        Group {
            if store.loggedIn {
                ZStack(alignment: .top) {
                    TabView(selection: $router.tab) {
                        SwiftUI.Tab("工作台", systemImage: "bubble.left.and.bubble.right.fill", value: RootView.Tab.sessions) {
                            AgyWorkspaceView()
                        }

                        SwiftUI.Tab("审片", systemImage: "play.rectangle.on.rectangle.fill", value: RootView.Tab.studio) {
                            NavigationStack(path: $studioPath) { StudioView() }
                        }
                        .badge(Studio.shared.toReview.count + FinalFinalStore.shared.pendingCount)

                        SwiftUI.Tab("机房", systemImage: "cpu.fill", value: RootView.Tab.town) {
                            NavigationStack(path: $nav.town) { OverviewView(tab: $router.tab) }
                        }
                        .badge(store.problems.filter(\.bad).count + (store.hub?.awaiting.count ?? 0))
                    }
                    .tabBarMinimizeBehavior(.onScrollDown)
                    .sheetHost()

                    IslandDropOverlay { url in
                        handleDeepLink(url)
                    }
                    .zIndex(999)

                    InAppUpdateOverlay()
                }
                .onOpenURL { url in
                    router.enqueueDeepLink(url)
                }
                .task {
                    await AgyWebController.shared.bootIfNeeded(store: store)
                    AgyWebController.shared.startBackgroundPreSync(store: store)
                    async let activeRefresh: Void = store.refreshActiveFirst(activeTab: router.tab)
                    async let ffRefresh: Void = FinalFinalStore.shared.loadProjects(store.backend)
                    _ = await (activeRefresh, ffRefresh)
                    store.startPolling()
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    await AppUpdater.shared.checkIfNeeded(store: store)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        router.scheduleDrain()
                        Task { await AppUpdater.shared.checkIfNeeded(store: store) }
                    }
                }
                .onAppear {
                    if let t = ProcessInfo.processInfo.environment["AT_TAB"] {
                        switch t {
                        case "studio": router.tab = .studio
                        case "town", "infra": router.tab = .town
                        case "usage":
                            router.tab = .town
                            nav.town = [.usage]
                        case "dispatch":
                            router.tab = .town
                            nav.town = [.dispatch]
                        default:
                            router.tab = .sessions
                        }
                    }
                    if ProcessInfo.processInfo.environment["AT_DEMO_BANNER"] == "1" {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 450_000_000)
                            IslandBannerCenter.shared.triggerDemoBanner()
                        }
                    }
                    if ProcessInfo.processInfo.environment["AT_DEMO_ISLAND"] == "1" {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 900_000_000)
                            _ = LiveBridge.triggerPreviewActivity(from: store)
                        }
                    }
                    if let q = ProcessInfo.processInfo.environment["AT_QUERY"] { query = q }
                    if let openSess = ProcessInfo.processInfo.environment["AT_OPEN_SESSION"] {
                        let parts = openSess.split(separator: ":", maxSplits: 1).map(String.init)
                        if parts.count == 2 {
                            if ["local", "agy", "studio"].contains(parts[0]) {
                                router.tab = .sessions
                                AgyWebController.shared.openConversation(sid: parts[1])
                            } else {
                                router.tab = .town
                                nav.town = [.cliSessions]
                            }
                        }
                    }
                    router.isReadyForDeepLink = { [weak store] in store?.loggedIn == true }
                    router.deepLinkHandler = { url in handleDeepLink(url) }
                    router.scheduleDrain()
                    ShotScript.run()
                }
                .onChange(of: router.pending) { _, p in handle(p) }
                .onChange(of: store.issues.map(\.id)) { _, _ in handle(router.pending) }
            } else {
                LoginView()
            }
        }
        .tint(T.ink)
        .preferredColorScheme((AppAppearance(rawValue: appearanceRaw) ?? .system).colorScheme)
    }

    private func openTownRoute(_ route: TownRoute) {
        if router.tab == .town {
            nav.town = [route]
        } else {
            router.tab = .town
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 45_000_000)
                nav.town = [route]
            }
        }
    }

    /// 小组件、系统通知与灵动岛深链总线（aitown://...）
    private func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "aitown" else { return }
        if router.sheet != nil {
            router.sheet = nil
        }
        let host = url.host?.lowercased() ?? ""
        let pathParts = url.pathComponents.filter { $0 != "/" }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let wantSpeak = queryItems.contains(where: { $0.name == "speak" && $0.value == "1" })

        switch host {
        case "agy":
            router.tab = .sessions
            if pathParts.first == "new" {
                AgyWebController.shared.navPath = [.newChat]
            } else if pathParts.count >= 2 && pathParts[0] == "c" {
                let sid = pathParts[1]
                if wantSpeak {
                    AgyWebController.shared.pendingAutoSpeakConvId = sid
                }
                AgyWebController.shared.openConversation(sid: sid)
            }
        case "studio":
            router.tab = .studio
        case "review":
            router.tab = .studio
            if let token = pathParts.first, !token.isEmpty {
                FinalFinalStore.shared.pendingOpenToken = token
            }
        case "usage":
            openTownRoute(.usage)
        case "dispatch":
            openTownRoute(.dispatch)
        case "schedule":
            openTownRoute(.schedule)
        case "island":
            router.tab = .town
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 45_000_000)
                router.sheet = .town(.islandHub)
            }
        case "machine":
            if let mid = pathParts.first, !mid.isEmpty {
                openTownRoute(.machine(mid))
            } else {
                router.tab = .town
                nav.town = []
            }
        case "town", "infra":
            router.tab = .town
            nav.town = []
        default:
            router.tab = .sessions
        }
    }

    /// 通知上点的按钮
    private func handle(_ p: Router.Pending?) {
        guard let p else { return }
        let id: String
        switch p { case .open(let x), .fix(let x), .later(let x): id = x }
        guard let a = store.attention.first(where: { $0.id == id }) ?? store.attentionAll.first(where: { $0.id == id }) else { return }
        router.pending = nil
        router.tab = .town
        switch p {
        case .later: store.snooze(a)
        case .fix:
            if case .issue(let i) = a.source, let k = store.researchKind {
                let d = store.dispatchDraft(for: i)
                router.sheet = .compose(k.id, d.title, d.prompt)
            }
        case .open:
            if case .issue(let i) = a.source { router.sheet = .town(.issue(i.id)) }
        }
    }
}

