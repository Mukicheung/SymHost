import XCTest

/// 自动把每一页点一遍、按页面名截图。截图存到环境变量 SHOTS_DIR（xcodebuild 用 TEST_RUNNER_SHOTS_DIR 传进来）。
/// TEST_RUNNER_AT_FIXTURE_DIR 指向电脑上一份真数据时，演示模式改读真数据（只用于截图，不进仓库）。
class TourBase: XCTestCase {
    var app: XCUIApplication!
    var env: [String: String] { ProcessInfo.processInfo.environment }
    var dir: String { env["SHOTS_DIR"] ?? NSTemporaryDirectory() }
    var prefix = ""

    override func setUp() {
        continueAfterFailure = true
    }

    func launch(_ extra: [String: String] = [:]) {
        app = XCUIApplication()
        var e = ["AT_RESET": "1", "AT_DEMO_FAST": "1", "AT_NO_NOTIFY_PROMPT": "1"]
        if let f = env["AT_FIXTURE_DIR"], !f.isEmpty { e["AT_FIXTURE_DIR"] = f }
        if let tok = env["AT_TOKEN"], !tok.isEmpty { e["AT_TOKEN"] = tok }
        e["SHARE_DUMP_DIR"] = dir
        for (k, v) in extra { e[k] = v }
        app.launchEnvironment = e
        app.launch()
    }

    /// 往下拉关掉半屏卡片
    func dismissSheet() {
        var c = app.buttons["sheet-close"].firstMatch
        if !c.waitForExistence(timeout: 2) { c = app.navigationBars.buttons.element(boundBy: 0) }
        if c.exists { c.tap(); Thread.sleep(forTimeInterval: 0.8); return }
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        Thread.sleep(forTimeInterval: 0.8)
    }

    func shot(_ name: String, wait: Double = 1.2) {
        Thread.sleep(forTimeInterval: wait)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let s = XCUIScreen.main.screenshot()
        try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(prefix + name + ".png"))
        let att = XCTAttachment(screenshot: s)
        att.name = prefix + name
        att.lifetime = .keepAlways
        add(att)
    }

    @discardableResult
    func tap(_ e: XCUIElement, timeout: Double = 10, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard e.waitForExistence(timeout: timeout) else {
            XCTFail("找不到 \(e.description)", file: file, line: line)
            return false
        }
        reveal(e)
        e.tap()
        return true
    }

    /// 把元素挪到屏幕中间那一段再点：iOS 26 的玻璃导航栏/标签栏盖住的地方 isHittable 也是 true，会点到别的东西
    func reveal(_ e: XCUIElement) {
        let h = app.frame.height
        let o = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        for _ in 0..<12 {
            let f = e.frame
            if f.minY > h * 0.16 && f.maxY < h * 0.86 { return }
            if f.height > h * 0.6 { return }
            let up = f.midY > h * 0.5
            let dist = min(h * 0.35, abs(f.midY - h * 0.5) + 20)
            let a = o.withOffset(CGVector(dx: 0, dy: h * 0.5 + (up ? dist / 2 : -dist / 2)))
            let b = o.withOffset(CGVector(dx: 0, dy: h * 0.5 + (up ? -dist / 2 : dist / 2)))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: 600, thenHoldForDuration: 0.25)
        }
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// 屏幕外太远的元素 SwiftUI 不放进无障碍树，往下翻着找
    func scrollFind(_ id: String) -> XCUIElement {
        let e = any(id)
        for _ in 0..<8 where !e.waitForExistence(timeout: 1.5) { app.swipeUp(velocity: .slow) }
        return e
    }
    func button(_ key: String) -> XCUIElement { app.buttons[key].firstMatch }
    func begins(_ t: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch
    }
    func text(_ t: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch
    }
    func tab(_ name: String) {
        // 会话页在推实时消息时界面一直不空闲，按名字查标签会超时；按标签栏位置点
        let x: [String: CGFloat] = ["小镇": 0.16, "派活": 0.33, "会话": 0.50, "用量": 0.67]
        if let dx = x[name] {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.94)).tap()
            Thread.sleep(forTimeInterval: 1.0)
        } else {
            tap(app.tabBars.buttons[name].firstMatch)
        }
    }
    func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists { b.tap() }
        Thread.sleep(forTimeInterval: 0.6)
    }
    func seg(_ name: String) { tap(app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch) }
    /// 回到顶部：点状态栏，不用下拉（下拉会触发刷新，刷新时界面一直不空闲，查元素会超时）
    func top() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.012)).tap()
        Thread.sleep(forTimeInterval: 0.8)
    }
}

