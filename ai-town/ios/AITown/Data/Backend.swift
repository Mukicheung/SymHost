import Foundation

/// 后端出口（配套 macOS 本地网关 ai-town-gate，默认端口 :8886，支持局域网与公网反向代理自动切换）。
/// 所有请求都要登录令牌；演示模式用打包进 App 的假数据走同一套接口。
enum API {
    static let ping = "/api/app/ping"
    static let login = "/api/app/login"
    static let logout = "/api/app/logout"
    static let me = "/api/app/me"
    static let appOTA = "/api/app/ota"

    static let town = "/api/town"
    static let live = "/api/live"
    static let tickets = "/api/tickets"
    static let capabilities = "/api/capabilities"
    static let projects = "/api/projects"
    static let schedule = "/api/schedule"

    static let dispatchState = "/api/dispatch/state"
    static func report(_ id: String) -> String { "/api/dispatch/reports/\(id)" }
    static let dispatchJobs = "/api/dispatch/jobs"
    static func job(_ id: String, _ action: String) -> String { "/api/dispatch/jobs/\(id)/\(action)" }
    static func stopRun(_ id: String) -> String { "/api/dispatch/runs/\(id)/stop" }
    static let pause = "/api/dispatch/pause"
    static let resume = "/api/dispatch/resume"
    static let toggle = "/api/dispatch/toggle"

    static let sessions = "/api/sessions/list"
    static let agyBoot = "/api/agy/boot"
    static let widgetSnapshot = "/api/widget/snapshot"
    static let agyNativeList = "/api/agy-native/conversations"
    static func agyNativeListURL(all: Bool = true, rev: String = "") -> String {
        var comps = URLComponents()
        comps.path = "/api/agy-native/conversations"
        var items: [URLQueryItem] = []
        if all { items.append(URLQueryItem(name: "all", value: "1")) }
        if !rev.isEmpty { items.append(URLQueryItem(name: "rev", value: rev)) }
        if !items.isEmpty { comps.queryItems = items }
        return comps.string ?? "/api/agy-native/conversations?all=1"
    }
    static func agyNativeDetail(_ id: String, rev: String = "", markRead: Bool = false) -> String {
        var comps = URLComponents()
        comps.path = "/api/agy-native/conversation"
        var items = [URLQueryItem(name: "id", value: id)]
        if !rev.isEmpty { items.append(URLQueryItem(name: "rev", value: rev)) }
        if markRead { items.append(URLQueryItem(name: "markRead", value: "1")) }
        comps.queryItems = items
        return comps.string ?? "/api/agy-native/conversation?id=\(id)"
    }
    static let agyNativeRead = "/api/agy-native/read"
    static func agyNativeFile(path: String, startLine: Int = 0, endLine: Int = 0) -> String {
        var comps = URLComponents()
        comps.path = "/api/agy-native/file"
        var items = [URLQueryItem(name: "p", value: path)]
        if startLine > 0 { items.append(URLQueryItem(name: "s", value: "\(startLine)")) }
        if endLine > 0 { items.append(URLQueryItem(name: "e", value: "\(endLine)")) }
        comps.queryItems = items
        return comps.string ?? "/api/agy-native/file"
    }
    static let agyNativeSend = "/api/agy-native/send"
    static let agyNativeStop = "/api/agy-native/stop"
    static let agyNativeAnnotate = "/api/agy-native/annotate"
    static func agyNativeTranscribe(ext: String = "m4a", convId: String? = nil, preText: String = "") -> String {
        var comps = URLComponents()
        comps.path = "/api/agy-native/transcribe"
        var items = [URLQueryItem(name: "ext", value: ext)]
        if let cid = convId, !cid.isEmpty {
            items.append(URLQueryItem(name: "cid", value: cid))
        }
        let cleanPre = String(preText.suffix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPre.isEmpty {
            items.append(URLQueryItem(name: "pre", value: cleanPre))
        }
        comps.queryItems = items
        return comps.string ?? "/api/agy-native/transcribe?ext=\(ext)"
    }
    static func session(_ m: String, _ sid: String, agent: String? = nil, limit: Int = 400) -> String {
        var s = "/api/sessions/detail?m=\(m)&sid=\(sid)&limit=\(limit)"
        if let agent { s += "&agent=\(agent)" }
        return s
    }
    static func stream(_ m: String?, _ sid: String?) -> String {
        guard let m, let sid else { return "/api/sessions/stream" }
        return "/api/sessions/stream?m=\(m)&sid=\(sid)"
    }

    static let claudeProjects = "/api/claude/projects"
    static let claudeNew = "/api/claude/new"
    static let claudeResume = "/api/claude/resume"
    static let claudeJobs = "/api/claude/jobs"
    static func claudeJob(_ id: String) -> String { "/api/claude/jobs/\(id)" }
    static func claudeStop(_ id: String) -> String { "/api/claude/jobs/\(id)/stop" }

    static func localImg(_ rawPath: String, width: Int = 1280) -> String {
        var comps = URLComponents()
        comps.path = "/api/local-img"
        var items = [URLQueryItem(name: "p", value: rawPath)]
        if width > 0 { items.append(URLQueryItem(name: "w", value: "\(width)")) }
        comps.queryItems = items
        return comps.string ?? "/api/local-img"
    }
    static func localVideoThumb(_ rawPath: String) -> String {
        var comps = URLComponents()
        comps.path = "/api/local-video-thumb"
        comps.queryItems = [URLQueryItem(name: "p", value: rawPath)]
        return comps.string ?? "/api/local-video-thumb"
    }
    static func localVideo(_ rawPath: String, token: String? = nil, mobile: Bool = false) -> String {
        var comps = URLComponents()
        comps.path = "/api/local-video"
        var items = [URLQueryItem(name: "p", value: rawPath)]
        if mobile { items.append(URLQueryItem(name: "mobile", value: "1")) }
        if let token, !token.isEmpty { items.append(URLQueryItem(name: "auth", value: token)) }
        comps.queryItems = items
        return comps.string ?? "/api/local-video"
    }
    static func chatUpload(ext: String = "jpg") -> String { "/api/chat/upload?ext=\(ext)" }
    static func asr(ext: String = "m4a") -> String { "/api/asr?ext=\(ext)" }
    static let ttsVoices = "/api/tts/voices"
    static let ttsPrepare = "/api/tts/prepare"
    static let ttsSpeak = "/api/tts/speak"
    static func ttsAudio(_ key: String) -> String { "/api/tts/audio/\(key).m4a" }

    static let usage = "/api/usage?days=93"
}

enum BackendError: LocalizedError {
    case unauthorized
    case http(Int, String)
    case offline
    case other(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "登录过期了，重新输一次密码"
        case .http(let c, let m): return m.isEmpty ? "服务器回了 \(c)" : m
        case .offline: return "连不上小镇，检查一下网络"
        case .other(let m): return m
        }
    }
}

