import SwiftUI
import Charts

enum UsagePeriod: String, CaseIterable, Identifiable, Hashable {
    case day, week, month
    var id: String { rawValue }
    var name: String { switch self { case .day: "日"; case .week: "周"; case .month: "月" } }
    var span: Int { switch self { case .day: 1; case .week: 7; case .month: 30 } }
    var title: String { switch self { case .day: "今天"; case .week: "最近 7 天"; case .month: "最近 30 天" } }
    var prevTitle: String { switch self { case .day: "昨天"; case .week: "前 7 天"; case .month: "前 30 天" } }
    /// 图表画几天
    var chartDays: Int { switch self { case .day: 14; case .week: 7; case .month: 30 } }
}

struct UsageLine: Identifiable, Hashable {
    var id: String { key }
    var key: String
    var name: String
    var sub: String = ""
    var tokens: Double
    var cost: Double
    var sessions: Int = 0
}

/// 一段时间的汇总（所有数都从每日官方口径的卡片数据相加）
struct UsageSum {
    var days: [UsageDay]
    var tokens: Double { days.reduce(0) { $0 + $1.tokens } }
    var cost: Double { days.reduce(0) { $0 + $1.cost } }
    var requests: Int { days.reduce(0) { $0 + $1.requests } }
    var cacheRead: Double { days.reduce(0) { $0 + $1.cacheRead } }

    var accounts: [UsageLine] { merge(days.flatMap { $0.accounts.map { ($0.key, $0.value.tokens, $0.value.cost) } }, name: UsageDay.accountName) }
    var hosts: [UsageLine] { merge(days.flatMap { $0.hosts.map { ($0.key, $0.value.tokens, $0.value.cost) } }, name: UsageDay.hostName) }
    var models: [UsageLine] { merge(days.flatMap { $0.models.map { ($0.name, $0.tokens, $0.cost) } }, name: UsageDay.modelName) }

    var projects: [UsageLine] {
        var t: [String: (Double, Double, Int, Set<String>)] = [:]
        for d in days {
            for p in d.projects {
                let k = UsageDay.projectName(p.name)
                var v = t[k] ?? (0, 0, 0, [])
                v.0 += p.tokens; v.1 += p.cost; v.2 += p.sessions; v.3.insert(p.host)
                t[k] = v
            }
        }
        return t.map { UsageLine(key: $0.key, name: $0.key, sub: $0.value.3.sorted().map(UsageDay.hostShort).joined(separator: "、") + " · \($0.value.2) 个会话", tokens: $0.value.0, cost: $0.value.1, sessions: $0.value.2) }
            .filter { $0.tokens > 0 }
            .sorted { $0.tokens > $1.tokens }
    }

    private func merge(_ rows: [(String, Double, Double)], name: (String) -> String) -> [UsageLine] {
        var t: [String: (Double, Double)] = [:]
        for r in rows { let v = t[r.0] ?? (0, 0); t[r.0] = (v.0 + r.1, v.1 + r.2) }
        return t.map { UsageLine(key: $0.key, name: name($0.key), tokens: $0.value.0, cost: $0.value.1) }
            .filter { $0.tokens > 0 }
            .sorted { $0.tokens > $1.tokens }
    }
}

