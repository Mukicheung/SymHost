import SwiftUI

struct TownDestination: View {
    @Environment(Store.self) private var store
    var route: TownRoute
    var isSheet: Bool = false
    var onClose: (() -> Void)? = nil

    private var hasOwnHeader: Bool {
        switch route {
        case .usage, .dispatch: return true
        default: return false
        }
    }

    private var headerTitle: String {
        switch route {
        case .machine(let id):
            return store.machines.first(where: { $0.id == id })?.name ?? Product.fullName[id] ?? id
        case .unit(let id):
            return store.units.first(where: { $0.key == id })?.name ?? "服务详情"
        case .issue: return "问题详情"
        case .storage: return "磁盘与存储池"
        case .projects: return "全部项目"
        case .project(let id): return id
        case .web: return "在线服务"
        case .tickets: return "工单台账"
        case .ticket: return "工单详情"
        case .capabilities: return "技能与能力"
        case .capability(let id): return id
        case .schedule: return "定时排班"
        case .crew(let m): return m.map { Machine.short($0) + " 的服务" } ?? "后台服务"
        case .city: return "全屋架构图"
        case .settings: return "设置"
        case .ideas: return "选题池"
        case .plan: return "路线图"
        case .infra: return "基础设施"
        case .usage: return "用量"
        case .dispatch: return "派活"
        case .cliSessions: return "后台会话记录"
        case .islandHub: return "灵动岛与小组件"
        }
    }

    var body: some View {
        Group {
            switch route {
            case .machine(let id): MachineDetail(id: id)
            case .unit(let id): UnitDetail(id: id)
            case .issue(let k): IssueDetail(key: k)
            case .storage: StorageView()
            case .projects: ProjectsDistrict()
            case .project(let id): ProjectDetail(id: id)
            case .web: WebServicesView()
            case .tickets(let s): TicketsView(stage: s ?? "全部")
            case .ticket(let id): TicketDetail(id: id)
            case .capabilities: CapsDistrict()
            case .capability(let id): CapabilityDetail(id: id)
            case .schedule: ScheduleView()
            case .crew(let m): CrewView(machine: m)
            case .city(let q): CityView(query: q)
            case .settings: SettingsView()
            case .ideas: IdeasDistrict()
            case .plan: PlanDistrict()
            case .infra(let id): InfraDistrict(current: id)
            case .usage: UsageView(isSheet: isSheet, onClose: onClose)
            case .dispatch: DispatchView(isSheet: isSheet, onClose: onClose)
            case .cliSessions: SessionsView()
            case .islandHub: IslandControlSheet()
            }
        }
        .navigationTitle(headerTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

// MARK: 机器

struct MachineDetail: View {
    @Environment(Store.self) private var store
    var id: String

    var body: some View {
        let m = store.machines.first { $0.id == id }
        Page {
            if let m {
                Card {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.name).font(.title2.weight(.semibold))
                            Text([m.role, m.spec].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(T.sub)
                        }
                        Spacer()
                        Tag(text: !m.online ? "离线" : (m.busy ? "忙" : "在线"), tone: !m.online ? .off : (m.busy ? .work : .calm))
                    }
                    if !m.assignment.isEmpty {
                        Text(m.assignment).font(.subheadline).foregroundStyle(T.sub).padding(.top, 10)
                    }
                }

                if m.online && !m.stats.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(m.stats, id: \.label) { s in
                            Card(padding: 14) {
                                Text(s.label).font(.footnote).foregroundStyle(T.sub)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(s.value).font(.num(28))
                                    Text(s.unit).font(.footnote).foregroundStyle(T.sub)
                                }
                                .padding(.top, 2)
                                if let meter = s.meter { Meter(value: meter, bad: 95).padding(.top, 6) }
                                Text(s.note.isEmpty ? " " : s.note).font(.caption).foregroundStyle(T.faint).lineLimit(1).padding(.top, 6)
                            }
                        }
                    }
                }

                if !m.services.isEmpty || !(store.gpuPorts[id] ?? []).isEmpty {
                    SectionTitle(title: "服务")
                    CardList {
                        let list = m.services.isEmpty ? (store.gpuPorts[id] ?? []) : m.services
                        ForEach(Array(list.enumerated()), id: \.offset) { i, s in
                            if i > 0 { Divider2(inset: 40) }
                            Row(title: s.name, value: s.up ? "正常" : "没开", chevron: false) { Dot(tone: s.up ? .calm : .bad).frame(width: 14) }
                        }
                    }
                }

                let disks = store.localDisks.filter { $0.host == id }
                if !disks.isEmpty {
                    SectionTitle(title: "磁盘")
                    Card {
                        VStack(spacing: 14) {
                            ForEach(disks) { d in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(d.name).font(.subheadline)
                                        Spacer()
                                        Text("\(Int(d.pct))% · 剩 \(d.avail.replacingOccurrences(of: "i", with: ""))").font(.subheadline.monospacedDigit()).foregroundStyle(d.pct >= 95 ? .red : T.sub)
                                    }
                                    Meter(value: d.pct, bad: 95)
                                }
                            }
                        }
                    }
                }

                let us = store.units(on: id)
                if !us.isEmpty {
                    SectionTitle(title: "这台机器上的员工", trailing: "\(us.filter { $0.state == "on" }.count)/\(us.count) 在岗")
                    UnitList(units: Array(us.sorted(by: unitOrder).prefix(12)))
                    if us.count > 12 {
                        NavigationLink(value: TownRoute.crew(id)) {
                            Text("全部 \(us.count) 个").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle(Machine.short(id))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.loadLive() }
    }
}

