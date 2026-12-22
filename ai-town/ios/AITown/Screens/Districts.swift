import SwiftUI

/// 五个区共用的页面骨架：大标题 + 一行说明 + 内容，两侧留 20
struct District<Content: View>: View {
    var title: String
    var lede: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: K.gap) {
                Lede(text: lede).rise(0)
                content
            }
            .padding(.horizontal, K.side)
            .padding(.bottom, 40)
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

extension String {
    /// 「3 小时前」→「3小时」这种列表右边用的短写法
    var shortAgo: String {
        replacingOccurrences(of: " 分钟前", with: "分钟").replacingOccurrences(of: "今天 ", with: "")
    }
}

// MARK: 需求与想法

struct IdeasDistrict: View {
    @Environment(Store.self) private var store

    var body: some View {
        let doing = store.ticketCount("刚收到") + store.ticketCount("执行中")
        District(title: "需求与想法", lede: "飞书里说的每件事走到了哪一站") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(doing)").font(.num(44, .bold))
                    Text("张在路上").font(.subheadline).foregroundStyle(T.sub)
                }
                Text("近 7 天 \(store.tickets7d.count) 张 · 全部做完 \(store.ticketCount("完成")) 张")
                    .font(.footnote).foregroundStyle(T.sub).padding(.top, 4)
                stepper.padding(.top, 20)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .rise(1)

            Head(title: "最近的工单", note: "共 \(store.tickets.count) 张").reveal()
            CardList {
                ForEach(Array(store.tickets.prefix(14).enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Divider2() }
                    Button { present(.ticket(t.id)) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.title).font(.body).foregroundStyle(T.ink).lineLimit(1)
                                Text([t.bot, t.category].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(T.sub).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            if t.stage != "完成" { Tag(text: t.stage, tone: t.tone) }
                            Text(Fmt.ago(t.updated).shortAgo).font(.subheadline.monospacedDigit()).foregroundStyle(T.faint).lineLimit(1)
                        }
                        .padding(.horizontal, T.pad).padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ticket-\(i)")
                }
            }
            .reveal()
            if store.tickets.count > 14 {
                NavigationLink(value: TownRoute.tickets(nil)) {
                    Text("看全部 \(store.tickets.count) 张").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.plain).foregroundStyle(.blue)
            }

            if store.lmd["counts"].exists { lmd }
        }
    }

    /// 五站：刚收到 → 执行中 → 没做成 → 完成 → 搁置
    private var stepper: some View {
        let stages = store.stagesOrDefault
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stages.enumerated()), id: \.offset) { i, s in
                let n = store.ticketCount(s)
                VStack(spacing: 6) {
                    ZStack {
                        if i > 0 { Rectangle().fill(T.line).frame(height: 1).offset(x: -30).frame(width: 60) }
                        Circle().fill(n > 0 ? stageTone(s).color : Color(.quaternaryLabel)).frame(width: 9, height: 9)
                    }
                    .frame(height: 10)
                    Text("\(n)").font(.num(17, .bold)).foregroundStyle(n > 0 ? T.ink : T.faint)
                    Text(s).font(.caption2).foregroundStyle(T.sub).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func stageTone(_ s: String) -> Tone {
        switch s { case "没做成": return .bad; case "执行中": return .work; case "刚收到": return .wait; default: return .calm }
    }

    private var lmd: some View {
        let L = store.lmd, c = L["counts"]
        let parts: [(String, String, Color)] = [("done", "完成", .blue), ("working", "进行中", .blue.opacity(0.55)), ("queued", "排队", .indigo),
                                                ("failed", "失败", .red), ("skip", "跳过", Color(.systemGray3))]
        return VStack(alignment: .leading, spacing: K.gap) {
            Head(title: "LMD 设备适配", note: "旁边那条子流水线").reveal()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Int((L["success_rate"].double ?? 0) * 100))").font(.num(40, .bold))
                    Text("% 成功").font(.subheadline).foregroundStyle(T.sub)
                }
                Text(L["stages"].str).font(.caption).foregroundStyle(T.sub).padding(.top, 4)
                GeometryReader { g in
                    let total = max(1, parts.reduce(0) { $0 + c[$1.0].num })
                    HStack(spacing: 2) {
                        ForEach(parts, id: \.0) { p in
                            Rectangle().fill(p.2).frame(width: max(0, (g.size.width - 8) * c[p.0].num / total))
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 8)
                .padding(.top, 16)
                FlowRow(spacing: 12) {
                    ForEach(parts, id: \.0) { p in
                        HStack(spacing: 5) {
                            Circle().fill(p.2).frame(width: 7, height: 7)
                            Text("\(p.1) \(c[p.0].int)").font(.caption.monospacedDigit()).foregroundStyle(T.sub)
                        }
                    }
                }
                .padding(.top, 12)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .reveal()

            CardList {
                ForEach(Array(L["recent"].array.prefix(5).enumerated()), id: \.offset) { i, r in
                    if i > 0 { Divider2(inset: 40) }
                    Row(title: r["name"].str.filter { !$0.isASCII || $0.isLetter || $0.isNumber || " :-_.".contains($0) },
                        subtitle: r["stage"].str + " · " + String(r["time"].str.dropFirst(11).prefix(5)), chevron: false) {
                        Dot(tone: r["status"].str == "working" ? .work : (r["status"].str == "failed" ? .bad : .calm)).frame(width: 14)
                    }
                }
            }
            .reveal()
        }
    }
}

/// 自动换行的一排小标签
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > w, x > 0 { x = 0; y += line + 6; line = 0 }
            x += s.width + spacing; line = max(line, s.height)
        }
        return CGSize(width: w, height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > b.maxX, x > b.minX { x = b.minX; y += line + 6; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += s.width + spacing; line = max(line, s.height)
        }
    }
}