final class DemoTour: TourBase {

    /// 登录页 → 演示 → 四个分区每页都点一遍
    func testDemoTour() {
        launch()
        XCTAssertTrue(any("login-password").waitForExistence(timeout: 8), "第一次打开该是登录页")
        shot("01-login")
        tap(button("login-demo"))

        // 小镇总览
        XCTAssertTrue(any("pulse").waitForExistence(timeout: 10))
        XCTAssertTrue(any("verdict").waitForExistence(timeout: 6), "要有一句结论")
        shot("02-home", wait: 2.0)
        app.swipeUp(velocity: .slow)
        shot("03-home-districts")
        tap(scrollFind("dist-infra"))
        XCTAssertTrue(app.navigationBars["基础设施"].waitForExistence(timeout: 5))
        shot("04-infra")
        tap(app.buttons["看服务和磁盘"].firstMatch)
        XCTAssertTrue(text("服务").waitForExistence(timeout: 5) || text("CPU").exists)
        shot("05-machine")
        back(); back()
        top()
        let attn = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'attn-'")).firstMatch
        if attn.waitForExistence(timeout: 3) { tap(attn); shot("07-todo-detail"); dismissSheet() }
        top()
        tap(any("open-city"))
        XCTAssertTrue(any("city-web").waitForExistence(timeout: 8))
        shot("08-city", wait: 2.0)
        dismissSheet()
        any("open-settings").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(any("settings-route").waitForExistence(timeout: 5))
        shot("09-settings")
        tap(any("settings-share-daily"))
        XCTAssertTrue(any("share-image").waitForExistence(timeout: 8), "日报图没出")
        shot("10-share-daily", wait: 1.6)
        app.buttons["关闭"].firstMatch.tap()
        dismissSheet()

        // 派活
        tab("派活")
        XCTAssertTrue(any("quota-card").waitForExistence(timeout: 6))
        shot("11-dispatch")
        tap(any("kind-research"))
        let title = any("compose-title")
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        shot("12-compose")
        tap(app.buttons["选题调研"].firstMatch)
        shot("12b-compose-template")
        tap(any("compose-next"))
        XCTAssertTrue(any("compose-confirm").waitForExistence(timeout: 4))
        shot("13-compose-review")
        tap(any("compose-confirm"))
        XCTAssertTrue(any("compose-done").waitForExistence(timeout: 8), "派活没成")
        shot("14-compose-sent")
        tap(any("compose-done"))
        seg("进行中")
        shot("15-running", wait: 1.6)
        seg("等点头")
        shot("16-approval")
        let approve = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'approve-'")).firstMatch
        if approve.waitForExistence(timeout: 3) {
            approve.tap()
            shot("17-approve-confirm")
            let cancel = app.buttons["取消"].firstMatch
            if cancel.exists { cancel.tap() } else { app.swipeDown() }
        }
        seg("报告")
        shot("18-reports")
        let firstReport = app.scrollViews.buttons.element(boundBy: 0)
        if firstReport.waitForExistence(timeout: 3) {
            firstReport.tap()
            shot("19-report", wait: 1.6)
            back()
        }
        tap(any("open-switches"))
        shot("20-switches")
        back()

        // 会话
        tab("会话")
        XCTAssertTrue(any("session-row").waitForExistence(timeout: 8), "会话列表空的")
        shot("21-sessions")
        tap(any("session-row"))
        XCTAssertTrue(any("session-resume").waitForExistence(timeout: 8))
        shot("22-session", wait: 1.8)
        let tg = any("tool-group")
        if tg.waitForExistence(timeout: 3) {
            tap(tg); shot("23-session-tools")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.012)).tap()
        }
        tap(any("session-menu"))
        let shareBtn = app.buttons["分享成果卡"].firstMatch
        if shareBtn.waitForExistence(timeout: 3) {
            shareBtn.tap()
            XCTAssertTrue(any("share-image").waitForExistence(timeout: 8))
            shot("24-share-session", wait: 1.4)
            app.buttons["关闭"].firstMatch.tap()
        }
        back()

        // 用量
        tab("用量")
        XCTAssertTrue(any("usage-total").waitForExistence(timeout: 8), "用量没出")
        shot("25-usage-day")
        seg("周")
        shot("26-usage-week")
        seg("月")
        shot("27-usage-month")
        app.swipeUp(velocity: .slow)
        shot("28-usage-breakdown")
        top()
        tap(any("usage-share"))
        XCTAssertTrue(any("share-image").waitForExistence(timeout: 8))
        shot("29-share-usage", wait: 1.4)
        app.buttons["关闭"].firstMatch.tap()
    }

    /// 演示登录页报错：密码错了要说清楚
    func testLoginError() {
        launch(["AT_FORCE_PUBLIC": "1"])
        tap(any("login-password"))
        app.typeText("wrong")
        tap(any("login-submit"))
        XCTAssertTrue(any("login-error").waitForExistence(timeout: 60), "登录失败要有提示")
        shot("90-login-error")
    }

}

