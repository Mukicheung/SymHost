import AppIntents
import Foundation
import Security
import SwiftUI
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - 主工程与 AITownWidget 小组件共享存储与并发极速网关桥

enum TownShared {
    static let accessGroup = "com.example.aitown.shared"
    static let service = "com.example.aitown.widget-bridge"

    /// 真机环境下动态探测当前签名的 `<10位TeamID>.`（AppIdentifierPrefix）前缀并拼接到 `accessGroup`，避免 `securityd` 返回 `-34018` 导致主包与 Widget 隔离
    static let resolvedAccessGroup: String = {
        #if targetEnvironment(simulator)
        return accessGroup
        #else
        let probeAccount = "__aitown_prefix_probe__"
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: probeAccount,
        ]
        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            var add = baseQuery
            add[kSecValueData as String] = Data([0x01])
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecReturnAttributes as String] = true
            status = SecItemAdd(add as CFDictionary, &item)
            if status == errSecSuccess && item == nil {
                status = SecItemCopyMatching(query as CFDictionary, &item)
            }
        }
        if status == errSecSuccess,
           let attrs = item as? [String: Any],
           let rawGroup = attrs[kSecAttrAccessGroup as String] as? String,
           let dotIdx = rawGroup.firstIndex(of: ".") {
            let prefix = String(rawGroup[...dotIdx])
            if !prefix.isEmpty && !accessGroup.hasPrefix(prefix) {
                return prefix + accessGroup
            }
        }
        return accessGroup
        #endif
    }()
    private static let simSnapshotPath = "/tmp/com.example.aitown.widget-snapshot.json"
    private static let simAuthPath = "/tmp/com.example.aitown.widget-auth.json"
    static let simUIStatePath = "/tmp/com.example.aitown.widget-ui.json"

    static let toggleSpeechNotification = Notification.Name("aitown.intent.toggleSpeech")
    static let skipSpeechNotification = Notification.Name("aitown.intent.skipSpeechForward")
    static let stopSpeechNotification = Notification.Name("aitown.intent.stopSpeech")
    static let cycleSpeechRateNotification = Notification.Name("aitown.intent.cycleSpeechRate")
    static let widgetRefreshedNotification = Notification.Name("aitown.intent.widgetRefreshed")
    static let acknowledgeConvNotification = Notification.Name("aitown.intent.acknowledgeConv")

    struct AuthBridge: Codable, Sendable {
        var token: String
        var lanURL: String
        var publicURL: String
    }

    static func saveData(_ data: Data, account: String, simPath: String) {
        #if targetEnvironment(simulator)
        try? data.write(to: URL(fileURLWithPath: simPath), options: .atomic)
        #else
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: resolvedAccessGroup,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess {
            var fallback = base
            fallback.removeValue(forKey: kSecAttrAccessGroup as String)
            SecItemDelete(fallback as CFDictionary)
            fallback[kSecValueData as String] = data
            fallback[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(fallback as CFDictionary, nil)
        }
        #endif
    }

    static func loadData(account: String, simPath: String) -> Data? {
        #if targetEnvironment(simulator)
        return try? Data(contentsOf: URL(fileURLWithPath: simPath))
        #else
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: resolvedAccessGroup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data {
            return d
        }
        var fallback = q
        fallback.removeValue(forKey: kSecAttrAccessGroup as String)
        guard SecItemCopyMatching(fallback as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return d
        #endif
    }

    static func saveAuth(token: String?, publicURL: String) {
        guard let token, !token.isEmpty else { return }
        #if targetEnvironment(simulator)
        let lan = "http://127.0.0.1:8886"
        #else
        let lan = (UserDefaults.standard.string(forKey: "lanServer") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        #endif
        let pub = publicURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let obj = AuthBridge(token: token, lanURL: lan, publicURL: pub)
        if let d = try? JSONEncoder().encode(obj) {
            saveData(d, account: "auth", simPath: simAuthPath)
        }
    }

    static func loadAuth() -> AuthBridge? {
        guard let d = loadData(account: "auth", simPath: simAuthPath) else { return nil }
        return try? JSONDecoder().decode(AuthBridge.self, from: d)
    }

    static var snapshotSimPath: String { simSnapshotPath }

    private static func candidateGatewayURLs(path: String, auth: AuthBridge) -> [URL] {
        var urls: [URL] = []
        let lanBase = auth.lanURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !lanBase.isEmpty, let u1 = URL(string: lanBase + path) {
            urls.append(u1)
        }
        let pubBase = auth.publicURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !pubBase.isEmpty, pubBase != lanBase, let uPub = URL(string: pubBase + path) {
            urls.append(uPub)
        }
        return urls
    }

    /// 小组件与灵动岛进程直写网关（局域网 160ms 领先 + 公网并发兜底，用于原位「已阅」消点）
    @discardableResult
    static func postGateway(path: String, body: [String: Any]) async -> Bool {
        guard let auth = loadAuth(), !auth.token.isEmpty else { return false }
        let urls = candidateGatewayURLs(path: path, auth: auth)
        guard !urls.isEmpty, let payload = try? JSONSerialization.data(withJSONObject: body) else { return false }
        let token = auth.token

        return await withTaskGroup(of: Bool.self) { group in
            for (idx, url) in urls.enumerated() {
                group.addTask {
                    if idx > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(idx) * 160_000_000)
                        if Task.isCancelled { return false }
                    }
                    let cfg = URLSessionConfiguration.ephemeral
                    cfg.timeoutIntervalForRequest = idx == 0 ? 1.4 : 3.0
                    cfg.timeoutIntervalForResource = 3.4
                    let session = URLSession(configuration: cfg)
                    var req = URLRequest(url: url)
                    req.httpMethod = "POST"
                    req.httpBody = payload
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    if let (_, resp) = try? await session.data(for: req),
                       let code = (resp as? HTTPURLResponse)?.statusCode,
                       (200..<300).contains(code) {
                        return true
                    }
                    return false
                }
            }
            for await ok in group {
                if ok {
                    group.cancelAll()
                    return true
                }
            }
            return false
        }
    }

    /// 局域网与公网网关并发错峰竞速拉取完整小组件快照（含官方双池配额、横屏审片与多机数值负载）
    static func fetchFreshSnapshot() async -> TownSnapshot? {
        guard let auth = loadAuth(), !auth.token.isEmpty else { return nil }
        let base = TownSnapshot.load() ?? .empty
        let urls = candidateGatewayURLs(path: "/api/widget/snapshot", auth: auth)
        guard !urls.isEmpty else { return nil }

        let token = auth.token
        let winningData: Data? = await withTaskGroup(of: Data?.self) { group in
            for (idx, url) in urls.enumerated() {
                group.addTask {
                    if idx > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(idx) * 160_000_000)
                        if Task.isCancelled { return nil }
                    }
                    let cfg = URLSessionConfiguration.ephemeral
                    cfg.timeoutIntervalForRequest = idx == 0 ? 1.5 : 3.3
                    cfg.timeoutIntervalForResource = 3.8
                    let session = URLSession(configuration: cfg)
                    var req = URLRequest(url: url)
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    if let (data, resp) = try? await session.data(for: req),
                       (resp as? HTTPURLResponse)?.statusCode == 200 {
                        return data
                    }
                    return nil
                }
            }
            for await candidate in group {
                if let valid = candidate {
                    group.cancelAll()
                    return valid
                }
            }
            return nil
        }

        guard let data = winningData,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["ok"] as? Bool) == true else {
            return nil
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoFallback = ISO8601DateFormatter()
        let parseISO: (Any?) -> Date? = { raw in
            guard let s = raw as? String, !s.isEmpty else { return nil }
            return iso.date(from: s) ?? isoFallback.date(from: s)
        }
        let numDouble: (Any?) -> Double? = { raw in
            if let d = raw as? Double { return d }
            if let i = raw as? Int { return Double(i) }
            if let n = raw as? NSNumber { return n.doubleValue }
            return nil
        }

        var next = base
        if let rc = obj["runningConvs"] as? Int { next.runningCount = max(rc, 0) }
        if let uc = obj["unreadCount"] as? Int { next.unreadCount = max(uc, 0) }
        if let tr = obj["toReviewCount"] as? Int { next.toReviewCount = max(tr, 0) }
        if let wc = obj["waitingCount"] as? Int { next.waiting = max(wc, 0) }
        if let ti = obj["topIssue"] as? String { next.topIssue = ti }
        if let tp = obj["topIsProblem"] as? Bool { next.topIsProblem = tp }
        if let mo = obj["machinesOnline"] as? Int { next.machinesOnline = mo }
        if let mt = obj["machinesTotal"] as? Int, mt > 0 { next.machinesTotal = mt }
        if let tt = obj["todayTokensText"] as? String, !tt.isEmpty { next.todayTokensText = tt }
        if let ct = obj["todayCostText"] as? String { next.todayCostText = ct }
        if let pl = obj["planLabel"] as? String, !pl.isEmpty { next.planLabel = pl }
        if let nt = obj["nextTime"] as? String { next.nextTime = nt }
        if let nn = obj["nextName"] as? String { next.nextName = nn }

        if let q = obj["quota"] as? [String: Any] {
            if let pl = q["plan"] as? String, !pl.isEmpty { next.planLabel = pl }
            if let fRem = numDouble(q["fiveRemainingPct"]) {
                next.quotaFiveRemaining = max(0, min(100, fRem))
                next.quotaFive = max(0, min(100, 100 - fRem))
            }
            if let fUsed = numDouble(q["fiveUsedPct"]) { next.quotaFive = max(0, min(100, fUsed)) }
            next.quotaFiveReset = parseISO(q["fiveResetAt"])
            if let wRem = numDouble(q["weeklyRemainingPct"]) {
                next.quotaWeeklyRemaining = max(0, min(100, wRem))
                next.quotaWeekly = max(0, min(100, 100 - wRem))
            }
            if let wUsed = numDouble(q["weeklyUsedPct"]) { next.quotaWeekly = max(0, min(100, wUsed)) }
            next.quotaWeeklyReset = parseISO(q["weeklyResetAt"])
            if let rRem = numDouble(q["rescueRemainingPct"]) {
                next.quotaRescueRemaining = max(0, min(100, rRem))
            }
        }

        if let ff = obj["ffReview"] as? [String: Any] {
            next.ffPendingCount = max(0, (ff["pendingCount"] as? Int) ?? 0)
            next.ffModifyingCount = max(0, (ff["modifyingCount"] as? Int) ?? 0)
            next.ffUploadingCount = max(0, (ff["uploadingCount"] as? Int) ?? 0)
            next.ffOpenCommentsTotal = max(0, (ff["openCommentsTotal"] as? Int) ?? 0)
            next.svPendingCount = max(0, (ff["svPendingCount"] as? Int) ?? 0)
            if let rawTop = ff["topProjects"] as? [[String: Any]] {
                next.ffItems = rawTop.prefix(2).compactMap { item in
                    guard let tok = item["shareToken"] as? String, !tok.isEmpty else { return nil }
                    return TownSnapshot.FFItem(
                        shareToken: tok,
                        title: (item["title"] as? String) ?? "成片审阅",
                        versionLabel: (item["versionLabel"] as? String) ?? "V1",
                        state: (item["state"] as? String) ?? "pending",
                        openCommentCount: max(0, (item["openCommentCount"] as? Int) ?? 0)
                    )
                }
            }
        }

        if let rawHosts = obj["hosts"] as? [[String: Any]], !rawHosts.isEmpty {
            next.hosts = rawHosts.compactMap { h in
                guard let id = h["id"] as? String else { return nil }
                let metric = (h["metric"] as? String) ?? "待命"
                let load = (h["loadPct"] as? Int) ?? TownSnapshot.HostItem.parsePct(from: metric)
                return TownSnapshot.HostItem(
                    id: id,
                    name: (h["name"] as? String) ?? id,
                    online: (h["online"] as? Bool) ?? false,
                    metric: metric,
                    loadPct: max(0, min(100, load)),
                    memPct: max(0, min(100, (h["memPct"] as? Int) ?? 0)),
                    busy: (h["busy"] as? Bool) ?? (load >= 35),
                    taskTag: (h["taskTag"] as? String) ?? ""
                )
            }
        }

        if let rawConvs = obj["conversations"] as? [[String: Any]] {
            next.conversations = rawConvs.prefix(5).compactMap { d in
                guard let id = d["id"] as? String else { return nil }
                let running = (d["running"] as? Bool) ?? false
                let answered = (d["answered"] as? Bool) ?? false
                let focus = (d["focus"] as? String) ?? ""
                return TownSnapshot.ConvItem(
                    id: id,
                    title: (d["title"] as? String) ?? "对话",
                    running: running,
                    answered: answered,
                    focus: focus,
                    stepDone: (d["stepDone"] as? Int) ?? 0,
                    stepTotal: (d["stepTotal"] as? Int) ?? 0,
                    timeNote: (d["timeNote"] as? String) ?? (running ? "运行中" : (answered ? "新回复" : "")),
                    turnStartedAt: parseISO(d["turnStartedAt"]),
                    stageTag: (d["stageTag"] as? String) ?? "",
                    waitingConfirm: (d["waitingConfirm"] as? Bool) ?? false,
                    subTaskCount: (d["subTaskCount"] as? Int) ?? 0,
                    resultSummary: (d["resultSummary"] as? String) ?? focus
                )
            }
        }

        next.demo = false
        next.updated = Date()
        next.save()
        return next
    }
}