struct SSEEvent {
    var event: String
    var data: JSON
}

protocol Backend: AnyObject {
    var isDemo: Bool { get }
    /// 现在走的线路，给设置页显示
    var routeName: String { get }
    var baseURL: URL { get }
    var token: String? { get }
    func get(_ path: String) async throws -> JSON
    func post(_ path: String, _ body: [String: Any]) async throws -> JSON
    func stream(_ path: String) -> AsyncThrowingStream<SSEEvent, Error>
    /// 网页（全景小镇）用的地址和登录 cookie
    func webURL(_ query: String) async -> URL
    /// 短视频：成片、封面这类文件的完整地址（先选好线路）
    func fileURL(_ path: String) async -> URL
    /// 家里局域网（放原片）还是公网（放手机版）
    var isLAN: Bool { get }
    /// 传文件（录音），原样作为请求体
    func upload(_ path: String, data: Data, contentType: String) async throws -> JSON
    /// 拉取语音播报音频流（支持局域网与公网网关无缝自动切换）
    func fetchAudio(_ path: String, body: [String: Any]?) async throws -> Data
}

// MARK: - 真服务器

final class LiveBackend: Backend {
    #if targetEnvironment(simulator)
    static var lan: URL? { URL(string: "http://127.0.0.1:8886") }
    #else
    static var lan: URL? {
        let raw = (UserDefaults.standard.string(forKey: "lanServer") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        return URL(string: "http://" + raw)
    }
    #endif
    /// 默认网关地址（未填服务器时回退本机 :8886）
    static let defaultPublic = URL(string: "http://127.0.0.1:8886")!

    let publicURL: URL
    private(set) var token: String?
    private var onLAN: Bool?
    private var checkedAt = Date.distantPast
    let isDemo = false

    init(publicURL: URL, token: String?) {
        self.publicURL = publicURL
        self.token = token
    }

    var baseURL: URL {
        if onLAN == true, let lanURL = Self.lan {
            return lanURL
        }
        return publicURL
    }
    var routeName: String { onLAN == true ? "局域网直连" : (onLAN == false ? "主网关" : "检测中") }

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private lazy var probe: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 1.5
        c.timeoutIntervalForResource = 2
        return URLSession(configuration: c)
    }()

