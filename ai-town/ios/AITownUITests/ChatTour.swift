import XCTest

/// 连真网关：会话页像聊天软件一样直接打字发、回复冒出来，接着再问一句看它记不记得
final class LiveChat: TourBase {
    func waitText(_ s: String, timeout: Double) -> Bool {
        let p = NSPredicate(format: "label CONTAINS %@", s)
        return app.staticTexts.matching(p).firstMatch.waitForExistence(timeout: timeout)
    }

    func testChat() throws {
        guard let f = env["AT_LIVE_PWFILE"], let pw = try? String(contentsOfFile: f, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !pw.isEmpty
        else { throw XCTSkip("没给密码文件") }
        prefix = "chat-"
        launch(["AT_RESET": "0"])
        if any("login-password").waitForExistence(timeout: 6) {
            tap(any("login-password"))
            app.typeText(pw)
            tap(any("login-submit"))
            for l in ["以后", "Not Now"] { let b = app.buttons[l].firstMatch; if b.waitForExistence(timeout: 3) { b.tap(); break } }
        }
        XCTAssertTrue(any("verdict").waitForExistence(timeout: 60), "登录后首页没出来")
        tab("会话")
        shot("00-sessions", wait: 3)
        // 会话页一直在推实时消息，按 id 找元素会等不到空闲；按位置点右上角「新聊天」
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.095)).tap()
        XCTAssertTrue(any("chat-input").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 2)
        shot("01-new-chat")
        tap(any("chat-input"))
        app.typeText("测试一下手机聊天：42 的平方是多少？只回答数字，别做别的。")
        shot("02-typed", wait: 0.6)
        tap(any("chat-send"))
        Thread.sleep(forTimeInterval: 1.5)
        // 它还在回，接着发第二句：应该排队，等第一句回完自动发
        tap(any("chat-input"))
        app.typeText("再加 1 呢？只回答数字。")
        tap(any("chat-send"))
        shot("03-queued", wait: 1.2)
        XCTAssertTrue(waitText("1764", timeout: 120), "第一句没回")
        shot("04-reply", wait: 1)
        XCTAssertTrue(waitText("1765", timeout: 180), "排队的第二句没自动发出去，或者没记住上一句")
        shot("06-followup", wait: 1.5)
        app.swipeDown(velocity: .slow)
        shot("07-keyboard-down", wait: 1)
        back()
        Thread.sleep(forTimeInterval: 2)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).tap()
        let t0 = Date()
        XCTAssertTrue(any("chat-input").waitForExistence(timeout: 20), "点开老会话没出来")
        print("OPEN-SECONDS", Date().timeIntervalSince(t0))
        shot("08-open-old-2s", wait: 2)
        shot("08b-open-old-6s", wait: 4)
        // 退出登录，测试令牌作废
        back()
        tab("小镇")
        any("open-settings").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(any("settings-route").waitForExistence(timeout: 8))
        app.swipeUp(velocity: .slow)
        let out = any("settings-logout")
        if out.waitForExistence(timeout: 5) {
            out.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
            let c = app.sheets.buttons["退出登录"].firstMatch
            let c2 = app.buttons.matching(NSPredicate(format: "label == '退出登录'")).element(boundBy: 1)
            if c.waitForExistence(timeout: 4) { c.tap() } else if c2.exists { c2.tap() }
        }
    }
}

