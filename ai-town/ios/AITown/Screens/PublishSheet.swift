import Photos
import SwiftUI
import UIKit

// MARK: 定稿：原片存到相册，标题和简介复制好，方便归档与发布

struct PublishSheet: View {
    var item: SVItem
    var version: SVVersion
    /// 从哪个界面点进来的：小红书界面里点就默认小红书那份简介
    var hint: FeedSkin = .review
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var descDY = ""
    @State private var descXHS = ""
    @AppStorage("sv.pubPlat") private var plat = "dy"   // 抖音 dy / 小红书 xhs
    @State private var title0 = ""
    @State private var loaded = false
    @State private var busy: String?
    @State private var done = false
    @State private var copied: String?
    @State private var cover: SVCover?
    @State private var showCover = false
    private var studio: Studio { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("标题", text: $title, axis: .vertical).lineLimit(1...3).font(.body.weight(.semibold))
                        .accessibilityIdentifier("pub-title")
                    HStack {
                        Text("\(title.count) 字" + (title.count > 20 ? " · 小红书标题最多 20 字" : ""))
                            .font(.caption).foregroundStyle(title.count > 20 ? .orange : T.sub)
                        Spacer()
                        copyButton("复制标题", title, key: "title")
                    }
                } header: { Text("标题") }

                Section {
                    Picker("平台", selection: $plat) {
                        Text("抖音").tag("dy")
                        Text("小红书").tag("xhs")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pub-plat")
                    TextField(platName + "简介", text: plat == "xhs" ? $descXHS : $descDY, axis: .vertical).lineLimit(4...12)
                        .accessibilityIdentifier("pub-desc")
                    HStack {
                        Text("\(desc.count) 字").font(.caption).foregroundStyle(T.sub)
                        Spacer()
                        copyButton("复制\(platName)简介", desc, key: "desc")
                    }
                } header: { Text("简介") } footer: { Text("抖音、小红书各一份，默认都是这期稿子开头两句，改过会各自存下来，下次打开还在") }

                Section {
                    HStack(spacing: 10) {
                        if let cover {
                            SVImage(path: SV.file(cover.tall)).frame(width: 54, height: 96).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            SVImage(path: SV.file(cover.xhs)).frame(width: 72, height: 96).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cover == nil ? "还没定封面" : "抖音竖版、小红书 3:4 各一张").font(.subheadline)
                            Text(cover == nil ? "不做也行，平台会用视频第一帧" : "定稿时和视频一起存进相册").font(.caption).foregroundStyle(T.sub)
                        }
                        Spacer(minLength: 0)
                    }
                    Button { showCover = true } label: { Label(cover == nil ? "做封面" : "换一张封面", systemImage: "photo.artframe") }
                        .accessibilityIdentifier("pub-cover")
                } header: { Text("封面") }

                Section {
                    Button { Task { await publishAll() } } label: {
                        Label(item.decided == version.version ? "再存一次视频，复制标题和\(platName)简介" : "定这一版：存到相册，复制标题和\(platName)简介", systemImage: "square.and.arrow.down.fill")
                            .font(.body.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(busy != nil || !loaded)
                    .accessibilityIdentifier("pub-go")
                    Button { Task { await saveOnly() } } label: { Label("只存视频到相册", systemImage: "photo.on.rectangle") }
                        .disabled(busy != nil || !loaded)
                } footer: {
                    Text(done ? "存好了。打开\(platName)选这条视频，标题和简介直接粘贴；发另一个平台时切到那边，复制那份简介" : "存的是 1080P 原片。外网访问时会先把原片同步到云端缓存节点再下载，三五十兆一般一分钟内")
                }

                if let busy {
                    Section { HStack(spacing: 10) { ProgressView(); Text(busy).font(.subheadline).foregroundStyle(T.sub) } }
                }
            }
            .navigationTitle("定稿 · 第 \(item.no) 期第 \(version.version) 版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { Task { await saveText(); dismiss() } } } }
            .overlay(alignment: .bottom) { if let copied { SVToast(text: copied).padding(.bottom, 20) } }
        }
        .presentationDetents([.large])
        .sheet(isPresented: $showCover, onDismiss: { Task { await loadCover() } }) { CoverSheet(item: item, version: version).environment(store) }
        .task { if hint == .xhs { plat = "xhs" } else if hint == .douyin { plat = "dy" }; await load() }
    }

    private var platName: String { plat == "xhs" ? "小红书" : "抖音" }
    private var desc: String { plat == "xhs" ? descXHS : descDY }

