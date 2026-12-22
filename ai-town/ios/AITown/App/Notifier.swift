import Foundation
import UserNotifications

/// 本机通知：App 里派出去的活做完、或者需要你点头时提醒一下
enum Notifier {
    static func ask() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "notify") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "notify") }
    }

    static func post(title: String, body: String, id: String, category: String? = nil, info: [String: String] = [:]) {
        guard enabled else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = Redact.secretsOnly(body)
        c.sound = .default
        if let category { c.categoryIdentifier = category }
        c.userInfo = info
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }

    /// 巡检问题的通知：锁屏上长按直接「派人处理」或「明早提醒」
    static let issueCategory = "issue"
    static let fixAction = "fix"
    static let laterAction = "later"

    static func registerCategories() {
        let fix = UNNotificationAction(identifier: fixAction, title: "派人处理", options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "paperplane"))
        let later = UNNotificationAction(identifier: laterAction, title: "明早提醒", options: [], icon: UNNotificationActionIcon(systemImageName: "clock"))
        let issue = UNNotificationCategory(identifier: issueCategory, actions: [fix, later], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([issue])
    }
}

/// App 在前台时也弹横幅；点击系统通知横幅唤起时强制在主线程同步执行路由入队与 UIKit `completionHandler()`，
/// 彻底根治 Swift 非 `@MainActor` `async` 桥接在后台协作线程池回调 `completionHandler()` 触发的主线程断言闪退。
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if Thread.isMainThread {
            completionHandler([.banner, .sound, .list])
        } else {
            DispatchQueue.main.async {
                completionHandler([.banner, .sound, .list])
            }
        }
    }

    /// 点通知横幅 / 点通知上的快捷按钮
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let reqId = response.notification.request.identifier
        let attentionId = userInfo["attention"] as? String
        let rawDeepLink = userInfo["deepLink"] as? String
        let action = response.actionIdentifier

        let finishOnMain = {
            MainActor.assumeIsolated {
                if let attentionId, !attentionId.isEmpty {
                    switch action {
                    case Notifier.laterAction: Router.shared.pending = .later(attentionId)
                    case Notifier.fixAction: Router.shared.pending = .fix(attentionId)
                    default: Router.shared.pending = .open(attentionId)
                    }
                } else if let rawDeepLink, let url = URL(string: rawDeepLink) {
                    Router.shared.enqueueDeepLink(url)
                } else if reqId.hasPrefix("agy.done.") {
                    let cid = String(reqId.dropFirst("agy.done.".count))
                    if !cid.isEmpty, let url = URL(string: "aitown://agy/c/\(cid)") {
                        Router.shared.enqueueDeepLink(url)
                    }
                } else if reqId.hasPrefix("run:") || reqId.hasPrefix("appr:") || reqId.hasPrefix("claude:") {
                    if let url = URL(string: "aitown://town") {
                        Router.shared.enqueueDeepLink(url)
                    }
                }
            }
            completionHandler()
        }

        if Thread.isMainThread {
            finishOnMain()
        } else {
            DispatchQueue.main.async(execute: finishOnMain)
        }
    }
}

enum Fmt {
    static let cn = Locale(identifier: "zh_CN")

    static func hm(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = cn; f.dateFormat = "HH:mm"; return f.string(from: d)
    }

    static func md(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = cn; f.dateFormat = "M月d日"; return f.string(from: d)
    }

    static func mdShort(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = cn; f.dateFormat = "M/d"; return f.string(from: d)
    }

    static func weekday(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = cn; f.dateFormat = "EEE"; return f.string(from: d)
    }

    /// 刚刚 / 3 分钟前 / 今天 14:20 / 昨天 09:10 / 11月3日
    static func ago(_ d: Date?, now: Date = Date()) -> String {
        guard let d else { return "" }
        let s = now.timeIntervalSince(d)
        if s < 60 { return "刚刚" }
        if s < 3600 { return "\(Int(s / 60)) 分钟前" }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "今天 " + hm(d) }
        if cal.isDateInYesterday(d) { return "昨天 " + hm(d) }
        if s < 6 * 86400 { return weekday(d) + " " + hm(d) }
        return md(d)
    }

    static func duration(_ s: Double) -> String {
        if s < 60 { return "\(Int(s)) 秒" }
        if s < 3600 { return "\(Int(s / 60)) 分钟" }
        let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
        return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分"
    }

    static func until(_ d: Date?) -> String {
        guard let d else { return "" }
        let s = d.timeIntervalSinceNow
        if s <= 0 { return "已重置" }
        if s < 3600 { return "\(Int(s / 60)) 分钟后重置" }
        if s < 86400 { return "\(Int(s / 3600)) 小时后重置" }
        return "\(Int(s / 86400)) 天 \(Int(s.truncatingRemainder(dividingBy: 86400) / 3600)) 小时后重置"
    }

    /// Token 数：12.3 亿 / 4,560 万 / 8,900
    static func tokens(_ n: Double) -> String {
        if n >= 1e8 { return String(format: "%.2f 亿", n / 1e8) }
        if n >= 1e4 { return String(format: "%.0f 万", n / 1e4).replacingOccurrences(of: ".0 ", with: " ") }
        return String(Int(n))
    }

    static func tokensParts(_ n: Double) -> (String, String) {
        if n >= 1e8 { return (String(format: "%.2f", n / 1e8), "亿") }
        if n >= 1e4 { return (n >= 1e6 ? String(format: "%.0f", n / 1e4) : String(format: "%.1f", n / 1e4), "万") }
        return (String(Int(n)), "")
    }

    static func yuan(_ usd: Double, rate: Double = 7.2) -> String {
        let v = usd * rate
        if v >= 10000 { return String(format: "¥%.2f 万", v / 10000) }
        if v >= 100 { return "¥" + grouped(v) }
        return String(format: "¥%.2f", v)
    }

    static func usd(_ v: Double) -> String { String(format: "$%.2f", v) }

    static func grouped(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? String(Int(v))
    }

    static func bytes(_ b: Double) -> String {
        let tb = b / 1_099_511_627_776
        if tb >= 1 { return String(format: tb >= 10 ? "%.0f TB" : "%.1f TB", tb) }
        let gb = b / 1_073_741_824
        if gb >= 1 { return String(format: "%.0f GB", gb) }
        return String(format: "%.0f MB", b / 1_048_576)
    }

    static func pct(_ v: Double?) -> String {
        guard let v else { return "—" }
        if v > 0.04 && v < 10.0 && abs(v - v.rounded()) >= 0.05 {
            return String(format: "%.1f%%", v)
        }
        return "\(Int(v.rounded()))%"
    }
}
