import Foundation

// 页面直接用的结构。都从服务端 JSON 推出来，字段缺了就留空。

/// 状态只用三种颜色表达：等你（橙）、出问题（红）、干活（蓝）。其余一律灰/默认。
enum Tone: String {
    case wait, bad, work, calm, off
}

struct Machine: Identifiable, Hashable {
    var id: String
    var name: String
    var role: String
    var spec: String
    var online: Bool
    var busy: Bool
    var assignment: String
    var cpu: Double?
    var mem: (Double, Double)?
    var gpu: Double?
    var vram: (Double, Double)?
    var unified: Bool
    var power: Double?
    var temp: Double?
    var kind: String
    var imageHint: String
    var services: [(name: String, up: Bool)]
    var stats: [Stat]

    struct Stat: Hashable {
        var label: String
        var value: String
        var unit: String
        var note: String
        var meter: Double?
    }

    static func == (a: Machine, b: Machine) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var memPct: Double? { mem.map { $0.1 > 0 ? $0.0 / $0.1 * 100 : 0 } }
    var vramPct: Double? { vram.map { $0.1 > 0 ? $0.0 / $0.1 * 100 : 0 } }
    /// 统一换算为 GB：现行 fleet_server 输出 GB（如 [2.5, 32]），兼容历史 MiB（>= 1024）
    var vramGB: (Double, Double)? {
        guard let v = vram, v.1 > 0 else { return nil }
        return v.1 >= 1024 ? (v.0 / 1024, v.1 / 1024) : v
    }
    var servicesDown: [String] { services.filter { !$0.up }.map(\.name) }

    static func short(_ id: String) -> String {
        switch id {
        case "local": return "本机"
        case "studio": return "主工作站"
        case "synology": return "群晖"
        case "fnos": return "飞牛"
        default: return id
        }
    }

    init(id: String, j: JSON, meta: JSON = .null) {
        self.id = id
        let rawName = j["name"].str.isEmpty ? meta["name"].str : j["name"].str
        name = rawName.isEmpty ? Machine.short(id) : rawName
        let rawRole = j["role"].str.isEmpty ? (meta["shortRole"].str.isEmpty ? meta["role"].str : meta["shortRole"].str) : j["role"].str
        role = rawRole
        let rawSpec = j["spec"].str.isEmpty ? meta["spec"].str : j["spec"].str
        spec = rawSpec
        kind = j["kind"].str.isEmpty ? (meta["kind"].str.isEmpty ? "mac" : meta["kind"].str) : j["kind"].str
        imageHint = j["img"].str.isEmpty ? meta["img"].str : j["img"].str
        online = j["online"].exists ? j["online"].bool : meta["local"].bool
        busy = j["busy"].bool
        assignment = j["assignment"].str
        let ov = j["ov"]
        cpu = ov["cpu"].double
        if ov["mem"].array.count == 2 { mem = (ov["mem"][0].num, ov["mem"][1].num) }
        gpu = ov["gpu"].double
        if ov["vram"].array.count == 2 { vram = (ov["vram"][0].num, ov["vram"][1].num) }
        unified = ov["vram_unified"].bool
        power = ov["power"][0].double
        temp = ov["temp"].double
        services = j["services"].array.map { ($0["name"].str, $0["up"].bool) }
        stats = j["stats"].array.map {
            let v = $0["value"]
            let vs: String
            if let d = v.double { vs = d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) } else { vs = v.str }
            return Stat(label: $0["label"].str, value: vs, unit: $0["unit"].str, note: $0["note"].str, meter: $0["meter"].double)
        }
    }
}

struct Issue: Identifiable, Hashable {
    var id: String
    var group: String
    var bad: Bool
    var name: String
    var detail: String
    var since: Date?
    var cause: String
    var fix: String
    var needsBoss: Bool

