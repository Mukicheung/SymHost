import SwiftUI

enum TownRoute: Hashable {
    case machine(String)
    case unit(String)
    case issue(String)
    case storage
    case projects
    case project(String)
    case web
    case tickets(String?)
    case ticket(String)
    case capabilities
    case capability(String)
    case schedule
    case crew(String?)
    case city(String)
    case settings
    case ideas
    case plan
    case infra(String)
    case usage
    case dispatch
    case cliSessions
    case islandHub
}

/// 机房总控页：砍掉虚构小镇包装与残缺截图，上半屏合放额度水位与今日 Token 账单，下半屏双列一屏展示全屋真机与双 NAS 实况。
struct OverviewView: View {
    @Environment(Store.self) private var store
    @Binding var tab: RootView.Tab
    @State private var confirmHub: DispatchView.Pending?
    @State private var toast: String?

    private let gridCols = [GridItem(.flexible(), spacing: K.gap), GridItem(.flexible(), spacing: K.gap)]

    var body: some View {
        Page {
            if store.demo { DemoBanner() }

            if !(store.hub?.awaiting.isEmpty ?? true) || !store.problems.filter(\.bad).isEmpty {
                urgentActionCard
            }

            // 1. 额度水位 + 今日 Token 消耗合一卡
            quotaAndUsageCard

            // 2. 动态主机与存储节点矩阵（按后端实际返回的单机或集群节点列表渲染，零假机器占位）
            HStack(alignment: .firstTextBaseline) {
                Text("主机与存储")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(T.ink)
                Spacer()
                Text(hostHeaderSummaryText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(T.sub)
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)

            if let primary = store.machines.first {
                primaryHostTile(primary)
            } else {
                Card {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在读取主机算力状态…")
                            .font(.subheadline)
                            .foregroundStyle(T.sub)
                        Spacer()
                    }
                }
            }

            let secondaryMachines = Array(store.machines.dropFirst())
            if secondaryMachines.count == 1 && store.nas.isEmpty, let second = secondaryMachines.first {
                primaryHostTile(second)
            } else if !secondaryMachines.isEmpty || !store.nas.isEmpty {
                LazyVGrid(columns: gridCols, spacing: K.gap) {
                    ForEach(secondaryMachines) { m in
                        hostTile(m)
                    }
                    ForEach(store.nas) { nasItem in
                        nasTile(nasItem)
                    }
                }
            }

            // 3. 系统排班与后台工具收纳抽屉（低频不占主视线）
            SectionTitle(title: "运维与台账")
            CardList {
                NavigationLink(value: TownRoute.storage) {
                    Row(title: "全部磁盘与存储池明细", subtitle: diskAlertSubtitle) {
                        SymbolBox(name: "internaldrive", tone: hasFullDisk ? .bad : nil)
                    }
                }
                .buttonStyle(.plain)

                if !(store.hub?.isStandalone ?? false) {
                    Divider2(inset: 58)

                    NavigationLink(value: TownRoute.dispatch) {
                        Row(
                            title: "派活中枢队列与历史报告",
                            subtitle: hubSummarySubtitle,
                            value: (store.hub?.running.count ?? 0) > 0 ? "\(store.hub!.running.count) 在跑" : ""
                        ) {
                            SymbolBox(name: "paperplane", tone: (store.hub?.running.count ?? 0) > 0 ? .work : nil)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Divider2(inset: 58)

                NavigationLink(value: TownRoute.schedule) {
                    Row(
                        title: "定时任务排班表",
                        subtitle: store.nextBatch.first.map { "下一件 \($0.time) · \($0.item.name)" } ?? "共 \(store.schedule.count) 项定时任务"
                    ) {
                        SymbolBox(name: "clock")
                    }
                }
                .buttonStyle(.plain)

                Divider2(inset: 58)

                NavigationLink(value: TownRoute.cliSessions) {
                    Row(
                        title: "终端会话历史归档",
                        subtitle: store.sessions.isEmpty ? "扫描本机 Antigravity / Claude / Codex 历史记录" : "共归档 \(store.sessions.count) 条本地与集群 CLI 会话"
                    ) {
                        SymbolBox(name: "terminal")
                    }
                }
                .buttonStyle(.plain)

                Divider2(inset: 58)

                NavigationLink(value: TownRoute.web) {
                    Row(title: "常驻网页与端口目录", subtitle: "\(store.webUnits.count) 个内网与公网入口") {
                        SymbolBox(name: "globe")
                    }
                }
                .buttonStyle(.plain)
            }

            if let t = store.updatedAt {
                Text("数据同步于 " + Fmt.hm(t) + (store.demo ? " · 演示模式" : " · " + store.routeName))
                    .font(.caption)
                    .foregroundStyle(T.faint)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 54)
            }
        }
        .navigationTitle("机房")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { present(.islandHub) } label: { Image(systemName: "menubar.dock.rectangle") }
                    .accessibilityLabel("灵动岛与小组件")
                NavigationLink(value: TownRoute.city("")) { Image(systemName: "cube") }
                    .accessibilityLabel("全屋架构图")
                Button { present(.settings) } label: { Image(systemName: "gearshape") }
                    .accessibilityIdentifier("open-settings")
                    .accessibilityLabel("设置")
            }
        }
        .onAppear {
            if ProcessInfo.processInfo.environment["AT_OPEN_ISLAND_SHEET"] == "1" {
                present(.islandHub)
            }
            Task {
                async let h: Void = store.loadHub()
                async let l: Void = store.loadLive()
                _ = await (h, l)
            }
        }
        .onChange(of: tab) { _, newTab in
            if newTab == .town {
                Task {
                    async let h: Void = store.loadHub()
                    async let l: Void = store.loadLive()
                    _ = await (h, l)
                }
            }
        }
        .navigationDestination(for: TownRoute.self) { TownDestination(route: $0) }
        .refreshable { await store.refreshAll() }
        .confirmationDialog(
            confirmHub?.title ?? "",
            isPresented: Binding(get: { confirmHub != nil }, set: { if !$0 { confirmHub = nil } }),
            titleVisibility: .visible,
            presenting: confirmHub
        ) { p in
            Button(p.button, role: p.destructive ? .destructive : nil) {
                Task {
                    let err = await store.act(p.path, p.body)
                    withAnimation { toast = err ?? "已\(p.button)" }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { p in Text(p.message) }
        .overlay(alignment: .bottom) { ToastView(text: $toast).padding(.bottom, 16) }
    }

    private func headerIconBtn(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(T.sub)
                .frame(width: 34, height: 34)
                .background(T.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(T.hairline, lineWidth: 0.6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: 待拍板与异常置顶卡

    private var urgentActionCard: some View {
        let awaiting = store.hub?.awaiting ?? []
        let badIssues = store.problems.filter(\.bad)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("待处理事项", systemImage: "exclamationmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(T.accent)
                    Spacer()
                    Text("\(awaiting.count + badIssues.count) 项")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(T.sub)
                }
                ForEach(awaiting.prefix(3)) { j in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(j.title).font(.subheadline.weight(.medium)).foregroundStyle(T.ink).lineLimit(1)
                            Text(j.kindName + " · 等你批准执行").font(.caption).foregroundStyle(T.sub)
                        }
                        Spacer()
                        Button("退回") {
                            confirmHub = .init(title: "退回这单？", message: j.title, button: "退回", destructive: true, path: API.job(j.id, "reject"))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(T.sub)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(T.elevated, in: Capsule())
                        .buttonStyle(.plain)

                        Button("批准") {
                            confirmHub = .init(title: "批准执行？", message: j.title, button: "批准", destructive: false, path: API.job(j.id, "approve"))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(T.fresh, in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
                ForEach(badIssues.prefix(3)) { issue in
                    NavigationLink(value: TownRoute.issue(issue.id)) {
                        HStack {
                            Tag(text: "故障", tone: .bad)
                            Text(issue.name).font(.subheadline.weight(.medium)).foregroundStyle(T.ink).lineLimit(1)
                            Spacer()
                            Text(issue.detail).font(.caption).foregroundStyle(T.sub).lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(T.faint)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 额度水位与今日 Token 账单合一卡

    private var quotaAndUsageCard: some View {
        let todaySum = store.usage?.range(.day)
        let rate = store.usage?.usdCny ?? 7.2
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.hub.map { $0.plan.isEmpty ? "今日 Token 吞吐" : "今日 Token 吞吐 · \($0.plan)" } ?? "今日 Token 吞吐")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(T.sub)
                        if let u = store.usage, let g = u.generated {
                            Text("统计截至 " + Fmt.hm(g))
                                .font(.caption2)
                                .foregroundStyle(T.faint)
                        }
                    }
                    Spacer()
                    if let h = store.hub, !h.isStandalone {
                        Button {
                            confirmHub = h.paused
                                ? .init(title: "恢复自动派活？", message: "派活中枢将按额度节奏继续派发排队任务。", button: "恢复", destructive: false, path: API.resume)
                                : .init(title: "暂停自动派活？", message: "正在运行的任务不受影响，仅暂停新派发。", button: "暂停", destructive: true, path: API.pause)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: h.paused ? "play.fill" : "pause.fill").font(.system(size: 10))
                                Text(h.paused ? "派活已停" : "自动派活")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(h.paused ? Color.orange : T.ink)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background((h.paused ? Color.orange.opacity(0.15) : Color(.tertiarySystemFill)), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let todaySum, todaySum.tokens > 0 {
                    let tp = Fmt.tokensParts(todaySum.tokens)
                    HStack(alignment: .lastTextBaseline) {
                        BigNumber(value: tp.0, unit: tp.1 + " Token", size: 36)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.yuan(todaySum.cost, rate: rate))
                                .font(.num(18, .semibold))
                                .foregroundStyle(T.ink)
                            Text("按官方 API 单价等效折算")
                                .font(.caption2)
                                .foregroundStyle(T.faint)
                        }
                    }
                }

                if let h = store.hub {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
                            quotaMeter(
                                label: "Gemini · 5 小时余量",
                                remaining: h.fiveRemaining,
                                used: h.five,
                                badUsed: h.badLimit,
                                reset: h.fiveReset,
                                idleNote: nil
                            )
                            quotaMeter(
                                label: "Gemini · 本周余量",
                                remaining: h.weeklyRemaining,
                                used: h.weekly,
                                badUsed: h.badLimit,
                                reset: h.weeklyReset,
                                idleNote: nil
                            )
                        }

                        if let rRem = h.rescueRemaining {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(rRem <= 5 ? Color.red : T.doneGreen)
                                    .frame(width: 6, height: 6)
                                Text("Claude 独立救急池")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(T.sub)
                                Spacer()
                                Text(rRem >= 99.9 ? "满额 100% 保留" : "剩 \(Fmt.pct(rRem))")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(rRem <= 5 ? Color.red : T.sub)
                            }
                            .padding(.top, 2)
                        }
                    }
                }

                Divider2(inset: 0)

                NavigationLink(value: TownRoute.usage) {
                    HStack {
                        Label("查看日 / 周 / 月消耗图表与生成分享卡", systemImage: "chart.bar.xaxis")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(T.sub)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(T.faint)
                    }
                    .padding(.top, 2)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("open-usage-detail")
            }
        }
    }

    private func quotaMeter(label: String, remaining: Double?, used: Double?, badUsed: Double, reset: Date?, idleNote: String?) -> some View {
        let remVal = remaining ?? used.map { max(0, 100 - $0) }
        let usedVal = max(0, min(100, used ?? remVal.map { max(0, 100 - $0) } ?? 0))
        let remDisplay = max(0, min(100, remVal ?? (100 - usedVal)))
        let isLow = usedVal >= badUsed && remDisplay <= (100 - badUsed + 0.1)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.caption).foregroundStyle(T.sub).lineLimit(1)
                Spacer(minLength: 4)
                Text(remVal == nil && used == nil ? "—" : "剩 \(Fmt.pct(remDisplay))")
                    .font(.num(16, .bold))
                    .foregroundStyle(isLow ? .red : T.ink)
            }
            Meter(value: remDisplay, tone: isLow ? .bad : nil, height: 4)
            if let idleNote {
                Text(idleNote).font(.caption2).foregroundStyle(T.faint).lineLimit(1)
            } else if let reset, reset > Date() {
                let untilStr = Fmt.until(reset)
                Text("官方直读 · 已用 \(Fmt.pct(usedVal)) · \(untilStr)")
                    .font(.caption2)
                    .foregroundStyle(T.faint)
                    .lineLimit(1)
            } else {
                Text("官方直读 · 已用 \(Fmt.pct(usedVal))")
                    .font(.caption2)
                    .foregroundStyle(T.faint)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 顶部通栏主机卡 + 下方双列动态扩展节点与存储卡片

    private var hostHeaderSummaryText: String {
        let total = store.machines.count
        if total == 0 { return "正在探测主机…" }
        let hostPart = total == 1 ? (store.machinesOnline > 0 ? "本机在线" : "本机离线") : "\(store.machinesOnline)/\(total) 台主机在线"
        return store.nas.isEmpty ? hostPart : "\(hostPart) · \(store.nas.count) 台 NAS"
    }

    private func primaryHostTile(_ m: Machine) -> some View {
        let online = m.online
        let cpuVal = m.cpu.map { "\(Int($0))" } ?? (m.stats.first(where: { $0.label == "CPU" })?.value ?? "0")
        let gpuVal = m.gpu.map { "\(Int($0))" } ?? (m.stats.first(where: { $0.label == "GPU" })?.value ?? "0")
        let memStat = m.stats.first(where: { $0.label.contains("内存") })
        let memText: String = {
            if let memStat {
                return "\(memStat.value)\(memStat.unit.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "GB", with: "G"))"
            }
            if let mem = m.mem, mem.1 > 0 {
                return String(format: "%.1f/%.0fG", mem.0, mem.1)
            }
            return "—"
        }()
        let memPct = memStat?.meter ?? m.memPct ?? 0
        let subLine: String = {
            if !online { return "离线" }
            let parts = [m.role, m.spec].filter { !$0.isEmpty && !m.role.contains($0 == m.spec ? m.spec : "__none__") }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
            return m.assignment.isEmpty ? "本机在线运行中" : m.assignment
        }()

        return NavigationLink(value: TownRoute.machine(m.id)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    if let img = Product.image(m.id, kind: m.kind, hint: m.imageHint) {
                        Image(img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 82, height: 54, alignment: .leading)
                            .saturation(online ? 1 : 0)
                            .opacity(online ? 1 : 0.4)
                    } else {
                        Image(systemName: "desktopcomputer")
                            .font(.title2)
                            .frame(width: 54, height: 54, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(m.name)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(T.ink)
                            Circle()
                                .fill(!online ? T.faint.opacity(0.4) : (m.busy ? T.amber : T.fresh))
                                .frame(width: 8, height: 8)
                        }
                        Text(subLine)
                            .font(.caption)
                            .foregroundStyle(T.sub)
                            .lineLimit(1)
                    }
                    Spacer()
                }

                if online {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(cpuVal).font(.num(22, .bold)).foregroundStyle(T.ink)
                                Text("%").font(.caption2).foregroundStyle(T.sub)
                            }
                            Text("CPU").font(.caption2).foregroundStyle(T.faint)
                        }
                        if m.gpu != nil || m.stats.contains(where: { $0.label == "GPU" }) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text(gpuVal).font(.num(22, .bold)).foregroundStyle(T.ink)
                                    Text("%").font(.caption2).foregroundStyle(T.sub)
                                }
                                Text("GPU").font(.caption2).foregroundStyle(T.faint)
                            }
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(m.unified ? "统一内存" : "系统内存").font(.caption2).foregroundStyle(T.faint)
                                Spacer()
                                Text(memText).font(.caption2.monospacedDigit()).foregroundStyle(T.sub)
                            }
                            Meter(value: memPct, bad: 92, tone: memPct >= 92 ? .bad : nil, height: 4)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("host-\(m.id)")
    }

    private func hostTile(_ m: Machine) -> some View {
        let id = m.id
        let online = m.online
        let primaryMetric = primaryHostStat(id: id, m: m)
        let secondaryMetric = secondaryHostStat(id: id, m: m)

        return NavigationLink(value: TownRoute.machine(id)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    if let img = Product.image(id, kind: m.kind, hint: m.imageHint) {
                        Image(img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 68, height: 46, alignment: .leading)
                            .saturation(online ? 1 : 0)
                            .opacity(online ? 1 : 0.4)
                    } else {
                        Image(systemName: "server.rack")
                            .font(.title2)
                            .frame(width: 46, height: 46, alignment: .leading)
                    }
                    Spacer()
                    Circle()
                        .fill(!online ? T.faint.opacity(0.4) : (m.busy ? T.amber : T.fresh))
                        .frame(width: 8.5, height: 8.5)
                        .padding(.top, 4)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(T.ink)
                        .lineLimit(1)
                    Text(!online ? "离线 / 按需唤醒" : (!m.role.isEmpty ? m.role : "在线运行"))
                        .font(.caption2)
                        .foregroundStyle(T.sub)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if online {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(primaryMetric.val)
                                .font(.num(22, .bold))
                                .foregroundStyle(T.ink)
                            Text(primaryMetric.unit)
                                .font(.caption2)
                                .foregroundStyle(T.sub)
                            Spacer()
                            Text(primaryMetric.label)
                                .font(.caption2)
                                .foregroundStyle(T.faint)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(secondaryMetric.label)
                                    .font(.caption2)
                                    .foregroundStyle(T.faint)
                                Spacer(minLength: 4)
                                Text(secondaryMetric.value)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(secondaryMetric.pct >= 92 ? T.coral : T.sub)
                                    .lineLimit(1)
                            }
                            Meter(value: secondaryMetric.pct, bad: 92, tone: secondaryMetric.pct >= 92 ? .bad : nil, height: 3.5)
                        }
                    }
                } else {
                    Text("未唤醒")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(T.faint)
                        .padding(.vertical, 8)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("host-\(id)")
    }

    private func nasTile(_ n: NAS) -> some View {
        let pools = n.vols
            .filter { $0.total > 1e11 && !$0.disks.isEmpty }
            .sorted { $0.mount.localizedStandardCompare($1.mount) == .orderedAscending }
        let worstPct = pools.map(\.pct).max() ?? 0
        let totalCap = pools.reduce(0) { $0 + $1.total }
        let totalUsed = pools.reduce(0) { $0 + $1.used }
        let totalAvail = pools.reduce(0) { $0 + $1.avail }
        let totalPct = totalCap > 0 ? totalUsed / totalCap * 100 : 0
        let barHeight: CGFloat = 34

        return NavigationLink(value: TownRoute.storage) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 4) {
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(pools) { v in
                            let p = min(100, max(0, v.pct))
                            let fill: Color = p >= 95 ? T.coral : (p >= 85 ? T.ink.opacity(0.94) : T.ink.opacity(0.68))
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(T.elevated)
                                if p >= 1.5 {
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .fill(fill)
                                        .frame(height: max(4, barHeight * p / 100))
                                }
                            }
                            .frame(width: 11, height: barHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                        }
                    }
                    .frame(height: 46, alignment: .center)
                    Spacer()
                    Circle()
                        .fill(worstPct >= 98 ? T.coral : T.fresh)
                        .frame(width: 8.5, height: 8.5)
                        .padding(.top, 4)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(n.name + " NAS")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(T.ink)
                        .lineLimit(1)
                    Text(pools.isEmpty ? "\(n.disks.count) 块盘在线" : "\(pools.count) 个存储池 · \(n.disks.count) 块盘")
                        .font(.caption2)
                        .foregroundStyle(T.sub)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(Int(totalPct.rounded()))")
                            .font(.num(22, .bold))
                            .foregroundStyle(worstPct >= 98 ? .red : T.ink)
                        Text("%")
                            .font(.caption2)
                            .foregroundStyle(T.sub)
                        Spacer()
                        Text(worstPct >= 95 ? "单池将满" : "总占用")
                            .font(.caption2)
                            .foregroundStyle(worstPct >= 95 ? T.coral : T.faint)
                    }
                    Meter(value: totalPct, bad: 92, tone: worstPct >= 95 ? .bad : nil, height: 3.5)
                    Text("可用 \(Fmt.bytes(totalAvail)) · 共 \(Fmt.bytes(totalCap))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(worstPct >= 98 ? .red : T.sub)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("nas-\(n.id)")
    }

    private func primaryHostStat(id: String, m: Machine?) -> (val: String, unit: String, label: String) {
        guard let m else { return ("—", "", "") }
        if m.kind == "gpu" || id.contains("5090") || id.contains("3090") {
            return (m.gpu.map { "\(Int($0))" } ?? "0", "%", "GPU")
        }
        if let c = m.cpu { return ("\(Int(c))", "%", "CPU") }
        if let first = m.stats.first { return (first.value, first.unit, first.label) }
        return ("0", "%", "CPU")
    }

    private func secondaryHostStat(id: String, m: Machine?) -> (label: String, value: String, pct: Double) {
        guard let m else { return ("内存", "—", 0) }
        if m.kind == "gpu" || id.contains("5090") || id.contains("3090") {
            if let v = m.vramGB {
                let pct = v.1 > 0 ? v.0 / v.1 * 100 : 0
                return ("显存", String(format: "%.1f/%.0fG", v.0, v.1), pct)
            }
            if let vStat = m.stats.first(where: { $0.label.contains("显存") }) {
                let cleanUnit = vStat.unit.replacingOccurrences(of: "GB", with: "G").replacingOccurrences(of: " ", with: "")
                return ("显存", "\(vStat.value)\(cleanUnit)", vStat.meter ?? m.vramPct ?? 0)
            }
        }
        if let memStat = m.stats.first(where: { $0.label.contains("内存") }) {
            let cleanUnit = memStat.unit.replacingOccurrences(of: "GB", with: "G").replacingOccurrences(of: " ", with: "")
            return ("内存", "\(memStat.value)\(cleanUnit)", memStat.meter ?? m.memPct ?? 0)
        }
        if let mem = m.mem, mem.1 > 0 {
            let pct = mem.0 / mem.1 * 100
            return ("内存", String(format: "%.1f/%.0fG", mem.0, mem.1), pct)
        }
        if let mp = m.memPct, mp > 0 {
            return ("内存", "\(Int(mp))%", mp)
        }
        if m.stats.count > 1 {
            let s = m.stats[1]
            return (s.label, "\(s.value)\(s.unit)", s.meter ?? 0)
        }
        return (primaryHostStat(id: id, m: m).label, m.spec.isEmpty ? "运行正常" : m.spec, Double(m.cpu ?? 0))
    }

    private var hasFullDisk: Bool {
        store.localDisks.contains { $0.pct >= 95 } || store.nas.flatMap(\.vols).contains { $0.pct >= 95 }
    }

    private var diskAlertSubtitle: String {
        let fullPools = store.nas.flatMap(\.vols).filter { $0.pct >= 95 }
        if let first = fullPools.first {
            let nasName = store.nas.first(where: { $0.id == first.host })?.name ?? first.host
            return "\(nasName) \(first.mount.replacingOccurrences(of: "/", with: "")) 已用 \(Int(first.pct))%"
        }
        return store.nas.isEmpty ? "查看本机各分区容量明细" : "查看本机磁盘与 NAS 各存储卷容量"
    }

    private var hubSummarySubtitle: String {
        guard let h = store.hub else { return "查看自动派活记录与报告" }
        return "今日已派 \(h.dispatched) 件 · 完成 \(h.done) 件"
    }
}

@MainActor
@Observable
final class NavigationPush {
    static let shared = NavigationPush()
    var sessions: [SessionRoute] = []
    var town: [TownRoute] = []
    func push(_ r: TownRoute) { town.append(r) }
}

struct DemoBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "play.rectangle")
            Text("演示模式：当前展示本地示例数据，不会实际改动线上机器")
            Spacer()
        }
        .font(.footnote)
        .foregroundStyle(T.sub)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityIdentifier("demo-banner")
    }
}
