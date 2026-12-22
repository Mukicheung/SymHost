import XCTest

/// v3 设计逐屏截图：每屏单独启动，用 AT_SHOT 直达，动效关掉
final class V3Shots: TourBase {
    func open(_ shot: String, tab: String = "", wait: Double = 3.2) {
        var e = ["AT_DEMO": "1", "AT_STILL": "1"]
        if !shot.isEmpty { e["AT_SHOT"] = shot }
        if !tab.isEmpty { e["AT_TAB"] = tab }
        launch(e)
        Thread.sleep(forTimeInterval: wait)
    }

    func testShots() {
        open(""); shot("01-town")
        // 左滑第一条
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'attn-'")).firstMatch
        if row.waitForExistence(timeout: 5) {
            row.swipeLeft(velocity: .slow)
            shot("02-swipe", wait: 1.0)
        }
        app.swipeUp(velocity: .slow); shot("03-town-scrolled", wait: 1.0)
        app.terminate()

        open("issue"); shot("04-issue")
        open("compose"); shot("05-compose")
        open("ideas"); shot("06-ideas")
        app.swipeUp(velocity: .slow); shot("06b-ideas-lmd", wait: 1.0)
        open("ticket", wait: 4.5); shot("07-ticket")
        open("caps"); shot("08-caps")
        open("cap", wait: 4.5); shot("09-cap")
        open("proj"); shot("10-proj")
        open("projd", wait: 4.5); shot("11-projd")
        open("plan"); shot("12-plan")
        app.swipeUp(velocity: .slow); shot("12b-plan-sleep", wait: 1.0)
        open("infra:local"); shot("13-infra")
        app.swipeUp(velocity: .slow); shot("13b-infra-crew", wait: 1.0)
        open("infra:nas"); shot("14-nas")
        open("infra:linux-box"); shot("15-gpu")
        open("crew", wait: 5); shot("16-crew")
        open("", tab: "dispatch"); shot("17-dispatch")
        open("", tab: "sessions"); shot("18-sessions")
        open("", tab: "usage"); shot("19-usage")
        launch(["AT_DEMO": "1", "AT_STILL": "1", "AT_TAB": "search", "AT_QUERY": "备份"]); shot("20-search", wait: 3.5)
    }
}

final class V3Lock: TourBase {
    func testLock() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        launch(["AT_DEMO": "1", "AT_STILL": "1", "AT_NOTIFY_SAMPLE": "1", "AT_LIVE_SAMPLE": "1"])
        for label in ["允许", "Allow"] {
            let b = springboard.buttons[label]
            if b.waitForExistence(timeout: 4) { b.tap(); break }
        }
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 6)
        shot("21-home-banner", wait: 0.5)
        // 下拉通知中心（锁屏样式）
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        top.press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)))
        Thread.sleep(forTimeInterval: 2)
        shot("22-lock", wait: 0.5)
        // 长按通知看两个按钮
        let cell = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS '满了'")).firstMatch
        if cell.waitForExistence(timeout: 3) {
            cell.press(forDuration: 1.2)
            Thread.sleep(forTimeInterval: 1.5)
            shot("23-noti-actions", wait: 0.5)
        }
    }
}

final class V3Sheet: TourBase {
    func testCloseSheet() {
        launch(["AT_DEMO": "1", "AT_STILL": "1"])
        tap(any("open-city"))
        XCTAssertTrue(any("city-web").waitForExistence(timeout: 6))
        print("BUTTONS:", app.navigationBars.buttons.allElementsBoundByIndex.map { "\($0.identifier)|\($0.label)" })
        dismissSheet()
        XCTAssertFalse(any("city-web").waitForExistence(timeout: 2), "卡片没关掉")
        let g = any("open-settings")
        print("GEAR:", g.exists, g.frame, g.isHittable, app.descendants(matching: .any).matching(identifier: "open-settings").count)
        shot("sheet-before-gear")
        any("open-settings").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        shot("sheet-after-gear")
        XCTAssertTrue(any("settings-route").waitForExistence(timeout: 5), "设置没打开")
    }
}

final class V3Usage: TourBase {
    func testUsage() {
        launch(["AT_DEMO": "1"])
        XCTAssertTrue(any("verdict").waitForExistence(timeout: 10))
        tab("会话")
        tap(any("session-row"))
        Thread.sleep(forTimeInterval: 2)
        app.swipeUp(velocity: .fast)
        back()
        shot("u0-after-back")
        tab("用量")
        XCTAssertTrue(any("usage-total").waitForExistence(timeout: 8), "用量没出")
        shot("25-usage-day")
        seg("周"); shot("26-usage-week")
        seg("月"); shot("27-usage-month")
        app.swipeUp(velocity: .slow); shot("28-usage-breakdown")
        top()
        tap(any("usage-share"))
        XCTAssertTrue(any("share-image").waitForExistence(timeout: 8))
        shot("29-share-usage", wait: 1.4)
    }
}