// MARK: - 跨进程桌面小组件原位交互状态（共享 Keychain 存储，无需额外 App Group Profile）

struct TownWidgetUIState: Codable, Equatable, Sendable {
    /// 中号小组件右栏分页：0 对话实况 · 1 配额与审片
    var mediumTab: Int = 0
    /// 大号小组件中段视图：0 全屋总览（配额+审片+双会话） · 1 深度对话列表（3 条会话）
    var largeTab: Int = 0
    /// 小号小组件多任务焦点轮换游标
    var smallFocusOffset: Int = 0
    /// 原位点击「已阅」后的乐观消点缓存（convID -> 标记时间戳，10 分钟自动过期）
    var optimisticReadAt: [String: TimeInterval] = [:]

    static func load() -> TownWidgetUIState {
        guard let d = TownShared.loadData(account: "widget_ui", simPath: TownShared.simUIStatePath),
              var decoded = try? JSONDecoder().decode(TownWidgetUIState.self, from: d) else {
            return TownWidgetUIState()
        }
        decoded.pruneExpired()
        return decoded
    }

    func save() {
        var copy = self
        copy.pruneExpired()
        if let d = try? JSONEncoder().encode(copy) {
            TownShared.saveData(d, account: "widget_ui", simPath: TownShared.simUIStatePath)
        }
    }

