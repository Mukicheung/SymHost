import Foundation
import Observation
import SwiftUI
import UIKit

/// 「等你处理」里的一条
struct TodoItem: Identifiable, Hashable {
    enum Go: Hashable {
        case approvals, unit(String), capability(String), tickets(String), issue(String), dispatch
    }
    var id: String
    var count: Int?
    var title: String
    var detail: String
    var go: Go
}

@MainActor
@Observable
final class Store {
    // 连接
    var backend: Backend
    var loggedIn: Bool
    var demo: Bool { backend.isDemo && !DemoBackend.fixture }
    var routeName: String { backend.routeName }
    var lastError: String?
    var updatedAt: Date?

    // 小镇
    var machines: [Machine] = []
    var issues: [Issue] = []
    var units: [Unit] = []
    var healthTime: Date?
    var nas: [NAS] = []
    var localDisks: [DiskLine] = []
    var gpuPorts: [String: [(name: String, up: Bool)]] = [:]
    var tickets: [Ticket] = []
    var ticketStages: [String] = []
    var capabilities: [Capability] = []
    var projects: [Project] = []
    var schedule: [ScheduleItem] = []
    var sleep: JSON = .null
    var acctIssues: [String: Issue] = [:]
    var metabot: [FeishuEvent] = []
    var lmd: JSON = .null
    /// 「稍后」的事：id → 到这个时间前不在首页出现
    var snoozed: [String: Date] = (UserDefaults.standard.dictionary(forKey: "snoozed") as? [String: Date]) ?? [:] {
        didSet { UserDefaults.standard.set(snoozed, forKey: "snoozed") }
    }

    /// 轮询到第几轮（短视频一分钟刷一次）
    var pollRound = 0

    // 派活
    var hub: Hub?
    var claudeProjects: [ClaudeProject] = []
    var claudeJobs: [ClaudeJob] = []

    // 会话
    var sessions: [ClaudeSession] = []
    var sessionMachines: [(id: String, name: String, online: Bool)] = []

    // 用量
    var usage: Usage?
    var usageError: String?
    var widgetSnapshot: JSON = .null

    var loading = false
    private var pollTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?

