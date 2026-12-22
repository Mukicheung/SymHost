import Observation
import PhotosUI
import SwiftUI
import UIKit

// MARK: - 100% 纯原生 Antigravity 工作台（零液态玻璃 · 黑白灰银克制暗房 · 原文直选悬浮菜单 · 物理导轨圆钮双滑块）

enum AgyRoute: Hashable {
    case chat(id: String, title: String)
    case newChat
}

struct AgyModelOption: Identifiable, Hashable, Sendable {
    var id: String
    var label: String
}

// MARK: - 双滑块模型档位体系（模型系列 × 思考深度）

enum AgyModelTier: Int, CaseIterable, Identifiable, Sendable {
    case hydrogen = 0
    case neon = 1
    case carbon = 2
    case orchestrator = 3

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .hydrogen: return "极速"
        case .neon: return "均衡"
        case .carbon: return "旗舰"
        case .orchestrator: return "统筹"
        }
    }

    var pillPrefix: String {
        switch self {
        case .hydrogen: return "Hydrogen"
        case .neon: return "Neon"
        case .carbon: return "Carbon"
        case .orchestrator: return "统筹"
        }
    }

    var effortLabels: [String] {
        switch self {
        case .hydrogen, .neon:
            return ["省流", "标准", "深度", "极限"]
        case .carbon:
            return ["省流", "标准", "深度"]
        case .orchestrator:
            return ["Neon", "Carbon", "Argon"]
        }
    }

    func clampedEffort(_ idx: Int) -> Int {
        max(0, min(idx, effortLabels.count - 1))
    }

    func canonicalDesktopLabel(effortIndex: Int) -> String {
        let e = clampedEffort(effortIndex)
        switch self {
        case .hydrogen:
            let names = ["Low", "Medium", "High", "XHigh"]
            return "Gemini 4 Hydrogen (\(names[e]))"
        case .neon:
            let names = ["Low", "Medium", "High", "XHigh"]
            return "Gemini 4 Neon (\(names[e]))"
        case .carbon:
            let names = ["Low", "Medium", "High"]
            return "Gemini 4 Carbon (\(names[e]))"
        case .orchestrator:
            let names = ["Neon", "Carbon", "Argon"]
            return "Orchestrator (\(names[e]))"
        }
    }

    func cleanDisplayHeader(effortIndex: Int) -> String {
        let e = clampedEffort(effortIndex)
        switch self {
        case .hydrogen:
            let names = ["Low", "Medium", "High", "Max"]
            return "Gemini 4 Hydrogen · \(names[e])"
        case .neon:
            let names = ["Low", "Medium", "High", "Max"]
            return "Gemini 4 Neon · \(names[e])"
        case .carbon:
            let names = ["Low", "Medium", "High"]
            return "Gemini 4 Carbon · \(names[e])"
        case .orchestrator:
            let names = ["Neon", "Carbon", "Argon"]
            return "Orchestrator · \(names[e])"
        }
    }

    func fallbackPlaceholderID(effortIndex: Int) -> String {
        let e = clampedEffort(effortIndex)
        switch self {
        case .hydrogen:
            return ["MODEL_PLACEHOLDER_M527", "MODEL_PLACEHOLDER_M526", "MODEL_PLACEHOLDER_M525", "MODEL_PLACEHOLDER_M528"][e]
        case .neon:
            return ["MODEL_PLACEHOLDER_M534", "MODEL_PLACEHOLDER_M533", "MODEL_PLACEHOLDER_M532", "MODEL_PLACEHOLDER_M535"][e]
        case .carbon:
            return ["MODEL_PLACEHOLDER_M438", "MODEL_PLACEHOLDER_M437", "MODEL_PLACEHOLDER_M427"][e]
        case .orchestrator:
            return ["MODEL_PLACEHOLDER_M537", "MODEL_PLACEHOLDER_M667", "MODEL_PLACEHOLDER_M681"][e]
        }
    }

    func resolveModelID(effortIndex: Int, options: [AgyModelOption]) -> String {
        let wantLabel = canonicalDesktopLabel(effortIndex: effortIndex).lowercased()
        if let hit = options.first(where: { $0.label.lowercased() == wantLabel }) {
            return hit.id
        }
        return fallbackPlaceholderID(effortIndex: effortIndex)
    }

    static func isSliderManaged(_ opt: AgyModelOption) -> Bool {
        let low = opt.label.lowercased()
        let sliderPlaceholders: Set<String> = [
            "MODEL_PLACEHOLDER_M525", "MODEL_PLACEHOLDER_M526", "MODEL_PLACEHOLDER_M527", "MODEL_PLACEHOLDER_M528",
            "MODEL_PLACEHOLDER_M532", "MODEL_PLACEHOLDER_M533", "MODEL_PLACEHOLDER_M534", "MODEL_PLACEHOLDER_M535",
            "MODEL_PLACEHOLDER_M427", "MODEL_PLACEHOLDER_M437", "MODEL_PLACEHOLDER_M438",
            "MODEL_PLACEHOLDER_M537", "MODEL_PLACEHOLDER_M667", "MODEL_PLACEHOLDER_M681",
        ]
        if sliderPlaceholders.contains(opt.id) { return true }
        if low.contains("hydrogen") || low.contains("neon") || low.contains("carbon") || low.contains("orchestrator") {
            return true
        }
        return false
    }

    static func compactVendorLabel(_ rawLabel: String) -> String {
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 16 { return trimmed }
        return trimmed
            .replacingOccurrences(of: "Anthropic ", with: "")
            .replacingOccurrences(of: "OpenAI ", with: "")
            .replacingOccurrences(of: " (Thinking)", with: " 思考")
    }

    static func parse(modelID: String, options: [AgyModelOption]) -> (tier: AgyModelTier, effort: Int) {
        let label = options.first(where: { $0.id == modelID })?.label ?? ""
        let lower = label.lowercased()

        if lower.contains("orchestrator") || ["MODEL_PLACEHOLDER_M537", "MODEL_PLACEHOLDER_M667", "MODEL_PLACEHOLDER_M681"].contains(modelID) {
            if lower.contains("argon") || modelID == "MODEL_PLACEHOLDER_M681" { return (.orchestrator, 2) }
            if lower.contains("carbon") || modelID == "MODEL_PLACEHOLDER_M667" { return (.orchestrator, 1) }
            return (.orchestrator, 0)
        }

        let tier: AgyModelTier
        if lower.contains("hydrogen") || ["MODEL_PLACEHOLDER_M525", "MODEL_PLACEHOLDER_M526", "MODEL_PLACEHOLDER_M527", "MODEL_PLACEHOLDER_M528"].contains(modelID) {
            tier = .hydrogen
        } else if lower.contains("neon") || ["MODEL_PLACEHOLDER_M532", "MODEL_PLACEHOLDER_M533", "MODEL_PLACEHOLDER_M534", "MODEL_PLACEHOLDER_M535"].contains(modelID) {
            tier = .neon
        } else {
            tier = .carbon
        }

        let effort: Int
        if lower.contains("xhigh") || ["MODEL_PLACEHOLDER_M528", "MODEL_PLACEHOLDER_M535"].contains(modelID) {
            effort = tier.clampedEffort(3)
        } else if lower.contains("(high)") || ["MODEL_PLACEHOLDER_M427", "MODEL_PLACEHOLDER_M525", "MODEL_PLACEHOLDER_M532"].contains(modelID) {
            effort = tier.clampedEffort(2)
        } else if lower.contains("(low)") || ["MODEL_PLACEHOLDER_M438", "MODEL_PLACEHOLDER_M527", "MODEL_PLACEHOLDER_M534"].contains(modelID) {
            effort = 0
        } else {
            effort = 1
        }
        return (tier, effort)
    }
}

struct AgyConvSummary: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var summary: String
    var liveFocus: String
    var stepDone: Int
    var stepTotal: Int
    var running: Bool
    var answered: Bool
    var pinned: Bool
    var archived: Bool
    var detailRev: String
    var cwd: String
    var updatedAt: Date?

    var folderName: String {
        let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let stdHome = (NSHomeDirectory() as NSString).standardizingPath
        if trimmed == "~" || (trimmed as NSString).standardizingPath == stdHome {
            return ""
        }
        let base = (trimmed as NSString).lastPathComponent
        if base.isEmpty || base == "Projects" || base == "Users" || base == "/" {
            return ""
        }
        return base
    }

    init(j: JSON) {
        id = j["id"].str
        title = j["title"].str.isEmpty ? "新对话" : j["title"].str
        summary = j["summary"].str
        liveFocus = j["liveFocus"].str
        stepDone = j["stepDone"].int
        stepTotal = j["stepTotal"].int
        running = j["running"].bool
        answered = j["answered"].bool
        pinned = j["pinned"].bool
        archived = j["archived"].bool
        detailRev = j["detailRev"].str
        cwd = j["cwd"].str
        updatedAt = j["updatedAt"].date
    }
}

struct AgyImageItem: Identifiable, Hashable, Sendable {
    var id: String { path.isEmpty ? url : path }
    var alt: String
    var path: String
    var url: String
    var effectivePath: String { path.isEmpty ? url : path }

    init(j: JSON) {
        alt = j["alt"].str
        path = j["path"].str
        url = j["url"].str
    }
}

struct AgyEditedFile: Identifiable, Hashable, Sendable {
    var id: String { path }
    var name: String
    var path: String
    var added: Int
    var removed: Int
    var diff: String

    init(j: JSON) {
        name = j["name"].str
        path = j["path"].str
        added = j["added"].int
        removed = j["removed"].int
        diff = j["diff"].str
    }
}

struct AgyStepItem: Identifiable, Hashable, Sendable {
    var id: String { title }
    var status: String
    var title: String

    init(j: JSON) {
        status = j["status"].str
        title = j["title"].str
    }
}

// MARK: - 后台预编译富文本段落（连续散文合并为单个 NSAttributedString，支持跨行跨段丝滑拖选引用）

enum AgyCompiledSegment: Hashable, Sendable {
    case selectableProse(id: Int, plainKey: String, attributed: NSAttributedString)
    case divider(id: Int)
    case code(lang: String, content: String, index: Int)

    static func == (lhs: AgyCompiledSegment, rhs: AgyCompiledSegment) -> Bool {
        switch (lhs, rhs) {
        case (.selectableProse(let a, let ka, _), .selectableProse(let b, let kb, _)):
            return a == b && ka == kb
        case (.divider(let a), .divider(let b)):
            return a == b
        case (.code(let la, let ca, let ia), .code(let lb, let cb, let ib)):
            return la == lb && ca == cb && ia == ib
        default:
            return false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .selectableProse(let id, let k, _):
            hasher.combine(0); hasher.combine(id); hasher.combine(k)
        case .divider(let id):
            hasher.combine(1); hasher.combine(id)
        case .code(_, let c, let i):
            hasher.combine(2); hasher.combine(i); hasher.combine(c)
        }
    }
}

extension NSAttributedString: @unchecked @retroactive Sendable {}

enum AgyProseCompiler {
    static func compile(_ markdown: String, compact: Bool = false) -> [AgyCompiledSegment] {
        guard !markdown.isEmpty else { return [] }
        var segments: [AgyCompiledSegment] = []
        let lines = markdown.components(separatedBy: "\n")
        var inCode = false
        var codeLang = ""
        var codeBuf: [String] = []
        var proseLines: [String] = []
        var segCounter = 0
        var codeCounter = 0

        func flushProse() {
            guard !proseLines.isEmpty else { return }
            let joinedKey = proseLines.joined(separator: "\n")
            let nsAttr = buildNSAttributedProse(from: proseLines, compact: compact)
            if nsAttr.length > 0 {
                segments.append(.selectableProse(id: segCounter, plainKey: joinedKey, attributed: nsAttr))
                segCounter += 1
            }
            proseLines.removeAll(keepingCapacity: true)
        }

        for rawLine in lines {
            if rawLine.hasPrefix("```") {
                if inCode {
                    segments.append(.code(lang: codeLang, content: codeBuf.joined(separator: "\n"), index: codeCounter))
                    codeCounter += 1
                    codeBuf.removeAll(keepingCapacity: true)
                    codeLang = ""
                    inCode = false
                } else {
                    flushProse()
                    codeLang = String(rawLine.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    inCode = true
                }
                continue
            }
            if inCode {
                codeBuf.append(rawLine)
                continue
            }
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushProse()
                segments.append(.divider(id: segCounter))
                segCounter += 1
                continue
            }
            if !trimmed.isEmpty {
                proseLines.append(trimmed)
            }
        }

        if inCode && !codeBuf.isEmpty {
            segments.append(.code(lang: codeLang, content: codeBuf.joined(separator: "\n"), index: codeCounter))
        }
        flushProse()
        return segments
    }

    static func buildUserBubbleAttr(_ text: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3.2
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 16.5, weight: .regular),
            .foregroundColor: UIColor.white,
            .paragraphStyle: style,
        ]
        return NSAttributedString(string: text, attributes: attrs)
    }

    private static func buildNSAttributedProse(from lines: [String], compact: Bool) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let baseSize: CGFloat = compact ? 13.5 : 16.2
        let headingColor = UIColor { tc in
            tc.userInterfaceStyle == .dark ? .white : .black
        }
        let bodyColor = UIColor { tc in
            if compact {
                return tc.userInterfaceStyle == .dark
                    ? UIColor(white: 0.70, alpha: 1)
                    : UIColor(white: 0.38, alpha: 1)
            }
            return tc.userInterfaceStyle == .dark
                ? UIColor(white: 0.96, alpha: 1)
                : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1)
        }
        let subColor = UIColor.secondaryLabel
        let accentBullet = UIColor.secondaryLabel

        for (idx, line) in lines.enumerated() {
            if idx > 0 {
                out.append(NSAttributedString(string: "\n"))
            }

            if let h = parseHeading(line) {
                let pStyle = NSMutableParagraphStyle()
                pStyle.lineSpacing = 3
                pStyle.paragraphSpacingBefore = idx == 0 ? 0 : 6
                pStyle.paragraphSpacing = 4
                let hSize: CGFloat = h.level <= 2 ? (baseSize + 1.2) : (baseSize + 0.4)
                let lineAttr = buildInlineNS(h.text, size: hSize, baseWeight: .semibold, baseColor: headingColor, paragraphStyle: pStyle)
                out.append(lineAttr)
                continue
            }

            if line.hasPrefix("> ") {
                let pStyle = NSMutableParagraphStyle()
                pStyle.lineSpacing = 3.8
                pStyle.firstLineHeadIndent = 10
                pStyle.headIndent = 10
                pStyle.paragraphSpacing = 5
                let qText = "▏" + String(line.dropFirst(2))
                let lineAttr = buildInlineNS(qText, size: baseSize - 1, baseWeight: .regular, baseColor: subColor, paragraphStyle: pStyle)
                out.append(lineAttr)
                continue
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                let pStyle = NSMutableParagraphStyle()
                pStyle.lineSpacing = 4.0
                pStyle.firstLineHeadIndent = 0
                pStyle.headIndent = 14
                pStyle.paragraphSpacing = 5
                let bBody = String(line.dropFirst(2))
                let bulletPrefix = NSAttributedString(string: "•  ", attributes: [
                    .font: UIFont.systemFont(ofSize: baseSize, weight: .semibold),
                    .foregroundColor: accentBullet,
                    .paragraphStyle: pStyle,
                ])
                out.append(bulletPrefix)
                out.append(buildInlineNS(bBody, size: baseSize, baseWeight: .regular, baseColor: bodyColor, paragraphStyle: pStyle))
                continue
            }

            if let num = parseNumbered(line) {
                let pStyle = NSMutableParagraphStyle()
                pStyle.lineSpacing = 4.0
                pStyle.firstLineHeadIndent = 0
                pStyle.headIndent = 21
                pStyle.paragraphSpacing = 5
                let numPrefix = NSAttributedString(string: "\(num.prefix) ", attributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: baseSize - 0.5, weight: .semibold),
                    .foregroundColor: accentBullet,
                    .paragraphStyle: pStyle,
                ])
                out.append(numPrefix)
                out.append(buildInlineNS(num.body, size: baseSize, baseWeight: .regular, baseColor: bodyColor, paragraphStyle: pStyle))
                continue
            }

            let pStyle = NSMutableParagraphStyle()
            pStyle.lineSpacing = 4.4
            pStyle.paragraphSpacing = 6
            out.append(buildInlineNS(line, size: baseSize, baseWeight: .regular, baseColor: bodyColor, paragraphStyle: pStyle))
        }
        return out
    }

    private static func parseHeading(_ s: String) -> (level: Int, text: String)? {
        guard s.first == "#" else { return nil }
        var level = 0
        var idx = s.startIndex
        while idx < s.endIndex && s[idx] == "#" && level < 6 {
            level += 1
            idx = s.index(after: idx)
        }
        guard level > 0, idx < s.endIndex, s[idx] == " " else { return nil }
        let body = String(s[s.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        return body.isEmpty ? nil : (level, body)
    }

    private static func parseNumbered(_ s: String) -> (prefix: String, body: String)? {
        guard let dot = s.firstIndex(of: "."),
              s.distance(from: s.startIndex, to: dot) <= 3 else { return nil }
        let prefix = String(s[..<dot])
        guard !prefix.isEmpty, prefix.allSatisfy(\.isNumber) else { return nil }
        let after = s[s.index(after: dot)...]
        guard after.first == " " else { return nil }
        return ("\(prefix).", String(after.dropFirst()))
    }

    /// iOS 26 原生信息风格：行内代码干净微底色，链接采用信息蓝 (#64D2FF / #007AFF) 下划线
    private static func buildInlineNS(_ raw: String, size: CGFloat, baseWeight: UIFont.Weight, baseColor: UIColor, paragraphStyle: NSParagraphStyle) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let codeFont = UIFont.monospacedSystemFont(ofSize: max(13.0, size - 1.2), weight: .medium)
        let codeFg = UIColor { tc in
            tc.userInterfaceStyle == .dark ? UIColor(white: 0.96, alpha: 1) : UIColor(white: 0.12, alpha: 1)
        }
        let codeBg = UIColor { tc in
            tc.userInterfaceStyle == .dark ? UIColor(white: 1.0, alpha: 0.11) : UIColor(white: 0.0, alpha: 0.07)
        }
        let boldColor = UIColor { tc in
            tc.userInterfaceStyle == .dark ? .white : .black
        }

        let parts = raw.components(separatedBy: "`")
        for (i, part) in parts.enumerated() {
            if part.isEmpty { continue }
            if i % 2 == 1 {
                out.append(NSAttributedString(string: part, attributes: [
                    .font: codeFont,
                    .foregroundColor: codeFg,
                    .backgroundColor: codeBg,
                    .paragraphStyle: paragraphStyle,
                ]))
            } else {
                out.append(parseBoldAndLinksNS(part, size: size, baseWeight: baseWeight, baseColor: baseColor, boldColor: boldColor, paragraphStyle: pStyleOrDefault(paragraphStyle)))
            }
        }
        return out
    }

    private static func pStyleOrDefault(_ p: NSParagraphStyle) -> NSParagraphStyle { p }

    private static func parseBoldAndLinksNS(_ text: String, size: CGFloat, baseWeight: UIFont.Weight, baseColor: UIColor, boldColor: UIColor, paragraphStyle: NSParagraphStyle) -> NSAttributedString {
        let res = NSMutableAttributedString()
        var rest = text[...]
        while !rest.isEmpty {
            if let bStart = rest.range(of: "**") {
                let before = String(rest[..<bStart.lowerBound])
                if !before.isEmpty {
                    res.append(plainOrLinkNS(before, size: size, weight: baseWeight, color: baseColor, paragraphStyle: paragraphStyle))
                }
                let afterOpen = rest[bStart.upperBound...]
                if let bEnd = afterOpen.range(of: "**") {
                    let inner = String(afterOpen[..<bEnd.lowerBound])
                    res.append(plainOrLinkNS(inner, size: size, weight: .semibold, color: boldColor, paragraphStyle: paragraphStyle))
                    rest = afterOpen[bEnd.upperBound...]
                } else {
                    res.append(plainOrLinkNS(String(afterOpen), size: size, weight: baseWeight, color: baseColor, paragraphStyle: paragraphStyle))
                    break
                }
            } else {
                res.append(plainOrLinkNS(String(rest), size: size, weight: baseWeight, color: baseColor, paragraphStyle: paragraphStyle))
                break
            }
        }
        return res
    }

    private static func plainOrLinkNS(_ s: String, size: CGFloat, weight: UIFont.Weight, color: UIColor, paragraphStyle: NSParagraphStyle) -> NSAttributedString {
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
        ]
        let isOutgoingWhite = color == .white
        let msgLinkBlue = isOutgoingWhite ? UIColor.white : UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.44, green: 0.67, blue: 0.95, alpha: 1)
                : UIColor(red: 0.04, green: 0.40, blue: 0.82, alpha: 1)
        }

        let mdLinkPattern = #"\[([^\]]+)\]\(((?:https?|aitown-file|aitown-img|aitown-video|aitown)://[^\s)]+)\)"#
        if s.contains("://") {
            let mut = NSMutableAttributedString()
            if let regex = try? NSRegularExpression(pattern: mdLinkPattern) {
                let ns = s as NSString
                var lastLoc = 0
                for match in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                    if match.range.location > lastLoc {
                        let pre = ns.substring(with: NSRange(location: lastLoc, length: match.range.location - lastLoc))
                        mut.append(detectBareURLs(pre, baseAttrs: baseAttrs, linkColor: msgLinkBlue))
                    }
                    let title = ns.substring(with: match.range(at: 1))
                    let urlStr = ns.substring(with: match.range(at: 2))
                    var linkAttrs = baseAttrs
                    if let u = URL(string: urlStr) {
                        linkAttrs[.link] = u
                        if urlStr.hasPrefix("aitown-file://") || urlStr.hasPrefix("aitown-img://") || urlStr.hasPrefix("aitown-video://") {
                            linkAttrs[.font] = UIFont.monospacedSystemFont(ofSize: max(13.0, size - 1.0), weight: .medium)
                        }
                        linkAttrs[.foregroundColor] = msgLinkBlue
                        linkAttrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    mut.append(NSAttributedString(string: title, attributes: linkAttrs))
                    lastLoc = match.range.location + match.range.length
                }
                if lastLoc < ns.length {
                    mut.append(detectBareURLs(ns.substring(from: lastLoc), baseAttrs: baseAttrs, linkColor: msgLinkBlue))
                }
                return mut
            }
            return detectBareURLs(s, baseAttrs: baseAttrs, linkColor: msgLinkBlue)
        }
        return NSAttributedString(string: s, attributes: baseAttrs)
    }

    private static func detectBareURLs(_ s: String, baseAttrs: [NSAttributedString.Key: Any], linkColor: UIColor) -> NSAttributedString {
        let mut = NSMutableAttributedString(string: s, attributes: baseAttrs)
        guard s.contains("http://") || s.contains("https://"),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return mut
        }
        let ns = s as NSString
        for m in detector.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if let u = m.url {
                mut.addAttribute(.link, value: u, range: m.range)
                mut.addAttribute(.foregroundColor, value: linkColor, range: m.range)
                mut.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: m.range)
            }
        }
        return mut
    }
}