extension UsageDay {
    static func projectName(_ n: String) -> String {
        if n.hasPrefix("_slot") { return "派活中枢" }
        switch n {
        case "Projects": return "Projects 总目录"
        case "~", "": return "主目录"
        case "tmp": return "临时目录"
        default: return n
        }
    }
    static func hostShort(_ k: String) -> String {
        switch k { case "studio": "Studio"; case "mini": "M4"; case "m6": "M6"; case "gateway": "中转站"; default: k }
    }
    static func modelName(_ n: String) -> String {
        let s = n.replacingOccurrences(of: #"-\d{8}$"#, with: "", options: .regularExpression)
        guard s.hasPrefix("claude-") else { return s }
        let parts = s.dropFirst(7).split(separator: "-")
        guard let fam = parts.first else { return s }
        let ver = parts.dropFirst().joined(separator: ".")
        return fam.prefix(1).uppercased() + fam.dropFirst() + (ver.isEmpty ? "" : " " + ver)
    }
}

extension Usage {
    var latest: Date { days.last?.day ?? Date() }
    func range(_ p: UsagePeriod, back: Int = 0) -> UsageSum {
        let n = days.count
        let end = n - p.span * back
        let start = max(0, end - p.span)
        guard end > 0 else { return UsageSum(days: []) }
        return UsageSum(days: Array(days[start..<end]))
    }
    func chart(_ p: UsagePeriod) -> [UsageDay] { Array(days.suffix(p.chartDays)) }
    func covers(_ p: UsagePeriod, back: Int) -> Bool { days.count >= p.span * (back + 1) }
}

struct UsageView: View {
    @Environment(Store.self) private var store
    var isSheet: Bool = false
    var onClose: (() -> Void)? = nil
    @State private var period: UsagePeriod = {
        UsagePeriod(rawValue: ProcessInfo.processInfo.environment["AT_USAGE_PERIOD"] ?? "") ?? .day
    }()
    @State private var share: ShareCard?
    @State private var selected: String?