    mutating func pruneExpired(now: TimeInterval = Date().timeIntervalSince1970) {
        optimisticReadAt = optimisticReadAt.filter { now - $0.value < 600 }
    }

    func isOptimisticallyRead(_ convID: String, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        guard let ts = optimisticReadAt[convID] else { return false }
        return now - ts < 600
    }
}

// MARK: - 小组件共享数据结构（覆盖桌面 4 款 + 锁屏 3 款，100% 向后兼容旧缓存解码）

struct TownSnapshot: Codable, Equatable, Sendable {
    struct ConvItem: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var running: Bool
        var answered: Bool = false
        var focus: String
        var stepDone: Int
        var stepTotal: Int
        var timeNote: String
        var turnStartedAt: Date? = nil
        var stageTag: String = ""
        var waitingConfirm: Bool = false
        var subTaskCount: Int = 0
        var resultSummary: String = ""

        init(
            id: String,
            title: String,
            running: Bool,
            answered: Bool = false,
            focus: String,
            stepDone: Int,
            stepTotal: Int,
            timeNote: String,
            turnStartedAt: Date? = nil,
            stageTag: String = "",
            waitingConfirm: Bool = false,
            subTaskCount: Int = 0,
            resultSummary: String = ""
        ) {
            self.id = id
            self.title = title
            self.running = running
            self.answered = answered
            self.focus = focus
            self.stepDone = stepDone
            self.stepTotal = stepTotal
            self.timeNote = timeNote
            self.turnStartedAt = turnStartedAt
            self.stageTag = stageTag
            self.waitingConfirm = waitingConfirm
            self.subTaskCount = subTaskCount
            self.resultSummary = resultSummary.isEmpty ? focus : resultSummary
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, running, answered, focus, stepDone, stepTotal, timeNote, turnStartedAt
            case stageTag, waitingConfirm, subTaskCount, resultSummary
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "对话"
            running = (try? c.decodeIfPresent(Bool.self, forKey: .running)) ?? false
            answered = (try? c.decodeIfPresent(Bool.self, forKey: .answered)) ?? false
            let f = (try? c.decodeIfPresent(String.self, forKey: .focus)) ?? ""
            focus = f
            stepDone = (try? c.decodeIfPresent(Int.self, forKey: .stepDone)) ?? 0
            stepTotal = (try? c.decodeIfPresent(Int.self, forKey: .stepTotal)) ?? 0
            timeNote = (try? c.decodeIfPresent(String.self, forKey: .timeNote)) ?? ""
            turnStartedAt = try? c.decodeIfPresent(Date.self, forKey: .turnStartedAt)
            stageTag = (try? c.decodeIfPresent(String.self, forKey: .stageTag)) ?? ""
            waitingConfirm = (try? c.decodeIfPresent(Bool.self, forKey: .waitingConfirm)) ?? false
            subTaskCount = (try? c.decodeIfPresent(Int.self, forKey: .subTaskCount)) ?? 0
            let rs = (try? c.decodeIfPresent(String.self, forKey: .resultSummary)) ?? ""
            resultSummary = rs.isEmpty ? f : rs
        }
    }

    struct HostItem: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var name: String
        var online: Bool
        var metric: String
        var loadPct: Int = 0
        var memPct: Int = 0
        var busy: Bool = false
        var taskTag: String = ""

        init(
            id: String,
            name: String,
            online: Bool,
            metric: String,
            loadPct: Int? = nil,
            memPct: Int = 0,
            busy: Bool = false,
            taskTag: String = ""
        ) {
            self.id = id
            self.name = name
            self.online = online
            self.metric = metric
            let resolvedLoad = loadPct ?? Self.parsePct(from: metric)
            self.loadPct = max(0, min(100, resolvedLoad))
            self.memPct = max(0, min(100, memPct))
            self.busy = busy || resolvedLoad >= 35
            self.taskTag = taskTag
        }

        static func parsePct(from metric: String) -> Int {
            let digits = metric.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            if let v = Int(digits), metric.contains("%") { return max(0, min(100, v)) }
            return 0
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, online, metric, loadPct, memPct, busy, taskTag
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
            online = (try? c.decodeIfPresent(Bool.self, forKey: .online)) ?? false
            let m = (try? c.decodeIfPresent(String.self, forKey: .metric)) ?? "待命"
            metric = m
            let parsed = Self.parsePct(from: m)
            loadPct = (try? c.decodeIfPresent(Int.self, forKey: .loadPct)) ?? parsed
            memPct = (try? c.decodeIfPresent(Int.self, forKey: .memPct)) ?? 0
            busy = (try? c.decodeIfPresent(Bool.self, forKey: .busy)) ?? (parsed >= 35)
            taskTag = (try? c.decodeIfPresent(String.self, forKey: .taskTag)) ?? ""
        }
    }

    struct FFItem: Codable, Equatable, Identifiable, Sendable {
        var id: String { shareToken }
        var shareToken: String
        var title: String
        var versionLabel: String
        /// "uploading" | "pending" | "modifying" | "approved"
        var state: String
        var openCommentCount: Int = 0
    }

    var waiting: Int
    var unreadCount: Int = 0
    var toReviewCount: Int
    var topIssue: String
    var topIsProblem: Bool
    var quotaWeekly: Double?
    var quotaFive: Double?
    var todayTokensText: String
    var todayCostText: String
    var machinesOnline: Int
    var machinesTotal: Int
    var conversations: [ConvItem]
    var hosts: [HostItem]
    var nextTime: String
    var nextName: String
    var runningCount: Int
    var demo: Bool
    var updated: Date

    // 订阅配额看板与视频审片直达实时字段
    var planLabel: String = "订阅配额"
    var quotaFiveRemaining: Double? = nil
    var quotaFiveReset: Date? = nil
    var quotaWeeklyRemaining: Double? = nil
    var quotaWeeklyReset: Date? = nil
    var quotaRescueRemaining: Double? = nil

    var ffPendingCount: Int = 0
    var ffModifyingCount: Int = 0
    var ffUploadingCount: Int = 0
    var ffOpenCommentsTotal: Int = 0
    var svPendingCount: Int = 0
    var ffItems: [FFItem] = []

    init(
        waiting: Int,
        unreadCount: Int = 0,
        toReviewCount: Int,
        topIssue: String,
        topIsProblem: Bool,
        quotaWeekly: Double?,
        quotaFive: Double?,
        todayTokensText: String,
        todayCostText: String,
        machinesOnline: Int,
        machinesTotal: Int,
        conversations: [ConvItem],
        hosts: [HostItem],
        nextTime: String,
        nextName: String,
        runningCount: Int,
        demo: Bool,
        updated: Date,
        planLabel: String = "订阅配额",
        quotaFiveRemaining: Double? = nil,
        quotaFiveReset: Date? = nil,
        quotaWeeklyRemaining: Double? = nil,
        quotaWeeklyReset: Date? = nil,
        quotaRescueRemaining: Double? = nil,
        ffPendingCount: Int = 0,
        ffModifyingCount: Int = 0,
        ffUploadingCount: Int = 0,
        ffOpenCommentsTotal: Int = 0,
        svPendingCount: Int = 0,
        ffItems: [FFItem] = []
    ) {
        self.waiting = waiting
        self.unreadCount = unreadCount
        self.toReviewCount = toReviewCount
        self.topIssue = topIssue
        self.topIsProblem = topIsProblem
        self.quotaWeekly = quotaWeekly
        self.quotaFive = quotaFive
        self.todayTokensText = todayTokensText
        self.todayCostText = todayCostText
        self.machinesOnline = machinesOnline
        self.machinesTotal = machinesTotal
        self.conversations = conversations
        self.hosts = hosts
        self.nextTime = nextTime
        self.nextName = nextName
        self.runningCount = runningCount
        self.demo = demo
        self.updated = updated
        self.planLabel = planLabel
        self.quotaFiveRemaining = quotaFiveRemaining
        self.quotaFiveReset = quotaFiveReset
        self.quotaWeeklyRemaining = quotaWeeklyRemaining
        self.quotaWeeklyReset = quotaWeeklyReset
        self.quotaRescueRemaining = quotaRescueRemaining
        self.ffPendingCount = ffPendingCount
        self.ffModifyingCount = ffModifyingCount
        self.ffUploadingCount = ffUploadingCount
        self.ffOpenCommentsTotal = ffOpenCommentsTotal
        self.svPendingCount = svPendingCount
        self.ffItems = ffItems
    }

    private enum CodingKeys: String, CodingKey {
        case waiting, unreadCount, toReviewCount, topIssue, topIsProblem
        case quotaWeekly, quotaFive, todayTokensText, todayCostText
        case machinesOnline, machinesTotal, conversations, hosts
        case nextTime, nextName, runningCount, demo, updated
        case planLabel, quotaFiveRemaining, quotaFiveReset, quotaWeeklyRemaining, quotaWeeklyReset, quotaRescueRemaining
        case ffPendingCount, ffModifyingCount, ffUploadingCount, ffOpenCommentsTotal, svPendingCount, ffItems
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        waiting = (try? c.decodeIfPresent(Int.self, forKey: .waiting)) ?? 0
        unreadCount = (try? c.decodeIfPresent(Int.self, forKey: .unreadCount)) ?? 0
        toReviewCount = (try? c.decodeIfPresent(Int.self, forKey: .toReviewCount)) ?? 0
        topIssue = (try? c.decodeIfPresent(String.self, forKey: .topIssue)) ?? ""
        topIsProblem = (try? c.decodeIfPresent(Bool.self, forKey: .topIsProblem)) ?? false
        quotaWeekly = try? c.decodeIfPresent(Double.self, forKey: .quotaWeekly)
        quotaFive = try? c.decodeIfPresent(Double.self, forKey: .quotaFive)
        todayTokensText = (try? c.decodeIfPresent(String.self, forKey: .todayTokensText)) ?? "0"
        todayCostText = (try? c.decodeIfPresent(String.self, forKey: .todayCostText)) ?? ""
        machinesOnline = (try? c.decodeIfPresent(Int.self, forKey: .machinesOnline)) ?? 1
        machinesTotal = (try? c.decodeIfPresent(Int.self, forKey: .machinesTotal)) ?? 1
        conversations = (try? c.decodeIfPresent([ConvItem].self, forKey: .conversations)) ?? []
        hosts = (try? c.decodeIfPresent([HostItem].self, forKey: .hosts)) ?? TownSnapshot.empty.hosts
        nextTime = (try? c.decodeIfPresent(String.self, forKey: .nextTime)) ?? ""
        nextName = (try? c.decodeIfPresent(String.self, forKey: .nextName)) ?? ""
        runningCount = (try? c.decodeIfPresent(Int.self, forKey: .runningCount)) ?? 0
        demo = (try? c.decodeIfPresent(Bool.self, forKey: .demo)) ?? false
        updated = (try? c.decodeIfPresent(Date.self, forKey: .updated)) ?? .distantPast
        planLabel = (try? c.decodeIfPresent(String.self, forKey: .planLabel)) ?? "订阅配额"
        quotaFiveRemaining = try? c.decodeIfPresent(Double.self, forKey: .quotaFiveRemaining)
        quotaFiveReset = try? c.decodeIfPresent(Date.self, forKey: .quotaFiveReset)
        quotaWeeklyRemaining = try? c.decodeIfPresent(Double.self, forKey: .quotaWeeklyRemaining)
        quotaWeeklyReset = try? c.decodeIfPresent(Date.self, forKey: .quotaWeeklyReset)
        quotaRescueRemaining = try? c.decodeIfPresent(Double.self, forKey: .quotaRescueRemaining)
        ffPendingCount = (try? c.decodeIfPresent(Int.self, forKey: .ffPendingCount)) ?? 0
        ffModifyingCount = (try? c.decodeIfPresent(Int.self, forKey: .ffModifyingCount)) ?? 0
        ffUploadingCount = (try? c.decodeIfPresent(Int.self, forKey: .ffUploadingCount)) ?? 0
        ffOpenCommentsTotal = (try? c.decodeIfPresent(Int.self, forKey: .ffOpenCommentsTotal)) ?? 0
        svPendingCount = (try? c.decodeIfPresent(Int.self, forKey: .svPendingCount)) ?? 0
        ffItems = (try? c.decodeIfPresent([FFItem].self, forKey: .ffItems)) ?? []
    }

    static let placeholder = TownSnapshot(
        waiting: 0,
        unreadCount: 1,
        toReviewCount: 2,
        topIssue: "",
        topIsProblem: false,
        quotaWeekly: 9,
        quotaFive: 16,
        todayTokensText: "2,640 万",
        todayCostText: "¥138",
        machinesOnline: 4,
        machinesTotal: 4,
        conversations: [
            ConvItem(
                id: "demo-1",
                title: "AI 小镇灵动岛与小组件重构",
                running: true,
                answered: false,
                focus: "正在合成深邃宝石染色与分段步骤轨道",
                stepDone: 3,
                stepTotal: 5,
                timeNote: "运行中",
                turnStartedAt: Date().addingTimeInterval(-95),
                stageTag: "改写代码",
                resultSummary: "正在合成深邃宝石染色与分段步骤轨道"
            ),
            ConvItem(
                id: "demo-2",
                title: "REST API 分页与缓存重构",
                running: false,
                answered: true,
                focus: "已完成游标分页接口重构与集成测试回归",
                stepDone: 4,
                stepTotal: 4,
                timeNote: "新回复",
                resultSummary: "已完成游标分页接口重构与集成测试回归"
            ),
            ConvItem(
                id: "demo-3",
                title: "深色主题组件库样式适配",
                running: false,
                answered: false,
                focus: "全部 18 个通用控件对比度与焦点态校验通过",
                stepDone: 0,
                stepTotal: 0,
                timeNote: "12分钟前",
                resultSummary: "全部 18 个通用控件对比度与焦点态校验通过"
            ),
        ],
        hosts: [
            HostItem(id: "local", name: "Dev Workstation", online: true, metric: "CPU 18%", loadPct: 18, memPct: 45, busy: true, taskTag: "跑 1 项任务"),
            HostItem(id: "linux-box", name: "Linux Build Node", online: true, metric: "CPU 11%", loadPct: 11, memPct: 38, busy: false, taskTag: "持续集成"),
        ],
        nextTime: "13:30",
        nextName: "本地快照归档",
        runningCount: 1,
        demo: true,
        updated: Date(),
        planLabel: "订阅配额",
        quotaFiveRemaining: 84,
        quotaFiveReset: Date().addingTimeInterval(2 * 3600 + 14 * 60),
        quotaWeeklyRemaining: 91,
        quotaWeeklyReset: Date().addingTimeInterval(4 * 86400),
        quotaRescueRemaining: 100,
        ffPendingCount: 2,
        ffModifyingCount: 1,
        ffUploadingCount: 0,
        ffOpenCommentsTotal: 5,
        svPendingCount: 0,
        ffItems: [
            FFItem(shareToken: "demo-ff-1", title: "产品功能演示样片", versionLabel: "V2", state: "pending", openCommentCount: 0),
            FFItem(shareToken: "demo-ff-2", title: "发布会开场短片", versionLabel: "V1", state: "modifying", openCommentCount: 5),
        ]
    )

    static let empty = TownSnapshot(
        waiting: 0,
        unreadCount: 0,
        toReviewCount: 0,
        topIssue: "",
        topIsProblem: false,
        quotaWeekly: nil,
        quotaFive: nil,
        todayTokensText: "0",
        todayCostText: "",
        machinesOnline: 1,
        machinesTotal: 1,
        conversations: [],
        hosts: [
            HostItem(id: "local", name: "本机", online: true, metric: "在线", loadPct: 8, taskTag: "本机在线"),
        ],
        nextTime: "",
        nextName: "",
        runningCount: 0,
        demo: false,
        updated: .distantPast
    )

    /// 窗口过期自愈：一旦超过 5h 重置时间，即使未联网刷新也立即显示 100% 剩余
    var effectiveFiveRemaining: Double? {
        if let r = quotaFiveReset, r <= Date() { return 100.0 }
        if let rem = quotaFiveRemaining { return max(0, min(100, rem)) }
        if let used = quotaFive { return max(0, min(100, 100.0 - used)) }
        return nil
    }

    var effectiveWeeklyRemaining: Double? {
        if let r = quotaWeeklyReset, r <= Date() { return 100.0 }
        if let rem = quotaWeeklyRemaining { return max(0, min(100, rem)) }
        if let used = quotaWeekly { return max(0, min(100, 100.0 - used)) }
        return nil
    }

    var fiveResetCountdownText: String {
        guard let rst = quotaFiveReset else { return "" }
        let sec = Int(rst.timeIntervalSinceNow)
        if sec <= 0 { return "已回满" }
        let h = sec / 3600
        let m = (sec % 3600) / 60
        if h > 0 { return "\(h)h\(String(format: "%02d", m))m 回满" }
        return "\(max(1, m))m 回满"
    }

    /// 叠加本地原位交互「已阅」乐观状态，点下瞬间 < 5ms 消掉未读气泡
    func applying(uiState: TownWidgetUIState) -> TownSnapshot {
        guard !uiState.optimisticReadAt.isEmpty else { return self }
        var copy = self
        var cleared = 0
        for idx in copy.conversations.indices {
            if copy.conversations[idx].answered && uiState.isOptimisticallyRead(copy.conversations[idx].id) {
                copy.conversations[idx].answered = false
                if copy.conversations[idx].timeNote == "新回复" {
                    copy.conversations[idx].timeNote = "刚刚已阅"
                }
                cleared += 1
            }
        }
        if cleared > 0 {
            copy.unreadCount = max(copy.conversations.filter(\.answered).count, copy.unreadCount - cleared)
        }
        return copy
    }

    func sameContent(as o: TownSnapshot) -> Bool {
        var a = self, b = o
        a.updated = .distantPast
        b.updated = .distantPast
        a.quotaFiveReset = nil
        b.quotaFiveReset = nil
        a.quotaWeeklyReset = nil
        b.quotaWeeklyReset = nil
        for i in a.conversations.indices { a.conversations[i].turnStartedAt = nil }
        for i in b.conversations.indices { b.conversations[i].turnStartedAt = nil }
        return a == b
    }

    static func load() -> TownSnapshot? {
        guard let d = TownShared.loadData(account: "snapshot", simPath: TownShared.snapshotSimPath) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(TownSnapshot.self, from: d)
    }

    func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        if let d = try? enc.encode(self) {
            TownShared.saveData(d, account: "snapshot", simPath: TownShared.snapshotSimPath)
        }
    }
}