// MARK: - 原生源码文件链接点击中心（在对话中点文件名直接弹出桌面端源码行号预览）

struct AgySourcePreviewRequest: Identifiable, Equatable {
    var id: String { "\(path):\(startLine):\(endLine)" }
    var path: String
    var startLine: Int
    var endLine: Int
}

struct AgyImagePreviewRequest: Identifiable, Equatable {
    var id: String { path }
    var path: String
}

struct AgyVideoPreviewRequest: Identifiable, Equatable {
    var id: String { path }
    var path: String
}

@MainActor
@Observable
final class AgyFilePreviewCenter {
    static let shared = AgyFilePreviewCenter()
    var activeFile: AgySourcePreviewRequest?
    var activeImage: AgyImagePreviewRequest?
    var activeVideo: AgyVideoPreviewRequest?

    func handleLinkTap(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "aitown-file" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let p = comps?.queryItems?.first(where: { $0.name == "p" })?.value ?? ""
            guard !p.isEmpty else { return true }
            let s = Int(comps?.queryItems?.first(where: { $0.name == "s" })?.value ?? "0") ?? 0
            let e = Int(comps?.queryItems?.first(where: { $0.name == "e" })?.value ?? "0") ?? s
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            AgySelectionCalloutCenter.shared.clear()
            activeFile = AgySourcePreviewRequest(path: p, startLine: s, endLine: max(s, e))
            return true
        }
        if scheme == "aitown-img" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let p = comps?.queryItems?.first(where: { $0.name == "p" })?.value ?? ""
            if !p.isEmpty {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                AgySelectionCalloutCenter.shared.clear()
                activeImage = AgyImagePreviewRequest(path: p)
            }
            return true
        }
        if scheme == "aitown-video" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let p = comps?.queryItems?.first(where: { $0.name == "p" })?.value ?? ""
            if !p.isEmpty {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                AgySelectionCalloutCenter.shared.clear()
                activeVideo = AgyVideoPreviewRequest(path: p)
            }
            return true
        }
        if scheme == "aitown" {
            let parts = url.pathComponents.filter { $0 != "/" }
            if url.host?.lowercased() == "agy", parts.count >= 2, parts[0] == "c" {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                AgySelectionCalloutCenter.shared.clear()
                AgyWebController.shared.openConversation(sid: parts[1])
                return true
            }
        }
        return false
    }
}

// MARK: - 原生原文直选 + 自绘哑光暗房悬浮菜单条（引用 · 标注修改 · 复制，零液态玻璃）

@MainActor
@Observable
private final class AgySelectionCalloutCenter {
    static let shared = AgySelectionCalloutCenter()

    struct Payload {
        weak var owner: UITextView?
        var text: String
        var globalRect: CGRect
        var onQuote: (String) -> Void
        var onAnnotate: (String) -> Void
        var onCopied: () -> Void
    }

    var active: Payload?

    func clear() {
        let prevOwner = active?.owner
        prevOwner?.selectedTextRange = nil
        prevOwner?.resignFirstResponder()
        active = nil
    }
}

private final class AgyNativeTextView: UITextView {
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(select(_:)) || action == #selector(selectAll(_:)) {
            return selectedRange.length == 0
        }
        return false
    }

    override func editMenu(for textRange: UITextRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        UIMenu(children: [])
    }
}

private struct AgyInlineSelectableTextView: UIViewRepresentable {
    let attributedText: NSAttributedString
    var shrinkToFitWidth: Bool = false
    var autoDemoSelect: Bool = false
    var onQuote: (String) -> Void
    var onAnnotate: (String) -> Void
    var onCopied: () -> Void

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AgyInlineSelectableTextView
        var didTriggerDemo = false

        init(_ parent: AgyInlineSelectableTextView) {
            self.parent = parent
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            UIMenu(children: [])
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            guard range.length > 0,
                  let ns = textView.text as NSString?,
                  range.location + range.length <= ns.length,
                  let selTxtRange = textView.selectedTextRange else {
                if AgySelectionCalloutCenter.shared.active?.owner === textView {
                    AgySelectionCalloutCenter.shared.active = nil
                }
                return
            }
            let picked = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !picked.isEmpty else { return }
            let segRects = textView.selectionRects(for: selTxtRange)
                .map(\.rect)
                .filter { !$0.isNull && !$0.isInfinite && ($0.width > 0 || $0.height > 0) }
            let localRect = segRects.reduce(textView.firstRect(for: selTxtRange)) { $0.union($1) }
            let globalRect = textView.convert(localRect, to: nil)
            AgySelectionCalloutCenter.shared.active = .init(
                owner: textView,
                text: picked,
                globalRect: globalRect,
                onQuote: parent.onQuote,
                onAnnotate: parent.onAnnotate,
                onCopied: parent.onCopied
            )
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            if case .link(let url) = textItem.content {
                let s = url.scheme?.lowercased() ?? ""
                if s == "aitown-file" || s == "aitown-img" || s == "aitown-video" || s == "aitown" {
                    return UIAction { _ in
                        _ = AgyFilePreviewCenter.shared.handleLinkTap(url)
                    }
                }
            }
            return defaultAction
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> AgyNativeTextView {
        let tv = AgyNativeTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.tintColor = UIColor { tc in
            tc.userInterfaceStyle == .dark ? UIColor(white: 0.86, alpha: 1) : UIColor(white: 0.22, alpha: 1)
        }
        tv.linkTextAttributes = [:]
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.required, for: .vertical)
        tv.delegate = context.coordinator
        tv.attributedText = attributedText
        return tv
    }

    func updateUIView(_ uiView: AgyNativeTextView, context: Context) {
        context.coordinator.parent = self
        if !uiView.attributedText.isEqual(to: attributedText) {
            let prevSel = uiView.selectedRange
            uiView.attributedText = attributedText
            if prevSel.length > 0 && prevSel.location + prevSel.length <= attributedText.length {
                uiView.selectedRange = prevSel
            }
            uiView.invalidateIntrinsicContentSize()
        }
        #if DEBUG
        if autoDemoSelect && !context.coordinator.didTriggerDemo && uiView.text.count > 16 {
            context.coordinator.didTriggerDemo = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                uiView.becomeFirstResponder()
                let len = min(14, max(4, uiView.text.count - 4))
                uiView.selectedRange = NSRange(location: 2, length: len)
                context.coordinator.textViewDidChangeSelection(uiView)
            }
        }
        #endif
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AgyNativeTextView, context: Context) -> CGSize? {
        let maxW = proposal.width ?? (UIScreen.main.bounds.width - 32)
        guard maxW > 12 else { return nil }
        let fit = uiView.sizeThatFits(CGSize(width: maxW, height: .greatestFiniteMagnitude))
        if shrinkToFitWidth {
            return CGSize(width: min(maxW, ceil(fit.width)), height: ceil(fit.height))
        }
        return CGSize(width: maxW, height: ceil(fit.height))
    }
}

/// 保持隐藏系统液态玻璃 NavigationBar 后的 120Hz 左边缘 + 全屏内容区右滑跟手返回手势
private struct InteractivePopSwipeEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        PopEnablerVC()
    }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    private final class PopEnablerVC: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let nav = navigationController else { return }
            nav.interactivePopGestureRecognizer?.delegate = nil
            nav.interactivePopGestureRecognizer?.isEnabled = true
            if #available(iOS 26.0, *) {
                nav.interactiveContentPopGestureRecognizer?.isEnabled = true
            }
        }
    }
}

struct AgyAssistantMessage: Identifiable, Hashable, Sendable {
    var id: String
    var text: String
    var thinking: String
    var images: [AgyImageItem]
    var videos: [AgyVideoItem]
    var segments: [AgyCompiledSegment]
    var compactSegments: [AgyCompiledSegment]
    var ttsReady: Bool
    var ttsUrl: String
    var ttsDuration: Double

    init(j: JSON, isFinalInTurn: Bool) {
        id = j["id"].str.isEmpty ? UUID().uuidString : j["id"].str
        text = j["text"].str
        thinking = j["thinking"].str
        images = j["images"].array.map(AgyImageItem.init)
        videos = j["videos"].array.map(AgyVideoItem.init)
        segments = AgyProseCompiler.compile(text, compact: false)
        compactSegments = isFinalInTurn ? [] : AgyProseCompiler.compile(text, compact: true)
        ttsReady = j["ttsReady"].bool
        ttsUrl = j["ttsUrl"].str
        ttsDuration = j["ttsDuration"].double ?? 0
    }
}

struct AgyQuoteItem: Identifiable, Equatable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var quote: String
    var note: String = ""

    init(id: UUID = UUID(), quote: String, note: String = "") {
        self.id = id
        self.quote = quote
        self.note = note
    }

    init(j: JSON) {
        self.id = UUID()
        self.quote = j["quote"].str
        self.note = j["note"].str
    }
}

struct AgyAnnotateRequest: Identifiable, Equatable {
    let id = UUID()
    var quote: String
}

struct AgyTurn: Identifiable, Hashable, Sendable {
    var id: String
    var role: String // "user" | "assistant"
    var queued: Bool
    var createdAt: Date?

    // User turn
    var text: String
    var userAttributed: NSAttributedString
    var quotes: [String]
    var annotations: [AgyQuoteItem]
    var images: [AgyImageItem]
    var videos: [AgyVideoItem]

    // Assistant turn group
    var exploredFiles: [String]
    var commands: [String]
    var editedFiles: [AgyEditedFile]
    var stepsChecklist: [AgyStepItem]
    var liveFocus: String
    var messages: [AgyAssistantMessage]