/// 连真网关跑一遍：AT_LIVE_PWFILE 指向电脑上一个只有自己能读的密码文件（跑完就删）。
/// 登录 → 四个分区各看一屏 → 退出登录（这台模拟器的令牌当场作废）。
final class LiveTour: TourBase {
    /// 系统弹的「保存密码？」会挡住下一步点击，点「以后」
    func dismissSavePassword() {
        let later = app.buttons["以后"].firstMatch
        if later.waitForExistence(timeout: 3) { later.tap() }
        let notNow = app.buttons["Not Now"].firstMatch
        if notNow.exists { notNow.tap() }
    }

    func testLive() throws {
        guard let f = env["AT_LIVE_PWFILE"], let pw = try? String(contentsOfFile: f, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !pw.isEmpty
        else { throw XCTSkip("没给密码文件") }
        prefix = "live-"
        // 不清空：上一次没退干净的话，这次先用旧令牌进来，最后一起退掉
        launch(["AT_RESET": "0"])
        if any("login-password").waitForExistence(timeout: 6) {
            tap(any("login-password"))
            app.typeText(pw)
            tap(any("login-submit"))
            dismissSavePassword()
        }
        XCTAssertTrue(any("pulse").waitForExistence(timeout: 60), "登录后首页没出来")
        XCTAssertTrue(scrollFind("machine-studio").exists, "机器没加载出来")
        top()
        shot("01-home", wait: 3)
        tab("派活")
        XCTAssertTrue(any("quota-card").waitForExistence(timeout: 30))
        shot("02-dispatch", wait: 2)
        tab("会话")
        XCTAssertTrue(any("session-row").waitForExistence(timeout: 60), "会话列表空的")
        shot("03-sessions", wait: 2)
        tap(any("session-row"))
        XCTAssertTrue(any("session-resume").waitForExistence(timeout: 30))
        shot("04-session", wait: 3)
        let tg = any("tool-group")
        if tg.waitForExistence(timeout: 3) { tap(tg); shot("04b-session-tools", wait: 1.5) }
        back()
        tab("用量")
        XCTAssertTrue(any("usage-total").waitForExistence(timeout: 60), "用量没出")
        shot("05-usage", wait: 2)
        tab("小镇")
        top()
        tap(any("open-settings"))
        XCTAssertTrue(any("settings-route").waitForExistence(timeout: 5))
        shot("06-settings", wait: 2)
        app.swipeUp(velocity: .slow)
        let out = any("settings-logout")
        XCTAssertTrue(out.waitForExistence(timeout: 5))
        out.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        let confirm = app.sheets.buttons["退出登录"].firstMatch
        let confirm2 = app.buttons.matching(NSPredicate(format: "label == '退出登录'")).element(boundBy: 1)
        if confirm.waitForExistence(timeout: 4) { confirm.tap() } else if confirm2.exists { confirm2.tap() }
        XCTAssertTrue(any("login-password").waitForExistence(timeout: 15), "退出后该回登录页")
        shot("07-logged-out")
    }
}