// MARK: - 共享光学分段步骤胶囊轨道（灵动岛、锁屏、桌面小组件与 App 总控预览统一使用）

struct SegmentedStepTrack: View {
    var done: Int
    var total: Int
    var continuousProgress: Double? = nil
    var activeFill: Color
    var currentGlow: Color
    var trackFill: Color
    var isRunning: Bool = true
    var height: CGFloat = 5

    var body: some View {
        if total >= 2 && total <= 10 {
            HStack(spacing: 3.5) {
                ForEach(0..<total, id: \.self) { idx in
                    Capsule(style: .continuous)
                        .fill(segmentColor(for: idx))
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                }
            }
            .frame(height: height)
        } else {
            let pct = min(max(continuousProgress ?? (total > 0 ? Double(done) / Double(total) : 0.14), 0.06), 1.0)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous).fill(trackFill)
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [activeFill, currentGlow],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(height * 1.8, g.size.width * pct))
                }
            }
            .frame(height: height)
        }
    }

    private func segmentColor(for idx: Int) -> Color {
        if idx < done {
            return activeFill
        } else if idx == done && isRunning {
            return currentGlow.opacity(0.56)
        } else {
            return trackFill
        }
    }
}

// MARK: - 桌面小组件与灵动岛原生交互 AppIntents（零启动原位切页、一键已阅消点、多任务轮换与播控）