    static func == (lhs: AgyTurn, rhs: AgyTurn) -> Bool {
        lhs.id == rhs.id &&
        lhs.queued == rhs.queued &&
        lhs.text == rhs.text &&
        lhs.quotes == rhs.quotes &&
        lhs.annotations == rhs.annotations &&
        lhs.images == rhs.images &&
        lhs.videos == rhs.videos &&
        lhs.exploredFiles == rhs.exploredFiles &&
        lhs.commands == rhs.commands &&
        lhs.editedFiles == rhs.editedFiles &&
        lhs.stepsChecklist == rhs.stepsChecklist &&
        lhs.liveFocus == rhs.liveFocus &&
        lhs.messages == rhs.messages
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    init(j: JSON) {
        id = j["id"].str.isEmpty ? UUID().uuidString : j["id"].str
        role = j["role"].str
        queued = j["queued"].bool
        createdAt = j["createdAt"].date
        text = j["text"].str
        userAttributed = role == "user" && !text.isEmpty ? AgyProseCompiler.buildUserBubbleAttr(text) : NSAttributedString()
        quotes = j["quotes"].array.map(\.str).filter { !$0.isEmpty }
        annotations = j["annotations"].array.map(AgyQuoteItem.init).filter { !$0.quote.isEmpty || !$0.note.isEmpty }
        images = j["images"].array.map(AgyImageItem.init)
        videos = j["videos"].array.map(AgyVideoItem.init)
        exploredFiles = j["exploredFiles"].array.map { $0["name"].str }.filter { !$0.isEmpty }
        commands = j["commands"].array.map { $0["cmd"].str }.filter { !$0.isEmpty }
        editedFiles = j["editedFiles"].array.map(AgyEditedFile.init)
        stepsChecklist = j["stepsChecklist"].array.map(AgyStepItem.init)
        liveFocus = j["liveFocus"].str
        let rawMsgs = j["messages"].array
        messages = rawMsgs.enumerated().map { idx, mj in
            AgyAssistantMessage(j: mj, isFinalInTurn: idx == rawMsgs.count - 1)
        }
    }

    init(optimisticUserText: String, quotes: [String], annotations: [AgyQuoteItem] = [], localPaths: [String], queued: Bool = false) {
        id = "opt_" + UUID().uuidString
        role = "user"
        self.queued = queued
        createdAt = Date()
        text = optimisticUserText
        userAttributed = optimisticUserText.isEmpty ? NSAttributedString() : AgyProseCompiler.buildUserBubbleAttr(optimisticUserText)
        let hasNotes = annotations.contains { !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        self.quotes = hasNotes ? [] : (annotations.isEmpty ? quotes : annotations.map(\.quote).filter { !$0.isEmpty })
        self.annotations = hasNotes ? annotations : []
        images = localPaths.map { p in
            AgyImageItem(j: .obj(["alt": .str((p as NSString).lastPathComponent), "path": .str(p), "url": .str(API.localImg(p))]))
        }
        videos = []
        exploredFiles = []
        commands = []
        editedFiles = []
        stepsChecklist = []
        liveFocus = ""
        messages = []
    }
}

struct AgyParsedConversation: Sendable {
    var rev: String
    var title: String
    var running: Bool
    var activeModel: String
    var models: [AgyModelOption]
    var turns: [AgyTurn]

    static func parseOffMain(_ j: JSON) -> AgyParsedConversation {
        let rev = j["rev"].str
        let ms = j["models"].array.compactMap { m -> AgyModelOption? in
            let id = m["id"].str, label = m["label"].str
            return (id.isEmpty || label.isEmpty) ? nil : AgyModelOption(id: id, label: label)
        }
        let c = j["conversation"]
        let turns = c["turns"].array.map(AgyTurn.init)
        return AgyParsedConversation(
            rev: rev,
            title: c["title"].str,
            running: c["running"].bool,
            activeModel: c["activeModel"].str,
            models: ms,
            turns: turns
        )
    }
}

// MARK: - 全局原生导航器 + 内存级秒开缓存 + 草稿箱

@MainActor
@Observable
final class AgyWebController {
    static let shared = AgyWebController()
    var navPath: [AgyRoute] = []
    var models: [AgyModelOption] = [
        .init(id: "MODEL_PLACEHOLDER_M438", label: "Gemini 4 Carbon (Low)"),
        .init(id: "MODEL_PLACEHOLDER_M437", label: "Gemini 4 Carbon (Medium)"),
        .init(id: "MODEL_PLACEHOLDER_M427", label: "Gemini 4 Carbon (High)"),
        .init(id: "MODEL_PLACEHOLDER_M534", label: "Gemini 4 Neon (Low)"),
        .init(id: "MODEL_PLACEHOLDER_M533", label: "Gemini 4 Neon (Medium)"),
        .init(id: "MODEL_PLACEHOLDER_M532", label: "Gemini 4 Neon (High)"),
        .init(id: "MODEL_PLACEHOLDER_M535", label: "Gemini 4 Neon (XHigh)"),
        .init(id: "MODEL_PLACEHOLDER_M527", label: "Gemini 4 Hydrogen (Low)"),
        .init(id: "MODEL_PLACEHOLDER_M526", label: "Gemini 4 Hydrogen (Medium)"),
        .init(id: "MODEL_PLACEHOLDER_M525", label: "Gemini 4 Hydrogen (High)"),
        .init(id: "MODEL_PLACEHOLDER_M528", label: "Gemini 4 Hydrogen (XHigh)"),
        .init(id: "MODEL_PLACEHOLDER_M537", label: "Orchestrator (Neon)"),
        .init(id: "MODEL_PLACEHOLDER_M667", label: "Orchestrator (Carbon)"),
        .init(id: "MODEL_PLACEHOLDER_M681", label: "Orchestrator (Argon)"),
    ]
    var conversations: [AgyConvSummary] = []
    var loadingList = false
    var activeOpenConvId: String?

    private var listRevAll = ""
    private var preSyncTask: Task<Void, Never>?
    private var detailSyncTask: Task<Void, Never>?
    private var lastPrefetchAt: [String: Date] = [:]
    var memoryConversations: [String: AgyParsedConversation] = [:]
    var savedDrafts: [String: String] = [:]
    var savedQuotes: [String: [AgyQuoteItem]] = [:]
    var draftRevision: Int = 0
    var newChatInstanceToken: UUID = UUID()
    enum PendingJumpTarget: Equatable {
        case newChat
        case chat(id: String, title: String)
    }
    var pendingJumpAfterModal: PendingJumpTarget?
    /// 灵动岛完成态点击「听播报」带入 `?speak=1` 后触发自动朗读的目标会话 ID
    var pendingAutoSpeakConvId: String?

    private init() {
        NotificationCenter.default.addObserver(forName: TownShared.acknowledgeConvNotification, object: nil, queue: .main) { note in
            let cid = (note.object as? String) ?? ""
            guard !cid.isEmpty else { return }
            Task { @MainActor in
                let ctrl = AgyWebController.shared
                if let idx = ctrl.conversations.firstIndex(where: { $0.id == cid }) {
                    ctrl.conversations[idx].answered = false
                }
            }
        }
        Task.detached(priority: .userInitiated) {
            guard let cached = await LocalCache.loadJSONAsync(key: "agy_native_convs") else { return }
            let ms = cached["models"].array.compactMap { m -> AgyModelOption? in
                let id = m["id"].str, label = m["label"].str
                return (id.isEmpty || label.isEmpty) ? nil : AgyModelOption(id: id, label: label)
            }
            let convs = cached["conversations"].array.map(AgyConvSummary.init)
            await MainActor.run {
                let s = AgyWebController.shared
                if s.conversations.isEmpty {
                    if !ms.isEmpty { s.models = ms }
                    s.conversations = convs
                }
            }
            // 冷启动即刻在后台把近期活跃会话的本地快照预编译进内存，点击第 0 帧直接秒开
            let warmIds = convs.filter { !$0.archived }.prefix(14).map(\.id)
            for cid in warmIds {
                if let diskConv = await LocalCache.loadJSONAsync(key: "agy_conv_\(cid)") {
                    let parsed = AgyParsedConversation.parseOffMain(diskConv)
                    await MainActor.run {
                        if AgyWebController.shared.memoryConversations[cid] == nil {
                            AgyWebController.shared.memoryConversations[cid] = parsed
                        }
                    }
                }
            }
        }
    }

    func bootIfNeeded(store: Store) async {
        await refreshList(store: store, silent: true)
        await prefetchPriorityDetails(store: store, maxBatch: 8)
    }

    func startBackgroundPreSync(store: Store) {
        if preSyncTask == nil {
            preSyncTask = Task { [weak self] in
                guard let self else { return }
                while !Task.isCancelled {
                    await self.refreshList(store: store, silent: true)
                    let hasRunning = await MainActor.run {
                        self.conversations.contains(where: { !$0.archived && $0.running })
                    }
                    let sleepNs: UInt64 = hasRunning ? 1_600_000_000 : 2_800_000_000
                    try? await Task.sleep(nanoseconds: sleepNs)
                }
            }
        }
        if detailSyncTask == nil {
            detailSyncTask = Task(priority: .utility) { [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 700_000_000)
                while !Task.isCancelled {
                    await self.prefetchPriorityDetails(store: store, maxBatch: 3)
                    try? await Task.sleep(nanoseconds: 4_200_000_000)
                }
            }
        }
    }

    func stopBackgroundPreSync() {
        preSyncTask?.cancel()
        preSyncTask = nil
        detailSyncTask?.cancel()
        detailSyncTask = nil
    }

    /// 后台持续静默把「已回答 / 运行中 / 前排历史会话」的最新回复拉回本机并离主线程预编译成 NSAttributedString，点进会话第 0 帧直接呈现最新状态，彻底消除点进后刷新感
    func prefetchPriorityDetails(store: Store, maxBatch: Int = 5) async {
        guard !store.demo else { return }
        let nonArchived = conversations.filter { !$0.archived }
        let answeredItems = nonArchived.filter { !$0.running && $0.answered }
        let runningItems = nonArchived.filter(\.running)
        let historyTop = Array(nonArchived.filter { !$0.running && !$0.answered }.prefix(10))

        var candidates: [AgyConvSummary] = []
        var seen = Set<String>()
        for c in (answeredItems + runningItems + historyTop) {
            if seen.insert(c.id).inserted {
                candidates.append(c)
            }
        }

        let now = Date()
        var targets: [AgyConvSummary] = []
        for c in candidates {
            if c.id == activeOpenConvId { continue }
            let mem = memoryConversations[c.id]
            let revMismatch = !c.detailRev.isEmpty && mem?.rev != c.detailRev
            let runningDue = c.running && now.timeIntervalSince(lastPrefetchAt[c.id] ?? .distantPast) > 2.1
            if mem == nil || revMismatch || runningDue {
                targets.append(c)
                if targets.count >= maxBatch { break }
            }
        }

        for c in targets {
            guard !Task.isCancelled else { break }
            lastPrefetchAt[c.id] = Date()
            let knownRev = memoryConversations[c.id]?.rev ?? ""
            guard let j = try? await store.backend.get(API.agyNativeDetail(c.id, rev: knownRev, markRead: false)),
                  j["ok"].bool,
                  !j["unchanged"].bool else { continue }
            let cid = c.id
            let parsed = await Task.detached(priority: .utility) {
                AgyParsedConversation.parseOffMain(j)
            }.value
            storeMemoryConversation(parsed, for: cid)
            LocalCache.saveJSON(j, key: "agy_conv_\(cid)")
        }
    }

    func storeMemoryConversation(_ p: AgyParsedConversation, for id: String) {
        if memoryConversations.count > 44 && memoryConversations[id] == nil {
            let keepIds = Set(conversations.filter { !$0.archived }.prefix(24).map(\.id))
            if let dropKey = memoryConversations.keys.first(where: { !keepIds.contains($0) && $0 != activeOpenConvId }) {
                memoryConversations.removeValue(forKey: dropKey)
            }
        }
        memoryConversations[id] = p
    }

    func syncRunningState(id: String, running: Bool) {
        if let idx = conversations.firstIndex(where: { $0.id == id }) {
            if conversations[idx].running != running {
                conversations[idx].running = running
                if running {
                    conversations[idx].answered = false
                }
            }
        }
    }

    func markRead(id: String, unread: Bool = false, store: Store) {
        if let idx = conversations.firstIndex(where: { $0.id == id }), conversations[idx].answered != unread {
            conversations[idx].answered = unread
        }
        listRevAll = ""
        Task {
            _ = try? await store.backend.post(API.agyNativeRead, ["id": id, "unread": unread])
            await refreshList(store: store, silent: true, force: true)
        }
    }

    func markAllAnsweredRead(store: Store) {
        let ids = conversations.filter { !$0.archived && !$0.running && $0.answered }.map(\.id)
        guard !ids.isEmpty else { return }
        for idx in conversations.indices where ids.contains(conversations[idx].id) {
            conversations[idx].answered = false
        }
        listRevAll = ""
        Task {
            for id in ids {
                _ = try? await store.backend.post(API.agyNativeRead, ["id": id, "unread": false])
            }
            await refreshList(store: store, silent: true, force: true)
        }
    }

    func refreshList(store: Store, silent: Bool = false, force: Bool = false) async {
        if !silent { loadingList = true }
        defer { if !silent { loadingList = false } }
        let curRev = force ? "" : listRevAll
        let path = API.agyNativeListURL(all: true, rev: curRev)
        guard let j = try? await store.backend.get(path), j["ok"].bool else { return }
        if j["unchanged"].bool { return }

        let parsed = await Task.detached(priority: .userInitiated) { () -> (String, [AgyModelOption], [AgyConvSummary]) in
            let rev = j["rev"].str
            let ms = j["models"].array.compactMap { m -> AgyModelOption? in
                let id = m["id"].str, label = m["label"].str
                return (id.isEmpty || label.isEmpty) ? nil : AgyModelOption(id: id, label: label)
            }
            let list = j["conversations"].array.map(AgyConvSummary.init)
            return (rev, ms, list)
        }.value

        listRevAll = parsed.0
        if !parsed.1.isEmpty { models = parsed.1 }
        if conversations != parsed.2 {
            conversations = parsed.2
        }
        if !store.demo {
            LocalCache.saveJSON(j, key: "agy_native_convs")
        }
    }

    func openConversation(sid: String, title: String = "对话") {
        let clean = sid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let matchedTitle = conversations.first(where: { $0.id == clean })?.title ?? title
        let target: AgyRoute = .chat(id: clean, title: matchedTitle)
        if navPath == [target] { return }
        if !navPath.isEmpty {
            // 先退回根栈下一帧再推入新会话，彻底消除后台唤醒时 UINavigationController 同帧 pop+push 导致的过渡崩溃
            navPath = []
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 55_000_000)
                self.navPath = [target]
            }
        } else {
            navPath = [target]
        }
    }

    func injectExternalDraft(_ text: String, for convId: String? = nil) {
        let key = convId ?? "__new__"
        savedDrafts[key] = text
        if convId == nil {
            newChatInstanceToken = UUID()
        }
        draftRevision &+= 1
    }

    func openNewChatClean() {
        newChatInstanceToken = UUID()
        if !navPath.isEmpty {
            navPath = []
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 55_000_000)
                self.navPath = [.newChat]
            }
        } else {
            navPath = [.newChat]
        }
    }

    func consumePendingJumpIfNeeded() {
        guard let jump = pendingJumpAfterModal else { return }
        pendingJumpAfterModal = nil
        Router.shared.tab = .sessions
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 50_000_000)
            switch jump {
            case .newChat:
                self.openNewChatClean()
            case .chat(let cid, let title):
                self.openConversation(sid: cid, title: title)
            }
        }
    }
}

// MARK: - 首栏入口：四级状态单色会话列表（已回答 -> 运行中 -> 历史会话 -> 已归档）

struct AgyWorkspaceView: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("aitown.appearance") private var appearanceRaw: String = AppAppearance.system.rawValue
    @Bindable private var controller = AgyWebController.shared
    @State private var searchText = ""
    @State private var showArchived = true
    @State private var renameTarget: AgyConvSummary?
    @State private var renameText = ""

    private var filtered: [AgyConvSummary] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return controller.conversations }
        return controller.conversations.filter { c in
            c.title.lowercased().contains(q) || c.summary.lowercased().contains(q) || c.folderName.lowercased().contains(q)
        }
    }

    // 1. 回答完毕未读 -> 最前面
    private var answeredList: [AgyConvSummary] {
        filtered.filter { !$0.archived && !$0.running && $0.answered }
    }

    // 2. 正在运行中 -> 中间
    private var runningList: [AgyConvSummary] {
        filtered.filter { !$0.archived && $0.running }
    }

    // 3. 历史会话 -> 底下（置顶项排在历史会话最上方）
    private var historyList: [AgyConvSummary] {
        let base = filtered.filter { !$0.archived && !$0.running && !$0.answered }
        return base.filter(\.pinned) + base.filter { !$0.pinned }
    }

    // 4. 归档会话 -> 最最最底下
    private var archivedList: [AgyConvSummary] {
        filtered.filter(\.archived)
    }

    private var hasAnyMatch: Bool {
        !answeredList.isEmpty || !runningList.isEmpty || !historyList.isEmpty || !archivedList.isEmpty
    }

    var body: some View {
        NavigationStack(path: $controller.navPath) {
            workspaceListContent
                .navigationTitle("工作台")
                .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索对话与项目")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            appearanceRaw = (colorScheme == .dark) ? AppAppearance.light.rawValue : AppAppearance.dark.rawValue
                        } label: {
                            Image(systemName: colorScheme == .dark ? "sun.max" : "moon")
                        }
                        .accessibilityLabel("切换主题")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            controller.navPath.append(.newChat)
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("新建对话")
                    }
                }
                .navigationDestination(for: AgyRoute.self) { route in
                    switch route {
                    case .chat(let id, let title):
                        NativeAgyChatView(convId: id, initialTitle: title)
                            .id(id)
                    case .newChat:
                        NativeAgyChatView(convId: nil, initialTitle: "新对话")
                            .id(controller.newChatInstanceToken)
                    }
                }
                .refreshable {
                    await controller.refreshList(store: store, force: true)
                    let s = store
                    Task(priority: .utility) {
                        await AgyWebController.shared.prefetchPriorityDetails(store: s, maxBatch: 4)
                    }
                }
                .onAppear {
                    Task { await controller.refreshList(store: store, silent: true, force: true) }
                }
                .onChange(of: Router.shared.tab) { _, newTab in
                    if newTab == .sessions {
                        Task { await controller.refreshList(store: store, silent: true, force: true) }
                    }
                }
                .task {
                    await controller.refreshList(store: store, silent: !controller.conversations.isEmpty)
                    let s = store
                    Task(priority: .utility) {
                        await AgyWebController.shared.prefetchPriorityDetails(store: s, maxBatch: 5)
                    }
                    #if DEBUG
                    if let tapId = ProcessInfo.processInfo.environment["AT_DELAYED_TAP"], !tapId.isEmpty {
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        controller.openConversation(sid: tapId)
                    }
                    #endif
                }
                .alert("重命名对话", isPresented: renameAlertBinding) {
                    TextField("对话标题", text: $renameText)
                    Button("保存") {
                        if let target = renameTarget {
                            Task { await annotate(target, ["title": renameText]) }
                        }
                        renameTarget = nil
                    }
                    Button("取消", role: .cancel) { renameTarget = nil }
                }
        }
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })
    }

    private var workspaceListContent: some View {
        ScrollViewReader { listProxy in
        List {
            if !hasAnyMatch {
                Section {
                    emptyWorkspaceState
                        .listRowBackground(Color.clear)
                }
            }

            // 第一梯队（最前面）：已运行完待查看（超过 1 条支持一键全部已读）
            if !answeredList.isEmpty {
                Section {
                    ForEach(answeredList) { c in convRow(c) }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(T.doneGreen).frame(width: 7, height: 7)
                        Text("已运行完 · 待查看").font(.subheadline.weight(.semibold)).foregroundStyle(T.ink)
                        Text("\(answeredList.count)").font(.subheadline.monospacedDigit()).foregroundStyle(T.sub)
                        Spacer()
                        if answeredList.count >= 2 {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    controller.markAllAnsweredRead(store: store)
                                }
                            } label: {
                                Text("全部已读")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(T.sub)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .textCase(nil)
                }
            }

            // 第二梯队（中间）：正在运行中
            if !runningList.isEmpty {
                Section {
                    ForEach(runningList) { c in convRow(c) }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(T.runningInk).frame(width: 7, height: 7)
                        Text("正在运行").font(.subheadline.weight(.semibold)).foregroundStyle(T.ink)
                        Text("\(runningList.count)").font(.subheadline.monospacedDigit()).foregroundStyle(T.sub)
                        Spacer()
                    }
                    .textCase(nil)
                }
            }

            // 第三梯队（底下）：历史会话
            if !historyList.isEmpty {
                Section {
                    ForEach(historyList) { c in convRow(c) }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("历史会话").font(.subheadline.weight(.semibold)).foregroundStyle(T.sub)
                        Text("\(historyList.count)").font(.subheadline.monospacedDigit()).foregroundStyle(T.faint)
                        Spacer()
                    }
                    .textCase(nil)
                }
            }

            // 第四梯队（最最最底下）：已归档会话
            if !archivedList.isEmpty {
                let expanded = showArchived || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Section {
                    if expanded {
                        ForEach(archivedList) { c in convRow(c) }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("已归档").font(.subheadline.weight(.semibold)).foregroundStyle(T.sub)
                        Text("\(archivedList.count)").font(.subheadline.monospacedDigit()).foregroundStyle(T.faint)
                        Spacer()
                        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showArchived.toggle()
                                }
                            } label: {
                                Text(showArchived ? "收起" : "展开")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(T.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .textCase(nil)
                    .id("ARCHIVED_SECTION_ANCHOR")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .safeAreaInset(edge: .top, spacing: 0) {
            AgyFloatingSpeechMiniBar { cid, title in
                controller.openConversation(sid: cid, title: title)
            }
            .padding(.top, 4)
        }
        #if DEBUG
        .onAppear {
            if ProcessInfo.processInfo.environment["AT_SCROLL_ARCHIVED"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        listProxy.scrollTo("ARCHIVED_SECTION_ANCHOR", anchor: .center)
                    }
                }
            }
        }
        #endif
        }
    }

    private var emptyWorkspaceState: some View {
        VStack(spacing: 10) {
            if controller.loadingList {
                ProgressView()
                Text("正在同步桌面端会话…").font(.footnote).foregroundStyle(T.sub)
            } else {
                Image(systemName: "bubble.left.and.bubble.right").font(.title2).foregroundStyle(T.faint)
                Text("没有匹配的对话").font(.subheadline).foregroundStyle(T.sub)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    // 纯净无头像对话行：明确区分「正在运行（宝蓝徽章+实时进度）」与「已完成（苹果语义绿徽章）」与「历史已读」
    private func convRow(_ c: AgyConvSummary) -> some View {
        let previewText: String = {
            if c.running {
                if !c.liveFocus.isEmpty {
                    if c.liveFocus.contains("正在") || c.liveFocus.hasPrefix("[") {
                        return c.liveFocus
                    }
                    return "正在执行：\(c.liveFocus)"
                }
                return c.summary.isEmpty ? "正在执行推理与工具调用…" : c.summary
            }
            return c.summary.isEmpty ? (c.folderName.isEmpty ? "点击查看对话" : c.folderName) : c.summary
        }()

        return NavigationLink(value: AgyRoute.chat(id: c.id, title: c.title)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 7) {
                    if c.running {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(T.runningInk)
                    } else if c.answered && !c.archived {
                        Circle()
                            .fill(T.doneGreen)
                            .frame(width: 8, height: 8)
                    }

                    Text(c.title)
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(c.archived ? T.sub : T.ink)
                        .lineLimit(1)

                    if c.pinned && !c.archived {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(T.faint)
                    }

                    Spacer(minLength: 6)

                    if c.running {
                        Text(c.stepTotal > 0 ? "运行中 \(c.stepDone)/\(c.stepTotal)" : "运行中")
                            .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3)
                            .background(T.fresh, in: Capsule())
                    } else if c.answered && !c.archived {
                        HStack(spacing: 3.5) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("已完成")
                                .font(.system(size: 11.5, weight: .bold))
                        }
                        .foregroundStyle(T.doneGreen)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3)
                        .background(T.doneGreen.opacity(0.15), in: Capsule())
                    } else {
                        if !c.folderName.isEmpty && c.folderName != "Projects" {
                            Text(c.folderName)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(T.faint)
                                .lineLimit(1)
                        }
                        if let d = c.updatedAt {
                            Text(Fmt.ago(d))
                                .font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(T.sub)
                        }
                    }
                }

                Text(previewText)
                    .font(.system(size: 14.2, weight: c.running ? .medium : .regular))
                    .foregroundStyle(c.running ? T.activeBodyInk : T.sub)
                    .lineSpacing(1.5)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 3)
        }
        .listRowBackground(T.card)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !c.archived && !c.running {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    controller.markRead(id: c.id, unread: !c.answered, store: store)
                } label: {
                    Label(c.answered ? "已读" : "未读", systemImage: c.answered ? "checkmark.message" : "message.badge")
                }
                .tint(c.answered ? Color(.systemGray) : T.fresh)
            }
            if !c.archived {
                Button {
                    Task { await annotate(c, ["pinned": !c.pinned]) }
                } label: {
                    Label(c.pinned ? "取消置顶" : "置顶", systemImage: c.pinned ? "pin.slash" : "pin")
                }
                .tint(Color(.systemGray2))
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                Task { await annotate(c, ["archived": !c.archived]) }
            } label: {
                Label(c.archived ? "恢复" : "归档", systemImage: c.archived ? "tray.and.arrow.up" : "archivebox")
            }
            .tint(Color(.systemGray2))
        }
        .contextMenu {
            if !c.running {
                Button {
                    Task { await speakLatestReply(for: c) }
                } label: {
                    Label("语音播报最新回复", systemImage: "speaker.wave.2")
                }
            }
            if !c.archived && !c.running {
                Button {
                    controller.markRead(id: c.id, unread: !c.answered, store: store)
                } label: {
                    Label(c.answered ? "标为已读（归入历史）" : "标为未读（置顶到已回答）", systemImage: c.answered ? "checkmark.circle" : "circle.fill")
                }
            }
            Button {
                renameText = c.title
                renameTarget = c
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            if !c.archived {
                Button {
                    Task { await annotate(c, ["pinned": !c.pinned]) }
                } label: {
                    Label(c.pinned ? "取消置顶" : "置顶会话", systemImage: c.pinned ? "pin.slash" : "pin")
                }
            }
            Button {
                Task { await annotate(c, ["archived": !c.archived]) }
            } label: {
                Label(c.archived ? "取消归档" : "归档会话", systemImage: "archivebox")
            }
        }
    }

    private func annotate(_ c: AgyConvSummary, _ fields: [String: Any]) async {
        _ = try? await store.backend.post(API.agyNativeAnnotate, ["id": c.id, "annotations": fields])
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        await controller.refreshList(store: store, silent: true, force: true)
    }

    private func speakLatestReply(for c: AgyConvSummary) async {
        if let mem = controller.memoryConversations[c.id],
           let lastMsg = mem.turns.last(where: { $0.role == "assistant" })?.messages.last,
           !lastMsg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            AgySpeechPlayer.shared.toggle(messageId: lastMsg.id, text: lastMsg.text, title: c.title, convId: c.id, store: store)
            return
        }
        guard let j = try? await store.backend.get(API.agyNativeDetail(c.id, rev: "", markRead: false)), j["ok"].bool else { return }
        let parsed = await Task.detached(priority: .userInitiated) {
            AgyParsedConversation.parseOffMain(j)
        }.value
        controller.storeMemoryConversation(parsed, for: c.id)
        if let lastMsg = parsed.turns.last(where: { $0.role == "assistant" })?.messages.last,
           !lastMsg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            AgySpeechPlayer.shared.toggle(messageId: lastMsg.id, text: lastMsg.text, title: c.title, convId: c.id, store: store)
        }
    }
}