final class V32InteractiveVerify: TourBase {
    func testPlusAndJumpToBottom() throws {
        prefix = "v32-"
        launch(["AT_RESET": "0", "AT_OPEN_SESSION": "studio:d930c534-9927-432a-adbe-0e7f05e54b32"])
        let plusBtn = app.buttons["model-slider-pill"].firstMatch
        XCTAssertTrue(plusBtn.waitForExistence(timeout: 12), "左下角 + 按钮未出现")
        shot("01-initial-bottom", wait: 2.5)

        // 1. 真实手指点击左下角 + 圆钮 -> 断言液态双滑块控制舱真实弹出
        plusBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let deckHeader = app.staticTexts["模型与思考深度"].firstMatch
        XCTAssertTrue(deckHeader.waitForExistence(timeout: 2.5), "真实点击左 + 后控制舱未弹出！")
        shot("02-tapped-plus-open", wait: 0.8)

        // 2. 再次真实点击左下角 × 圆钮 -> 断言控制舱收起
        plusBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertFalse(deckHeader.exists, "再次点击 × 后控制舱未收起！")

        // 3. 真实手指向下拖动（往上看历史消息） -> 断言右侧「↓ 一键到底」按钮真实浮现
        let scroll = app.scrollViews.firstMatch
        scroll.swipeDown(velocity: .fast)
        scroll.swipeDown(velocity: .fast)
        let jumpBtn = app.buttons["jump-to-bottom-btn"].firstMatch
        XCTAssertTrue(jumpBtn.waitForExistence(timeout: 2.5), "往上滑动后右侧一键到底按钮未出现！")
        shot("03-scrolled-up-jump-visible", wait: 0.8)

        // 4. 真实手指点击右侧「↓ 一键到底」按钮 -> 断言回到底部且按钮自动隐去
        jumpBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.0)
        shot("04-tapped-jump-back-bottom", wait: 0.5)
        XCTAssertFalse(jumpBtn.exists, "点击一键到底后未回到底部！")
    }

    func testDeepInteractionsV33() throws {
        prefix = "v33-"
        launch(["AT_RESET": "0", "AT_OPEN_SESSION": "studio:d930c534-9927-432a-adbe-0e7f05e54b32"])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 12), "顶栏紧贴标题胶囊未出现")
        Thread.sleep(forTimeInterval: 2.2)

        // 1. 真实点击顶栏中间标题胶囊 -> 展开液态双滑块控制舱
        titlePill.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let deckHeader = app.staticTexts["模型与思考深度"].firstMatch
        XCTAssertTrue(deckHeader.waitForExistence(timeout: 2.5), "点击顶栏标题胶囊未弹出控制舱")

        // 2. 点击底部输入框聚焦键盘 -> 断言控制舱自动收起且消息完整推到键盘上方不遮挡
        let tf = app.textFields.firstMatch
        tf.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.9)
        XCTAssertFalse(deckHeader.exists, "弹起键盘时未自动收起 + 控制舱")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "点击输入框未弹起系统键盘")
        shot("01-keyboard-glide-auto-close-deck", wait: 0.3)

        // 3. 在键盘上方真实消息可视区向下滑动 -> 断言键盘立刻丝滑收起，再点一键到底回到底部
        let win = app.windows.firstMatch
        let scroll = app.scrollViews.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            .press(forDuration: 0.02, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.46)), withVelocity: .fast, thenHoldForDuration: 0.02)
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "滑动消息区后系统键盘未即时收起！")
        let jumpBtn = app.buttons["jump-to-bottom-btn"].firstMatch
        if jumpBtn.exists {
            jumpBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.8)
        }

        // 4. 电报同款：直接在可见消息气泡文字上向左横滑 -> 断言穿透 UITextView 触发弹性引用胶囊
        let bubbles = app.otherElements.matching(identifier: "chat-bubble").allElementsBoundByIndex
        let visibleBubble = bubbles.last(where: { $0.exists && $0.frame.minY > 110 && $0.frame.maxY < 720 && $0.frame.height > 28 })
        XCTAssertNotNil(visibleBubble, "未找到可见消息气泡元素")
        if let b = visibleBubble {
            let pStart = b.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.5))
            let pEnd = b.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5))
            pStart.press(forDuration: 0.02, thenDragTo: pEnd, withVelocity: .fast, thenHoldForDuration: 0.02)
        }
        let quotePill0 = app.descendants(matching: .any)["quote-pill-0"].firstMatch
        XCTAssertTrue(quotePill0.waitForExistence(timeout: 2.5), "左滑气泡未触发弹性引用胶囊！")
        shot("02-swipe-left-bubble-quoted", wait: 0.5)

        // 5. 在键盘上方消息区向下滑动收起键盘，回到底部后轻拉半屏，点击最新一轮的「已更改 1 个文件」胶囊
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            .press(forDuration: 0.02, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48)), withVelocity: .default, thenHoldForDuration: 0.02)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "二次滑动消息区后键盘未收起")
        if jumpBtn.exists {
            jumpBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.7)
        }
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
            .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.56)), withVelocity: .slow, thenHoldForDuration: 0.05)
        Thread.sleep(forTimeInterval: 0.6)
        let diffBtns = app.buttons.matching(NSPredicate(format: "label CONTAINS '已更改'")).allElementsBoundByIndex
        let visibleDiff = diffBtns.last(where: { $0.exists && $0.frame.minY > 110 && $0.frame.maxY < 740 }) ?? diffBtns.last
        XCTAssertNotNil(visibleDiff, "未找到文件变更胶囊")
        visibleDiff?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["变更文件评审"].waitForExistence(timeout: 3), "点击文件变更胶囊未打开评审面板")
        shot("03-diff-sheet-opened", wait: 0.6)
        let quoteFileBtn = app.buttons["引用此文件"].firstMatch
        if quoteFileBtn.exists {
            quoteFileBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let quotePill1 = app.descendants(matching: .any)["quote-pill-1"].firstMatch
            XCTAssertTrue(quotePill1.waitForExistence(timeout: 2.5), "评审面板引用文件未加入第 2 枚引用胶囊")
        } else {
            app.navigationBars["变更文件评审"].buttons["完成"].firstMatch.tap()
        }
        Thread.sleep(forTimeInterval: 0.5)
        // 收起键盘并清空测试引用，保持草稿箱干净
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            .press(forDuration: 0.02, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.46)), withVelocity: .fast, thenHoldForDuration: 0.02)
        Thread.sleep(forTimeInterval: 0.5)
        let clearQuotesBtn = app.buttons["清空"].firstMatch
        if clearQuotesBtn.exists {
            clearQuotesBtn.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }

        // 6. 点左上角返回胶囊回工作台 -> 切到「审片」打开全屏刷片页 -> 验证左上关闭钮避开灵动岛且可点击退出
        app.buttons["返回"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.8)
        app.tabBars.buttons["审片"].firstMatch.tap()
        let feedHero = app.buttons["sv-feed"].firstMatch
        if feedHero.waitForExistence(timeout: 5) {
            feedHero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let feedClose = app.buttons["feed-close"].firstMatch
            XCTAssertTrue(feedClose.waitForExistence(timeout: 4), "审片全屏页关闭按钮未出现")
            XCTAssertGreaterThan(feedClose.frame.minY, 48, "审片全屏页顶栏与灵动岛重叠！")
            shot("04-review-feed-safe-topbar", wait: 0.8)
            feedClose.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.7)
            XCTAssertFalse(feedClose.exists, "审片全屏页关闭按钮点击无效")
        }

        // 7. 切到「机房」打开设置面板验收
        app.tabBars.buttons["机房"].firstMatch.tap()
        let openSettings = app.buttons["open-settings"].firstMatch
        if openSettings.waitForExistence(timeout: 4) {
            openSettings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(app.descendants(matching: .any)["settings-route"].firstMatch.waitForExistence(timeout: 3), "设置面板未弹出")
            shot("05-overview-settings-sheet", wait: 0.6)
            app.buttons["完成"].firstMatch.tap()
        }
    }

    func testV34BubbleThemeSettingsSwitch() throws {
        prefix = "v34-"
        launch([
            "AT_RESET": "1",
            "AT_OPEN_SESSION": "studio:d930c534-9927-432a-adbe-0e7f05e54b32",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 12), "会话顶栏标题胶囊未出现")
        Thread.sleep(forTimeInterval: 2.0)

        let scroll = app.scrollViews.firstMatch
        scroll.swipeDown(velocity: .fast)
        scroll.swipeDown(velocity: .fast)
        scroll.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 0.8)
        shot("01-default-sapphire-chat", wait: 0.4)

        // 直接点击对话页右上角「•••」菜单 -> 「外观与气泡设置」，验证默认选中「皇家深海宝蓝」
        let moreMenu = app.buttons["对话菜单"].firstMatch
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 4), "右上角对话菜单未出现")
        moreMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let openSettingsMenuBtn = app.buttons["外观与气泡设置"].firstMatch
        XCTAssertTrue(openSettingsMenuBtn.waitForExistence(timeout: 4), "菜单中未出现外观与气泡设置项")
        openSettingsMenuBtn.tap()

        let sapphireBtn = any("bubble-theme-sapphire")
        let abyssalBtn = any("bubble-theme-abyssal")
        XCTAssertTrue(sapphireBtn.waitForExistence(timeout: 5), "设置中未找到皇家深海宝蓝选项")
        XCTAssertTrue(abyssalBtn.exists, "设置中未找到幽邃暗夜普鲁士蓝选项")
        shot("02-settings-default-sapphire", wait: 0.6)

        // 点击切换到「幽邃暗夜普鲁士蓝」 -> 预览气泡即时变色
        abyssalBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.5)
        shot("03-settings-switched-abyssal", wait: 0.5)

        // 关闭设置弹窗 -> 底层已打开的会话无需重载，气泡已实时切换为档位 2 幽邃暗夜普鲁士蓝
        dismissSheet()
        Thread.sleep(forTimeInterval: 0.6)
        shot("04-chat-live-abyssal", wait: 0.5)
    }

    func testV36PairedMultiAnnotations() throws {
        prefix = "v36-"
        launch([
            "AT_RESET": "1",
            "AT_DEMO": "1",
            "AT_DEMO_SELECTION": "1",
            "AT_OPEN_SESSION": "studio:1067c60d-d9f8-4e4d-ab97-de421ec8d9d4",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 12), "会话顶栏未出现")
        Thread.sleep(forTimeInterval: 1.5)

        // 1. 选中文字后点击悬浮菜单「标注修改」 -> 弹出定点批注半屏浮窗 -> 输入第 1 条修改意见 -> 点「加入批注单（继续看）」
        let annotateCallout = app.buttons["标注修改"].firstMatch
        XCTAssertTrue(annotateCallout.waitForExistence(timeout: 5), "选词悬浮菜单「标注修改」未出现")
        shot("01-selection-callout", wait: 0.3)
        annotateCallout.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let sheetInput = any("annotate-sheet-input")
        XCTAssertTrue(sheetInput.waitForExistence(timeout: 4), "定点批注半屏浮窗未弹出")
        Thread.sleep(forTimeInterval: 0.4)
        app.typeText("这里精简成一句话，去掉技术术语")
        shot("02-annotate-sheet-typed", wait: 0.4)

        let addBatchBtn = any("annotate-add-batch-btn")
        XCTAssertTrue(addBatchBtn.exists, "加入批注单按钮未出现")
        addBatchBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.7)

        // 2. 再点「已更改 1 个文件」 -> 「引用此文件」加入第 2 处引用 -> 底部自动呈现 ①② 纵向逐条配对批注单
        let diffBtns = app.buttons.matching(NSPredicate(format: "label CONTAINS '已更改'")).allElementsBoundByIndex
        if let db = diffBtns.last {
            db.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let quoteFileBtn = app.buttons["引用此文件"].firstMatch
            if quoteFileBtn.waitForExistence(timeout: 3) {
                quoteFileBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }

        let note1 = any("quote-note-1")
        XCTAssertTrue(note1.waitForExistence(timeout: 4), "第 2 处引用的独立修改意见输入框未出现")
        note1.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.3)
        app.typeText("加上断网重试兜底")

        // 轻滑聊天区收起键盘，完整展示底部纵向编号 ①② 逐条配对批注单
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18))
            .press(forDuration: 0.02, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)), withVelocity: .fast, thenHoldForDuration: 0.02)
        Thread.sleep(forTimeInterval: 0.6)
        shot("03-multi-paired-stack", wait: 0.4)

        // 3. 在底部主输入框补一句总体说明并点击发送 -> 验证皇家深海宝蓝气泡内 ①② 原文与各自修改意见一一对应呈现
        let mainTf = app.textFields["补充整体说明（选填）"].firstMatch
        if mainTf.exists {
            mainTf.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.3)
            app.typeText("按上面两处直接改好发版")
        }
        let sendBtn = app.buttons["agy-send-btn"].firstMatch
        XCTAssertTrue(sendBtn.waitForExistence(timeout: 3), "发送按钮未出现")
        sendBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.0)
        shot("04-sent-paired-bubble", wait: 0.5)
    }

    func testV37PlainQuoteAutoFocusKeyboard() throws {
        prefix = "v37-"
        launch([
            "AT_RESET": "1",
            "AT_DEMO": "1",
            "AT_DEMO_SELECTION": "1",
            "AT_OPEN_SESSION": "studio:1067c60d-d9f8-4e4d-ab97-de421ec8d9d4",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 12), "会话顶栏未出现")
        Thread.sleep(forTimeInterval: 1.5)

        // 1. 划词后点击普通「引用」 -> 不点输入框，验证底部单行引用条出现 + 软键盘自动弹起 + 光标自动进主输入框
        let quoteCallout = app.buttons["引用"].firstMatch
        XCTAssertTrue(quoteCallout.waitForExistence(timeout: 5), "选词悬浮菜单「引用」未出现")
        quoteCallout.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let removeQuoteBtn = app.buttons["quote-remove-0"].firstMatch
        XCTAssertTrue(removeQuoteBtn.waitForExistence(timeout: 3), "底部单行引用胶囊未出现")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "点击普通引用后软键盘未自动弹起")
        shot("01-plain-quote-autofocused", wait: 0.45)

        // 2. 全程零多余点击：不碰输入框直接盲敲文字，验证字符直接落入主输入框并点发送成真气泡
        app.typeText("可以啊，直接按这个做")
        shot("02-typed-zero-extra-tap", wait: 0.4)

        // 3. 点击发送 -> 验证未点输入框盲敲的文字随单条引用一起发出成为宝蓝气泡
        let sendBtn = app.buttons["agy-send-btn"].firstMatch
        XCTAssertTrue(sendBtn.waitForExistence(timeout: 3), "发送按钮未出现")
        sendBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.9)
        let sentBubbleText = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '可以啊，直接按这个做' OR value CONTAINS '可以啊，直接按这个做'")).firstMatch
        XCTAssertTrue(sentBubbleText.waitForExistence(timeout: 3), "盲敲文字未能随引用一起发出")
        shot("03-sent-single-quote", wait: 0.4)
    }

    func testVoicePlaybackV38() throws {
        prefix = "v38-"
        launch([
            "AT_RESET": "0",
            "AT_OPEN_SESSION": "studio:c89e06bb-f3b2-4ac3-a954-65ffacc0a2e5",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 15), "会话顶栏未出现")
        Thread.sleep(forTimeInterval: 2.5)

        // 1. 验证气泡底部轻巧单色「语音播放」胶囊出现
        let ttsBtns = app.buttons.matching(identifier: "bubble-tts-btn").allElementsBoundByIndex
        let visibleTtsBtn = ttsBtns.last(where: { $0.exists && $0.frame.minY > 110 && $0.frame.maxY < 815 }) ?? ttsBtns.last ?? app.buttons["bubble-tts-btn"].firstMatch
        XCTAssertTrue(visibleTtsBtn.waitForExistence(timeout: 6), "消息气泡下方的语音播放胶囊未出现")
        shot("01-bubble-voice-idle", wait: 0.6)

        // 2. 真手指点击「语音播放」胶囊 -> 断言展开内嵌进度播控条并连接 VoiceHub 真实合成播放，再点倍速切到 1.25×
        visibleTtsBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let rateBtn = app.buttons["tts-rate-btn"].firstMatch
        XCTAssertTrue(rateBtn.waitForExistence(timeout: 6), "点击语音播放后内嵌播控条未展开")
        Thread.sleep(forTimeInterval: 3.8) // 等待首段合成完毕进入真实播放进度态

        rateBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.6)
        shot("02-bubble-voice-playing", wait: 0.5)

        // 3. 点击左上角返回工作台列表 -> 断言跨页悬浮迷你语音条无缝接棒持续播放
        let backBtn = app.buttons["返回"].firstMatch
        XCTAssertTrue(backBtn.waitForExistence(timeout: 3), "左上角返回按钮未找到")
        backBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let miniToggle = app.buttons["mini-tts-toggle"].firstMatch
        XCTAssertTrue(miniToggle.waitForExistence(timeout: 5), "返回工作台列表后顶部跨页迷你语音条未出现")
        shot("03-workspace-mini-bar", wait: 0.8)

        // 4. 停止跨页迷你条后切去「机房 -> 设置」核验「语音播报」音色与自动播报分区
        let miniClose = app.buttons["mini-tts-close"].firstMatch
        if miniClose.exists {
            miniClose.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.4)
        }
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.945)).tap() // 底部第三栏「机房」
        let openSettings = app.buttons["open-settings"].firstMatch
        if !openSettings.waitForExistence(timeout: 3) {
            let tabMachine = app.tabBars.buttons["机房"].firstMatch
            if tabMachine.exists { tabMachine.tap() }
        }
        XCTAssertTrue(openSettings.waitForExistence(timeout: 6), "机房页右上角设置按钮未出现")
        openSettings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.0)
        app.swipeUp(velocity: .slow)
        let voiceRow = scrollFind("tts-voice-default-female")
        XCTAssertTrue(voiceRow.exists, "设置页语音播报音色列表未找到")
        shot("04-settings-voice-section", wait: 0.6)
    }

    func testGalleryZoomPanNoPageFlipV310() throws {
        prefix = "v310-"
        launch([
            "AT_RESET": "0",
            "AT_OPEN_SESSION": "local:20236df1-b4fb-48ea-ba33-26c7ef62d594",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 15), "会话顶栏未出现")
        Thread.sleep(forTimeInterval: 3.0)

        // 找到屏幕内最新一组的图片卡片并点开多图灯箱（如果底部是文字，往上微拉找到最后一张图片卡片）
        let win = app.windows.firstMatch
        var targetImg: XCUIElement?
        for _ in 0..<6 {
            let cards = app.buttons.matching(identifier: "chat-image-card").allElementsBoundByIndex
            if let vis = cards.last(where: { $0.exists && $0.frame.minY > 90 && $0.frame.maxY < 770 && $0.frame.height > 40 }) {
                targetImg = vis
                break
            }
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
                .press(forDuration: 0.03, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)), withVelocity: .default, thenHoldForDuration: 0.05)
            Thread.sleep(forTimeInterval: 0.8)
        }
        guard let card = targetImg else {
            XCTFail("未在 AI 机柜项目会话中找到可见图片卡片")
            return
        }
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let indicator = app.staticTexts["gallery-page-indicator"].firstMatch
        XCTAssertTrue(indicator.waitForExistence(timeout: 6), "多图相册页码指示器未出现")
        Thread.sleep(forTimeInterval: 1.0)

        // 切到第 2 张（2 / 3，DXF 刀路图）
        if indicator.label.hasPrefix("1 /") {
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5))
                .press(forDuration: 0.02, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.5)), withVelocity: .fast, thenHoldForDuration: 0.02)
            Thread.sleep(forTimeInterval: 0.7)
        } else if indicator.label.hasPrefix("3 /") {
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.5))
                .press(forDuration: 0.02, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)), withVelocity: .fast, thenHoldForDuration: 0.02)
            Thread.sleep(forTimeInterval: 0.7)
        }
        XCTAssertTrue(indicator.label.hasPrefix("2 /"), "未能切到第 2 张图纸，当前为：\(indicator.label)")
        shot("01-page2-1x", wait: 0.4)

        // 1. 双击屏幕中心放大到 2.8x
        let center = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.doubleTap()
        Thread.sleep(forTimeInterval: 0.7)

        // 2. 放大状态下连续大幅度从左往右横拖两次（旧版这一下会直接把左边第 1 张光轴图拖进来触发翻页！）
        let leftPt = win.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.52))
        let rightPt = win.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.52))
        leftPt.press(forDuration: 0.03, thenDragTo: rightPt, withVelocity: .fast, thenHoldForDuration: 0.05)
        Thread.sleep(forTimeInterval: 0.5)
        leftPt.press(forDuration: 0.03, thenDragTo: rightPt, withVelocity: .fast, thenHoldForDuration: 0.05)
        Thread.sleep(forTimeInterval: 0.6)

        // 断言：放大拖拽后页码必须 100% 锁定在 2 / 3，绝不触发翻页！
        XCTAssertTrue(indicator.label.hasPrefix("2 /"), "放大后横向拖拽错误触发了翻页！当前页码：\(indicator.label)")
        shot("02-zoomed-dragged-locked-page2", wait: 0.4)

        // 3. 再次双击缩回 1.0x，随后从左往右划 -> 断言立刻恢复正常翻回 1 / 3
        center.doubleTap()
        Thread.sleep(forTimeInterval: 0.7)
        leftPt.press(forDuration: 0.02, thenDragTo: rightPt, withVelocity: .fast, thenHoldForDuration: 0.02)
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertTrue(indicator.label.hasPrefix("1 /"), "缩回 1x 后未能正常翻回第 1 张，当前页码：\(indicator.label)")
        shot("03-unzoomed-swiped-page1", wait: 0.4)
    }

    func testCompactThumbnailsAndVideoPlayV311() throws {
        prefix = "v311-"

        // 第一段：打开老板截图反馈的原会话（AI小镇语音播报功能开发），验收未点击时多图与单图均为紧凑小缩略图，点击才丝滑放大全屏
        launch([
            "AT_RESET": "0",
            "AT_OPEN_SESSION": "studio:f6178151-cd9c-4eb4-80ea-02c00837f4a9",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 15), "会话顶栏未出现")
        Thread.sleep(forTimeInterval: 3.0)

        let win = app.windows.firstMatch
        var visibleThumb: XCUIElement?
        for _ in 0..<6 {
            let cards = app.buttons.matching(identifier: "chat-image-card").allElementsBoundByIndex
            let inViewport = cards.filter { $0.exists && $0.frame.minY > 158 && $0.frame.maxY < 750 && $0.frame.height > 40 }
            // 优先定位多图并排紧凑网格（同排存在多个 <= 115pt 的方缩略图）或单张紧凑缩略图
            if let multi = inViewport.first(where: { $0.frame.width <= 120 && $0.frame.height <= 120 }) ?? inViewport.last {
                visibleThumb = multi
                break
            }
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
                .press(forDuration: 0.03, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74)), withVelocity: .default, thenHoldForDuration: 0.05)
            Thread.sleep(forTimeInterval: 0.9)
        }

        guard let thumb = visibleThumb else {
            XCTFail("未在会话中找到紧凑图片缩略图")
            return
        }

        // 硬性断言：未点击状态必须是紧凑缩略图（宽高远小于旧版 340pt 满屏巨图）
        XCTAssertLessThanOrEqual(thumb.frame.height, 175, "图片未点击时高度过大（\(thumb.frame.height)pt），未缩成紧凑缩略图")
        XCTAssertLessThanOrEqual(thumb.frame.width, 195, "图片未点击时宽度过大（\(thumb.frame.width)pt），未缩成紧凑缩略图")
        shot("01-compact-thumbnails", wait: 0.6)

        // 点击缩略图 -> 验证缩放过渡展开全屏灯箱
        thumb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let closeBtn = app.buttons["lightbox-close"].firstMatch
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 6), "点击缩略图后未能放大打开全屏看图器")
        shot("02-thumbnail-zoomed-fullscreen", wait: 0.8)

        // 点击关闭 -> 验证丝滑缩回原缩略图
        closeBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(closeBtn.exists, "关闭全屏看图器后遮罩未退出")

        // 第二段：打开末尾消息含本地视频成片的真实会话，验收对话内直接展示带首帧封面的视频转发卡片，点击一键开播
        app.terminate()
        launch([
            "AT_RESET": "0",
            "AT_OPEN_SESSION": "studio:3d0a2084-bcbb-4ef6-aa17-d3c4df94cfc4",
            "AT_APPEARANCE": "dark",
        ])

        XCTAssertTrue(app.buttons["chat-title-pill"].firstMatch.waitForExistence(timeout: 15), "视频会话顶栏未出现")
        Thread.sleep(forTimeInterval: 3.0)

        var targetVideoCard: XCUIElement?
        for _ in 0..<6 {
            let vCards = app.buttons.matching(identifier: "chat-video-card").allElementsBoundByIndex
            if let vis = vCards.last(where: { $0.exists && $0.frame.minY > 158 && $0.frame.maxY < 750 && $0.frame.height > 60 }) {
                targetVideoCard = vis
                break
            }
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
                .press(forDuration: 0.03, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74)), withVelocity: .default, thenHoldForDuration: 0.05)
            Thread.sleep(forTimeInterval: 0.9)
        }

        guard let videoCard = targetVideoCard else {
            XCTFail("未在视频会话中找到可点击的视频转发卡片")
            return
        }
        shot("03-video-card-in-chat", wait: 0.8)

        // 单击视频卡片 -> 验证直接弹出原生 AVPlayer 全屏播放器并开始播放，顶栏同时提供一键转发与存相册按钮
        videoCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let vClose = app.buttons["video-player-close"].firstMatch
        let vShare = app.buttons["video-player-share"].firstMatch
        XCTAssertTrue(vClose.waitForExistence(timeout: 8), "点击视频卡片后未能打开全屏视频播放器")
        XCTAssertTrue(vShare.exists, "视频播放器顶栏未显示转发按钮")
        shot("04-video-playing-fullscreen", wait: 2.2)

        vClose.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.7)
    }

    func testIslandAndWidgetsOverhaulV312() throws {
        prefix = "v312-"

        // 1) 验证聊天页内顶部胶囊弹窗已下移至 56pt（绝不遮挡左上角返回键与会话标题胶囊）+ 点亮真实步骤灵动岛
        launch([
            "AT_RESET": "0",
            "AT_OPEN_SESSION": "studio:f6178151-cd9c-4eb4-80ea-02c00837f4a9",
            "AT_DEMO_BANNER": "1",
            "AT_DEMO_ISLAND": "1",
            "AT_APPEARANCE": "dark",
        ])

        let titlePill = app.buttons["chat-title-pill"].firstMatch
        XCTAssertTrue(titlePill.waitForExistence(timeout: 15), "会话顶栏未出现")
        shot("01-banner-safe-below-topbar", wait: 1.3)

        // 2) 退回 iPhone 主屏幕，直接验收真实 iOS 系统顶部灵动岛紧凑态点亮效果（步骤徽标不再是 0/0）
        XCUIDevice.shared.press(.home)
        shot("02-system-dynamic-island-home", wait: 1.8)

        // 3) 打开「灵动岛与小组件」总控面板（深色模式 + 浅色模式对比），核验单色灵动岛与四机实时双栏小组件
        app.terminate()
        launch([
            "AT_RESET": "0",
            "AT_TAB": "town",
            "AT_OPEN_ISLAND_SHEET": "1",
            "AT_APPEARANCE": "dark",
        ])
        Thread.sleep(forTimeInterval: 2.2)
        app.swipeUp(velocity: .slow)
        shot("03-widget-preview-dark", wait: 0.8)

        app.terminate()
        launch([
            "AT_RESET": "0",
            "AT_TAB": "town",
            "AT_OPEN_ISLAND_SHEET": "1",
            "AT_APPEARANCE": "light",
        ])
        Thread.sleep(forTimeInterval: 2.2)
        app.swipeUp(velocity: .slow)
        shot("04-widget-preview-light", wait: 0.8)
    }

    func testDynamicHostsGridV313() throws {
        prefix = "v313-"
        launch([
            "AT_RESET": "0",
            "AT_TAB": "town",
            "AT_APPEARANCE": "dark",
        ])
        let anyHostCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'host-'")).firstMatch
        XCTAssertTrue(anyHostCard.waitForExistence(timeout: 15), "动态主机卡片未出现")
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 0.8)
        shot("01-dynamic-hosts-grid", wait: 0.8)
    }

    func testRealAntigravityQuotaV314() throws {
        prefix = "v314-"
        launch([
            "AT_RESET": "0",
            "AT_TAB": "town",
            "AT_APPEARANCE": "dark",
        ])
        XCTAssertTrue(app.staticTexts["Gemini 4 主力池"].waitForExistence(timeout: 15), "机房页未显示 Gemini 4 主力池真实配额标签")
        XCTAssertTrue(app.staticTexts["独立救急池"].exists, "机房页未显示独立救急池标签")
        shot("01-real-antigravity-quota", wait: 1.5)
    }
}
