import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - 横屏成片审片 API 契约

enum FFAPI {
    static let customBaseKey = "aitown.review.baseURL"
    static let authorNameKey = "aitown.review.author"

    static var configuredMediaBase: String {
        let env = (ProcessInfo.processInfo.environment["AITOWN_REVIEW_URL"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !env.isEmpty { return env }
        return (UserDefaults.standard.string(forKey: customBaseKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var defaultMediaBase: String {
        configuredMediaBase
    }

    static var defaultAuthor: String {
        let saved = (UserDefaults.standard.string(forKey: authorNameKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.isEmpty ? "审片员" : saved
    }

    static func projects(fresh: Bool = false) -> String {
        fresh ? "/api/ff/projects?fresh=1" : "/api/ff/projects"
    }

    static func detail(_ shareToken: String) -> String {
        "/api/ff/r/\(enc(shareToken))"
    }

    static func comments(_ shareToken: String) -> String {
        "/api/ff/r/\(enc(shareToken))/comments"
    }

    static func uploadAttachment(_ shareToken: String) -> String {
        "/api/ff/r/\(enc(shareToken))/attachments/upload"
    }

    static func initAttachment(_ shareToken: String) -> String {
        "/api/ff/r/\(enc(shareToken))/attachments/init"
    }

    static func chunkAttachment(_ shareToken: String, _ attId: String) -> String {
        "/api/ff/r/\(enc(shareToken))/attachments/\(enc(attId))/chunk"
    }

    static func updateComment(_ shareToken: String, _ commentId: String) -> String {
        "/api/ff/r/\(enc(shareToken))/comments/\(enc(commentId))/update"
    }

    static func deleteComment(_ shareToken: String, _ commentId: String) -> String {
        "/api/ff/r/\(enc(shareToken))/comments/\(enc(commentId))/delete"
    }

    static func approve(_ shareToken: String) -> String {
        "/api/ff/r/\(enc(shareToken))/approve"
    }

    static func syncPR(_ shareToken: String) -> String {
        "/api/ff/r/\(enc(shareToken))/sync-pr"
    }

    static let initDir = "/api/ff/init-dir"

    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
    }

    /// 将相对路径（如 `/media/.../poster.jpg`）与 `media_base` 拼成完整 URL；未配置任何审片源时安全返回 nil
    static func resolveMediaURL(_ raw: String, mediaBase: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") {
            return URL(string: trimmed)
        }
        let baseRaw = mediaBase.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = baseRaw.isEmpty ? defaultMediaBase : baseRaw
        let base = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { return nil }
        let path = trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
        return URL(string: base + path)
    }

    /// 专业审片时间码格式：`01:24`（>= 1 小时显示 `1:02:05`）
    static func formatTimecode(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "00:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - 数据模型

struct FFProject: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var clientName: String
    var shareToken: String
    var status: String
    var allowDownload: Bool
    var latestVersion: String
    var latestVersionId: String
    var latestDuration: Double
    var latestFileSize: Int64
    var posterURL: String
    var versionCount: Int
    var uploadingVersion: String
    var openCommentCount: Int
    var totalCommentCount: Int
    var allOpenCommentCount: Int
    var allTotalCommentCount: Int
    var updatedAt: Date?
    var mediaBase: String

    init(_ j: JSON, mediaBase: String) {
        self.id = j["id"].str
        self.title = j["title"].str.isEmpty ? "未命名成片" : j["title"].str
        self.clientName = j["client_name"].str
        self.shareToken = j["share_token"].str
        self.status = j["status"].str
        self.allowDownload = j["allow_download"].bool
        self.latestVersion = j["latest_version"].str
        self.latestVersionId = j["latest_version_id"].str
        self.latestDuration = max(0, j["latest_duration"].num)
        self.latestFileSize = Int64(max(0, j["latest_file_size"].num))
        self.posterURL = j["poster_url"].str
        self.versionCount = max(0, j["version_count"].int)
        self.uploadingVersion = j["uploading_version"].str.trimmingCharacters(in: .whitespacesAndNewlines)
        self.openCommentCount = max(0, j["open_comment_count"].int)
        self.totalCommentCount = max(0, j["total_comment_count"].int)
        self.allOpenCommentCount = max(self.openCommentCount, j["all_open_comment_count"].int)
        self.allTotalCommentCount = max(self.totalCommentCount, j["all_total_comment_count"].int)
        self.updatedAt = j["updated_at"].date
        self.mediaBase = mediaBase.isEmpty ? FFAPI.defaultMediaBase : mediaBase
    }

    var isApproved: Bool {
        status.lowercased() == "approved"
    }

    var isUploadingNewVersion: Bool {
        !uploadingVersion.isEmpty
    }

    /// 真正需要老板审阅的状态：未定稿、且当前最新版本尚未提待改意见（已提意见的旧版属于「待修改」，等新版本上传后再变回待审阅）
    var needsBossReview: Bool {
        !isApproved && openCommentCount == 0
    }

    var resolvedPosterURL: URL? {
        FFAPI.resolveMediaURL(posterURL, mediaBase: mediaBase)
    }

    var shareWebURL: URL? {
        let base = mediaBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty, !shareToken.isEmpty else { return nil }
        return URL(string: "\(base)/r/\(shareToken)")
    }
}

struct FFVersion: Identifiable, Hashable, Sendable {
    var id: String
    var label: String
    var num: Int
    var status: String
    var duration: Double
    var width: Int
    var height: Int
    var fps: Double
    var fileSize: Int64
    var mp4URL: String
    var proxyMP4URL: String
    var proxyWidth: Int
    var proxyHeight: Int
    var proxyFileSize: Int64
    var posterURL: String
    var isDefault: Bool
    var sortOrder: Int
    var createdAt: Date?
    var mediaBase: String

    init(_ j: JSON, mediaBase: String) {
        self.id = j["id"].str
        self.label = j["label"].str
        self.num = max(1, j["num"].int)
        self.status = j["status"].str
        self.duration = max(0, j["duration"].num)
        self.width = max(0, j["width"].int)
        self.height = max(0, j["height"].int)
        let rawFPS = j["fps"].num
        self.fps = rawFPS > 1 ? rawFPS : 25.0
        self.fileSize = Int64(max(0, j["file_size"].num))
        self.mp4URL = j["mp4_url"].str
        self.proxyMP4URL = j["proxy_mp4_url"].str
        self.proxyWidth = max(0, j["proxy_width"].int)
        self.proxyHeight = max(0, j["proxy_height"].int)
        self.proxyFileSize = Int64(max(0, j["proxy_file_size"].num))
        self.posterURL = j["poster_url"].str
        self.isDefault = j["is_default"].bool
        self.sortOrder = j["sort_order"].int
        self.createdAt = j["created_at"].date
        self.mediaBase = mediaBase.isEmpty ? FFAPI.defaultMediaBase : mediaBase
    }

    var displayLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "V\(num)" : trimmed
    }

    var resolvedMP4URL: URL? {
        FFAPI.resolveMediaURL(mp4URL, mediaBase: mediaBase)
    }

    var resolvedProxyURL: URL? {
        FFAPI.resolveMediaURL(proxyMP4URL, mediaBase: mediaBase)
    }

    var resolvedPosterURL: URL? {
        FFAPI.resolveMediaURL(posterURL, mediaBase: mediaBase)
    }

    var hasProxy: Bool { resolvedProxyURL != nil }
    var hasOriginal: Bool { resolvedMP4URL != nil }

    var originalShortBadge: String {
        if width >= 3200 || height >= 1800 { return "4K" }
        if width >= 2400 || height >= 1350 { return "2.5K" }
        return "原画"
    }

    var originalFullTitle: String {
        if width >= 3200 || height >= 1800 { return "4K 原画" }
        if width > 0 && height > 0 { return "\(height)P 原画" }
        return "4K 原画"
    }

    var proxyFullTitle: String {
        if proxyHeight > 0 { return "\(proxyHeight)P 流畅" }
        return "1080P 流畅"
    }
}

struct FFAttachment: Identifiable, Hashable, Sendable {
    var id: String
    var kind: String // "image" | "video"
    var filename: String
    var mimeType: String
    var fileSize: Int64
    var width: Int
    var height: Int
    var duration: Double
    var url: String
    var thumbURL: String
    var mediaBase: String

    var isVideo: Bool { kind.lowercased() == "video" }

    var resolvedURL: URL? {
        FFAPI.resolveMediaURL(url, mediaBase: mediaBase)
    }

    var resolvedThumbURL: URL? {
        FFAPI.resolveMediaURL(thumbURL.isEmpty ? url : thumbURL, mediaBase: mediaBase)
    }

    init(
        id: String,
        kind: String,
        filename: String,
        mimeType: String,
        fileSize: Int64 = 0,
        width: Int = 0,
        height: Int = 0,
        duration: Double = 0,
        url: String = "",
        thumbURL: String = "",
        mediaBase: String = FFAPI.defaultMediaBase
    ) {
        self.id = id
        self.kind = kind
        self.filename = filename
        self.mimeType = mimeType
        self.fileSize = fileSize
        self.width = width
        self.height = height
        self.duration = duration
        self.url = url
        self.thumbURL = thumbURL
        self.mediaBase = mediaBase
    }

    init(_ j: JSON, mediaBase: String = FFAPI.defaultMediaBase) {
        self.id = j["id"].str
        self.kind = j["kind"].str.isEmpty ? "image" : j["kind"].str
        self.filename = j["filename"].str
        self.mimeType = j["mime_type"].str
        self.fileSize = Int64(max(0, j["file_size"].num))
        self.width = max(0, j["width"].int)
        self.height = max(0, j["height"].int)
        self.duration = max(0, j["duration"].num)
        self.url = j["url"].str
        self.thumbURL = j["thumb_url"].str
        self.mediaBase = mediaBase.isEmpty ? FFAPI.defaultMediaBase : mediaBase
    }
}

struct FFComment: Identifiable, Hashable, Sendable {
    var id: String
    var versionId: String
    var author: String
    var timecodeSec: Double
    var body: String
    var attachments: [FFAttachment]
    var resolved: Bool
    var createdAt: Date?

    init(
        id: String,
        versionId: String,
        author: String,
        timecodeSec: Double,
        body: String,
        attachments: [FFAttachment] = [],
        resolved: Bool = false,
        createdAt: Date? = Date()
    ) {
        self.id = id
        self.versionId = versionId
        self.author = author
        self.timecodeSec = max(0, timecodeSec)
        self.body = body
        self.attachments = attachments
        self.resolved = resolved
        self.createdAt = createdAt
    }

    init(_ j: JSON, mediaBase: String = FFAPI.defaultMediaBase) {
        self.id = j["id"].str
        self.versionId = j["version_id"].str
        self.author = j["author"].str.isEmpty ? FFAPI.defaultAuthor : j["author"].str
        self.timecodeSec = max(0, j["timecode_sec"].num)
        self.body = j["body"].str
        self.attachments = j["attachments"].array.map { FFAttachment($0, mediaBase: mediaBase) }.filter { !$0.id.isEmpty }
        self.resolved = j["resolved"].bool
        self.createdAt = j["created_at"].date
    }
}

struct FFProjectDetail: Sendable {
    var mediaBase: String
    var project: FFProject
    var versions: [FFVersion]
    var comments: [FFComment]
}

// MARK: - FinalFinal 数据仓库

@MainActor
@Observable
final class FinalFinalStore {
    static let shared = FinalFinalStore()

    var mediaBase: String = FFAPI.defaultMediaBase
    var reviewDir: String = "~/Movies/AITownReview"
    var projects: [FFProject] = []
    var loaded: Bool = false
    var loading: Bool = false
    var error: String?
    var toast: String?
    var lastSyncMessage: String?
    /// 深链 `aitown://review/<shareToken>` 待打开的项目令牌
    var pendingOpenToken: String?

    var pendingCount: Int {
        projects.filter(\.needsBossReview).count
    }

    var modifyingCount: Int {
        projects.filter { !$0.isApproved && $0.openCommentCount > 0 }.count
    }

    var uploadingCount: Int {
        projects.filter(\.isUploadingNewVersion).count
    }

    private func persistProjectsCache() {
        let arr: [[String: Any]] = projects.map { p in
            [
                "id": p.id,
                "title": p.title,
                "client_name": p.clientName,
                "share_token": p.shareToken,
                "status": p.status,
                "allow_download": p.allowDownload,
                "latest_version": p.latestVersion,
                "latest_version_id": p.latestVersionId,
                "latest_duration": p.latestDuration,
                "latest_file_size": p.latestFileSize,
                "poster_url": p.posterURL,
                "version_count": p.versionCount,
                "uploading_version": p.uploadingVersion,
                "open_comment_count": p.openCommentCount,
                "total_comment_count": p.totalCommentCount,
                "all_open_comment_count": p.allOpenCommentCount,
                "all_total_comment_count": p.allTotalCommentCount,
            ]
        }
        LocalCache.saveJSON(JSON(any: ["ok": true, "media_base": mediaBase, "projects": arr]), key: "ff_projects")
    }

    private init() {
        hydrateFromCache()
    }

    private func hydrateFromCache() {
        guard let cached = LocalCache.loadJSON(key: "ff_projects") else { return }
        let base = cached["media_base"].str.isEmpty ? FFAPI.defaultMediaBase : cached["media_base"].str
        let list = cached["projects"].array.map { FFProject($0, mediaBase: base) }.filter { !$0.shareToken.isEmpty }
        if !list.isEmpty {
            mediaBase = base
            projects = list
            loaded = true
        }
    }

    func loadProjects(_ b: Backend, fresh: Bool = false) async {
        guard !b.isDemo else {
            projects = []
            error = nil
            loaded = true
            return
        }
        loading = true
        defer { loading = false }
        let fallbackBase = FFAPI.configuredMediaBase.isEmpty ? b.baseURL.absoluteString : FFAPI.configuredMediaBase
        do {
            let j = try await b.get(FFAPI.projects(fresh: fresh))
            let rDir = j["review_dir"].str
            if !rDir.isEmpty {
                reviewDir = rDir
            }
            if j["unconfigured"].bool {
                projects = []
                error = nil
                loaded = true
                return
            }
            if j["ok"].exists && !j["ok"].bool {
                let errMsg = j["error"].str
                if errMsg.contains("未配置") {
                    projects = []
                    error = nil
                } else {
                    error = errMsg.isEmpty ? "无法同步横屏审片列表" : errMsg
                }
                loaded = true
                return
            }
            let base = j["media_base"].str.isEmpty ? fallbackBase : j["media_base"].str
            mediaBase = base
            let list = j["projects"].array
                .map { FFProject($0, mediaBase: base) }
                .filter { !$0.shareToken.isEmpty }
            if list != projects {
                projects = list
            }
            LocalCache.saveJSON(j, key: "ff_projects")
            error = nil
            loaded = true
        } catch let BackendError.http(code, msg) where code == 503 || code == 404 || msg.contains("未配置") {
            projects = []
            error = nil
            loaded = true
        } catch {
            self.error = error.localizedDescription
            loaded = true
        }
    }

    func loadDetail(shareToken: String, _ b: Backend) async throws -> FFProjectDetail {
        guard !b.isDemo else {
            throw BackendError.other("演示模式下未配置外部横屏审片服务")
        }
        let j = try await b.get(FFAPI.detail(shareToken))
        if j["ok"].exists && !j["ok"].bool {
            throw BackendError.other(j["error"].str.isEmpty ? "加载成片详情失败" : j["error"].str)
        }
        let base = j["media_base"].str.isEmpty ? mediaBase : j["media_base"].str
        mediaBase = base
        let proj = FFProject(j["project"], mediaBase: base)
        let rawVersions = j["versions"].array.map { FFVersion($0, mediaBase: base) }
        let readyVersions = rawVersions.filter { $0.status.isEmpty || $0.status.lowercased() == "ready" }
        let versions = (readyVersions.isEmpty ? rawVersions : readyVersions)
            .sorted { a, b in
                if a.sortOrder != b.sortOrder { return a.sortOrder < b.sortOrder }
                return a.num < b.num
            }
        let comments = j["comments"].array
            .map { FFComment($0, mediaBase: base) }
            .sorted { a, b in
                if abs(a.timecodeSec - b.timecodeSec) > 0.001 { return a.timecodeSec < b.timecodeSec }
                return (a.createdAt ?? .distantPast) < (b.createdAt ?? .distantPast)
            }
        // 打开详情即刻校准列表卡片的版本与当前版本待改数，消除列表与详情不一致
        if let idx = projects.firstIndex(where: { $0.shareToken == shareToken }),
           let defVer = versions.first(where: { $0.isDefault }) ?? versions.last {
            let curVerComments = comments.filter { $0.versionId == defVer.id || $0.versionId.isEmpty }
            projects[idx].status = proj.status
            projects[idx].latestVersion = defVer.displayLabel
            projects[idx].latestVersionId = defVer.id
            if defVer.duration > 0 { projects[idx].latestDuration = defVer.duration }
            if !defVer.posterURL.isEmpty { projects[idx].posterURL = defVer.posterURL }
            projects[idx].versionCount = versions.count
            projects[idx].openCommentCount = curVerComments.filter { !$0.resolved }.count
            projects[idx].totalCommentCount = curVerComments.count
            projects[idx].allOpenCommentCount = comments.filter { !$0.resolved }.count
            projects[idx].allTotalCommentCount = comments.count
            persistProjectsCache()
        }
        return FFProjectDetail(mediaBase: base, project: proj, versions: versions, comments: comments)
    }

    func uploadReferenceAttachment(
        shareToken: String,
        data: Data,
        kind: String,
        filename: String,
        mimeType: String,
        width: Int = 0,
        height: Int = 0,
        duration: Double = 0,
        thumbJPEG: Data? = nil,
        _ b: Backend
    ) async throws -> FFAttachment {
        guard !b.isDemo else {
            throw BackendError.other("演示模式下不能上传参考附件")
        }
        guard !data.isEmpty else {
            throw BackendError.other("所选文件为空")
        }
        let thumbB64: String = {
            guard let thumbJPEG, !thumbJPEG.isEmpty else { return "" }
            return "data:image/jpeg;base64," + thumbJPEG.base64EncodedString()
        }()
        let metaDict: [String: Any] = [
            "kind": kind,
            "filename": filename,
            "mime_type": mimeType,
            "width": width,
            "height": height,
            "duration": duration,
            "thumb_b64": thumbB64,
        ]
        let metaData = (try? JSONSerialization.data(withJSONObject: metaDict)) ?? Data("{}".utf8)

        // <= 24MB 单次直传（采用 [4字节大端元数据长度 + UTF-8 JSON 元数据 + 原始文件] 二进制帧，零大请求头杜绝 HTTP 431），> 24MB 走 8MB 分块直传
        let singleLimit = 24 * 1024 * 1024
        if data.count <= singleLimit {
            var bundleData = Data(capacity: 4 + metaData.count + data.count)
            var lenBE = UInt32(metaData.count).bigEndian
            withUnsafeBytes(of: &lenBE) { bundleData.append(contentsOf: $0) }
            bundleData.append(metaData)
            bundleData.append(data)

            let base = await b.fileURL(FFAPI.uploadAttachment(shareToken))
            var req = URLRequest(url: base)
            req.httpMethod = "POST"
            req.timeoutInterval = 240
            req.setValue("application/x-ff-bundle", forHTTPHeaderField: "Content-Type")
            if let tok = b.token {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            let (respData, resp) = try await URLSession.shared.upload(for: req, from: bundleData)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let j = JSON.parse(respData)
            if code == 401 { throw BackendError.unauthorized }
            if code >= 400 || (j["ok"].exists && !j["ok"].bool) {
                throw BackendError.other(j["error"].str.isEmpty ? "上传参考附件失败 (\(code))" : j["error"].str)
            }
            return FFAttachment(j["attachment"], mediaBase: mediaBase)
        } else {
            var initPayload = metaDict
            initPayload["file_size"] = data.count
            let initJ = try await b.post(FFAPI.initAttachment(shareToken), initPayload)
            if initJ["ok"].exists && !initJ["ok"].bool {
                throw BackendError.other(initJ["error"].str.isEmpty ? "初始化大视频上传失败" : initJ["error"].str)
            }
            let attId = initJ["attachment_id"].str
            guard !attId.isEmpty else {
                throw BackendError.other("服务器未返回上传会话 ID")
            }
            let chunkBytes = max(1024 * 1024, initJ["chunk_bytes"].int > 0 ? initJ["chunk_bytes"].int : 8 * 1024 * 1024)
            let chunkURL = await b.fileURL(FFAPI.chunkAttachment(shareToken, attId))
            var offset = 0
            while offset < data.count {
                let end = min(offset + chunkBytes, data.count)
                let slice = data.subdata(in: offset..<end)
                var req = URLRequest(url: chunkURL)
                req.httpMethod = "PUT"
                req.timeoutInterval = 240
                req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
                req.setValue("\(offset)", forHTTPHeaderField: "X-Chunk-Offset")
                req.setValue("\(data.count)", forHTTPHeaderField: "X-Total-Size")
                if let tok = b.token {
                    req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
                }
                let (cData, cResp) = try await URLSession.shared.upload(for: req, from: slice)
                let code = (cResp as? HTTPURLResponse)?.statusCode ?? 0
                let cj = JSON.parse(cData)
                if code >= 400 || (cj["ok"].exists && !cj["ok"].bool) {
                    throw BackendError.other(cj["error"].str.isEmpty ? "视频分块上传失败 (\(code))" : cj["error"].str)
                }
                if cj["done"].bool && cj["attachment"].exists {
                    return FFAttachment(cj["attachment"], mediaBase: mediaBase)
                }
                let nextOff = Int(cj["next_offset"].num)
                offset = nextOff > offset ? nextOff : end
            }
            throw BackendError.other("参考视频上传未收到完成确认")
        }
    }

    func postComment(
        shareToken: String,
        versionId: String,
        timecodeSec: Double,
        body: String,
        attachmentIds: [String] = [],
        optimisticAttachments: [FFAttachment] = [],
        author: String = FFAPI.defaultAuthor,
        clientRequestId: String = UUID().uuidString,
        _ b: Backend
    ) async throws -> FFComment {
        guard !b.isDemo else {
            throw BackendError.other("演示模式下不能提交批注")
        }
        let roundedSec = (max(0, timecodeSec) * 100).rounded() / 100
        let payload: [String: Any] = [
            "version_id": versionId,
            "timecode_sec": roundedSec,
            "body": body,
            "attachment_ids": attachmentIds,
            "author": author,
            "client_request_id": clientRequestId,
        ]
        let j = try await b.post(FFAPI.comments(shareToken), payload)
        if j["ok"].exists && !j["ok"].bool {
            throw BackendError.other(j["error"].str.isEmpty ? "批注提交失败" : j["error"].str)
        }
        let created: FFComment
        if j["comment"].exists && !j["comment"]["id"].str.isEmpty {
            created = FFComment(j["comment"], mediaBase: mediaBase)
        } else {
            created = FFComment(
                id: j["id"].str.isEmpty ? clientRequestId : j["id"].str,
                versionId: versionId,
                author: author,
                timecodeSec: roundedSec,
                body: body,
                attachments: optimisticAttachments,
                resolved: false,
                createdAt: Date()
            )
        }
        if let idx = projects.firstIndex(where: { $0.shareToken == shareToken }) {
            let isLatest = projects[idx].latestVersionId.isEmpty || projects[idx].latestVersionId == versionId
            if isLatest {
                projects[idx].openCommentCount += 1
                projects[idx].totalCommentCount += 1
            }
            projects[idx].allOpenCommentCount += 1
            projects[idx].allTotalCommentCount += 1
            persistProjectsCache()
        }
        return created
    }

    func toggleResolve(
        shareToken: String,
        commentId: String,
        versionId: String = "",
        resolved: Bool,
        _ b: Backend
    ) async throws {
        guard !b.isDemo else { return }
        let j = try await b.post(FFAPI.updateComment(shareToken, commentId), ["resolved": resolved])
        if j["ok"].exists && !j["ok"].bool {
            throw BackendError.other(j["error"].str.isEmpty ? "更新状态失败" : j["error"].str)
        }
        if let idx = projects.firstIndex(where: { $0.shareToken == shareToken }) {
            let delta = resolved ? -1 : 1
            let isLatest = versionId.isEmpty || projects[idx].latestVersionId.isEmpty || projects[idx].latestVersionId == versionId
            if isLatest {
                projects[idx].openCommentCount = max(0, projects[idx].openCommentCount + delta)
            }
            projects[idx].allOpenCommentCount = max(0, projects[idx].allOpenCommentCount + delta)
            persistProjectsCache()
        }
    }

    func deleteComment(
        shareToken: String,
        commentId: String,
        versionId: String = "",
        wasResolved: Bool = false,
        _ b: Backend
    ) async throws {
        guard !b.isDemo else { return }
        let j = try await b.post(FFAPI.deleteComment(shareToken, commentId), [:])
        if j["ok"].exists && !j["ok"].bool {
            throw BackendError.other(j["error"].str.isEmpty ? "删除批注失败" : j["error"].str)
        }
        if let idx = projects.firstIndex(where: { $0.shareToken == shareToken }) {
            let isLatest = versionId.isEmpty || projects[idx].latestVersionId.isEmpty || projects[idx].latestVersionId == versionId
            if isLatest {
                projects[idx].totalCommentCount = max(0, projects[idx].totalCommentCount - 1)
                if !wasResolved {
                    projects[idx].openCommentCount = max(0, projects[idx].openCommentCount - 1)
                }
            }
            projects[idx].allTotalCommentCount = max(0, projects[idx].allTotalCommentCount - 1)
            if !wasResolved {
                projects[idx].allOpenCommentCount = max(0, projects[idx].allOpenCommentCount - 1)
            }
            persistProjectsCache()
        }
    }

    func toggleApprove(
        shareToken: String,
        approved: Bool,
        _ b: Backend
    ) async throws {
        guard !b.isDemo else { return }
        let j = try await b.post(FFAPI.approve(shareToken), ["approved": approved])
        if j["ok"].exists && !j["ok"].bool {
            throw BackendError.other(j["error"].str.isEmpty ? "定稿状态更新失败" : j["error"].str)
        }
        if let idx = projects.firstIndex(where: { $0.shareToken == shareToken }) {
            projects[idx].status = approved ? "approved" : "reviewing"
            persistProjectsCache()
        }
    }

    func syncToPR(
        shareToken: String,
        versionId: String,
        includeResolved: Bool = false,
        _ b: Backend
    ) async throws -> Int {
        guard !b.isDemo else {
            throw BackendError.other("演示模式下不可同步 PR")
        }
        let j = try await b.post(FFAPI.syncPR(shareToken), [
            "version_id": versionId,
            "include_resolved": includeResolved,
        ])
        if j["ok"].exists && !j["ok"].bool {
            throw BackendError.other(j["error"].str.isEmpty ? "同步 Premiere Pro 失败" : j["error"].str)
        }
        let msg = j["message"].str.trimmingCharacters(in: .whitespacesAndNewlines)
        lastSyncMessage = msg.isEmpty ? nil : msg
        return j["synced"].int
    }

    func initLocalReviewDir(_ b: Backend) async {
        guard !b.isDemo else {
            say("演示模式下仅展示引导说明，连接 Mac 网关后即可扫描本地视频")
            return
        }
        do {
            let j = try await b.post(FFAPI.initDir, [:])
            let rDir = j["review_dir"].str
            if !rDir.isEmpty { reviewDir = rDir }
            await loadProjects(b, fresh: true)
            say(projects.isEmpty ? "已就绪：请将 .mp4 / .mov 放入 Mac 的 \(reviewDir)" : "已发现 \(projects.count) 个本地审片项目")
        } catch {
            say("刷新审片目录失败：\(error.localizedDescription)")
        }
    }

    func say(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toast == message {
                self.toast = nil
            }
        }
    }
}

// MARK: - FinalFinal 16:9 封面异步缓存与视图（NSCache + 后台解码 + 暗色渐变占位）

@MainActor
final class FFImageCache {
    static let shared = FFImageCache()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 80
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.urlCache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 120 * 1024 * 1024)
        return URLSession(configuration: cfg)
    }()

    func cached(for url: URL) -> UIImage? {
        cache.object(forKey: url.absoluteString as NSString)
    }

    func load(url: URL, maxWidth: CGFloat = 960) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let hit = cache.object(forKey: key) {
            return hit
        }
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 12)
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              !data.isEmpty else {
            return nil
        }
        let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
            guard let raw = UIImage(data: data) else { return nil }
            let targetW = min(maxWidth, max(raw.size.width, 1))
            let targetH = max(1, targetW * raw.size.height / max(raw.size.width, 1))
            if raw.size.width > maxWidth * 1.15,
               let thumb = raw.preparingThumbnail(of: CGSize(width: targetW, height: targetH)) {
                return thumb
            }
            return raw.preparingForDisplay() ?? raw
        }.value
        guard let decoded else { return nil }
        let cost = Int(decoded.size.width * decoded.size.height * decoded.scale * decoded.scale * 4)
        cache.setObject(decoded, forKey: key, cost: max(1, cost))
        return decoded
    }
}

struct FFPosterImage: View {
    var url: URL?
    var maxWidth: CGFloat = 960

    @State private var image: UIImage?

    var body: some View {
        let display = image ?? url.flatMap { FFImageCache.shared.cached(for: $0) }
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.11, blue: 0.17),
                    Color(red: 0.04, green: 0.05, blue: 0.08),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let display {
                Image(uiImage: display)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            } else {
                Image(systemName: "film.stack")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.white.opacity(0.28))
            }
        }
        .clipped()
        .task(id: url?.absoluteString ?? "") {
            guard let url else {
                image = nil
                return
            }
            if let hit = FFImageCache.shared.cached(for: url) {
                image = hit
                return
            }
            if let loaded = await FFImageCache.shared.load(url: url, maxWidth: maxWidth) {
                withAnimation(.easeOut(duration: 0.2)) {
                    image = loaded
                }
            }
        }
    }
}