// MARK: - 原生 iOS 26 液态玻璃全屏对话页（悬浮 < [未读] · 居中头像胶囊 · 苹果绿/暗岩灰气泡 · 悬浮 + 与液态输入舱）

struct NativeAgyChatView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var convId: String?
    var initialTitle: String

    @State private var title: String = ""
    @State private var running = false
    @State private var currentRev = ""
    @State private var serverTurns: [AgyTurn] = []
    @State private var pendingOptimisticTurns: [AgyTurn] = []
    @State private var visibleTurnLimit: Int = 22
    @State private var loading = true
    @State private var selectedModel: String = "MODEL_PLACEHOLDER_M437"
    @State private var selectedCwd: String = ""
    @State private var userManuallyChangedModel = false

    @State private var isAwayFromBottom = false
    @State private var hasNewBelow = false
    @State private var composerBarHeight: CGFloat = 58
    @State private var lastScrollViewportH: CGFloat = 0
    @State private var keyboardTransitioning = false
    @State private var keyboardFocusTrigger: Int = 0

    @State private var externalQuotesQueue: [AgyQuoteItem] = []
    @State private var externalSilentAppend: Bool = false
    @State private var externalFromSheet: Bool = false
    @State private var activeAnnotateTarget: AgyAnnotateRequest?
    @State private var externalDraftHint: String?
    @State private var dismissDeckTrigger: Int = 0
    @State private var toggleDeckTrigger: Int = 0
    @State private var diffSheetFiles: [AgyEditedFile]?
    @State private var showChatRename = false
    @State private var chatRenameDraft = ""
    @State private var toast: String?
    @AppStorage(AgyTtsVoicePreset.autoPlayKey) private var ttsAutoPlay: Bool = false

    private var controller = AgyWebController.shared
    private var speechPlayer = AgySpeechPlayer.shared

    private var allTurns: [AgyTurn] {
        serverTurns + pendingOptimisticTurns
    }

    private var displayedTurns: ArraySlice<AgyTurn> {
        let total = allTurns.count
        if total <= visibleTurnLimit { return allTurns[...] }
        return allTurns[(total - visibleTurnLimit)...]
    }

    private var hiddenTurnCount: Int {
        max(0, allTurns.count - visibleTurnLimit)
    }

    private var otherAttentionCount: Int {
        controller.conversations.filter { $0.id != convId && !$0.archived && ($0.answered || $0.running) }.count
    }

    private var compactHeaderModelSummary: String {
        let parsed = AgyModelTier.parse(modelID: selectedModel, options: controller.models)
        let effLabel = parsed.tier.effortLabels[parsed.tier.clampedEffort(parsed.effort)]
        return "\(parsed.tier.pillPrefix) · \(effLabel)"
    }

    private var contentSignature: String {
        let last = allTurns.last
        let msgCount = last?.messages.count ?? 0
        let msgChars = last?.messages.last?.text.count ?? (last?.text.count ?? 0)
        return "\(allTurns.count)|\(msgCount)|\(msgChars)|\(running)"
    }

    init(convId: String?, initialTitle: String) {
        _convId = State(initialValue: convId)
        self.initialTitle = initialTitle
        let listRunning = convId.flatMap { cid in
            AgyWebController.shared.conversations.first(where: { $0.id == cid })?.running
        } ?? false
        if let cid = convId, let mem = AgyWebController.shared.memoryConversations[cid] {
            _title = State(initialValue: mem.title.isEmpty ? initialTitle : mem.title)
            _running = State(initialValue: mem.running || listRunning)
            _currentRev = State(initialValue: mem.rev)
            _serverTurns = State(initialValue: mem.turns)
            _selectedModel = State(initialValue: mem.activeModel.isEmpty ? "MODEL_PLACEHOLDER_M437" : mem.activeModel)
            _loading = State(initialValue: false)
        } else {
            _title = State(initialValue: initialTitle)
            _running = State(initialValue: listRunning)
        }
    }

    var body: some View {
        GeometryReader { rootGeo in
            let rootGlobal = rootGeo.frame(in: .global)
            ZStack(alignment: .topLeading) {
                chatScrollSection

                // 液态玻璃原文直选悬浮气泡菜单（引用 · 标注 · 朗读 · 复制）
                AgyFloatingSelectionCalloutOverlay(
                    rootGlobalFrame: rootGlobal,
                    chatTitle: title.isEmpty ? initialTitle : title,
                    convId: convId
                )

                // 120Hz 全屏左边缘侧滑返回手势支持
                InteractivePopSwipeEnabler()
                    .frame(width: 0, height: 0)
            }
        }
        .background(T.chatBg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            if let id = convId {
                controller.activeOpenConvId = id
                if !running {
                    controller.markRead(id: id, unread: false, store: store)
                }
            }
            #if DEBUG
            if let fp = ProcessInfo.processInfo.environment["AT_OPEN_FILE_PREVIEW"], !fp.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                    AgyFilePreviewCenter.shared.activeFile = AgySourcePreviewRequest(path: fp, startLine: 996, endLine: 1020)
                }
            }
            #endif
        }
        .onDisappear {
            if controller.activeOpenConvId == convId {
                controller.activeOpenConvId = nil
            }
            AgySelectionCalloutCenter.shared.clear()
        }
        .onChange(of: controller.memoryConversations[convId ?? ""]?.rev) { _, newRev in
            guard let id = convId, let nr = newRev, !nr.isEmpty, nr != currentRev,
                  let mem = controller.memoryConversations[id] else { return }
            applyParsed(mem, for: id)
        }
        .sheet(isPresented: diffSheetBinding) {
            if let files = diffSheetFiles {
                NativeCodeDiffSheet(files: files) { snippet in
                    externalSilentAppend = false
                    externalFromSheet = true
                    externalQuotesQueue.append(AgyQuoteItem(quote: snippet))
                }
            }
        }
        .sheet(item: Bindable(AgyFilePreviewCenter.shared).activeFile) { req in
            NativeSourceFileSheet(request: req) { snippet in
                externalSilentAppend = false
                externalFromSheet = true
                externalQuotesQueue.append(AgyQuoteItem(quote: snippet))
            }
            .environment(store)
        }
        .sheet(item: $activeAnnotateTarget) { req in
            let existingCount = (controller.savedQuotes[convId ?? "__new__"]?.count ?? 0)
            AgyInlineAnnotateSheet(
                quote: req.quote,
                existingCount: existingCount,
                onAddToBatch: { note in
                    externalSilentAppend = true
                    externalFromSheet = true
                    externalQuotesQueue.append(AgyQuoteItem(quote: req.quote, note: note))
                    withAnimation { toast = "已加入第 \(existingCount + 1) 条批注" }
                },
                onSendImmediately: { note in
                    let item = AgyQuoteItem(quote: req.quote, note: note)
                    Task {
                        await performSend(text: "", annotations: [item], uploadedPaths: [])
                    }
                }
            )
        }
        .fullScreenCover(item: Bindable(AgyFilePreviewCenter.shared).activeImage) { req in
            ImagePathLightboxSheet(path: req.path)
                .environment(store)
        }
        .fullScreenCover(item: Bindable(AgyFilePreviewCenter.shared).activeVideo) { req in
            NativeVideoPlayerSheet(path: req.path)
                .environment(store)
        }
        .overlay(alignment: .top) {
            ToastView(text: $toast)
                .padding(.top, 8)
        }
        .alert("重命名对话", isPresented: $showChatRename) {
            TextField("对话标题", text: $chatRenameDraft)
            Button("保存") {
                let clean = chatRenameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let curId = convId, !clean.isEmpty else { return }
                title = clean
                Task {
                    _ = try? await store.backend.post(API.agyNativeAnnotate, ["id": curId, "annotations": ["title": clean]])
                    await controller.refreshList(store: store, silent: true, force: true)
                }
            }
            Button("取消", role: .cancel) {}
        }
        .task(id: convId) {
            guard let id = convId else {
                loading = false
                return
            }
            if serverTurns.isEmpty {
                if let cached = await LocalCache.loadJSONAsync(key: "agy_conv_\(id)") {
                    let parsed = await Task.detached(priority: .userInitiated) {
                        AgyParsedConversation.parseOffMain(cached)
                    }.value
                    applyParsed(parsed, for: id)
                    loading = false
                }
            }
            await loadDetail(id: id, forceFull: serverTurns.isEmpty)
            while !Task.isCancelled {
                let interval: UInt64 = running ? 2_000_000_000 : 6_000_000_000
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled, let curId = convId else { break }
                await loadDetail(id: curId, forceFull: false)
            }
        }
    }

    private var diffSheetBinding: Binding<Bool> {
        Binding(get: { diffSheetFiles != nil }, set: { if !$0 { diffSheetFiles = nil } })
    }

    // 原生 iOS 26 同轴对齐液态玻璃顶栏：左 < 液态胶囊 + 正中清爽无框标题与模型副标 + 右模型调参液态圆钮（彻底去掉丑头像与拉宽胶囊）
    private var floatingMessagesHeader: some View {
        let displayTitle = title.isEmpty ? initialTitle : title
        let badge = otherAttentionCount

        return ZStack(alignment: .center) {
            LinearGradient(
                colors: [T.chatBg.opacity(0.90), T.chatBg.opacity(0.52), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            HStack(alignment: .center, spacing: 10) {
                GlassEffectContainer {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16.5, weight: .semibold))
                                .foregroundStyle(T.ink)
                            if badge > 0 {
                                Text(badge > 99 ? "99+" : "\(badge)")
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(T.navBadgeInk)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(T.navBadgeBg, in: Capsule())
                            }
                        }
                        .padding(.horizontal, badge > 0 ? 11 : 0)
                        .frame(minWidth: 42, minHeight: 42)
                        .fixedSize(horizontal: true, vertical: false)
                        .glassEffect(.regular, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("返回")
                }

                Spacer(minLength: 6)

                GlassEffectContainer {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        toggleDeckTrigger &+= 1
                    } label: {
                        let hasAssistantReply = allTurns.contains { $0.role == "assistant" }
                        let lastAsst = allTurns.last(where: { $0.role == "assistant" })
                        let sTotal = lastAsst?.stepsChecklist.count ?? 0
                        let sDone = lastAsst?.stepsChecklist.filter { $0.status == "done" }.count ?? 0

                        VStack(spacing: 1) {
                            HStack(spacing: 4) {
                                Text(displayTitle)
                                    .font(.system(size: (running || hasAssistantReply) ? 13.8 : 15, weight: .semibold))
                                    .foregroundStyle(T.ink)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(T.sub)
                            }

                            if running {
                                HStack(spacing: 4) {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .scaleEffect(0.72)
                                        .frame(width: 10, height: 10)
                                        .tint(T.runningInk)
                                    Text(sTotal > 0 ? "正在运行 · \(sDone)/\(sTotal) 步" : "正在运行")
                                        .font(.system(size: 10.8, weight: .bold).monospacedDigit())
                                        .foregroundStyle(T.runningInk)
                                }
                            } else if hasAssistantReply {
                                HStack(spacing: 3.5) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                    Text("已运行完成")
                                        .font(.system(size: 10.8, weight: .semibold))
                                }
                                .foregroundStyle(T.doneGreen)
                            }
                        }
                        .padding(.horizontal, 15)
                        .frame(height: 43)
                        .background(T.chatBg.opacity(0.68), in: Capsule())
                        .glassEffect(.regular, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("chat-title-pill")
                }

                Spacer(minLength: 6)

                GlassEffectContainer {
                    if let curId = convId {
                        Menu {
                            Button {
                                toggleDeckTrigger &+= 1
                            } label: {
                                Label("模型与思考深度（\(compactHeaderModelSummary)）", systemImage: "slider.horizontal.3")
                            }
                            Button {
                                chatRenameDraft = displayTitle
                                showChatRename = true
                            } label: {
                                Label("重命名对话", systemImage: "pencil")
                            }
                            if let lastMsg = allTurns.last(where: { $0.role == "assistant" })?.messages.last, !lastMsg.text.isEmpty {
                                let lastReply = lastMsg.text
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    speechPlayer.toggle(
                                        messageId: lastMsg.id,
                                        text: lastReply,
                                        title: displayTitle,
                                        convId: curId,
                                        store: store
                                    )
                                } label: {
                                    let isSpeakingThis = speechPlayer.activeMessageId == lastMsg.id && speechPlayer.isPlayingOrLoading
                                    Label(isSpeakingThis ? "暂停朗读最新回复" : "语音朗读最新回复", systemImage: isSpeakingThis ? "pause.circle" : "speaker.wave.2")
                                }

                                Button {
                                    UIPasteboard.general.string = lastReply
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation { toast = "已复制最新回复" }
                                } label: {
                                    Label("复制最新回复全文", systemImage: "doc.on.doc")
                                }
                            }
                            Button {
                                ttsAutoPlay.toggle()
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation { toast = ttsAutoPlay ? "已开启新回复自动语音播放" : "已关闭自动语音播放" }
                            } label: {
                                Label(ttsAutoPlay ? "已开启：新回复自动语音" : "新回复自动语音播放", systemImage: ttsAutoPlay ? "speaker.wave.3.fill" : "speaker.slash")
                            }
                            if !running {
                                Button {
                                    controller.markRead(id: curId, unread: true, store: store)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    dismiss()
                                } label: {
                                    Label("标为未读并返回", systemImage: "message.badge")
                                }
                            }
                            Button {
                                present(.settings)
                            } label: {
                                Label("外观与语音设置", systemImage: "gearshape")
                            }
                            Divider()
                            Button(role: .destructive) {
                                Task {
                                    _ = try? await store.backend.post(API.agyNativeAnnotate, ["id": curId, "annotations": ["archived": true]])
                                    await controller.refreshList(store: store, silent: true, force: true)
                                    dismiss()
                                }
                            } label: {
                                Label("归档此对话", systemImage: "archivebox")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(T.ink)
                                .frame(width: 42, height: 42)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }
                        .accessibilityLabel("对话菜单")
                    } else {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            toggleDeckTrigger &+= 1
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundStyle(T.ink)
                                .frame(width: 42, height: 42)
                                .glassEffect(.regular, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("模型与附件")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var floatingComposerInset: some View {
        AgyIsolatedComposerBar(
            convId: convId,
            running: running,
            selectedModel: $selectedModel,
            userManuallyChangedModel: $userManuallyChangedModel,
            externalQuotesQueue: $externalQuotesQueue,
            externalSilentAppend: $externalSilentAppend,
            externalFromSheet: $externalFromSheet,
            externalDraftHint: $externalDraftHint,
            dismissDeckTrigger: dismissDeckTrigger,
            toggleDeckTrigger: toggleDeckTrigger,
            onFocusChanged: { focused in
                if focused {
                    keyboardFocusTrigger &+= 1
                }
            },
            onToast: { msg in withAnimation { toast = msg } },
            onStop: {
                guard let curId = convId else { return }
                Task {
                    _ = try? await store.backend.post(API.agyNativeStop, ["id": curId])
                    await loadDetail(id: curId, forceFull: true)
                }
            },
            onSend: { text, annotations, uploadedPaths in
                await performSend(text: text, annotations: annotations, uploadedPaths: uploadedPaths)
            }
        )
    }

    private var chatScrollSection: some View {
        let lastTurnId = displayedTurns.last?.id
        return ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if convId != nil && loading && allTurns.isEmpty {
                            VStack(spacing: 12) {
                                ProgressView()
                                Text("正在同步对话记录…")
                                    .font(.footnote)
                                    .foregroundStyle(T.sub)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                        } else {
                            if convId == nil && allTurns.isEmpty {
                                newConversationHeader
                            }

                            if hiddenTurnCount > 0 {
                                HStack {
                                    Spacer()
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        visibleTurnLimit += 24
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "clock.arrow.circlepath")
                                                .font(.caption2.weight(.semibold))
                                            Text("查看更早的 \(hiddenTurnCount) 轮记录")
                                                .font(.caption.weight(.medium))
                                        }
                                        .foregroundStyle(T.sub)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 6.5)
                                        .background(T.incomingBubble.opacity(0.75), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                }
                            }

                            let sliceArray = Array(displayedTurns)
                            ForEach(Array(sliceArray.enumerated()), id: \.element.id) { idx, turn in
                                if let stamp = chatTimeStampIfNeeded(at: idx, in: sliceArray) {
                                    Text(stamp)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(T.faint)
                                        .frame(maxWidth: .infinity)
                                        .padding(.top, idx == 0 ? 2 : 6)
                                }

                                AgyTurnRowView(
                                    turn: turn,
                                    isLastTurn: turn.id == lastTurnId,
                                    isChatRunning: running,
                                    convId: convId,
                                    chatTitle: title.isEmpty ? initialTitle : title,
                                    onQuoteSelected: { snippet in
                                        externalSilentAppend = false
                                        externalFromSheet = false
                                        externalQuotesQueue.append(AgyQuoteItem(quote: snippet))
                                    },
                                    onAnnotateSelected: { snippet in
                                        activeAnnotateTarget = AgyAnnotateRequest(quote: snippet)
                                    },
                                    onOpenDiff: { files in
                                        diffSheetFiles = files
                                    },
                                    onToast: { msg in
                                        withAnimation { toast = msg }
                                    }
                                )
                                .equatable()
                            }

                            if running {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(T.runningInk)
                                    Text("正在运行")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(T.runningInk)
                                    Text("·")
                                        .font(.footnote.weight(.bold))
                                        .foregroundStyle(T.faint)
                                    Text(currentLiveFocusText)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(T.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let curId = convId {
                                        Button {
                                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                            Task {
                                                _ = try? await store.backend.post(API.agyNativeStop, ["id": curId])
                                                await loadDetail(id: curId, forceFull: true)
                                            }
                                        } label: {
                                            Text("停止")
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundStyle(T.coral)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(T.coral.opacity(0.16), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.leading, 13)
                                .padding(.trailing, 8)
                                .padding(.vertical, 8)
                                .background(T.incomingBubble, in: Capsule())
                                .overlay(Capsule().strokeBorder(T.runningInk.opacity(0.36), lineWidth: 0.9))
                            } else if let lastT = sliceArray.last, lastT.role == "assistant" {
                                let timeSuffix = lastT.createdAt.map { " · \(Fmt.hm($0))" } ?? ""
                                HStack(spacing: 5) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(T.doneGreen)
                                    Text("本次运行已完成\(timeSuffix)")
                                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(T.doneGreen)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5.5)
                                .background(T.doneGreen.opacity(0.10), in: Capsule())
                            }
                        }

                        Color.clear
                            .frame(height: 8)
                            .id("CHAT_BOTTOM")
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                    .background(
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                dismissDeckTrigger &+= 1
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            }
                    )
                }
                .defaultScrollAnchor(.bottom)
                .scrollEdgeEffectStyle(.soft, for: .all)
                .scrollDismissesKeyboard(.immediately)
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    geo.containerSize.height
                } action: { oldH, newH in
                    // 当键盘弹起导致可视区缩小且原本就在底部时，自动将最新消息平滑上推到键盘上方
                    if oldH > 0 && newH < oldH - 50 && (!isAwayFromBottom || keyboardTransitioning) && !allTurns.isEmpty {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        }
                    }
                    lastScrollViewportH = newH
                }
                .onScrollGeometryChange(for: Bool.self) { geo in
                    let distanceFromBottom = geo.contentSize.height - geo.visibleRect.maxY
                    return geo.contentSize.height > geo.containerSize.height + 20 && distanceFromBottom > 56
                } action: { _, away in
                    if keyboardTransitioning && away { return }
                    if isAwayFromBottom != away {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                            isAwayFromBottom = away
                        }
                        if !away {
                            hasNewBelow = false
                        }
                    }
                }
                .onScrollPhaseChange { _, newPhase in
                    if newPhase == .interacting {
                        if AgySelectionCalloutCenter.shared.active != nil {
                            AgySelectionCalloutCenter.shared.clear()
                        }
                        dismissDeckTrigger &+= 1
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        floatingMessagesHeader
                        if speechPlayer.isActive && (speechPlayer.activeMessageId == "selection" || (speechPlayer.activeConvId != nil && speechPlayer.activeConvId != convId)) {
                            AgyFloatingSpeechMiniBar { targetCid, targetTitle in
                                if targetCid != convId {
                                    controller.openConversation(sid: targetCid, title: targetTitle)
                                }
                            }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    floatingComposerInset
                        .onGeometryChange(for: CGFloat.self) { geo in
                            geo.size.height
                        } action: { newH in
                            let prevH = composerBarHeight
                            if abs(prevH - newH) > 1 {
                                composerBarHeight = newH
                                if newH > prevH + 10 && (!isAwayFromBottom || keyboardTransitioning) && !allTurns.isEmpty {
                                    keyboardTransitioning = true
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                                    }
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 280_000_000)
                                        keyboardTransitioning = false
                                    }
                                }
                            }
                        }
                }
                .onChange(of: keyboardFocusTrigger) { _, _ in
                    guard !isAwayFromBottom, !allTurns.isEmpty else { return }
                    keyboardTransitioning = true
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 130_000_000)
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        }
                        try? await Task.sleep(nanoseconds: 170_000_000)
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        }
                        try? await Task.sleep(nanoseconds: 90_000_000)
                        keyboardTransitioning = false
                    }
                }
                .onAppear {
                    if !allTurns.isEmpty {
                        proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        DispatchQueue.main.async {
                            proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        }
                    }
                }
                .onChange(of: contentSignature) { oldSig, newSig in
                    guard oldSig != newSig, !allTurns.isEmpty else { return }
                    if !isAwayFromBottom {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        }
                    } else {
                        hasNewBelow = true
                    }
                }
                .onChange(of: speechPlayer.activeMessageId) { _, newId in
                    guard newId != nil, !isAwayFromBottom, !allTurns.isEmpty else { return }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 60_000_000)
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                        }
                    }
                }

                // 右下角悬浮液态玻璃「↓ 一键到底」圆钮（滚动离开底部 >56pt 即刻浮现，点击直达最底）
                if isAwayFromBottom && !allTurns.isEmpty {
                    GlassEffectContainer {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            hasNewBelow = false
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                                isAwayFromBottom = false
                                proxy.scrollTo("CHAT_BOTTOM", anchor: .bottom)
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(T.ink)
                                    .frame(width: 42, height: 42)
                                    .glassEffect(.regular, in: Circle())
                                    .contentShape(Circle())

                                if hasNewBelow {
                                    Circle()
                                        .fill(T.fresh)
                                        .frame(width: 10, height: 10)
                                        .offset(x: -1, y: 1)
                                }
                            }
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("jump-to-bottom-btn")
                        .accessibilityLabel("回到底部")
                    }
                    .padding(.trailing, 16)
                    .padding(.bottom, composerBarHeight + 10)
                    .zIndex(80)
                    .transition(.scale(scale: 0.82).combined(with: .opacity))
                }
            }
        }
    }

    private var currentLiveFocusText: String {
        if let last = allTurns.last(where: { $0.role == "assistant" }), !last.liveFocus.isEmpty {
            return last.liveFocus
        }
        return "桌面端正在推理与执行…"
    }

    private func chatTimeStampIfNeeded(at idx: Int, in list: [AgyTurn]) -> String? {
        guard let cur = list[idx].createdAt else { return nil }
        if idx > 0 {
            if let prev = list[idx - 1].createdAt, cur.timeIntervalSince(prev) < 600 {
                return nil
            } else if list[idx - 1].createdAt == nil {
                return nil
            }
        }
        let cal = Calendar.current
        let hm = Fmt.hm(cur)
        if cal.isDateInToday(cur) { return "今天 \(hm)" }
        if cal.isDateInYesterday(cur) { return "昨天 \(hm)" }
        return "\(Fmt.md(cur)) \(hm)"
    }

    private var newConversationHeader: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("新建同步对话")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(T.ink)
                Text("发出的消息、图片与源码引用实时同步到 Mac 桌面端")
                    .font(.footnote)
                    .foregroundStyle(T.sub)
                    .multilineTextAlignment(.center)
            }

            if !store.claudeProjects.isEmpty {
                Menu {
                    Button("默认项目根目录") { selectedCwd = "" }
                    ForEach(store.claudeProjects, id: \.cwd) { p in
                        Button("\(p.name) · \(p.cwd)") { selectedCwd = p.cwd }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(T.sub)
                        Text("工作目录：\(selectedCwd.isEmpty ? "默认" : (selectedCwd as NSString).lastPathComponent)")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(T.ink)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(T.faint)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(T.incomingBubble, in: Capsule())
                }
            }

            HStack(spacing: 8) {
                starterChip("/plan 先出方案") { externalDraftHint = "/plan " }
                starterChip("检查全屋服务") { externalDraftHint = "帮我检查一下全屋主机与常驻服务状态" }
                if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                    starterChip("引用剪贴板") {
                        externalSilentAppend = false
                        externalFromSheet = false
                        externalQuotesQueue.append(AgyQuoteItem(quote: String(clip.prefix(600))))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 44)
        .padding(.bottom, 16)
    }

    private func starterChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(T.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(T.incomingBubble, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func loadDetail(id: String, forceFull: Bool) async {
        let revParam = forceFull ? "" : currentRev
        guard let j = try? await store.backend.get(API.agyNativeDetail(id, rev: revParam, markRead: true)), j["ok"].bool else {
            loading = false
            return
        }
        if j["unchanged"].bool {
            loading = false
            return
        }
        let parsed = await Task.detached(priority: .userInitiated) {
            AgyParsedConversation.parseOffMain(j)
        }.value
        applyParsed(parsed, for: id)
        loading = false
        if !store.demo {
            LocalCache.saveJSON(j, key: "agy_conv_\(id)")
        }
    }

    private func applyParsed(_ p: AgyParsedConversation, for id: String) {
        if !p.rev.isEmpty { currentRev = p.rev }
        if !p.models.isEmpty { controller.models = p.models }
        if !p.title.isEmpty && title != p.title { title = p.title }
        let wasRunning = running
        if running != p.running { running = p.running }
        controller.syncRunningState(id: id, running: p.running)
        if wasRunning && !p.running {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation { toast = "当前任务已运行完成" }
            controller.markRead(id: id, unread: false, store: store)
            if let lastMsg = p.turns.last(where: { $0.role == "assistant" })?.messages.last,
               !lastMsg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let effectiveTitle = p.title.isEmpty ? (title.isEmpty ? initialTitle : title) : p.title
                speechPlayer.autoPlayIfNeeded(
                    messageId: lastMsg.id,
                    text: lastMsg.text,
                    title: effectiveTitle,
                    convId: id,
                    store: store
                )
            }
        }
        if !p.running && controller.pendingAutoSpeakConvId == id {
            controller.pendingAutoSpeakConvId = nil
            if let lastMsg = p.turns.last(where: { $0.role == "assistant" })?.messages.last,
               !lastMsg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let effectiveTitle = p.title.isEmpty ? (title.isEmpty ? initialTitle : title) : p.title
                speechPlayer.startPlayback(
                    messageId: lastMsg.id,
                    text: lastMsg.text,
                    title: effectiveTitle,
                    convId: id,
                    store: store
                )
            }
        }
        if !userManuallyChangedModel && !p.activeModel.isEmpty && selectedModel != p.activeModel {
            selectedModel = p.activeModel
        }
        if !pendingOptimisticTurns.isEmpty {
            let recentUsers = p.turns.suffix(10).filter { $0.role == "user" }
            pendingOptimisticTurns.removeAll { opt in
                recentUsers.contains { t in
                    (!opt.text.isEmpty && t.text.contains(opt.text.prefix(20))) ||
                    (!opt.annotations.isEmpty && !t.annotations.isEmpty && t.annotations.first?.quote.prefix(20) == opt.annotations.first?.quote.prefix(20)) ||
                    (!opt.quotes.isEmpty && !t.quotes.isEmpty && t.quotes.first?.prefix(20) == opt.quotes.first?.prefix(20)) ||
                    (opt.text.isEmpty && !opt.images.isEmpty && !t.images.isEmpty)
                }
            }
        }
        if serverTurns != p.turns {
            serverTurns = p.turns
        }
        controller.storeMemoryConversation(p, for: id)
    }

    private func performSend(text: String, annotations: [AgyQuoteItem], uploadedPaths: [String]) async {
        isAwayFromBottom = false
        hasNewBelow = false
        let plainQuotes = annotations.map(\.quote).filter { !$0.isEmpty }
        let optTurn = AgyTurn(optimisticUserText: text, quotes: plainQuotes, annotations: annotations, localPaths: uploadedPaths, queued: running)
        pendingOptimisticTurns.append(optTurn)
        running = true
        if let id = convId {
            controller.syncRunningState(id: id, running: true)
        }
        currentRev = ""

        let annDicts: [[String: String]] = annotations.map { ["quote": $0.quote, "note": $0.note.trimmingCharacters(in: .whitespacesAndNewlines)] }
        var payload: [String: Any] = [
            "text": text,
            "quotes": plainQuotes,
            "annotations": annDicts,
            "imagePaths": uploadedPaths,
            "model": selectedModel,
        ]
        if let id = convId {
            payload["id"] = id
        } else {
            payload["cwd"] = selectedCwd
        }

        do {
            let res = try await store.backend.post(API.agyNativeSend, payload)
            let finalId = res["id"].str
            if !finalId.isEmpty {
                convId = finalId
                try? await Task.sleep(nanoseconds: 450_000_000)
                await loadDetail(id: finalId, forceFull: true)
                await controller.refreshList(store: store, silent: true, force: true)
            }
        } catch {
            pendingOptimisticTurns.removeAll { $0.id == optTurn.id }
            withAnimation { toast = "发送失败：\(error.localizedDescription)" }
        }
    }
}

