import Foundation

/// 服务端返回的 JSON（高速零异常 JSONSerialization 解析 + 静态缓存日期解析器，支持跨线程 Sendable）。
enum JSON: Decodable, Equatable, Sendable {
    case obj([String: JSON])
    case arr([JSON])
    case str(String)
    case num(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .num(n) }
        else if let s = try? c.decode(String.self) { self = .str(s) }
        else if let a = try? c.decode([JSON].self) { self = .arr(a) }
        else if let o = try? c.decode([String: JSON].self) { self = .obj(o) }
        else { self = .null }
    }

    /// 用 C 层 JSONSerialization 一次解析，避免 Codable 枚举逐分支抛上万次 DecodingError 卡顿主线程
    static func parse(_ data: Data) -> JSON {
        guard !data.isEmpty,
              let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return .null
        }
        return JSON(any: raw)
    }

    subscript(_ key: String) -> JSON {
        if case .obj(let o) = self { return o[key] ?? .null }
        return .null
    }

    subscript(_ i: Int) -> JSON {
        if case .arr(let a) = self, i >= 0, i < a.count { return a[i] }
        return .null
    }

    var isNull: Bool { if case .null = self { return true }; return false }
    var exists: Bool { !isNull }

    var string: String? {
        switch self {
        case .str(let s): return s
        case .num(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }
    var str: String { string ?? "" }

    var double: Double? {
        switch self {
        case .num(let n): return n
        case .str(let s): return Double(s)
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }
    var num: Double { double ?? 0 }
    var int: Int { Int(double ?? 0) }

    var bool: Bool {
        switch self {
        case .bool(let b): return b
        case .num(let n): return n != 0
        case .str(let s): return s == "true" || s == "1"
        default: return false
        }
    }

    var array: [JSON] { if case .arr(let a) = self { return a }; return [] }
    var object: [String: JSON] { if case .obj(let o) = self { return o }; return [:] }
    var keys: [String] { object.keys.sorted() }

    var date: Date? {
        switch self {
        case .num(let n):
            if n <= 0 { return nil }
            return Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
        case .str(let s):
            if s.isEmpty { return nil }
            if let n = Double(s) { return JSON.num(n).date }
            return JSON.iso(s)
        default: return nil
        }
    }

    private static let dateLock = NSLock()
    nonisolated(unsafe) private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    nonisolated(unsafe) private static let fallbackFormatters: [DateFormatter] = {
        ["yyyy-MM-dd'T'HH:mm:ss.SSSSSSZZZZZ", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"].map { fmt in
            let g = DateFormatter()
            g.locale = Locale(identifier: "en_US_POSIX")
            g.dateFormat = fmt
            return g
        }
    }()

    static func iso(_ s: String) -> Date? {
        dateLock.lock()
        defer { dateLock.unlock() }
        if let d = isoFrac.date(from: s) { return d }
        if let d = isoPlain.date(from: s) { return d }
        for g in fallbackFormatters {
            if let d = g.date(from: s) { return d }
        }
        return nil
    }

    var any: Any {
        switch self {
        case .obj(let o): return o.mapValues { $0.any }
        case .arr(let a): return a.map { $0.any }
        case .str(let s): return s
        case .num(let n): return n
        case .bool(let b): return b
        case .null: return NSNull()
        }
    }

    init(any: Any) {
        switch any {
        case let d as NSDictionary:
            var out: [String: JSON] = [:]
            out.reserveCapacity(d.count)
            for (k, v) in d {
                if let ks = k as? String { out[ks] = JSON(any: v) }
            }
            self = .obj(out)
        case let a as NSArray:
            var out: [JSON] = []
            out.reserveCapacity(a.count)
            for v in a { out.append(JSON(any: v)) }
            self = .arr(out)
        case let d as [String: Any]:
            self = .obj(d.mapValues { JSON(any: $0) })
        case let a as [Any]:
            self = .arr(a.map { JSON(any: $0) })
        case let n as NSNumber:
            self = CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .num(n.doubleValue)
        case let s as String:
            self = .str(s)
        default:
            self = .null
        }
    }

    var data: Data { (try? JSONSerialization.data(withJSONObject: any, options: [.fragmentsAllowed])) ?? Data() }
}
