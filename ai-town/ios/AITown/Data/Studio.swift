import AVFoundation
import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: 短视频工作台（2026-11-23）
// 网关把 Studio 上的写稿后台（:8836）挂在 /api/sv/*，成片和封面挂在 /sv/f/*，手机版成片挂在 /sv/m/*。

enum SV {
    static let feed = "/api/sv/review/feed"
    static let topics = "/api/sv/mytopics"
    static func topic(_ id: String) -> String { "/api/sv/mytopic/\(id)" }
    static let save = "/api/sv/mytopic"
    static let new = "/api/sv/mytopic/new"
    static let note = "/api/sv/mytopic/note"
    static let revise = "/api/sv/mytopic/revise"
    static let restyle = "/api/sv/mytopic/restyle"
    static let make = "/api/sv/mytopic/make"
    static let rebgm = "/api/sv/mytopic/rebgm"
    static let gen = "/api/sv/mytopic/gen"
    static let aivoice = "/api/sv/mytopic/aivoice"
    static let voices = "/api/sv/voices"
    static let modelCfg = "/api/sv/modelcfg"
    static func job(_ id: String) -> String { "/api/sv/job/\(id)" }
    static func upload(_ name: String) -> String { "/api/sv/upload?name=\(enc(name))" }
    static let intake = "/api/sv/audio/intake"
    static let assign = "/api/sv/audio/assign"
    static func audioFile(_ tok: String) -> String { "/api/sv/audiofile/\(tok)" }
    /// 在家放原片，出门放手机版
    static func video(_ out: String, lan: Bool) -> String { (lan ? "/sv/f/" : "/sv/m/") + enc(out) }
    static func file(_ rel: String) -> String { "/sv/f/" + rel.split(separator: "/").map { enc(String($0)) }.joined(separator: "/") }
    static func cover(_ style: String) -> String { "/sv/f/style_covers/\(enc(style)).jpg" }
    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
    }
    static func mmss(_ t: Double) -> String { let s = Int(max(0, t)); return "\(s / 60):" + String(format: "%02d", s % 60) }
}

struct SVNote: Identifiable, Hashable {
    var id: String
    var t: Double
    var text: String
    var sent: Bool
    init(_ j: JSON) {
        id = j["cid"].str; t = j["t"].num; text = j["text"].str; sent = j["sent"].exists && !j["sent"].str.isEmpty
    }
}

struct SVVersion: Identifiable, Hashable {
    var id: String { task }
    var task: String
    var version: Int
    var out: String
    var poster: String
    var doneAt: Date?
    var notes: [SVNote]
    var newNotes: Int { notes.filter { !$0.sent }.count }
    init(_ j: JSON) {
        task = j["task"].str; version = max(1, j["version"].int); out = j["out"].str; poster = j["poster"].str
        doneAt = j["done_at"].date; notes = j["notes"].array.map(SVNote.init).sorted { $0.t < $1.t }
    }
}

/// 正在做的那一版
struct SVRun: Hashable {
    var state: String
    var stage: Int
    var phase: String
    var version: Int
    var queue: Int
    var note: String
    init?(_ j: JSON) {
        guard j.exists, j["state"].str == "run" else { return nil }
        state = j["state"].str; stage = j["stage"].int; phase = j["phase"].str; version = max(1, j["version"].int); queue = j["queue"].int; note = j["note"].str
    }
    var text: String {
        if phase == "aivoice" { return note.isEmpty ? "AI 配音中" : "AI 配音中 · \(note)" }
        if queue > 0 { return "排队做片，前面还有 \(queue - 1) 期" }
        switch stage {
        case 1: return "对齐配音"
        case 2: return "在设计画面"
        case 3: return "在渲染"
        case 4: return "在交付"
        default: return "在做片"
        }
    }
    /// 0…1，给进度条
    var progress: Double {
        if phase == "aivoice" { return 0.08 }
        if queue > 0 { return 0.12 }
        return [0, 0.2, 0.5, 0.82, 0.95, 1][min(5, max(0, stage))]
    }
}