    private func copyButton(_ label: String, _ text: String, key: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            flash(key == "title" ? "标题复制好了" : "\(platName)简介复制好了")
        } label: { Label(label, systemImage: "doc.on.doc").font(.subheadline.weight(.semibold)) }
        .buttonStyle(.bordered).buttonBorderShape(.capsule)
        .disabled(text.isEmpty)
    }

    private func flash(_ s: String) {
        withAnimation(Motion.spring) { copied = s }
        Task { try? await Task.sleep(nanoseconds: 1_800_000_000); withAnimation { if copied == s { copied = nil } } }
    }

    private func load() async {
        title = item.title; title0 = item.title
        let b = store.backend
        async let pub = try? b.get("/api/svpub/\(item.id)")
        async let det = try? b.get(SV.topic(item.id))
        let (p, d) = await (pub, det)
        if let t = d?["titles"][0].string, !t.isEmpty { title = t; title0 = t }
        // 默认：稿子开头两句；以前只存过一份的，两个平台都先用它
        var dflt = p?["desc"].string ?? ""
        if dflt.isEmpty, let script = d?["script"].string {
            let lines = script.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !($0.hasPrefix("【") && $0.hasSuffix("】")) }
            // 句子之间补标点：没标点结尾的补逗号，最后一句补句号
            let ends = Set("。！？，、；：…!?,.;:）)」』\"")
            let two = Array(lines.prefix(2))
            dflt = two.enumerated().map { i, l in
                guard let c = l.last, !ends.contains(c) else { return l }
                return l + (i == two.count - 1 ? "。" : "，")
            }.joined()
        }
        descDY = p?["desc_dy"].string.flatMap { $0.isEmpty ? nil : $0 } ?? dflt
        descXHS = p?["desc_xhs"].string.flatMap { $0.isEmpty ? nil : $0 } ?? dflt
        loaded = true
        await loadCover()
    }

    private func loadCover() async {
        let j = try? await store.backend.get(SV.coverTopic(item.id))
        cover = SVCover(j?["cover"] ?? .null)
    }

    private func saveText() async {
        let b = store.backend
        if title != title0, !title.trimmingCharacters(in: .whitespaces).isEmpty {
            _ = try? await b.post(SV.save, ["id": item.id, "title": title]); title0 = title
        }
        _ = try? await b.post("/api/svpub/\(item.id)", ["desc_dy": descDY, "desc_xhs": descXHS])
    }

    private func publishAll() async {
        await saveText()
        UIPasteboard.general.string = title + "\n\n" + desc
        flash("标题和\(platName)简介已一起复制")
        do {
            try await saveVideo()
            if let cover { busy = "存封面…"; try await studio.saveImages([cover.tall, cover.xhs], store.backend); busy = nil }
            if item.decided != version.version { _ = try await store.backend.post(SV.save, ["id": item.id, "final_v": version.version]) }   // 11-23：定稿只记定了哪一版，不标已发布，定了还能改
            done = true
            studio.say((cover == nil ? "视频" : "视频和两张封面") + "存到相册了，标题和\(platName)简介已复制")
            await studio.load(store.backend)
        } catch { busy = nil; studio.say(error.localizedDescription); flash(error.localizedDescription) }
    }

    private func saveOnly() async {
        await saveText()
        do { try await saveVideo(); done = true; flash("存到相册了") }
        catch { busy = nil; flash(error.localizedDescription) }
    }

    /// 下载原片（外网时等待同步到云端缓存节点）→ 存进相册
    private func saveVideo() async throws {
        let st = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard st == .authorized || st == .limited else { throw BackendError.other("没有存相册的权限：到「设置 → AI 小镇 → 照片」里打开") }
        let b = store.backend
        let path = "/sv/o/" + SV.enc(version.out)
        var waited = 0
        var mb: Double = 0
        while true {
            let url = await b.fileURL(path)
            var req = URLRequest(url: url)
            req.timeoutInterval = 900
            if let t = b.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
            // 先问一声：原片是否已同步到云端缓存节点（202 = 仍在同步）
            var head = req; head.httpMethod = "HEAD"
            let (_, hr) = try await URLSession.shared.data(for: head)
            if (hr as? HTTPURLResponse)?.statusCode != 202 {
                busy = mb > 0 ? String(format: "原片到了，正在下载 %.0f MB…", mb) : "正在下载原片…"
            }
            let (tmp, resp) = try await URLSession.shared.download(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 202 {
                let j = JSON.parse((try? Data(contentsOf: tmp)) ?? Data())
                mb = j["size"].num / 1_048_576
                busy = String(format: "原片 %.0f MB 正在同步到云端缓存节点，大约 %d 秒…", mb, max(10, Int(mb / 0.7) - waited))
                try await Task.sleep(nanoseconds: 3_000_000_000); waited += 3
                continue
            }
            if code == 401 { throw BackendError.unauthorized }
            guard code == 200 else { throw BackendError.other("原片没下载下来（\(code)）") }
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent("第\(item.no)期-第\(version.version)版.mp4")
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.moveItem(at: tmp, to: dst)
            busy = "存进相册…"
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: dst, options: nil)
            }
            try? FileManager.default.removeItem(at: dst)
            busy = nil
            return
        }
    }
}