struct RefreshTownWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新 AI 小镇实况"
    static let description = IntentDescription("立即向网关同步最新对话进度、双池配额、审片状态与主机负载。")

    func perform() async throws -> some IntentResult {
        _ = await TownShared.fetchFreshSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
        await MainActor.run {
            NotificationCenter.default.post(name: TownShared.widgetRefreshedNotification, object: nil)
        }
        return .result()
    }
}

struct SwitchWidgetTabIntent: AppIntent {
    static let title: LocalizedStringResource = "切换小组件面板"
    static let openAppWhenRun: Bool = false

    @Parameter(title: "组件尺寸")
    var family: String

    @Parameter(title: "页签序号")
    var tab: Int

    init() {
        self.family = "medium"
        self.tab = 0
    }

    init(family: String, tab: Int) {
        self.family = family
        self.tab = tab
    }

    func perform() async throws -> some IntentResult {
        var ui = TownWidgetUIState.load()
        if family == "large" {
            ui.largeTab = tab
            ui.save()
            WidgetCenter.shared.reloadTimelines(ofKind: "town.large")
        } else {
            ui.mediumTab = tab
            ui.save()
            WidgetCenter.shared.reloadTimelines(ofKind: "town.medium")
        }
        return .result()
    }
}

struct CycleSmallFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "切换小号组件焦点任务"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        var ui = TownWidgetUIState.load()
        ui.smallFocusOffset = (ui.smallFocusOffset + 1) % 12
        ui.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "town.small")
        return .result()
    }
}

