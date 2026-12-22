import PhotosUI
import SwiftUI
import UIKit

enum SessionRoute: Hashable {
    case session(String, String)
    case agent(String, String, String, String)
    case new
    case newWithDraft(String, String) // cwd, initialPrompt
}

struct SessionDestination: View {
    var route: SessionRoute
    var body: some View {
        switch route {
        case .session(let m, let sid):
            SessionDetail(machine: m, sid: sid, agent: nil, agentTitle: nil)
        case .agent(let m, let sid, let a, let t):
            SessionDetail(machine: m, sid: sid, agent: a, agentTitle: t)
        case .new:
            NewChatView()
        case .newWithDraft(let cwd, let prompt):
            NewChatView(initialCwd: cwd, initialPrompt: prompt)
        }
    }
}

// MARK: - 工作台首屏（原会话 + 待拍板审批与异常合一）

struct SessionsView: View {
    @Environment(Store.self) private var store
    @State private var q = ""
    @State private var machine = "all"
    @State private var status = "active"
    @State private var showSearch = false
    @State private var searchQuery = ""
    @State private var showSettings = false
    @State private var quickCompose: HubKind?
    @State private var showQuickKinds = false
    @State private var confirmApproval: ApprovalConfirm?
    @State private var toast: String?

    struct ApprovalConfirm: Identifiable {
        var id = UUID()
        var title: String
        var message: String
        var button: String
        var destructive: Bool
        var path: String
    }

    private var approvals: [HubJob] { store.hub?.awaiting ?? [] }
    private var urgentAlerts: [Attention] {
        store.attention.filter { a in
            if case .todo(let t) = a.source, t.go == .approvals { return false }
            return true
        }
    }