    init(key: String, j: JSON) {
        id = key
        group = j["group"].str
        bad = j["level"].str == "bad"
        name = j["name"].str
        detail = j["detail"].str
        since = j["since"].date
        cause = j["diagnosis"]["cause"].str
        fix = j["diagnosis"]["fix"].str
        needsBoss = j["diagnosis"]["risk"].str == "ask"
    }
}

struct Unit: Identifiable, Hashable {
    var id: String
    var machine: String
    var kind: String
    var key: String
    var schedule: String
    var state: String
    var stateText: String
    var todayN: Int?
    var todayBasis: String
    var totalN: Int?
    var lastAt: Date?
    var lastText: String
    var name: String
    var job: String
    var desc: String
    var family: String
    var web: Bool
    var ports: [Int]
    var issueKey: String

    init(j: JSON) {
        id = j["id"].str
        machine = j["machine"].str
        kind = j["kind"].str
        key = j["key"].str
        schedule = j["schedule"].str
        state = j["state"].str
        stateText = j["state_text"].str
        todayN = j["today"]["n"].double.map { Int($0) }
        todayBasis = j["today"]["basis"].str
        totalN = j["total"]["n"].double.map { Int($0) }
        lastAt = j["last"]["ts"].date
        lastText = j["last"]["text"].str
        name = j["name"].string ?? j["key"].str
        job = j["job"].str
        desc = j["desc"].str
        family = j["family"].str
        web = j["web"].bool
        ports = j["ports"].array.map(\.int)
        issueKey = j["issue_key"].str
    }

    static let stateName = ["on": "在岗", "rest": "等下一班", "sick": "不舒服", "off": "请假"]

    /// 像 com.x.y 这种编号不当名字用
    static func isLabel(_ s: String) -> Bool {
        s.isEmpty || (s.range(of: "^[\\w.-]+$", options: .regularExpression) != nil && (s.contains(".") || s.contains("-") || s.contains("_")))
    }
    /// 卡片上显示的名字：优先中文岗位，其次中文名，都没有就把编号翻成中文
    var displayName: String {
        if !Unit.isLabel(job) { return job }
        if !Unit.isLabel(name) { return name }
        return Unit.translate(key.isEmpty ? name : key)
    }
    /// 名字下面那行：中文短名（跟岗位不重复时）
    var shortName: String { !Unit.isLabel(name) && name != displayName ? name : "" }

    static let words: [String: String] = [
        "ai": "AI", "town": "小镇", "gate": "网关", "gateway": "网关", "tunnel": "隧道", "cloudflared": "外网隧道",
        "backup": "备份", "sync": "同步", "syncthing": "同步", "watchdog": "看门狗", "monitor": "监控", "patrol": "巡逻",
        "daily": "每日", "digest": "速报", "tech": "科技", "biz": "财经", "news": "新闻", "push": "推送", "report": "汇报",
        "login": "登录", "social": "社交", "cookie": "Cookie", "bot": "机器人", "metabot": "飞书总机", "feishu": "飞书", "lark": "飞书",
        "comfyui": "ComfyUI", "render": "渲染", "video": "视频", "image": "图片", "gen": "生成", "voice": "语音", "tts": "配音",
        "memory": "记忆", "clean": "清理", "cleanup": "清理", "log": "日志", "rotate": "轮转", "health": "体检", "check": "检查",
        "dispatch": "派活", "hub": "中枢", "session": "会话", "sessions": "会话", "usage": "用量", "token": "Token",
        "proxy": "代理", "relay": "中转", "web": "网页", "api": "接口", "server": "服务", "service": "服务", "agent": "助手",
        "github": "GitHub", "bili": "B站", "bilibili": "B站", "xhs": "小红书", "nas": "NAS", "disk": "磁盘",
        "keepawake": "防睡眠", "caffeinate": "防睡眠", "leak": "泄漏", "guard": "守护", "kernel": "内核", "sleep": "睡眠",
        "calendar": "日历", "reminder": "提醒", "mail": "邮件", "ios": "iOS", "app": "App", "mini": "mini", "studio": "Studio",
    ]
    static func translate(_ label: String) -> String {
        var l = label
        for p in ["com.example.", "com.", "cn.", "local.", "homebrew.mxcl."] where l.hasPrefix(p) { l.removeFirst(p.count) }
        let parts = l.split(whereSeparator: { ".-_ ".contains($0) }).map { String($0).lowercased() }
        let out = parts.map { words[$0] ?? $0 }
        return out.joined(separator: out.allSatisfy { $0.unicodeScalars.allSatisfy(\.isASCII) } ? " " : "")
    }
    var stateLabel: String { stateText.isEmpty ? (Unit.stateName[state] ?? state) : stateText }
    var tone: Tone {
        switch state {
        case "sick": return .bad
        case "off": return .off
        default: return .calm
        }
    }
}