struct MarkConvReadIntent: AppIntent {
    static let title: LocalizedStringResource = "原位标记回复已阅"
    static let openAppWhenRun: Bool = false

    @Parameter(title: "会话 ID")
    var convID: String

    init() {
        self.convID = ""
    }

    init(convID: String) {
        self.convID = convID
    }

    func perform() async throws -> some IntentResult {
        let cid = convID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else { return .result() }

        var ui = TownWidgetUIState.load()
        ui.optimisticReadAt[cid] = Date().timeIntervalSince1970
        ui.save()

        if var snap = TownSnapshot.load() {
            snap = snap.applying(uiState: ui)
            snap.save()
        }
        WidgetCenter.shared.reloadAllTimelines()

        await MainActor.run {
            NotificationCenter.default.post(name: TownShared.acknowledgeConvNotification, object: cid)
        }
        _ = await TownShared.postGateway(path: "/api/agy-native/read", body: ["id": cid, "unread": false])
        return .result()
    }
}

struct MarkAllUnreadConvsIntent: AppIntent {
    static let title: LocalizedStringResource = "一键标记全部未读回复已阅"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        guard var snap = TownSnapshot.load() else { return .result() }
        let unreadIDs = snap.conversations.filter(\.answered).map(\.id)
        guard !unreadIDs.isEmpty else { return .result() }