/// 出过片的一期（审片用）
struct SVItem: Identifiable, Hashable {
    var id: String
    var no: Int
    var title: String
    var published: Bool
    var finalV: Int
    var publishedAt: Double
    var style: String
    var styleName: String
    var stale: Bool
    var running: SVRun?
    var versions: [SVVersion]
    init(_ j: JSON) {
        id = j["id"].str; no = j["no"].int; title = j["title"].str; published = j["published"].exists && j["published"].num > 0
        finalV = j["final_v"].int; publishedAt = j["published"].num
        style = j["style"].str; styleName = j["style_name"].str; stale = j["stale"].bool
        running = SVRun(j["running"]); versions = j["versions"].array.map(SVVersion.init)
    }
    var latest: SVVersion? { versions.last }
    /// 定稿的是第几版（11-23 起 App 定稿只记版本；以前标「已发布」的，算发布前出的最后一版）；0 = 还没定
    var decided: Int {
        if finalV > 0 { return finalV }
        guard publishedAt > 0 else { return 0 }
        return versions.filter { ($0.doneAt?.timeIntervalSince1970 ?? 0) <= publishedAt + 60 }.map(\.version).max() ?? 0
    }
    /// 等你看：下一版没在做，且最新一版还没定稿（定稿后又出了新版，照样回到刷片）
    var waiting: Bool { running == nil && (latest?.version ?? 0) > decided }
}

struct SVStyle: Identifiable, Hashable {
    var id: String
    var name: String
    var desc: String
    var pick: String
    var cover: Bool
    init(_ j: JSON) { id = j["id"].str; name = j["name"].str; desc = j["desc"].str; pick = j["pick"].str; cover = j["cover"].bool }
}

struct SVModelOption: Identifiable, Hashable {
    var id: String
    var label: String
    var desc: String
    init(_ j: JSON) { id = j["id"].str; label = j["label"].str; desc = j["desc"].str }
}

/// 工作台里的一期
struct SVEpisode: Identifiable, Hashable {
    var id: String
    var no: Int
    var title: String
    var scriptOK: Bool
    var hasScript: Bool
    var hasAudio: Bool
    var audioFresh: Bool
    var versions: Int
    var stale: Bool
    var published: Bool
    var finalV: Int
    var publishedAt: Double
    var lastAt: Double
    var dropped: Bool
    var fromBoss: Bool
    var addedAt: Double
    var scriptEdited: Bool
    var run: SVRun?
    init(_ j: JSON) {
        id = j["id"].str; no = j["no"].int; title = j["titles"][0].string ?? j["heading"].str
        scriptOK = j["script_ok"].bool; hasScript = j["has_script"].bool; hasAudio = j["has_audio"].bool
        audioFresh = j["audio_fresh"].exists ? j["audio_fresh"].bool : j["has_audio"].bool
        versions = j["n_versions"].int; stale = j["stale"].bool
        published = j["published"].exists && j["published"].num > 0; dropped = j["decision"].str == "drop"
        finalV = j["final_v"].int; publishedAt = j["published"].num; lastAt = j["last_at"].num
        fromBoss = j["from_boss"].bool || !j["idea"].str.isEmpty; addedAt = j["added_at"].num
        scriptEdited = j["script_edited"].exists && j["script_edited"].num > 0
        run = SVRun(j["task"])
    }
    /// 和网页工作台同一套：1 思路 2 改稿 3 配音 4 做片 5 看片
    var stage: Int {
        if run != nil { return 4 }
        if versions > 0 && !stale { return 5 }
        if scriptOK { return (stale ? audioFresh : hasAudio) ? 4 : 3 }
        return hasScript ? 2 : 1
    }
    /// 最新一版已经定稿（定稿≠已发布；定了照样能重新配音、换包装、改一版）
    var settled: Bool {
        guard versions > 0, !stale else { return false }
        if finalV > 0 { return finalV >= versions }
        return publishedAt > 0 && publishedAt + 60 >= lastAt
    }
    var next: String {
        if let run { return stage == 5 ? "在出下一版" : run.text }
        if stage == 5 && settled { return finalV > 0 ? "第 \(finalV) 版定稿了" : "已定稿" }
        if stale {
            switch stage { case 4: return "新稿配好音了，等开做"; case 3: return "出片后改了稿，等你重新录音或 AI 配音"; case 2: return "出片后改了稿，等你定稿"; default: break }
        }
        switch stage {
        case 5: return "等你看片、写意见"
        case 4: return "配好音了，等开做"
        case 3: return "稿子定了，等你录音或 AI 配音"
        case 2: return scriptEdited ? "你改过，还没定稿" : "初稿写好了，等你改"
        default: return "还没有稿子"
        }
    }
    var waiting: Bool { !dropped && run == nil && (stage == 2 || stage == 3 || stage == 4 || (stage == 5 && !settled)) }
    var doing: Bool { !dropped && run != nil }
    var tone: Tone { run != nil ? .work : (stage == 5 ? .wait : (stage >= 2 ? .wait : .calm)) }
}

