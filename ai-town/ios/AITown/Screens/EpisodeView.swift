import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: 一期的详情：改稿定稿 → 录音或 AI 配音 → 做片 → 看片

struct EpisodeView: View {
    var id: String
    @Environment(Store.self) private var store
    @State private var e: JSON = .null
    @State private var loading = true
    @State private var voices: [(id: String, name: String)] = []
    @State private var voice = "豆包B"   // 11-23 默认老板自己的豆包复刻声音
    @State private var busy: String?
    @State private var showEditor = false
    @State private var showRecorder = false
    @State private var showImporter = false
    @State private var showStyle = false
    @State private var showFeed = false
    @State private var askRewrite = false
    @State private var rewriteText = ""
    @State private var preview: AVPlayer?
    @State private var confirmRestyle: SVStyle?
    private var studio: Studio { .shared }

    private var ep: SVEpisode { SVEpisode(e) }
    private var script: String { e["script"].str }
    private var run: SVRun? { SVRun(e["task"]) }

    var body: some View {
        Page {
            if loading && e.isNull {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
            } else {
                header.rise(0)
                steps.rise(1)
                if let run { runCard(run).rise(2) }
                if ep.stale && run == nil { note("出片之后你改了稿子，旧片是按旧稿做的。重新录或者用 AI 配音，就按新稿从头做第 \(ep.versions + 1) 版，旧版留着。").rise(2) }
                if !e["make_error"].str.isEmpty && run == nil { note("配音配好了，但自动开做没成：\(e["make_error"].str)").rise(2) }
                if ep.versions > 0 { reviewCard.rise(3) }
                scriptCard.rise(4)
                if ep.scriptOK { voiceCard.rise(5) }
                makeCard.rise(6)
                if !e["idea"].str.isEmpty { ideaCard.rise(7) }
            }
        }
        .navigationTitle(e["no"].int > 0 ? "第 \(e["no"].int) 期" : "单期详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await load() }
        .task { await load(); await loadVoices() }
        .task(id: run?.text) {
            // 在做的时候每 15 秒看一眼
            guard run != nil else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                await load()
                if run == nil { await studio.load(store.backend); break }
            }
        }
        .sheet(isPresented: $showEditor) { ScriptEditor(id: id, script: script, ok: ep.scriptOK) { await load(); await studio.load(store.backend) }.environment(store) }
        .sheet(isPresented: $showRecorder) { Recorder(script: script) { url in Task { await useRecording(url, name: "App 录音.m4a") } }.environment(store) }
        .sheet(isPresented: $showStyle) { TemplatePicker(current: e["style"].str) { s in showStyle = false; pickStyle(s) }.environment(store) }
        .fullScreenCover(isPresented: $showFeed) { ReviewFeed(ids: [id], start: id).environment(store) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio, .movie, .mpeg4Movie, .quickTimeMovie, .mpeg4Audio]) { r in
            if case .success(let url) = r { Task { await importFile(url) } }
        }
        .alert("让 AI 按意见改稿", isPresented: $askRewrite) {
            TextField("哪里不对、要怎么改、要去查什么", text: $rewriteText, axis: .vertical)
            Button("交给后台改") { Task { await rewrite() } }
            Button("取消", role: .cancel) {}
        } message: { Text("在你现在这版稿子上改，改好会通知，稿子要你重新定") }
        .confirmationDialog(confirmRestyle.map { "用「\($0.name)」从头做一版？" + (run != nil ? "在做的那版会停掉" : "") } ?? "", isPresented: Binding(get: { confirmRestyle != nil }, set: { if !$0 { confirmRestyle = nil } }), titleVisibility: .visible) {
            Button("从头做") { if let s = confirmRestyle { Task { await restyle(s) } } }
            Button("取消", role: .cancel) {}
        }
        .overlay(alignment: .bottom) { if let t = studio.toast { SVToast(text: t).padding(.bottom, 24) } }
    }

    // MARK: 头部和步骤

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(e["titles"][0].string ?? e["heading"].str).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Dot(tone: ep.tone)
                Text(ep.next).font(.subheadline).foregroundStyle(T.sub)
            }
        }
        .padding(.top, 8)
    }

    private var steps: some View {
        let names = ["思路", "写稿", "改稿", "配音", "做片", "看片"]
        let cur = ep.stage
        return HStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { i in
                VStack(spacing: 6) {
                    Capsule().fill(i < cur ? Color.blue : (i == cur ? Color.blue.opacity(0.45) : Color(.tertiarySystemFill))).frame(height: 4)
                    Text(names[i]).font(.caption2.weight(i == cur ? .bold : .regular)).foregroundStyle(i == cur ? T.ink : T.sub)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.subheadline).foregroundStyle(T.ink)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    private func runCard(_ r: SVRun) -> some View {
        Card {
            HStack { Label(r.text, systemImage: "hammer.fill").font(.headline).foregroundStyle(.blue); Spacer(); Text("第 \(r.version) 版").font(.subheadline).foregroundStyle(T.sub) }
            Meter(value: r.progress * 100, tone: .work).padding(.top, 12)
            if let log = e["task"]["log"].array.last?.string, !log.isEmpty {
                Text(log).font(.caption).foregroundStyle(T.sub).lineLimit(2).padding(.top, 8)
            }
        }
    }

    // MARK: 稿子

    private var scriptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Head(title: "稿子", note: ep.scriptOK ? "已定稿" : (script.isEmpty ? "还没有" : "\(script.count) 字"))
            Card {
                if script.isEmpty {
                    Text("后台还在查资料、写初稿").font(.subheadline).foregroundStyle(T.sub)
                } else {
                    Text(script).font(.body).lineSpacing(5).lineLimit(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onTapGesture { if !script.isEmpty { showEditor = true } }
            if !script.isEmpty {
                HStack(spacing: 10) {
                    PillButton(title: ep.scriptOK ? "看稿 / 再改" : "改稿、定稿", symbol: "square.and.pencil") { showEditor = true }
                    PillButton(title: "让 AI 改", symbol: "sparkles", primary: false) { askRewrite = true }
                }
            }
        }
    }

    // MARK: 配音

    private var voiceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Head(title: "录音或 AI 配音", note: ep.audioFresh && !e["audio_name"].str.isEmpty ? "已放好" : "")
            if ep.audioFresh, !e["audio_name"].str.isEmpty {
                Card {
                    Label(e["audio_name"].str, systemImage: "waveform").font(.subheadline.weight(.semibold))
                    let info = e["audio_info"]
                    Text("\(Int(info["dur"].num)) 秒" + (info["n_changed"].int > 0 ? " · 有 \(info["n_changed"].int) 句和稿子不一样，做片以实际说的为准" : " · 和稿子对得上"))
                        .font(.caption).foregroundStyle(T.sub).padding(.top, 4)
                }
            }
            Card {
                Text("自己录").font(.headline)
                Text("照稿子录，口误了重说一遍就行，我会自动剪掉重复和口误").font(.caption).foregroundStyle(T.sub).padding(.top, 2)
                HStack(spacing: 10) {
                    PillButton(title: "对着提词器录", symbol: "mic.fill") { showRecorder = true }
                    PillButton(title: "选录音文件", symbol: "folder", primary: false) { showImporter = true }
                }
                .padding(.top, 12)
            }
            Card {
                Text("用 AI 配音").font(.headline)
                Text("照定稿一句句配，配完直接开始做片").font(.caption).foregroundStyle(T.sub).padding(.top, 2)
                // 11-23：系统 Picker 遇到长名字会折成两行、压到下面的按钮上；改成固定一行的胶囊，试听按钮不让挤
                HStack(spacing: 10) {
                    Menu {
                        Picker("声音", selection: $voice) {
                            ForEach(voices, id: \.id) { v in Text(v.name).tag(v.id) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "person.wave.2")
                            Text(voices.first { $0.id == voice }?.name ?? voice).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(T.sub)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 44)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    .accessibilityIdentifier("ep-voice")
                    Button { Task { await tryVoice() } } label: {
                        Label("试听", systemImage: "play.fill").font(.subheadline.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 16).frame(height: 44)
                            .background(Color.blue.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.press).fixedSize()
                    .accessibilityIdentifier("ep-try")
                }
                .padding(.top, 12)
                PillButton(title: "用 AI 配音开做", symbol: "waveform.badge.plus") { Task { await aiMake() } }
                    .padding(.top, 10)
                    .disabled(run != nil || busy != nil)
            }
            if let busy { Label(busy, systemImage: "hourglass").font(.footnote).foregroundStyle(T.sub).padding(.horizontal, 4) }
        }
    }

    // MARK: 做片

    private var makeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Head(title: "做片", note: ep.versions > 0 ? "做过 \(ep.versions) 版" : "")
            Card(padding: 0) {
                Button { showStyle = true } label: {
                    Row(title: "包装", value: styleName) { SymbolBox(name: "paintpalette") }
                }
                .buttonStyle(.plain)
            }
            if run == nil, ep.scriptOK, ep.stale ? ep.audioFresh : ep.hasAudio {
                PillButton(title: ep.stale ? "按新稿重做，出第 \(ep.versions + 1) 版" : (ep.versions > 0 ? "用现在的录音再做一版（第 \(ep.versions + 1) 版）" : "开始做片"), symbol: "film") { Task { await make() } }
            }
        }
    }

    private var styleName: String {
        let s = e["style"].str
        if s.isEmpty || s == "free" { return "自由发挥" }
        return studio.styles.first { $0.id == s }?.name ?? e["styles"].array.first { $0["id"].str == s }?["name"].str ?? s
    }

    private var reviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Head(title: "看片", note: "\(ep.versions) 版")
            PillButton(title: "看片、写意见", symbol: "play.rectangle.fill", primary: run == nil) { showFeed = true }
        }
    }

    private var ideaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Head(title: "你的思路")
            Card { Text(e["idea"].str).font(.subheadline).foregroundStyle(T.sub).lineLimit(10) }
        }
    }

    // MARK: 动作

    private func load() async {
        defer { loading = false }
        if let j = try? await store.backend.get(SV.topic(id)) { e = j }
    }

    private func loadVoices() async {
        guard let j = try? await store.backend.get(SV.voices) else { return }
        voices = j["items"].array.map { ($0["id"].str, $0["name"].str) }.filter { $0.id != "muki" }
        let want = e["voice"].str
        voice = voices.contains { $0.id == want } ? want : (voices.contains { $0.id == "豆包B" } ? "豆包B" : voices.first?.id ?? "豆包B")
    }

    private func tryVoice() async {
        busy = "正在用这个声音配开头 3 句，十几秒…"
        defer { busy = nil }
        do {
            let r = try await store.backend.post(SV.aivoice, ["id": id, "voice": voice, "preview": true])
            let res = try await studio.wait(job: r["job"].str, store.backend)
            let item = await svPlayerItem(SV.audioFile(res["token"].str), store.backend)
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            let p = AVPlayer(playerItem: item); preview = p; p.play()
        } catch { studio.say(error.localizedDescription) }
    }

    private func aiMake() async {
        busy = "交给 AI 配音…"
        defer { busy = nil }
        do {
            _ = try? await store.backend.post(SV.save, ["id": id, "voice": voice])
            _ = try await store.backend.post(SV.make, ["id": id, "voice": voice, "ai": true])
            studio.say("开始 AI 配音了，配完自动做片")
            await load(); await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }

    private func make() async {
        do {
            _ = try await store.backend.post(SV.make, ["id": id])
            studio.say("开始做片了")
            await load(); await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }

    private func pickStyle(_ s: SVStyle) {
        if run != nil || ep.versions > 0 { confirmRestyle = s; return }
        Task {
            do { _ = try await store.backend.post(SV.save, ["id": id, "style": s.id]); studio.say("包装改成「\(s.name)」"); await load() }
            catch { studio.say(error.localizedDescription) }
        }
    }

    private func restyle(_ s: SVStyle) async {
        do {
            let r = try await store.backend.post(SV.restyle, ["id": id, "style": s.id])
            studio.say(r["stopped"].array.isEmpty ? "改用「\(s.name)」从头做了" : "原来那版停了，改用「\(s.name)」从头做")
            await load(); await studio.load(store.backend)
        } catch { studio.say(error.localizedDescription) }
    }

    private func rewrite() async {
        let fb = rewriteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fb.isEmpty else { return }
        do {
            _ = try await store.backend.post(SV.gen, ["id": id, "mode": "rewrite", "feedback": fb, "base": script, "apply": true])
            rewriteText = ""
            studio.say("交给后台改了，改好稿子会更新")
        } catch { studio.say(error.localizedDescription) }
    }

    /// 选的文件：视频先抽出声音（小很多），再上传、识别、放进这期、开做
    private func importFile(_ url: URL) async {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
        do { try FileManager.default.copyItem(at: url, to: tmp) } catch { studio.say("文件读不出来"); return }
        var src = tmp
        if let t = UTType(filenameExtension: url.pathExtension), t.conforms(to: .movie) {
            busy = "从视频里抽声音…"
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            if let ex = AVAssetExportSession(asset: AVURLAsset(url: tmp), presetName: AVAssetExportPresetAppleM4A) {
                do { try await ex.export(to: out, as: .m4a); src = out } catch { busy = nil; studio.say("视频里的声音抽不出来"); return }
            }
        }
        await useRecording(src, name: url.deletingPathExtension().lastPathComponent + "." + src.pathExtension)
    }

    private func useRecording(_ url: URL, name: String) async {
        do {
            try await studio.submitRecording(id: id, url: url, name: name, revoice: ep.versions > 0 && !ep.stale, store.backend) { busy = $0 }
            busy = nil
            studio.say("录音放好了，开始做片")
            await load(); await studio.load(store.backend)
        } catch {
            busy = nil
            studio.say(error.localizedDescription)
        }
    }
}

// MARK: 改稿：全屏写，自动存；定稿

struct ScriptEditor: View {
    var id: String
    @State var script: String
    var ok: Bool
    var onDone: () async -> Void
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var saved = true
    @State private var saving = false
    @State private var confirmOK = false
    @FocusState private var focus: Bool
    private var studio: Studio { .shared }

    var body: some View {
        NavigationStack {
            TextEditor(text: $script)
                .font(.system(size: 18))
                .lineSpacing(7)
                .focused($focus)
                .padding(.horizontal, 14)
                .scrollContentBackground(.hidden)
                .background(T.bg)
                .onChange(of: script) { _, _ in saved = false }
                .task(id: script) {
                    // 停笔 1.5 秒自动存
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if !saved { await save() }
                }
                .navigationTitle(saved ? "稿子 · 已存" : "稿子 · 没存")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { Task { if !saved { await save() }; await onDone(); dismiss() } }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ok ? "已定稿" : "定稿") { confirmOK = true }.fontWeight(.semibold)
                            .accessibilityIdentifier("script-ok")
                    }
                }
                .confirmationDialog("这版就是定稿？后面照它录音、做片", isPresented: $confirmOK, titleVisibility: .visible) {
                    Button("定稿") { Task { await finalize() } }
                    Button("取消", role: .cancel) {}
                }
        }
        .interactiveDismissDisabled(!saved)
    }

    private func save() async {
        guard !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        saving = true; defer { saving = false }
        do { _ = try await store.backend.post(SV.save, ["id": id, "script": script]); saved = true }
        catch { studio.say(error.localizedDescription) }
    }

    private func finalize() async {
        do {
            _ = try await store.backend.post(SV.save, ["id": id, "script": script, "script_ok": true])
            saved = true
            studio.say("定稿了，下一步录音或 AI 配音")
            await onDone()
            dismiss()
        } catch { studio.say(error.localizedDescription) }
    }
}