struct Volume: Identifiable, Hashable {
    var id: String { host + mount }
    var host: String
    var mount: String
    var total: Double
    var used: Double
    var raid: String
    var disks: [String]
    var pct: Double { total > 0 ? used / total * 100 : 0 }
    var avail: Double { max(0, total - used) }
}

/// Mac 自己的盘（小镇给的是 df 文字）
struct DiskLine: Identifiable, Hashable {
    var id: String { host + mount }
    var host: String
    var mount: String
    var size: String
    var used: String
    var avail: String
    var pct: Double
    var name: String {
        if mount == "/" { return "系统盘" }
        return mount.replacingOccurrences(of: "/Volumes/", with: "") + " 盘"
    }
}

struct NAS: Identifiable {
    var id: String
    var name: String
    var vols: [Volume]
    var disks: [(dev: String, size: Double, model: String, ssd: Bool)]
    var cpu: Double?
    var memUsed: Double
    var memTotal: Double
    var uptime: Double
}

struct Ticket: Identifiable, Hashable {
    var id: String
    var title: String
    var bot: String
    var category: String
    var created: Date?
    var updated: Date?
    var stage: String
    var rounds: Int
    var steps: [(at: Date?, text: String, ok: Bool?)]
    var messages: [(at: Date?, text: String)]

    static func == (a: Ticket, b: Ticket) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    init(j: JSON) {
        id = j["id"].str
        title = j["title"].str
        bot = j["bot_name"].string ?? j["bot"].str
        category = j["category"].str
        created = j["created"].date
        updated = j["updated"].date
        stage = j["stage"].str
        rounds = j["rounds"].int
        steps = j["steps"].array.map { ($0["ts"].date, $0["text"].str, $0["ok"].isNull ? nil : $0["ok"].bool) }
        messages = j["messages"].array.map { ($0["ts"].date, $0["text"].str) }
    }

    var tone: Tone {
        switch stage {
        case "没做成": return .bad
        case "执行中": return .work
        case "刚收到": return .wait
        default: return .calm
        }
    }
}

struct Capability: Identifiable, Hashable {
    var id: String
    var name: String
    var what: String
    var trigger: String
    var out: String
    var lastAt: Date?
    var lastText: String
    var runs7d: Int?
    var success: Double?
    var basis: String
    var notes: String
    var state: String

    init(j: JSON) {
        id = j["id"].str
        name = j["name"].str
        what = j["what"].str
        trigger = j["trigger"].str
        out = j["out"].str
        lastAt = j["last"]["ts"].date
        lastText = j["last"]["text"].str
        runs7d = j["runs_7d"].double.map { Int($0) }
        success = j["success_rate"].double
        basis = j["runs_basis"].str
        notes = j["notes"].string ?? j["notes"].array.map(\.str).joined(separator: "\n")
        state = j["state"].str
    }
}

struct Project: Identifiable, Hashable {
    var id: String
    var name: String
    var goal: String
    var status: String
    var statusBasis: String
    var lastChange: Date?
    var health: String
    var issues: [String]
    var sick: Int
    var units: Int
    var unitsOn: Int
    var url: String