    /// 每分钟最多探测一次：配置了局域网地址且可达时优先走局域网
    func chooseRoute(force: Bool = false) async {
        if ProcessInfo.processInfo.environment["AT_FORCE_PUBLIC"] == "1" { onLAN = false; checkedAt = Date(); return }
        guard let lanURL = Self.lan, lanURL != publicURL else {
            onLAN = false
            checkedAt = Date()
            return
        }
        if !force, onLAN != nil, Date().timeIntervalSince(checkedAt) < 60 { return }
        var req = URLRequest(url: lanURL.appendingPathComponent("api/app/ping"))
        req.timeoutInterval = 1.5
        let ok: Bool
        if let (_, r) = try? await probe.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 { ok = true } else { ok = false }
        onLAN = ok
        checkedAt = Date()
    }

    func setToken(_ t: String?) { token = t }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> JSON {
        await chooseRoute()
        do {
            return try await send(path, method: method, body: body)
        } catch BackendError.offline where onLAN == true {
            // 刚离开家：换公网再试一次
            onLAN = false
            checkedAt = Date()
            return try await send(path, method: method, body: body)
        }
    }

    private func send(_ path: String, method: String, body: Data?) async throws -> JSON {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw BackendError.other("地址不对") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw BackendError.offline
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = await Task.detached(priority: .userInitiated) { JSON.parse(data) }.value
        if code == 401 { throw BackendError.unauthorized }
        if code >= 400 { throw BackendError.http(code, json["error"].str) }
        return json
    }

    func get(_ path: String) async throws -> JSON { try await request(path) }

    func post(_ path: String, _ body: [String: Any]) async throws -> JSON {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await request(path, method: "POST", body: data)
    }

    func login(password: String, device: String) async throws -> String {
        await chooseRoute(force: true)
        let j: JSON
        do {
            j = try await post(API.login, ["password": password, "device": device])
        } catch BackendError.unauthorized {
            // 登录接口的 401 是密码错，不是「登录过期」
            throw BackendError.other("密码不对")
        }
        guard let t = j["token"].string, !t.isEmpty else { throw BackendError.other(j["error"].string ?? "密码不对") }
        token = t
        return t
    }

    func stream(_ path: String) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                await self.chooseRoute()
                guard let url = URL(string: path, relativeTo: self.baseURL) else { cont.finish(); return }
                var req = URLRequest(url: url)
                req.timeoutInterval = 60
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                if let t = self.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
                do {
                    let (bytes, resp) = try await self.session.bytes(for: req)
                    if (resp as? HTTPURLResponse)?.statusCode == 401 { throw BackendError.unauthorized }
                    var event = "message"
                    var buf = ""
                    for try await line in bytes.lines {
                        if line.hasPrefix("event:") {
                            event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            buf += line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                            // bytes.lines 会吞掉空行，所以 data 行一到就发
                            cont.yield(SSEEvent(event: event, data: JSON.parse(Data(buf.utf8))))
                            buf = ""
                            event = "message"
                        }
                    }
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    var isLAN: Bool { onLAN == true }

    func fileURL(_ path: String) async -> URL {
        await chooseRoute()
        return URL(string: path, relativeTo: baseURL)?.absoluteURL ?? baseURL
    }

    func upload(_ path: String, data: Data, contentType: String) async throws -> JSON {
        await chooseRoute()
        guard let url = URL(string: path, relativeTo: baseURL) else { throw BackendError.other("地址不对") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let d: Data
        let r: URLResponse
        do { (d, r) = try await session.upload(for: req, from: data) } catch { throw BackendError.offline }
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        let json = JSON.parse(d)
        if code == 401 { throw BackendError.unauthorized }
        if code >= 400 { throw BackendError.http(code, json["error"].str) }
        return json
    }

    func webURL(_ query: String) async -> URL {
        await chooseRoute()
        var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        c.path = "/"
        c.query = query.isEmpty ? nil : query
        return c.url!
    }

    func fetchAudio(_ path: String, body: [String: Any]? = nil) async throws -> Data {
        await chooseRoute()
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        do {
            return try await sendRawAudio(path, body: payload)
        } catch BackendError.offline where onLAN == true {
            onLAN = false
            checkedAt = Date()
            return try await sendRawAudio(path, body: payload)
        }
    }

    private func sendRawAudio(_ path: String, body: Data?) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw BackendError.other("音频地址不对") }
        var req = URLRequest(url: url)
        req.httpMethod = body == nil ? "GET" : "POST"
        req.timeoutInterval = 90
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw BackendError.offline
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw BackendError.unauthorized }
        if code >= 400 {
            let errJson = JSON.parse(data)
            throw BackendError.http(code, errJson["error"].str.isEmpty ? "语音合成服务繁忙" : errJson["error"].str)
        }
        guard data.count > 200 else { throw BackendError.other("返回的语音数据为空") }
        return data
    }
}