// MARK: 具体功能

struct CapsDistrict: View {
    @Environment(Store.self) private var store
    var body: some View {
        let list = store.capabilities.sorted { ($0.lastAt ?? .distantPast) > ($1.lastAt ?? .distantPast) }
        District(title: "具体功能", lede: "\(list.count) 个能力，近 7 天用了几次") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: K.gap), GridItem(.flexible(), spacing: K.gap)], spacing: K.gap) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                    let live = (c.lastAt ?? .distantPast) > Date().addingTimeInterval(-3 * 3600)
                    Button { present(.capability(c.id)) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 6) {
                                Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(T.ink).lineLimit(1)
                                Spacer(minLength: 0)
                                if live { Circle().fill(Color.blue).frame(width: 7, height: 7) }
                            }
                            Spacer(minLength: 14)
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(c.runs7d.map(String.init) ?? "—").font(.num(28, .bold)).foregroundStyle(T.ink)
                                if c.runs7d != nil { Text("次").font(.footnote).foregroundStyle(T.sub) }
                            }
                            Text(c.lastAt.map { "上次 " + Fmt.ago($0) } ?? "还没用过").font(.caption).foregroundStyle(T.sub).lineLimit(1).padding(.top, 2)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
                        .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
                        .opacity(c.runs7d == 0 || c.runs7d == nil ? 0.62 : 1)
                    }
                    .buttonStyle(.press)
                    .rise(i, base: 0.05)
                    .accessibilityIdentifier("cap-\(i)")
                }
            }
        }
    }
}

// MARK: 独立项目

struct ProjectsDistrict: View {
    @Environment(Store.self) private var store
    var body: some View {
        let list = store.projects.sorted { ($0.tone == .bad ? 0 : 1, $1.lastChange ?? .distantPast) < ($1.tone == .bad ? 0 : 1, $0.lastChange ?? .distantPast) }
        District(title: "独立项目", lede: "\(list.count) 个项目和给它们干活的人") {
            CardList {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Divider2() }
                    Button { present(.project(p.id)) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.name).font(.body.weight(.medium)).foregroundStyle(T.ink).lineLimit(1)
                                Spacer()
                                if p.units > 0 { Text("\(p.unitsOn)/\(p.units) 在岗").font(.subheadline.monospacedDigit()).foregroundStyle(T.sub) }
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(T.faint)
                            }
                            (p.tone == .bad ? Text("● 有问题 · ").foregroundStyle(.red) : Text(""))
                                .font(.subheadline) + Text([p.status, p.goal].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(T.sub)
                            if p.units > 0 {
                                Meter(value: Double(p.unitsOn) / Double(max(1, p.units)) * 100, tone: p.tone == .bad ? .bad : nil, height: 3).padding(.top, 2)
                            }
                        }
                        .lineLimit(1)
                        .padding(.horizontal, T.pad).padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("project-\(i)")
                }
            }
            .rise(1)
        }
    }
}

// MARK: 计划与汇报