    init(j: JSON) {
        id = j["id"].str
        name = j["name"].str
        goal = j["goal"].str
        status = j["status"].str
        statusBasis = j["status_basis"].str
        lastChange = j["last_change"].date
        health = j["health"].str
        issues = j["issues"].array.map { $0.string ?? $0["name"].str }
        sick = j["sick"].int
        units = j["units"].array.isEmpty ? j["units"].int : j["units"].array.count
        unitsOn = j["units_on"].int
        url = j["url"].str
    }

    var tone: Tone { sick > 0 || health == "bad" ? .bad : .calm }
}

struct ScheduleItem: Identifiable, Hashable {
    var id: String { unit + name }
    var unit: String
    var name: String
    var job: String
    var machine: String
    var timesText: [String]
    var times: [Int]
    var nextText: String
    var state: String
    var stateText: String
    var lastText: String

    init(j: JSON) {
        unit = j["unit"].str
        name = j["name"].str
        job = j["job"].str
        machine = j["machine"].str
        timesText = j["times_text"].array.map(\.str)
        times = j["times"].array.map(\.int)
        nextText = j["next_text"].str
        state = j["state"].str
        stateText = j["state_text"].str
        lastText = j["last"]["text"].str
    }
}

// MARK: 派活中枢

struct HubJob: Identifiable, Hashable {
    var id: String
    var title: String
    var kind: String
    var kindName: String
    var risk: String
    var status: String
    var created: Date?
    init(j: JSON) {
        id = j["id"].str
        title = j["title"].str
        kind = j["kind"].str
        kindName = j["kind_name"].str
        risk = j["risk"].str
        status = j["status"].str
        created = j["created_at"].date
    }
}

struct HubRun: Identifiable, Hashable {
    var id: String
    var title: String
    var kindName: String
    var machine: String
    var account: String
    var started: Date?
    init(j: JSON) {
        id = j["run_id"].str
        title = j["title"].str
        kindName = j["kind_name"].string ?? j["kind"].str
        machine = j["machine_name"].string ?? j["machine"].str
        account = j["account_label"].string ?? j["account"].str
        started = j["started_at"].date
    }
}

struct HubReport: Identifiable, Hashable {
    var id: String
    var title: String
    var kindName: String
    var status: String
    var finished: Date?
    var duration: Double
    var cost: Double
    var error: String?
    init(j: JSON) {
        id = j["run_id"].str
        title = j["title"].str
        kindName = j["kind_name"].str
        status = j["status"].str
        finished = j["finished_at"].date
        duration = j["duration_s"].num
        cost = j["cost_usd"].num
        error = j["error"].string
    }
    var ok: Bool { status == "done" }
}

struct HubKind: Identifiable, Hashable {
    var id: String
    var name: String
    var risk: String
    var resource: String
    var note: String
    var available: Bool
    var enabled: Bool
    init(j: JSON) {
        id = j["id"].str
        name = j["name"].str
        risk = j["risk"].str
        resource = j["resource"].str
        note = j["note"].str
        available = j["available"].bool
        enabled = j["enabled"].bool
    }
    var needsApproval: Bool { risk == "approval" }
}

struct HubSwitch: Identifiable, Hashable {
    var id: String
    var type: String
    var name: String
    var note: String
    var enabled: Bool
    var connected: Bool
}

struct Hub {
    var paused: Bool
    var state: String
    var headline: String
    var alertBad: Bool
    var alertText: String
    var accountLabel: String
    var plan: String
    var quotaSource: String
    var fetchedAt: Date?
    var weekly: Double?
    var weeklyRemaining: Double?
    var weeklyReset: Date?
    var five: Double?
    var fiveRemaining: Double?
    var fiveReset: Date?
    var rescue: Double?
    var rescueRemaining: Double?
    var rescueReset: Date?
    var stale: Bool
    var near: Double
    var badLimit: Double
    var dispatched: Int
    var done: Int
    var cost: Double
    var pacing: String
    var jobs: [HubJob]
    var running: [HubRun]
    var reports: [HubReport]
    var kinds: [HubKind]
    var switches: [HubSwitch]

