import AVFoundation
import SwiftUI

// MARK: 换声音 / 换配乐重做一版（11-23 老板：一键换成自己的豆包声音、别的 AI 声音或自己录，配乐也能换）
// 只换配乐：后台重混音轨，几秒钟出新一版，画面和口播不动
// 换声音：按新声音重新对齐字幕和卡点，画面沿用上一版，大约半小时

struct VoiceBGMSheet: View {
    var item: SVItem
    var version: SVVersion
    /// 选了「自己录」：关掉面板去提词器（带上配乐的选择）
    var onRecord: (String?) -> Void
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [(id: String, name: String)] = []
    @State private var voice = "keep"
    @State private var bgm = "keep"
    @State private var current = ""
    @State private var busy: String?
    @State private var trying: String?
    @State private var player: AVPlayer?
    @State private var audio: AVAudioPlayer?
    @State private var fallback = false
    private var studio: Studio { .shared }
    /// 配乐库从写稿后台读（factory/bgm/pool.json），加歌不用改 App
    @State private var bgms: [(file: String, name: String)] = []
    static let mine = "豆包B"   // 老板 11-22 用豆包复刻训的本人声音

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("保持现在的声音", current.isEmpty ? "不换" : current, tag: "keep", sel: $voice)
                    row("我的声音（豆包复刻）", "AI 照稿子念，用你自己的声音", tag: Self.mine, sel: $voice, preview: { tryVoice(Self.mine) })
                    row("自己录", "打开提词器，录完用你的人声重做", tag: "record", sel: $voice)
                    ForEach(voices.filter { $0.id != Self.mine && $0.id != "muki" }, id: \.id) { v in
                        row(v.name.replacingOccurrences(of: "豆包 · ", with: ""), "AI 声音", tag: v.id, sel: $voice, preview: { tryVoice(v.id) })
                    }
                } header: { Text("声音") }

                Section {
                    row("保持现在的配乐", "不换", tag: "keep", sel: $bgm)
                    ForEach(bgms, id: \.file) { b in
                        row(b.name, "", tag: b.file, sel: $bgm, preview: { tryBGM(b.file) })
                    }
                } header: { Text("配乐") } footer: { Text("配乐库里的 \(bgms.count) 首，点右边的播放键能先听一段；不换的话每期从库里随机抽一首") }

                Section {
                    Button { Task { await go() } } label: {
                        Label(primary, systemImage: "arrow.triangle.2.circlepath").font(.body.weight(.semibold))
                    }
                    .disabled(busy != nil || (voice == "keep" && bgm == "keep"))
                    .accessibilityIdentifier("vb-go")
                } footer: { Text(explain) }

                if let busy {
                    Section { HStack(spacing: 10) { ProgressView(); Text(busy).font(.subheadline).foregroundStyle(T.sub) } }
                }
            }
            .navigationTitle("换声音、配乐 · 第 \(item.no) 期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { player?.pause(); audio?.stop(); dismiss() } } }
            .alert("这一版只换配乐会出错", isPresented: $fallback) {
                Button("整条重做（画面沿用，带上新配乐）") { Task { await remakeWithBGM() } }
                Button("取消", role: .cancel) {}
            } message: { Text("这一版的声音里不只口播、音效、配乐三样，没法直接换配乐。可以整条重做一版，大约半小时。") }
        }
        .presentationDetents([.large])
        .task { await load() }
    }

    private var primary: String {
        switch (voice, bgm) {
        case ("keep", "keep"): return "选一个要换的"
        case ("keep", _): return "只换配乐，马上出新一版"
        case ("record", _): return "去提词器录音"
        default: return "换成「\(name(voice))」重做一版"
        }
    }
    private var explain: String {
        if voice == "keep" { return bgm == "keep" ? "只换配乐：几秒钟出新一版，画面和口播都不动。换声音：按新声音重新对齐字幕和卡点，画面沿用上一版，大约半小时。" : "画面和口播都不动，只把配乐换掉，几秒钟出新一版。" }
        return "按新声音重新对齐字幕和卡点，画面、包装沿用上一版，大约半小时，做好会出现在刷片里。"
    }
    private func name(_ id: String) -> String {
        if id == Self.mine { return "我的豆包声音" }
        return voices.first { $0.id == id }?.name.replacingOccurrences(of: "豆包 · ", with: "") ?? id
    }

    private func row(_ title: String, _ sub: String, tag: String, sel: Binding<String>, preview: (() -> Void)? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: sel.wrappedValue == tag ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(sel.wrappedValue == tag ? Color.blue : Color(.tertiaryLabel))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(T.sub) }
            }
            Spacer()
            if let preview {
                Button(action: preview) {
                    if trying == tag { ProgressView() } else { Image(systemName: "play.circle").font(.title2) }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("试听")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { sel.wrappedValue = tag } }
    }

    private func load() async {
        let b = store.backend
        async let v = try? b.get(SV.voices)
        async let d = try? b.get(SV.topic(item.id))
        async let g = try? b.get("/api/sv/bgms")
        let (vj, dj, gj) = await (v, d, g)
        bgms = (gj?["items"].array ?? []).map { ($0["file"].str, $0["name"].str) }
        voices = (vj?["items"].array ?? []).map { ($0["id"].str, $0["name"].str) }
        let an = dj?["audio_name"].str ?? ""
        current = an.isEmpty ? "" : "现在：" + an.replacingOccurrences(of: "豆包 · 豆包B", with: "我的豆包声音").replacingOccurrences(of: "豆包 · ", with: "")
    }

    /// 试听这个声音念这期开头 3 句
    private func tryVoice(_ id: String) {
        guard trying == nil else { return }
        trying = id
        Task {
            defer { trying = nil }
            do {
                let r = try await store.backend.post(SV.aivoice, ["id": item.id, "voice": id, "preview": true])
                let res = try await studio.wait(job: r["job"].str, store.backend)
                let it = await svPlayerItem(SV.audioFile(res["token"].str), store.backend)
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                audio?.stop(); player?.pause()
                let p = AVPlayer(playerItem: it); player = p; p.play()
            } catch { studio.say(error.localizedDescription) }
        }
    }

    /// 试听配乐最有劲的 20 秒
    private func tryBGM(_ f: String) {
        guard trying == nil else { return }
        trying = f
        Task {
            defer { trying = nil }
            let url = await store.backend.fileURL("/sv/bgm/" + SV.enc(f))
            var req = URLRequest(url: url)
            if let t = store.backend.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
            guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 else { studio.say("试听没拿到"); return }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            player?.pause(); audio?.stop()
            audio = try? AVAudioPlayer(data: d); audio?.play()
        }
    }

    private func go() async {
        if item.running != nil && voice != "keep" { studio.say("这期正在做下一版，做完再换声音；只换配乐现在就能换"); return }
        player?.pause(); audio?.stop()
        let b = store.backend
        let pickBGM: String? = bgm == "keep" ? nil : bgm
        if voice == "record" { dismiss(); onRecord(pickBGM); return }
        if voice == "keep", let pickBGM {
            busy = "正在换配乐…"
            do {
                let r = try await b.post(SV.rebgm, ["id": item.id, "task": version.task, "bgm": pickBGM])
                let res = try await studio.wait(job: r["job"].str, b, every: 1.5) { busy = $0 }
                busy = nil
                studio.say("配乐换好了，出了第 \(res["version"].int) 版")
                await studio.load(b)
                dismiss()
            } catch {
                busy = nil
                if error.localizedDescription.contains("整条重做") { fallback = true } else { studio.say(error.localizedDescription) }
            }
            return
        }
        // 换 AI 声音（可带配乐）：配完自动重做，画面沿用
        busy = "交给后台配音…"
        do {
            var body: [String: Any] = ["id": item.id, "voice": voice, "ai": true, "revoice": true, "force": true]
            if let pickBGM { body["bgm"] = pickBGM }
            _ = try await b.post(SV.make, body)
            busy = nil
            studio.say("用「\(name(voice))」重新配音了，配完自动重做")
            await studio.load(b)
            dismiss()
        } catch { busy = nil; studio.say(error.localizedDescription) }
    }

    private func remakeWithBGM() async {
        guard bgm != "keep" else { return }
        do {
            _ = try await store.backend.post(SV.make, ["id": item.id, "bgm": bgm, "force": true])
            studio.say("整条重做了，带上新配乐")
            await studio.load(store.backend)
            dismiss()
        } catch { studio.say(error.localizedDescription) }
    }
}