struct PlanDistrict: View {
    @Environment(Store.self) private var store
    var body: some View {
        let next = store.nextBatch
        let s = store.sleep
        District(title: "计划与汇报", lede: "今天的排班和你的睡眠") {
            timeline.rise(1)

            if let n = next.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text("下一件 · " + n.time).font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                    Text(next.prefix(2).map(\.item.name).joined(separator: "、") + (next.count > 2 ? " 等 \(next.count) 件" : ""))
                        .font(.title3.weight(.bold)).foregroundStyle(T.ink)
                    Text(n.item.job + " · " + (Product.fullName[n.item.machine] ?? Machine.short(n.item.machine))).font(.footnote).foregroundStyle(T.sub)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
                .rise(2)
            }

            if s.exists {
                Head(title: "睡眠", note: "智能睡眠监测").reveal()
                sleep(s).reveal()
            }

            Head(title: "今天的排班", note: "\(store.schedule.count) 个定时").reveal()
            CardList {
                ForEach(Array(store.upcoming.prefix(8).enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Divider2(inset: 70) }
                    Button { present(.unit(e.item.unit)) } label: {
                        HStack(spacing: 14) {
                            Text(e.time).font(.num(15, .semibold)).foregroundStyle(T.ink).frame(width: 48, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.item.name).font(.body).foregroundStyle(T.ink).lineLimit(1)
                                Text(e.item.job + " · " + Machine.short(e.item.machine)).font(.subheadline).foregroundStyle(T.sub).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, T.pad).padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .reveal()
            NavigationLink(value: TownRoute.schedule) {
                Text("按机器看全部定时").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .buttonStyle(.plain).foregroundStyle(.blue)
        }
    }

    /// 24 小时横向时间轴，一分钟一点，打开时停在「现在」
    private var timeline: some View {
        let byMin = Dictionary(grouping: store.planEvents, by: \.minute)
        let now = store.nowMinute
        let next = store.nextBatch.first?.minute
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                ZStack(alignment: .bottomLeading) {
                    ForEach(0...24, id: \.self) { h in
                        Rectangle().fill(T.line).frame(width: 0.5, height: h % 3 == 0 ? 12 : 6).offset(x: CGFloat(h * 60))
                        if h % 3 == 0, h < 24 {
                            Text(String(format: "%02d:00", h)).font(.caption2.monospacedDigit()).foregroundStyle(T.faint)
                                .fixedSize().offset(x: CGFloat(h * 60) + 4, y: 16)
                        }
                    }
                    ForEach(byMin.keys.sorted(), id: \.self) { m in
                        Capsule().fill(m == next ? Color.orange : Color.primary.opacity(0.55))
                            .frame(width: 5, height: CGFloat(12 + min(byMin[m]!.count, 6) * 10))
                            .offset(x: CGFloat(m) - 2.5, y: -14)
                    }
                    VStack(spacing: 4) {
                        Text("现在 " + Fmt.hm(Date())).font(.caption2.weight(.bold)).foregroundStyle(.blue).fixedSize()
                        Rectangle().fill(Color.blue).frame(width: 1.5, height: 92)
                    }
                    .offset(x: CGFloat(now) - 20, y: -10)
                    Color.clear.frame(width: 1, height: 1).offset(x: CGFloat(max(0, now - 150))).id("now")
                }
                .frame(width: 1440 + 40, height: 140, alignment: .bottomLeading)
                .padding(.bottom, 22)
                .padding(.horizontal, 16)
            }
            .onAppear { proxy.scrollTo("now", anchor: .leading) }
        }
        .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    private func sleep(_ s: JSON) -> some View {
        let last = s["last"]
        let week = s["week"].array
        let maxH = max(8, week.map { $0["sleep_h"].double ?? 0 }.max() ?? 8)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                bigCell(last["onset_text"].str.isEmpty ? "—" : last["onset_text"].str, "", "昨晚入睡", tone: last["late"].bool ? .wait : nil)
                bigCell(last["sleep_h"].double.map { String(format: "%.1f", $0) } ?? "—", "小时", "睡了多久")
            }
            HStack(alignment: .top) {
                bigCell("\(s["late_streak"].int)", "晚", "连续晚于 " + s["late_line"].str + " 睡", size: 28)
                bigCell(s["avg_sleep_h_7"].double.map { String(format: "%.1f", $0) } ?? "—", "小时", "近 7 晚平均", size: 28)
            }
            if !week.isEmpty {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, d in
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(d["late"].bool ? Color.orange : Color.primary.opacity(0.7))
                                .frame(height: max(4, CGFloat((d["sleep_h"].double ?? 0) / maxH) * 62))
                            Text(String(d["day"].str.suffix(2))).font(.caption2.monospacedDigit()).foregroundStyle(T.faint)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 84, alignment: .bottom)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    private func bigCell(_ v: String, _ unit: String, _ k: String, size: CGFloat = 36, tone: Tone? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v).font(.num(size, .bold)).foregroundStyle(tone?.color ?? T.ink)
                if !unit.isEmpty { Text(unit).font(.footnote).foregroundStyle(T.sub) }
            }
            Text(k).font(.caption).foregroundStyle(T.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 基础设施

struct InfraDistrict: View {
    @Environment(Store.self) private var store
    @State var current: String

    private var allNodeIds: [String] {
        let ids = store.machines.map(\.id) + store.nas.map(\.id)
        return ids.isEmpty ? ["local"] : ids
    }

    var body: some View {
        District(title: "基础设施", lede: "\(allNodeIds.count) 台设备与常驻守护服务") {
            TabView(selection: $current) {
                ForEach(allNodeIds, id: \.self) { id in
                    slide(id).tag(id).padding(.bottom, 40)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .interactive))
            .frame(height: 500)
            .padding(.horizontal, -K.side)
            .rise(1)

            crew.id(current).transition(.opacity)
        }
        .animation(Motion.spring, value: current)
    }

    private func slide(_ id: String) -> some View {
        let m = store.machines.first { $0.id == id }
        let n = store.nas.first { $0.id == id }
        let online = m?.online ?? (n != nil)
        return VStack(spacing: 0) {
            Group {
                if n != nil, let n {
                    Bays(nas: n).frame(height: 230)
                } else if let img = Product.image(id, kind: m?.kind ?? "", hint: m?.imageHint ?? "") {
                    Image(img).resizable().scaledToFit()
                        .frame(maxWidth: 270, maxHeight: 190)
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 18)
                        .saturation(online ? 1 : 0).opacity(online ? 1 : 0.45)
                } else {
                    Image(systemName: "externaldrive").font(.system(size: 64, weight: .thin)).foregroundStyle(T.faint).frame(height: 190)
                }
            }
            .padding(.top, 10)
            Text(m?.name ?? n.map { "\($0.name) NAS" } ?? Product.fullName[id] ?? id).font(.title2.weight(.bold)).padding(.top, 18)
            Text(role(id, m, online)).font(.footnote).foregroundStyle(T.sub).lineLimit(1).padding(.top, 4).padding(.horizontal, 24)
            HStack(spacing: 0) {
                ForEach(Array(stats(id, m, n).enumerated()), id: \.offset) { _, s in
                    VStack(spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(s.0).font(.num(24, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                            Text(s.1).font(.caption2).foregroundStyle(T.sub).lineLimit(1)
                        }
                        Text(s.2).font(.caption).foregroundStyle(T.sub)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 20)
            .padding(.horizontal, 16)
            NavigationLink(value: n != nil ? TownRoute.storage : TownRoute.machine(id)) {
                Text(n != nil ? "看每个存储池和硬盘" : "看服务和磁盘").font(.footnote.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .foregroundStyle(T.ink)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.top, 18)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func role(_ id: String, _ m: Machine?, _ online: Bool) -> String {
        if let m { return online ? [m.role, m.spec].filter { !$0.isEmpty }.joined(separator: " · ") : "关机了" }
        if let n = store.nas.first(where: { $0.id == id }) {
            let hdd = n.disks.filter { !$0.ssd }.count, ssd = n.disks.filter(\.ssd).count
            return (id == "synology" ? "主存储" : "备份与部署") + " · \(hdd) 块机械盘" + (ssd > 0 ? " + \(ssd) 块固态" : "")
        }
        return "没连上"
    }

    private func stats(_ id: String, _ m: Machine?, _ n: NAS?) -> [(String, String, String)] {
        if let n {
            let pool = n.vols.filter { $0.total > 1e11 }
            let total = pool.reduce(0) { $0 + $1.total }, used = pool.reduce(0) { $0 + $1.used }
            return [(n.cpu.map { String(format: "%.0f", $0) } ?? "—", "%", "处理器"),
                    (String(format: "%.0f", n.memUsed / 1_073_741_824), n.memTotal > 0 ? String(format: "/%.0fG", n.memTotal / 1_073_741_824) : "G", "内存"),
                    (total > 0 ? "\(Int(used / total * 100))" : "—", "%", "存储用了"),
                    (Fmt.bytes(max(0, total - used)).split(separator: " ").first.map(String.init) ?? "—", Fmt.bytes(max(0, total - used)).split(separator: " ").last.map(String.init) ?? "", "还剩")]
        }
        guard let m, m.online else { return [("—", "", "CPU"), ("—", "", "内存"), ("—", "", "GPU"), ("—", "", "功耗")] }
        if !m.stats.isEmpty && (id == "studio" || id == "mini" || id == "m6") {
            return m.stats.prefix(4).map { ($0.value, $0.unit.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "GB", with: "G"), $0.label) }
        }
        var out: [(String, String, String)] = []
        out.append((m.gpu.map { "\(Int($0))" } ?? "—", "%", "GPU"))
        if let v = m.vramGB { out.append((String(format: "%.1f", v.0), String(format: "/%.0fG", v.1), "显存")) }
        else { out.append((m.memPct.map { "\(Int($0))" } ?? "—", "%", "内存")) }
        out.append((m.power.map { "\(Int($0))" } ?? "—", "W", "功耗"))
        out.append((m.temp.map { "\(Int($0))" } ?? (m.cpu.map { "\(Int($0))" } ?? "—"), m.temp != nil ? "°" : "%", m.temp != nil ? "温度" : "CPU"))
        return out
    }

    private var crew: some View {
        let list = store.units(on: current)
        let order = ["sick", "on", "rest", "off"]
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return VStack(alignment: .leading, spacing: 10) {
            Head(title: "住在这台机器上的人", note: "\(list.count) 人")
            if list.isEmpty {
                Text("这台机器上没有常驻任务").font(.subheadline).foregroundStyle(T.sub).padding(.horizontal, 4)
            }
            ForEach(order, id: \.self) { st in
                let g = list.filter { $0.state == st }.sorted(by: unitOrder)
                if !g.isEmpty {
                    Text("\(Unit.stateName[st] ?? st) \(g.count)").font(.footnote.weight(.semibold)).foregroundStyle(st == "sick" ? .red : T.sub)
                        .padding(.horizontal, 4).padding(.top, 6)
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(Array(g.prefix(st == "rest" || st == "off" ? 8 : 16).enumerated()), id: \.element.id) { i, u in
                            Button { present(.unit(u.id)) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(u.displayName).font(.subheadline.weight(.medium)).foregroundStyle(T.ink).lineLimit(2).multilineTextAlignment(.leading)
                                    HStack(spacing: 5) {
                                        Dot(tone: st == "on" ? .work : (st == "sick" ? .bad : .off), size: 6)
                                        Text(u.schedule).font(.caption).foregroundStyle(T.sub).lineLimit(1)
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                                .background(T.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .opacity(st == "off" ? 0.6 : 1)
                            }
                            .buttonStyle(.press)
                            .rise(i)
                        }
                    }
                    if g.count > (st == "rest" || st == "off" ? 8 : 16) {
                        NavigationLink(value: TownRoute.crew(current)) {
                            Text("还有 \(g.count - (st == "rest" || st == "off" ? 8 : 16)) 个").font(.footnote.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                        .buttonStyle(.plain).foregroundStyle(.blue)
                    }
                }
            }
        }
    }
}

/// NAS 的盘位：每块盘一格，填充 = 所在存储池用了多少，满了变红
struct Bays: View {
    var nas: NAS
    var body: some View {
        let disks = nas.disks.sorted { ($0.ssd ? 1 : 0, $0.dev) < ($1.ssd ? 1 : 0, $1.dev) }
        let groups = Dictionary(grouping: disks) { ($0.ssd ? "NVMe " : "") + size($0.size) }
        VStack(spacing: 12) {
            HStack(spacing: 7) {
                ForEach(Array(disks.enumerated()), id: \.offset) { _, d in
                    let pct = nas.vols.first { $0.disks.contains(d.dev) }?.pct ?? 0
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(.tertiarySystemFill))
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(pct >= 90 ? Color.red.opacity(0.75) : Color.primary.opacity(0.35))
                            .frame(height: 120 * pct / 100)
                        Circle().fill(pct >= 99 ? Color.red : Color.blue).frame(width: 4, height: 4)
                            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 7)
                    }
                    .frame(width: d.ssd ? 22 : 26, height: d.ssd ? 90 : 120)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(T.line, lineWidth: 0.5))
                }
            }
            .frame(height: 130, alignment: .bottom)
            Text(groups.keys.sorted().map { "\($0) × \(groups[$0]!.count)" }.joined(separator: "　"))
                .font(.caption).foregroundStyle(T.faint)
            VStack(spacing: 6) {
                ForEach(nas.vols.filter { $0.total > 1e11 }) { v in
                    HStack {
                        Text(v.mount.replacingOccurrences(of: "/", with: "")).font(.caption.weight(.semibold))
                        Spacer()
                        Text("\(Int(v.pct))% · 剩 \(Fmt.bytes(v.avail))").font(.caption.monospacedDigit())
                            .foregroundStyle(v.pct >= 99 ? .red : (v.pct >= 90 ? .orange : T.sub))
                    }
                }
            }
            .padding(.horizontal, 56)
        }
    }
    private func size(_ b: Double) -> String { b >= 1e12 ? String(format: "%.0fTB", b / 1e12) : "\(Int(b / 1e9))GB" }
}
