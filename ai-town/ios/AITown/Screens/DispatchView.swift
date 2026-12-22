import SwiftUI

enum DispatchRoute: Hashable {
    case report(String, String)
    case claudeJob(String)
    case switches
}

struct DispatchView: View {
    @Environment(Store.self) private var store
    var isSheet: Bool = false
    var onClose: (() -> Void)? = nil
    @State private var seg = Seg.new
    @State private var compose: HubKind?
    @State private var claudeNew = false
    @State private var confirm: Pending?
    @State private var toast: String?

    enum Seg: String, CaseIterable { case new = "新活", running = "进行中", approval = "等点头", reports = "报告" }

    /// 二次确认里要做的事
    struct Pending: Identifiable {
        var id = UUID()
        var title: String
        var message: String
        var button: String
        var destructive: Bool
        var path: String
        var body: [String: Any] = [:]
    }

    var body: some View {
        Page {
            if store.demo { DemoBanner() }
            if let h = store.hub { QuotaCard(hub: h) { confirm = $0 } }
            MatteSegmentedBar(items: Seg.allCases, selection: $seg) { label($0) }
                .padding(.top, 4)
                .accessibilityIdentifier("dispatch-seg")

            switch seg {
            case .new: newWork
            case .running: running
            case .approval: approvals
            case .reports: reports
            }
        }
        .navigationTitle("派活中枢")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: DispatchRoute.switches) {
                    Image(systemName: "switch.2")
                }
                .accessibilityLabel("开关")
                .accessibilityIdentifier("open-switches")
            }
        }
        .refreshable { await store.loadHub(); await store.loadClaude() }
        .navigationDestination(for: DispatchRoute.self) { r in
            switch r {
            case .report(let id, let title):
                ReportDetail(id: id, title: title)
            case .claudeJob(let id):
                ClaudeJobDetail(id: id)
            case .switches:
                SwitchesView()
            }
        }
        .navigationDestination(for: SessionRoute.self) { SessionDestination(route: $0) }
        .refreshable { await store.loadHub(); await store.loadClaude() }
        .sheet(item: $compose) { k in ComposeView(kind: k) { done in compose = nil; if done { seg = k.needsApproval ? .approval : .running } } }
        .sheet(isPresented: $claudeNew) { ClaudeComposeView(resume: nil) { done in claudeNew = false; if done { seg = .running } } }
        .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible, presenting: confirm) { p in
            Button(p.button, role: p.destructive ? .destructive : nil) {
                Task {
                    let err = await store.act(p.path, p.body)
                    flash(err ?? (store.demo ? "演示：已" + p.button : "已" + p.button))
                }
            }
            Button("取消", role: .cancel) {}
        } message: { p in Text(p.message) }
        .overlay(alignment: .bottom) { ToastView(text: $toast) }
        .onAppear {
            if let s = ProcessInfo.processInfo.environment["AT_DISPATCH_SEG"], let v = Seg(rawValue: s) { seg = v }
        }
    }

    private func flash(_ s: String) { withAnimation { toast = s } }

    private func label(_ s: Seg) -> String {
        guard let h = store.hub else { return s.rawValue }
        switch s {
        case .running:
            let n = h.running.count + h.queued.count + store.runningClaude.count
            return n > 0 ? "进行中 \(n)" : s.rawValue
        case .approval: return h.awaiting.isEmpty ? s.rawValue : "等点头 \(h.awaiting.count)"
        default: return s.rawValue
        }
    }

    // MARK: 新活

    private var newWork: some View {
        let kinds = store.hub?.kinds ?? []
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "交给派活中枢", trailing: "用主号额度")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(kinds.filter { !$0.needsApproval }) { k in kindTile(k) }
            }
            SectionTitle(title: "要你点头的", trailing: "只准备，不执行")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(kinds.filter(\.needsApproval)) { k in kindTile(k) }
            }
            SectionTitle(title: "Gemini 会话")
            CardList {
                Button { claudeNew = true } label: {
                    Row(title: "新开一个会话", subtitle: "选机器和项目，直接让 Gemini 开干（支持生图）") { SymbolBox(name: "plus.bubble") }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("claude-new")
                Divider2(inset: 58)
                Row(title: "接着聊", subtitle: "在「会话」里打开任意一个，底下就能接着说", chevron: false) { SymbolBox(name: "arrowshape.turn.up.left") }
            }
        }
    }

    private func kindTile(_ k: HubKind) -> some View {
        let usable = k.available && k.enabled
        return Button { compose = k } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: KindStyle.symbol(k.id))
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 34, height: 34)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(k.name).font(.headline).foregroundStyle(T.ink)
                    Text(!k.available ? (k.note.isEmpty ? "暂时不能用" : k.note) : (!k.enabled ? "已关掉" : (k.note.isEmpty ? KindStyle.blurb(k.id) : k.note)))
                        .font(.footnote).foregroundStyle(T.sub).lineLimit(2, reservesSpace: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .opacity(usable ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!usable)
        .accessibilityIdentifier("kind-" + k.id)
    }

    // MARK: 进行中

    private var running: some View {
        let h = store.hub
        let runs = h?.running ?? []
        let queued = h?.queued ?? []
        let cj = store.runningClaude
        return VStack(alignment: .leading, spacing: 10) {
            if runs.isEmpty && queued.isEmpty && cj.isEmpty {
                EmptyState(symbol: "paperplane", title: "现在没有在跑的活", detail: h?.headline ?? "")
            }
            if !runs.isEmpty {
                SectionTitle(title: "在跑", tone: .work, count: runs.count)
                CardList {
                    ForEach(Array(runs.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider2() }
                        HStack(spacing: 12) {
                            ProgressView().tint(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.body).lineLimit(2)
                                Text([r.kindName, r.machine, r.started.map { "已跑 " + Fmt.duration(Date().timeIntervalSince($0)) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(T.sub)
                            }
                            Spacer()
                            Button("停止") {
                                confirm = Pending(title: "停掉这件活？", message: r.title + "\n已经花掉的额度不会退回。", button: "停止", destructive: true, path: API.stopRun(r.id))
                            }
                            .font(.subheadline.weight(.medium)).foregroundStyle(.red)
                        }
                        .padding(.horizontal, T.pad).padding(.vertical, 12)
                    }
                }
            }
            if !cj.isEmpty {
                SectionTitle(title: "App 派的 Gemini", tone: .work, count: cj.count)
                CardList {
                    ForEach(Array(cj.enumerated()), id: \.element.id) { i, j in
                        if i > 0 { Divider2() }
                        NavigationLink(value: DispatchRoute.claudeJob(j.id)) {
                            Row(title: j.prompt, subtitle: Machine.short(j.machine) + " · " + j.project + " · " + (j.mode == "edit" ? "可改文件" : "只读"),
                                value: j.started.map { Fmt.duration(Date().timeIntervalSince($0)) } ?? "") { ProgressView().tint(.blue) }
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !queued.isEmpty {
                SectionTitle(title: "排队", count: queued.count)
                CardList {
                    ForEach(Array(queued.enumerated()), id: \.element.id) { i, j in
                        if i > 0 { Divider2() }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(j.title).font(.body).lineLimit(2)
                                Text(j.kindName + " · " + Fmt.ago(j.created) + "加的").font(.subheadline).foregroundStyle(T.sub)
                            }
                            Spacer()
                            Menu {
                                Button("马上派") { confirm = Pending(title: "马上派这件？", message: j.title, button: "马上派", destructive: false, path: API.job(j.id, "dispatch")) }
                                Button("移出活儿池", role: .destructive) { confirm = Pending(title: "把这件移出活儿池？", message: j.title, button: "移出", destructive: true, path: API.job(j.id, "remove")) }
                            } label: { Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(T.sub) }
                        }
                        .padding(.horizontal, T.pad).padding(.vertical, 12)
                    }
                }
            }
        }
    }

    // MARK: 等点头

    private var approvals: some View {
        let list = store.hub?.awaiting ?? []
        return VStack(alignment: .leading, spacing: 10) {
            if list.isEmpty {
                EmptyState(symbol: "hand.thumbsup", title: "没有要你点头的", detail: "发帖、花钱、删东西、改在用的服务这几类活，准备好后会停在这里。")
            }
            ForEach(list) { j in
                Card {
                    HStack { Tag(text: j.kindName, tone: .wait); Spacer(); Text(Fmt.ago(j.created)).font(.footnote).foregroundStyle(T.sub) }
                    Text(j.title).font(.headline).padding(.top, 8)
                    Text("批准后才会真的动手；拒绝就丢掉这件。").font(.footnote).foregroundStyle(T.sub).padding(.top, 4)
                    HStack(spacing: 10) {
                        Button {
                            confirm = Pending(title: "拒绝这件活？", message: j.title, button: "拒绝", destructive: true, path: API.job(j.id, "reject"))
                        } label: {
                            Text("拒绝").font(.body.weight(.medium)).frame(maxWidth: .infinity).frame(height: 44)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .accessibilityIdentifier("reject-" + j.id)
                        Button {
                            confirm = Pending(title: "批准这件活？", message: j.title + "\n批准后会真的执行。", button: "批准", destructive: false, path: API.job(j.id, "approve"))
                        } label: {
                            Text("批准").font(.body.weight(.semibold)).foregroundStyle(Color(.systemBackground)).frame(maxWidth: .infinity).frame(height: 44)
                                .background(Color.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .accessibilityIdentifier("approve-" + j.id)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 14)
                }
            }
        }
    }

    // MARK: 报告

    private var reports: some View {
        let hubReports = store.hub?.reports ?? []
        let done = store.claudeJobs.filter { !$0.running }
        return VStack(alignment: .leading, spacing: 10) {
            if hubReports.isEmpty && done.isEmpty { EmptyState(symbol: "doc.text", title: "还没有报告") }
            if !hubReports.isEmpty {
                SectionTitle(title: "派活中枢", count: hubReports.count)
                CardList {
                    ForEach(Array(hubReports.prefix(30).enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider2(inset: 40) }
                        NavigationLink(value: DispatchRoute.report(r.id, r.title)) {
                            Row(title: r.title, subtitle: [r.kindName, Fmt.duration(r.duration), Fmt.usd(r.cost)].joined(separator: " · "), value: Fmt.ago(r.finished), lines: 1) {
                                Dot(tone: r.ok ? .calm : .bad).frame(width: 14)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !done.isEmpty {
                SectionTitle(title: "App 派的 Gemini", count: done.count)
                CardList {
                    ForEach(Array(done.prefix(30).enumerated()), id: \.element.id) { i, j in
                        if i > 0 { Divider2(inset: 40) }
                        NavigationLink(value: DispatchRoute.claudeJob(j.id)) {
                            Row(title: j.prompt, subtitle: Machine.short(j.machine) + " · " + j.project + " · " + j.statusName, value: Fmt.ago(j.finished)) {
                                Dot(tone: j.status == "done" ? .calm : .bad).frame(width: 14)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

enum KindStyle {
    static func symbol(_ id: String) -> String {
        switch id {
        case "paint": return "paintbrush.pointed"
        case "research": return "doc.text.magnifyingglass"
        case "memory_review": return "brain"
        case "bug_hunt": return "ladybug"
        case "asset_tag": return "tag"
        case "render_preview": return "cube.transparent"
        case "publish": return "paperplane"
        case "spend": return "creditcard"
        case "delete": return "trash"
        case "live_service": return "server.rack"
        default: return "square.dashed"
        }
    }

    static func blurb(_ id: String) -> String {
        switch id {
        case "paint": return "Gemini 原生绘画出图"
        case "research": return "查资料、写一份报告"
        case "publish": return "准备好稿子，等你点头发"
        case "spend": return "列出要买的和价格"
        case "delete": return "列出要删的，等你确认"
        case "live_service": return "写好改动方案和回滚办法"
        default: return ""
        }
    }

    /// 每类活的现成写法，点一下填进去
    static func templates(_ id: String) -> [(String, String)] {
        switch id {
        case "paint": return [("分镜首帧", "画一张 16:9 电影感实拍质感分镜首帧：____，注意真实光影与镜头景深。"),
                              ("概念海报", "为「____」设计一张极简工业风概念海报，突出主体质感与留白。"),
                              ("小镇插画", "画一张温暖细节丰富的微缩模型风格插画：____。")]
        case "research": return [("竞品调研", "调研：____ 的竞品，列出主要玩家、定价、差异点，最后给结论。"),
                                 ("选题调研", "围绕「____」找 10 个视频选题，每个写清角度、参考案例和为什么现在做。"),
                                 ("技术方案", "比较 ____ 的几种做法，写清各自的成本、风险和推荐方案。")]
        case "memory_review": return [("每周体检", "检查记忆里重复、过期、互相矛盾的条目，出一份修改建议清单。")]
        case "bug_hunt": return [("补测试", "给 ____ 补单元测试，找到的 Bug 在副本里修好并出补丁。"),
                                 ("查报错", "____ 最近报错，找到原因，在副本里修并说明怎么验证。")]
        case "asset_tag": return [("素材打标", "给 ____ 目录的素材打标签建议：画面内容、景别、可用场景。")]
        case "publish": return [("发视频", "准备 ____ 的发布：标题 3 个备选、简介、标签、封面文字。")]
        case "spend": return [("采购清单", "列出 ____ 要买的东西、链接、价格和理由。")]
        case "delete": return [("清理磁盘", "列出 ____ 里可以删的大文件和目录，写清每项是什么、删了有什么影响。")]
        case "live_service": return [("改服务", "要改 ____：写清改动、影响范围、怎么验证、怎么回滚。")]
        default: return []
        }
    }
}

struct QuotaCard: View {
    var hub: Hub
    var onConfirm: (DispatchView.Pending) -> Void

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(hub.accountLabel + " · " + hub.plan).font(.headline)
                Spacer()
                Tag(text: hub.paused ? "已暂停" : (hub.running.isEmpty ? "待命" : "在派活"), tone: hub.paused ? .wait : (hub.running.isEmpty ? .calm : .work))
            }
            HStack(alignment: .top, spacing: 20) {
                quota("Gemini · 5 小时余量", remaining: hub.fiveRemaining, used: hub.five, reset: hub.fiveReset)
                quota("Gemini · 本周余量", remaining: hub.weeklyRemaining, used: hub.weekly, reset: hub.weeklyReset)
            }
            .padding(.top, 14)
            if let rRem = hub.rescueRemaining {
                HStack {
                    Text("Claude 独立救急池").font(.caption).foregroundStyle(T.sub)
                    Spacer()
                    Text(rRem >= 99.9 ? "满额 100% 保留" : "剩 \(Fmt.pct(rRem))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(T.sub)
                }
                .padding(.top, 8)
            }
            HStack(spacing: 0) {
                stat("\(hub.dispatched)", "今天派出")
                stat("\(hub.done)", "做完")
                stat(Fmt.usd(hub.cost), "花费")
            }
            .padding(.top, 16)
            if !hub.pacing.isEmpty {
                Text(hub.pacing).font(.footnote).foregroundStyle(T.sub).padding(.top, 12).fixedSize(horizontal: false, vertical: true)
            }
            Button {
                onConfirm(hub.paused
                    ? .init(title: "继续自动派活？", message: "派活中枢会按额度节奏继续派活儿池里的活。", button: "继续派活", destructive: false, path: API.resume)
                    : .init(title: "暂停自动派活？", message: "在跑的活不受影响，只是不再派新的。", button: "暂停", destructive: true, path: API.pause))
            } label: {
                Label(hub.paused ? "继续派活" : "暂停派活", systemImage: hub.paused ? "play.fill" : "pause.fill")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
            .accessibilityIdentifier("hub-pause")
        }
        .accessibilityIdentifier("quota-card")
    }

    private func quota(_ label: String, remaining: Double?, used: Double?, reset: Date?) -> some View {
        let remVal = remaining ?? used.map { max(0, 100 - $0) }
        let usedVal = max(0, min(100, used ?? remVal.map { max(0, 100 - $0) } ?? 0))
        let remDisplay = max(0, min(100, remVal ?? (100 - usedVal)))
        let isLow = usedVal >= hub.badLimit
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label).font(.footnote).foregroundStyle(T.sub)
                Spacer()
                Text(remVal == nil && used == nil ? "—" : "剩 \(Fmt.pct(remDisplay))")
                    .font(.num(22))
                    .foregroundStyle(isLow ? .red : T.ink)
            }
            Meter(value: remDisplay, tone: isLow ? .bad : nil, height: 5)
            Text("官方直读 · " + Fmt.until(reset)).font(.caption).foregroundStyle(T.faint)
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.num(20))
            Text(l).font(.caption).foregroundStyle(T.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ToastView: View {
    @Binding var text: String?
    var body: some View {
        if let text {
            Text(text)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 14)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("toast")
                .task {
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    withAnimation { self.text = nil }
                }
        }
    }
}

// MARK: 写一件活

struct ComposeView: View {
    @Environment(Store.self) private var store
    var kind: HubKind
    var finish: (Bool) -> Void
    @State private var title: String
    @State private var prompt: String

    init(kind: HubKind, initialTitle: String = "", initialPrompt: String = "", finish: @escaping (Bool) -> Void) {
        self.kind = kind
        self.finish = finish
        _title = State(initialValue: initialTitle)
        _prompt = State(initialValue: initialPrompt)
    }
    @State private var target = "auto"
    @State private var now = true
    @State private var step = 0
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if step == 0 { form } else if step == 1 { review } else { sent }
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle(step == 1 ? "确认一下" : kind.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step < 2 { Button(step == 1 ? "返回" : "取消") { if step == 1 { step = 0 } else { finish(false) } } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if step == 0 {
                        Button("下一步") { step = 1 }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("compose-next")
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var machines: [HubSwitch] { (store.hub?.switches ?? []).filter { $0.type == "machine" && $0.enabled && $0.connected } }

    private var form: some View {
        Form {
            let t = KindStyle.templates(kind.id)
            if !t.isEmpty {
                Section("现成的写法") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(t, id: \.0) { tp in
                                Chip(text: tp.0, on: false) { title = tp.0; prompt = tp.1 }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            }
            Section("标题") {
                TextField("一句话说清这件活", text: $title).accessibilityIdentifier("compose-title")
            }
            Section {
                TextEditor(text: $prompt).frame(minHeight: 150).accessibilityIdentifier("compose-prompt")
            } header: { Text("要求") } footer: { Text("写清要什么结果、交付成什么样。Gemini 会照这个干。") }
            if !kind.needsApproval {
                Section {
                    Picker("哪台机器", selection: $target) {
                        Text("自动挑").tag("auto")
                        ForEach(machines) { m in Text(m.name).tag(m.id) }
                    }
                    Toggle("马上派，不排队", isOn: $now)
                }
            }
        }
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card {
                    HStack { Tag(text: kind.name, tone: kind.needsApproval ? .wait : .calm); Spacer() }
                    Text(title).font(.title3.weight(.semibold)).padding(.top, 8)
                    Text(prompt).font(.body).foregroundStyle(T.sub).padding(.top, 6)
                }
                CardList {
                    KV(k: "机器", v: target == "auto" ? "自动挑" : (machines.first { $0.id == target }?.name ?? target))
                    Divider2()
                    KV(k: "什么时候开始", v: kind.needsApproval ? "先准备方案" : (now ? "马上" : "排进活儿池，按额度节奏派"))
                    Divider2()
                    KV(k: "额度", v: store.hub.map { "\($0.accountLabel) · 5h 剩 \(Fmt.pct($0.fiveRemaining)) · 本周剩 \(Fmt.pct($0.weeklyRemaining))" } ?? "")
                }
                Label(kind.needsApproval ? "这类活只准备、不执行。准备好后停在「等点头」，你批准了才会真的动手。" : "派出去就会开工，做完会发通知给你。",
                      systemImage: kind.needsApproval ? "hand.raised" : "bell")
                    .font(.footnote).foregroundStyle(T.sub)
                    .padding(.horizontal, 4)
                if let error { Text(error).font(.subheadline).foregroundStyle(.red) }
                Button(action: send) {
                    ZStack {
                        if sending { ProgressView().tint(Color(.systemBackground)) } else { Text(kind.needsApproval ? "确认，先去准备" : "确认派出").font(.headline) }
                    }
                    .foregroundStyle(Color(.systemBackground))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(sending)
                .accessibilityIdentifier("compose-confirm")
            }
            .padding(16)
        }
    }

    private var sent: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle").font(.system(size: 54, weight: .light))
            Text(kind.needsApproval ? "已交给中枢去准备" : "派出去了").font(.title2.weight(.semibold))
            Text(kind.needsApproval ? "准备好会停在「等点头」，到时候通知你。" : "在「进行中」能看到进度，做完会通知你。")
                .font(.body).foregroundStyle(T.sub).multilineTextAlignment(.center)
            Spacer()
            Button { finish(true) } label: {
                Text("去看进度").font(.headline).foregroundStyle(Color(.systemBackground)).frame(maxWidth: .infinity).frame(height: 52)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .accessibilityIdentifier("compose-done")
        }
        .padding(24)
    }

    private func send() {
        sending = true
        error = nil
        Task {
            let e = await store.dispatch(title: title, kind: kind.id, prompt: prompt, target: target == "auto" ? nil : target, now: now && !kind.needsApproval)
            sending = false
            if let e { error = e } else { step = 2 }
        }
    }
}

// MARK: 报告

struct ReportDetail: View {
    @Environment(Store.self) private var store
    var id: String
    var title: String
    @State private var text: String?
    @State private var images: [String] = []
    @State private var share = false

    var body: some View {
        let r = store.hub?.reports.first { $0.id == id }
        Page {
            Card {
                if let r {
                    HStack {
                        Tag(text: r.ok ? "做完了" : "没做成", tone: r.ok ? .calm : .bad)
                        Text(r.kindName).font(.footnote).foregroundStyle(T.sub)
                        Spacer()
                        Text(Fmt.ago(r.finished)).font(.footnote).foregroundStyle(T.sub)
                    }
                }
                Text(title).font(.title3.weight(.semibold)).padding(.top, 8)
                if let r {
                    Text("用时 \(Fmt.duration(r.duration)) · 花费 \(Fmt.usd(r.cost))").font(.footnote.monospacedDigit()).foregroundStyle(T.sub).padding(.top, 4)
                    if let e = r.error { Text(e).font(.subheadline).foregroundStyle(.red).padding(.top, 6) }
                }
            }
            ForEach(images, id: \.self) { p in
                AuthImageCard(path: p)
            }
            if let text {
                Card { MarkdownText(text: Redact.secretsOnly(text)) }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            }
        }
        .navigationTitle("报告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { share = true } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("分享")
            }
        }
        .sheet(isPresented: $share) {
            SharePreview(card: .result(title: title, kind: r?.kindName ?? "", ok: r?.ok ?? true, summary: text ?? "", meta: r.map { "用时 \(Fmt.duration($0.duration))" } ?? ""))
        }
        .task {
            let j = try? await store.backend.get(API.report(id))
            text = j?["text"].string ?? j?["markdown"].string ?? "报告还没写出来"
            images = j?["images"].array.compactMap(\.string) ?? []
        }
    }
}

struct ClaudeJobDetail: View {
    @Environment(Store.self) private var store
    var id: String
    @State private var full: String?
    @State private var images: [String] = []
    @State private var confirmStop = false

    var body: some View {
        let j = store.claudeJobs.first { $0.id == id }
        Page {
            if let j {
                Card {
                    HStack {
                        Tag(text: j.statusName, tone: j.running ? .work : (j.status == "done" ? .calm : .bad))
                        Text(Machine.short(j.machine) + " · " + j.project).font(.footnote).foregroundStyle(T.sub)
                        Spacer()
                    }
                    Text(j.prompt).font(.title3.weight(.semibold)).padding(.top, 8)
                    Text([j.mode == "edit" ? "可以改文件" : "只读", j.turns.map { "\($0) 轮" } ?? "", j.cost.map(Fmt.usd) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote.monospacedDigit()).foregroundStyle(T.sub).padding(.top, 4)
                }
                if j.running {
                    HStack(spacing: 10) {
                        ProgressView().tint(.blue)
                        Text("Gemini 正在干活，做完会通知你").font(.subheadline).foregroundStyle(T.sub)
                    }
                    .padding(.horizontal, 4)
                    Button(role: .destructive) { confirmStop = true } label: {
                        Text("停止").font(.body.weight(.medium)).frame(maxWidth: .infinity).frame(height: 44)
                            .background(T.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                if !j.error.isEmpty { Card { Text(j.error).foregroundStyle(.red) } }
                ForEach(images, id: \.self) { p in
                    AuthImageCard(path: p)
                }
                if let full, !full.isEmpty { Card { MarkdownText(text: Redact.secretsOnly(full)) } }
                else if !j.resultHead.isEmpty { Card { Text(Redact.secretsOnly(j.resultHead)) } }
                if !j.sid.isEmpty {
                    NavigationLink(value: SessionRoute.session(j.machine == "mini" ? "m4" : j.machine, j.sid)) {
                        Row(title: "打开这个会话", subtitle: "看完整过程，也能接着聊") { SymbolBox(name: "bubble.left.and.text.bubble.right") }
                            .background(T.card, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
                    }.buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Gemini")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("停掉这个任务？", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("停止", role: .destructive) { Task { await store.act(API.claudeStop(id)) } }
            Button("取消", role: .cancel) {}
        }
        .task(id: j?.status) {
            if let r = try? await store.backend.get(API.claudeJob(id)) {
                full = r["result"].string
                images = r["images"].array.compactMap(\.string)
            }
        }
    }
}

// MARK: 开关

struct SwitchesView: View {
    @Environment(Store.self) private var store
    @State private var pending: (HubSwitch, Bool)?

    var body: some View {
        let sw = store.hub?.switches ?? []
        Page {
            Text("关掉的账号、机器或活的种类，中枢就不会再往上派。改之前会再问你一次。")
                .font(.footnote).foregroundStyle(T.sub).padding(.horizontal, 4)
            group("账号", sw.filter { $0.type == "account" })
            group("机器", sw.filter { $0.type == "machine" })
            group("活的种类", sw.filter { $0.type == "kind" })
        }
        .navigationTitle("开关")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(pending.map { ($0.1 ? "打开" : "关掉") + "「" + $0.0.name + "」？" } ?? "",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            if let (s, on) = pending {
                Button(on ? "打开" : "关掉", role: on ? nil : .destructive) {
                    Task { await store.act(API.toggle, ["type": s.type, "id": s.id, "enabled": on]) }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func group(_ title: String, _ list: [HubSwitch]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: title)
            CardList {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider2() }
                    Toggle(isOn: Binding(get: { s.enabled }, set: { pending = (s, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name)
                            let note = [s.connected ? "" : (s.type == "machine" ? "没接入" : "暂时不能用"), s.note].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(T.sub) }
                        }
                    }
                    .tint(Color.primary)
                    .disabled(!s.connected && !s.enabled)
                    .padding(.horizontal, T.pad).padding(.vertical, 10)
                    .accessibilityIdentifier("switch-\(s.type)-\(s.id)")
                }
            }
        }
    }
}
