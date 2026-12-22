import UserNotifications
import SwiftUI

/// 标签栏右边那颗搜索：员工、工单、能力、项目、会话、排班一起搜
struct SearchView: View {
    @Environment(Store.self) private var store
    @Binding var query: String

    private let suggestions = ["网关", "测试", "备份", "索引", "构建", "日志"]

    var body: some View {
        let hits = store.search(query)
        let groups = Dictionary(grouping: hits, by: \.kind)
        let order: [Store.Hit.Kind] = [.unit, .project, .capability, .ticket, .session, .schedule]
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("常搜的") {
                    FlowRow(spacing: 8) {
                        ForEach(suggestions, id: \.self) { s in
                            Button(s) { query = s }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    Text("能搜 \(store.units.count) 个员工、\(store.projects.count) 个项目、\(store.capabilities.count) 个能力、\(store.tickets.count) 张工单和 \(store.sessions.count) 个会话")
                        .font(.footnote).foregroundStyle(T.sub)
                }
            } else if hits.isEmpty {
                Section { Text("没搜到「\(query)」").foregroundStyle(T.sub) }
            } else {
                ForEach(order.filter { groups[$0] != nil }, id: \.self) { k in
                    Section("\(k.rawValue) \(groups[k]!.count)") {
                        ForEach(Array(groups[k]!.enumerated()), id: \.element.id) { i, h in
                            row(h).rise(i)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.horizontal, K.side, for: .scrollContent)
        .navigationTitle("搜索")
        .searchable(text: $query, placement: .automatic, prompt: "员工、工单、项目、会话")
        .navigationDestination(for: SessionRoute.self) { SessionDestination(route: $0) }
        .navigationDestination(for: TownRoute.self) { TownDestination(route: $0) }
    }

    @ViewBuilder private func row(_ h: Store.Hit) -> some View {
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(h.title).foregroundStyle(T.ink).lineLimit(1)
            Text(h.detail).font(.subheadline).foregroundStyle(T.sub).lineLimit(1)
        }
        switch h.kind {
        case .session:
            let p = h.key.split(separator: "\u{1}").map(String.init)
            NavigationLink(value: SessionRoute.session(p.first ?? "", p.last ?? "")) { label }
        default:
            Button {
                switch h.kind {
                case .unit, .schedule: present(.unit(h.key))
                case .ticket: present(.ticket(h.key))
                case .capability: present(.capability(h.key))
                case .project: present(.project(h.key))
                case .session: break
                }
            } label: { label.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
            .buttonStyle(.plain)
        }
    }
}

/// 截图脚本：AT_SHOT=ideas / caps / proj / plan / infra:nas / issue / crew / ticket / cap / projd / compose
enum ShotScript {
    @MainActor static func run() {
        if ProcessInfo.processInfo.environment["AT_NOTIFY_SAMPLE"] == "1" {
            Task { @MainActor in
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if let i = Store.shotStore?.problems.first(where: \.bad) {
                    Notifier.post(title: i.name + " 满了", body: i.detail + " · 长按可以直接派人处理", id: "sample:" + i.id,
                                  category: Notifier.issueCategory, info: ["attention": "issue:" + i.id])
                }
            }
        }
        guard let shot = ProcessInfo.processInfo.environment["AT_SHOT"] else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            let s = Store.shotStore
            let nav = NavigationPush.shared, r = Router.shared
            let parts = shot.split(separator: ":").map(String.init)
            switch parts[0] {
            case "ideas": nav.push(.ideas)
            case "caps": nav.push(.capabilities)
            case "proj": nav.push(.projects)
            case "plan": nav.push(.plan)
            case "infra": nav.push(.infra(parts.count > 1 ? parts[1] : "studio"))
            case "issue": if let i = s?.problems.first(where: \.bad) ?? s?.problems.first { r.sheet = .town(.issue(i.id)) }
            case "crew":
                nav.push(.infra("studio"))
                try? await Task.sleep(nanoseconds: 900_000_000)
                if let u = s?.units.first(where: { $0.machine == "studio" && $0.state == "on" && !$0.desc.isEmpty }) ?? s?.units.first { r.sheet = .town(.unit(u.id)) }
            case "ticket":
                nav.push(.ideas)
                try? await Task.sleep(nanoseconds: 900_000_000)
                if let t = s?.tickets.first { r.sheet = .town(.ticket(t.id)) }
            case "cap":
                nav.push(.capabilities)
                try? await Task.sleep(nanoseconds: 900_000_000)
                if let c = s?.capabilities.first(where: { ($0.runs7d ?? 0) > 0 }) { r.sheet = .town(.capability(c.id)) }
            case "projd":
                nav.push(.projects)
                try? await Task.sleep(nanoseconds: 900_000_000)
                if let p = s?.projects.max(by: { $0.units < $1.units }) { r.sheet = .town(.project(p.id)) }
            case "compose":
                if let i = s?.problems.first(where: \.bad), let k = s?.researchKind {
                    let d = s!.dispatchDraft(for: i)
                    r.sheet = .compose(k.id, d.title, d.prompt)
                }
            case "island":
                // 若已通过 AT_OPEN_ISLAND_SHEET 打开抽屉则不重复推栈，由抽屉内部按 island:<submode> 切预览档位
                if ProcessInfo.processInfo.environment["AT_OPEN_ISLAND_SHEET"] != "1" {
                    r.tab = .town
                    r.sheet = .town(.islandHub)
                }
            case "notify_tap":
                // 模拟从系统后台非主线程收到用户点击顶部状态栏横幅通知跳入真实会话详情页
                let targetSid = AgyWebController.shared.conversations.first?.id ?? ""
                guard !targetSid.isEmpty, let url = URL(string: "aitown://agy/c/\(targetSid)") else { break }
                DispatchQueue.global(qos: .userInitiated).async {
                    DispatchQueue.main.async {
                        Router.shared.enqueueDeepLink(url)
                    }
                }
            default: break
            }
        }
    }
}
