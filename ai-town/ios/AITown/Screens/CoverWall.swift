import SwiftUI
import UIKit

// MARK: 封面墙（11-23 晚 老板：「自动根据内容出一大堆，10 张、20 张，不同模板、不同风格，还有不套模板自由发挥的」「封面也要能打标注、修改」）
// 打开就出：旧封面工厂的模板 + 我们的模板 + 存过的模板 + AI 自由设计；点一张全屏看，左右滑；能定稿、标注修改、存为模板

extension SV {
    static func coverBatch(_ task: String) -> String { "/api/sv/cover/batch/\(task)" }
    static let coverBatchStart = "/api/sv/cover/batch"
    static let coverRevise = "/api/sv/cover/revise"
    static let coverUseBatch = "/api/sv/cover/usebatch"
    static let coverSaveTpl = "/api/sv/cover/savetpl"
}

struct SVCoverItem: Identifiable, Hashable {
    var id: String
    var kind: String
    var label: String
    var title: String
    var img: String
    var state: String
    var error: String
    var parent: String
    var version: Int
    var why: String
    var saved: Bool
    var notes: [String]
    init(_ j: JSON) {
        id = j["id"].str; kind = j["kind"].str; label = j["label"].str; title = j["title"].str; img = j["img"].str
        state = j["state"].str; error = j["error"].str; parent = j["parent"].str; version = max(1, j["version"].int)
        why = j["why"].str; saved = j["saved"].bool; notes = j["notes"].array.map { $0["text"].str }
    }
    var running: Bool { state == "run" }
    var kindName: String {
        switch kind { case "free": return label.hasPrefix("存的模板") ? "存的模板" : "自由发挥"; case "factory": return "封面工厂"; default: return "我们的模板" }
    }
    var shortLabel: String { label.replacingOccurrences(of: "自由发挥 · ", with: "").replacingOccurrences(of: "存的模板 · ", with: "") }
}

struct SVCoverBatch: Hashable {
    var id: String
    var state: String
    var note: String
    var error: String
    var items: [SVCoverItem]
    init(_ j: JSON) {
        id = j["id"].str; state = j["state"].str; note = j["note"].str; error = j["error"].str
        items = j["items"].array.map(SVCoverItem.init)
    }
    var running: Bool { state == "run" || items.contains(where: \.running) }
}

struct CoverSheet: View {
    var item: SVItem
    var version: SVVersion
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var batch: SVCoverBatch?
    @State private var loaded = false
    @State private var used = ""
    @State private var open: SVCoverItem?
    @State private var manual = false
    @State private var asking = false
    @State private var hint = ""
    private var studio: Studio { .shared }
    private let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    status
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(Array((batch?.items ?? []).enumerated()), id: \.element.id) { i, c in
                            cell(c).rise(i % 12, base: 0.02)
                        }
                    }
                    Button { manual = true } label: { Label("自己调（选版式、底图、改字）", systemImage: "slider.horizontal.3").font(.subheadline) }
                        .padding(.top, 6)
                }
                .padding(.horizontal, 14).padding(.bottom, 40)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("封面 · 第 \(item.no) 期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { asking = true } label: { Image(systemName: "sparkles") }
                        .disabled(batch?.state == "run")
                        .accessibilityLabel("再出一批")
                }
            }
            .alert("再出一批", isPresented: $asking) {
                TextField("想要什么感觉（可以不填）", text: $hint)
                Button("出") { Task { await start() } }
                Button("取消", role: .cancel) {}
            } message: { Text("AI 按这期内容再出 20 张左右，可以写一句想要的方向，比如「更像电影海报」") }
            .overlay(alignment: .bottom) { if let t = studio.toast { SVToast(text: t).padding(.bottom, 20) } }
        }
        .presentationDetents([.large])
        .fullScreenCover(item: $open) { c in
            CoverViewer(item: item, version: version, batch: batch ?? SVCoverBatch(JSON.null), start: c, used: $used) { await reload() }
                .environment(store)
        }
        .sheet(isPresented: $manual) { CoverManual(item: item, version: version).environment(store) }
        .task { await first() }
        .task(id: batch?.running == true) {
            while batch?.running == true && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await reload()
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let b = batch {
            let done = b.items.filter { $0.state == "done" }.count
            HStack(spacing: 10) {
                if b.running { ProgressView() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.running ? (b.note.isEmpty ? "出图中" : b.note) + "，已出 \(done) 张" : "出了 \(done) 张，点一张看大图").font(.subheadline.weight(.semibold))
                    Text(b.running ? "旧封面工厂的模板先出，AI 自由设计的几张要几分钟，出一张显示一张" : "点开能定稿、在图上标注让我改、存成模板；右上角 ✨ 再出一批")
                        .font(.caption).foregroundStyle(T.sub)
                }
            }
            if b.state == "error" { Text("这批没出完：\(b.error)").font(.caption).foregroundStyle(.red) }
        } else if loaded {
            HStack(spacing: 10) { ProgressView(); Text("开始按这期内容出封面…").font(.subheadline) }
        }
    }

    private func cell(_ c: SVCoverItem) -> some View {
        Button { if c.state == "done" { open = c } } label: {
            VStack(alignment: .leading, spacing: 4) {
                Color.clear
                    .aspectRatio(9 / 16, contentMode: .fit)
                    .overlay {
                        if c.state == "done" { SVImage(path: SV.file(c.img)) }
                        else if c.running { VStack(spacing: 6) { ProgressView(); Text(c.version > 1 ? "按标注改" : (c.kind == "free" ? "AI 在设计" : "出图中")).font(.caption2).foregroundStyle(T.sub) } }
                        else { Image(systemName: "exclamationmark.triangle").foregroundStyle(T.sub) }
                    }
                    .background(Color(.tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 3) {
                            if c.version > 1 { tag("第\(c.version)版", .orange) }
                            if used == c.img && !c.img.isEmpty { tag("定稿", .blue) }
                        }.padding(5)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(used == c.img && !c.img.isEmpty ? Color.blue : .clear, lineWidth: 3))
                Text(c.kindName).font(.system(size: 10, weight: .semibold)).foregroundStyle(c.kind == "free" ? .purple : T.sub)
                Text(c.shortLabel).font(.system(size: 10)).foregroundStyle(T.sub).lineLimit(1)
            }
        }
        .buttonStyle(.press)
    }

    private func tag(_ s: String, _ c: Color) -> some View {
        Text(s).font(.system(size: 9, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2).background(c, in: Capsule())
    }

    private func first() async {
        await reload()
        loaded = true
        let u = try? await store.backend.get(SV.coverTopic(item.id))
        used = u?["cover"]["9:16"].str ?? ""
        if batch == nil { await start() }   // 没出过：打开就出
    }

    private func reload() async {
        guard let j = try? await store.backend.get(SV.coverBatch(version.task)), j["batch"]["id"].exists else { return }
        let n = SVCoverBatch(j["batch"])
        if n != batch { withAnimation(Motion.spring) { batch = n } }
    }

    private func start() async {
        do {
            let j = try await store.backend.post(SV.coverBatchStart, ["task": version.task, "hint": hint])
            hint = ""
            withAnimation(Motion.spring) { batch = SVCoverBatch(j["batch"]) }
        } catch { studio.say(error.localizedDescription) }
    }
}

