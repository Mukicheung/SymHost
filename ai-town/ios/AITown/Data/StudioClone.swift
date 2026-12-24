import Foundation
import Photos
import SwiftUI

// MARK: 解析复刻 + 封面
// 解析：贴抖音 / 小红书 / B 站链接 → 后台下载、转逐字稿、拆封面版式、拆画面和包装
// 复刻：照原片开一期（内容和讲法照原片、句子用自己的口吻），包装照原片；做出来能存为我们的包装模板
// 封面：这期素材图或成片画面当底图，套封面版式，出抖音竖版和小红书 3:4 两张

extension SV {
    static let cloneList = "/api/sv/clone/list"
    static func clone(_ id: String) -> String { "/api/sv/clone/\(id)" }
    static let cloneParse = "/api/sv/clone/parse"
    static let cloneMake = "/api/sv/clone/make"
    static let cloneSaveStyle = "/api/sv/clone/save_style"
    static let cloneSaveCover = "/api/sv/clone/save_cover"
    static let cloneDelete = "/api/sv/clone/delete"
    static let coverTemplates = "/api/sv/cover/templates"
    static func coverBG(_ task: String) -> String { "/api/sv/cover/bg/\(task)" }
    static func coverTopic(_ id: String) -> String { "/api/sv/cover/topic/\(id)" }
    static let coverMake = "/api/sv/cover/make"
    static let coverAuto = "/api/sv/cover/auto"
    static let coverParse = "/api/sv/cover/parse"
    static let coverUse = "/api/sv/cover/use"
    static let coverTplDelete = "/api/sv/cover/tpl_delete"
}

/// 一条解析
struct SVClone: Identifiable, Hashable {
    var id: String
    var platform: String
    var state: String
    var step: Int
    var steps: [String]
    var error: String
    var note: String
    var title: String
    var author: String
    var url: String
    var input: String
    var dur: Double
    var likes: Int
    var chars: Int
    var tid: String
    var styleID: String
    var styleSaved: Bool
    var newJob: String
    var parsed: Bool
    var made: Bool
    var makeError: String
    var cover: String
    var sheet: String
    var coverTpl: SVCoverTpl?
    var coverErr: String
    var transcript: String
    var tplName: String
    var tplDesc: String
    var rules: [String]
    var learn: [String]
    var hookType: String
    var hookFirst: String
    var verdict: String

    init(_ j: JSON) {
        id = j["id"].str; platform = j["platform"].str; state = j["state"].str; step = j["step"].int
        steps = j["steps"].array.map(\.str); error = j["error"].str; note = j["note"].str
        let m = j["meta"]
        title = m["title"].str; author = m["author"].str; url = m["url"].str; input = j["input"].str; dur = m["dur"].num
        likes = m["stat"]["digg_count"].int + m["stat"]["like_count"].int
        chars = j["chars"].int; tid = j["tid"].str; styleID = j["style_id"].str; styleSaved = j["style_saved"].bool
        newJob = j["new_job"].str; makeError = j["make_error"].str
        parsed = j["parsed"].bool; made = j["made"].bool
        cover = j["cover"].str; sheet = j["sheet"].str
        coverTpl = j["cover_tpl"].exists ? SVCoverTpl(j["cover_tpl"]) : nil
        coverErr = j["cover_err"].str
        transcript = j["transcript"].str
        tplName = j["template"]["name"].str; tplDesc = j["template"]["desc"].str
        rules = j["template"]["rules"].array.map(\.str)
        learn = j["learn"].array.map(\.str)
        hookType = j["hook"]["type"].str; hookFirst = j["hook"]["first3s"].str
        verdict = j["verdict"]["why"].str
    }
    var platName: String { ["douyin": "抖音", "xhs": "小红书", "bili": "B 站"][platform] ?? platform }
    var running: Bool { state == "run" }
    var progressText: String {
        if state == "error" { return "没解析成：\(error)" }
        if running {
            let s = steps.indices.contains(step) ? steps[step] : "解析中"
            return "\(step + 1)/\(steps.count) \(s)" + (note.isEmpty || note.hasPrefix(s) ? "" : " · \(note)")
        }
        if made { return "已交给做片，做好出现在刷片里" }
        if !tid.isEmpty { return "已复刻成一期" }
        if !newJob.isEmpty { return makeError.isEmpty ? "在照它写新一期…" : "复刻没开成：\(makeError)" }
        return "解析好了" + (chars > 0 ? " · 逐字稿 \(chars) 字" : "")
    }
}

/// 封面版式（模板）
struct SVCoverTpl: Identifiable, Hashable {
    var id: String
    var name: String
    var desc: String
    var source: String
    var preview: String
    var builtin: Bool
    var saved: Bool
    init(_ j: JSON) {
        id = j["id"].str; name = j["name"].str; desc = j["desc"].str; source = j["source"].str
        preview = j["preview"].str; builtin = j["builtin"].bool; saved = !j["saved"].exists || j["saved"].bool
    }
}

/// 封面底图候选
struct SVCoverBG: Identifiable, Hashable {
    var id: String
    var kind: String
    var thumb: String
    var name: String
    init(_ j: JSON) { id = j["id"].str; kind = j["kind"].str; thumb = j["thumb"].str; name = j["name"].str }
}

/// 出好的一张封面（两个比例）
struct SVCover: Identifiable, Hashable {
    var tall: String    // 抖音竖版 9:16
    var xhs: String     // 小红书 3:4
    var tpl: String
    var title: String
    var bg: String
    var why: String
    var id: String { tall }
    init?(_ j: JSON) {
        guard j["9:16"].exists else { return nil }
        tall = j["9:16"].str; xhs = j["3:4"].str; tpl = j["tpl"].str; title = j["title"].str; bg = j["bg"].str; why = j["why"].str
    }
}

extension Studio {
    /// 把服务器上的图（原尺寸）存进相册
    func saveImages(_ paths: [String], _ b: Backend) async throws {
        let st = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard st == .authorized || st == .limited else { throw BackendError.other("没有存相册的权限：到「设置 → AI 小镇 → 照片」里打开") }
        var files: [URL] = []
        for p in paths where !p.isEmpty {
            var req = URLRequest(url: await b.fileURL(SV.file(p)))
            req.timeoutInterval = 120
            if let t = b.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
            let (d, r) = try await URLSession.shared.data(for: req)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw BackendError.other("封面没下载下来") }
            let f = FileManager.default.temporaryDirectory.appendingPathComponent((p as NSString).lastPathComponent)
            try d.write(to: f); files.append(f)
        }
        try await PHPhotoLibrary.shared().performChanges {
            for f in files { PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: f, options: nil) }
        }
        for f in files { try? FileManager.default.removeItem(at: f) }
    }
}
