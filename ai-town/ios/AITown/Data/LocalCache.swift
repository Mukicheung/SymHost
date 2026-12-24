import Foundation
import UIKit

/// 手机本地高速二级缓存（NSCache 内存秒取 + 100% 后台队列磁盘持久化，零主线程阻塞）。
enum LocalCache {
    private static let queue = DispatchQueue(label: "com.example.aitown.cache", qos: .utility)
    nonisolated(unsafe) private static let memImages: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 96
        c.totalCostLimit = 90 * 1024 * 1024
        return c
    }()

    private static let rootDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("AITownCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let imgDir: URL = {
        let dir = rootDir.appendingPathComponent("Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static func safeKey(_ key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = key.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let str = String(cleaned)
        return str.count > 120 ? String(str.suffix(120)) : str
    }

    /// 彻底在后台队列完成 JSON.any 转换与落盘，绝不卡主线程一毫秒
    static func saveJSON(_ j: JSON, key: String) {
        let url = rootDir.appendingPathComponent(safeKey(key) + ".json")
        queue.async {
            let anyObj = j.any
            guard JSONSerialization.isValidJSONObject(anyObj),
                  let data = try? JSONSerialization.data(withJSONObject: anyObj, options: []) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadJSON(key: String) -> JSON? {
        let url = rootDir.appendingPathComponent(safeKey(key) + ".json")
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let parsed = JSON.parse(data)
        return parsed.isNull ? nil : parsed
    }

    static func loadJSONAsync(key: String) async -> JSON? {
        let url = rootDir.appendingPathComponent(safeKey(key) + ".json")
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
            let parsed = JSON.parse(data)
            return parsed.isNull ? nil : parsed
        }.value
    }

    static func sessionKey(machine: String, sid: String, agent: String? = nil) -> String {
        if let agent, !agent.isEmpty { return "sess_\(machine)_\(sid)_\(agent)" }
        return "sess_\(machine)_\(sid)"
    }

    private static func imageHash(_ path: String) -> String {
        String(path.utf8.reduce(into: UInt64(1469598103934665603)) { h, b in h = (h ^ UInt64(b)) &* 1099511628211 })
    }

    static func memoryImage(for path: String) -> UIImage? {
        memImages.object(forKey: path as NSString)
    }

    static func storeMemoryImage(_ image: UIImage, for path: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memImages.setObject(image, forKey: path as NSString, cost: max(1, cost))
    }

    static func saveImageData(_ data: Data, for path: String) {
        let fn = imageHash(path)
        let url = imgDir.appendingPathComponent(fn + ".img")
        queue.async {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadImage(for path: String) -> UIImage? {
        if let hit = memImages.object(forKey: path as NSString) { return hit }
        let fn = imageHash(path)
        let url = imgDir.appendingPathComponent(fn + ".img")
        guard let data = try? Data(contentsOf: url), let ui = UIImage(data: data) else { return nil }
        storeMemoryImage(ui, for: path)
        return ui
    }

    static func loadImageAsync(for path: String) async -> UIImage? {
        if let hit = memImages.object(forKey: path as NSString) { return hit }
        let fn = imageHash(path)
        let url = imgDir.appendingPathComponent(fn + ".img")
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url), let raw = UIImage(data: data) else { return nil }
            let decoded = raw.preparingForDisplay() ?? raw
            storeMemoryImage(decoded, for: path)
            return decoded
        }.value
    }

    static func clearAll() {
        memImages.removeAllObjects()
        queue.async {
            try? FileManager.default.removeItem(at: rootDir)
            try? FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
            try? FileManager.default.createDirectory(at: imgDir, withIntermediateDirectories: true)
        }
    }
}
