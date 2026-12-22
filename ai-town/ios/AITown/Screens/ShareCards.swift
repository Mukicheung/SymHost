import SwiftUI
import Charts

/// 能分享出去的卡片。所有文字在画之前都过一遍 Redact.forShare（去密钥、内部地址、路径与自定义隐藏词）
enum ShareCard: Identifiable, Hashable {
    case usage(UsagePeriod)
    case daily
    case project(Project)
    case result(title: String, kind: String, ok: Bool, summary: String, meta: String)
    case session(ClaudeSession, String)

    var id: Int { hashValue }

    var fileName: String {
        switch self {
        case .usage: "AI小镇-用量"
        case .daily: "AI小镇-日报"
        case .project: "AI小镇-项目"
        case .result: "AI小镇-成果"
        case .session: "AI小镇-会话成果"
        }
    }
}

struct SharePreview: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var card: ShareCard
    @State private var showMoney = true
    @State private var image: UIImage?
    @State private var file: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
                            .padding(.horizontal, 28)
                            .accessibilityIdentifier("share-image")
                    } else {
                        ProgressView().frame(height: 400)
                    }
                    if hasMoney {
                        Toggle("显示金额", isOn: $showMoney)
                            .padding(.horizontal, 16).frame(height: 50)
                            .background(T.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(.horizontal, 20)
                            .tint(Color.primary)
                            .accessibilityIdentifier("share-money")
                    }
                    Text("图上不含密钥、内部地址和文件路径。").font(.footnote).foregroundStyle(T.sub)
                }
                .padding(.vertical, 20)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle("分享")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let file {
                        ShareLink(item: file, preview: SwiftUI.SharePreview(card.fileName, image: Image(uiImage: image ?? UIImage()))) {
                            Text("分享").bold()
                        }
                        .accessibilityIdentifier("share-send")
                    }
                }
            }
            .task(id: showMoney) { render() }
        }
    }

    private var hasMoney: Bool {
        switch card { case .usage, .daily, .result: true; default: false }
    }

    @MainActor private func render() {
        let view = ShareCanvas(card: card, store: store, showMoney: showMoney)
            .environment(\.colorScheme, .light)
        let r = ImageRenderer(content: view)
        r.scale = 3
        guard let img = r.uiImage, let data = img.pngData() else { return }
        image = img
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(card.fileName + ".png")
        try? data.write(to: url, options: .atomic)
        file = url
        if let dir = ProcessInfo.processInfo.environment["SHARE_DUMP_DIR"] {
            try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(card.fileName + ".png"))
        }
    }
}

/// 分享图本体：固定 390pt 宽，白底，克制排版
struct ShareCanvas: View {
    var card: ShareCard
    var store: Store
    var showMoney: Bool