@MainActor
@Observable
final class Studio {
    static let shared = Studio()
    var items: [SVItem] = []
    var styles: [SVStyle] = []
    var episodes: [SVEpisode] = []
    var research: [(title: String, step: String)] = []
    var producerModel: String = ""
    var producerModelLabel: String = ""
    var producerModels: [SVModelOption] = []
    var unconfigured = false
    var loaded = false
    var error: String?
    /// 最近一次提示（底部浮出）
    var toast: String?

    /// 短视频自动化后端（:8836）是否已配置且有实际内容；未连接或为空时在 StudioView 隐藏空壳入口
    var isAvailable: Bool {
        !unconfigured && (!items.isEmpty || !episodes.isEmpty || !research.isEmpty || !producerModels.isEmpty)
    }

    var toReview: [SVItem] { items.filter(\.waiting) }
    var waiting: [SVEpisode] {
        episodes.filter(\.waiting).sorted { a, b in
            if a.fromBoss != b.fromBoss { return a.fromBoss }
            if a.stage != b.stage { return a.stage > b.stage }
            return a.addedAt > b.addedAt
        }
    }
    var doing: [SVEpisode] { episodes.filter(\.doing) }
    /// 定稿了、没在做新版的（首页最底下）
    var settled: [SVEpisode] { episodes.filter { !$0.dropped && $0.run == nil && $0.stage == 5 && $0.settled } }

    func load(_ b: Backend) async {
        guard !b.isDemo else { loaded = true; return }
        async let f = try? b.get(SV.feed)
        async let t = try? b.get(SV.topics)
        async let m = try? b.get(SV.modelCfg)
        let (feed, topics, modelCfg) = await (f, t, m)
        let isUnconf = (feed?["unconfigured"].bool == true) || (topics?["unconfigured"].bool == true)
        unconfigured = isUnconf
        if let feed {
            let n = feed["items"].array.map(SVItem.init)
            if n != items { items = n }
            let s = feed["styles"].array.map(SVStyle.init)
            if s != styles { styles = s }
        }
        if let topics {
            let n = topics["episodes"].array.map(SVEpisode.init)
            if n != episodes { episodes = n }
            research = topics["writing"]["research"].array.map { ($0["title"].str, $0["step"].str) }
        }
        if let modelCfg {
            let mid = modelCfg["model"].str
            if !mid.isEmpty { producerModel = mid }
            let lbl = modelCfg["label"].str
            if !lbl.isEmpty { producerModelLabel = lbl }
            let opts = modelCfg["options"].array.map(SVModelOption.init)
            if !opts.isEmpty && opts != producerModels { producerModels = opts }
        }
        error = (!isUnconf && feed == nil && topics == nil) ? "工作台连不上" : nil
        loaded = true
    }

