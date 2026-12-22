import PhotosUI
import SwiftUI
import UIKit

// MARK: 做封面：按内容自动出 3 张，或者自己挑版式、底图、改字；出抖音竖版和小红书 3:4 两张（11-23 老板要的）
// 底图 = 这期工程里的素材图（官方图、产品图，干净没字）+ 成片画面（第一张是片头，配「不加字」就是片头当封面）
// 版式 = 封面模板库：内置几套 + 解析别人封面拆来的 + 截图拆的

struct CoverManual: View {   // 11-23 晚：手动调（选版式、底图、改字）收进「自己调」，主界面换成一键出一墙
    var item: SVItem
    var version: SVVersion
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var tpls: [SVCoverTpl] = []
    @State private var bgs: [SVCoverBG] = []
    @State private var tpl = "b_glow"
    @State private var bg = ""
    @State private var title = ""
    @State private var sub = ""
    @State private var cur: SVCover?
    @State private var used: String?          // 定稿用的那张（9:16 路径）
    @State private var autos: [SVCover] = []
    @State private var ratio = "tall"
    @State private var busy: String?
    @State private var dirty = false
    @State private var pick: PhotosPickerItem?
    @State private var delTpl: SVCoverTpl?
    @FocusState private var focus: Bool
    private var studio: Studio { .shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    preview
                    autoBlock
                    textBlock
                    tplBlock
                    bgBlock
                }
                .padding(.horizontal, 16).padding(.bottom, 120)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("封面 · 第 \(item.no) 期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .keyboard) { HStack { Spacer(); Button("出图") { focus = false; Task { await render() } }.fontWeight(.semibold) } }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .overlay(alignment: .top) { if let t = studio.toast { SVToast(text: t).padding(.top, 8) } }
            .confirmationDialog("删掉这个封面版式？", isPresented: Binding(get: { delTpl != nil }, set: { if !$0 { delTpl = nil } }), titleVisibility: .visible) {
                Button("删掉「\(delTpl?.name ?? "")」", role: .destructive) { if let t = delTpl { Task { await deleteTpl(t) } } }
                Button("取消", role: .cancel) {}
            }
        }
        .presentationDetents([.large])
        .task { await load() }
        .onChange(of: pick) { _, p in if let p { Task { await parseShot(p) } } }
    }

    // 预览：抖音竖版 / 小红书 3:4
    private var preview: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.tertiarySystemFill))
                if let cur {
                    SVImage(path: SV.file(ratio == "tall" ? cur.tall : cur.xhs))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .id(ratio + cur.tall)
                        .transition(.opacity)
                } else if busy == nil {
                    Text("选版式和底图，或者让 AI 按内容出几张").font(.subheadline).foregroundStyle(T.sub).padding()
                }
                if busy != nil { ProgressView().controlSize(.large).padding(14).background(.ultraThinMaterial, in: Circle()) }
                if let cur, used == cur.tall {
                    VStack { HStack { Spacer(); Label("定稿用这张", systemImage: "checkmark.seal.fill").font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6).background(.blue, in: Capsule()).padding(10) }; Spacer() }
                }
            }
            .frame(width: ratio == "tall" ? 234 : 270, height: 416 * (ratio == "tall" ? 1 : 0.865))
            .frame(maxWidth: .infinity)
            .animation(Motion.spring, value: ratio)
            Picker("比例", selection: $ratio) {
                Text("抖音竖版 9:16").tag("tall")
                Text("小红书 3:4").tag("xhs")
            }
            .pickerStyle(.segmented).frame(maxWidth: 300).frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
    }

    private var autoBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { Task { await auto() } } label: {
                Label(autos.isEmpty ? "按这期内容自动出 3 张" : "再出 3 张", systemImage: "sparkles")
                    .font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .disabled(busy != nil)
            .accessibilityIdentifier("cover-auto")
            if !autos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(autos.enumerated()), id: \.element.id) { i, a in
                            Button { choose(a) } label: {
                                SVImage(path: SV.file(a.tall))
                                    .frame(width: 96, height: 170)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(cur?.tall == a.tall ? Color.blue : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.press)
                            .rise(i)
                        }
                    }
                }
                Text("点一张放到上面，可以接着改字、换版式或底图").font(.caption).foregroundStyle(T.sub)
            }
        }
    }

    private var textBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("封面字").font(.headline)
            TextField("比如：GTA6\n值得买吗", text: $title, axis: .vertical)
                .lineLimit(2...3).focused($focus)
                .padding(12).background(T.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: title) { _, _ in dirty = true }
                .accessibilityIdentifier("cover-title")
            TextField("小标签（有的版式才显示）", text: $sub)
                .focused($focus)
                .padding(12).background(T.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: sub) { _, _ in dirty = true }
            HStack {
                Text("换行分两行；重点词用【】括起来会变色").font(.caption).foregroundStyle(T.sub)
                Spacer()
                if dirty { Button("出图") { focus = false; Task { await render() } }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule) }
            }
        }
    }

    private var tplBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("版式").font(.headline)
                Spacer()
                PhotosPicker(selection: $pick, matching: .images) { Label("截图拆版式", systemImage: "plus.viewfinder").font(.subheadline.weight(.semibold)) }
                    .accessibilityIdentifier("cover-shot")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(tpls) { t in
                        Button { tpl = t.id; Task { await render() } } label: {
                            VStack(spacing: 5) {
                                SVImage(path: t.preview.isEmpty ? "" : SV.file(t.preview))
                                    .frame(width: 72, height: 128)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(tpl == t.id ? Color.blue : .clear, lineWidth: 3))
                                Text(t.name).font(.caption2.weight(tpl == t.id ? .bold : .regular)).foregroundStyle(tpl == t.id ? .blue : T.ink).lineLimit(1).frame(width: 76)
                            }
                        }
                        .buttonStyle(.press)
                        .contextMenu {
                            if !t.source.isEmpty { Text("来自：\(t.source)") }
                            if !t.builtin { Button(role: .destructive) { delTpl = t } label: { Label("删掉这个版式", systemImage: "trash") } }
                        }
                    }
                }
            }
            if let t = tpls.first(where: { $0.id == tpl }), !t.desc.isEmpty { Text(t.desc).font(.caption).foregroundStyle(T.sub) }
        }
    }

    private var bgBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("底图").font(.headline)
            if bgs.isEmpty { Text(busy == nil ? "这期没找到能当底图的画面" : "正在找这期的素材…").font(.subheadline).foregroundStyle(T.sub) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(bgs) { b in
                    Button { bg = b.id; Task { await render() } } label: {
                        Color.clear
                            .aspectRatio(3 / 4, contentMode: .fit)
                            .overlay { SVImage(path: SV.file(b.thumb)) }
                            .overlay(alignment: .bottomLeading) {
                                if b.kind != "asset" {
                                    Text(b.name).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                                        .padding(.horizontal, 5).padding(.vertical, 2).background(.black.opacity(0.6), in: Capsule()).padding(4)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(bg == b.id ? Color.blue : .clear, lineWidth: 3))
                    }
                    .buttonStyle(.press)
                }
            }
            Text("前面是这期用到的素材图（干净没字），带标签的是成片画面").font(.caption).foregroundStyle(T.sub)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button { Task { await use() } } label: {
                Label(used == cur?.tall && cur != nil ? "定稿用这张 ✓" : "定稿用这张", systemImage: "checkmark.seal").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .disabled(cur == nil || busy != nil)
            .accessibilityIdentifier("cover-use")
            Button { Task { await save() } } label: { Image(systemName: "square.and.arrow.down").font(.body.weight(.semibold)).padding(.vertical, 6).padding(.horizontal, 4) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .disabled(cur == nil || busy != nil)
                .accessibilityLabel("两张都存到相册")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: 动作

    private func load() async {
        let b = store.backend
        busy = "读版式和素材"
        async let t = try? b.get(SV.coverTemplates)
        async let g = try? b.get(SV.coverBG(version.task))
        async let u = try? b.get(SV.coverTopic(item.id))
        let (tj, gj, uj) = await (t, g, u)
        tpls = (tj?["items"].array ?? []).map(SVCoverTpl.init)
        bgs = (gj?["items"].array ?? []).map(SVCoverBG.init)
        busy = nil
        if let c = SVCover(uj?["cover"] ?? JSON.null) {
            cur = c; used = c.tall; tpl = c.tpl.isEmpty ? tpl : c.tpl; bg = c.bg; title = c.title
        } else {
            // 默认：成片片头原样（片头本来就按封面排过版）；封面字先取标题第一个逗号、冒号前那段
            let head = item.title.split(whereSeparator: { "：:，,？?！!｜|".contains($0) }).first.map(String.init) ?? item.title
            title = head.count >= 4 ? head : item.title
            if let f = bgs.first(where: { $0.kind == "first" }) { bg = f.id; tpl = "b_none" }
            else { bg = bgs.first { $0.kind == "asset" }?.id ?? bgs.first?.id ?? "" }
            if !bgs.isEmpty { await render() }
        }
        dirty = false
    }

    private func choose(_ a: SVCover) {
        withAnimation(Motion.spring) { cur = a }
        tpl = a.tpl; bg = a.bg; title = a.title
        DispatchQueue.main.async { dirty = false }
    }

    private func render() async {
        guard busy == nil else { return }
        busy = "出图"
        defer { busy = nil }
        do {
            let j = try await store.backend.post(SV.coverMake, ["task": version.task, "tpl": tpl, "title": title, "sub": sub, "bg": bg])
            if let c = SVCover(j) { withAnimation(.easeOut(duration: 0.2)) { cur = c } }
            dirty = false
        } catch { studio.say(error.localizedDescription) }
    }

    private func auto() async {
        busy = "AI 在看这期的稿子和素材"
        defer { busy = nil }
        do {
            let r = try await store.backend.post(SV.coverAuto, ["task": version.task])
            let res = try await studio.wait(job: r["job"].str, store.backend, every: 2.5)
            let cs = res.array.compactMap(SVCover.init)
            if cs.isEmpty { studio.say("没出成，再点一次"); return }
            withAnimation(Motion.spring) { autos = cs }
            choose(cs[0])
        } catch { studio.say(error.localizedDescription) }
    }

    private func use() async {
        guard let cur else { return }
        do {
            _ = try await store.backend.post(SV.coverUse, ["id": item.id, "task": version.task, "9:16": cur.tall, "3:4": cur.xhs, "tpl": tpl, "title": title, "bg": bg])
            withAnimation(Motion.spring) { used = cur.tall }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            studio.say("定稿时会把这张封面和视频一起存到相册")
        } catch { studio.say(error.localizedDescription) }
    }

    private func save() async {
        guard let cur else { return }
        busy = "存到相册"
        defer { busy = nil }
        do { try await studio.saveImages([cur.tall, cur.xhs], store.backend); studio.say("竖版和 3:4 两张都存到相册了") }
        catch { studio.say(error.localizedDescription) }
    }

    /// 截图 / 存下来的别人封面 → 拆成版式
    private func parseShot(_ p: PhotosPickerItem) async {
        pick = nil
        guard let d = try? await p.loadTransferable(type: Data.self), let img = UIImage(data: d), let jpg = img.jpegData(compressionQuality: 0.9) else { studio.say("图读不出来"); return }
        busy = "AI 在拆这张封面的版式"
        defer { busy = nil }
        do {
            let up = try await store.backend.upload(SV.upload("cover.jpg"), data: jpg, contentType: "image/jpeg")
            let r = try await store.backend.post(SV.coverParse, ["token": up["token"].str])
            let t = SVCoverTpl(try await studio.wait(job: r["job"].str, store.backend, every: 2.5))
            withAnimation(Motion.spring) { tpls.removeAll { $0.id == t.id }; tpls.insert(t, at: tpls.firstIndex { !$0.builtin } ?? tpls.endIndex) }
            tpl = t.id
            busy = nil
            await render()
            studio.say("拆好了，存进了封面模板库：\(t.name)")
        } catch { studio.say(error.localizedDescription) }
    }

    private func deleteTpl(_ t: SVCoverTpl) async {
        do {
            _ = try await store.backend.post(SV.coverTplDelete, ["id": t.id])
            withAnimation { tpls.removeAll { $0.id == t.id } }
            if tpl == t.id { tpl = "b_glow" }
        } catch { studio.say(error.localizedDescription) }
    }
}