    init(j: JSON) {
        paused = j["paused"].bool
        state = j["hub_state"].str
        headline = j["headline"].str
        alertBad = j["alert"]["level"].str == "bad"
        alertText = j["alert"]["text"].str
        let a = j["account"]
        accountLabel = a["label"].str.isEmpty ? "主力账号" : a["label"].str
        plan = a["plan"].str.isEmpty ? "订阅配额" : a["plan"].str
        quotaSource = a["source"].str
        fetchedAt = a["fetched_at"].date

        let now = Date()
        let rawWeeklyReset = a["weekly"]["resets_at"].date
        let rawFiveReset = a["five"]["resets_at"].date
        let fiveWindowExpired = rawFiveReset.map { $0 <= now } ?? false
        let weeklyWindowExpired = rawWeeklyReset.map { $0 <= now } ?? false

        if weeklyWindowExpired {
            weekly = 0
            weeklyRemaining = 100
        } else {
            let wUsed = a["weekly"]["pct"].double
            let wRem = a["weekly"]["remaining_pct"].double ?? wUsed.map { max(0, 100 - $0) }
            weekly = wUsed ?? wRem.map { max(0, 100 - $0) }
            weeklyRemaining = wRem
        }
        weeklyReset = rawWeeklyReset

        if fiveWindowExpired {
            five = 0
            fiveRemaining = 100
        } else {
            let fUsed = a["five"]["pct"].double
            let fRem = a["five"]["remaining_pct"].double ?? fUsed.map { max(0, 100 - $0) }
            five = fUsed ?? fRem.map { max(0, 100 - $0) }
            fiveRemaining = fRem
        }
        fiveReset = rawFiveReset

        let rUsed = a["rescue"]["pct"].double
        let rRem = a["rescue"]["remaining_pct"].double ?? rUsed.map { max(0, 100 - $0) }
        rescue = rUsed
        rescueRemaining = rRem
        rescueReset = a["rescue"]["resets_at"].date

        stale = a["stale"].bool
        near = j["limits"]["near"].double ?? 85
        badLimit = j["limits"]["bad"].double ?? 95

        // 若本地缓存的旧 5 小时窗口已过重置时间，或当前真实剩余 > 5%，绝不保留过期的「额度用完」红警
        if fiveWindowExpired || (fiveRemaining ?? 100) > 5 {
            if j["hub_state"].str == "waiting_switch" {
                state = paused ? "paused" : "running"
                headline = "官方实时配额充足"
                alertBad = false
                alertText = ""
            }
        }
        dispatched = j["today"]["dispatched"].int
        done = j["today"]["done"].int
        cost = j["today"]["cost"].num
        pacing = j["pacing"]["text"].str
        jobs = j["jobs"].array.map(HubJob.init)
        running = j["running"].array.map(HubRun.init)
        reports = j["reports"].array.map(HubReport.init)
        kinds = j["kinds"].array.map(HubKind.init)
        var sw: [HubSwitch] = []
        for e in j["accounts"].array {
            let rem5 = e["five_remaining_pct"].double ?? e["five_hour_pct"].double.map { max(0, 100 - $0) }
            let remW = e["weekly_remaining_pct"].double ?? e["weekly_pct"].double.map { max(0, 100 - $0) }
            let noteParts = [
                rem5.map { "5h 剩 \(Fmt.pct($0))" },
                remW.map { "本周剩 \(Fmt.pct($0))" },
            ].compactMap { $0 }.joined(separator: " · ")
            sw.append(HubSwitch(id: e["id"].str, type: "account", name: e["label"].str + " · " + e["plan"].str,
                                note: noteParts, enabled: e["enabled"].bool, connected: true))
        }
        for e in j["machines"].array {
            sw.append(HubSwitch(id: e["id"].str, type: "machine", name: e["name"].str, note: e["note"].str,
                                enabled: e["enabled"].bool, connected: e["connected"].bool))
        }
        for e in j["kinds"].array {
            sw.append(HubSwitch(id: e["id"].str, type: "kind", name: e["name"].str, note: e["note"].str,
                                enabled: e["enabled"].bool, connected: e["available"].bool))
        }
        switches = sw
    }