func unitOrder(_ a: Unit, _ b: Unit) -> Bool {
    let o = ["sick": 0, "on": 1, "rest": 2, "off": 3]
    return (o[a.state] ?? 4, a.name) < (o[b.state] ?? 4, b.name)
}

struct UnitList: View {
    var units: [Unit]
    var body: some View {
        CardList {
            ForEach(Array(units.enumerated()), id: \.element.id) { i, u in
                if i > 0 { Divider2(inset: 40) }
                NavigationLink(value: TownRoute.unit(u.id)) {
                    Row(title: u.name, subtitle: u.job, value: u.stateLabel) { Dot(tone: u.tone).frame(width: 14) }
                }.buttonStyle(.plain)
            }
        }
    }
}

// MARK: 员工

struct UnitDetail: View {
    @Environment(Store.self) private var store
    var id: String
    var body: some View {
        Page {
            if let u = store.unit(id) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(u.displayName).font(.title2.weight(.bold))
                    Text([u.shortName, "住在 " + (Product.fullName[u.machine] ?? Machine.short(u.machine))].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(T.sub)
                }
                .padding(.horizontal, 4).padding(.top, 6)
                let st = Unit.stateName[u.state] ?? u.stateLabel
                Stat3(items: [(st, u.stateText.isEmpty || u.stateText == st ? "现在" : u.stateText, u.state == "on" ? .work : (u.state == "sick" ? .bad : nil)),
                              (u.todayN.map(String.init) ?? "—", "今天干了几次", nil),
                              (u.totalN.map(String.init) ?? "—", "开机以来", nil)])
                if !u.desc.isEmpty { Text(u.desc).font(.body).foregroundStyle(T.ink).padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true) }
                if let i = store.issue(u.issueKey) {
                    NavigationLink(value: TownRoute.issue(i.id)) {
                        Row(title: i.name, subtitle: i.detail) { Dot(tone: .bad).frame(width: 14) }
                            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
                    }.buttonStyle(.plain)
                }
                CardList {
                    KV(k: "排班", v: u.schedule.isEmpty ? "—" : u.schedule)
                    if !u.todayBasis.isEmpty { Divider2(); KV(k: "怎么算的", v: u.todayBasis) }
                    if !u.lastText.isEmpty { Divider2(); KV(k: "最近一次", v: u.lastText + (u.lastAt == nil ? "" : " · " + Fmt.ago(u.lastAt))) }
                    Divider2(); KV(k: "岗位编号", v: u.key)
                }
                if let k = store.researchKind {
                    PillButton(title: "派人去查它", symbol: "paperplane") {
                        Router.shared.sheet = .compose(k.id, "查一下：" + u.displayName,
                            "小镇里的「\(u.displayName)」（\(Machine.short(u.machine)) 上的 \(u.key)）现在是「\(u.stateLabel)」。查清楚它最近干得怎么样、有没有出错，给我一句结论和要不要处理。只查不改。")
                    }
                    .padding(.top, 6)
                }
            } else {
                EmptyState(symbol: "person.crop.circle.badge.questionmark", title: "找不到这个员工")
            }
        }
        .navigationTitle("身份卡")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CrewView: View {
    @Environment(Store.self) private var store
    var machine: String?
    @State private var q = ""
    @State private var filter = "全部"

    var body: some View {
        let list = store.units
            .filter { machine == nil || $0.machine == machine }
            .filter { filter == "全部" || $0.stateLabel == filter || Unit.stateName[$0.state] == filter }
            .filter { q.isEmpty || ($0.name + $0.job + $0.key).localizedCaseInsensitiveContains(q) }
            .sorted(by: unitOrder)
        Page {
            MatteSegmentedBar(items: ["全部", "在岗", "下班中", "不舒服", "请假"], selection: $filter) { $0 }
            if list.isEmpty { EmptyState(symbol: "person.2", title: "没有符合的员工") } else { UnitList(units: list) }
        }
        .searchable(text: $q, prompt: "名字、岗位")
        .navigationTitle(machine.map { Machine.short($0) + " 的员工" } ?? "员工")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 问题

struct IssueDetail: View {
    @Environment(Store.self) private var store
    var key: String
    var body: some View {
        Page {
            if key == "hub", let h = store.hub {
                Card {
                    Tag(text: "出问题", tone: .bad)
                    Text("派活中枢").font(.title2.weight(.semibold)).padding(.top, 8)
                    Text(h.alertText).font(.body).padding(.top, 6)
                }
            } else if let i = store.issue(key) {
                Card {
                    HStack {
                        Tag(text: i.needsBoss ? "等你拍板" : "出问题", tone: i.needsBoss ? .wait : .bad)
                        Text(i.group).font(.footnote).foregroundStyle(T.sub)
                        Spacer()
                        if let s = i.since { Text("从 " + Fmt.ago(s) + " 起").font(.footnote).foregroundStyle(T.sub) }
                    }
                    Text(i.name).font(.title2.weight(.semibold)).padding(.top, 10)
                    Text(i.detail).font(.body).foregroundStyle(T.sub).padding(.top, 4)
                }
                if !i.cause.isEmpty || !i.fix.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 16) {
                            TextBlock(title: "原因", text: i.cause)
                            TextBlock(title: "怎么办", text: i.fix)
                        }
                    }
                }
                VStack(spacing: 10) {
                    if let k = store.researchKind {
                        PillButton(title: "派人处理", symbol: "paperplane") {
                            let d = store.dispatchDraft(for: i)
                            Router.shared.sheet = .compose(k.id, d.title, d.prompt)
                        }
                    }
                    PillButton(title: "明早再提醒", primary: false) {
                        if let a = store.attention.first(where: { $0.id == "issue:" + i.id }) { store.snooze(a) }
                        Router.shared.sheet = nil
                    }
                }
                .padding(.top, 4)
                let related = store.units.filter { $0.issueKey == key }
                if !related.isEmpty {
                    SectionTitle(title: "相关员工")
                    UnitList(units: related)
                }
            } else {
                EmptyState(symbol: "checkmark.circle", title: "这个问题已经好了")
            }
        }
        .navigationTitle("问题")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 存储

struct StorageView: View {
    @Environment(Store.self) private var store
    var body: some View {
        Page {
            ForEach(store.nas) { n in
                SectionTitle(title: n.name + " NAS", trailing: n.cpu.map { "CPU \(Int($0))% · 内存 \(Int(n.memTotal > 0 ? n.memUsed / n.memTotal * 100 : 0))%" })
                Card {
                    VStack(spacing: 16) {
                        ForEach(n.vols) { v in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(v.mount.replacingOccurrences(of: "/", with: "")).font(.headline)
                                    if !v.raid.isEmpty { Text(v.raid.uppercased()).font(.caption).foregroundStyle(T.sub) }
                                    Spacer()
                                    Text("\(Int(v.pct.rounded()))%").font(.num(17)).foregroundStyle(v.pct >= 95 ? .red : T.ink)
                                }
                                Meter(value: v.pct, bad: 95, height: 6)
                                Text("已用 \(Fmt.bytes(v.used)) / \(Fmt.bytes(v.total)) · 剩 \(Fmt.bytes(v.avail)) · \(v.disks.count) 块盘")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(T.sub)
                            }
                        }
                    }
                }
                if !n.disks.isEmpty {
                    CardList {
                        ForEach(Array(n.disks.enumerated()), id: \.offset) { i, d in
                            if i > 0 { Divider2() }
                            Row(title: d.model.trimmingCharacters(in: .whitespaces), subtitle: d.dev, value: Fmt.bytes(d.size) + (d.ssd ? " · 固态" : ""), chevron: false)
                        }
                    }
                }
            }
            if !store.localDisks.isEmpty {
                SectionTitle(title: "Mac 的盘")
                Card {
                    VStack(spacing: 14) {
                        ForEach(store.localDisks) { d in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(Machine.short(d.host) + " · " + d.name).font(.subheadline)
                                    Spacer()
                                    Text("\(Int(d.pct))% · 剩 \(d.avail.replacingOccurrences(of: "i", with: ""))").font(.subheadline.monospacedDigit()).foregroundStyle(d.pct >= 95 ? .red : T.sub)
                                }
                                Meter(value: d.pct, bad: 95)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("存储")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.loadLive() }
    }
}

// MARK: 项目、网页服务

struct ProjectsView: View {
    @Environment(Store.self) private var store
    @State private var q = ""
    var body: some View {
        let list = store.projects.filter { q.isEmpty || ($0.name + $0.goal).localizedCaseInsensitiveContains(q) }
            .sorted { ($0.tone == .bad ? 0 : 1, $1.lastChange ?? .distantPast) < ($1.tone == .bad ? 0 : 1, $0.lastChange ?? .distantPast) }
        Page {
            CardList {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Divider2(inset: 40) }
                    NavigationLink(value: TownRoute.project(p.id)) {
                        Row(title: p.name, subtitle: p.status.isEmpty ? p.goal : p.status, value: Fmt.ago(p.lastChange)) {
                            Dot(tone: p.tone == .bad ? .bad : .calm).frame(width: 14)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
        .searchable(text: $q, prompt: "项目名")
        .navigationTitle("项目")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ProjectDetail: View {
    @Environment(Store.self) private var store
    var id: String
    @State private var share = false
    var body: some View {
        Page {
            if let p = store.projects.first(where: { $0.id == id }) {
                Card {
                    HStack {
                        Text(p.name).font(.title2.weight(.semibold))
                        Spacer()
                        if p.tone == .bad { Tag(text: "有问题", tone: .bad) }
                    }
                    if !p.goal.isEmpty { Text(p.goal).font(.body).padding(.top, 8) }
                }
                CardList {
                    if !p.status.isEmpty { KV(k: "进展", v: p.status); Divider2() }
                    if !p.statusBasis.isEmpty { KV(k: "依据", v: p.statusBasis); Divider2() }
                    if p.lastChange != nil { KV(k: "最近改动", v: Fmt.ago(p.lastChange)); Divider2() }
                    KV(k: "员工", v: "\(p.unitsOn)/\(p.units) 在岗")
                }
                if !p.issues.isEmpty {
                    SectionTitle(title: "问题", tone: .bad, count: p.issues.count)
                    CardList {
                        ForEach(Array(p.issues.enumerated()), id: \.offset) { i, s in
                            if i > 0 { Divider2(inset: 40) }
                            Row(title: s, chevron: false) { Dot(tone: .bad).frame(width: 14) }
                        }
                    }
                }
            }
        }
        .navigationTitle("项目")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { share = true } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("分享")
            }
        }
        .sheet(isPresented: $share) {
            if let p = store.projects.first(where: { $0.id == id }) { SharePreview(card: .project(p)) }
        }
    }
}

struct WebServicesView: View {
    @Environment(Store.self) private var store
    var body: some View {
        let groups = Dictionary(grouping: store.webUnits, by: \.machine)
        let orderedKeys = store.machines.map(\.id).filter { groups[$0] != nil } + groups.keys.filter { k in !store.machines.contains(where: { $0.id == k }) }.sorted()
        Page {
            ForEach(orderedKeys, id: \.self) { m in
                SectionTitle(title: store.machines.first(where: { $0.id == m })?.name ?? Machine.short(m))
                UnitList(units: groups[m]!.sorted(by: unitOrder))
            }
        }
        .navigationTitle("网页服务")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 工单

struct TicketsView: View {
    @Environment(Store.self) private var store
    @State var stage: String
    var body: some View {
        let stages = ["全部"] + (store.ticketStages.isEmpty ? ["刚收到", "执行中", "没做成", "完成", "搁置"] : store.ticketStages)
        let list = store.tickets.filter { stage == "全部" || $0.stage == stage }
        Page {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(stages, id: \.self) { s in
                        let n = s == "全部" ? store.tickets.count : store.tickets.filter { $0.stage == s }.count
                        Chip(text: "\(s) \(n)", on: stage == s) { stage = s }
                    }
                }
            }
            if list.isEmpty { EmptyState(symbol: "tray", title: "这一栏是空的") }
            else {
                CardList {
                    ForEach(Array(list.prefix(80).enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Divider2(inset: 40) }
                        NavigationLink(value: TownRoute.ticket(t.id)) {
                            Row(title: t.title, subtitle: [t.bot, t.category].filter { !$0.isEmpty }.joined(separator: " · "), value: Fmt.ago(t.updated)) {
                                Dot(tone: t.tone).frame(width: 14)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("协作工单")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TicketDetail: View {
    @Environment(Store.self) private var store
    var id: String
    var body: some View {
        Page {
            if let t = store.tickets.first(where: { $0.id == id }) {
                Card {
                    HStack { Tag(text: t.stage, tone: t.tone); Text(t.bot).font(.footnote).foregroundStyle(T.sub); Spacer() }
                    Text(t.title).font(.title3.weight(.semibold)).padding(.top, 8)
                    Text("收到 " + Fmt.ago(t.created) + (t.rounds > 1 ? " · 第 \(t.rounds) 轮" : "")).font(.footnote).foregroundStyle(T.sub).padding(.top, 4)
                }
                if !t.messages.isEmpty {
                    SectionTitle(title: "原话")
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(t.messages.prefix(6).enumerated()), id: \.offset) { _, m in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(Fmt.ago(m.at)).font(.caption).foregroundStyle(T.faint)
                                    Text(Redact.secretsOnly(m.text)).font(.body)
                                }
                            }
                        }
                    }
                }
                if !t.steps.isEmpty {
                    SectionTitle(title: "处理过程")
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(t.steps.enumerated()), id: \.offset) { i, s in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(spacing: 0) {
                                        Circle().fill(s.ok == false ? Color.red : Color.primary.opacity(0.6)).frame(width: 7, height: 7).padding(.top, 6)
                                        if i < t.steps.count - 1 { Rectangle().fill(T.line).frame(width: 1).frame(maxHeight: .infinity) }
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.text).font(.subheadline)
                                        Text(Fmt.ago(s.at)).font(.caption).foregroundStyle(T.faint)
                                    }
                                    .padding(.bottom, 12)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("工单")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct Chip: View {
    var text: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(on ? Color(.systemBackground) : T.ink)
                .background(on ? Color.primary : T.card, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: 能力

struct CapabilitiesView: View {
    @Environment(Store.self) private var store
    var body: some View {
        Page {
            CardList {
                ForEach(Array(store.capabilities.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Divider2() }
                    NavigationLink(value: TownRoute.capability(c.id)) {
                        Row(title: c.name, subtitle: c.what, value: c.runs7d.map { "7 天 \($0) 次" } ?? "", lines: 2)
                    }.buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("能力")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CapabilityDetail: View {
    @Environment(Store.self) private var store
    var id: String
    var body: some View {
        Page {
            if let c = store.capabilities.first(where: { $0.id == id }) {
                Card {
                    Text(c.name).font(.title2.weight(.semibold))
                    Text(c.what).font(.body).padding(.top, 6)
                }
                HStack(spacing: 12) {
                    Card(padding: 14) { BigNumber(value: c.runs7d.map(String.init) ?? "—", unit: "次", caption: "最近 7 天", size: 28) }
                    Card(padding: 14) { BigNumber(value: c.success.map { "\(Int(($0 <= 1 ? $0 * 100 : $0).rounded()))" } ?? "—", unit: "%", caption: "成功率", size: 28) }
                }
                Card {
                    VStack(alignment: .leading, spacing: 16) {
                        TextBlock(title: "怎么叫它", text: c.trigger)
                        TextBlock(title: "交付什么", text: c.out)
                        TextBlock(title: "最近一次", text: c.lastText.isEmpty ? "" : Fmt.ago(c.lastAt) + " · " + c.lastText)
                        TextBlock(title: "备注", text: c.notes)
                        TextBlock(title: "次数怎么算", text: c.basis)
                    }
                }
                if let k = store.researchKind {
                    PillButton(title: "用它派个活", symbol: "paperplane") {
                        Router.shared.sheet = .compose(k.id, c.name + "：", "用「\(c.name)」这个能力：" + (c.trigger.isEmpty ? "" : "（\(c.trigger)）") + "\n要做的是：")
                    }
                }
            } else {
                EmptyState(symbol: "square.stack.3d.up.slash", title: "找不到这项能力")
            }
        }
        .navigationTitle("能力")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 排班与作息

struct ScheduleView: View {
    @Environment(Store.self) private var store
    var body: some View {
        let s = store.sleep
        Page {
            if s.exists {
                SectionTitle(title: "睡眠")
                Card {
                    HStack(alignment: .top) {
                        BigNumber(value: s["last"]["sleep_h"].double.map { String(format: "%.1f", $0) } ?? "—", unit: "小时", caption: "昨晚 · " + s["last"]["onset_text"].str + " 入睡")
                        Spacer()
                        BigNumber(value: s["avg_sleep_h_7"].double.map { String(format: "%.1f", $0) } ?? "—", unit: "小时", caption: "7 天平均")
                    }
                    let week = s["week"].array
                    if !week.isEmpty {
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, d in
                                let h = d["sleep_h"].double ?? 0
                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 3).fill(d["late"].bool ? Color.orange : Color.primary.opacity(0.7))
                                        .frame(height: max(4, CGFloat(h) * 7))
                                    Text(d["day"].str.suffix(2)).font(.caption2.monospacedDigit()).foregroundStyle(T.faint)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: 80, alignment: .bottom)
                        .padding(.top, 14)
                    }
                    if !s["note"].str.isEmpty { Text(s["note"].str).font(.footnote).foregroundStyle(T.sub).padding(.top, 10) }
                }
            }
            let groups = Dictionary(grouping: store.schedule, by: \.machine)
            let orderedKeys = store.machines.map(\.id).filter { groups[$0] != nil } + groups.keys.filter { k in !store.machines.contains(where: { $0.id == k }) }.sorted()
            ForEach(orderedKeys, id: \.self) { m in
                SectionTitle(title: (store.machines.first(where: { $0.id == m })?.name ?? Machine.short(m)) + " 的定时", trailing: "\(groups[m]!.count) 个")
                CardList {
                    ForEach(Array(groups[m]!.enumerated()), id: \.element.id) { i, it in
                        if i > 0 { Divider2() }
                        NavigationLink(value: TownRoute.unit(it.unit)) {
                            Row(title: it.name, subtitle: it.job + (it.timesText.isEmpty ? "" : " · " + it.timesText.prefix(4).joined(separator: " ")), value: it.nextText)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("排班与作息")
        .navigationBarTitleDisplayMode(.inline)
    }
}