    /// App 里派出去的活：完成时发本机通知
    private var watched: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "watched") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "watched") }
    }
    private var lastStatus: [String: String] = [:]

    static weak var shotStore: Store?

    init() {
        defer { Store.shotStore = self }
        let env = ProcessInfo.processInfo.environment
        if env["AT_RESET"] == "1" {
            Keychain.set(nil, for: "token")
            UserDefaults.standard.removeObject(forKey: "demo")
            UserDefaults.standard.removeObject(forKey: "watched")
            UserDefaults.standard.removeObject(forKey: BubbleTheme.storageKey)
        }
        let wantDemo = env["AT_DEMO"] == "1" || (env["AT_DEMO"] == nil && UserDefaults.standard.bool(forKey: "demo"))
        if wantDemo {
            backend = DemoBackend()
            loggedIn = true
        } else {
            #if DEBUG
            // 只在开发版：测试时直接带令牌进来（不用输密码）
            if let t = env["AT_TOKEN"], !t.isEmpty { Keychain.set(t, for: "token") }
            #endif
            let token = Keychain.get("token")
            let pub = URL(string: UserDefaults.standard.string(forKey: "server") ?? "") ?? LiveBackend.defaultPublic
            backend = LiveBackend(publicURL: pub, token: token)
            loggedIn = token != nil
            if loggedIn {
                hydrateFromDisk()
            }
        }
    }

    /// 冷启动 0.0 秒同步读本地闪存快照，点开图标瞬间展示完整会话与机房状态
    private func hydrateFromDisk() {
        if let j = LocalCache.loadJSON(key: "sessions") {
            sessions = j["sessions"].array.map(ClaudeSession.init).sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
            sessionMachines = j["machines"].array.map { ($0["id"].str, $0["name"].str, $0["online"].bool) }
        }
        if let j = LocalCache.loadJSON(key: "town") { applyTown(j) }
        if let j = LocalCache.loadJSON(key: "live") { applyLive(j) }
        if let j = LocalCache.loadJSON(key: "hub") { hub = Hub(j: j) }
        if let j = LocalCache.loadJSON(key: "usage") { usage = Usage(j: j) }
        if let j = LocalCache.loadJSON(key: "widget_snap") { widgetSnapshot = j }
        if let j = LocalCache.loadJSON(key: "projects_claude") {
            claudeProjects = j["projects"].array.map(ClaudeProject.init)
        }
    }

    /// UI 测试里不弹系统通知授权框
    private var demoNoPrompt: Bool { ProcessInfo.processInfo.environment["AT_NO_NOTIFY_PROMPT"] == "1" }

    var serverAddress: String { (backend as? LiveBackend)?.publicURL.absoluteString ?? LiveBackend.defaultPublic.absoluteString }

    // MARK: 登录

    func login(server: String, password: String) async throws {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = LiveBackend.defaultPublic.absoluteString }
        if !s.contains("://") {
            let lower = s.lowercased()
            let isLocal = lower.hasPrefix("localhost") || lower.hasPrefix("127.") || lower.hasPrefix("192.168.") || lower.hasPrefix("10.") || lower.contains(".local") || lower.contains(":")
            s = (isLocal ? "http://" : "https://") + s
        }
        guard let url = URL(string: s), url.host != nil else { throw BackendError.other("服务器地址不对") }
        let b = LiveBackend(publicURL: url, token: nil)
        let token = try await b.login(password: password, device: UIDevice.current.name)
        Keychain.set(token, for: "token")
        UserDefaults.standard.set(url.absoluteString, forKey: "server")
        if url.scheme == "http" { UserDefaults.standard.set(url.absoluteString, forKey: "lanServer") }
        UserDefaults.standard.set(false, forKey: "demo")
        backend = b
        loggedIn = true
        await refreshAll()
    }

    func enterDemo() {
        UserDefaults.standard.set(true, forKey: "demo")
        FinalFinalStore.shared.projects = []
        FinalFinalStore.shared.error = nil
        backend = DemoBackend()
        loggedIn = true
        Task { await refreshAll() }
    }

    func logout() async {
        if !demo { _ = try? await backend.post(API.logout, [:]) }
        Keychain.set(nil, for: "token")
        UserDefaults.standard.set(false, forKey: "demo")
        LocalCache.clearAll()
        FinalFinalStore.shared.projects = []
        FinalFinalStore.shared.error = nil
        pollTask?.cancel()
        backend = LiveBackend(publicURL: URL(string: serverAddress) ?? LiveBackend.defaultPublic, token: nil)
        loggedIn = false
        clear()
    }

    private func clear() {
        machines = []; issues = []; units = []; nas = []; tickets = []; capabilities = []; projects = []
        schedule = []; hub = nil; sessions = []; usage = nil; claudeJobs = []; claudeProjects = []
    }

    private func handle(_ error: Error) {
        if case BackendError.unauthorized = error {
            Keychain.set(nil, for: "token")
            loggedIn = false
            lastError = BackendError.unauthorized.errorDescription
            return
        }
        lastError = error.localizedDescription
    }

    // MARK: 刷新

    /// 首屏优先：先拉当前栏必需的轻量数据，延迟 1.2s 再错峰拉其余后台栏，彻底告别启动瞬间 12 路并发抢占主线程
    func refreshActiveFirst(activeTab: RootView.Tab) async {
        switch activeTab {
        case .sessions:
            await loadWidgetSnapshot()
        case .studio:
            async let s: Void = loadStudio()
            async let f: Void = FinalFinalStore.shared.loadProjects(backend, fresh: true)
            _ = await (s, f)
        case .town, .usage, .dispatch, .search:
            async let a: Void = loadTown()
            async let b: Void = loadLive()
            async let c: Void = loadUsage()
            _ = await (a, b, c)
        }
        updatedAt = Date()
        LiveBridge.update(from: self)

        Task(priority: .utility) { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, self.loggedIn else { return }
            await self.loadLive()
            await self.loadHub()
            await self.loadStudio()
            await FinalFinalStore.shared.loadProjects(self.backend, fresh: true)
            if activeTab != .town {
                await self.loadTown()
                await self.loadUsage()
            }
            await self.loadClaude()
            self.updatedAt = Date()
            LiveBridge.update(from: self)
        }
    }

    func refreshAll() async {
        loading = true
        defer { loading = false }
        async let a: Void = loadTown()
        async let b: Void = loadLive()
        async let c: Void = loadHub()
        async let d: Void = loadSessions()
        async let e: Void = loadUsage()
        async let f: Void = loadTickets()
        async let g: Void = loadCapabilities()
        async let h: Void = loadProjects()
        async let i: Void = loadSchedule()
        async let j: Void = loadClaude()
        async let k: Void = loadStudio()
        async let l: Void = loadWidgetSnapshot()
        async let m: Void = FinalFinalStore.shared.loadProjects(backend, fresh: true)
        _ = await (a, b, c, d, e, f, g, h, i, j, k, l, m)
        updatedAt = Date()
        LiveBridge.update(from: self)
    }

    /// 前台低频保活（12 秒一轮，按当前激活 Tab 轻量拉取并自动同步审片进度，绝不在聊天滑动时轰炸主线程）
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                guard let self, self.loggedIn else { continue }
                await self.loadWidgetSnapshot()
                if Router.shared.tab == .town {
                    await self.loadLive()
                    await self.loadHub()
                } else if Router.shared.tab == .studio {
                    await self.loadStudio()
                    await FinalFinalStore.shared.loadProjects(self.backend, fresh: true)
                } else if FinalFinalStore.shared.uploadingCount > 0 || self.pollRound % 2 == 0 {
                    await FinalFinalStore.shared.loadProjects(self.backend, fresh: true)
                }
                self.pollRound += 1
                if self.pollRound % 3 == 0 {
                    await self.loadHub()
                }
                self.updatedAt = Date()
                LiveBridge.update(from: self)
            }
        }
    }

    func stopPolling() { pollTask?.cancel() }

    func loadWidgetSnapshot() async {
        guard let j = try? await backend.get(API.widgetSnapshot) else { return }
        widgetSnapshot = j
        if !demo { LocalCache.saveJSON(j, key: "widget_snap") }
    }

    func loadTown() async {
        do {
            let j = try await backend.get(API.town)
            applyTown(j)
            if !demo { LocalCache.saveJSON(j, key: "town") }
            lastError = nil
        } catch { handle(error) }
    }

    private var nodeMetaMap: [String: JSON] = [:]
    private var nodeOrderIds: [String] = []

    private func orderedHostIds(from fleet: JSON) -> [String] {
        var ids: [String] = []
        var seen = Set<String>()
        for id in nodeOrderIds {
            let k = nodeMetaMap[id]?["kind"].str ?? ""
            if k.hasPrefix("nas") { continue }
            if fleet[id].exists || nodeMetaMap[id] != nil {
                if seen.insert(id).inserted { ids.append(id) }
            }
        }
        for id in fleet.object.keys.sorted() {
            let k = nodeMetaMap[id]?["kind"].str ?? ""
            if k.hasPrefix("nas") { continue }
            if seen.insert(id).inserted { ids.append(id) }
        }
        return ids
    }

    private func applyTown(_ j: JSON) {
        let rawNodes = j["nodes"].array
        if !rawNodes.isEmpty {
            var map: [String: JSON] = [:]
            var ord: [String] = []
            for n in rawNodes {
                let id = n["id"].str
                guard !id.isEmpty else { continue }
                map[id] = n
                ord.append(id)
            }
            nodeMetaMap = map
            nodeOrderIds = ord
        }
        let fleet = j["fleet"]
        var ms: [Machine] = []
        for id in orderedHostIds(from: fleet) {
            var m = Machine(id: id, j: fleet[id], meta: nodeMetaMap[id] ?? .null)
            if let old = machines.first(where: { $0.id == id }), old.cpu != nil && m.cpu == nil {
                m.cpu = old.cpu
                m.gpu = m.gpu ?? old.gpu
                m.mem = m.mem ?? old.mem
                m.vram = m.vram ?? old.vram
                if m.stats.isEmpty { m.stats = old.stats }
            }
            ms.append(m)
        }
        machines = ms
        var iss: [Issue] = []
        var acct: [String: Issue] = [:]
        for (k, v) in j["health"]["issues"].object {
            let i = Issue(key: k, j: v)
            if Redact.isHiddenEntry(i.name + i.detail) { continue }
            if k.hasPrefix("acct:") { acct[k] = i } else { iss.append(i) }
        }
        issues = iss.sorted { ($0.bad ? 0 : 1, $0.since ?? .distantPast) < ($1.bad ? 0 : 1, $1.since ?? .distantPast) }
        acctIssues = acct
        healthTime = j["health"]["latest"]["time"].date
        let names = j["bot_names"].object.mapValues(\.str)
        metabot = j["metabot"].array.map { FeishuEvent(bot: names[$0["bot_name"].str] ?? $0["bot_name"].str, type: $0["type"].str, at: $0["timestamp"].date) }
        units = j["crew"].array.map(Unit.init).filter { !Redact.isHiddenEntry($0.name + $0.job + $0.key) }
        var disks: [DiskLine] = []
        for host in j["disks"].object.keys.sorted() {
            for d in j["disks"][host].array {
                disks.append(DiskLine(host: host, mount: d["mount"].str, size: d["size"].str, used: d["used"].str, avail: d["avail"].str, pct: d["pct"].num))
            }
        }
        localDisks = disks
        var gp: [String: [(String, Bool)]] = [:]
        for (k, v) in j["gpu"].object { gp[k] = v["ports"].array.map { ($0["name"].str, $0["up"].bool) } }
        gpuPorts = gp
    }

    func loadLive() async {
        guard let j = try? await backend.get(API.live) else { return }
        applyLive(j)
        if !demo { LocalCache.saveJSON(j, key: "live") }
    }

    private func applyLive(_ j: JSON) {
        let fleet = j["fleet"]
        if !fleet.object.isEmpty {
            var ms: [Machine] = []
            for id in orderedHostIds(from: fleet) {
                var m = Machine(id: id, j: fleet[id], meta: nodeMetaMap[id] ?? .null)
                if let old = machines.first(where: { $0.id == id }) {
                    if m.role.isEmpty { m.role = old.role }
                    if m.spec.isEmpty { m.spec = old.spec }
                    if m.imageHint.isEmpty { m.imageHint = old.imageHint }
                    if m.stats.isEmpty { m.stats = old.stats }
                    if m.assignment.isEmpty { m.assignment = old.assignment }
                }
                ms.append(m)
            }
            machines = ms
        }
        var nasIds: [String] = []
        var seenNas = Set<String>()
        for id in nodeOrderIds {
            if (nodeMetaMap[id]?["kind"].str ?? "").hasPrefix("nas") && j["hw"][id].exists {
                if seenNas.insert(id).inserted { nasIds.append(id) }
            }
        }
        for (id, h) in j["hw"].object.sorted(by: { $0.key < $1.key }) {
            let isGpuHost = h["gpu"].exists && !h["disks"].exists
            if !isGpuHost && (h["vols"].exists || h["disks"].exists) {
                if seenNas.insert(id).inserted { nasIds.append(id) }
            }
        }
        var list: [NAS] = []
        for id in nasIds {
            let h = j["hw"][id]
            guard h.exists else { continue }
            let metaName = nodeMetaMap[id]?["name"].str ?? ""
            let cleanName = metaName.replacingOccurrences(of: " NAS", with: "").trimmingCharacters(in: .whitespaces)
            let name = cleanName.isEmpty ? (Product.fullName[id] ?? Machine.short(id)) : cleanName
            let vols = h["vols"].array
                .filter { $0["mount"].str != "/" && !$0["disks"].array.isEmpty }
                .map {
                    Volume(host: id, mount: $0["mount"].str, total: $0["total"].num, used: $0["used"].num, raid: $0["raid"].str, disks: $0["disks"].array.map(\.str))
                }
                .sorted { $0.mount.localizedStandardCompare($1.mount) == .orderedAscending }
            let disks = h["disks"].array.map { ($0["dev"].str, $0["size"].num, $0["model"].str.replacingOccurrences(of: "  ", with: " "), $0["ssd"].bool) }
            list.append(NAS(id: id, name: name, vols: vols, disks: disks, cpu: h["cpu"].double, memUsed: h["mem_used"].num, memTotal: h["mem_total"].num, uptime: h["uptime"].num))
        }
        nas = list
    }

    func loadHub() async {
        do {
            let j = try await backend.get(API.dispatchState)
            let h = Hub(j: j)
            notifyHub(h)
            hub = h
            if !demo { LocalCache.saveJSON(j, key: "hub") }
        } catch { if case BackendError.unauthorized = error { handle(error) } }
    }

    func loadSessions() async {
        guard let j = try? await backend.get(API.sessions) else { return }
        sessions = j["sessions"].array.map(ClaudeSession.init).sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
        sessionMachines = j["machines"].array.map { ($0["id"].str, $0["name"].str, $0["online"].bool) }
        if !demo { LocalCache.saveJSON(j, key: "sessions") }
    }

    func loadClaude() async {
        if let j = try? await backend.get(API.claudeJobs) {
            let list = (j.array.isEmpty ? j["jobs"].array : j.array).map(ClaudeJob.init)
            notifyClaude(list)
            claudeJobs = list
        }
        if claudeProjects.isEmpty, let p = try? await backend.get(API.claudeProjects) {
            claudeProjects = p["projects"].array.map(ClaudeProject.init)
            if !demo { LocalCache.saveJSON(p, key: "projects_claude") }
        }
    }

    func loadUsage() async {
        do {
            let j = try await backend.get(API.usage)
            usage = Usage(j: j)
            if !demo { LocalCache.saveJSON(j, key: "usage") }
            usageError = nil
        } catch {
            usageError = error.localizedDescription
        }
    }

    func loadTickets() async {
        guard let j = try? await backend.get(API.tickets) else { return }
        tickets = j["tickets"].array.map(Ticket.init).sorted { ($0.updated ?? .distantPast) > ($1.updated ?? .distantPast) }
        ticketStages = j["stages"].array.map { $0.string ?? $0["name"].str }
        lmd = j["lmd"]
    }

    func loadCapabilities() async {
        guard let j = try? await backend.get(API.capabilities) else { return }
        capabilities = j["cards"].array.map(Capability.init).filter { !Redact.isHiddenEntry($0.name + $0.what) }
    }

    func loadProjects() async {
        guard let j = try? await backend.get(API.projects) else { return }
        projects = j["projects"].array.map(Project.init).filter { !Redact.isHiddenEntry($0.name + $0.goal) }
    }

    func loadSchedule() async {
        guard let j = try? await backend.get(API.schedule) else { return }
        schedule = j["items"].array.map(ScheduleItem.init).filter { !Redact.isHiddenEntry($0.name) }
        sleep = j["sleep"]
    }

    // MARK: 推导

    var unitsOn: Int { units.filter { $0.state == "on" }.count }
    var machinesOnline: Int { machines.filter(\.online).count }

    var pulse: String {
        var parts = ["\(unitsOn) 人在岗", "\(machinesOnline) 台机器在线"]
        if let t = healthTime { parts.append("巡检 " + Fmt.hm(t)) }
        return parts.joined(separator: " · ")
    }

    /// 「等你处理」：只放要老板动手的（跟小镇网页同一套规则，问题另外列在「出问题」）
    var todo: [TodoItem] {
        var out: [TodoItem] = []
        if let h = hub, !h.awaiting.isEmpty {
            out.append(TodoItem(id: "approve", count: h.awaiting.count, title: "件活等你点头", detail: h.awaiting[0].title, go: .approvals))
        }
        if let i = acctIssues["acct:login"] {
            out.append(TodoItem(id: "login", title: "扫码登录", detail: i.detail, go: .unit("local:social-login")))
        }
        if acctIssues["acct:gemini"] != nil {
            out.append(TodoItem(id: "gemini", title: "配 Gemini Key", detail: "生图现在只能走网页手动", go: .capability("image")))
        }
        let failed = tickets.filter { $0.stage == "没做成" }
        if !failed.isEmpty {
            out.append(TodoItem(id: "failed", count: failed.count, title: "单没做成", detail: failed[0].title, go: .tickets("没做成")))
        }
        for i in issues where i.needsBoss {
            out.append(TodoItem(id: "confirm-" + i.id, title: "等你拍板：" + i.name, detail: i.fix.isEmpty ? i.detail : i.fix, go: .issue(i.id)))
        }
        return out
    }

    /// 出问题：中枢告警 + 巡检问题里不用老板拍板的
    var problems: [Issue] {
        var out: [Issue] = []
        if let h = hub, h.alertBad {
            out.append(Issue(key: "hub", j: JSON(any: ["group": "派活中枢", "level": "bad", "name": "派活中枢", "detail": h.alertText])))
        }
        out += issues.filter { !$0.needsBoss }
        return out
    }

    var busySessions: [ClaudeSession] { sessions.filter { $0.status == "busy" } }
    var runningTickets: [Ticket] { tickets.filter { $0.stage == "执行中" } }
    var runningClaude: [ClaudeJob] { claudeJobs.filter(\.running) }

    var webUnits: [Unit] { units.filter(\.web) }

    func units(on machine: String) -> [Unit] { units.filter { $0.machine == machine } }
    func unit(_ id: String) -> Unit? { units.first { $0.id == id } }
    func issue(_ key: String) -> Issue? { issues.first { $0.id == key } ?? acctIssues[key] }

    // MARK: 操作（全部要先二次确认，确认在界面里做）

    @discardableResult
    func act(_ path: String, _ body: [String: Any] = [:]) async -> String? {
        do {
            let j = try await backend.post(path, body)
            if let e = j["error"].string, !e.isEmpty { return e }
            await loadHub()
            await loadClaude()
            return nil
        } catch {
            handle(error)
            return error.localizedDescription
        }
    }

    func dispatch(title: String, kind: String, prompt: String, target: String?, now: Bool) async -> String? {
        if Notifier.enabled && !demoNoPrompt { Notifier.ask() }
        var body: [String: Any] = ["title": title, "kind": kind, "prompt": prompt, "dispatch_now": now]
        if let target { body["target"] = target }
        do {
            let j = try await backend.post(API.dispatchJobs, body)
            if let e = j["error"].string, !e.isEmpty { return e }
            let id = j["id"].string ?? j["job"]["id"].str
            if !id.isEmpty { watched.insert("job:" + id); watched.insert("title:" + title) }
            await loadHub()
            return nil
        } catch {
            handle(error)
            return error.localizedDescription
        }
    }

    func startClaude(machine: String, cwd: String, sid: String?, prompt: String, mode: String) async -> String? {
        await sendClaude(machine: machine, cwd: cwd, sid: sid, prompt: prompt, mode: mode).error
    }

    /// 发一句话：新开或接着聊。返回任务 id（聊天页拿它看回复好了没有）
    func sendClaude(machine: String, cwd: String, sid: String?, prompt: String, mode: String, model: String? = nil, watch: Bool = true) async -> (id: String?, error: String?) {
        if Notifier.enabled && !demoNoPrompt { Notifier.ask() }
        var body: [String: Any] = ["machine": machine, "prompt": prompt, "mode": mode]
        if let model { body["model"] = model }
        if let sid { body["sid"] = sid } else { body["cwd"] = cwd }
        do {
            let j = try await backend.post(sid == nil ? API.claudeNew : API.claudeResume, body)
            if let e = j["error"].string, !e.isEmpty { return (nil, e) }
            let id = j["id"].string
            if let id, watch { watched.insert("claude:" + id) }
            await loadClaude()
            return (id, nil)
        } catch {
            handle(error)
            return (nil, error.localizedDescription)
        }
    }

    func claudeJob(_ id: String) async -> ClaudeJob? {
        guard let j = try? await backend.get(API.claudeJob(id)), j["id"].exists else { return nil }
        return ClaudeJob(j: j)
    }

    /// 语音转文字（直连 Google Antigravity 官方 StreamAudioTranscription 接口）
    func transcribeAudio(_ url: URL, convId: String? = nil, preText: String = "") async throws -> String {
        if demo { return "（演示）帮我看一下最近活跃会话的进展" }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
        let j = try await backend.upload(API.agyNativeTranscribe(ext: ext, convId: convId, preText: preText), data: data, contentType: "audio/mp4")
        if let e = j["error"].string, !e.isEmpty { throw BackendError.other(e) }
        return j["text"].str.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 聊天附图上传（落盘至 Studio，返回服务端真实路径供反重力直读）
    func uploadChatImage(_ image: UIImage) async throws -> (serverPath: String, previewPath: String) {
        if demo { return ("/tmp/demo.jpg", "") }
        guard let data = image.jpegData(compressionQuality: 0.86) else { throw BackendError.other("图片编码失败") }
        let j = try await backend.upload(API.chatUpload(ext: "jpg"), data: data, contentType: "image/jpeg")
        if let e = j["error"].string, !e.isEmpty { throw BackendError.other(e) }
        return (j["path"].str, j["url"].str)
    }

    // MARK: 完成提醒

    private func notifyHub(_ h: Hub) {
        let w = watched
        for r in h.reports {
            let key = "run:" + r.id
            guard lastStatus[key] == nil else { continue }
            lastStatus[key] = r.status
            if w.contains("title:" + r.title), hub != nil {
                Notifier.post(title: r.ok ? "活做完了" : "活没做成", body: r.title, id: key, info: ["deepLink": "aitown://town"])
                watched.remove("title:" + r.title)
            }
        }
        for j in h.jobs where j.status == "awaiting_approval" {
            let key = "appr:" + j.id
            if lastStatus[key] == nil, hub != nil, w.contains("job:" + j.id) {
                Notifier.post(title: "这件活等你点头", body: j.title, id: key, info: ["deepLink": "aitown://town"])
            }
            lastStatus[key] = j.status
        }
    }

    private func notifyClaude(_ list: [ClaudeJob]) {
        let w = watched
        for j in list {
            let key = "claude:" + j.id
            let before = lastStatus[key]
            lastStatus[key] = j.status
            if w.contains(key), before == "running" || before == nil && !claudeJobs.isEmpty, !j.running {
                Notifier.post(title: j.status == "done" ? "Gemini 做完了" : "Gemini " + j.statusName, body: j.resultHead.isEmpty ? j.prompt : j.resultHead, id: key, info: ["deepLink": "aitown://town"])
                watched.remove(key)
            }
        }
    }
}