    var isStandalone: Bool { state == "standalone" }
    var awaiting: [HubJob] { jobs.filter { $0.status == "awaiting_approval" } }
    var queued: [HubJob] { jobs.filter { $0.status == "queued" } }
}

// MARK: Claude 会话

struct ClaudeSession: Identifiable, Hashable {
    var id: String { machine + ":" + sid }
    var sid: String
    var machine: String
    var title: String
    var cwd: String
    var source: String
    var status: String
    var last: Date?
    var model: String
    var archived: Bool
    var previewRole: String
    var preview: String
    var size: Int

    init(j: JSON) {
        sid = j["sid"].str
        machine = j["machine"].str
        title = j["title"].str
        cwd = j["cwd"].str
        source = j["source"].str
        status = j["status"].str
        last = j["lastActivity"].date
        model = j["model"].str
        archived = j["archived"].bool
        previewRole = j["preview"]["role"].str
        preview = j["preview"]["text"].str
        size = j["size"].int
    }

    var project: String {
        if cwd == "~" { return "主目录" }
        let parts = cwd.split(separator: "/")
        guard let last = parts.last else { return "主目录" }
        if parts.count == 2 && parts.first == "Users" { return "主目录" }
        return String(last)
    }

    var displayTitle: String { title.isEmpty ? "（没有标题）" : title }

    var sourceName: String {
        switch source {
        case "desktop": return "桌面 App"
        case "sdk": return "自动任务"
        case "cli": return "命令行"
        default: return source
        }
    }

    var statusName: String {
        switch status {
        case "busy": return "正在干活"
        case "idle": return "开着"
        default: return "已结束"
        }
    }

    var modelName: String {
        let low = model.lowercased()
        if low.hasPrefix("gemini-") {
            switch low {
            case "gemini-4-carbon-high": return "Gemini 4 Carbon High"
            case "gemini-4-carbon-medium": return "Gemini 4 Carbon"
            case "gemini-4-neon-high": return "Gemini 4 Neon High"
            case "gemini-4-neon-medium": return "Gemini 4 Neon"
            case "gemini-4-hydrogen-medium": return "Gemini 4 Hydrogen"
            case "gemini-3.8-flash-medium", "gemini-3.8-flash-high", "gemini-3.8-flash-low": return "Gemini 3.8 Flash"
            default:
                return model.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            }
        }
        let m = model.replacingOccurrences(of: "claude-", with: "")
        let parts = m.split(separator: "-")
        guard let fam = parts.first else { return model }
        let ver = parts.dropFirst().joined(separator: ".")
        return fam.prefix(1).uppercased() + fam.dropFirst() + (ver.isEmpty ? "" : " " + ver)
    }
}

struct Msg: Identifiable, Hashable {
    var id: String
    var at: Date?
    var role: String
    var text: String
    var progress: Bool
    var toolName: String
    var toolId: String
    var summary: String
    var input: String
    var err: Bool
    var result: String
    var sub: Bool

    init(j: JSON) {
        id = j["id"].string ?? UUID().uuidString
        at = j["t"].date
        role = j["role"].str
        text = j["text"].str
        progress = j["progress"].bool
        toolName = j["name"].str
        toolId = j["toolId"].str
        summary = j["summary"].str
        if let s = j["input"].string { input = s } else if j["input"].exists {
            input = String(data: (try? JSONSerialization.data(withJSONObject: j["input"].any, options: [.prettyPrinted, .fragmentsAllowed])) ?? Data(), encoding: .utf8) ?? ""
        } else { input = "" }
        err = j["err"].bool
        result = j["result"].str
        sub = j["sub"].bool
    }
}

