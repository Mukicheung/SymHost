import Foundation
import UserNotifications

/// 飞书总机的一条动静（不带聊天原文）
struct FeishuEvent: Hashable {
    var bot: String
    var type: String
    var at: Date?
}

/// 首页「等你处理」里的一行：巡检问题和要你动手的事合在一起
struct Attention: Identifiable, Hashable {
    enum Source: Hashable { case issue(Issue), todo(TodoItem) }
    var id: String
    var tone: Tone
    var tag: String
    var title: String
    var detail: String
    var source: Source
    /// 能不能左滑直接派人处理
    var canDispatch: Bool
}

/// 排班里的一个时间点
struct PlanEvent: Identifiable, Hashable {
    var id: String { item.id + "@\(minute)" }
    var minute: Int
    var item: ScheduleItem
    var time: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

extension Store {
    // MARK: 首页

    var attention: [Attention] {
        let now = Date()
        return attentionAll.filter { (snoozed[$0.id] ?? .distantPast) < now }
    }

    var attentionAll: [Attention] {
        var out: [Attention] = []
        for t in todo {
            let title = (t.count.map { "\($0) " } ?? "") + t.title
            out.append(Attention(id: "todo:" + t.id, tone: .wait, tag: tag(for: t), title: title, detail: t.detail, source: .todo(t), canDispatch: false))
        }
        for p in problems {
            let full = p.detail.contains("100%") || p.bad
            out.append(Attention(id: "issue:" + p.id, tone: p.bad ? .bad : .wait, tag: p.id.hasPrefix("disk:") ? (full ? "满了" : "快满") : (p.bad ? "出问题" : "注意"),
                                 title: p.name, detail: p.detail, source: .issue(p), canDispatch: p.id != "hub"))
        }
        return out.sorted { rank($0) < rank($1) }
    }

    var snoozedCount: Int {
        let now = Date()
        return snoozed.values.filter { $0 > now }.count
    }

    private func rank(_ a: Attention) -> Int { a.tone == .bad ? 0 : (a.tone == .wait ? 1 : 2) }

    private func tag(for t: TodoItem) -> String {
        switch t.go {
        case .approvals, .dispatch: return "等点头"
        case .unit: return "扫码"
        case .capability: return "配置"
        case .tickets: return "没做成"
        case .issue: return "拍板"
        }
    }

    /// 稍后：明早 9 点再出现，并在那时提醒一次
    func snooze(_ a: Attention) {
        let cal = Calendar.current
        var next = cal.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
        if next <= Date() { next = cal.date(byAdding: .day, value: 1, to: next) ?? next }
        snoozed[a.id] = next
        guard Notifier.enabled else { return }
        let c = UNMutableNotificationContent()
        c.title = a.title
        c.body = a.detail
        c.sound = .default
        c.categoryIdentifier = Notifier.issueCategory
        c.userInfo = ["attention": a.id]
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: next)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "snooze:" + a.id, content: c,
                                                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }

    func unsnoozeAll() { snoozed = [:] }

    /// 派人处理一个巡检问题时，派活单的默认写法
    func dispatchDraft(for i: Issue) -> (title: String, prompt: String) {
        var p = "巡检发现：\(i.name)，\(i.detail)。"
        if !i.cause.isEmpty { p += "\n原因：\(i.cause)" }
        if !i.fix.isEmpty { p += "\n建议：\(i.fix)" }
        p += "\n先查清楚、列出可以怎么处理，涉及删除、花钱、改在用的服务的一律只出方案等我点头，不要直接动手。"
        return ("处理：" + i.name, p)
    }

    var researchKind: HubKind? { hub?.kinds.first { $0.id == "research" } ?? hub?.kinds.first { !$0.needsApproval } }

    // MARK: 计划

    var nowMinute: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let c = cal.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var planEvents: [PlanEvent] {
        var ev: [PlanEvent] = []
        for s in schedule {
            let mins = s.times.isEmpty ? s.timesText.compactMap(Store.minutes) : s.times
            for m in mins { ev.append(PlanEvent(minute: m, item: s)) }
        }
        return ev.sorted { $0.minute < $1.minute }
    }

    /// 从现在往后排一圈（过了今天的接到明天）
    var upcoming: [PlanEvent] {
        let ev = planEvents, n = nowMinute
        return ev.filter { $0.minute > n } + ev.filter { $0.minute <= n }
    }

    /// 下一个时间点上的所有事
    var nextBatch: [PlanEvent] {
        guard let first = upcoming.first else { return [] }
        return planEvents.filter { $0.minute == first.minute }
    }

    static func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    // MARK: 需求与想法

    var tickets7d: [Ticket] {
        let t7 = Date().addingTimeInterval(-7 * 86400)
        return tickets.filter { ($0.created ?? .distantPast) > t7 }
    }

    func ticketCount(_ stage: String) -> Int { tickets.filter { $0.stage == stage }.count }

    var stagesOrDefault: [String] { ticketStages.isEmpty ? ["刚收到", "执行中", "没做成", "完成", "搁置"] : ticketStages }

    var capsUsedToday: Int {
        let start = Calendar.current.startOfDay(for: Date())
        return capabilities.filter { ($0.lastAt ?? .distantPast) > start }.count
    }

    // MARK: 搜索

    struct Hit: Identifiable, Hashable {
        enum Kind: String { case unit = "员工", ticket = "工单", capability = "能力", project = "项目", session = "会话", schedule = "排班" }
        var id: String { kind.rawValue + key }
        var kind: Kind
        var key: String
        var title: String
        var detail: String
    }

    func search(_ q: String) -> [Hit] {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        func has(_ s: String...) -> Bool { s.contains { $0.localizedCaseInsensitiveContains(q) } }
        var out: [Hit] = []
        out += units.filter { has($0.name, $0.job, $0.key, $0.desc) }.prefix(12)
            .map { Hit(kind: .unit, key: $0.id, title: $0.displayName, detail: Machine.short($0.machine) + " · " + $0.stateLabel) }
        out += projects.filter { has($0.name, $0.goal, $0.status) }.prefix(8)
            .map { Hit(kind: .project, key: $0.id, title: $0.name, detail: $0.status.isEmpty ? $0.goal : $0.status) }
        out += capabilities.filter { has($0.name, $0.what, $0.trigger) }.prefix(8)
            .map { Hit(kind: .capability, key: $0.id, title: $0.name, detail: $0.what) }
        out += tickets.filter { has($0.title, $0.category, $0.bot) }.prefix(12)
            .map { Hit(kind: .ticket, key: $0.id, title: $0.title, detail: $0.bot + " · " + $0.stage) }
        out += sessions.filter { has($0.title, $0.project, $0.preview) }.prefix(12)
            .map { Hit(kind: .session, key: $0.machine + "\u{1}" + $0.sid, title: $0.displayTitle, detail: Machine.short($0.machine) + " · " + $0.project) }
        out += schedule.filter { has($0.name, $0.job) }.prefix(8)
            .map { Hit(kind: .schedule, key: $0.unit, title: $0.name, detail: $0.timesText.prefix(3).joined(separator: " ") + " · " + Machine.short($0.machine)) }
        return out
    }
}
