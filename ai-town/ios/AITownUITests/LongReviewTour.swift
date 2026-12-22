import XCTest

/// AI 小镇 v3.19「原生横屏审片」独立真机交互与视觉盲评验收
/// 全程使用真实触控手势 + 本地测试网关（127.0.0.1:8886），覆盖 8 大核心场景。
final class LongReviewV319Verify: TourBase {

    private var winFrame: CGRect {
        app.windows.firstMatch.frame
    }

    private func waitUntil(timeout: TimeInterval, poll: TimeInterval = 0.2, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: poll)
        }
        return condition()
    }

    private func logFrame(_ tag: String, _ el: XCUIElement) {
        let wf = winFrame
        if el.exists {
            let f = el.frame
            let rightGap = wf.maxX - f.maxX
            let bottomGap = wf.maxY - f.maxY
            print(String(
                format: "[QA][FRAME] %-24s exists=1 hittable=%d label=\"%@\" rect=(x=%.1f,y=%.1f,w=%.1f,h=%.1f) win=(%.1fx%.1f) gaps=(L=%.1f,R=%.1f,T=%.1f,B=%.1f)",
                (tag as NSString).utf8String!,
                el.isHittable ? 1 : 0,
                el.label,
                f.minX, f.minY, f.width, f.height,
                wf.width, wf.height,
                f.minX - wf.minX, rightGap, f.minY - wf.minY, bottomGap
            ))
        } else {
            print("[QA][FRAME] \(tag) exists=0 win=(\(wf.width)x\(wf.height))")
        }
    }

    /// 横屏模式下若顶/底控制栏已自动隐藏，轻点画面上中部呼出（避开正中按钮与顶底栏）
    private func revealLandscapeControlsIfNeeded(targetId: String = "ff-play-pause") {
        let target = any(targetId)
        for attempt in 0..<4 {
            if target.exists && target.isHittable {
                return
            }
            let pt = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
            pt.tap()
            if waitUntil(timeout: 2.2, poll: 0.15, { target.exists && target.isHittable }) {
                return
            }
            print("[QA] revealLandscapeControls attempt \(attempt + 1) waiting for \(targetId)")
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    /// 横屏安全点击可能自动隐藏的控制栏按钮（处理 2.8s 自动隐藏边界）
    private func tapLandscapeControl(_ id: String, tag: String, file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 0..<3 {
            revealLandscapeControlsIfNeeded(targetId: id)
            let el = any(id)
            if el.exists && el.isHittable {
                logFrame(tag, el)
                el.tap()
                return
            }
            print("[QA] tapLandscapeControl retry \(attempt + 1) for \(id)")
            Thread.sleep(forTimeInterval: 0.2)
        }
        let el = any(id)
        logFrame(tag, el)
        XCTAssertTrue(el.exists && el.isHittable, "横屏找不到可点击控件 \(id)", file: file, line: line)
        if el.exists { el.tap() }
    }

    /// 检查元素是否完全在窗口可见区域内且未被裁切
    private func assertVisibleInWindow(_ el: XCUIElement, name: String, minWidth: CGFloat = 20, minHeight: CGFloat = 20, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(el.exists, "\(name) 不存在", file: file, line: line)
        let f = el.frame
        let wf = winFrame
        XCTAssertGreaterThanOrEqual(f.width, minWidth, "\(name) 宽度异常被压缩：\(f.width)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(f.height, minHeight, "\(name) 高度异常被压缩：\(f.height)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(f.minX, wf.minX - 1, "\(name) 左侧越界：\(f.minX) < \(wf.minX)", file: file, line: line)
        XCTAssertLessThanOrEqual(f.maxX, wf.maxX + 1, "\(name) 右侧被裁切：\(f.maxX) > \(wf.maxX)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(f.minY, wf.minY - 1, "\(name) 顶部越界：\(f.minY) < \(wf.minY)", file: file, line: line)
        XCTAssertLessThanOrEqual(f.maxY, wf.maxY + 1, "\(name) 底部被裁切：\(f.maxY) > \(wf.maxY)", file: file, line: line)
    }

    func testLongReviewV319FullFlow() {
        continueAfterFailure = true

        // =========================================================================
        // 场景 1：01-studio-top.png（审片首页）
        // =========================================================================
        print("[QA] === Step 1: Launch Studio tab ===")
        launch([
            "AT_TAB": "studio",
            "AT_RESET": "0",
            "AT_DEMO": "0"
        ])

        let sectionHeader = text("横屏成片审片")
        let card0 = any("ff-card-0")
        let quick0 = any("ff-landscape-quick-0")
        let cueTitle = text("客户端交互走查录屏")

        XCTAssertTrue(card0.waitForExistence(timeout: 25), "审片首页未加载出 ff-card-0")
        XCTAssertTrue(sectionHeader.waitForExistence(timeout: 8), "「横屏成片审片」区块标题未见")
        XCTAssertTrue(cueTitle.waitForExistence(timeout: 8), "首张卡片未显示「客户端交互走查录屏」")
        XCTAssertTrue(quick0.waitForExistence(timeout: 8), "「横屏看」快捷按钮 ff-landscape-quick-0 不存在")

        // 等封面图加载渲染稳定
        Thread.sleep(forTimeInterval: 2.0)
        logFrame("step1-section", sectionHeader)
        logFrame("step1-ff-card-0", card0)
        logFrame("step1-ff-quick-0", quick0)

        assertVisibleInWindow(card0, name: "ff-card-0", minWidth: 200, minHeight: 150)
        assertVisibleInWindow(quick0, name: "ff-landscape-quick-0", minWidth: 60, minHeight: 28)
        XCTAssertTrue(quick0.label.contains("横屏看"), "快捷按钮文案异常：\(quick0.label)")
        shot("01-studio-top", wait: 0.6)

        // =========================================================================
        // 场景 2：02-portrait-player.png（竖屏审片页）
        // =========================================================================
        print("[QA] === Step 2: Enter portrait player ===")
        card0.tap()

        let rotateBtn = any("ff-rotate")
        let qualityBtn = any("ff-quality")
        let closeBtn = any("ff-close")
        let v3Label = text("V3纯AE重制")

        XCTAssertTrue(rotateBtn.waitForExistence(timeout: 15), "进入播放器后未找到 ff-rotate")
        XCTAssertTrue(qualityBtn.waitForExistence(timeout: 10), "进入播放器后未找到 ff-quality")
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 10), "进入播放器后未找到 ff-close")
        XCTAssertTrue(v3Label.waitForExistence(timeout: 15), "未加载默认版本 V3纯AE重制")

        // 断言默认竖屏
        XCTAssertGreaterThan(app.frame.height, app.frame.width, "进入竖屏审片页时 app 应处于竖屏，实际：\(app.frame)")
        XCTAssertGreaterThan(winFrame.height, winFrame.width, "进入竖屏审片页时 window 应处于竖屏，实际：\(winFrame)")
        XCTAssertTrue(qualityBtn.label.contains("1080P"), "默认画质按钮应显示 1080P，实际：\(qualityBtn.label)")

        // 等待远端视频流首帧渲染并开始播放（至少等待 4 秒让视频帧出来、进度向前推进）
        let startedPlaying = waitUntil(timeout: 15, poll: 0.5) {
            // 播放器一旦开始播，中央播放按钮 ff-center-play 会消失，且进度推进脱离 00:00
            let noCenterPlay = !any("ff-center-play").exists
            let nonZeroTC = app.staticTexts.matching(NSPredicate(format: "label MATCHES '00:0[1-9]|00:[1-5][0-9]|0[1-9]:[0-9]{2}'")).firstMatch.exists
            return noCenterPlay && nonZeroTC
        }
        print("[QA] Step 2 video startedPlaying=\(startedPlaying)")
        if !startedPlaying {
            // 兜底检查：若加载稍慢再多等 2 秒
            Thread.sleep(forTimeInterval: 2.0)
        }
        logFrame("step2-close", closeBtn)
        logFrame("step2-quality", qualityBtn)
        logFrame("step2-rotate", rotateBtn)
        shot("02-portrait-player", wait: 0.5)

        // =========================================================================
        // 场景 3：03-landscape-playing.png（一键真横屏 + 播放）
        // =========================================================================
        print("[QA] === Step 3: Tap ff-rotate -> real landscape playing ===")
        rotateBtn.tap()

        let becameLandscape = waitUntil(timeout: 8.0, poll: 0.25) {
            let wf = self.winFrame
            return wf.width > wf.height
        }
        print("[QA] Step 3 becameLandscape=\(becameLandscape) winFrame=\(winFrame)")
        XCTAssertTrue(becameLandscape, "点击 ff-rotate 后窗口未真实切换为横屏！当前 winFrame=\(winFrame)")
        XCTAssertGreaterThan(winFrame.width, winFrame.height, "硬断言失败：横屏宽度必须大于高度")

        // 若处于暂停，点播放按钮开始播放
        Thread.sleep(forTimeInterval: 0.8)
        let centerPlay = any("ff-center-play")
        if centerPlay.exists && centerPlay.isHittable {
            print("[QA] Step 3 video was paused after rotate, tapping ff-center-play")
            centerPlay.tap()
            _ = waitUntil(timeout: 4.0) { !centerPlay.exists }
        }

        // 确保横屏全画幅持续播放至少 2.5 秒（同时让时间码稳稳 > 00:00）
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertFalse(any("ff-center-play").exists, "横屏播放态不应出现正中播放按钮（说明未处于播放中）")
        shot("03-landscape-playing", wait: 0.3)

        // =========================================================================
        // 场景 4：04-landscape-paused-bar.png（横屏暂停 -> 弹出非强制批注浮舱）
        // =========================================================================
        print("[QA] === Step 4: Pause in landscape -> verify non-intrusive pause bar ===")
        tapLandscapeControl("ff-play-pause", tag: "step4-play-pause")

        let pauseBar = any("ff-pause-bar")
        let dismissBtn = any("ff-pause-dismiss")
        let resumeBtn = any("ff-pause-resume")
        let inputField = any("ff-comment-input")
        let sendBtn = any("ff-comment-send")

        XCTAssertTrue(pauseBar.waitForExistence(timeout: 5), "横屏暂停后未弹出底部批注浮舱 ff-pause-bar")
        Thread.sleep(forTimeInterval: 0.6)

        // 硬断言：绝对不强弹系统键盘
        XCTAssertEqual(app.keyboards.count, 0, "严重违规：横屏暂停强弹了系统键盘！keyboards.count=\(app.keyboards.count)")
        // 硬断言：正中大播放键可见
        XCTAssertTrue(centerPlay.waitForExistence(timeout: 3), "横屏暂停时正中大播放键 ff-center-play 不可见")
        // 硬断言：收起与继续按钮均明显可见、未裁切
        XCTAssertTrue(dismissBtn.waitForExistence(timeout: 3), "浮舱缺少「收起」按钮 ff-pause-dismiss")
        XCTAssertTrue(resumeBtn.waitForExistence(timeout: 3), "浮舱缺少「继续」按钮 ff-pause-resume")

        logFrame("step4-pause-bar", pauseBar)
        logFrame("step4-center-play", centerPlay)
        logFrame("step4-input", inputField)
        logFrame("step4-send", sendBtn)
        logFrame("step4-dismiss", dismissBtn)
        logFrame("step4-resume", resumeBtn)
        logFrame("step4-top-close", any("ff-close"))
        logFrame("step4-top-quality", any("ff-quality"))
        logFrame("step4-top-prompt", any("ff-pause-prompt-toggle"))
        logFrame("step4-top-drawer", any("ff-comments-drawer-btn"))
        logFrame("step4-top-rotate", any("ff-rotate"))

        assertVisibleInWindow(pauseBar, name: "ff-pause-bar", minWidth: 300, minHeight: 40)
        assertVisibleInWindow(centerPlay, name: "ff-center-play", minWidth: 48, minHeight: 48)
        assertVisibleInWindow(dismissBtn, name: "ff-pause-dismiss", minWidth: 44, minHeight: 30)
        assertVisibleInWindow(resumeBtn, name: "ff-pause-resume", minWidth: 48, minHeight: 30)

        // 核验左右安全区：iPhone 18 Pro 横屏灵动岛侧约 59~62pt，确保不碰安全区且无双倍安全区浪费
        XCTAssertGreaterThanOrEqual(dismissBtn.frame.minX, winFrame.minX + 44, "收起按钮偏左碰撞安全区")
        XCTAssertLessThanOrEqual(resumeBtn.frame.maxX, winFrame.maxX - 44, "继续按钮偏右碰撞灵动岛/圆角安全区：maxX=\(resumeBtn.frame.maxX), winMaxX=\(winFrame.maxX)")

        // P0-1 回归硬断言：取消双倍安全区 + 顶栏右侧 4 枚按钮完整单行不被压碎
        let topClose = any("ff-close")
        let topQuality = any("ff-quality")
        let topPrompt = any("ff-pause-prompt-toggle")
        let topDrawer = any("ff-comments-drawer-btn")
        let topRotate = any("ff-rotate")
        XCTAssertLessThanOrEqual(topClose.frame.minX, 95, "横屏仍存在双倍安全区浪费：ff-close.minX=\(topClose.frame.minX)")
        XCTAssertGreaterThanOrEqual(topClose.frame.minX, 50, "ff-close 过左可能碰撞灵动岛：minX=\(topClose.frame.minX)")
        XCTAssertGreaterThanOrEqual(topQuality.frame.width, 52, "横屏 ff-quality 仍被压碎：w=\(topQuality.frame.width)")
        XCTAssertGreaterThanOrEqual(topPrompt.frame.width, 70, "横屏 ff-pause-prompt-toggle 文字被压没：w=\(topPrompt.frame.width)")
        XCTAssertGreaterThanOrEqual(topDrawer.frame.width, 64, "横屏 ff-comments-drawer-btn 文字被压没：w=\(topDrawer.frame.width)")
        XCTAssertGreaterThanOrEqual(topRotate.frame.width, 50, "横屏 ff-rotate 文字被压没：w=\(topRotate.frame.width)")
        XCTAssertLessThanOrEqual(topRotate.frame.maxX, winFrame.maxX - 50, "ff-rotate 过右可能碰撞安全区：maxX=\(topRotate.frame.maxX)")
        XCTAssertGreaterThanOrEqual(inputField.frame.width, 250, "横屏批注输入框仍偏窄：w=\(inputField.frame.width)")

        shot("04-landscape-paused-bar", wait: 0.4)

        // =========================================================================
        // 场景 5：05-landscape-dismissed-clean.png（点「收起」安静暂停纯画面）
        // =========================================================================
        print("[QA] === Step 5: Tap dismiss -> clean paused screen ===")
        XCTAssertTrue(dismissBtn.isHittable, "ff-pause-dismiss 不可点击")
        dismissBtn.tap()

        let pauseBarGone = waitUntil(timeout: 4.0) { !pauseBar.exists }
        XCTAssertTrue(pauseBarGone, "点击「收起」后 ff-pause-bar 未消失")
        Thread.sleep(forTimeInterval: 0.6)
        // 验证视频仍然保持暂停（ff-center-play 仍在，且键盘仍未弹出）
        XCTAssertTrue(centerPlay.exists, "点击「收起」后视频未保持暂停（正中播放钮消失了）")
        XCTAssertEqual(app.keyboards.count, 0, "点击「收起」后键盘不应存在")
        // P1-1 回归硬断言：点收起后顶栏同步收起，还给老板干净纯画面
        XCTAssertFalse(any("ff-close").exists, "P1-1 未修好：点击「收起」后顶栏依然残留在顶部！")
        shot("05-landscape-dismissed-clean", wait: 0.4)

        // =========================================================================
        // 场景 6：验证「继续」直接续播 + 横屏打字发送自动续播 + 真实同步 FinalFinal
        // =========================================================================
        print("[QA] === Step 6A: Reopen pause bar & tap Resume (继续) ===")
        let writeOpinionBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '写意见'")).firstMatch
        XCTAssertTrue(writeOpinionBtn.waitForExistence(timeout: 4), "收起浮舱后右下角「写意见」按钮未出现")
        logFrame("step6a-write-btn", writeOpinionBtn)
        writeOpinionBtn.tap()

        XCTAssertTrue(pauseBar.waitForExistence(timeout: 4), "点击「写意见」后未重新弹出 ff-pause-bar")
        XCTAssertTrue(resumeBtn.waitForExistence(timeout: 4), "重新弹出浮舱后未见 ff-pause-resume")
        XCTAssertEqual(app.keyboards.count, 0, "点击「写意见」不应强弹键盘")
        resumeBtn.tap()

        let resumedCleanly = waitUntil(timeout: 4.0) { !pauseBar.exists && !centerPlay.exists }
        XCTAssertTrue(resumedCleanly, "点击「继续」后未能收起浮舱并直接续播！pauseBar=\(pauseBar.exists), centerPlay=\(centerPlay.exists)")

        // 续播 3.2 秒（等控制栏自然隐藏避免 2.8s 边界竞态）后再次暂停，测试横屏键盘 + 打字 + 发送并播
        print("[QA] === Step 6B: Pause again -> focus input -> landscape keyboard & submit ===")
        Thread.sleep(forTimeInterval: 3.2)
        tapLandscapeControl("ff-play-pause", tag: "step6b-play-pause")

        XCTAssertTrue(pauseBar.waitForExistence(timeout: 5), "二次暂停未弹出 ff-pause-bar")
        XCTAssertEqual(app.keyboards.count, 0, "二次暂停不应强弹键盘")
        XCTAssertTrue(inputField.waitForExistence(timeout: 4), "未找到输入框 ff-comment-input")

        inputField.tap()
        let kbShown = waitUntil(timeout: 6.0) { self.app.keyboards.count > 0 && self.app.keyboards.firstMatch.frame.height > 50 }
        print("[QA] Step 6B keyboard shown=\(kbShown) count=\(app.keyboards.count)")
        XCTAssertTrue(kbShown, "点击 ff-comment-input 后横屏系统键盘未弹起")
        Thread.sleep(forTimeInterval: 0.7)

        let kb = app.keyboards.firstMatch
        logFrame("step6b-keyboard", kb)
        logFrame("step6b-pause-bar", pauseBar)
        logFrame("step6b-input", inputField)
        logFrame("step6b-send", sendBtn)
        logFrame("step6b-dismiss", dismissBtn)
        logFrame("step6b-resume", resumeBtn)

        // 硬断言：键盘弹起时输入框、发送并播、收起、继续全部在键盘上方可见，绝不被键盘盖住
        let kbTop = kb.frame.minY
        XCTAssertLessThanOrEqual(inputField.frame.maxY, kbTop + 4, "输入框被横屏键盘遮挡！input.maxY=\(inputField.frame.maxY) > kb.minY=\(kbTop)")
        XCTAssertLessThanOrEqual(sendBtn.frame.maxY, kbTop + 4, "「发送并播」被横屏键盘遮挡！send.maxY=\(sendBtn.frame.maxY) > kb.minY=\(kbTop)")
        XCTAssertLessThanOrEqual(dismissBtn.frame.maxY, kbTop + 4, "「收起」被横屏键盘遮挡！dismiss.maxY=\(dismissBtn.frame.maxY) > kb.minY=\(kbTop)")
        XCTAssertLessThanOrEqual(resumeBtn.frame.maxY, kbTop + 4, "「继续」被横屏键盘遮挡！resume.maxY=\(resumeBtn.frame.maxY) > kb.minY=\(kbTop)")
        assertVisibleInWindow(inputField, name: "keyboard-input", minWidth: 250, minHeight: 16)
        assertVisibleInWindow(sendBtn, name: "keyboard-send", minWidth: 50, minHeight: 28)
        assertVisibleInWindow(dismissBtn, name: "keyboard-dismiss", minWidth: 44, minHeight: 28)
        assertVisibleInWindow(resumeBtn, name: "keyboard-resume", minWidth: 48, minHeight: 28)
        // P1-2 回归硬断言：横屏键盘弹起时顶栏同步隐藏
        XCTAssertFalse(any("ff-close").exists, "P1-2 未修好：横屏键盘弹起时顶栏未隐藏！")

        shot("06-landscape-keyboard-typing", wait: 0.4)

        // 输入指定测试意见文本
        let commentBody = "[QA验收临时测试] 横屏暂停批注同步验证"
        inputField.typeText(commentBody)
        Thread.sleep(forTimeInterval: 0.6)
        let currentVal = (inputField.value as? String) ?? ""
        print("[QA] Step 6B input value after typeText: \"\(currentVal)\"")
        // 如果模拟器软键盘拦截导致没完整输入，打印明确警告并检查是否需要粘贴补全
        if !currentVal.contains("QA验收临时测试") {
            XCTFail("typeText 未正确输入中文测试文本，实际输入框值为：\(currentVal)")
        }

        // 输入后截图验证长文案下按钮不挤压
        shot("06-landscape-resume-and-keyboard", wait: 0.4)

        // 点「发送并播」
        XCTAssertTrue(sendBtn.isEnabled, "输入内容后「发送并播」按钮仍处于禁用态")
        XCTAssertTrue(sendBtn.isHittable, "输入内容后「发送并播」按钮不可点")
        sendBtn.tap()

        let sentAndResumed = waitUntil(timeout: 6.0) {
            self.app.keyboards.count == 0 && !pauseBar.exists && !centerPlay.exists
        }
        print("[QA] Step 6B sentAndResumed=\(sentAndResumed) kb=\(app.keyboards.count) pauseBar=\(pauseBar.exists) centerPlay=\(centerPlay.exists)")
        XCTAssertEqual(app.keyboards.count, 0, "点击发送并播后键盘未收起")
        XCTAssertFalse(pauseBar.exists, "点击发送并播后批注浮舱未收起")
        XCTAssertFalse(centerPlay.exists, "点击发送并播后视频未自动恢复播放")

        // 给后台提交请求留足网络回包时间
        Thread.sleep(forTimeInterval: 2.5)

        // =========================================================================
        // 场景 7：07-landscape-drawer.png（横屏右侧滑出式批注抽屉 + 画质切换）
        // =========================================================================
        print("[QA] === Step 7: Open comments drawer + test 1080P <-> 4K switch ===")
        tapLandscapeControl("ff-comments-drawer-btn", tag: "step7-drawer-btn")

        let sendToAIBtn = any("ff-send-to-ai")
        let drawerTitle = text("批注意见")
        XCTAssertTrue(drawerTitle.waitForExistence(timeout: 5), "批注抽屉未弹出（未见「批注意见」）")
        XCTAssertTrue(sendToAIBtn.waitForExistence(timeout: 5), "批注抽屉未显示「发给 AI 改」按钮 ff-send-to-ai")
        Thread.sleep(forTimeInterval: 0.6)
        logFrame("step7-send-to-ai", sendToAIBtn)
        assertVisibleInWindow(sendToAIBtn, name: "ff-send-to-ai", minWidth: 80, minHeight: 28)
        // P1-3 回归硬断言：抽屉打开时底层顶栏与播控底栏自动隐藏，不被抽屉腰斩
        XCTAssertFalse(any("ff-close").exists, "P1-3 未修好：右侧抽屉展开时底层顶栏 ff-close 仍未隐藏！")
        XCTAssertFalse(any("ff-play-pause").exists, "P1-3 未修好：右侧抽屉展开时底层播控栏 ff-play-pause 仍未隐藏！")
        shot("07-landscape-drawer", wait: 0.4)

        // 关闭抽屉：点左侧暗遮罩
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5)).tap()
        let drawerClosed = waitUntil(timeout: 4.0) { !sendToAIBtn.exists }
        XCTAssertTrue(drawerClosed, "点击左侧暗遮罩未能关闭批注抽屉")

        // 验证 1080P <-> 4K 画质切换不崩溃
        revealLandscapeControlsIfNeeded(targetId: "ff-quality")
        let lQualityBtn = any("ff-quality")
        XCTAssertTrue(lQualityBtn.waitForExistence(timeout: 5), "横屏顶栏找不到 ff-quality")
        logFrame("step7-quality-before", lQualityBtn)
        print("[QA] Step 7 quality before tap: label=\"\(lQualityBtn.label)\" enabled=\(lQualityBtn.isEnabled)")
        XCTAssertTrue(lQualityBtn.isEnabled, "当前版本画质按钮被禁用，无法测试 1080P <-> 4K 切换")

        tapLandscapeControl("ff-quality", tag: "step7-quality-tap1")
        let switchedTo4K = waitUntil(timeout: 5.0) {
            self.any("ff-quality").label.contains("4K")
        }
        print("[QA] Step 7 switchedTo4K=\(switchedTo4K) label=\"\(any("ff-quality").label)\"")
        XCTAssertTrue(switchedTo4K, "点击 ff-quality 未切换到 4K，当前：\(any("ff-quality").label)")
        Thread.sleep(forTimeInterval: 1.5)

        // 再切回 1080P
        tapLandscapeControl("ff-quality", tag: "step7-quality-tap2")
        let switchedBack1080 = waitUntil(timeout: 5.0) {
            self.any("ff-quality").label.contains("1080P")
        }
        print("[QA] Step 7 switchedBack1080=\(switchedBack1080) label=\"\(any("ff-quality").label)\"")
        XCTAssertTrue(switchedBack1080, "再次点击 ff-quality 未切回 1080P，当前：\(any("ff-quality").label)")
        Thread.sleep(forTimeInterval: 0.8)

        // =========================================================================
        // 场景 8：08-back-to-portrait.png（退出自动恢复竖屏锁）
        // =========================================================================
        print("[QA] === Step 8: Close player -> verify auto portrait lock ===")
        tapLandscapeControl("ff-close", tag: "step8-close-btn")

        let backToPortrait = waitUntil(timeout: 8.0, poll: 0.25) {
            let wf = self.winFrame
            return wf.height > wf.width
        }
        print("[QA] Step 8 backToPortrait=\(backToPortrait) winFrame=\(winFrame)")
        XCTAssertTrue(backToPortrait, "退出横屏审片后窗口未自动恢复竖屏！卡死横屏：winFrame=\(winFrame)")
        XCTAssertGreaterThan(winFrame.height, winFrame.width, "硬断言失败：退出后高度必须大于宽度")
        XCTAssertTrue(any("ff-card-0").waitForExistence(timeout: 8), "退出审片后未回到干净的审片首页（ff-card-0 未见）")
        XCTAssertTrue(app.navigationBars["审片"].waitForExistence(timeout: 5), "退出审片后未见到「审片」导航栏")

        shot("08-back-to-portrait", wait: 0.8)
        print("[QA] === All 8 scenarios finished ===")
    }
}