/// 一次工具调用：调用和它的结果合成一行，默认折叠
struct ToolCall: Identifiable, Hashable {
    var id: String { call.id }
    var call: Msg
    var result: Msg?
}

/// 执行轨迹中的单步：可能是中间一句进度播报，也可能是具体工具调用
enum TraceStep: Identifiable, Hashable {
    case note(Msg)
    case tool(ToolCall)

    var id: String {
        switch self {
        case .note(let m): return "n:" + m.id
        case .tool(let t): return "t:" + t.id
        }
    }
}

enum Bubble: Identifiable, Hashable {
    case user(Msg)
    case assistant(Msg)
    case trace(id: String, steps: [TraceStep], isLive: Bool)

    var id: String {
        switch self {
        case .user(let m), .assistant(let m): return m.id
        case .trace(let id, _, _): return id
        }
    }

    /// 按「一问一答（Turn）」聚合：把中间所有过程话与工具框合并成单条静音轨迹胶囊，主屏只留你的话和最终干净结论
    static func build(_ msgs: [Msg], sessionBusy: Bool = false) -> [Bubble] {
        var out: [Bubble] = []
        var results: [String: Msg] = [:]
        for m in msgs where m.role == "result" { results[m.toolId] = m }

        // 先按用户发言切分轮次（Turn），准确识别哪些 assistant 消息后面还跟着工具调用
        var i = 0
        let n = msgs.count
        while i < n {
            let cur = msgs[i]
            if cur.role == "user" {
                if !cur.text.hasPrefix("<") { out.append(.user(cur)) }
                i += 1
                continue
            }
            if cur.role == "result" {
                i += 1
                continue
            }
            // 收集直到下一条 user 消息之前的整个 AI 响应段
            var segEnd = i
            while segEnd < n && msgs[segEnd].role != "user" { segEnd += 1 }
            let slice = Array(msgs[i..<segEnd]).filter { $0.role == "assistant" || $0.role == "tool" }
            let isLastTurn = (segEnd == n)

            // 找出这一轮真正的最终结论（不带 progress 标记，且其后不再有任何 tool 调用的 assistant 文本）
            var lastToolIdx = -1
            for (idx, item) in slice.enumerated() where item.role == "tool" { lastToolIdx = idx }

            var traceSteps: [TraceStep] = []
            var finalReplies: [Msg] = []

            for (idx, item) in slice.enumerated() {
                if item.role == "tool" {
                    traceSteps.append(.tool(ToolCall(call: item, result: results[item.toolId])))
                } else if item.role == "assistant" {
                    let clean = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { continue }
                    let isIntermediate = item.progress || idx < lastToolIdx
                    if isIntermediate {
                        traceSteps.append(.note(item))
                    } else {
                        finalReplies.append(item)
                    }
                }
            }

            if !traceSteps.isEmpty {
                let live = isLastTurn && sessionBusy && finalReplies.isEmpty
                let tid = "trace-" + (traceSteps.first?.id ?? "\(i)")
                out.append(.trace(id: tid, steps: traceSteps, isLive: live))
            }
            for r in finalReplies {
                out.append(.assistant(r))
            }
            i = segEnd
        }
        return out
    }
}

struct ClaudeProject: Identifiable, Hashable {
    var id: String { machine + cwd }
    var machine: String
    var cwd: String
    var name: String
    var last: Date?
    init(j: JSON) {
        machine = j["machine"].str
        cwd = j["cwd"].str
        name = j["name"].string ?? (cwd.split(separator: "/").last.map(String.init) ?? cwd)
        last = j["last"].date
    }
}

struct ClaudeJob: Identifiable, Hashable {
    var id: String
    var machine: String
    var cwd: String
    var mode: String
    var prompt: String
    var status: String
    var sid: String
    var started: Date?
    var finished: Date?
    var cost: Double?
    var turns: Int?
    var resultHead: String
    var error: String

