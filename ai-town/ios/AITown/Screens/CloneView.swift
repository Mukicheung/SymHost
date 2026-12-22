import SwiftUI
import UIKit

// MARK: 解析复刻：贴链接 → 一键解析 → 照它复刻一期 → 做出来存为我们的包装模板（11-23 老板要的）

struct CloneRoute: Hashable { var id: String }

struct CloneView: View {
    @Environment(Store.self) private var store
    @State private var input = ""
    @State private var items: [SVClone] = []
    @State private var loaded = false
    @State private var busy = false
    @State private var open: CloneRoute?
    @FocusState private var focus: Bool
    private var studio: Studio { .shared }

    var body: some View {
        List {
            Section {
                TextField("贴抖音、小红书或 B 站的分享链接", text: $input, axis: .vertical)
                    .lineLimit(1...4).focused($focus)
                    .accessibilityIdentifier("clone-input")
                HStack(spacing: 12) {
                    Button {
                        if let s = UIPasteboard.general.string { input = s }
                    } label: {
                        Label("粘贴", systemImage: "doc.on.clipboard")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(T.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(T.elevated, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { Task { await parse() } } label: {
                        HStack(spacing: 6) {
                            if busy { ProgressView().tint(.white).controlSize(.small) }
                            Text("一键解析").font(.footnote.weight(.bold))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(T.fresh, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .opacity(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                    .disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("clone-go")
                }
            } footer: { Text("贴进来就全自动：拆原片的内容和包装 → 照它写稿 → 用你的豆包声音配音 → 按原片的风格做片，做好出现在「刷片审片」里。") }

            Section {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, c in
                    NavigationLink(value: CloneRoute(id: c.id)) { row(c) }
                        .rise(i, base: 0.1)
                        .swipeActions { Button(role: .destructive) { Task { await del(c) } } label: { Label("删掉", systemImage: "trash") } }
                }
                if items.isEmpty {
                    Text(loaded ? "还没解析过" : "正在读…").foregroundStyle(T.sub)
                }
            } header: { SectionTitle(title: "解析过的", tone: .calm, count: items.count).textCase(nil).padding(.leading, -16) }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .navigationTitle("解析复刻")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .navigationDestination(item: $open) { CloneDetail(id: $0.id) }
        .task {
            await load()
            // 有在解析的就隔几秒刷一次（列表内容不变不动界面）
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if items.contains(where: { $0.running || (!$0.newJob.isEmpty && $0.tid.isEmpty && $0.makeError.isEmpty) }) { await load() }
            }
        }
        .overlay(alignment: .bottom) { if let t = studio.toast { SVToast(text: t).padding(.bottom, 30) } }
    }

    private func row(_ c: SVClone) -> some View {
        HStack(spacing: 12) {
            SVImage(path: c.cover.isEmpty ? "" : SV.file(c.cover))
                .frame(width: 54, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title.isEmpty ? "（标题还没读到）" : c.title).font(.body).lineLimit(2)
                Text([c.platName, c.author].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(T.sub)
                    HStack(spacing: 6) {
                        if c.running { ProgressView().controlSize(.mini) }
                        Text(c.progressText).font(.caption.weight(.medium))
                            .foregroundStyle(c.state == "error" ? Tone.bad.color : (c.running ? Color(white: 0.88) : T.sub)).lineLimit(1)
                    }
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        guard let j = try? await store.backend.get(SV.cloneList) else { loaded = true; return }
        let n = j["items"].array.map(SVClone.init)
        if n != items { withAnimation(Motion.spring) { items = n } }
        loaded = true
    }

    private func parse() async {
        busy = true; focus = false
        defer { busy = false }
        do {
            let j = try await store.backend.post(SV.cloneParse, ["url": input])
            input = ""
            await load()
            studio.say("开始解析了，拆完会在这里显示")
            open = CloneRoute(id: j["id"].str)
        } catch { studio.say(error.localizedDescription) }
    }

    private func del(_ c: SVClone) async {
        _ = try? await store.backend.post(SV.cloneDelete, ["id": c.id])
        await load()
    }
}

struct CloneDetail: View {
    var id: String
    @Environment(Store.self) private var store
    @State private var c: SVClone?
    @State private var busy: String?
    @State private var askMake = false
    @State private var askStyle = false
    @State private var styleName = ""
    @State private var showScript = false
    @Environment(\.dismiss) private var dismiss
    private var studio: Studio { .shared }

    var body: some View {
        List {
            if let c {
                Section { header(c).listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)) }

                if c.running || c.state == "error" {
                    Section {
                        ForEach(c.steps.indices, id: \.self) { i in
                            HStack(spacing: 10) {
                                Group {
                                    if c.state == "error" && i == c.step { Image(systemName: "xmark.circle.fill").foregroundStyle(Tone.bad.color) }
                                    else if i < c.step { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(white: 0.72)) }
                                    else if i == c.step { ProgressView().controlSize(.small) }
                                    else { Image(systemName: "circle").foregroundStyle(Color(.tertiaryLabel)) }
                                }
                                .frame(width: 22)
                                Text(c.steps[i]).foregroundStyle(i <= c.step ? T.ink : T.sub)
                                Spacer()
                                if i == c.step && c.running && !c.note.isEmpty && !c.note.hasPrefix(c.steps[i]) { Text(c.note).font(.caption).foregroundStyle(T.sub) }
                            }
                        }
                        if c.state == "error" {
                            Text(c.error).font(.subheadline).foregroundStyle(.red)
                            if c.parsed { Button("再试一次：照它做一期") { Task { await make() } } }   // 拆完了，只是写稿或开做没成
                            else { Button("重新解析") { Task { await reparse(c) } } }
                        }
                    } header: { Text("进度") } footer: {
                        if c.running { Text("拆完会自动照原片写稿、用你的豆包声音配音、按原片的包装做片，做好出现在「刷片审片」里。全程不用点。") }
                    }
                }

                if !c.running && (c.state == "done" || !c.tid.isEmpty) {
                    Section { cloneActions(c) } header: { Text("复刻") } footer: {
                        Text(c.tid.isEmpty ? "这条是旧版解析，点一下就照它做一期：写稿、配音、做片全自动。" : (c.made ? "已经交给做片，做好出现在「刷片审片」里；想换成你自己的声音，在刷片里点「录人声」。包装满意的话存成模板，别的期也能用。" : "包装满意的话存成模板，以后别的期也能在「换包装」里选它。"))
                    }
                }

                if !c.tplName.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(c.tplName).font(.headline)
                            Text(c.tplDesc).font(.subheadline).foregroundStyle(T.sub)
                        }
                        ForEach(c.rules, id: \.self) { r in Text(r).font(.subheadline) }
                    } header: { Text("画面和包装（照原片拆的）") }
                }

                if c.coverTpl != nil || !c.coverErr.isEmpty || c.state == "done" {
                    Section { coverRow(c) } header: { Text("封面版式") }
                }

                if !c.learn.isEmpty || !c.hookType.isEmpty {
                    Section {
                        if !c.hookType.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("开头：\(c.hookType)").font(.subheadline.weight(.semibold))
                                if !c.hookFirst.isEmpty { Text(c.hookFirst).font(.subheadline).foregroundStyle(T.sub) }
                            }
                        }
                        ForEach(c.learn, id: \.self) { Text($0).font(.subheadline) }
                    } header: { Text("值得学的") }
                }

                if !c.transcript.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showScript) {
                            Text(c.transcript).font(.subheadline).textSelection(.enabled)
                        } label: { Text("原片逐字稿 · \(c.chars) 字") }
                        Button { UIPasteboard.general.string = c.transcript; studio.say("逐字稿复制好了") } label: { Label("复制逐字稿", systemImage: "doc.on.doc") }
                    }
                }
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .navigationTitle(c?.platName ?? "解析详情")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if let c, c.running || (!c.newJob.isEmpty && c.tid.isEmpty && c.makeError.isEmpty) { await load() }
            }
        }
        .confirmationDialog("照这条做一期？", isPresented: $askMake, titleVisibility: .visible) {
            Button("开做") { Task { await make() } }
            Button("取消", role: .cancel) {}
        } message: { Text("照原片写稿、用你的豆包声音配音、按原片包装做片，全自动，做好出现在刷片里") }
        .alert("存为包装模板", isPresented: $askStyle) {
            TextField("模板名字", text: $styleName)
            Button("存") { Task { await saveStyle() } }
            Button("取消", role: .cancel) {}
        } message: { Text("存好后，别的期在「换包装」里也能选它") }
        .overlay(alignment: .bottom) {
            if let busy { HStack(spacing: 8) { ProgressView().tint(.white); Text(busy) }.font(.subheadline).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10).background(.black.opacity(0.75), in: Capsule()).padding(.bottom, 30) }
            else if let t = studio.toast { SVToast(text: t).padding(.bottom, 30) }
        }
    }

    private func header(_ c: SVClone) -> some View {
        HStack(alignment: .top, spacing: 14) {
            SVImage(path: c.cover.isEmpty ? "" : SV.file(c.cover))
                .frame(width: 108, height: 144)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(c.title.isEmpty ? "（标题还没读到）" : c.title).font(.headline).lineLimit(4)
                Text([c.platName, c.author].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(T.sub)
                Text([c.dur > 0 ? SV.mmss(c.dur) : nil, c.likes > 0 ? "\(c.likes.formatted()) 赞" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(T.sub)
                if let u = URL(string: c.url), !c.url.isEmpty {
                    Link(destination: u) { Label("打开原视频", systemImage: "arrow.up.right.square").font(.caption.weight(.semibold)) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func cloneActions(_ c: SVClone) -> some View {
        if !c.tid.isEmpty {
            NavigationLink(value: c.tid) { Label("打开复刻的这一期", systemImage: "doc.text") }
            if c.styleSaved {
                Label("包装已存进模板库", systemImage: "checkmark.circle.fill").foregroundStyle(.blue)
            } else {
                Button { styleName = c.tplName; askStyle = true } label: { Label("把这套包装存为模板", systemImage: "square.stack.3d.up") }
                    .accessibilityIdentifier("clone-savestyle")
            }
        } else if !c.newJob.isEmpty && c.makeError.isEmpty {
            HStack(spacing: 10) { ProgressView(); Text("在照原片写稿…").foregroundStyle(T.sub) }
        } else {
            if !c.makeError.isEmpty { Text("上次没成：\(c.makeError)").font(.subheadline).foregroundStyle(.red) }
            Button { askMake = true } label: { Label("照这条做一期", systemImage: "wand.and.stars").fontWeight(.semibold) }
                .accessibilityIdentifier("clone-make")
        }
    }

    @ViewBuilder private func coverRow(_ c: SVClone) -> some View {
        if let t = c.coverTpl {
            HStack(spacing: 12) {
                SVImage(path: t.preview.isEmpty ? "" : SV.file(t.preview))
                    .frame(width: 72, height: 128)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.name).font(.headline)
                    Text(t.desc).font(.caption).foregroundStyle(T.sub).lineLimit(4)
                    Text("示意图：同样的版式换成我们的字").font(.caption2).foregroundStyle(T.sub)
                }
            }
            if t.saved {
                Label("已在封面模板库", systemImage: "checkmark.circle.fill").foregroundStyle(.blue)
            } else {
                Button { Task { await saveCover(c) } } label: { Label("存进封面模板库", systemImage: "rectangle.stack.badge.plus") }
                    .accessibilityIdentifier("clone-savecover")
            }
        } else {
            if !c.coverErr.isEmpty { Text("封面没拆出来：\(c.coverErr)").font(.subheadline).foregroundStyle(T.sub) }
            Button { Task { await reparseCover(c) } } label: { Label("重新拆封面版式", systemImage: "arrow.clockwise") }
        }
    }

    private func load() async {
        guard let j = try? await store.backend.get(SV.clone(id)), j["id"].exists else { return }
        let n = SVClone(j)
        if n != c { withAnimation(Motion.spring) { c = n } }
    }

    private func make() async {
        busy = "交给后台…"
        defer { busy = nil }
        do { _ = try await store.backend.post(SV.cloneMake, ["id": id]); studio.say("开始照它写新一期了"); await load(); await store.loadStudio() }
        catch { studio.say(error.localizedDescription) }
    }

    private func saveStyle() async {
        do { _ = try await store.backend.post(SV.cloneSaveStyle, ["id": id, "name": styleName]); studio.say("存好了，换包装里能选到"); await load(); await store.loadStudio() }
        catch { studio.say(error.localizedDescription) }
    }

    private func saveCover(_ c: SVClone) async {
        do { _ = try await store.backend.post(SV.cloneSaveCover, ["id": id]); studio.say("存进封面模板库了"); await load() }
        catch { studio.say(error.localizedDescription) }
    }

    private func reparseCover(_ c: SVClone) async {
        busy = "在看这张封面…"
        defer { busy = nil }
        do {
            let r = try await store.backend.post(SV.coverParse, ["clone": id])
            _ = try await studio.wait(job: r["job"].str, store.backend, every: 2)
            await load()
        } catch { studio.say(error.localizedDescription) }
    }

    private func reparse(_ c: SVClone) async {
        do {
            _ = try await store.backend.post(SV.cloneParse, ["url": c.url.isEmpty ? c.input : c.url])
            _ = try await store.backend.post(SV.cloneDelete, ["id": id])
            studio.say("重新开始解析了")
            dismiss()
        } catch { studio.say(error.localizedDescription) }
    }
}