// MARK: 全屏看一张：左右滑换，能定稿、标注修改、存为模板

struct CoverViewer: View {
    var item: SVItem
    var version: SVVersion
    var batch: SVCoverBatch
    var start: SVCoverItem
    @Binding var used: String
    var refresh: () async -> Void
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var sel = ""
    @State private var marking = false
    @State private var pins: [Pin] = []
    @State private var editing: Int?
    @State private var busy: String?
    @FocusState private var typing: Bool
    private var studio: Studio { .shared }

    struct Pin: Identifiable, Hashable { var id = UUID(); var x: Double; var y: Double; var text = "" }

    private var done: [SVCoverItem] { batch.items.filter { $0.state == "done" } }
    private var cur: SVCoverItem? { done.first { $0.id == sel } ?? done.first }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                topBar
                TabView(selection: $sel) {
                    ForEach(done) { c in page(c).tag(c.id) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .scrollDisabled(marking)   // 标注时别误滑走（只关滑动，点图还要能落点）
                bottom
            }
            if let busy {
                HStack(spacing: 8) { ProgressView().tint(.white); Text(busy) }.font(.subheadline).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(.black.opacity(0.8), in: Capsule())
            }
            if let t = studio.toast { VStack { Spacer(); SVToast(text: t).padding(.bottom, 120) } }
        }
        .preferredColorScheme(.dark)
        .onAppear { sel = start.id }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 36, height: 36) }
                .buttonStyle(.bordered).buttonBorderShape(.circle)
            Spacer()
            if let c = cur, let i = done.firstIndex(of: c) {
                VStack(spacing: 1) {
                    Text(c.kindName + (c.version > 1 ? " · 第\(c.version)版" : "")).font(.caption.weight(.semibold))
                    Text("\(i + 1) / \(done.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16)
        .foregroundStyle(.white)
    }

    private func page(_ c: SVCoverItem) -> some View {
        GeometryReader { g in
            let h = min(g.size.height, g.size.width * 16 / 9), w = h * 9 / 16
            ZStack {
                SVImage(path: SV.file(c.img), width: 1080)
                    .frame(width: w, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        if marking && c.id == cur?.id {
                            ZStack(alignment: .topLeading) {
                                Color.white.opacity(0.001)
                                    .contentShape(Rectangle())
                                    .onTapGesture(coordinateSpace: .local) { p in
                                        pins.append(Pin(x: p.x / w, y: p.y / h)); editing = pins.count - 1; typing = true
                                    }
                                ForEach(Array(pins.enumerated()), id: \.element.id) { i, p in
                                    Text("\(i + 1)").font(.caption.weight(.heavy)).foregroundStyle(.white)
                                        .frame(width: 28, height: 28).background(Circle().fill(.red)).overlay(Circle().stroke(.white, lineWidth: 2))
                                        .position(x: p.x * w, y: p.y * h)
                                        .onTapGesture { editing = i; typing = true }
                                }
                            }
                            .frame(width: w, height: h)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(used == c.img ? Color.blue : .white.opacity(0.15), lineWidth: used == c.img ? 3 : 0.5))
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var bottom: some View {
        if marking {
            VStack(alignment: .leading, spacing: 8) {
                if pins.isEmpty {
                    Text("在图上点要改的地方，每点一处写一句要怎么改").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                }
                ForEach($pins) { $p in   // 按 id 绑定：提交后清空也不会越界闪退（11-23 模拟器实测过）
                    HStack(spacing: 8) {
                        Text("\((pins.firstIndex { $0.id == p.id } ?? 0) + 1)").font(.caption.weight(.heavy)).foregroundStyle(.white).frame(width: 22, height: 22).background(Circle().fill(.red))
                        TextField("这里要怎么改，比如：字再大一点、换成产品图", text: $p.text)
                            .focused($typing).textFieldStyle(.roundedBorder)
                        Button { let id = p.id; pins.removeAll { $0.id == id } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                    }
                }
                HStack {
                    Button("取消") { withAnimation { marking = false; pins = [] } }.buttonStyle(.bordered)
                    Spacer()
                    Button { Task { await revise() } } label: { Label("按标注改", systemImage: "wand.and.stars").fontWeight(.semibold) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!pins.contains { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } || busy != nil)
                }
            }
            .padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 12).padding(.bottom, 8)
        } else if let c = cur {
            VStack(spacing: 10) {
                if !c.why.isEmpty || !c.notes.isEmpty {
                    Text(c.notes.isEmpty ? c.why : "按你的标注改：" + c.notes.joined(separator: "；") + (c.why.isEmpty ? "" : "。" + c.why))
                        .font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 10) {
                    Button { Task { await use(c) } } label: {
                        Label(used == c.img ? "定稿用这张 ✓" : "定稿用这张", systemImage: "checkmark.seal").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("cv-use")
                    Button { withAnimation { marking = true; pins = [] } } label: { Label("标注修改", systemImage: "pencil.tip.crop.circle").padding(.vertical, 6) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("cv-mark")
                    Menu {
                        Button { Task { await saveTpl(c) } } label: { Label(c.saved ? "已存为模板" : "存为模板（以后的期也用它）", systemImage: "square.stack.3d.up") }.disabled(c.saved || c.kind == "ours")
                        Button { Task { await saveToPhotos(c) } } label: { Label("存到相册", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "ellipsis").frame(width: 36, height: 36) }
                    .buttonStyle(.bordered).buttonBorderShape(.circle)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .foregroundStyle(.white)
        }
    }

    private func use(_ c: SVCoverItem) async {
        busy = "定稿：顺便出小红书 3:4 那张"
        defer { busy = nil }
        do {
            _ = try await store.backend.post(SV.coverUseBatch, ["id": item.id, "task": version.task, "bid": batch.id, "item": c.id])
            withAnimation(Motion.spring) { used = c.img }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            studio.say("定好了，定稿时和视频一起存进相册")
            await refresh()
        } catch { studio.say(error.localizedDescription) }
    }

    private func revise() async {
        guard let c = cur else { return }
        let notes = pins.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map { ["x": $0.x, "y": $0.y, "text": $0.text] as [String: Any] }
        busy = "交给 AI 改"
        defer { busy = nil }
        do {
            _ = try await store.backend.post(SV.coverRevise, ["task": version.task, "bid": batch.id, "item": c.id, "notes": notes])
            typing = false
            marking = false
            studio.say("在改了，改好的一版会出现在这张后面")
            await refresh()
            dismiss()
        } catch { studio.say(error.localizedDescription) }
    }

    private func saveTpl(_ c: SVCoverItem) async {
        do {
            let r = try await store.backend.post(SV.coverSaveTpl, ["task": version.task, "bid": batch.id, "item": c.id])
            studio.say(r["kind"].str == "free" ? "在存成模板，以后出封面会用上它" : "记下了，以后优先用这个模板")
            await refresh()
        } catch { studio.say(error.localizedDescription) }
    }

    private func saveToPhotos(_ c: SVCoverItem) async {
        busy = "存到相册"
        defer { busy = nil }
        do { try await studio.saveImages([c.img], store.backend); studio.say("存到相册了") }
        catch { studio.say(error.localizedDescription) }
    }
}