// MARK: - 苹果 iOS 26 信息 × 电报无框对话气泡（右侧鲜活苹果绿 #30D158 · 左侧暗岩灰 #262629 · 过程单胶囊）

private struct AgyTurnRowView: View, Equatable {
    let turn: AgyTurn
    let isLastTurn: Bool
    let isChatRunning: Bool
    let convId: String?
    let chatTitle: String
    var onQuoteSelected: (String) -> Void
    var onAnnotateSelected: (String) -> Void
    var onOpenDiff: ([AgyEditedFile]) -> Void
    var onToast: (String) -> Void

    @State private var showThinking = false

    static func == (lhs: AgyTurnRowView, rhs: AgyTurnRowView) -> Bool {
        lhs.turn == rhs.turn && lhs.isLastTurn == rhs.isLastTurn && lhs.isChatRunning == rhs.isChatRunning && lhs.convId == rhs.convId && lhs.chatTitle == rhs.chatTitle
    }

    private var outgoingShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 20,
            bottomLeadingRadius: 20,
            bottomTrailingRadius: 5,
            topTrailingRadius: 20,
            style: .continuous
        )
    }

    private var incomingShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 20,
            bottomLeadingRadius: 5,
            bottomTrailingRadius: 20,
            topTrailingRadius: 20,
            style: .continuous
        )
    }

    var body: some View {
        if turn.role == "user" {
            userBubbleView
        } else {
            assistantTurnView
        }
    }

    // 右侧发件气泡：原生苹果信息鲜活绿 #30D158 + 右下微尾角 + 电报半透白引用条
    private var userBubbleView: some View {
        let paths = turn.images.map(\.effectivePath)
        return HStack(spacing: 0) {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                if !paths.isEmpty {
                    AgyCompactImageGrid(paths: paths, alignment: .trailing)
                }

                if !turn.videos.isEmpty {
                    AgyCompactVideoGrid(videos: turn.videos, alignment: .trailing)
                }

                if !turn.annotations.isEmpty || !turn.quotes.isEmpty || !turn.text.isEmpty {
                    AgyUserBubbleVoiceWrapper(
                        messageId: "user_\(turn.id)",
                        speakableText: turn.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        chatTitle: chatTitle,
                        convId: convId
                    ) {
                        VStack(alignment: .leading, spacing: 9) {
                        if !turn.annotations.isEmpty {
                            let showNum = turn.annotations.count >= 2
                            ForEach(Array(turn.annotations.enumerated()), id: \.offset) { idx, ann in
                                VStack(alignment: .leading, spacing: 6) {
                                    if !ann.quote.isEmpty {
                                        HStack(alignment: .top, spacing: 7) {
                                            if showNum {
                                                Text("\(idx + 1)")
                                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                                    .foregroundStyle(Color.white)
                                                    .frame(width: 17, height: 17)
                                                    .background(Color.white.opacity(0.24), in: Circle())
                                                    .padding(.top, 1)
                                            } else {
                                                RoundedRectangle(cornerRadius: 1.5)
                                                    .fill(Color.white.opacity(0.88))
                                                    .frame(width: 2.5)
                                            }
                                            Text(ann.quote)
                                                .font(.caption)
                                                .foregroundStyle(Color.white.opacity(0.90))
                                                .lineLimit(3)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }

                                    if !ann.note.isEmpty {
                                        Text(ann.note)
                                            .font(.system(size: 15.8))
                                            .foregroundStyle(Color.white)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.horizontal, 3)
                                    }
                                }
                            }
                            if !turn.text.isEmpty {
                                Rectangle()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(height: 0.5)
                                    .padding(.vertical, 1)
                            }
                        } else {
                            ForEach(turn.quotes, id: \.self) { q in
                                HStack(alignment: .top, spacing: 7) {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(Color.white.opacity(0.88))
                                        .frame(width: 2.5)
                                    Text(q)
                                        .font(.caption)
                                        .foregroundStyle(Color.white.opacity(0.92))
                                        .lineLimit(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }

                        if !turn.text.isEmpty {
                            AgyInlineSelectableTextView(
                                attributedText: turn.userAttributed,
                                shrinkToFitWidth: true,
                                onQuote: onQuoteSelected,
                                onAnnotate: onAnnotateSelected,
                                onCopied: { onToast("已复制") }
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9.5)
                    .background {
                        T.OutgoingViewportBubbleFill(shape: outgoingShape)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("chat-bubble")
                    .modifier(AgySwipeToQuoteModifier(quoteText: turn.text) { q in
                        onQuoteSelected(q)
                    })
                    }
                }

                if turn.queued {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 10, weight: .semibold))
                        Text("已排队，上条完成后自动发出")
                            .font(.caption2)
                    }
                    .foregroundStyle(T.sub)
                    .padding(.trailing, 4)
                }
            }
        }
    }

    // 左侧收件气泡：过程全部浓缩为一枚电报风胶囊 + 原生苹果信息 #262629 圆润气泡（零叠框感）
    private var assistantTurnView: some View {
        let intermediateLogs = turn.messages.count > 1 ? Array(turn.messages.dropLast()) : []
        let primaryMessage = turn.messages.last
        let hasActivity = !turn.exploredFiles.isEmpty || !turn.commands.isEmpty || !turn.stepsChecklist.isEmpty || !intermediateLogs.isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            if hasActivity {
                AgyCompactActivityPill(
                    isTurnRunning: isLastTurn && isChatRunning,
                    steps: turn.stepsChecklist,
                    explored: turn.exploredFiles,
                    commands: turn.commands,
                    intermediateLogs: intermediateLogs,
                    onQuoteSelected: onQuoteSelected,
                    onAnnotateSelected: onAnnotateSelected,
                    onCopied: { onToast("已复制") }
                )
            }

            ForEach(intermediateLogs) { m in
                if !m.images.isEmpty {
                    AgyCompactImageGrid(paths: m.images.map(\.effectivePath), alignment: .leading)
                }
                if !m.videos.isEmpty {
                    AgyCompactVideoGrid(videos: m.videos, alignment: .leading)
                }
            }

            if let msg = primaryMessage {
                primaryAssistantMessageView(msg)
            }

            AgyAssistantActionRow(
                primaryMessage: primaryMessage,
                editedFiles: turn.editedFiles,
                chatTitle: chatTitle,
                convId: convId,
                onOpenDiff: onOpenDiff
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 18)
    }

    private func primaryAssistantMessageView(_ msg: AgyAssistantMessage) -> some View {
        let msgImagePaths = msg.images.map(\.effectivePath)
        let demoSel = isLastTurn && ProcessInfo.processInfo.environment["AT_DEMO_SELECTION"] == "1"

        return VStack(alignment: .leading, spacing: 8) {
            if !msg.segments.isEmpty || !msg.thinking.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    if !msg.thinking.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    showThinking.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("思考过程")
                                        .font(.caption.weight(.medium))
                                    Image(systemName: showThinking ? "chevron.up" : "chevron.right")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .foregroundStyle(T.faint)
                            }
                            .buttonStyle(.plain)

                            if showThinking {
                                Text(msg.thinking)
                                    .font(.caption)
                                    .foregroundStyle(T.sub)
                                    .lineSpacing(3)
                                    .padding(.bottom, 2)
                            }
                        }
                    }

                    if !msg.segments.isEmpty {
                        CompiledSegmentsView(
                            segments: msg.segments,
                            demoSelectFirstProse: demoSel,
                            onQuoteSelected: onQuoteSelected,
                            onAnnotateSelected: onAnnotateSelected,
                            onCopied: { onToast("已复制") }
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(incomingShape.fill(T.incomingBubble))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("chat-bubble")
                .modifier(AgySwipeToQuoteModifier(quoteText: msg.text) { q in
                    onQuoteSelected(q)
                })
            }

            if !msgImagePaths.isEmpty {
                AgyCompactImageGrid(paths: msgImagePaths, alignment: .leading)
            }

            if !msg.videos.isEmpty {
                AgyCompactVideoGrid(videos: msg.videos, alignment: .leading)
            }
        }
    }

    // 克制单色文件变更胶囊（去除左侧花哨红绿斑点，点开 Diff 面板再看代码红绿行）
    fileprivate static func makeEditedFilesPill(_ files: [AgyEditedFile], onOpenDiff: @escaping ([AgyEditedFile]) -> Void) -> some View {
        let totalAdd = files.reduce(0) { $0 + $1.added }
        let totalRem = files.reduce(0) { $0 + $1.removed }
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpenDiff(files)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(T.sub)
                Text("已更改 \(files.count) 个文件")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(T.ink)
                if totalAdd > 0 || totalRem > 0 {
                    HStack(spacing: 4) {
                        if totalAdd > 0 {
                            Text("+\(totalAdd)")
                        }
                        if totalRem > 0 {
                            Text("-\(totalRem)")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(T.sub)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(T.faint)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 6.5)
            .background(T.incomingBubble, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// AI 收件气泡底部语音胶囊 + 文件变更胶囊同行自适应排布（未播时并排一行极简清爽，点开朗读后平滑展开为全宽进度条）
private struct AgyAssistantActionRow: View {
    let primaryMessage: AgyAssistantMessage?
    let editedFiles: [AgyEditedFile]
    let chatTitle: String
    let convId: String?
    var onOpenDiff: ([AgyEditedFile]) -> Void

    @Bindable private var player = AgySpeechPlayer.shared

    private var speakableMessage: AgyAssistantMessage? {
        guard let m = primaryMessage, !m.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return m
    }

    var body: some View {
        if let msg = speakableMessage {
            let expanded = player.activeMessageId == msg.id && player.status != .idle
            let voiceBar = AgyBubbleVoiceBar(
                messageId: msg.id,
                text: msg.text,
                chatTitle: chatTitle,
                convId: convId,
                prewarmedUrl: msg.ttsReady ? msg.ttsUrl : "",
                prewarmedDuration: msg.ttsDuration
            )
            if expanded {
                VStack(alignment: .leading, spacing: 7) {
                    voiceBar
                    if !editedFiles.isEmpty {
                        AgyTurnRowView.makeEditedFilesPill(editedFiles, onOpenDiff: onOpenDiff)
                    }
                }
            } else if !editedFiles.isEmpty {
                HStack(spacing: 8) {
                    voiceBar
                    AgyTurnRowView.makeEditedFilesPill(editedFiles, onOpenDiff: onOpenDiff)
                }
            } else {
                voiceBar
            }
        } else if !editedFiles.isEmpty {
            AgyTurnRowView.makeEditedFilesPill(editedFiles, onOpenDiff: onOpenDiff)
        }
    }
}

/// 发件用户气泡横向语音包裹器（平时仅在深海宝蓝气泡左侧底角轻挂 28pt 小喇叭、零纵向增高；点击后在气泡下方展开进度条）
private struct AgyUserBubbleVoiceWrapper<Bubble: View>: View {
    let messageId: String
    let speakableText: String
    let chatTitle: String
    let convId: String?
    @ViewBuilder var bubble: Bubble

    @Bindable private var player = AgySpeechPlayer.shared

    var body: some View {
        if speakableText.isEmpty {
            bubble
        } else {
            let expanded = player.activeMessageId == messageId && player.status != .idle
            if expanded {
                VStack(alignment: .trailing, spacing: 7) {
                    bubble
                    AgyBubbleVoiceBar(messageId: messageId, text: speakableText, chatTitle: chatTitle, convId: convId)
                        .frame(maxWidth: 300)
                }
            } else {
                HStack(alignment: .bottom, spacing: 7) {
                    AgyBubbleVoiceBar(messageId: messageId, text: speakableText, chatTitle: chatTitle, convId: convId, compactIconOnly: true)
                    bubble
                }
            }
        }
    }
}

// MARK: - 过程单胶囊折叠器（纯银灰中性胶囊，零刺眼绿标）

private struct AgyCompactActivityPill: View {
    var isTurnRunning: Bool = false
    var steps: [AgyStepItem]
    var explored: [String]
    var commands: [String]
    var intermediateLogs: [AgyAssistantMessage]
    var onQuoteSelected: (String) -> Void
    var onAnnotateSelected: (String) -> Void
    var onCopied: () -> Void

    @State private var expanded = false

    private var activeStep: AgyStepItem? {
        guard isTurnRunning else { return nil }
        return steps.first(where: { $0.status == "in_progress" })
    }

    private var summaryText: String {
        if let active = activeStep {
            let doneCount = steps.filter { $0.status == "done" }.count
            return steps.count > 0 ? "正在执行 (\(doneCount)/\(steps.count))：\(active.title)" : "正在执行：\(active.title)"
        }
        var parts: [String] = []
        if !steps.isEmpty {
            let doneCount = steps.filter { $0.status == "done" }.count
            parts.append(isTurnRunning ? "已推进 \(doneCount)/\(steps.count) 步" : "已完成 \(doneCount > 0 ? doneCount : steps.count) 步")
        }
        if !explored.isEmpty {
            parts.append("探索 \(explored.count) 个文件")
        }
        if !commands.isEmpty {
            parts.append("运行 \(commands.count) 条命令")
        }
        if parts.isEmpty && !intermediateLogs.isEmpty {
            parts.append("\(intermediateLogs.count) 条执行记录")
        }
        let joined = parts.joined(separator: " · ")
        if isTurnRunning {
            return joined.isEmpty ? "正在执行步骤…" : "运行中 · \(joined)"
        }
        return joined
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    if isTurnRunning {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(T.runningInk)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(T.doneGreen)
                    }
                    Text(summaryText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isTurnRunning ? T.activeBodyInk : T.sub)
                        .lineLimit(1)
                    Image(systemName: expanded ? "chevron.up" : "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(T.faint)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(T.incomingBubble, in: Capsule())
                .overlay {
                    if isTurnRunning {
                        Capsule().strokeBorder(T.runningInk.opacity(0.32), lineWidth: 0.8)
                    }
                }
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(steps) { st in
                        let effectiveDone = st.status == "done" || (!isTurnRunning && st.status == "in_progress")
                        let effectiveActive = isTurnRunning && st.status == "in_progress"
                        HStack(alignment: .top, spacing: 8) {
                            if effectiveActive {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(T.runningInk)
                                    .frame(width: 13, height: 13)
                                    .padding(.top, 1.5)
                            } else {
                                Image(systemName: effectiveDone ? "checkmark.circle.fill" : (st.status == "failed" ? "exclamationmark.circle.fill" : "circle.dotted"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(effectiveDone ? T.doneGreen : (st.status == "failed" ? T.coral : T.sub))
                                    .padding(.top, 1.5)
                            }
                            Text(st.title)
                                .font(.caption.weight(effectiveActive ? .semibold : .regular))
                                .foregroundStyle(effectiveActive ? T.ink : (st.status == "pending" ? T.sub : T.ink))
                        }
                    }

                    if !explored.isEmpty {
                        Text("已读文件：" + explored.joined(separator: "、"))
                            .font(.caption2)
                            .foregroundStyle(T.sub)
                    }

                    ForEach(Array(commands.prefix(6).enumerated()), id: \.offset) { _, cmd in
                        HStack(spacing: 5) {
                            Image(systemName: "terminal")
                                .font(.system(size: 10))
                                .foregroundStyle(T.faint)
                            Text(cmd.replacingOccurrences(of: "\n", with: " "))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(T.sub)
                                .lineLimit(1)
                        }
                    }

                    if !intermediateLogs.isEmpty {
                        Divider()
                        ForEach(intermediateLogs) { m in
                            CompiledSegmentsView(
                                segments: m.compactSegments.isEmpty ? m.segments : m.compactSegments,
                                demoSelectFirstProse: false,
                                onQuoteSelected: onQuoteSelected,
                                onAnnotateSelected: onAnnotateSelected,
                                onCopied: onCopied
                            )
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(T.incomingBubble, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .topLeading)))
            }
        }
    }
}

// MARK: - 1:1 原生苹果 iOS 26 信息页悬浮液态玻璃输入栏（左侧独立 + 玻璃圆钮 + 右侧全胶囊液态输入舱）

private struct AgyIsolatedComposerBar: View {
    @Environment(Store.self) private var store
    let convId: String?
    let running: Bool
    @Binding var selectedModel: String
    @Binding var userManuallyChangedModel: Bool
    @Binding var externalQuotesQueue: [AgyQuoteItem]
    @Binding var externalSilentAppend: Bool
    @Binding var externalFromSheet: Bool
    @Binding var externalDraftHint: String?
    let dismissDeckTrigger: Int
    let toggleDeckTrigger: Int
    var onFocusChanged: (Bool) -> Void = { _ in }
    var onToast: (String) -> Void
    var onStop: () -> Void
    var onSend: (String, [AgyQuoteItem], [String]) async -> Void

    @State private var draft: String = ""
    @State private var quotes: [AgyQuoteItem] = []
    @State private var expandedQuoteIdx: Int?
    @State private var editingSingleNote: Bool = false
    @State private var annotationsCollapsed: Bool = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var attachedPhotos: [(id: UUID, image: UIImage, data: Data)] = []
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var sending = false

    @State private var showModelSliders = false
    @State private var sliderTierIndex: Int = AgyModelTier.carbon.rawValue
    @State private var sliderEffortIndex: Int = 1

    private enum ComposerFocusTarget: Hashable {
        case main
        case note(UUID)
    }

    @FocusState private var composerFocus: ComposerFocusTarget?
    @State private var focusRequestToken: Int = 0
    @State private var voice = VoiceInputController()

    private var controller: AgyWebController { .shared }
    private var storageKey: String { convId ?? "__new__" }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !quotes.isEmpty ||
        !attachedPhotos.isEmpty
    }

    private var activeTier: AgyModelTier {
        AgyModelTier(rawValue: sliderTierIndex) ?? .carbon
    }

    private var extraVendorModels: [AgyModelOption] {
        controller.models.filter { !AgyModelTier.isSliderManaged($0) }
    }

    private var activeVendorModel: AgyModelOption? {
        extraVendorModels.first(where: { $0.id == selectedModel })
    }

    private var compactModelPillTitle: String {
        if let ext = activeVendorModel {
            return AgyModelTier.compactVendorLabel(ext.label)
        }
        let parsed = AgyModelTier.parse(modelID: selectedModel, options: controller.models)
        let effLabel = parsed.tier.effortLabels[parsed.tier.clampedEffort(parsed.effort)]
        return "\(parsed.tier.pillPrefix) \(effLabel)"
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 底部柔和光学渐隐，彻底移除矩形底板，让消息在悬浮玻璃胶囊背后顺滑掠过
            LinearGradient(
                colors: [Color.clear, T.chatBg.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)

            GlassEffectContainer(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    if showModelSliders {
                        AgyModelSliderDeck(
                            tierIndex: $sliderTierIndex,
                            effortIndex: $sliderEffortIndex,
                            resolvedLabel: activeVendorModel?.label ?? activeTier.cleanDisplayHeader(effortIndex: sliderEffortIndex),
                            extraModels: extraVendorModels,
                            selectedModelID: selectedModel,
                            onSelectExtraModel: { opt in
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                userManuallyChangedModel = true
                                selectedModel = opt.id
                            },
                            onPickPhoto: {
                                showModelSliders = false
                                showPhotoPicker = true
                            },
                            onOpenCamera: {
                                showModelSliders = false
                                showCamera = true
                            },
                            onPasteImage: {
                                showModelSliders = false
                                pasteClipboardImage()
                            },
                            onInsertSlash: { cmd in
                                showModelSliders = false
                                prependSlash(cmd)
                            },
                            onChanged: { applySlidersToSelectedModel() },
                            onClose: {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                    showModelSliders = false
                                }
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if !quotes.isEmpty {
                        quotesStripView
                    }

                    if !attachedPhotos.isEmpty {
                        attachedPhotosStripView
                    }

                    if voice.recording || voice.transcribing {
                        officialVoiceStripView
                    }

                    floatingMessagesInputRow
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $pickedItems,
            maxSelectionCount: 12,
            selectionBehavior: .ordered,
            matching: .images
        )
        .onChange(of: pickedItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                for item in newItems {
                    if attachedPhotos.count >= 12 { break }
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let pair = await Task.detached(priority: .userInitiated, operation: { () -> (UIImage, Data)? in
                           guard let ui = UIImage(data: data),
                                 let jpg = ui.jpegData(compressionQuality: 0.85) else { return nil }
                           return (ui, jpg)
                       }).value {
                        attachedPhotos.append((UUID(), pair.0, pair.1))
                    }
                }
                pickedItems = []
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            NativeCameraCapture { ui in
                if let ui, let jpg = ui.jpegData(compressionQuality: 0.85) {
                    attachedPhotos.append((UUID(), ui, jpg))
                }
            }
            .ignoresSafeArea()
        }
        .onAppear {
            draft = controller.savedDrafts[storageKey] ?? ""
            quotes = controller.savedQuotes[storageKey] ?? []
            syncSlidersFromSelectedModel()
            if convId == nil {
                composerFocus = .main
            }
            #if DEBUG
            let env = ProcessInfo.processInfo.environment
            if env["AT_SHOW_SLIDERS"] == "1" {
                syncSlidersFromSelectedModel()
                showModelSliders = true
            }
            if env["AT_SHOW_VOICE_BAR"] == "1" {
                voice.recording = true
                voice.seconds = 4
                voice.bars = [0.22, 0.38, 0.65, 0.88, 0.54, 0.94, 0.72, 0.41, 0.83, 0.96, 0.62, 0.45, 0.78, 0.52]
            }
            #endif
        }
        .onChange(of: convId) { _, newId in
            let k = newId ?? "__new__"
            draft = controller.savedDrafts[k] ?? ""
            quotes = controller.savedQuotes[k] ?? []
        }
        .onChange(of: controller.draftRevision) { _, _ in
            let next = controller.savedDrafts[storageKey] ?? ""
            if draft != next {
                draft = next
            }
        }
        .onChange(of: selectedModel) { _, _ in
            syncSlidersFromSelectedModel()
        }
        .onChange(of: draft) { _, val in
            controller.savedDrafts[storageKey] = val
        }
        .onChange(of: quotes) { _, val in
            controller.savedQuotes[storageKey] = val
        }
        .onChange(of: externalQuotesQueue) { _, queue in
            guard !queue.isEmpty else { return }
            let silent = externalSilentAppend
            let cameFromSheet = externalFromSheet
            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                quotes.append(contentsOf: queue)
                annotationsCollapsed = false
            }
            externalQuotesQueue.removeAll()
            externalSilentAppend = false
            externalFromSheet = false
            if !silent {
                if quotes.count == 1 && quotes[0].note.isEmpty && !editingSingleNote {
                    requestFocus(.main, afterSheet: cameFromSheet)
                } else if let last = quotes.last, last.note.isEmpty {
                    requestFocus(.note(last.id), afterSheet: cameFromSheet)
                }
            }
        }
        .onChange(of: externalDraftHint) { _, hint in
            guard let hint else { return }
            if !hint.isEmpty && draft.isEmpty { draft = hint }
            externalDraftHint = nil
            requestFocus(.main, afterSheet: false)
        }
        .onChange(of: dismissDeckTrigger) { _, _ in
            if showModelSliders {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    showModelSliders = false
                }
            }
        }
        .onChange(of: toggleDeckTrigger) { _, _ in
            syncSlidersFromSelectedModel()
            if !showModelSliders {
                composerFocus = nil
            }
            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                showModelSliders.toggle()
            }
        }
        .onChange(of: composerFocus) { _, newFocus in
            let focused = (newFocus != nil)
            onFocusChanged(focused)
            if focused && showModelSliders {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                    showModelSliders = false
                }
            }
        }
        .onChange(of: voice.errorText) { _, err in
            if let err, !err.isEmpty { onToast(err) }
        }
    }

    private var isPairedAnnotationMode: Bool {
        quotes.count >= 2 || editingSingleNote || quotes.contains { !$0.note.isEmpty }
    }

    private var quotesStripView: some View {
        Group {
            if !isPairedAnnotationMode, let first = quotes.first {
                // 单条纯引用轻量胶囊（左滑单气泡快速回复 0 负担，也可一键切入写专属批注）
                let isExpanded = expandedQuoteIdx == 0
                HStack(alignment: isExpanded ? .top : .center, spacing: 8) {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(T.fresh)
                        .padding(.top, isExpanded ? 3 : 0)

                    Text(isExpanded ? first.quote : first.quote.replacingOccurrences(of: "\n", with: " "))
                        .font(.caption)
                        .foregroundStyle(T.ink)
                        .lineLimit(isExpanded ? 4 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                expandedQuoteIdx = isExpanded ? nil : 0
                            }
                        }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                            editingSingleNote = true
                        }
                        if let firstId = quotes.first?.id {
                            requestFocus(.note(firstId), afterSheet: false)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "pencil.line")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("批注")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(T.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.09), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quote-convert-annotate")

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        expandedQuoteIdx = nil
                        editingSingleNote = false
                        quotes.removeAll()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(T.sub)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quote-remove-0")
                    .accessibilityLabel("移除引用")
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: isExpanded ? 14 : 18, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("quote-pill-0")
            } else {
                // 多处引用 / 逐条批注单：纵向编号 ①②③，每一处原文下方自带独立修改意见输入框，彻底告别横向挤成一排
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(T.fresh)
                            Text("逐条批注 · \(quotes.count) 处")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(T.ink)
                        }

                        Spacer()

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                annotationsCollapsed.toggle()
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(annotationsCollapsed ? "展开" : "收起")
                                Image(systemName: annotationsCollapsed ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(T.sub)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            expandedQuoteIdx = nil
                            editingSingleNote = false
                            annotationsCollapsed = false
                            quotes.removeAll()
                        } label: {
                            Text("清空")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(T.sub)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("clear-quotes-btn")
                    }

                    if !annotationsCollapsed {
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach($quotes) { $item in
                                    let idx = quotes.firstIndex(where: { $0.id == item.id }) ?? 0
                                    let isExpanded = expandedQuoteIdx == idx
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(alignment: .top, spacing: 7) {
                                            Text("\(idx + 1)")
                                                .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                                .foregroundStyle(Color.white)
                                                .frame(width: 18, height: 18)
                                                .background(T.fresh, in: Circle())
                                                .padding(.top, 1)

                                            Text(isExpanded ? item.quote : item.quote.replacingOccurrences(of: "\n", with: " "))
                                                .font(.caption)
                                                .foregroundStyle(T.sub)
                                                .lineLimit(isExpanded ? 4 : 2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .onTapGesture {
                                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                                                        expandedQuoteIdx = isExpanded ? nil : idx
                                                    }
                                                }

                                            Button {
                                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                if expandedQuoteIdx == idx { expandedQuoteIdx = nil }
                                                quotes.removeAll { $0.id == item.id }
                                                if quotes.isEmpty { editingSingleNote = false }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.system(size: 14))
                                                    .foregroundStyle(T.faint)
                                                    .frame(width: 22, height: 22)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityIdentifier("quote-remove-\(idx)")
                                        }

                                        HStack(alignment: .top, spacing: 6) {
                                            Image(systemName: "arrow.turn.down.right")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(T.fresh)
                                                .padding(.top, 4)

                                            TextField("针对第 \(idx + 1) 处写修改意见…", text: $item.note, axis: .vertical)
                                                .lineLimit(1...3)
                                                .font(.system(size: 14))
                                                .foregroundStyle(T.ink)
                                                .focused($composerFocus, equals: .note(item.id))
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 6)
                                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                                .accessibilityIdentifier("quote-note-\(idx)")
                                        }
                                    }
                                    .padding(9)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("quote-pill-\(idx)")
                                }
                            }
                        }
                        .frame(maxHeight: quotes.count >= 3 ? 204 : nil)
                    }
                }
                .padding(11)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .accessibilityIdentifier("quote-strip")
    }

    private var attachedPhotosStripView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachedPhotos, id: \.id) { item in
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: item.image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button {
                            attachedPhotos.removeAll { $0.id == item.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(.white, .black.opacity(0.7))
                        }
                        .offset(x: 5, y: -5)
                    }
                    .padding(.top, 5)
                    .padding(.trailing, 5)
                }
            }
        }
    }

    // 液态玻璃 Google 官方流式语音舱
    private var officialVoiceStripView: some View {
        HStack(spacing: 10) {
            if voice.transcribing {
                ProgressView().controlSize(.small).tint(T.fresh)
                Text("正在通过 Google 官方接口转写…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(T.ink)
                Spacer()
            } else {
                Button {
                    voice.cancel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(T.sub)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("取消录音")

                HStack(spacing: 2.5) {
                    ForEach(Array(voice.bars.enumerated()), id: \.offset) { _, lv in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(T.fresh)
                            .frame(width: 2.8, height: max(4, lv * 20))
                    }
                }
                .frame(height: 22)
                .animation(.linear(duration: 0.07), value: voice.bars)

                Text(String(format: "%d:%02d", voice.seconds / 60, voice.seconds % 60))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(T.ink)

                Spacer(minLength: 4)

                Button {
                    voice.stopAndTranscribe(store: store, convId: convId, preText: draft) { recognized in
                        appendRecognizedText(recognized)
                    }
                } label: {
                    Text("转文字")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(T.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    voice.stopAndTranscribe(store: store, convId: convId, preText: draft) { recognized in
                        appendRecognizedText(recognized)
                        Task { await submitNow() }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("直发")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(T.userBubble, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8.5)
        .glassEffect(.regular, in: Capsule())
    }

    // 1:1 复刻苹果 iOS 26 信息底部行：左 42pt 液态玻璃 + 圆钮（内部承载 glassEffect，确保 100% 灵敏点击），右全胶囊液态玻璃输入框
    private var floatingMessagesInputRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                syncSlidersFromSelectedModel()
                if !showModelSliders {
                    composerFocus = nil
                }
                withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                    showModelSliders.toggle()
                }
            } label: {
                Image(systemName: showModelSliders ? "xmark" : "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(T.ink)
                    .frame(width: 42, height: 42)
                    .glassEffect(.regular, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.press)
            .accessibilityIdentifier("model-slider-pill")
            .accessibilityLabel(showModelSliders ? "收起附件与模型面板" : "展开附件与模型面板")

            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    isPairedAnnotationMode
                        ? "补充整体说明（选填）"
                        : (!quotes.isEmpty ? "针对这段引用直接输入…" : "信息 · \(compactModelPillTitle)"),
                    text: $draft,
                    axis: .vertical
                )
                    .lineLimit(1...6)
                    .font(.system(size: 16.5))
                    .foregroundStyle(T.ink)
                    .focused($composerFocus, equals: .main)
                    .padding(.vertical, 9)
                    .accessibilityIdentifier("agy-composer-input")

                HStack(spacing: 6) {
                    if canSend {
                        if running, convId != nil {
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                onStop()
                            } label: {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(T.coral)
                                    .frame(width: 28, height: 28)
                                    .background(T.coral.opacity(0.16), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("停止生成")
                        }

                        Button {
                            Task { await submitNow() }
                        } label: {
                            if sending {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.white)
                                    .frame(width: 30, height: 30)
                                    .background { T.OutgoingViewportBubbleFill(shape: Circle()) }
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 30, height: 30)
                                    .background { T.OutgoingViewportBubbleFill(shape: Circle()) }
                            }
                        }
                        .disabled(sending)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("agy-send-btn")
                    } else if running && convId != nil {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            onStop()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(T.coral)
                                .frame(width: 30, height: 30)
                                .background(T.coral.opacity(0.16), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("停止生成")
                    } else {
                        Button {
                            voice.toggle(store: store, convId: convId, preText: draft) { recognized in
                                appendRecognizedText(recognized)
                            }
                        } label: {
                            Image(systemName: voice.recording ? "waveform.circle.fill" : "waveform")
                                .font(.system(size: voice.recording ? 22 : 16.5, weight: .medium))
                                .foregroundStyle(voice.recording ? T.fresh : T.sub)
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("official-voice-btn")
                    }
                }
                .padding(.bottom, 5)
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .frame(minHeight: 40)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func syncSlidersFromSelectedModel() {
        let parsed = AgyModelTier.parse(modelID: selectedModel, options: controller.models)
        sliderTierIndex = parsed.tier.rawValue
        sliderEffortIndex = parsed.effort
    }

    private func applySlidersToSelectedModel() {
        let tier = AgyModelTier(rawValue: sliderTierIndex) ?? .carbon
        let clampedEff = tier.clampedEffort(sliderEffortIndex)
        if clampedEff != sliderEffortIndex {
            sliderEffortIndex = clampedEff
        }
        userManuallyChangedModel = true
        selectedModel = tier.resolveModelID(effortIndex: clampedEff, options: controller.models)
    }

    private func appendRecognizedText(_ recognized: String) {
        let clean = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if draft.isEmpty {
            draft = clean
        } else {
            let needsSpace = !draft.hasSuffix(" ") && !draft.hasSuffix("，") && !draft.hasSuffix("。") && !draft.hasSuffix("\n")
            draft += (needsSpace ? " " : "") + clean
        }
    }

    private func pasteClipboardImage() {
        guard let ui = UIPasteboard.general.image else {
            onToast("剪贴板里暂无图片")
            return
        }
        guard attachedPhotos.count < 12,
              let jpg = ui.jpegData(compressionQuality: 0.86) else { return }
        attachedPhotos.append((UUID(), ui, jpg))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func requestFocus(_ target: ComposerFocusTarget, afterSheet: Bool) {
        focusRequestToken &+= 1
        let token = focusRequestToken
        if afterSheet {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 380_000_000)
                guard token == focusRequestToken, !quotes.isEmpty || target == .main else { return }
                composerFocus = target
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard token == focusRequestToken, composerFocus != target, !quotes.isEmpty || target == .main else { return }
                composerFocus = target
            }
        } else {
            DispatchQueue.main.async {
                guard token == focusRequestToken else { return }
                composerFocus = target
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 85_000_000)
                guard token == focusRequestToken, composerFocus != target, !quotes.isEmpty || target == .main else { return }
                composerFocus = target
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard token == focusRequestToken, composerFocus != target, !quotes.isEmpty || target == .main else { return }
                composerFocus = target
            }
        }
    }

    private func prependSlash(_ prefix: String) {
        if !draft.hasPrefix("/") {
            draft = prefix + draft
        }
        requestFocus(.main, afterSheet: false)
    }

    private func submitNow() async {
        let textToSend = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let quotesToSend = quotes
        let photosToSend = attachedPhotos
        guard !textToSend.isEmpty || !quotesToSend.isEmpty || !photosToSend.isEmpty else { return }

        sending = true
        showModelSliders = false
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        var uploadedPaths: [String] = []
        for p in photosToSend {
            if let up = try? await store.backend.upload(API.chatUpload(ext: "jpg"), data: p.data, contentType: "image/jpeg"),
               !up["path"].str.isEmpty {
                uploadedPaths.append(up["path"].str)
            }
        }

        let k = storageKey
        draft = ""
        quotes = []
        editingSingleNote = false
        annotationsCollapsed = false
        attachedPhotos = []
        controller.savedDrafts[k] = nil
        controller.savedQuotes[k] = nil
        focusRequestToken &+= 1
        composerFocus = nil

        await onSend(textToSend, quotesToSend, uploadedPaths)
        sending = false
    }
}

// MARK: - 选词「标注修改」定点批注半屏浮窗（边读长文边攒多条批注不丢阅读位置，也支持单条直发）

private struct AgyInlineAnnotateSheet: View {
    let quote: String
    let existingCount: Int
    var onAddToBatch: (String) -> Void
    var onSendImmediately: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var noteText: String = ""
    @FocusState private var focused: Bool

    private var cleanNote: String {
        noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("定点批注")
                    .font(.headline)
                    .foregroundStyle(T.ink)
                if existingCount > 0 {
                    Text("已攒 \(existingCount) 处")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(T.sub)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(T.sub)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(T.fresh)
                    .frame(width: 3)
                Text(quote)
                    .font(.caption)
                    .foregroundStyle(T.sub)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            TextField("针对这处原文写修改意见…", text: $noteText, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(size: 16))
                .foregroundStyle(T.ink)
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityIdentifier("annotate-sheet-input")

            HStack(spacing: 10) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onAddToBatch(cleanNote)
                    dismiss()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.bubble")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("加入批注单（继续看）")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(T.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.primary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("annotate-add-batch-btn")

                Button {
                    guard !cleanNote.isEmpty else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onSendImmediately(cleanNote)
                    dismiss()
                } label: {
                    HStack(spacing: 5) {
                        Text("直接发出")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12.5, weight: .bold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background {
                        if cleanNote.isEmpty {
                            Capsule().fill(Color.gray.opacity(0.35))
                        } else {
                            T.OutgoingViewportBubbleFill(shape: Capsule())
                        }
                    }
                }
                .disabled(cleanNote.isEmpty)
                .buttonStyle(.plain)
                .accessibilityIdentifier("annotate-send-now-btn")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(T.card)
        .presentationDetents([.height(248)])
        .presentationDragIndicator(.visible)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                focused = true
            }
        }
    }
}

// MARK: - 原生 iOS 26 液态玻璃控制舱（附件快捷行 + 双液态胶囊滑块控制台）

private struct AgyModelSliderDeck: View {
    @Binding var tierIndex: Int
    @Binding var effortIndex: Int
    var resolvedLabel: String
    var extraModels: [AgyModelOption] = []
    var selectedModelID: String = ""
    var onSelectExtraModel: (AgyModelOption) -> Void = { _ in }
    var onPickPhoto: () -> Void
    var onOpenCamera: () -> Void
    var onPasteImage: () -> Void
    var onInsertSlash: (String) -> Void
    var onChanged: () -> Void
    var onClose: () -> Void

    private var activeTier: AgyModelTier {
        AgyModelTier(rawValue: tierIndex) ?? .carbon
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部快捷附件与指令行（100% 单色纯净图标，告别红绿蓝混搭）
            HStack(spacing: 8) {
                deckQuickButton(title: "相册", icon: "photo", action: onPickPhoto)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    deckQuickButton(title: "拍照", icon: "camera", action: onOpenCamera)
                }
                deckQuickButton(title: "粘贴图", icon: "doc.on.clipboard", action: onPasteImage)
                Menu {
                    Button("/plan · 先出方案再动手") { onInsertSlash("/plan ") }
                    Button("/goal · 彻底跑完目标不中途停") { onInsertSlash("/goal ") }
                    Button("/boost · 深度多视角验证") { onInsertSlash("/boost ") }
                    Button("/compact · 压缩释放上下文") { onInsertSlash("/compact") }
                    Button("/learn · 沉淀进长期记忆") { onInsertSlash("/learn ") }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slash.circle")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(T.ink)
                        Text("指令")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(T.ink)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }

            Divider()

            HStack(alignment: .center) {
                Text("模型与思考深度")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(T.sub)
                Spacer()
                Text(resolvedLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(T.ink)
            }

            PrecisionTrackSlider(
                rowTitle: "模型",
                stops: AgyModelTier.allCases.map(\.shortTitle),
                selection: Binding(
                    get: { tierIndex },
                    set: { newTier in
                        tierIndex = newTier
                        let clamped = (AgyModelTier(rawValue: newTier) ?? .carbon).clampedEffort(effortIndex)
                        effortIndex = clamped
                        onChanged()
                    }
                )
            )

            PrecisionTrackSlider(
                rowTitle: activeTier == .orchestrator ? "底座" : "思考",
                stops: activeTier.effortLabels,
                selection: Binding(
                    get: { activeTier.clampedEffort(effortIndex) },
                    set: { newEffort in
                        effortIndex = newEffort
                        onChanged()
                    }
                )
            )

            if !extraModels.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("其他厂商与扩展模型")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(T.sub)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(extraModels) { opt in
                                let isSelected = (opt.id == selectedModelID)
                                Button {
                                    onSelectExtraModel(opt)
                                } label: {
                                    Text(AgyModelTier.compactVendorLabel(opt.label))
                                        .font(.caption.weight(isSelected ? .bold : .medium))
                                        .foregroundStyle(isSelected ? T.inkInverse : T.ink)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6.5)
                                        .background(
                                            isSelected ? T.ink : Color.primary.opacity(0.08),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("model-pill-\(opt.id)")
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func deckQuickButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(T.ink)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(T.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct PrecisionTrackSlider: View {
    let rowTitle: String
    let stops: [String]
    @Binding var selection: Int
    @State private var isDragging = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(rowTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(T.sub)
                .frame(width: 28, alignment: .leading)
                .padding(.top, 3)

            GeometryReader { geo in
                let count = max(2, stops.count)
                let inset: CGFloat = 18
                let totalW = max(40, geo.size.width)
                let spanW = max(1, totalW - inset * 2)
                let stepW = spanW / CGFloat(count - 1)
                let safeIdx = max(0, min(selection, count - 1))
                let thumbX = inset + CGFloat(safeIdx) * stepW
                let railY: CGFloat = 11

                ZStack(alignment: .topLeading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: spanW, height: 4)
                        .position(x: totalW / 2, y: railY)

                    // 原生 iOS 26 控制中心同款纯白银液态滑轨
                    Capsule()
                        .fill(Color.primary.opacity(0.78))
                        .frame(width: max(0, thumbX - inset), height: 4)
                        .position(x: inset + max(0, thumbX - inset) / 2, y: railY)
                        .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.84), value: safeIdx)

                    ForEach(0..<count, id: \.self) { idx in
                        let cx = inset + CGFloat(idx) * stepW
                        Circle()
                            .fill(idx <= safeIdx ? Color.primary.opacity(0.85) : T.faint.opacity(0.45))
                            .frame(width: 6, height: 6)
                            .position(x: cx, y: railY)

                        Text(stops[idx])
                            .font(.system(size: 11.5, weight: idx == safeIdx ? .semibold : .regular))
                            .foregroundStyle(idx == safeIdx ? T.ink : T.sub)
                            .fixedSize()
                            .position(x: cx, y: 33)
                    }

                    // iOS 26 原生胶囊纯白滑块圆钮（按压拖动时 1.22x 弹性放大 + 浅色微描边高对比）
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 24, height: 16)
                        .overlay(
                            Capsule()
                                .stroke(Color.black.opacity(0.12), lineWidth: 0.5)
                        )
                        .scaleEffect(isDragging ? 1.22 : 1.0)
                        .shadow(color: .black.opacity(isDragging ? 0.34 : 0.24), radius: isDragging ? 6 : 4, x: 0, y: 2)
                        .position(x: thumbX, y: railY)
                        .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.80), value: safeIdx)
                        .animation(.spring(response: 0.22, dampingFraction: 0.76), value: isDragging)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            if !isDragging { isDragging = true }
                            let clampedX = max(inset, min(totalW - inset, val.location.x))
                            let rawIdx = Int(((clampedX - inset) / stepW).rounded())
                            let next = max(0, min(count - 1, rawIdx))
                            if next != selection {
                                UISelectionFeedbackGenerator().selectionChanged()
                                selection = next
                            }
                        }
                        .onEnded { _ in
                            isDragging = false
                        }
                )
            }
            .frame(height: 44)
        }
    }
}

// MARK: - 预编译段落组合渲染（原生直选散文 + 代码块）

private struct CompiledSegmentsView: View {
    let segments: [AgyCompiledSegment]
    let demoSelectFirstProse: Bool
    var onQuoteSelected: (String) -> Void
    var onAnnotateSelected: (String) -> Void
    var onCopied: () -> Void
    @State private var copiedBlockIndex: Int?

    var body: some View {
        let firstProseId: Int? = demoSelectFirstProse ? segments.compactMap {
            if case .selectableProse(let id, _, _) = $0 { return id }
            return nil
        }.first : nil

        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                switch seg {
                case .selectableProse(let id, _, let nsAttr):
                    AgyInlineSelectableTextView(
                        attributedText: nsAttr,
                        shrinkToFitWidth: false,
                        autoDemoSelect: firstProseId == id,
                        onQuote: onQuoteSelected,
                        onAnnotate: onAnnotateSelected,
                        onCopied: onCopied
                    )
                case .divider:
                    Divider().padding(.vertical, 2)
                case .code(let lang, let code, let index):
                    codeBlockCard(lang: lang, code: code, index: index)
                }
            }
        }
    }

    private func codeBlockCard(lang: String, code: String, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(lang.isEmpty ? "代码" : lang)
                    .font(.caption2.weight(.semibold).monospaced())
                    .foregroundStyle(T.sub)
                Spacer()
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onQuoteSelected(String(code.prefix(600)))
                } label: {
                    Text("引用")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(T.sub)
                }
                .buttonStyle(.plain)

                Button {
                    UIPasteboard.general.string = code
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    copiedBlockIndex = index
                } label: {
                    Text(copiedBlockIndex == index ? "已复制" : "复制")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(copiedBlockIndex == index ? T.fresh : T.ink)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.06))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(T.ink)
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(T.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

// MARK: - 原生 iOS 26 液态玻璃代码文件变更 Diff 评审面板

private struct NativeCodeDiffSheet: View {
    let files: [AgyEditedFile]
    var onQuoteFile: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(files) { f in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(f.name)
                                    .font(.subheadline.weight(.bold).monospaced())
                                    .foregroundStyle(T.ink)
                                Text("+\(f.added)")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(T.fresh)
                                Text("-\(f.removed)")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(T.coral)
                                Spacer()
                                Button {
                                    onQuoteFile("关于文件 \(f.name) 的修改：\n\(String(f.diff.prefix(240)))")
                                    dismiss()
                                } label: {
                                    Text("引用此文件")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(T.fresh, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            Text(f.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(T.faint)
                                .lineLimit(1)

                            if !f.diff.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(f.diff.components(separatedBy: "\n").enumerated()), id: \.offset) { _, ln in
                                            Text(ln)
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .foregroundStyle(
                                                    ln.hasPrefix("+") ? T.fresh :
                                                    (ln.hasPrefix("-") ? T.coral : T.sub)
                                                )
                                        }
                                    }
                                    .padding(10)
                                }
                                .background(T.bg.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                        .padding(14)
                        .background(T.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(T.bg)
            .navigationTitle("变更文件评审")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 点击消息内 [file.swift](file:///...#L10-L20) 原生桌面端源码行号预览面板

private struct NativeSourceFileSheet: View {
    let request: AgySourcePreviewRequest
    var onQuoteSnippet: (String) -> Void
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var loading = true
    @State private var errorMsg = ""
    @State private var fileName = ""
    @State private var fullPath = ""
    @State private var totalLines = 0
    @State private var hlStart = 0
    @State private var hlEnd = 0
    @State private var lines: [(n: Int, text: String)] = []
    @State private var copied = false

    private var resolvedTitle: String {
        fileName.isEmpty ? (request.path as NSString).lastPathComponent : fileName
    }

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    VStack(spacing: 10) {
                        Spacer()
                        ProgressView().tint(T.fresh)
                        Text("正在从桌面端读取源码…")
                            .font(.footnote)
                            .foregroundStyle(T.sub)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !errorMsg.isEmpty {
                    EmptyState(symbol: "doc.text.magnifyingglass", title: "无法预览该文件", detail: errorMsg)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(hlStart > 0 ? "轻点任意行可重选区间 · 当前 L\(String(hlStart))-\(String(hlEnd))" : fullPath)
                                .font(.caption2.monospaced())
                                .foregroundStyle(T.faint)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Button {
                                UIPasteboard.general.string = buildTargetSnippet()
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                copied = true
                            } label: {
                                Text(copied ? "已复制" : (hlStart > 0 ? "复制 L\(String(hlStart))-\(String(hlEnd))" : "复制"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(copied ? T.fresh : T.ink)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(T.card)

                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: true) {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    VStack(alignment: .leading, spacing: 0) {
                                        ForEach(lines, id: \.n) { ln in
                                            let isHighlighted = hlStart > 0 && ln.n >= hlStart && ln.n <= hlEnd
                                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                                Text(String(ln.n))
                                                    .font(.system(size: 11.5, weight: isHighlighted ? .bold : .regular, design: .monospaced))
                                                    .foregroundStyle(isHighlighted ? T.fresh : T.faint)
                                                    .frame(width: 40, alignment: .trailing)

                                                Text(ln.text.isEmpty ? " " : ln.text)
                                                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                                                    .foregroundStyle(isHighlighted ? T.ink : T.sub)
                                                    .fixedSize(horizontal: true, vertical: false)
                                            }
                                            .padding(.vertical, 3)
                                            .padding(.trailing, 24)
                                            .padding(.leading, 8)
                                            .frame(minWidth: UIScreen.main.bounds.width, alignment: .leading)
                                            .background(isHighlighted ? T.fresh.opacity(0.12) : Color.clear)
                                            .overlay(alignment: .leading) {
                                                if isHighlighted {
                                                    Rectangle().fill(T.fresh).frame(width: 3)
                                                }
                                            }
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                UISelectionFeedbackGenerator().selectionChanged()
                                                copied = false
                                                if hlStart == 0 || hlStart != hlEnd {
                                                    hlStart = ln.n
                                                    hlEnd = ln.n
                                                } else {
                                                    let a = min(hlStart, ln.n)
                                                    let b = max(hlStart, ln.n)
                                                    hlStart = a
                                                    hlEnd = b
                                                }
                                            }
                                            .id("LINE_\(ln.n)")
                                        }
                                    }
                                    .padding(.vertical, 10)
                                }
                            }
                            .onAppear {
                                if hlStart > 0 {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                        proxy.scrollTo("LINE_\(hlStart)", anchor: UnitPoint(x: 0, y: 0.25))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .background(T.bg)
            .navigationTitle(resolvedTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                if !lines.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("引用代码") {
                            let snippet = buildTargetSnippet()
                            onQuoteSnippet("文件 \(resolvedTitle)" + (hlStart > 0 ? " (L\(hlStart)-L\(hlEnd))" : "") + "：\n" + snippet)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            let apiPath = API.agyNativeFile(path: request.path, startLine: request.startLine, endLine: request.endLine)
            do {
                let j = try await store.backend.get(apiPath)
                if j["ok"].bool {
                    fileName = j["name"].str
                    fullPath = j["path"].str
                    totalLines = j["totalLines"].int
                    hlStart = j["highlightStart"].int
                    hlEnd = j["highlightEnd"].int
                    lines = j["lines"].array.map { ($0["n"].int, $0["text"].str) }
                } else {
                    errorMsg = j["error"].str
                }
            } catch {
                errorMsg = error.localizedDescription
            }
            loading = false
        }
    }

    private func buildTargetSnippet() -> String {
        let picked = hlStart > 0 ? lines.filter { $0.n >= hlStart && $0.n <= hlEnd } : Array(lines.prefix(40))
        return picked.map { "\($0.n): \($0.text)" }.joined(separator: "\n")
    }
}

// MARK: - 原生相机拍照封装

private struct NativeCameraCapture: UIViewControllerRepresentable {
    var onCapture: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: NativeCameraCapture
        init(_ parent: NativeCameraCapture) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.onCapture(info[.originalImage] as? UIImage)
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
}

// MARK: - 电报同款任意气泡左滑弹性引用（UIKit 级正交识别，穿透 UITextView 且与垂直滚动/右滑返回 0 延迟正交）

private struct AgyBubbleLeftPanGesture: UIGestureRecognizerRepresentable {
    var onUpdate: (CGFloat) -> Void
    var onEnd: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return v.x < -35 && abs(v.x) > abs(v.y) * 1.4
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if otherGestureRecognizer is UIScreenEdgePanGestureRecognizer {
                return false
            }
            if otherGestureRecognizer is UIPanGestureRecognizer {
                return true
            }
            return false
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {}

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let tx = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            onUpdate(tx)
        case .ended, .cancelled, .failed:
            onEnd()
        default:
            break
        }
    }
}

private struct AgySwipeToQuoteModifier: ViewModifier {
    let quoteText: String
    var onTriggerQuote: (String) -> Void

    @State private var dragX: CGFloat = 0
    @State private var hapticFired = false

    private let triggerThreshold: CGFloat = -38

    private static func sanitizeQuotePreview(_ s: String) -> String {
        var out = s
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if out.hasPrefix("- ") || out.hasPrefix("* ") || out.hasPrefix("• ") {
            out = String(out.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return out
    }

    func body(content: Content) -> some View {
        let clean = Self.sanitizeQuotePreview(quoteText)
        if clean.isEmpty {
            content
        } else {
            ZStack(alignment: .trailing) {
                let progress = min(1.0, max(0.0, -dragX / abs(triggerThreshold)))
                if progress > 0.05 {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(progress >= 1.0 ? Color.white : T.ink)
                        .frame(width: 28, height: 28)
                        .background(progress >= 1.0 ? T.fresh : T.incomingBubble, in: Circle())
                        .scaleEffect(0.45 + 0.55 * progress)
                        .opacity(progress)
                        .padding(.trailing, 4)
                }

                content
                    .offset(x: dragX)
            }
            .gesture(
                AgyBubbleLeftPanGesture(
                    onUpdate: { tx in
                        let raw = min(0, tx)
                        let damped = raw > -46 ? raw * 0.86 : (-39.56 + (raw + 46) * 0.24)
                        dragX = max(-62, damped)
                        if dragX <= triggerThreshold && !hapticFired {
                            hapticFired = true
                            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                        } else if dragX > triggerThreshold + 6 && hapticFired {
                            hapticFired = false
                        }
                    },
                    onEnd: {
                        let shouldFire = dragX <= triggerThreshold
                        hapticFired = false
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.76)) {
                            dragX = 0
                        }
                        if shouldFire {
                            onTriggerQuote(String(clean.prefix(500)))
                        }
                    }
                )
            )
        }
    }
}

// MARK: - 原生 iOS 26 液态玻璃原文选词悬浮胶囊菜单（引用 | 标注修改 | 复制）

private struct AgyFloatingSelectionCalloutOverlay: View {
    @Environment(Store.self) private var store
    let rootGlobalFrame: CGRect
    var chatTitle: String = "选中片段"
    var convId: String? = nil
    @Bindable private var center = AgySelectionCalloutCenter.shared

    var body: some View {
        if let item = center.active {
            let barW: CGFloat = 278
            let barH: CGFloat = 40
            let relMidX = item.globalRect.midX - rootGlobalFrame.minX
            let relTopY = item.globalRect.minY - rootGlobalFrame.minY
            let relBotY = item.globalRect.maxY - rootGlobalFrame.minY

            let clampedCenterX = max(barW / 2 + 12, min(max(barW / 2 + 12, rootGlobalFrame.width - barW / 2 - 12), relMidX))
            let showBelow = relTopY < 110
            let centerY = showBelow ? (relBotY + 30) : (relTopY - 28)

            GlassEffectContainer {
                HStack(spacing: 0) {
                    calloutItem(title: "引用", icon: "quote.opening") {
                        let txt = item.text
                        let cb = item.onQuote
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        center.clear()
                        cb(txt)
                    }

                    Rectangle().fill(Color.primary.opacity(0.14)).frame(width: 0.5, height: 18)

                    calloutItem(title: "标注修改", icon: "pencil.line") {
                        let txt = item.text
                        let cb = item.onAnnotate
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        center.clear()
                        cb(txt)
                    }

                    Rectangle().fill(Color.primary.opacity(0.14)).frame(width: 0.5, height: 18)

                    calloutItem(title: "朗读", icon: "speaker.wave.2") {
                        let txt = item.text
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        center.clear()
                        AgySpeechPlayer.shared.startPlayback(
                            messageId: "selection",
                            text: txt,
                            title: chatTitle.isEmpty ? "选中片段朗读" : chatTitle,
                            convId: convId,
                            store: store
                        )
                    }

                    Rectangle().fill(Color.primary.opacity(0.14)).frame(width: 0.5, height: 18)

                    calloutItem(title: "复制", icon: "doc.on.doc") {
                        let txt = item.text
                        let cb = item.onCopied
                        UIPasteboard.general.string = txt
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        center.clear()
                        cb()
                    }
                }
                .frame(width: barW, height: barH)
                .glassEffect(.regular, in: Capsule())
            }
            .position(x: clampedCenterX, y: centerY)
            .transition(.scale(scale: 0.92).combined(with: .opacity))
            .zIndex(500)
        }
    }

    private func calloutItem(title: String, icon _: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(T.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