    func setProducerModel(_ id: String, _ b: Backend) async {
        guard id != producerModel else { return }
        let oldId = producerModel, oldLabel = producerModelLabel
        producerModel = id
        if let opt = producerModels.first(where: { $0.id == id }) { producerModelLabel = opt.label }
        do {
            let r = try await b.post(SV.modelCfg, ["model": id])
            let lbl = r["label"].str
            if !lbl.isEmpty { producerModelLabel = lbl }
            say("视频制作模型已切为 \(producerModelLabel)（下一条做片生效）")
        } catch {
            producerModel = oldId
            producerModelLabel = oldLabel
            say("切换失败：\(error.localizedDescription)")
        }
    }

    func say(_ s: String) {
        toast = s
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toast == s { self.toast = nil }
        }
    }

    /// 等后台任务（配音、识别录音）做完
    func wait(job: String, _ b: Backend, every: Double = 2.5, progress: ((String) -> Void)? = nil) async throws -> JSON {
        while true {
            try await Task.sleep(nanoseconds: UInt64(every * 1_000_000_000))
            let j = try await b.get(SV.job(job))
            if j["state"].str == "run" {
                if let n = j["steps"][0]["note"].string, !n.isEmpty { progress?(n) }
                continue
            }
            if j["state"].str == "error" { throw BackendError.other(j["error"].string ?? "没成") }
            return j["result"]
        }
    }
}

extension Store {
    func loadStudio() async { await Studio.shared.load(backend) }
}

extension Studio {
    /// 录音 → 上传 → 识别 → 放进这期 → 开做。出过片的带 revoice：换人声重做，画面沿用上一版
    func submitRecording(id: String, url: URL, name: String, revoice: Bool, bgm: String? = nil, _ b: Backend, progress: @escaping (String) -> Void) async throws {
        guard let data = try? Data(contentsOf: url) else { throw BackendError.other("录音读不出来") }
        progress("上传录音（\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))）…")
        let up = try await b.upload(SV.upload(name), data: data, contentType: "application/octet-stream")
        let tok = up["token"].str
        progress("在听你录的…")
        let j = try await b.post(SV.intake, ["token": tok, "id": id])
        let r = try await wait(job: j["job"].str, b, every: 2)
        _ = try await b.post(SV.assign, ["id": id, "token": tok, "name": name, "heard": r["heard"].str, "dur": r["dur"].num])
        progress("放好了，开始做片…")
        var body: [String: Any] = ["id": id]
        if revoice { body["revoice"] = true; body["force"] = true }
        if let bgm { body["bgm"] = bgm }
        _ = try await b.post(SV.make, body)
    }
}

// MARK: 带登录令牌的图片（封面、模板封面）

@MainActor
final class SVImages {
    static let shared = SVImages()
    private let cache = NSCache<NSString, UIImage>()
    func load(_ path: String, _ b: Backend, width: CGFloat = 540) async -> UIImage? {
        let key = (width == 540 ? path : path + "@\(Int(width))") as NSString
        if let i = cache.object(forKey: key) { return i }
        let url = await b.fileURL(path)
        var req = URLRequest(url: url)
        if let t = b.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: d) else { return nil }
        let small = img.preparingThumbnail(of: CGSize(width: width, height: width * img.size.height / max(1, img.size.width))) ?? img
        cache.setObject(small, forKey: key)
        return small
    }
}

struct SVImage: View {
    var path: String
    /// 看大图时要清楚一点（封面全屏看）
    var width: CGFloat = 540
    @Environment(Store.self) private var store
    @State private var img: UIImage?
    var body: some View {
        Color(.tertiarySystemFill)
            .overlay {
                if let img { Image(uiImage: img).resizable().scaledToFill().transition(.opacity) }
            }
            .clipped()
            .task(id: path) {
            guard !path.isEmpty else { return }
            let i = await SVImages.shared.load(path, store.backend, width: width)
            withAnimation(.easeOut(duration: 0.2)) { img = i }
        }
    }
}

/// 带令牌的播放器条目
@MainActor
func svPlayerItem(_ path: String, _ b: Backend) async -> AVPlayerItem {
    let url = await b.fileURL(path)
    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(b.token ?? "")"]])
    return AVPlayerItem(asset: asset)
}
