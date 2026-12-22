import ActivityKit
import Foundation
import UserNotifications
import WidgetKit

/// 统一桥接层：负责向桌面/锁屏 7 款小组件同步全量快照（含订阅配额与视频审片进度）、
/// 驱动灵动岛实时活动（Antigravity 会话 + 后台语音播控 + 短视频做片 + 派活），
/// 并在后台任务交付或新片出炉时触发避开顶栏的灵动岛胶囊提醒。
@MainActor
enum LiveBridge {
    static let maxActivities = 2
    static let keepDone: TimeInterval = 5 * 60
    static let voiceJobID = "tts:active"

    private static let bootTime = Date()
    private static var lastSnapshot: TownSnapshot?
    private static var knownRunningConvs: [String: String] = [:] // id -> title
    private static var didSeedInitialState = false
    private static var didSeedStudioCount = false
    private static var didSeedFFTokens = false
    private static var lastToReviewCount = 0
    private static var lastAwaitingCount = 0
    private static var knownFFPendingKeys: Set<String> = []
    private static var lastVoiceSyncAt: Date = .distantPast

    static var islandEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "island.live.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "island.live.enabled") }
    }

    static func hasRunningWork(_ store: Store) -> Bool {
        !runningItems(store).isEmpty
    }

    static func update(from store: Store, inBackground: Bool = false) {
        syncSharedAuth(store)
        checkStateTransitionsForBanner(store, inBackground: inBackground)
        writeSnapshot(store, force: false)
        if islandEnabled {
            syncActivities(store)
        }
    }

    static func forceReloadWidgets(from store: Store) {
        syncSharedAuth(store)
        writeSnapshot(store, force: true)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static var lastSyncedAuthKey: String = ""

    private static func syncSharedAuth(_ store: Store) {
        let pub = UserDefaults.standard.string(forKey: "server") ?? LiveBackend.defaultPublic.absoluteString
        let composite = "\(store.backend.token ?? "")|\(pub)"
        guard composite != lastSyncedAuthKey else { return }
        lastSyncedAuthKey = composite
        TownShared.saveAuth(token: store.backend.token, publicURL: pub)
    }

    // MARK: - 实时事件检测 → 前台非当前会话弹胶囊 / 后台直接发系统通知提醒

    private static func checkStateTransitionsForBanner(_ store: Store, inBackground: Bool) {
        let rawConvs = store.widgetSnapshot["conversations"].array
        var currentRunning: [String: String] = [:]
        for c in rawConvs where c["running"].bool {
            let id = c["id"].str
            if !id.isEmpty {
                currentRunning[id] = c["title"].str.isEmpty ? "工作台任务" : c["title"].str
            }
        }

        let studioLoaded = !Studio.shared.items.isEmpty || !Studio.shared.episodes.isEmpty
        let reviewNow = Studio.shared.toReview.count
        let awaitingNow = store.hub?.awaiting.count ?? 0

        let ff = FinalFinalStore.shared
        let ffPendingProjects = ff.projects.filter(\.needsBossReview)
        let currentFFKeys = Set(ffPendingProjects.map { "\($0.shareToken):\($0.latestVersion)" })

        if !didSeedInitialState {
            if !rawConvs.isEmpty || store.updatedAt != nil {
                knownRunningConvs = currentRunning
                lastAwaitingCount = awaitingNow
                if studioLoaded {
                    lastToReviewCount = reviewNow
                    didSeedStudioCount = true
                }
                if ff.loaded {
                    knownFFPendingKeys = currentFFKeys
                    didSeedFFTokens = true
                }
                didSeedInitialState = true
            }
            return
        }

        // 1) 之前正在跑的 Antigravity 会话刚刚完成交付
        for (oldId, oldTitle) in knownRunningConvs where currentRunning[oldId] == nil {
            if let finishedConv = rawConvs.first(where: { $0["id"].str == oldId && !$0["running"].bool }) {
                let rawSummary = finishedConv["resultSummary"].str.isEmpty ? finishedConv["focus"].str : finishedConv["resultSummary"].str
                let cleanBody = rawSummary.isEmpty ? "点击直接打开对话查看最新回复" : rawSummary
                if inBackground {
                    let content = UNMutableNotificationContent()
                    content.title = "「\(oldTitle)」已回答完毕"
                    content.body = cleanBody
                    content.sound = .default
                    content.userInfo = ["deepLink": "aitown://agy/c/\(oldId)"]
                    let req = UNNotificationRequest(identifier: "agy.done.\(oldId)", content: content, trigger: nil)
                    UNUserNotificationCenter.current().add(req)
                } else if AgyWebController.shared.activeOpenConvId != oldId {
                    IslandBannerCenter.shared.present(
                        .init(
                            kind: .done,
                            icon: "checkmark.circle.fill",
                            title: "「\(oldTitle)」已回答完毕",
                            subtitle: cleanBody,
                            actionLabel: "查看",
                            deepLink: "aitown://agy/c/\(oldId)"
                        )
                    )
                }
                break
            }
        }
        knownRunningConvs = currentRunning

        // 2) FinalFinal 横屏成片新出一版待审（冷启动前 8 秒只建基线，防止本地缓存与首轮网络列表差值误弹旧待审片）
        if ff.loaded {
            if !didSeedFFTokens || Date().timeIntervalSince(bootTime) < 8.0 {
                knownFFPendingKeys = currentFFKeys
                didSeedFFTokens = true
            } else {
                let newlyAdded = ffPendingProjects.first { !knownFFPendingKeys.contains("\($0.shareToken):\($0.latestVersion)") }
                if let proj = newlyAdded, !proj.shareToken.isEmpty {
                    let ver = proj.latestVersion.isEmpty ? "新版" : proj.latestVersion
                    if inBackground {
                        let content = UNMutableNotificationContent()
                        content.title = "横屏成片待审 · \(proj.title)"
                        content.body = "\(ver) 已就绪，点击直接进入横屏审片播放器"
                        content.sound = .default
                        content.userInfo = ["deepLink": "aitown://review/\(proj.shareToken)"]
                        let req = UNNotificationRequest(identifier: "ff.review.\(proj.shareToken).\(ver)", content: content, trigger: nil)
                        UNUserNotificationCenter.current().add(req)
                    } else {
                        IslandBannerCenter.shared.present(
                            .init(
                                kind: .review,
                                icon: "play.rectangle.fill",
                                title: "新成片待审 · \(proj.title) \(ver)",
                                subtitle: "点击直接打开横屏播放器逐帧审阅",
                                actionLabel: "去审片",
                                deepLink: "aitown://review/\(proj.shareToken)"
                            )
                        )
                    }
                }
                knownFFPendingKeys = currentFFKeys
            }
        }

        // 3) 短视频新出一版成片待审
        if studioLoaded {
            if !didSeedStudioCount || Date().timeIntervalSince(bootTime) < 8.0 {
                lastToReviewCount = reviewNow
                didSeedStudioCount = true
            } else if reviewNow > lastToReviewCount && !inBackground {
                IslandBannerCenter.shared.present(
                    .init(
                        kind: .review,
                        icon: "play.rectangle.fill",
                        title: "短视频成片已出炉（\(reviewNow) 条待审）",
                        subtitle: "刚刚渲染完成，可立即刷片定稿",
                        actionLabel: "去刷片",
                        deepLink: "aitown://studio"
                    )
                )
                lastToReviewCount = reviewNow
            } else {
                lastToReviewCount = reviewNow
            }
        }

        // 4) 新增需要点头的派活审批单
        if awaitingNow > lastAwaitingCount && !inBackground {
            IslandBannerCenter.shared.present(
                .init(
                    kind: .wait,
                    icon: "exclamationmark.circle.fill",
                    title: "有 \(awaitingNow) 项派活单等你批准",
                    subtitle: "涉及敏感操作，需你确认后再执行",
                    actionLabel: "去处理",
                    deepLink: "aitown://dispatch"
                )
            )
        }
        lastAwaitingCount = awaitingNow
    }

    // MARK: - 组装桌面与锁屏 7 款小组件全量快照

    private static func writeSnapshot(_ store: Store, force: Bool) {
        let todo = store.todo
        let problems = store.problems
        var top = store.widgetSnapshot["topIssue"].str
        var topIsProblem = store.widgetSnapshot["topIsProblem"].bool
        if let p = problems.first {
            top = p.detail.isEmpty ? p.name : p.name + " · " + p.detail
            topIsProblem = p.bad
        } else if top.isEmpty, let t = todo.first {
            top = t.count.map { "\($0) \(t.title)" } ?? t.title
        }

        let rawConvs = store.widgetSnapshot["conversations"].array
        let convItems: [TownSnapshot.ConvItem] = rawConvs.prefix(5).compactMap { c in
            let id = c["id"].str
            guard !id.isEmpty else { return nil }
            let running = c["running"].bool
            let answered = c["answered"].bool
            let updatedDate = c["updatedAt"].date
            let turnStart = c["turnStartedAt"].date
            let serverTimeNote = c["timeNote"].str
            let focus = c["focus"].str
            let summary = c["resultSummary"].str
            return TownSnapshot.ConvItem(
                id: id,
                title: c["title"].str.isEmpty ? "对话" : c["title"].str,
                running: running,
                answered: answered,
                focus: focus,
                stepDone: c["stepDone"].int,
                stepTotal: c["stepTotal"].int,
                timeNote: !serverTimeNote.isEmpty ? serverTimeNote : (running ? "运行中" : (answered ? "新回复" : Fmt.ago(updatedDate))),
                turnStartedAt: turnStart,
                stageTag: c["stageTag"].str,
                waitingConfirm: c["waitingConfirm"].bool,
                subTaskCount: c["subTaskCount"].int,
                resultSummary: summary.isEmpty ? focus : summary
            )
        }

        let snapHostsRaw = store.widgetSnapshot["hosts"].array
        let agyRunN = convItems.filter(\.running).count
        let dynamicOrder: [(String, String)] = {
            if !store.machines.isEmpty {
                return store.machines.prefix(4).map { ($0.id, $0.name) }
            }
            if !snapHostsRaw.isEmpty {
                return snapHostsRaw.prefix(4).compactMap { h in
                    let hid = h["id"].str
                    guard !hid.isEmpty else { return nil }
                    return (hid, h["name"].str.isEmpty ? hid : h["name"].str)
                }
            }
            return [("local", "本机")]
        }()
        let hostItems: [TownSnapshot.HostItem] = dynamicOrder.map { id, label in
            let sh = snapHostsRaw.first(where: { $0["id"].str == id })
            if let m = store.machines.first(where: { $0.id == id }) {
                let online = m.online
                let isGPU = (m.kind == "gpu" || id.contains("5090") || id.contains("3090"))
                let metricVal: String
                let loadPct: Int
                if !online {
                    metricVal = "待命"
                    loadPct = 0
                } else if isGPU, let g = m.gpu {
                    loadPct = max(0, min(100, Int(g.rounded())))
                    metricVal = "GPU \(loadPct)%"
                } else if let c = m.cpu {
                    loadPct = max(0, min(100, Int(c.rounded())))
                    metricVal = "CPU \(loadPct)%"
                } else {
                    metricVal = "在线"
                    loadPct = sh?["loadPct"].int ?? 8
                }
                let isPrimary = (id == store.machines.first?.id || id == "local" || id == "studio")
                let busy = online && (loadPct >= 35 || (isPrimary && agyRunN > 0) || (sh?["busy"].bool ?? false))
                let tag = sh?["taskTag"].str ?? (!online ? (isGPU ? "按需休眠" : "离线") : (busy ? "运行中" : "待命"))
                return TownSnapshot.HostItem(
                    id: id,
                    name: label,
                    online: online,
                    metric: metricVal,
                    loadPct: loadPct,
                    memPct: sh?["memPct"].int ?? 0,
                    busy: busy,
                    taskTag: tag
                )
            }
            if let sh {
                return TownSnapshot.HostItem(
                    id: id,
                    name: sh["name"].str.isEmpty ? label : sh["name"].str,
                    online: sh["online"].bool,
                    metric: sh["metric"].str.isEmpty ? "待命" : sh["metric"].str,
                    loadPct: sh["loadPct"].int,
                    memPct: sh["memPct"].int,
                    busy: sh["busy"].bool,
                    taskTag: sh["taskTag"].str
                )
            }
            return TownSnapshot.HostItem(id: id, name: label, online: true, metric: "在线", loadPct: 8, taskTag: "在线")
        }

        let todaySum = store.usage?.range(.day)
        let tokensText: String = {
            if let t = todaySum?.tokens, t > 0 { return Fmt.tokens(t) }
            let st = store.widgetSnapshot["todayTokensText"].str
            if !st.isEmpty { return st }
            let snapTok = store.widgetSnapshot["todayTokens"].num
            return snapTok > 0 ? Fmt.tokens(snapTok) : "0"
        }()
        let costText: String = {
            if let c = todaySum?.cost, c > 0 {
                let cny = c * 7.2
                return cny >= 1 ? "¥\(Int(cny.rounded()))" : String(format: "¥%.1f", cny)
            }
            return store.widgetSnapshot["todayCostText"].str
        }()

        // 官方双池配额融合（优先 store.hub，未进机房页时直接取 widgetSnapshot["quota"]）
        let qJson = store.widgetSnapshot["quota"]
        let fiveRem: Double? = store.hub?.fiveRemaining ?? qJson["fiveRemainingPct"].double
        let fiveUsed: Double? = store.hub?.five ?? qJson["fiveUsedPct"].double ?? fiveRem.map { max(0, 100 - $0) }
        let fiveReset: Date? = store.hub?.fiveReset ?? qJson["fiveResetAt"].date
        let weekRem: Double? = store.hub?.weeklyRemaining ?? qJson["weeklyRemainingPct"].double
        let weekUsed: Double? = store.hub?.weekly ?? qJson["weeklyUsedPct"].double ?? weekRem.map { max(0, 100 - $0) }
        let weekReset: Date? = store.hub?.weeklyReset ?? qJson["weeklyResetAt"].date
        let rescueRem: Double? = store.hub?.rescueRemaining ?? qJson["rescueRemainingPct"].double
        let planLabel: String = {
            if let p = qJson["plan"].string, !p.isEmpty { return p }
            let hp = store.hub?.plan ?? ""
            if !hp.isEmpty { return hp }
            return store.widgetSnapshot["planLabel"].string ?? "订阅配额"
        }()

        // 视频审片 + 短视频待审融合
        let ff = FinalFinalStore.shared
        let ffJson = store.widgetSnapshot["ffReview"]
        let svLoaded = !Studio.shared.items.isEmpty || !Studio.shared.episodes.isEmpty
        let svPending = svLoaded ? Studio.shared.toReview.count : ffJson["svPendingCount"].int

        let ffPending: Int
        let ffModifying: Int
        let ffUploading: Int
        let ffCommentsTotal: Int
        let ffItems: [TownSnapshot.FFItem]

        if ff.loaded {
            ffPending = ff.pendingCount
            ffModifying = ff.modifyingCount
            ffUploading = ff.uploadingCount
            ffCommentsTotal = ff.projects.filter { !$0.isApproved }.reduce(0) { $0 + $1.openCommentCount }
            let sorted = ff.projects.sorted { a, b in
                let rA = a.isUploadingNewVersion ? 0 : (a.needsBossReview ? 1 : (!a.isApproved ? 2 : 3))
                let rB = b.isUploadingNewVersion ? 0 : (b.needsBossReview ? 1 : (!b.isApproved ? 2 : 3))
                if rA != rB { return rA < rB }
                return (a.updatedAt ?? .distantPast) > (b.updatedAt ?? .distantPast)
            }
            ffItems = sorted.prefix(2).compactMap { p in
                guard !p.shareToken.isEmpty else { return nil }
                let st = p.isUploadingNewVersion ? "uploading" : (p.isApproved ? "approved" : (p.needsBossReview ? "pending" : "modifying"))
                let ver = p.isUploadingNewVersion ? p.uploadingVersion : (p.latestVersion.isEmpty ? "V1" : p.latestVersion)
                return TownSnapshot.FFItem(
                    shareToken: p.shareToken,
                    title: p.title,
                    versionLabel: ver,
                    state: st,
                    openCommentCount: p.openCommentCount
                )
            }
        } else {
            ffPending = ffJson["pendingCount"].int
            ffModifying = ffJson["modifyingCount"].int
            ffUploading = ffJson["uploadingCount"].int
            ffCommentsTotal = ffJson["openCommentsTotal"].int
            ffItems = ffJson["topProjects"].array.prefix(2).compactMap { item in
                let tok = item["shareToken"].str
                guard !tok.isEmpty else { return nil }
                return TownSnapshot.FFItem(
                    shareToken: tok,
                    title: item["title"].str.isEmpty ? "成片审阅" : item["title"].str,
                    versionLabel: item["versionLabel"].str.isEmpty ? "V1" : item["versionLabel"].str,
                    state: item["state"].str.isEmpty ? "pending" : item["state"].str,
                    openCommentCount: item["openCommentCount"].int
                )
            }
        }

        let totalToReview = max(ffPending + svPending, store.widgetSnapshot["toReviewCount"].int)
        let next = nextScheduled(store.schedule)
        let nextTime = next?.time ?? store.widgetSnapshot["nextTime"].str
        let nextName = next?.name ?? store.widgetSnapshot["nextName"].str
        let runningAll = runningItems(store)
        let unreadCount = max(store.widgetSnapshot["unreadCount"].int, convItems.filter(\.answered).count)

        let snap = TownSnapshot(
            waiting: max(todo.count + problems.count, store.widgetSnapshot["waitingCount"].int),
            unreadCount: unreadCount,
            toReviewCount: totalToReview,
            topIssue: top,
            topIsProblem: topIsProblem,
            quotaWeekly: weekUsed,
            quotaFive: fiveUsed,
            todayTokensText: tokensText,
            todayCostText: costText,
            machinesOnline: hostItems.filter(\.online).count,
            machinesTotal: hostItems.count,
            conversations: convItems,
            hosts: hostItems,
            nextTime: nextTime,
            nextName: nextName,
            runningCount: runningAll.count,
            demo: store.demo,
            updated: Date(),
            planLabel: planLabel,
            quotaFiveRemaining: fiveRem,
            quotaFiveReset: fiveReset,
            quotaWeeklyRemaining: weekRem,
            quotaWeeklyReset: weekReset,
            quotaRescueRemaining: rescueRem,
            ffPendingCount: ffPending,
            ffModifyingCount: ffModifying,
            ffUploadingCount: ffUploading,
            ffOpenCommentsTotal: ffCommentsTotal,
            svPendingCount: svPending,
            ffItems: ffItems
        )

        let previous = lastSnapshot ?? TownSnapshot.load()
        lastSnapshot = snap
        if !force, let previous, previous.sameContent(as: snap) { return }
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func nextScheduled(_ items: [ScheduleItem], now: Date = Date()) -> (time: String, name: String)? {
        guard !items.isEmpty else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let c = cal.dateComponents([.hour, .minute], from: now)
        let nowMin = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        var best: (delta: Int, time: String, name: String)?
        for item in items {
            for t in item.timesText {
                let parts = t.split(separator: ":")
                guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
                      (0..<24).contains(h), (0..<60).contains(m) else { continue }
                var delta = h * 60 + m - nowMin
                if delta <= 0 { delta += 24 * 60 }
                if best == nil || delta < best!.delta {
                    best = (delta, String(format: "%02d:%02d", h, m), item.name)
                }
            }
        }
        return best.map { ($0.time, $0.name) }
    }

    // MARK: - 灵动岛与锁屏实时活动（真实起算时间 + 多路并行计数 + 完成真结论与定格耗时 + 语音播控）

    private struct Running {
        var id: String
        var title: String
        var kind: String
        var worker: String
        var deepLink: String
        var started: Date
        var note: String
        var progress: Double?
        var stepBadge: String
        var stageTag: String
        var waitingConfirm: Bool
    }

    private static func runningItems(_ store: Store) -> [Running] {
        var out: [Running] = []

        // 1) 桌面端正在运行的 Antigravity 官方会话
        for c in store.widgetSnapshot["conversations"].array where c["running"].bool {
            let sid = c["id"].str
            guard !sid.isEmpty else { continue }
            let title = c["title"].str.isEmpty ? "Antigravity 任务" : c["title"].str
            let done = c["stepDone"].int
            let total = c["stepTotal"].int
            let prog: Double? = total > 0 ? max(0.08, Double(done) / Double(total)) : nil
            let badge = total > 0 ? "\(done)/\(total)" : ""
            let focus = c["focus"].str.isEmpty ? "正在执行推理与工具调用…" : c["focus"].str
            let realTurnStart = c["turnStartedAt"].date ?? c["updatedAt"].date ?? Date()
            let clampedStart = Date().timeIntervalSince(realTurnStart) > 6 * 3600 ? Date() : realTurnStart
            out.append(
                Running(
                    id: "agy:" + sid,
                    title: title,
                    kind: "反重力",
                    worker: "本机",
                    deepLink: "aitown://agy/c/\(sid)",
                    started: clampedStart,
                    note: focus,
                    progress: prog,
                    stepBadge: badge,
                    stageTag: c["stageTag"].str,
                    waitingConfirm: c["waitingConfirm"].bool
                )
            )
        }

        // 2) 短视频工作台正在后台做片 / 配音的任务
        for ep in Studio.shared.doing {
            if let run = ep.run {
                let pct = max(0, min(1, run.progress))
                out.append(
                    Running(
                        id: "sv:" + ep.id,
                        title: ep.title,
                        kind: "做片 V\(run.version)",
                        worker: "Studio",
                        deepLink: "aitown://studio",
                        started: Date(),
                        note: run.text,
                        progress: pct > 0 ? pct : nil,
                        stepBadge: pct > 0 ? "\(Int((pct * 100).rounded()))%" : "",
                        stageTag: "渲染合成",
                        waitingConfirm: false
                    )
                )
            }
        }

        // 3) 派活中枢正在跑的后台任务
        for r in store.hub?.running ?? [] {
            out.append(
                Running(
                    id: "hub:" + r.id,
                    title: r.title.isEmpty ? r.kindName : r.title,
                    kind: r.kindName,
                    worker: r.machine,
                    deepLink: "aitown://town",
                    started: r.started ?? Date(),
                    note: "\(r.machine) · \(r.kindName)",
                    progress: nil,
                    stepBadge: "",
                    stageTag: "后台派活",
                    waitingConfirm: false
                )
            )
        }

        return out
    }

    private static func formatElapsedDuration(since started: Date) -> String {
        let secs = max(1, Int(Date().timeIntervalSince(started).rounded()))
        if secs < 60 { return "\(secs)s" }
        let m = secs / 60
        let s = secs % 60
        if m >= 60 {
            return "\(m / 60)h\(String(format: "%02d", m % 60))m"
        }
        return s == 0 ? "\(m)m" : "\(m)m\(String(format: "%02d", s))s"
    }

    private static func finishPayload(_ id: String, previousNote: String, store: Store) -> (note: String, summary: String) {
        if id.hasPrefix("agy:") {
            let sid = String(id.dropFirst(4))
            if let c = store.widgetSnapshot["conversations"].array.first(where: { $0["id"].str == sid }) {
                let s = c["resultSummary"].str.isEmpty ? c["focus"].str : c["resultSummary"].str
                if !s.isEmpty {
                    return ("已交付", s)
                }
            }
            return ("已交付", previousNote.isEmpty ? "已完成推理与执行，点击查看最新回复" : previousNote)
        }
        if id.hasPrefix("hub:"), let r = store.hub?.reports.first(where: { "hub:" + $0.id == id }) {
            let note = r.ok ? "已交付" : "没做成"
            let summary = r.ok ? "\(r.kindName) 已执行完成" : (r.error ?? "任务执行异常，点击查看日志")
            return (note, summary)
        }
        return ("已交付", previousNote.isEmpty ? "后台任务已完成交付" : previousNote)
    }

    private static func syncActivities(_ store: Store) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let allRunning = runningItems(store)
        let parallelN = max(1, allRunning.count)
        let voiceActive = AgySpeechPlayer.shared.isActive
        let cap = voiceActive ? max(1, maxActivities - 1) : maxActivities
        let items = Array(allRunning.prefix(cap))
        let live = Activity<TownJobAttributes>.activities.filter {
            ($0.activityState == .active || $0.activityState == .stale) && $0.attributes.jobID != voiceJobID
        }
        let wanted = Set(items.map(\.id))

        for a in live where !wanted.contains(a.attributes.jobID) && a.attributes.jobID != "preview:manual" {
            let fin = finishPayload(a.attributes.jobID, previousNote: a.content.state.note, store: store)
            let dur = formatElapsedDuration(since: a.content.state.started)
            let state = TownJobAttributes.ContentState(
                stage: 2,
                started: a.content.state.started,
                note: fin.note,
                progress: 1.0,
                stepBadge: "完成",
                isVoice: false,
                isPaused: false,
                parallelCount: 1,
                stageTag: "",
                waitingConfirm: false,
                resultSummary: fin.summary,
                durationText: dur
            )
            Task {
                await a.end(ActivityContent(state: state, staleDate: nil),
                            dismissalPolicy: .after(Date().addingTimeInterval(keepDone)))
            }
        }

        let staleDeadline = Date().addingTimeInterval(55)
        for item in items {
            let existing = live.first(where: { $0.attributes.jobID == item.id })
            let state = TownJobAttributes.ContentState(
                stage: 1,
                started: item.started,
                note: item.note,
                progress: item.progress,
                stepBadge: item.stepBadge,
                isVoice: false,
                isPaused: false,
                parallelCount: parallelN,
                stageTag: item.stageTag,
                waitingConfirm: item.waitingConfirm
            )
            if let a = existing {
                Task { await a.update(ActivityContent(state: state, staleDate: staleDeadline)) }
            } else {
                let attrs = TownJobAttributes(
                    jobID: item.id,
                    title: item.title,
                    kind: item.kind,
                    worker: item.worker,
                    deepLink: item.deepLink
                )
                _ = try? Activity.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: staleDeadline),
                    pushType: nil
                )
            }
        }
    }

    // MARK: - 后台语音朗读（AgySpeechPlayer）实时上岛与锁屏 4 键交互播控

    static func syncVoiceActivity(
        title: String,
        convId: String?,
        snippet: String,
        progress: Double,
        timeLabel: String,
        isPaused: Bool,
        rateLabel: String = "1x",
        force: Bool = false
    ) {
        guard islandEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastVoiceSyncAt) < 1.8 { return }
        lastVoiceSyncAt = now

        let cleanSnippet = snippet
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let state = TownJobAttributes.ContentState(
            stage: isPaused ? 3 : 1,
            started: now,
            note: String(cleanSnippet.prefix(76)),
            progress: min(1.0, max(0.02, progress)),
            stepBadge: timeLabel,
            isVoice: true,
            isPaused: isPaused,
            rateLabel: rateLabel
        )
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(180))
        let existing = Activity<TownJobAttributes>.activities.first {
            $0.attributes.jobID == voiceJobID && ($0.activityState == .active || $0.activityState == .stale)
        }
        if let existing {
            if existing.attributes.title != title {
                Task {
                    await existing.end(nil, dismissalPolicy: .immediate)
                    requestVoiceActivity(title: title, convId: convId, content: content)
                }
            } else {
                Task { await existing.update(content) }
            }
        } else {
            requestVoiceActivity(title: title, convId: convId, content: content)
        }
    }

    private static func requestVoiceActivity(title: String, convId: String?, content: ActivityContent<TownJobAttributes.ContentState>) {
        let link = (convId?.isEmpty == false) ? "aitown://agy/c/\(convId!)" : "aitown://agy"
        let attrs = TownJobAttributes(
            jobID: voiceJobID,
            title: title.isEmpty ? "语音播报" : title,
            kind: "语音朗读",
            worker: "VoiceHub",
            deepLink: link
        )
        _ = try? Activity.request(attributes: attrs, content: content, pushType: nil)
    }

    static func endVoiceActivity() {
        for a in Activity<TownJobAttributes>.activities where a.attributes.jobID == voiceJobID {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// 供「灵动岛与小组件」总控抽屉一键真机点亮预览（支持切换运行态 / 完成态 / 等确认态）
    @discardableResult
    static func triggerPreviewActivity(from store: Store, mode: Int = 0) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        for a in Activity<TownJobAttributes>.activities where a.attributes.jobID.hasPrefix("preview:") {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        let firstConv = store.widgetSnapshot["conversations"].array.first
        let sid = firstConv?["id"].str ?? ""
        let title = firstConv?["title"].string ?? "AI 小镇灵动岛重构"
        let focus = firstConv?["focus"].string ?? "正在合成深邃宝石无边染色与光学分段步骤轨道…"
        let rawTotal = firstConv?["stepTotal"].int ?? 0
        let stepDone = rawTotal > 0 ? (firstConv?["stepDone"].int ?? 3) : 3
        let stepTotal = rawTotal > 0 ? rawTotal : 5
        let badge = "\(stepDone)/\(stepTotal)"
        let prog = max(0.18, Double(stepDone) / Double(stepTotal))
        let attrs = TownJobAttributes(
            jobID: sid.isEmpty ? "preview:manual" : "agy:\(sid)",
            title: title,
            kind: "反重力",
            worker: "本机",
            deepLink: sid.isEmpty ? "aitown://agy" : "aitown://agy/c/\(sid)"
        )

        let state: TownJobAttributes.ContentState
        if mode == 1 {
            state = TownJobAttributes.ContentState(
                stage: 2,
                started: Date().addingTimeInterval(-84),
                note: "已交付",
                progress: 1.0,
                stepBadge: "完成",
                resultSummary: firstConv?["resultSummary"].string ?? "全套 7 款小组件与灵动岛重构已交付，支持原位已阅与听播报",
                durationText: "1m24s"
            )
        } else if mode == 2 {
            state = TownJobAttributes.ContentState(
                stage: 1,
                started: Date().addingTimeInterval(-42),
                note: "等待你确认 OTA 发布版本号与目标设备",
                progress: prog,
                stepBadge: badge,
                parallelCount: 2,
                stageTag: "等你确认",
                waitingConfirm: true
            )
        } else {
            state = TownJobAttributes.ContentState(
                stage: 1,
                started: Date().addingTimeInterval(-26),
                note: focus,
                progress: prog,
                stepBadge: badge,
                parallelCount: max(1, store.widgetSnapshot["runningConvs"].int),
                stageTag: firstConv?["stageTag"].string ?? "改写代码",
                waitingConfirm: false
            )
        }

        do {
            _ = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(300)),
                pushType: nil
            )
            return true
        } catch {
            return false
        }
    }

    static func endAllActivities() {
        for a in Activity<TownJobAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
