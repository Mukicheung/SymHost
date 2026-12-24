import Foundation

/// 演示模式：不联网，用 App 里打包的通用软件开发合成数据（Resources/Demo/demo_*.json）完整体验全部页面。
/// 派活、接着聊这些操作也会模拟执行：先排队，几秒后开跑，再过几秒完成，方便体验进度与完成提醒。
final class DemoBackend: Backend {
    let isDemo = true
    var routeName: String { "演示数据" }
    var baseURL: URL { URL(string: "http://127.0.0.1:8886")! }
    var token: String? { nil }

    private let dir: URL?
    private var cache: [String: JSON] = [:]
    private var fakeJobs: [[String: Any]] = []
    private var fakeClaude: [[String: Any]] = []
    private var pausedOverride: Bool?
    private var decided: [String: String] = [:]
    private var toggles: [String: Bool] = [:]
    private let lock = NSLock()
    /// 测试里把模拟执行时间压短
    private let speed: Double = ProcessInfo.processInfo.environment["AT_DEMO_FAST"] == "1" ? 0.4 : 1

    static let fixture = !(ProcessInfo.processInfo.environment["AT_FIXTURE_DIR"] ?? "").isEmpty

    init() {
        if let p = ProcessInfo.processInfo.environment["AT_FIXTURE_DIR"], !p.isEmpty {
            dir = URL(fileURLWithPath: p)
        } else {
            dir = nil
        }
    }

    private func load(_ name: String) -> JSON {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[name] { return c }
        var url: URL?
        if let dir {
            let u = dir.appendingPathComponent(name + ".json")
            if FileManager.default.fileExists(atPath: u.path) { url = u }
        }
        if url == nil { url = Bundle.main.url(forResource: "demo_" + name, withExtension: "json") }
        let j = url.flatMap { try? Data(contentsOf: $0) }.map(JSON.parse) ?? .null
        cache[name] = j
        return j
    }

    private func file(for path: String) -> String? {
        let p = path.split(separator: "?").first.map(String.init) ?? path
        switch p {
        case API.town: return "town"
        case API.live: return "live"
        case API.tickets: return "tickets"
        case API.capabilities: return "capabilities"
        case API.projects: return "projects"
        case API.schedule: return "schedule"
        case API.dispatchState: return "hub_state"
        case API.sessions: return "sessions_list"
        case "/api/sessions/detail": return "session_detail"
        case API.claudeProjects: return "claude_projects"
        case API.claudeJobs: return "claude_jobs"
        case "/api/usage": return "usage"
        case API.me: return "me"
        default:
            if p.hasPrefix("/api/dispatch/reports/") { return "report" }
            if p.hasPrefix("/api/claude/jobs/") { return "claude_job" }
            return nil
        }
    }