    private func s(_ t: String) -> String { Redact.forShare(t) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppMark(size: 26)
                Text("AI 小镇").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(dateText).font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.bottom, 26)
            content
            Spacer(minLength: 0)
            HStack {
                Text("AI 小镇工作台").font(.system(size: 12, weight: .medium)).foregroundStyle(.tertiary)
                Spacer()
                Text(footRight).font(.system(size: 12, weight: .medium)).foregroundStyle(.tertiary)
            }
            .padding(.top, 26)
        }
        .padding(28)
        .frame(width: 390)
        .frame(minHeight: 487)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    private var dateText: String {
        let d = Date()
        return Fmt.md(d) + " " + Fmt.weekday(d)
    }

    private var footRight: String {
        switch card {
        case .usage: "按官方标价口径"
        default: "由 Gemini 完成"
        }
    }

    @ViewBuilder private var content: some View {
        switch card {
        case .usage(let p): usage(p)
        case .daily: daily
        case .project(let p): project(p)
        case .result(let title, let kind, let ok, let summary, let meta): result(title, kind, ok, summary, meta)
        case .session(let ss, let text): session(ss, text)
        }
    }

    // MARK: 用量

    @ViewBuilder private func usage(_ p: UsagePeriod) -> some View {
        if let u = store.usage {
            let cur = u.range(p)
            let tp = Fmt.tokensParts(cur.tokens)
            Text(p.title + "用了").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(tp.0).font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                Text(tp.1 + " Token").font(.system(size: 22, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.top, 2)
            if showMoney {
                Text("按 API 标价约 " + Fmt.yuan(cur.cost, rate: u.usdCny)).font(.system(size: 17, weight: .medium)).padding(.top, 2)
            }
            let days = u.chart(p == .day ? .week : p)
            Chart(days) { d in
                BarMark(x: .value("日", d.day, unit: .day), y: .value("Token", d.tokens))
                    .foregroundStyle(d.date == days.last?.date ? Color.black : Color.black.opacity(0.18))
                    .cornerRadius(3)
            }
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            .frame(height: 96)
            .padding(.top, 24)
            VStack(spacing: 10) {
                ForEach(Array(cur.models.prefix(3).enumerated()), id: \.offset) { _, l in
                    line(s(l.name), Fmt.tokens(l.tokens), total: cur.tokens, v: l.tokens)
                }
            }
            .padding(.top, 22)
            HStack(spacing: 0) {
                mini("请求", Fmt.grouped(Double(cur.requests)) + " 次")
                mini("缓存命中", cur.tokens > 0 ? Fmt.pct(cur.cacheRead / cur.tokens * 100) : "—")
                mini("会话", "\(cur.projects.reduce(0) { $0 + $1.sessions }) 个")
            }
            .padding(.top, 22)
        }
    }

    private func line(_ k: String, _ v: String, total: Double, v n: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(k).font(.system(size: 14, weight: .medium))
                Spacer()
                Text(v).font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.07))
                    Capsule().fill(Color.black.opacity(0.8)).frame(width: max(3, g.size.width * (total > 0 ? n / total : 0)))
                }
            }
            .frame(height: 3)
        }
    }

    private func mini(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k).font(.system(size: 12)).foregroundStyle(.secondary)
            Text(v).font(.system(size: 16, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 日报

    @ViewBuilder private var daily: some View {
        let today = store.usage?.days.last
        Text("今天的 AI 小镇").font(.system(size: 28, weight: .bold))
        Text(s(store.pulse)).font(.system(size: 15)).foregroundStyle(.secondary).padding(.top, 6)
        VStack(spacing: 0) {
            bigRow("派活中枢做完", "\(store.hub?.done ?? 0)", "件", sub: "今天派出 \(store.hub?.dispatched ?? 0) 件")
            Divider().padding(.vertical, 14)
            bigRow("AI 会话", "\(store.sessions.filter { $0.last.map(Calendar.current.isDateInToday) ?? false }.count)", "个", sub: "现在有 \(store.busySessions.count) 个在干活")
            Divider().padding(.vertical, 14)
            let tp = Fmt.tokensParts(today?.tokens ?? 0)
            bigRow("用掉 Token", tp.0, tp.1, sub: showMoney ? "按 API 标价约 " + Fmt.yuan(today?.cost ?? 0) : "")
        }
        .padding(.top, 28)
        if let last = store.hub?.reports.first(where: \.ok) {
            VStack(alignment: .leading, spacing: 4) {
                Text("最近一份成果").font(.system(size: 12)).foregroundStyle(.secondary)
                Text(s(last.title)).font(.system(size: 15, weight: .medium)).lineLimit(2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.top, 24)
        }
    }

    private func bigRow(_ k: String, _ v: String, _ unit: String, sub: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(k).font(.system(size: 15, weight: .medium))
                if !sub.isEmpty { Text(sub).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(v).font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
            Text(unit).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
        }
    }

    // MARK: 项目

    @ViewBuilder private func project(_ p: Project) -> some View {
        Text("项目").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
        Text(s(p.name)).font(.system(size: 30, weight: .bold)).padding(.top, 4)
        if !p.goal.isEmpty {
            Text(s(p.goal)).font(.system(size: 16)).lineSpacing(4).padding(.top, 12)
        }
        VStack(spacing: 0) {
            bigRow("状态", s(p.status.isEmpty ? "进行中" : p.status), "", sub: s(p.statusBasis))
            if p.units > 0 {
                Divider().padding(.vertical, 14)
                bigRow("在岗员工", "\(p.unitsOn)", "/ \(p.units)", sub: "")
            }
            if let d = p.lastChange {
                Divider().padding(.vertical, 14)
                bigRow("最近更新", Fmt.mdShort(d), "", sub: Fmt.ago(d))
            }
        }
        .padding(.top, 26)
    }

    // MARK: 成果

    @ViewBuilder private func result(_ title: String, _ kind: String, _ ok: Bool, _ summary: String, _ meta: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            Text((kind.isEmpty ? "" : s(kind) + " · ") + (ok ? "完成" : "没做成"))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.secondary)
        Text(s(title)).font(.system(size: 26, weight: .bold)).lineSpacing(2).padding(.top, 8)
        Text(excerpt(summary, 520)).font(.system(size: 15)).lineSpacing(5).padding(.top, 16)
        if !meta.isEmpty {
            Text(s(meta) + (showMoney ? "" : "")).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(.secondary).padding(.top, 18)
        }
    }

    // MARK: 会话

    @ViewBuilder private func session(_ ss: ClaudeSession, _ text: String) -> some View {
        Text("Gemini · " + s(ss.project)).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
        Text(s(ss.displayTitle)).font(.system(size: 26, weight: .bold)).lineSpacing(2).padding(.top, 8)
        Text(excerpt(text, 560)).font(.system(size: 15)).lineSpacing(5).padding(.top, 16)
    }

    /// 把 markdown 摘成纯文字、去敏感，按字数截断
    private func excerpt(_ t: String, _ n: Int) -> String {
        var x = t
        x = x.replacingOccurrences(of: #"```[\s\S]*?```"#, with: "", options: .regularExpression)
        x = x.replacingOccurrences(of: #"(?m)^\s*#+\s*"#, with: "", options: .regularExpression)
        x = x.replacingOccurrences(of: #"(?m)^\s*\|.*\|\s*$"#, with: "", options: .regularExpression)
        x = x.replacingOccurrences(of: #"(?m)^\s*[-*+]\s+"#, with: "· ", options: .regularExpression)
        x = x.replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression)
        x = x.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        x = x.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        x = s(x.trimmingCharacters(in: .whitespacesAndNewlines))
        if x.count > n { x = String(x.prefix(n)) + "…" }
        return x
    }
}