    init(j: JSON) {
        id = j["id"].str
        machine = j["machine"].str
        cwd = j["cwd"].str
        mode = j["mode"].str
        prompt = j["prompt_head"].str
        status = j["status"].str
        sid = j["sid"].str
        started = j["started"].date
        finished = j["finished"].date
        cost = j["cost_usd"].double
        turns = j["turns"].double.map { Int($0) }
        resultHead = j["result_head"].str
        error = j["error"].str
    }

    var running: Bool { status == "running" }
    var project: String { cwd.split(separator: "/").last.map(String.init) ?? cwd }
    var statusName: String {
        switch status {
        case "running": return "在跑"
        case "done": return "做完了"
        case "failed": return "没做成"
        case "timeout": return "超时"
        case "stopped": return "已停止"
        default: return status
        }
    }
}

// MARK: Token 用量

struct UsageDay: Identifiable, Hashable {
    var id: String { date }
    var date: String
    var day: Date
    var partial: Bool
    var tokens: Double
    var cost: Double
    var input: Double
    var output: Double
    var cacheWrite: Double
    var cacheRead: Double
    var requests: Int
    var accounts: [String: (tokens: Double, cost: Double)]
    var hosts: [String: (tokens: Double, cost: Double)]
    var models: [(name: String, tokens: Double, cost: Double)]
    var projects: [(name: String, host: String, tokens: Double, cost: Double, sessions: Int)]

    static func == (a: UsageDay, b: UsageDay) -> Bool { a.date == b.date && a.tokens == b.tokens }
    func hash(into h: inout Hasher) { h.combine(date) }

    init?(j: JSON) {
        date = j["date"].str
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        guard let d = f.date(from: date) else { return nil }
        day = d
        partial = j["partial"].bool
        tokens = j["total_tokens"].num
        cost = j["cost_usd"].num
        input = j["input"].num
        output = j["output"].num
        cacheWrite = j["cache_write"].num
        cacheRead = j["cache_read"].num
        requests = j["requests"].int
        accounts = j["accounts"].object.mapValues { ($0["tokens"].num, $0["cost_usd"].num) }
        hosts = j["hosts"].object.mapValues { ($0["tokens"].num, $0["cost_usd"].num) }
        models = j["models"].array.map { ($0["name"].str, $0["tokens"].num, $0["cost_usd"].num) }
        projects = j["projects"].array.map { ($0["name"].str, $0["host"].str, $0["tokens"].num, $0["cost_usd"].num, $0["sessions"].int) }
    }

    static func accountName(_ k: String) -> String {
        switch k {
        case "gemini_sub": return "Gemini Ultra"
        case "gateway": return "中转站"
        case "claude_sub": return "Claude 订阅"
        case "codex_sub": return "Codex 订阅"
        case "local_5090": return "5090 本地模型"
        default: return k
        }
    }

    static func hostName(_ k: String) -> String {
        switch k {
        case "local": return "本机"
        case "studio": return "本机工作站"
        case "gateway": return "API 网关"
        default: return k
        }
    }
}

struct Usage {
    var generated: Date?
    var usdCny: Double
    var basis: String
    var days: [UsageDay]
    var reconciled: Bool
    var problemDays: [String]
    var unpriced: [String]

    init(j: JSON) {
        generated = j["generated"].date
        usdCny = j["usd_cny"].double ?? 7.2
        basis = j["basis"].string ?? j["basis"]["text"].str
        days = j["days"].array.compactMap(UsageDay.init).sorted { $0.date < $1.date }
        let c = j["checks"]
        reconciled = c["reconciled"].bool
        problemDays = c["problem_days"].array.map { $0.string ?? $0["date"].str }
        unpriced = c["unpriced"].array.map { $0.string ?? $0["name"].str }
    }
}