    var body: some View {
        let allFiltered = filtered
        let busyList = allFiltered.filter { $0.status == "busy" }
        let restList = allFiltered.filter { $0.status != "busy" }
        let groups = grouped(restList)

        List {
            if store.demo {
                Section {
                    DemoBanner()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            // 待拍板区（有事才出现，没事零干扰）
            if !approvals.isEmpty || !urgentAlerts.isEmpty {
                Section {
                    ForEach(approvals) { job in
                        approvalRow(job)
                    }
                    ForEach(urgentAlerts.prefix(4)) { att in
                        alertRow(att)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    withAnimation(Motion.spring) { store.snooze(att) }
                                } label: {
                                    Label("明早提醒", systemImage: "clock")
                                }
                                .tint(Color(.systemGray))
                            }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Circle().fill(urgentAlerts.contains { $0.tone == .bad } ? Color.red : Color.orange).frame(width: 8, height: 8)
                        Text("待你拍板 \(approvals.count + urgentAlerts.count)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(T.ink)
                        Spacer()
                    }
                    .textCase(nil)
                }
            }

            // 筛选胶囊条
            Section {
                filtersBar
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if allFiltered.isEmpty {
                EmptyState(
                    symbol: "bubble.left.and.bubble.right",
                    title: q.isEmpty ? "当前没有会话" : "没有匹配的会话",
                    detail: q.isEmpty ? "点右上角新开一个对话，或在电脑反重力里直接开干" : "标题、项目目录和最近回复都搜过了"
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            // 置顶：正在跑的活跃任务
            if !busyList.isEmpty {
                Section {
                    ForEach(busyList) { s in
                        NavigationLink(value: SessionRoute.session(s.machine, s.sid)) {
                            SessionRow(s: s)
                        }
                        .accessibilityIdentifier("session-busy-row")
                    }
                } header: {
                    HStack(spacing: 6) {
                        Circle().fill(Color.blue).frame(width: 7, height: 7)
                        Text("正在执行 \(busyList.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
                    }
                    .textCase(nil)
                }
            }

            // 按时间分组的会话流
            ForEach(groups, id: \.0) { g in
                Section(g.0) {
                    ForEach(g.1.prefix(status == "all" ? 80 : 200)) { s in
                        NavigationLink(value: SessionRoute.session(s.machine, s.sid)) {
                            SessionRow(s: s)
                        }
                        .accessibilityIdentifier("session-row")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .scrollContentBackground(.hidden)
        .background(T.bg.ignoresSafeArea())
        .searchable(text: $q, prompt: "搜会话标题、项目、结论")
        .navigationTitle("工作台")
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Button { showSettings = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel("设置")
                .accessibilityIdentifier("open-settings")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showSearch = true } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("全局搜索")
                .accessibilityIdentifier("open-search")

                NavigationLink(value: SessionRoute.new) {
                    Image(systemName: "square.and.pencil")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("新对话")
                .accessibilityIdentifier("chat-new")
            }
        }
        .navigationDestination(for: SessionRoute.self) { SessionDestination(route: $0) }
        .navigationDestination(for: TownRoute.self) { TownDestination(route: $0) }
        .refreshable {
            async let a: Void = store.loadSessions()
            async let b: Void = store.loadHub()
            async let c: Void = store.loadTown()
            _ = await (a, b, c)
        }
        .sheet(isPresented: $showSearch) {
            NavigationStack {
                SearchView(query: $searchQuery)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showSearch = false } } }
            }
            .environment(store)
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { showSettings = false } } }
            }
            .environment(store)
        }
        .sheet(isPresented: $showQuickKinds) {
            QuickDispatchKindsSheet { kind in
                showQuickKinds = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { quickCompose = kind }
            }
            .environment(store)
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $quickCompose) { k in
            ComposeView(kind: k) { done in
                quickCompose = nil
                if done { withAnimation { toast = "已交给派活中枢" } }
            }
            .environment(store)
        }
        .confirmationDialog(
            confirmApproval?.title ?? "",
            isPresented: Binding(get: { confirmApproval != nil }, set: { if !$0 { confirmApproval = nil } }),
            titleVisibility: .visible,
            presenting: confirmApproval
        ) { c in
            Button(c.button, role: c.destructive ? .destructive : nil) {
                Task {
                    let err = await store.act(c.path)
                    withAnimation { toast = err ?? "已\(c.button)" }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { c in Text(c.message) }
        .overlay(alignment: .bottom) { ToastView(text: $toast).padding(.bottom, 16) }
        .onAppear {
            if let s = ProcessInfo.processInfo.environment["AT_SESSION_STATUS"] { status = s }
        }
    }

    // MARK: 待拍板行

    private func approvalRow(_ j: HubJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Tag(text: "等点头 · " + j.kindName, tone: .wait)
                Spacer()
                Text(Fmt.ago(j.created)).font(.caption).foregroundStyle(T.faint)
            }
            Text(j.title).font(.subheadline.weight(.semibold)).foregroundStyle(T.ink)
            HStack(spacing: 10) {
                Button {
                    confirmApproval = ApprovalConfirm(title: "拒绝这件活？", message: j.title, button: "拒绝", destructive: true, path: API.job(j.id, "reject"))
                } label: {
                    Text("拒绝")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    confirmApproval = ApprovalConfirm(title: "批准立即执行？", message: j.title, button: "批准", destructive: false, path: API.job(j.id, "approve"))
                } label: {
                    Text("批准执行")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(Color.primary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func alertRow(_ a: Attention) -> some View {
        let draftInfo: (String, String)? = {
            if case .issue(let i) = a.source {
                return (store.claudeProjects.first?.cwd ?? "", store.dispatchDraft(for: i).prompt)
            }
            return nil
        }()

        if let (cwd, prompt) = draftInfo {
            NavigationLink(value: SessionRoute.newWithDraft(cwd, prompt)) {
                alertLabel(a, actionHint: "开会话处理")
            }
        } else {
            Button {
                switch a.source {
                case .issue(let i): present(.issue(i.id))
                case .todo(let t):
                    switch t.go {
                    case .unit(let id): present(.unit(id))
                    case .capability(let id): present(.capability(id))
                    case .tickets(let s): present(.tickets(s))
                    case .issue(let k): present(.issue(k))
                    default: break
                    }
                }
            } label: {
                alertLabel(a, actionHint: "查看")
            }
            .buttonStyle(.plain)
        }
    }

    private func alertLabel(_ a: Attention, actionHint: String) -> some View {
        HStack(spacing: 10) {
            Text(a.tag)
                .font(.caption2.weight(.bold))
                .foregroundStyle(a.tone.color)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(a.tone.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.subheadline.weight(.medium)).foregroundStyle(T.ink).lineLimit(1)
                Text(a.detail).font(.caption).foregroundStyle(T.sub).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(actionHint).font(.caption.weight(.medium)).foregroundStyle(.blue)
        }
        .padding(.vertical, 2)
    }

    // MARK: 筛选条

    private var filtersBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(text: "活跃 \(store.sessions.filter { $0.status != "ended" }.count)", on: status == "active") { status = "active" }
                Chip(text: "正在跑 \(store.busySessions.count)", on: status == "busy") { status = "busy" }
                Chip(text: "全部归档", on: status == "all") { status = "all" }

                if store.sessionMachines.count > 1 {
                    Rectangle().fill(T.line).frame(width: 1, height: 18)
                    Menu {
                        Picker("机器", selection: $machine) {
                            Text("全部机器").tag("all")
                            ForEach(store.sessionMachines, id: \.id) { m in
                                Text(m.name + (m.online ? "" : "（离线）")).tag(m.id)
                            }
                        }
                    } label: {
                        menuChip(machine == "all" ? "机器" : Machine.short(machine), on: machine != "all")
                    }
                }

                if let kinds = store.hub?.kinds, !kinds.isEmpty {
                    Button { showQuickKinds = true } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill").font(.caption2)
                            Text("快捷派工")
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .foregroundStyle(T.ink)
                        .background(T.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("open-quick-kinds")
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func menuChip(_ t: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Text(t)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12).padding(.vertical, 7)
        .foregroundStyle(on ? Color(.systemBackground) : T.ink)
        .background(on ? Color.primary : T.card, in: Capsule())
    }

    private var filtered: [ClaudeSession] {
        store.sessions.filter { s in
            if machine != "all" && s.machine != machine { return false }
            switch status {
            case "active": if s.status == "ended" { return false }
            case "busy": if s.status != "busy" { return false }
            default: break
            }
            if !q.isEmpty {
                return (s.title + " " + s.cwd + " " + s.preview).localizedCaseInsensitiveContains(q)
            }
            return true
        }
    }

    private func grouped(_ list: [ClaudeSession]) -> [(String, [ClaudeSession])] {
        let cal = Calendar.current
        var today: [ClaudeSession] = [], yest: [ClaudeSession] = [], week: [ClaudeSession] = [], older: [ClaudeSession] = []
        for s in list {
            guard let d = s.last else { older.append(s); continue }
            if cal.isDateInToday(d) { today.append(s) }
            else if cal.isDateInYesterday(d) { yest.append(s) }
            else if Date().timeIntervalSince(d) < 7 * 86400 { week.append(s) }
            else { older.append(s) }
        }
        return [("今天", today), ("昨天", yest), ("最近 7 天", week), ("更早", older)].filter { !$0.1.isEmpty }
    }
}

struct QuickDispatchKindsSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onPick: (HubKind) -> Void

    var body: some View {
        NavigationStack {
            Page {
                let kinds = store.hub?.kinds ?? []
                SectionTitle(title: "自动执行模板", trailing: "直接后台跑完通知")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(kinds.filter { !$0.needsApproval }) { k in tile(k) }
                }
                if kinds.contains(where: \.needsApproval) {
                    SectionTitle(title: "安全审批类", trailing: "先出方案等你点头")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(kinds.filter(\.needsApproval)) { k in tile(k) }
                    }
                }
            }
            .navigationTitle("快捷派工模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
    }

    private func tile(_ k: HubKind) -> some View {
        let usable = k.available && k.enabled
        return Button { onPick(k) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: KindStyle.symbol(k.id))
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(k.name).font(.subheadline.weight(.semibold)).foregroundStyle(T.ink)
                Text(k.note.isEmpty ? KindStyle.blurb(k.id) : k.note)
                    .font(.caption).foregroundStyle(T.sub).lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(usable ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!usable)
    }
}

struct SessionRow: View {
    var s: ClaudeSession

    private var sourceTag: String {
        switch s.source {
        case "desktop": return "桌面同步"
        case "sdk": return "后台任务"
        case "cli": return "命令行"
        default: return s.sourceName
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if s.status == "busy" {
                    Circle().fill(Color.blue).frame(width: 7, height: 7)
                }
                Text(s.displayTitle)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(T.ink)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(Fmt.ago(s.last))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(T.faint)
            }
            HStack(spacing: 6) {
                Text(sourceTag)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(s.source == "desktop" ? Color.blue : T.sub)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((s.source == "desktop" ? Color.blue.opacity(0.14) : Color(.tertiarySystemFill)), in: Capsule())
                Text(Machine.short(s.machine) + " · " + s.project)
                    .font(.caption)
                    .foregroundStyle(T.sub)
                    .lineLimit(1)
            }
            if !s.preview.isEmpty {
                Text(cleanPreview(s.preview))
                    .font(.subheadline)
                    .foregroundStyle(T.sub)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }

    private func cleanPreview(_ t: String) -> String {
        Redact.secretsOnly(t)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ChatAttachment: Identifiable {
    let id = UUID()
    let serverPath: String
    let preview: UIImage
}

// MARK: - 极净会话详情页（含顶部 0.1 秒跨会话秒切胶囊 + 单行折叠轨迹抽屉 + 语音/多图上传）

struct SessionDetail: View {
    @Environment(Store.self) private var store
    var machine: String
    var sid: String
    var agent: String?
    var agentTitle: String?
    var firstText: String? = nil
    var firstJob: String? = nil
    var firstQueue: [String] = []

    @State private var curMachine: String = ""
    @State private var curSid: String = ""
    @State private var msgs: [Msg] = []
    @State private var subagents: [JSON] = []
    @State private var truncated = false
    @State private var loading = false
    @State private var follow = true
    @State private var error: String?
    @State private var liveTask: Task<Void, Never>?

    // 按会话独立保存草稿，跨任务秒切不丢半句话
    @State private var drafts: [String: String] = [:]
    @State private var attachedImages: [ChatAttachment] = []
    @State private var uploadingCount = 0
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var voice = VoiceInputController()

    @AppStorage("chat.mode") private var mode = "edit"
    @AppStorage("chat.model") private var model = "gemini-4-carbon-medium"
    @State private var pending: [String] = []
    @State private var queue: [String] = []
    @State private var loadingOlder = false
    @State private var queueTick: Task<Void, Never>?
    @State private var gateHold: Date?
    @State private var jobId: String?
    @State private var sendError: String?
    @State private var pollTask: Task<Void, Never>?
    @State private var ourDone: Date?
    @State private var shareCard: ShareCard?
    @State private var activeTraceSteps: [TraceStep]?
    @FocusState private var typing: Bool

    private var activeM: String { curMachine.isEmpty ? machine : curMachine }
    private var activeS: String { curSid.isEmpty ? sid : curSid }

    private var draftBinding: Binding<String> {
        Binding(
            get: { drafts[activeS] ?? "" },
            set: { drafts[activeS] = $0 }
        )
    }

    private var session: ClaudeSession? {
        store.sessions.first { $0.machine == activeM && $0.sid == activeS }
    }

    private var othersBusy: Bool {
        guard jobId == nil, session?.status == "busy" else { return false }
        if let d = ourDone, Date().timeIntervalSince(d) < 120 { return false }
        return true
    }

    private var isRunningNow: Bool { jobId != nil || othersBusy }

    /// 供顶部一键秒切的活跃会话池（正在跑的优先 + 最近活跃的前 10 个）
    private var switchCandidates: [ClaudeSession] {
        let active = store.sessions.filter { $0.status != "ended" }
        let busy = active.filter { $0.status == "busy" }
        let idle = active.filter { $0.status != "busy" }
        var combined = busy + idle
        if let cur = session, !combined.contains(where: { $0.id == cur.id }) {
            combined.insert(cur, at: 0)
        }
        return Array(combined.prefix(12))
    }

    var body: some View {
        let bubbles = Bubble.build(msgs, sessionBusy: isRunningNow)
        VStack(spacing: 0) {
            if agent == nil && switchCandidates.count > 1 {
                taskSwitchStrip
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        sessionMetaHeader

                        if truncated {
                            Button { Task { await loadOlder() } } label: {
                                HStack(spacing: 6) {
                                    if loadingOlder { ProgressView().controlSize(.small) }
                                    Text(loadingOlder ? "正在拉更早记录…" : "查看更早对话")
                                }
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.blue)
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                            .disabled(loadingOlder)
                            .accessibilityIdentifier("chat-older")
                        }

                        if loading && msgs.isEmpty {
                            ProgressView().frame(maxWidth: .infinity).padding(40)
                        }
                        if let error, msgs.isEmpty {
                            Text(error).foregroundStyle(.red).font(.subheadline)
                        }

                        ForEach(bubbles) { b in
                            BubbleView(b: b) { steps in
                                activeTraceSteps = steps
                            }
                            .id(b.id)
                        }

                        ForEach(Array(pending.enumerated()), id: \.offset) { _, t in
                            BubbleView(b: .user(Msg(j: JSON(any: ["id": "pending", "role": "user", "text": t])))) { _ in }
                        }

                        if isRunningNow, !bubbles.contains(where: { if case .trace(_, _, let live) = $0 { return live }; return false }) {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small).tint(.blue)
                                Text(jobId != nil ? "正在思考执行…" : "电脑端正在运行…")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(T.sub)
                                Spacer()
                                if jobId != nil {
                                    Button("停止", action: stop)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.red)
                                        .accessibilityIdentifier("chat-stop")
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(T.card, in: Capsule())
                            .accessibilityIdentifier("chat-thinking")
                        }

                        ForEach(Array(queue.enumerated()), id: \.offset) { _, t in
                            VStack(alignment: .trailing, spacing: 4) {
                                BubbleView(b: .user(Msg(j: JSON(any: ["id": "queued", "role": "user", "text": t])))) { _ in }
                                    .opacity(0.65)
                                Text("已排队，当前这轮结束后立即发送")
                                    .font(.caption2).foregroundStyle(T.faint)
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityIdentifier("chat-queued")
                        }

                        Color.clear.frame(height: 2).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(TapGesture().onEnded { typing = false })
                .onChange(of: msgs.count) { _, _ in
                    prunePending()
                    if follow { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
                .onChange(of: session?.status) { _, _ in pump() }
                .onChange(of: queue.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: pending.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: activeS) { _, _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if agent == nil {
                        composerBar
                    }
                }
            }
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle(agentTitle ?? session?.displayTitle ?? "对话")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("自动滚到最新", isOn: $follow)
                    if jobId != nil {
                        Button(role: .destructive, action: stop) {
                            Label("停止当前运行", systemImage: "stop.circle")
                        }
                    }
                    if let s = session {
                        Button { shareCard = .session(s, lastAnswer) } label: {
                            Label("生成分享长图", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("session-menu")
            }
        }
        .sheet(item: $shareCard) { SharePreview(card: $0) }
        .sheet(isPresented: Binding(get: { activeTraceSteps != nil }, set: { if !$0 { activeTraceSteps = nil } })) {
            if let steps = activeTraceSteps {
                TraceDetailSheet(steps: steps)
                    .presentationDetents([.medium, .large])
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await handlePickedImages(items) }
        }
        .task(id: "\(activeM):\(activeS)") {
            if curMachine.isEmpty { curMachine = machine; curSid = sid }
            // 0.0 秒先从本地闪存灌入上次消息，消除切会话白屏转圈
            hydrateSessionCache()
            if activeS == sid {
                if let firstText, pending.isEmpty, msgs.isEmpty { pending = [firstText] }
                if !firstQueue.isEmpty, queue.isEmpty { queue = firstQueue }
                if let firstJob, jobId == nil { track(firstJob) }
            }
            await load()
        }
        .onDisappear {
            liveTask?.cancel()
            pollTask?.cancel()
            queueTick?.cancel()
            voice.cancel()
        }
    }

    // MARK: 顶部 0.1 秒多会话秒切条

    private var taskSwitchStrip: some View {
        ScrollViewReader { stripProxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(switchCandidates) { s in
                        let selected = (s.machine == activeM && s.sid == activeS)
                        Button {
                            guard !selected else { return }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            liveTask?.cancel()
                            pollTask?.cancel()
                            pending = []
                            queue = []
                            sendError = nil
                            error = nil
                            curMachine = s.machine
                            curSid = s.sid
                        } label: {
                            HStack(spacing: 6) {
                                if s.status == "busy" {
                                    Circle()
                                        .fill(selected ? Color(.systemBackground) : Color.blue)
                                        .frame(width: 6, height: 6)
                                }
                                Text(s.displayTitle)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: 136)
                            }
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .foregroundStyle(selected ? Color(.systemBackground) : T.ink)
                            .background(selected ? Color.primary : T.card, in: Capsule())
                            .overlay(
                                Capsule().stroke(Color.white.opacity(selected ? 0 : 0.07), lineWidth: 0.5)
                            )
                        }
                        .buttonStyle(.plain)
                        .id("sw:" + s.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .background(T.bg)
            .overlay(alignment: .bottom) {
                Rectangle().fill(T.line.opacity(0.45)).frame(height: 0.5)
            }
            .onAppear {
                if let cur = session { stripProxy.scrollTo("sw:" + cur.id, anchor: .center) }
            }
        }
    }

    private var lastAnswer: String {
        msgs.last { $0.role == "assistant" && !$0.progress && !$0.text.isEmpty }?.text ?? session?.preview ?? ""
    }

    private var sessionMetaHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let s = session {
                HStack(spacing: 6) {
                    Text(s.source == "desktop" ? "桌面实时同步" : s.sourceName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(s.source == "desktop" ? Color.blue : T.sub)
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background((s.source == "desktop" ? Color.blue.opacity(0.14) : Color(.tertiarySystemFill)), in: Capsule())
                    Text(Machine.short(s.machine) + " · " + s.project + (s.model.isEmpty ? "" : " · " + s.modelName))
                        .font(.caption)
                        .foregroundStyle(T.sub)
                        .lineLimit(1)
                }
            }
            if agent == nil && !subagents.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(subagents.enumerated()), id: \.offset) { _, a in
                            NavigationLink(value: SessionRoute.agent(activeM, activeS, a["agentId"].str, a["description"].str)) {
                                HStack(spacing: 5) {
                                    if !a["finished"].bool { Dot(tone: .work, size: 6) }
                                    Text(a["description"].str.isEmpty ? "子任务" : a["description"].str).lineLimit(1)
                                }
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(T.card, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: 多模态底部输入栏（传图 + 豆包语音 + 排队直发）

    private var composerBar: some View {
        let currentDraft = draftBinding.wrappedValue
        let canSend = (!currentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachedImages.isEmpty) && uploadingCount == 0 && !voice.recording

        return VStack(alignment: .leading, spacing: 7) {
            if let err = sendError ?? voice.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("chat-error")
            }

            if !attachedImages.isEmpty || uploadingCount > 0 {
                AttachmentStripView(images: $attachedImages, uploadingCount: uploadingCount)
            }

            ChatOptions(mode: $mode, model: $model) {
                let d = draftBinding.wrappedValue
                draftBinding.wrappedValue = d.isEmpty ? "画一张：" : (d + "\n画一张：")
                typing = true
            }
            .padding(.horizontal, 2)

            if voice.recording {
                HStack(spacing: 10) {
                    Circle().fill(Color.red).frame(width: 9, height: 9)
                    Text("正在听你说 · \(voice.seconds)s")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(T.ink)
                    Spacer()
                    Button("取消") { voice.cancel() }
                        .font(.subheadline)
                        .foregroundStyle(T.sub)
                        .padding(.horizontal, 8)
                    Button {
                        voice.stopAndTranscribe(store: store) { txt in
                            let cur = draftBinding.wrappedValue
                            draftBinding.wrappedValue = cur.isEmpty ? txt : (cur + " " + txt)
                        }
                    } label: {
                        Text("说完了")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Color.blue, in: Capsule())
                    }
                    .buttonStyle(.press)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassEffect(.regular, in: Capsule())
            } else {
                HStack(alignment: .bottom, spacing: 6) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .images) {
                        Group {
                            if uploadingCount > 0 {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(!attachedImages.isEmpty ? Color.blue : T.sub)
                            }
                        }
                        .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .disabled(uploadingCount > 0)
                    .accessibilityLabel("选择多张图片")

                    TextField(
                        voice.transcribing ? "正在转写语音…" : (isRunningNow ? "接着说，自动排在本轮后面" : "直接交代要做什么"),
                        text: draftBinding,
                        axis: .vertical
                    )
                    .lineLimit(1...6)
                    .focused($typing)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("chat-input")

                    Button {
                        typing = false
                        voice.toggle(store: store) { txt in
                            let cur = draftBinding.wrappedValue
                            draftBinding.wrappedValue = cur.isEmpty ? txt : (cur + " " + txt)
                        }
                    } label: {
                        Group {
                            if voice.transcribing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(T.sub)
                            }
                        }
                        .frame(width: 34, height: 36)
                    }
                    .buttonStyle(.plain)
                    .disabled(voice.transcribing)
                    .accessibilityLabel("语音输入")
                    .accessibilityIdentifier("chat-mic")

                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(canSend ? Color.blue : Color.gray.opacity(0.32), in: Circle())
                    }
                    .buttonStyle(.press)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                    .accessibilityIdentifier("chat-send")
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    // MARK: 数据读写与发送

    private func handlePickedImages(_ items: [PhotosPickerItem]) async {
        pickerItems = []
        uploadingCount += items.count
        for item in items {
            defer { uploadingCount = max(0, uploadingCount - 1) }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let ui = UIImage(data: data) else {
                sendError = "部分图片读取失败"
                continue
            }
            do {
                let res = try await store.uploadChatImage(ui)
                withAnimation(Motion.spring) {
                    attachedImages.append(ChatAttachment(serverPath: res.serverPath, preview: ui))
                }
            } catch {
                sendError = error.localizedDescription
            }
        }
    }

    private func hydrateSessionCache() {
        let k = LocalCache.sessionKey(machine: activeM, sid: activeS, agent: agent)
        if let j = LocalCache.loadJSON(key: k) {
            msgs = j["msgs"].array.map(Msg.init)
            subagents = j["subagents"].array
            truncated = j["truncated"].bool
        } else {
            msgs = []
            subagents = []
            truncated = false
        }
    }

    private func saveSessionCache(_ j: JSON) {
        guard !store.demo else { return }
        let k = LocalCache.sessionKey(machine: activeM, sid: activeS, agent: agent)
        LocalCache.saveJSON(j, key: k)
    }

    private func send() {
        var text = draftBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !attachedImages.isEmpty {
            let tags = attachedImages.map { "@[\($0.serverPath)]" }.joined(separator: " ")
            let defaultNote = attachedImages.count == 1 ? "请看这张图" : "请看这 \(attachedImages.count) 张图"
            text = text.isEmpty ? "\(tags)\n\(defaultNote)" : "\(tags)\n\(text)"
            attachedImages = []
        }
        guard !text.isEmpty else { return }
        draftBinding.wrappedValue = ""
        sendError = nil
        withAnimation(Motion.spring) { queue.append(text) }
        pump()
    }

    private func pump() {
        guard !queue.isEmpty else { queueTick?.cancel(); return }
        guard jobId == nil, !othersBusy, (gateHold ?? .distantPast) < Date() else {
            if queueTick == nil || queueTick!.isCancelled {
                queueTick = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        await store.loadSessions()
                        pump()
                    }
                }
            }
            return
        }
        queueTick?.cancel(); queueTick = nil
        let batch = queue
        let text = batch.joined(separator: "\n\n")
        let targetM = activeM
        let targetS = activeS
        withAnimation(Motion.spring) { queue = []; pending.append(contentsOf: batch) }
        Task {
            let r = await store.sendClaude(machine: targetM, cwd: session?.cwd ?? "", sid: targetS, prompt: text, mode: mode, model: model)
            if let e = r.error {
                if e.contains("正在跑") {
                    withAnimation(Motion.spring) { pending.removeAll { batch.contains($0) }; queue.insert(contentsOf: batch, at: 0) }
                    ourDone = nil
                    gateHold = Date().addingTimeInterval(5)
                    pump()
                } else {
                    withAnimation(Motion.spring) { pending.removeAll { batch.contains($0) }; queue.insert(contentsOf: batch, at: 0) }
                    sendError = e
                }
            } else if let id = r.id {
                track(id)
            }
        }
    }

    private func stop() {
        guard let id = jobId else { return }
        Task { _ = await store.act(API.claudeStop(id)) }
    }

    private func track(_ id: String) {
        jobId = id
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                guard let j = await store.claudeJob(id), !j.running else { continue }
                await refresh()
                if store.demo { demoReply() }
                withAnimation(Motion.spring) {
                    ourDone = Date()
                    jobId = nil
                    if j.status == "stopped" { sendError = "已停止" }
                    else if j.status != "done" { sendError = j.error.isEmpty ? "这一轮未完成，可重试" : j.error }
                    if !pending.isEmpty, j.status != "done", draftBinding.wrappedValue.isEmpty {
                        draftBinding.wrappedValue = pending.joined(separator: "\n")
                    }
                    pending = []
                }
                await store.loadSessions()
                pump()
                return
            }
        }
    }

    private func refresh() async {
        guard let j = try? await store.backend.get(API.session(activeM, activeS, agent: agent, limit: 80)) else { return }
        let new = j["msgs"].array.map(Msg.init)
        var byId: [String: Int] = [:]
        for (idx, m) in msgs.enumerated() { byId[m.id] = idx }
        for m in new {
            if let idx = byId[m.id] { msgs[idx] = m }
            else { byId[m.id] = msgs.count; msgs.append(m) }
        }
        prunePending()
    }

    private func loadOlder() async {
        loadingOlder = true
        defer { loadingOlder = false }
        guard let j = try? await store.backend.get(API.session(activeM, activeS, agent: agent, limit: 600)) else { return }
        let all = j["msgs"].array.map(Msg.init)
        let have = Set(all.map(\.id))
        msgs = all + msgs.filter { !have.contains($0.id) }
        truncated = j["truncated"].bool
        saveSessionCache(j)
        follow = false
    }

    private func prunePending() {
        guard !pending.isEmpty else { return }
        let said = Set(msgs.suffix(40).filter { $0.role == "user" }.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
        let left = pending.filter { p in
            let cleanP = p.replacingOccurrences(of: #"^@\[[^\]]+\]\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            return !said.contains(p) && !said.contains(cleanP)
        }
        if left.count != pending.count { withAnimation(Motion.spring) { pending = left } }
    }

    private func demoReply() {
        let now = Date().timeIntervalSince1970 * 1000
        for (i, t) in pending.enumerated() {
            msgs.append(Msg(j: JSON(any: ["id": "demo-u\(now)-\(i)", "t": now, "role": "user", "text": t])))
        }
        msgs.append(Msg(j: JSON(any: ["id": "demo-a\(now)", "t": now, "role": "assistant", "progress": false,
                                      "text": "（演示）收到。真实连接下中间的执行命令会自动折成单行静音胶囊，这里只呈现干净的最终结论与内嵌真图。"])))
    }

    private func load() async {
        let m0 = activeM, s0 = activeS
        if msgs.isEmpty { loading = true }
        do {
            let j = try await store.backend.get(API.session(m0, s0, agent: agent, limit: 100))
            guard m0 == activeM && s0 == activeS else { return }
            msgs = j["msgs"].array.map(Msg.init)
            subagents = j["subagents"].array
            truncated = j["truncated"].bool
            saveSessionCache(j)
            error = nil
        } catch {
            if msgs.isEmpty { self.error = error.localizedDescription }
        }
        loading = false
        guard agent == nil, m0 == activeM, s0 == activeS else { return }
        liveTask?.cancel()
        liveTask = Task { await live(machine: m0, sid: s0) }
    }

    private func live(machine m0: String, sid s0: String) async {
        while !Task.isCancelled && m0 == activeM && s0 == activeS {
            do {
                for try await e in store.backend.stream(API.stream(m0, s0)) {
                    guard m0 == activeM && s0 == activeS else { return }
                    if e.event == "msgs" {
                        let incoming = e.data["msgs"].array.map(Msg.init)
                        var byId: [String: Int] = [:]
                        for (idx, m) in msgs.enumerated() { byId[m.id] = idx }
                        for m in incoming {
                            if let idx = byId[m.id] { msgs[idx] = m }
                            else { byId[m.id] = msgs.count; msgs.append(m) }
                        }
                    } else if e.event == "sessions" {
                        await store.loadSessions()
                    }
                }
            } catch {
                if case BackendError.unauthorized = error { return }
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }
}

// MARK: - 气泡与单行折叠轨迹胶囊

struct BubbleView: View {
    var b: Bubble
    var onOpenTrace: ([TraceStep]) -> Void

    var body: some View {
        switch b {
        case .user(let m):
            UserBubbleContent(text: Redact.secretsOnly(m.text))
        case .trace(_, let steps, let isLive):
            TraceCapsuleView(steps: steps, isLive: isLive) {
                onOpenTrace(steps)
            }
        case .assistant(let m):
            VStack(alignment: .leading, spacing: 6) {
                MarkdownText(text: Redact.secretsOnly(m.text))
                if let t = m.at {
                    Text(Fmt.hm(t))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(T.faint)
                }
            }
        }
    }
}

struct AttachmentStripView: View {
    @Binding var images: [ChatAttachment]
    var uploadingCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(uploadingCount > 0 ? "已选 \(images.count) 张 · 正在上传 \(uploadingCount) 张…" : "已附 \(images.count) 张图片（可点相册图标继续追加）")
                    .font(.caption)
                    .foregroundStyle(T.sub)
                Spacer()
                if images.count > 1 {
                    Button("清空") { withAnimation(Motion.spring) { images.removeAll() } }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(T.sub)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(images) { item in
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: item.preview)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 58, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
                            Button {
                                withAnimation(Motion.spring) {
                                    images.removeAll { $0.id == item.id }
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white, .black.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                            .offset(x: 4, y: -4)
                        }
                        .padding(.top, 4).padding(.trailing, 4)
                    }
                    if uploadingCount > 0 {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                            .frame(width: 58, height: 58)
                            .overlay { ProgressView().controlSize(.small) }
                            .padding(.top, 4)
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(T.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct UserBubbleContent: View {
    var text: String

    private var parsed: (imgPaths: [String], body: String) {
        let pattern = #"@\[(/[^\]]+\.(?:png|jpg|jpeg|webp|gif))\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return ([], text)
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return ([], text) }
        let paths = matches.map { ns.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines) }
        let rest = regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (paths, rest)
    }

    var body: some View {
        let p = parsed
        VStack(alignment: .trailing, spacing: 6) {
            if !p.imgPaths.isEmpty {
                AgyCompactImageGrid(paths: p.imgPaths, alignment: .trailing)
            }
            if !p.body.isEmpty {
                HStack {
                    Spacer(minLength: 44)
                    Text(p.body)
                        .font(.body)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color(red: 0.16, green: 0.18, blue: 0.22), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .textSelection(.enabled)
                }
            }
        }
    }
}

struct TraceCapsuleView: View {
    var steps: [TraceStep]
    var isLive: Bool
    var onTap: () -> Void

    private var toolCount: Int {
        steps.reduce(0) { acc, s in if case .tool = s { return acc + 1 }; return acc }
    }
    private var hasError: Bool {
        steps.contains { if case .tool(let t) = $0 { return t.result?.err == true }; return false }
    }
    private var latestSummary: String {
        for s in steps.reversed() {
            switch s {
            case .note(let m):
                let line = m.text.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) ?? ""
                if !line.isEmpty { return line.replacingOccurrences(of: "`", with: "") }
            case .tool(let tc):
                let sum = tc.call.summary.isEmpty ? tc.call.toolName : "\(tc.call.toolName) · \(tc.call.summary)"
                if !sum.isEmpty { return sum }
            }
        }
        return ""
    }

    var body: some View {
        Button(action: onTap) {
            if isLive {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.mini).tint(.blue)
                        Text("正在执行 · 已完成 \(max(1, toolCount > 0 ? toolCount : steps.count)) 步")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                        Spacer()
                        Text("查看过程")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(T.sub)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(T.faint)
                    }
                    if !latestSummary.isEmpty {
                        Text(Redact.secretsOnly(latestSummary))
                            .font(.caption)
                            .foregroundStyle(T.sub)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(T.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.blue.opacity(0.28), lineWidth: 0.7)
                )
            } else {
                HStack(spacing: 7) {
                    Image(systemName: hasError ? "exclamationmark.circle.fill" : "terminal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hasError ? Color.red : T.faint)
                    Text(toolCount > 0 ? "已执行 \(toolCount) 步操作" : "中间思考与准备（\(steps.count) 条）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(T.sub)
                    if !latestSummary.isEmpty {
                        Text("· " + Redact.secretsOnly(latestSummary))
                            .font(.caption)
                            .foregroundStyle(T.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(T.faint)
                }
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Color.white.opacity(0.035), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trace-capsule")
    }
}

struct TraceDetailSheet: View {
    var steps: [TraceStep]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(steps) { s in
                        switch s {
                        case .note(let m):
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(Color.blue.opacity(0.65)).frame(width: 6, height: 6).padding(.top, 6)
                                Text(Redact.secretsOnly(m.text))
                                    .font(.footnote)
                                    .foregroundStyle(T.sub)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 4)
                        case .tool(let tc):
                            Card(padding: 0) {
                                ToolCallView(c: tc)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle("本轮执行明细")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }
}

struct ToolCallView: View {
    var c: ToolCall
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(c.call.toolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(T.ink)
                    Text(Redact.secretsOnly(c.call.summary))
                        .font(.caption.monospaced())
                        .foregroundStyle(T.sub)
                        .lineLimit(open ? 4 : 1)
                    Spacer(minLength: 4)
                    if c.result?.err == true {
                        Text("报错").font(.caption2.weight(.bold)).foregroundStyle(.red)
                    }
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(T.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                if !c.call.input.isEmpty { codeBox(c.call.input, label: "参数") }
                if let r = c.result, !r.result.isEmpty { codeBox(r.result, label: r.err ? "报错" : "输出", bad: r.err) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func codeBox(_ s: String, label: String, bad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(bad ? .red : T.faint)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(Redact.secretsOnly(String(s.prefix(4000))))
                    .font(.caption2.monospaced())
                    .foregroundStyle(T.ink)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxHeight: 220)
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

// MARK: - Markdown 正文（支持 brain 本地真图直出、代码一键复制、file:// 路径胶囊清洗）

struct MarkdownText: View {
    var text: String
    @State private var copiedIdx: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { idx, b in
                switch b {
                case .heading(let t):
                    inline(t).font(.headline).foregroundStyle(T.ink).padding(.top, 4)
                case .bullet(let t, let n):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(n ?? "•").font(.body.monospacedDigit()).foregroundStyle(T.sub)
                        inline(t).font(.body).lineSpacing(3.5)
                    }
                case .code(let t):
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("代码 / 命令").font(.caption2.weight(.medium)).foregroundStyle(T.faint)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = t
                                copiedIdx = idx
                            } label: {
                                Text(copiedIdx == idx ? "已复制" : "复制")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(copiedIdx == idx ? .blue : T.sub)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 4)
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(t).font(.caption.monospaced()).padding(.horizontal, 10).padding(.bottom, 10)
                        }
                    }
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                case .image(let p):
                    AgyCompactImageGrid(paths: [p], alignment: .leading)
                case .rule:
                    Rectangle().fill(T.line.opacity(0.5)).frame(height: 0.5).padding(.vertical, 4)
                case .para(let t):
                    inline(t).font(.body).lineSpacing(4)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    enum Block { case heading(String), bullet(String, String?), code(String), image(String), rule, para(String) }

    /// 提取 Markdown 图片路径：支持 /paint/f/、/api/、file:// 及本机 ~/.gemini/antigravity/brain/ 与本地项目目录图片
    private static func extractImgPath(_ line: String) -> String? {
        guard let bang = line.range(of: "![") else { return nil }
        guard let lb = line.range(of: "](", range: bang.upperBound..<line.endIndex),
              let rb = line.range(of: ")", range: lb.upperBound..<line.endIndex) else { return nil }
        let raw = String(line[lb.upperBound..<rb.lowerBound]).trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("/paint/f/") || raw.hasPrefix("/api/") || raw.hasPrefix("/sv/") { return raw }
        let lower = raw.lowercased()
        let isImg = lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".webp") || lower.hasSuffix(".gif")
        if isImg && (raw.hasPrefix("/") || raw.hasPrefix("file://")) {
            return AuthImageCard.normalizePath(raw)
        }
        return nil
    }

    /// 把电脑端专用的 `[文件名](file:///...)` 链接转为干净的加粗文件名，防止 iOS 点不动或显示乱码链接
    private static func sanitizeFileLinks(_ s: String) -> String {
        s.replacingOccurrences(
            of: #"\[([^\]]+)\]\((?:file://|conversation://)[^)]+\)"#,
            with: "`$1`",
            options: .regularExpression
        )
    }

    private var blocks: [Block] {
        var out: [Block] = []
        var code: [String]?
        var para: [String] = []
        func flush() {
            if !para.isEmpty {
                out.append(.para(para.joined(separator: "\n")))
                para = []
            }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil }
                else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if line == "---" || line == "***" { flush(); out.append(.rule); continue }
            if let imgP = Self.extractImgPath(line) {
                flush(); out.append(.image(imgP)); continue
            }
            let cleaned = Self.sanitizeFileLinks(line)
            if cleaned.hasPrefix("#") {
                flush()
                out.append(.heading(cleaned.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if cleaned.hasPrefix("- ") || cleaned.hasPrefix("* ") {
                flush()
                out.append(.bullet(String(cleaned.dropFirst(2)), nil))
                continue
            }
            if let r = cleaned.range(of: #"^\d+[.、)]\s*"#, options: .regularExpression) {
                flush()
                out.append(.bullet(String(cleaned[r.upperBound...]), String(cleaned[..<r.upperBound]).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if cleaned.hasPrefix("|") && cleaned.contains("---") { continue }
            para.append(cleaned.hasPrefix("|") ? cleaned.replacingOccurrences(of: "|", with: "  ").trimmingCharacters(in: .whitespaces) : cleaned)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        if out.count > 400 { out = Array(out.prefix(400)) }
        return out
    }

    /// 兼容中文引号 `这个**「…」**的` 的内联 Markdown 渲染，彻底根治苹果原生解析器裸露 `**` 星号的问题
    private func inline(_ s: String) -> Text {
        let parts = s.components(separatedBy: "**")
        guard parts.count >= 3 else {
            if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                return Text(a)
            }
            return Text(s)
        }
        var result = Text("")
        for (idx, chunk) in parts.enumerated() {
            if chunk.isEmpty { continue }
            if idx % 2 == 1 {
                result = result + renderCodeSpans(chunk, bold: true)
            } else {
                result = result + renderCodeSpans(chunk, bold: false)
            }
        }
        return result
    }

    private func renderCodeSpans(_ s: String, bold: Bool) -> Text {
        let segs = s.components(separatedBy: "`")
        var out = Text("")
        for (i, seg) in segs.enumerated() {
            if seg.isEmpty { continue }
            if i % 2 == 1 {
                let t = Text(seg).font(.system(.subheadline, design: .monospaced).weight(.semibold)).foregroundColor(.primary)
                out = out + t
            } else {
                let t = bold ? Text(seg).bold() : Text(seg)
                out = out + t
            }
        }
        return out
    }
}

// MARK: - 兼容保留：表单弹窗与一键新对话（零多步确认，发出即进对话流）

struct ClaudeComposeView: View {
    @Environment(Store.self) private var store
    var resume: ClaudeSession?
    var finish: (Bool) -> Void

    var body: some View {
        NavigationStack {
            NewChatView(onExternalCreated: { finish(true) })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { finish(false) }
                    }
                }
        }
    }
}

struct NewChatView: View {
    @Environment(Store.self) private var store
    var initialCwd: String = ""
    var initialPrompt: String = ""
    var onExternalCreated: (() -> Void)? = nil

    @State private var machine = "studio"
    @State private var cwd = ""
    @AppStorage("chat.mode") private var mode = "edit"
    @AppStorage("chat.model") private var model = "gemini-4-carbon-medium"
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?
    @State private var started: (sid: String, job: String, text: String)?
    @State private var sentText: String?
    @State private var extra: [String] = []
    @State private var attachedImages: [ChatAttachment] = []
    @State private var uploadingCount = 0
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var voice = VoiceInputController()
    @FocusState private var typing: Bool

    var body: some View {
        if let st = started {
            SessionDetail(
                machine: machine == "mini" ? "m4" : machine,
                sid: st.sid,
                agent: nil,
                agentTitle: nil,
                firstText: st.text,
                firstJob: st.job,
                firstQueue: extra
            )
        } else {
            starter
        }
    }

    private var machines: [String] {
        let m = Set(store.claudeProjects.map(\.machine))
        let list = ["studio", "mini"].filter { m.contains($0) || m.contains($0 == "mini" ? "m4" : $0) }
        return list.isEmpty ? ["studio"] : list
    }

    private var projects: [ClaudeProject] {
        store.claudeProjects.filter { $0.machine == machine || ($0.machine == "m4" && machine == "mini") || ($0.machine == "mini" && machine == "m4") }
            .sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
    }

    private var starter: some View {
        let canSend = !cwd.isEmpty && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachedImages.isEmpty) && uploadingCount == 0 && !voice.recording
        return VStack(spacing: 0) {
            if let sentText {
                ScrollView {
                    VStack(alignment: .trailing, spacing: 12) {
                        UserBubbleContent(text: sentText)
                        HStack(spacing: 8) {
                            ProgressView().tint(.blue)
                            Text("已在 \(Machine.short(machine)) 启动新任务…").font(.subheadline).foregroundStyle(T.sub)
                            Spacer()
                        }
                        ForEach(Array(extra.enumerated()), id: \.offset) { _, t in
                            UserBubbleContent(text: t).opacity(0.6)
                        }
                    }
                    .padding(16)
                }
            } else {
                Spacer()
                VStack(spacing: 12) {
                    Text("直接交代新任务")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(T.ink)
                    Text("与电脑端反重力 1:1 实时同步 · 选好项目直接说")
                        .font(.subheadline)
                        .foregroundStyle(T.sub)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 8) {
                        if machines.count > 1 {
                            Menu {
                                Picker("机器", selection: $machine) {
                                    ForEach(machines, id: \.self) { Text(Machine.short($0)).tag($0) }
                                }
                            } label: { targetChip(symbol: "desktopcomputer", text: Machine.short(machine)) }
                        }
                        Menu {
                            Picker("项目", selection: $cwd) {
                                Text("Projects 根目录").tag("")
                                ForEach(projects) { p in Text(p.name).tag(p.cwd) }
                            }
                        } label: {
                            targetChip(symbol: "folder.fill", text: projects.first { $0.cwd == cwd }?.name ?? (cwd.isEmpty ? "Projects 根目录" : "选项目"))
                        }
                        .accessibilityIdentifier("chat-project")
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, K.side)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 7) {
                if let err = error ?? voice.errorText {
                    Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 12)
                }
                if !attachedImages.isEmpty || uploadingCount > 0 {
                    AttachmentStripView(images: $attachedImages, uploadingCount: uploadingCount)
                }
                ChatOptions(mode: $mode, model: $model) {
                    draft = draft.isEmpty ? "画一张：" : (draft + "\n画一张：")
                    typing = true
                }
                .padding(.horizontal, 2)

                if voice.recording {
                    HStack(spacing: 10) {
                        Circle().fill(Color.red).frame(width: 9, height: 9)
                        Text("正在听你说 · \(voice.seconds)s").font(.subheadline.weight(.semibold).monospacedDigit())
                        Spacer()
                        Button("取消") { voice.cancel() }.font(.subheadline).foregroundStyle(T.sub)
                        Button {
                            voice.stopAndTranscribe(store: store) { txt in
                                draft = draft.isEmpty ? txt : (draft + " " + txt)
                            }
                        } label: {
                            Text("说完了").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 14).padding(.vertical, 7).background(Color.blue, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular, in: Capsule())
                } else {
                    HStack(alignment: .bottom, spacing: 6) {
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .images) {
                            Group {
                                if uploadingCount > 0 { ProgressView().controlSize(.small) }
                                else {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(!attachedImages.isEmpty ? Color.blue : T.sub)
                                }
                            }
                            .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                        .disabled(uploadingCount > 0)

                        TextField(voice.transcribing ? "正在转写语音…" : "要做什么？支持直接发图或语音", text: $draft, axis: .vertical)
                            .lineLimit(1...6)
                            .focused($typing)
                            .padding(.vertical, 8)
                            .accessibilityIdentifier("chat-input")

                        Button {
                            typing = false
                            voice.toggle(store: store) { txt in
                                draft = draft.isEmpty ? txt : (draft + " " + txt)
                            }
                        } label: {
                            Group {
                                if voice.transcribing { ProgressView().controlSize(.small) }
                                else { Image(systemName: "mic.fill").font(.system(size: 16, weight: .medium)).foregroundStyle(T.sub) }
                            }
                            .frame(width: 34, height: 36)
                        }
                        .buttonStyle(.plain)

                        Button(action: send) {
                            Image(systemName: "arrow.up")
                                .font(.body.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(canSend ? Color.blue : Color.gray.opacity(0.32), in: Circle())
                        }
                        .buttonStyle(.press)
                        .disabled(!canSend)
                        .accessibilityIdentifier("chat-send")
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 6)
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle("新任务")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                pickerItems = []
                uploadingCount += items.count
                for item in items {
                    defer { uploadingCount = max(0, uploadingCount - 1) }
                    if let data = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: data),
                       let res = try? await store.uploadChatImage(ui) {
                        withAnimation(Motion.spring) {
                            attachedImages.append(ChatAttachment(serverPath: res.serverPath, preview: ui))
                        }
                    }
                }
            }
        }
        .task {
            if !initialCwd.isEmpty { cwd = initialCwd }
            if !initialPrompt.isEmpty && draft.isEmpty { draft = initialPrompt }
            if store.claudeProjects.isEmpty { await store.loadClaude() }
            if cwd.isEmpty { cwd = projects.first?.cwd ?? "" }
            if initialPrompt.isEmpty { typing = true }
        }
        .onChange(of: machine) { _, _ in
            if initialCwd.isEmpty { cwd = projects.first?.cwd ?? "" }
        }
    }

    private func targetChip(symbol: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.blue)
            Text(text).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(T.faint)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(T.ink)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(T.card, in: Capsule())
    }

    private func send() {
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !attachedImages.isEmpty {
            let tags = attachedImages.map { "@[\($0.serverPath)]" }.joined(separator: " ")
            let defaultNote = attachedImages.count == 1 ? "请看这张图" : "请看这 \(attachedImages.count) 张图"
            text = text.isEmpty ? "\(tags)\n\(defaultNote)" : "\(tags)\n\(text)"
            attachedImages = []
        }
        guard !text.isEmpty, !cwd.isEmpty else { return }
        draft = ""
        if sending { withAnimation(Motion.spring) { extra.append(text) }; return }
        sending = true
        error = nil
        withAnimation(Motion.spring) { sentText = text }
        Task {
            let r = await store.sendClaude(machine: machine, cwd: cwd, sid: nil, prompt: text, mode: mode, model: model)
            guard let id = r.id, r.error == nil else { fail(text, r.error ?? "启动失败"); return }
            if let cb = onExternalCreated {
                cb()
                return
            }
            for _ in 0..<40 {
                if let j = await store.claudeJob(id) {
                    if !j.sid.isEmpty {
                        await store.loadSessions()
                        withAnimation(Motion.spring) { started = (j.sid, id, text) }
                        return
                    }
                    if !j.running { fail(text, j.error.isEmpty ? "启动失败" : j.error); return }
                }
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
            fail(text, "等待会话建立超时，可在工作台列表查看")
        }
    }

    private func fail(_ text: String, _ e: String) {
        sending = false
        error = e
        withAnimation(Motion.spring) { sentText = nil }
        if draft.isEmpty { draft = ([text] + extra).joined(separator: "\n\n") }
        extra = []
    }
}

// MARK: - 输入栏上方快捷胶囊（权限 + 模型 + 画图）

struct ChatOptions: View {
    @Binding var mode: String
    @Binding var model: String
    var onPaint: (() -> Void)? = nil

    static let modes: [(String, String, String)] = [
        ("edit", "边看边改", "pencil"),
        ("read", "只看不改", "eye"),
        ("plan", "先出方案", "list.bullet.clipboard"),
    ]
    static let models: [(String, String)] = [
        ("gemini-4-carbon-medium", "Carbon"),
        ("gemini-4-carbon-high", "Carbon High"),
        ("gemini-4-neon-high", "Neon High"),
        ("gemini-3.8-flash-medium", "Flash"),
    ]
    static let legacyMap: [String: String] = [
        "opus": "gemini-4-carbon-high",
        "sonnet": "gemini-4-carbon-medium",
        "haiku": "gemini-3.8-flash-medium",
    ]

    private var currentLabel: String {
        let resolved = Self.legacyMap[model] ?? model
        return Self.models.first { $0.0 == resolved }?.1 ?? "Carbon"
    }

    var body: some View {
        HStack(spacing: 7) {
            Menu {
                Picker("权限", selection: $mode) {
                    ForEach(Self.modes, id: \.0) { m in Label(m.1, systemImage: m.2).tag(m.0) }
                }
            } label: {
                chip(
                    Self.modes.first { $0.0 == mode }?.2 ?? "pencil",
                    Self.modes.first { $0.0 == mode }?.1 ?? "边看边改",
                    tint: mode == "edit" ? .blue : T.ink
                )
            }
            .accessibilityIdentifier("chat-mode")

            Menu {
                Picker("模型", selection: $model) {
                    ForEach(Self.models, id: \.0) { m in Text(m.1).tag(m.0) }
                }
            } label: {
                chip("cpu", currentLabel, tint: T.ink)
            }
            .accessibilityIdentifier("chat-model")

            if let onPaint {
                Button(action: onPaint) {
                    HStack(spacing: 4) {
                        Image(systemName: "paintbrush.pointed")
                        Text("画图")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(T.ink)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat-paint")
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            if let mapped = Self.legacyMap[model] { model = mapped }
            else if !Self.models.contains(where: { $0.0 == model }) { model = "gemini-4-carbon-medium" }
        }
    }

    private func chip(_ symbol: String, _ text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(text).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(T.faint)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(tint)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}