    private static func demoReviewProjectJSON() -> JSON {
        let updatedISO = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-600))
        return .obj([
            "id": .str("loc_ui_walkthrough"),
            "title": .str("移动端交互走查录屏"),
            "client_name": .str("客户端工程组"),
            "share_token": .str("loc_ui_walkthrough"),
            "status": .str("reviewing"),
            "allow_download": .bool(true),
            "latest_version": .str("V1"),
            "latest_version_id": .str("ver_ui_v1"),
            "latest_duration": .num(46.0),
            "latest_file_size": .num(14_680_064),
            "poster_url": .str(""),
            "version_count": .num(1),
            "uploading_version": .str(""),
            "open_comment_count": .num(2),
            "total_comment_count": .num(2),
            "all_open_comment_count": .num(2),
            "all_total_comment_count": .num(2),
            "updated_at": .str(updatedISO),
        ])
    }

    func get(_ path: String) async throws -> JSON {
        try await Task.sleep(nanoseconds: 120_000_000)
        if path.hasPrefix("/api/sv/") {
            return .obj([
                "ok": .bool(true),
                "unconfigured": .bool(true),
                "items": .arr([]),
                "styles": .arr([]),
                "episodes": .arr([]),
            ])
        }
        if path.hasPrefix("/api/agy-native/conversations") {
            let now = Date()
            let iso = ISO8601DateFormatter()
            return .obj([
                "ok": .bool(true),
                "models": .arr([
                    .obj(["id": .str("MODEL_PLACEHOLDER_M437"), "label": .str("Gemini 4 Carbon (Medium)")]),
                    .obj(["id": .str("MODEL_PLACEHOLDER_M427"), "label": .str("Gemini 4 Carbon (High)")]),
                    .obj(["id": .str("MODEL_PLACEHOLDER_M532"), "label": .str("Gemini 4 Neon (High)")]),
                    .obj(["id": .str("MODEL_PLACEHOLDER_M533"), "label": .str("Gemini 4 Neon (Medium)")]),
                    .obj(["id": .str("MODEL_PLACEHOLDER_M526"), "label": .str("Gemini 4 Hydrogen (Medium)")]),
                ]),
                "conversations": .arr([
                    .obj([
                        "id": .str("1067c60d-d9f8-4e4d-ab97-de421ec8d9d4"),
                        "title": .str("REST API 分页与缓存重构"),
                        "summary": .str("游标分页查询重构、细粒度缓存失效钩子与并发边界单测"),
                        "focus": .str("正在运行并发翻页边界与缓存一致性集成测试"),
                        "stepDone": .num(4),
                        "stepTotal": .num(5),
                        "running": .bool(true),
                        "pinned": .bool(true),
                        "archived": .bool(false),
                        "updatedAt": .str(iso.string(from: now)),
                    ]),
                    .obj([
                        "id": .str("68d49ecc-ee38-4cad-a12e-2ec71064a901"),
                        "title": .str("深色主题组件库样式适配"),
                        "summary": .str("已完成 18 个通用表单与浮层控件对比度及键盘焦点态校验"),
                        "running": .bool(false),
                        "answered": .bool(true),
                        "pinned": .bool(false),
                        "archived": .bool(false),
                        "updatedAt": .str(iso.string(from: now.addingTimeInterval(-420))),
                    ]),
                    .obj([
                        "id": .str("d543f7a5-12b5-4a78-a686-4f484ff9d01f"),
                        "title": .str("生成自动化回归测试报告"),
                        "summary": .str("已汇总 142 条接口契约用例结果并输出覆盖率与耗时对比"),
                        "running": .bool(false),
                        "pinned": .bool(false),
                        "archived": .bool(false),
                        "updatedAt": .str(iso.string(from: now.addingTimeInterval(-1800))),
                    ]),
                ]),
            ])
        }
        if path.hasPrefix("/api/agy-native/conversation") {
            return .obj([
                "ok": .bool(true),
                "models": .arr([
                    .obj(["id": .str("MODEL_PLACEHOLDER_M437"), "label": .str("Gemini 4 Carbon (Medium)")]),
                    .obj(["id": .str("MODEL_PLACEHOLDER_M427"), "label": .str("Gemini 4 Carbon (High)")]),
                    .obj(["id": .str("MODEL_PLACEHOLDER_M533"), "label": .str("Gemini 4 Neon (Medium)")]),
                ]),
                "conversation": .obj([
                    "id": .str("1067c60d-d9f8-4e4d-ab97-de421ec8d9d4"),
                    "title": .str("REST API 分页与缓存重构"),
                    "running": .bool(true),
                    "activeModel": .str("MODEL_PLACEHOLDER_M437"),
                    "turns": .arr([
                        .obj([
                            "id": .str("u1"),
                            "role": .str("user"),
                            "quotes": .arr([.str("深翻页场景下 OFFSET 扫描行数随页码线性增长")]),
                            "text": .str("把列表查询接口从 OFFSET 分页重构为基于复合索引的游标分页，补齐缓存失效逻辑，并跑通全部回归单测。"),
                            "images": .arr([]),
                        ]),
                        .obj([
                            "id": .str("a1"),
                            "role": .str("assistant"),
                            "exploredFiles": .arr([
                                .obj(["name": .str("pagination.ts"), "path": .str("~/Projects/api-gateway/src/routes/pagination.ts")]),
                                .obj(["name": .str("cache_store.ts"), "path": .str("~/Projects/api-gateway/src/cache/cache_store.ts")]),
                            ]),
                            "editedFiles": .arr([
                                .obj([
                                    "name": .str("list_handler.ts"),
                                    "path": .str("~/Projects/api-gateway/src/handlers/list_handler.ts"),
                                    "added": .num(84),
                                    "removed": .num(52),
                                    "diff": .str("+ export async function listWithCursor(cursor?: string, limit = 25) {\n+   // 基于 (created_at, id) 复合索引游标扫描\n- export async function listWithOffset(page = 1, size = 25)"),
                                ]),
                            ]),
                            "stepsChecklist": .arr([
                                .obj(["status": .str("done"), "title": .str("梳理现有查询执行计划与复合索引覆盖字段")]),
                                .obj(["status": .str("done"), "title": .str("实现 (created_at, id) 双向游标编码与参数校验")]),
                                .obj(["status": .str("done"), "title": .str("接入写入事件驱动的细粒度分片缓存失效钩子")]),
                                .obj(["status": .str("in_progress"), "title": .str("运行并发翻页边界与缓存一致性集成测试")]),
                                .obj(["status": .str("pending"), "title": .str("输出自动化回归测试报告与 P99 延迟对比摘要")]),
                            ]),
                            "liveFocus": .str("正在运行并发翻页边界与缓存一致性集成测试"),
                            "messages": .arr([
                                .obj([
                                    "id": .str("m1"),
                                    "text": .str("已完成游标分页接口与缓存失效逻辑重构：\n\n- **复合键游标翻页**：改用 `(created_at, id)` 稳定排序游标，10 万行测试集下深翻页 P99 延迟由 `148 ms` 降至 `6.4 ms`。\n- **细粒度缓存失效**：在写事务提交后按租户前缀精准失效受影响分片，避免全表清空引发缓存击穿。\n- **跨端实时同步**：移动端发出的指令、代码片段引用与任务状态在桌面客户端上实时同步更新。"),
                                    "thinking": .str("已校验 EXPLAIN ANALYZE 索引扫描路径与空游标边界条件。"),
                                    "images": .arr([]),
                                ]),
                            ]),
                        ]),
                    ]),
                ]),
            ])
        }
        if path.hasPrefix(API.widgetSnapshot) {
            return .obj([
                "ok": .bool(true),
                "runningConvs": .num(1),
                "toReviewCount": .num(1),
                "machinesOnline": .num(2),
                "machinesTotal": .num(2),
                "todayTokens": .num(24_000_000),
                "todayCostUsd": .num(9.5),
                "conversations": .arr([
                    .obj([
                        "id": .str("1067c60d-d9f8-4e4d-ab97-de421ec8d9d4"),
                        "title": .str("REST API 分页与缓存重构"),
                        "running": .bool(true),
                        "focus": .str("正在运行并发翻页边界与缓存一致性集成测试"),
                        "stepDone": .num(4),
                        "stepTotal": .num(5),
                    ]),
                    .obj([
                        "id": .str("68d49ecc-ee38-4cad-a12e-2ec71064a901"),
                        "title": .str("深色主题组件库样式适配"),
                        "running": .bool(false),
                        "answered": .bool(true),
                        "focus": .str("已完成 18 个通用控件对比度与焦点态校验"),
                        "stepDone": .num(4),
                        "stepTotal": .num(4),
                    ]),
                ]),
            ])
        }
        if path.hasPrefix(API.agyBoot) {
            return .obj([
                "ok": .bool(true),
                "lanIpUrl": .str("http://127.0.0.1:8889/"),
                "lanHostUrl": .str("http://localhost:8889/"),
                "wanUrl": .str(""),
                "cookieName": .str("agy_auth"),
                "cookieValue": .str(""),
                "cookieDomain": .str("localhost"),
            ])
        }
        if path.hasPrefix("/api/ff/projects") {
            return .obj([
                "ok": .bool(true),
                "local_mode": .bool(true),
                "review_dir": .str("~/Movies/AITownReview"),
                "media_base": .str(""),
                "projects": .arr([Self.demoReviewProjectJSON()]),
            ])
        }
        if path.hasPrefix("/api/ff/r/") || path.hasPrefix("/api/ff/project/") {
            let iso = ISO8601DateFormatter()
            let now = Date()
            return .obj([
                "ok": .bool(true),
                "local_mode": .bool(true),
                "media_base": .str(""),
                "project": Self.demoReviewProjectJSON(),
                "versions": .arr([
                    .obj([
                        "id": .str("ver_ui_v1"),
                        "label": .str("V1"),
                        "num": .num(1),
                        "status": .str("ready"),
                        "duration": .num(46.0),
                        "width": .num(1920),
                        "height": .num(1080),
                        "fps": .num(30),
                        "file_size": .num(14_680_064),
                        "mp4_url": .str(""),
                        "proxy_mp4_url": .str(""),
                        "poster_url": .str(""),
                        "is_default": .bool(true),
                        "sort_order": .num(0),
                        "created_at": .str(iso.string(from: now.addingTimeInterval(-900))),
                    ]),
                ]),
                "comments": .arr([
                    .obj([
                        "id": .str("cmt_demo_1"),
                        "version_id": .str("ver_ui_v1"),
                        "author": .str("Reviewer"),
                        "timecode_sec": .num(12.0),
                        "body": .str("登录按钮点击后补充加载旋转态，避免弱网下重复触发提交请求"),
                        "attachments": .arr([]),
                        "resolved": .bool(false),
                        "created_at": .str(iso.string(from: now.addingTimeInterval(-720))),
                    ]),
                    .obj([
                        "id": .str("cmt_demo_2"),
                        "version_id": .str("ver_ui_v1"),
                        "author": .str("Reviewer"),
                        "timecode_sec": .num(28.0),
                        "body": .str("列表下拉刷新动画过渡调整为弹簧曲线，收起时保持滚动位置稳定"),
                        "attachments": .arr([]),
                        "resolved": .bool(false),
                        "created_at": .str(iso.string(from: now.addingTimeInterval(-540))),
                    ]),
                ]),
            ])
        }
        guard let name = file(for: path) else { throw BackendError.http(404, "演示里没有这一页") }
        var j = load(name)
        if name == "hub_state" { j = patchHub(j) }
        if name == "claude_jobs" { j = patchClaude(j) }
        if name == "claude_job" {
            let id = String(path.split(separator: "/").last ?? "")
            if let f = patchClaude(load("claude_jobs")).array.first(where: { $0["id"].str == id }) {
                var o = f.object
                o["result"] = .str("演示：后台任务已完成。真实连接模式下此处展示最新一条回复全文。")
                return .obj(o)
            }
        }
        return j
    }

    private func phase(_ created: Date) -> String {
        let t = Date().timeIntervalSince(created) / speed
        if t < 3 { return "queued" }
        if t < 9 { return "running" }
        return "done"
    }

    private func patchHub(_ j: JSON) -> JSON {
        var o = j.object
        if let p = pausedOverride {
            o["paused"] = .bool(p)
            o["hub_state"] = .str(p ? "paused" : "running")
        }
        lock.lock(); let jobs = fakeJobs; lock.unlock()
        var queue = j["jobs"].array.filter { decided[$0["id"].str] == nil }
        var running = j["running"].array
        var reports = j["reports"].array
        var today = j["today"].object
        for f in jobs {
            let created = f["created"] as! Date
            let risk = f["risk"] as! String
            let id = f["id"] as! String
            let base: [String: Any] = ["id": id, "title": f["title"]!, "kind": f["kind"]!, "kind_name": f["kind_name"]!, "risk": risk,
                                       "created_at": ISO8601DateFormatter().string(from: created)]
            if risk == "approval" {
                if decided[id] == nil {
                    var b = base; b["status"] = "awaiting_approval"; b["run_id"] = NSNull()
                    queue.insert(JSON(any: b), at: 0)
                }
                continue
            }
            switch phase(created) {
            case "queued":
                var b = base; b["status"] = "queued"; b["run_id"] = NSNull()
                queue.insert(JSON(any: b), at: 0)
            case "running":
                running.insert(JSON(any: ["run_id": "r-" + id, "title": f["title"]!, "kind_name": f["kind_name"]!, "status": "running",
                                          "machine_name": "Dev Workstation", "account_label": "默认账号",
                                          "started_at": ISO8601DateFormatter().string(from: created.addingTimeInterval(3 * speed))]), at: 0)
            default:
                reports.insert(JSON(any: ["run_id": "r-" + id, "title": f["title"]!, "kind_name": f["kind_name"]!, "status": "done",
                                          "finished_at": ISO8601DateFormatter().string(from: created.addingTimeInterval(9 * speed)),
                                          "duration_s": 6, "cost_usd": 0.42, "error": NSNull()]), at: 0)
                today["done"] = .num((today["done"]?.num ?? 0) + 1)
            }
            today["dispatched"] = .num((today["dispatched"]?.num ?? 0) + 1)
        }
        o["jobs"] = .arr(queue)
        o["running"] = .arr(running)
        o["reports"] = .arr(reports)
        o["today"] = .obj(today)
        for key in ["accounts", "machines", "kinds"] {
            o[key] = .arr(j[key].array.map { e in
                guard let v = toggles[key + ":" + e["id"].str] else { return e }
                var m = e.object; m["enabled"] = .bool(v); return .obj(m)
            })
        }
        return .obj(o)
    }

    private func patchClaude(_ j: JSON) -> JSON {
        lock.lock(); let jobs = fakeClaude; lock.unlock()
        var list = j.array
        for f in jobs {
            let created = f["created"] as! Date
            let ph = phase(created)
            var o = f
            o.removeValue(forKey: "created")
            o["started"] = created.timeIntervalSince1970 * 1000
            o["status"] = ph == "done" ? "done" : "running"
            if ph == "done" {
                o["finished"] = created.addingTimeInterval(9 * speed).timeIntervalSince1970 * 1000
                o["cost_usd"] = 0.31
                o["turns"] = 6
                o["result_head"] = "演示：任务执行完成，摘要展示在此处。"
            }
            list.insert(JSON(any: o), at: 0)
        }
        return .arr(list)
    }

    func post(_ path: String, _ body: [String: Any]) async throws -> JSON {
        try await Task.sleep(nanoseconds: 350_000_000)
        if path == API.ttsPrepare {
            let raw = (body["text"] as? String) ?? "演示语音播报"
            let s1 = String(raw.prefix(48))
            let s2 = raw.count > 48 ? String(raw.dropFirst(48).prefix(80)) : ""
            var arr: [JSON] = [
                .obj(["index": .num(0), "text": .str(s1), "key": .str("demo_seg_0"), "cached": .bool(true), "url": .str("/api/tts/audio/demo_seg_0.m4a")])
            ]
            if !s2.isEmpty {
                arr.append(.obj(["index": .num(1), "text": .str(s2), "key": .str("demo_seg_1"), "cached": .bool(true), "url": .str("/api/tts/audio/demo_seg_1.m4a")]))
            }
            return .obj(["ok": .bool(true), "voice": .str("default-female"), "engine": .str("system"), "totalChars": .num(Double(raw.count)), "segments": .arr(arr)])
        }
        if path.hasPrefix("/api/agy-native/") {
            return .obj(["ok": .bool(true), "id": .str((body["id"] as? String) ?? "1067c60d-d9f8-4e4d-ab97-de421ec8d9d4")])
        }
        if path.hasPrefix("/api/ff/") {
            return .obj(["ok": .bool(true), "message": .str("演示模式已模拟操作")])
        }
        let id = String(Int(Date().timeIntervalSince1970 * 1000) % 1_000_000)
        switch path {
        case API.dispatchJobs:
            let kind = body["kind"] as? String ?? "research"
            let k = load("hub_state")["kinds"].array.first { $0["id"].str == kind }
            let risk = k?["risk"].str ?? "auto"
            lock.withLock {
                fakeJobs.append(["id": id, "title": body["title"] ?? "", "kind": kind, "kind_name": k?["name"].str ?? kind, "risk": risk, "created": Date()])
            }
            return JSON(any: ["ok": true, "id": id, "status": risk == "approval" ? "awaiting_approval" : "queued"])
        case API.pause: pausedOverride = true; return JSON(any: ["ok": true])
        case API.resume: pausedOverride = false; return JSON(any: ["ok": true])
        case API.toggle:
            let t = (body["type"] as? String ?? "") + "s:" + (body["id"] as? String ?? "")
            toggles[t] = body["enabled"] as? Bool ?? true
            return JSON(any: ["ok": true])
        case API.claudeNew, API.claudeResume:
            lock.withLock {
                fakeClaude.append(["id": "c" + id, "machine": body["machine"] ?? "local", "cwd": body["cwd"] ?? "~/Projects",
                                   "mode": body["mode"] ?? "read", "prompt_head": String((body["prompt"] as? String ?? "").prefix(60)),
                                   "sid": body["sid"] ?? "demo-" + id, "created": Date()])
            }
            return JSON(any: ["ok": true, "id": "c" + id])
        default:
            let parts = path.split(separator: "/").map(String.init)
            if parts.count >= 5, parts[2] == "dispatch", parts[3] == "jobs" {
                decided[parts[4]] = parts.last
            }
            return JSON(any: ["ok": true])
        }
    }

    func stream(_ path: String) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                guard path.contains("sid="), !Self.fixture else { return }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                let msg: [String: Any] = ["t": Date().timeIntervalSince1970 * 1000, "side": false, "id": "demo-live-1", "role": "assistant",
                                          "text": "（演示）实时流式推送：后台会话继续执行时，新增回复会自动追加在底部。"]
                cont.yield(SSEEvent(event: "msgs", data: JSON(any: ["key": "demo", "msgs": [msg]])))
                while !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000_000) }
                cont.finish()
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    func webURL(_ query: String) async -> URL {
        URL(string: "about:blank")!
    }

    var isLAN: Bool { false }
    func fileURL(_ path: String) async -> URL { URL(string: "https://example.invalid" + path) ?? URL(string: "https://example.invalid")! }
    func upload(_ path: String, data: Data, contentType: String) async throws -> JSON { throw BackendError.other("演示模式不能传文件") }
    func fetchAudio(_ path: String, body: [String: Any]?) async throws -> Data {
        try await Task.sleep(nanoseconds: 120_000_000)
        return Self.makeSilentWav(seconds: 2.2)
    }

    private static func makeSilentWav(seconds: Double) -> Data {
        let sampleRate: UInt32 = 16000
        let numSamples = UInt32(Double(sampleRate) * seconds)
        let dataSize = numSamples * 2
        let fileSize = 36 + dataSize
        var d = Data(capacity: Int(44 + dataSize))
        d.append(contentsOf: "RIFF".utf8)
        withUnsafeBytes(of: fileSize.littleEndian) { d.append(contentsOf: $0) }
        d.append(contentsOf: "WAVEfmt ".utf8)
        withUnsafeBytes(of: UInt32(16).littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: sampleRate.littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: (sampleRate * 2).littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(2).littleEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(16).littleEndian) { d.append(contentsOf: $0) }
        d.append(contentsOf: "data".utf8)
        withUnsafeBytes(of: dataSize.littleEndian) { d.append(contentsOf: $0) }
        d.append(Data(count: Int(dataSize)))
        return d
    }
}
