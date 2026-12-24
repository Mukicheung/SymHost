import Foundation

/// 脱敏。会话正文里遮掉密钥、令牌、密码；分享图上的字再额外去掉内部地址和自定义隐藏词。
enum Redact {
    private static func rx(_ p: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }

    /// 各家密钥的样子
    private static let secrets: [NSRegularExpression] = [
        rx(#"s[k]-[a-z0-9_\-]{12,}"#),
        rx(#"s[k]-ant-[a-z0-9_\-]{12,}"#),
        rx(#"\bgh[pousr]_[a-z0-9]{20,}"#),
        rx(#"\bAKIA[0-9A-Z]{16}\b"#),
        rx(#"\bAIza[0-9a-z_\-]{30,}"#),
        rx(#"\bxox[abpr]-[a-z0-9\-]{10,}"#),
        rx(#"\beyJ[a-z0-9_\-]{10,}\.[a-z0-9_\-]{10,}\.[a-z0-9_\-]{6,}"#),
        rx(#"\b(?:t|u)-[a-z0-9]{30,}"#),
        rx(#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#),
        rx(#"(?<=bearer )[a-z0-9._\-]{16,}"#),
    ]

    /// key=xxx、"password": "xxx" 这类：保留键名，值遮掉
    private static let assigned = rx(#"((?:api[_-]?key|secret|token|password|passwd|pwd|access[_-]?key|app[_-]?secret|cookie|authorization|密码|口令|密钥)["']?\s*[:=：]\s*["']?)([^\s"',;}{]{6,})"#)

    private static let ip = rx(#"\b(?:10|127|172\.(?:1[6-9]|2\d|3[01])|192\.168)(?:\.\d{1,3}){2,3}\b"#)
    private static let anyIP = rx(#"\b\d{1,3}(?:\.\d{1,3}){3}\b"#)
    private static let local = rx(#"\b[a-z0-9\-]+\.local\b"#)
    private static let port = rx(#"(?:localhost|127\.0\.0\.1)?:(?:[1-9]\d{3,4})\b"#)
    private static let email = rx(#"[a-z0-9._%+\-…]+@[a-z0-9.\-]+(?:\.[a-z]{2,})?"#)
    private static let path = rx(#"(?:/Users|/Volumes|/private|/tmp|~)/[^\s，。、）)]+"#)

    private static var customHiddenKeywords: [String] {
        let raw = UserDefaults.standard.string(forKey: "aitown.hiddenKeywords")
            ?? ProcessInfo.processInfo.environment["AITOWN_HIDDEN_KEYWORDS"]
            ?? ""
        return raw
            .split(whereSeparator: { ",;\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
    }

    private static func sub(_ r: NSRegularExpression, _ s: String, _ t: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }

    /// 会话里看：只遮密钥
    static func secretsOnly(_ s: String) -> String {
        var out = s
        for r in secrets { out = sub(r, out, "••••••") }
        out = sub(assigned, out, "$1••••••")
        return out
    }

    /// 分享图：密钥、内部地址、邮箱、路径与自定义隐藏词全去掉
    static func forShare(_ s: String) -> String {
        var out = secretsOnly(s)
        for kw in customHiddenKeywords {
            out = out.replacingOccurrences(of: kw, with: "", options: .caseInsensitive)
        }
        out = sub(ip, out, "内网")
        out = sub(anyIP, out, "某地址")
        out = sub(local, out, "内网")
        out = sub(port, out, "")
        out = sub(email, out, "邮箱")
        out = sub(path, out, "某目录")
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 分享卡里有没有漏网的（测试也用它检查）
    static func leaks(_ s: String) -> [String] {
        var found: [String] = []
        let checks: [(String, NSRegularExpression)] = [("密钥", secrets[0]), ("内网地址", ip), ("地址", anyIP), (".local", local), ("邮箱", email)]
        for (name, r) in checks where r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil { found.append(name) }
        if isHiddenEntry(s) { found.append("隐藏词") }
        return found
    }

    /// 用户配置的自定义隐藏词条目整条不显示
    static func isHiddenEntry(_ s: String) -> Bool {
        let low = s.lowercased()
        return customHiddenKeywords.contains { low.contains($0) }
    }
}