// MARK: 提词器 + 录音

struct Recorder: View {
    var script: String
    var onUse: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rec: AVAudioRecorder?
    @State private var url: URL?
    @State private var recording = false
    @State private var elapsed: Double = 0
    @State private var player: AVAudioPlayer?
    @State private var denied = false
    @State private var size: CGFloat = 26

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    Text(script).font(.system(size: size, weight: .medium)).lineSpacing(size * 0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 22).padding(.vertical, 18)
                }
                VStack(spacing: 14) {
                    Text(denied ? "没有麦克风权限：到「设置 → AI 小镇」里打开" : (recording ? "录音中 \(SV.mmss(elapsed))" : (url != nil ? "录好了 \(SV.mmss(elapsed))，可以回听" : "点红键开始录")))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(recording ? .red : T.sub)
                    HStack(spacing: 34) {
                        Button { player?.stop(); player = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }; player?.play() } label: {
                            Image(systemName: "play.fill").font(.title2).frame(width: 56, height: 56).background(Color(.tertiarySystemFill), in: Circle())
                        }
                        .disabled(url == nil || recording)
                        Button { Task { await toggle() } } label: {
                            ZStack {
                                Circle().stroke(Color(.systemGray3), lineWidth: 4).frame(width: 78, height: 78)
                                RoundedRectangle(cornerRadius: recording ? 8 : 32, style: .continuous).fill(.red)
                                    .frame(width: recording ? 32 : 64, height: recording ? 32 : 64)
                                    .animation(Motion.spring, value: recording)
                            }
                        }
                        .accessibilityIdentifier("rec-toggle")
                        Button { if let url { onUse(url); dismiss() } } label: {
                            Image(systemName: "arrow.up").font(.title2.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 56, height: 56).background(url == nil || recording ? Color(.systemGray3) : .blue, in: Circle())
                        }
                        .disabled(url == nil || recording)
                    }
                    Text("右边的箭头：用这段录音开做").font(.caption).foregroundStyle(T.faint)
                }
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
            .navigationTitle("提词器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { rec?.stop(); dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu { Button("字大一点") { size = min(40, size + 3) }; Button("字小一点") { size = max(18, size - 3) } } label: { Image(systemName: "textformat.size") }
                }
            }
            .task(id: recording) {
                while recording && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    elapsed = rec?.currentTime ?? elapsed
                }
            }
        }
        .interactiveDismissDisabled(recording)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func toggle() async {
        if recording { rec?.stop(); recording = false; return }
        guard await AVAudioApplication.requestRecordPermission() else { denied = true; return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? s.setActive(true)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("录音-\(Int(Date().timeIntervalSince1970)).m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000]
        guard let r = try? AVAudioRecorder(url: u, settings: settings) else { return }
        r.record(); rec = r; url = u; elapsed = 0; recording = true
    }
}