    var body: some View {
        Page {
            if let u = store.usage, !u.days.isEmpty {
                content(u)
            } else if let e = store.usageError {
                EmptyState(symbol: "chart.bar", title: "用量还没算出来", detail: e.contains("503") ? "统计脚本每小时跑一次，稍后再来" : e)
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .navigationTitle("用量与账单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    share = .usage(period)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(store.usage == nil)
                .accessibilityIdentifier("usage-share")
            }
        }
        .refreshable { await store.loadUsage() }
        .sheet(item: $share) { SharePreview(card: $0) }
    }

    @ViewBuilder
    private func content(_ u: Usage) -> some View {
        let cur = u.range(period)
        // 上一段数据不全（采集只覆盖最近一段时间）就不比，免得出现「+17989%」这种假涨幅
        let prev = u.covers(period, back: 1) ? u.range(period, back: 1) : UsageSum(days: [])
        MatteSegmentedBar(items: UsagePeriod.allCases, selection: $period) { $0.name }
            .accessibilityIdentifier("usage-period")
            .padding(.top, 4)

        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(period.title + (period == .day && (u.days.last?.partial ?? false) ? " · 截至 " + Fmt.hm(u.generated ?? Date()) : ""))
                        .font(.subheadline.weight(.medium)).foregroundStyle(T.sub)
                    Spacer()
                    delta(cur.tokens, prev.tokens)
                }
                let tp = Fmt.tokensParts(cur.tokens)
                BigNumber(value: tp.0, unit: tp.1 + " Token", size: 44)
                    .accessibilityIdentifier("usage-total")
                HStack(spacing: 0) {
                    stat("按官方标价", Fmt.yuan(cur.cost, rate: u.usdCny), Fmt.usd(cur.cost))
                    stat("请求", Fmt.grouped(Double(cur.requests)), "次")
                    stat("缓存命中", cur.tokens > 0 ? Fmt.pct(cur.cacheRead / cur.tokens * 100) : "—", "读缓存占比")
                }
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("每天").font(.headline)
                    Spacer()
                    if let s = selected, let d = u.days.first(where: { $0.date == s }) {
                        Text(Fmt.mdShort(d.day) + "  " + Fmt.tokens(d.tokens)).font(.footnote.monospacedDigit()).foregroundStyle(T.sub)
                    }
                }
                chart(u)
                    .frame(height: 190)
                legend(accountKeys(u).map(UsageDay.accountName))
            }
        }

        breakdown("按账号", cur.accounts, total: cur.tokens, rate: u.usdCny, id: "usage-accounts")
        breakdown("按机器", cur.hosts, total: cur.tokens, rate: u.usdCny, id: "usage-hosts")
        breakdown("按项目", Array(cur.projects.prefix(8)), total: cur.tokens, rate: u.usdCny, id: "usage-projects")
        breakdown("按模型", cur.models, total: cur.tokens, rate: u.usdCny, id: "usage-models")

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: u.reconciled ? "checkmark.seal" : "exclamationmark.triangle")
                    .foregroundStyle(u.reconciled ? T.sub : Color.orange)
                Text(u.reconciled ? "和官方用量卡逐日对过账，一致" : "有 \(u.problemDays.count) 天和官方用量卡对不上")
            }
            .font(.footnote.weight(.medium))
            Text("口径：\(u.basis)。金额按 1 美元 = \(String(format: "%.1f", u.usdCny)) 元换算，订阅实际不按量付费，这里是「如果按 API 买要花多少」。")
            if let g = u.generated { Text("更新于 " + Fmt.md(g) + " " + Fmt.hm(g)) }
        }
        .font(.footnote)
        .foregroundStyle(T.sub)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func stat(_ k: String, _ v: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption).foregroundStyle(T.sub)
            Text(v).font(.num(17)).lineLimit(1).minimumScaleFactor(0.7)
            Text(s).font(.caption2).foregroundStyle(T.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func delta(_ a: Double, _ b: Double) -> some View {
        Group {
            if b > 0 {
                let r = (a - b) / b * 100
                Text("比\(period.prevTitle) " + (r >= 0 ? "+" : "−") + "\(Int(abs(r).rounded()))%")
            } else { Text(" ") }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(T.sub)
    }

    private func accountKeys(_ u: Usage) -> [String] {
        let order = ["claude_sub", "gateway", "codex_sub", "local_5090"]
        let used = Set(u.chart(period).flatMap { d in d.accounts.filter { $0.value.tokens > 0 }.map(\.key) })
        return order.filter(used.contains) + used.subtracting(order).sorted()
    }

    private func chart(_ u: Usage) -> some View {
        let keys = accountKeys(u)
        let data = u.chart(period)
        return Chart {
            ForEach(data) { d in
                ForEach(keys, id: \.self) { k in
                    BarMark(x: .value("日期", d.day, unit: .day),
                            y: .value("Token", (d.accounts[k]?.tokens ?? 0) / 1e8))
                        .foregroundStyle(by: .value("账号", UsageDay.accountName(k)))
                        .opacity(selected == nil || selected == d.date ? 1 : 0.4)
                        .cornerRadius(2)
                }
            }
        }
        .chartForegroundStyleScale(domain: keys.map(UsageDay.accountName), range: Array(T.series.prefix(max(keys.count, 1))))
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing) { v in
                AxisGridLine()
                AxisValueLabel { if let x = v.as(Double.self) { Text(x == 0 ? "0" : String(format: "%g 亿", x)) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: period == .month ? 7 : (period == .day ? 3 : 1))) { v in
                AxisValueLabel { if let d = v.as(Date.self) { Text(Fmt.mdShort(d)) } }
            }
        }
        .chartXSelection(value: Binding(get: { nil as Date? }, set: { d in
            guard let d else { selected = nil; return }
            selected = data.min(by: { abs($0.day.timeIntervalSince(d)) < abs($1.day.timeIntervalSince(d)) })?.date
        }))
        .accessibilityIdentifier("usage-chart")
    }

    private func legend(_ names: [String]) -> some View {
        HStack(spacing: 14) {
            ForEach(Array(names.prefix(5).enumerated()), id: \.offset) { i, name in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(T.series[min(i, T.series.count - 1)]).frame(width: 10, height: 10)
                    Text(name).font(.caption).foregroundStyle(T.sub)
                }
            }
        }
    }

    private func breakdown(_ title: String, _ lines: [UsageLine], total: Double, rate: Double, id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: title)
            CardList {
                if lines.isEmpty {
                    Text("这段时间没有").font(.subheadline).foregroundStyle(T.sub).padding(T.pad)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                    if i > 0 { Divider2() }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.name).font(.body)
                                if !l.sub.isEmpty { Text(l.sub).font(.caption).foregroundStyle(T.sub) }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Fmt.tokens(l.tokens)).font(.body.monospacedDigit())
                                Text(Fmt.yuan(l.cost, rate: rate)).font(.caption.monospacedDigit()).foregroundStyle(T.sub)
                            }
                        }
                        Meter(value: total > 0 ? l.tokens / total * 100 : 0, height: 3)
                    }
                    .padding(.horizontal, T.pad).padding(.vertical, 11)
                }
            }
            .accessibilityIdentifier(id)
        }
        .padding(.top, 6)
    }
}