        var ui = TownWidgetUIState.load()
        let now = Date().timeIntervalSince1970
        for cid in unreadIDs {
            ui.optimisticReadAt[cid] = now
        }
        ui.save()

        snap = snap.applying(uiState: ui)
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()

        await withTaskGroup(of: Void.self) { group in
            for cid in unreadIDs {
                group.addTask {
                    _ = await TownShared.postGateway(path: "/api/agy-native/read", body: ["id": cid, "unread": false])
                }
            }
        }
        return .result()
    }
}

struct ToggleTownSpeechIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "暂停或继续语音播报"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: TownShared.toggleSpeechNotification, object: nil)
        }
        return .result()
    }
}

struct SkipTownSpeechIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "语音快进 15 秒"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: TownShared.skipSpeechNotification, object: nil)
        }
        return .result()
    }
}

struct CycleSpeechRateIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "切换语音朗读倍速"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: TownShared.cycleSpeechRateNotification, object: nil)
        }
        return .result()
    }
}

struct StopTownSpeechIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "停止语音播报并收起灵动岛"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: TownShared.stopSpeechNotification, object: nil)
        }
        #if canImport(ActivityKit)
        for a in Activity<TownJobAttributes>.activities where a.attributes.jobID == "tts:active" {
            await a.end(nil, dismissalPolicy: .immediate)
        }
        #endif
        return .result()
    }
}

struct AcknowledgeLiveJobIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "已阅结果并收起灵动岛"
    static let openAppWhenRun: Bool = false

    @Parameter(title: "任务 ID")
    var jobID: String

    init() {
        self.jobID = ""
    }

    init(jobID: String) {
        self.jobID = jobID
    }

    func perform() async throws -> some IntentResult {
        let targetID = jobID
        if targetID.hasPrefix("agy:") {
            let cid = String(targetID.dropFirst(4))
            var ui = TownWidgetUIState.load()
            ui.optimisticReadAt[cid] = Date().timeIntervalSince1970
            ui.save()
            if var snap = TownSnapshot.load() {
                snap = snap.applying(uiState: ui)
                snap.save()
            }
            WidgetCenter.shared.reloadAllTimelines()
            await MainActor.run {
                NotificationCenter.default.post(name: TownShared.acknowledgeConvNotification, object: cid)
            }
            Task {
                _ = await TownShared.postGateway(path: "/api/agy-native/read", body: ["id": cid, "unread": false])
            }
        }
        #if canImport(ActivityKit)
        for a in Activity<TownJobAttributes>.activities where targetID.isEmpty || a.attributes.jobID == targetID {
            await a.end(nil, dismissalPolicy: .immediate)
        }
        #endif
        return .result()
    }
}

#if canImport(ActivityKit)
/// 灵动岛与锁屏实时活动模型（支持 Antigravity 步骤推理、多路并行徽标、完成真结论与 4 键后台 TTS 语音播控）
struct TownJobAttributes: ActivityAttributes {
    var jobID: String
    var title: String
    var kind: String
    var worker: String
    var deepLink: String

    struct ContentState: Codable, Hashable {
        /// 0 排队 · 1 执行中/朗读中 · 2 已交付 · 3 已暂停
        var stage: Int
        var started: Date
        var note: String
        /// 0...1 真实步骤进度或语音朗读总进度
        var progress: Double?
        /// 紧凑态右侧短徽标（如 "3/5" 或 "0:24/1:39"）
        var stepBadge: String
        var isVoice: Bool = false
        var isPaused: Bool = false
        /// 当前全屋并行运行任务总数（>= 2 时亮出并行徽标）
        var parallelCount: Int = 1
        /// 当前阶段或子代理语义标签（如 "子代理并行" / "改写代码" / "等你确认"）
        var stageTag: String = ""
        /// 是否卡在交互提问等待拍板
        var waitingConfirm: Bool = false
        /// 完成态一句话真实交付结论
        var resultSummary: String = ""
        /// 完成态定格总耗时（如 "1m24s"）
        var durationText: String = ""
        /// 语音朗读倍速标签（如 "1x" / "1.25x" / "1.5x"）
        var rateLabel: String = "1x"

        init(
            stage: Int,
            started: Date,
            note: String,
            progress: Double?,
            stepBadge: String,
            isVoice: Bool = false,
            isPaused: Bool = false,
            parallelCount: Int = 1,
            stageTag: String = "",
            waitingConfirm: Bool = false,
            resultSummary: String = "",
            durationText: String = "",
            rateLabel: String = "1x"
        ) {
            self.stage = stage
            self.started = started
            self.note = note
            self.progress = progress
            self.stepBadge = stepBadge
            self.isVoice = isVoice
            self.isPaused = isPaused
            self.parallelCount = max(1, parallelCount)
            self.stageTag = stageTag
            self.waitingConfirm = waitingConfirm
            self.resultSummary = resultSummary
            self.durationText = durationText
            self.rateLabel = rateLabel
        }

        private enum CodingKeys: String, CodingKey {
            case stage, started, note, progress, stepBadge, isVoice, isPaused
            case parallelCount, stageTag, waitingConfirm, resultSummary, durationText, rateLabel
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            stage = (try? c.decodeIfPresent(Int.self, forKey: .stage)) ?? 1
            started = (try? c.decodeIfPresent(Date.self, forKey: .started)) ?? Date()
            note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
            progress = try? c.decodeIfPresent(Double.self, forKey: .progress)
            stepBadge = (try? c.decodeIfPresent(String.self, forKey: .stepBadge)) ?? ""
            isVoice = (try? c.decodeIfPresent(Bool.self, forKey: .isVoice)) ?? false
            isPaused = (try? c.decodeIfPresent(Bool.self, forKey: .isPaused)) ?? false
            parallelCount = max(1, (try? c.decodeIfPresent(Int.self, forKey: .parallelCount)) ?? 1)
            stageTag = (try? c.decodeIfPresent(String.self, forKey: .stageTag)) ?? ""
            waitingConfirm = (try? c.decodeIfPresent(Bool.self, forKey: .waitingConfirm)) ?? false
            resultSummary = (try? c.decodeIfPresent(String.self, forKey: .resultSummary)) ?? ""
            durationText = (try? c.decodeIfPresent(String.self, forKey: .durationText)) ?? ""
            rateLabel = (try? c.decodeIfPresent(String.self, forKey: .rateLabel)) ?? "1x"
        }
    }
}

extension TownJobAttributes.ContentState {
    var done: Bool { !isVoice && stage >= 2 }
}
#endif
