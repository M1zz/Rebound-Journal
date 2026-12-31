import XCTest

/// 설정이 남는지, 주요 버튼이 반응하고 돌아올 길이 있는지. (한국어 고정)
final class QASettingsTests: QACase {
    override func setUp() {
        super.setUp()
        launch(); passOnboarding()
    }

    /// 구매 화면의 사는 버튼. 체험을 받을 수 있으면 '7일 무료로 시작하기' 로 나온다.
    var buyButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == '구매하기' OR label ENDSWITH '무료로 시작하기'")).firstMatch
    }

    func button(startsWith s: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch
    }

    /// 친구를 바꾸면 홈의 친구가 바뀌고, 껐다 켜도 그대로다.
    func testFriendChoicePersists() {
        openMenu(.settings)
        let hamster = button(startsWith: "햄스터")
        XCTAssertTrue(hamster.waitForExistence(timeout: 5), "설정에 햄스터가 없음"); hamster.tap(); settle(1)
        closeSettings()
        XCTAssertTrue(waitHome(8), "설정을 닫을 수 없음")
        XCTAssertTrue(app.buttons["햄스터"].waitForExistence(timeout: 5), "친구를 햄스터로 바꿨는데 홈의 친구가 그대로")
        relaunch()
        XCTAssertTrue(app.buttons["햄스터"].waitForExistence(timeout: 5), "껐다 켜니 친구가 되돌아감")
        // 되돌려 놓기
        openMenu(.settings)
        button(startsWith: "토끼").tap(); settle(1)
        closeSettings()
        XCTAssertTrue(app.buttons["토끼"].waitForExistence(timeout: 5))
    }

    /// 친구 아홉이 모두 고를 수 있게 있다.
    func testNineFriendsAreOffered() {
        openMenu(.settings)
        for name in ["토끼", "햄스터", "고양이", "곰", "하프물범", "라쿤", "카피바라", "키위새", "원숭이"] {
            XCTAssertTrue(button(startsWith: "\(name), ").waitForExistence(timeout: 3), "친구 '\(name)' 가 설정에 없음")
        }
        closeSettings()
    }

    /// 말투를 반말로 바꾸면 껐다 켜도 반말이다.
    func testToneChoicePersists() {
        openMenu(.settings)
        let casual = app.buttons["반말"]
        scrollTo(casual)
        XCTAssertTrue(casual.waitForExistence(timeout: 5), "설정에 말투가 없음")
        casual.tap(); settle(1)
        XCTAssertTrue(casual.isSelected, "반말을 눌렀는데 골라지지 않음")
        closeSettings()
        relaunch()
        openMenu(.settings); scrollTo(app.buttons["반말"])
        XCTAssertTrue(app.buttons["반말"].waitForExistence(timeout: 5))
        let kept = app.buttons["반말"].isSelected
        shot("tone-after-relaunch")
        app.buttons["존댓말"].tap(); settle(1)       // 되돌려 놓기
        closeSettings()
        XCTAssertTrue(kept, "껐다 켜니 말투가 존댓말로 되돌아감")
    }

    /// 소리 스위치를 끄면 껐다 켜도 꺼져 있다.
    func testSoundSwitchPersists() {
        openMenu(.settings)
        let sw = app.switches["말할 때 소리"].firstMatch
        scrollTo(sw)
        XCTAssertTrue(sw.waitForExistence(timeout: 5), "설정에 '말할 때 소리' 가 없음")
        let before = sw.value as? String
        sw.switches.firstMatch.exists ? sw.switches.firstMatch.tap() : sw.tap()
        settle(1)
        let after = app.switches["말할 때 소리"].firstMatch.value as? String
        XCTAssertNotEqual(before, after, "스위치를 눌렀는데 바뀌지 않음")
        closeSettings()
        relaunch()
        openMenu(.settings)
        let sw2 = app.switches["말할 때 소리"].firstMatch
        scrollTo(sw2)
        XCTAssertTrue(sw2.waitForExistence(timeout: 5))
        let kept = sw2.value as? String
        if kept != before { sw2.switches.firstMatch.exists ? sw2.switches.firstMatch.tap() : sw2.tap() }   // 되돌려 놓기
        closeSettings()
        XCTAssertEqual(kept, after, "껐다 켜니 소리 설정이 되돌아감")
    }

    /// 프로 전용(친구 색 · 기록 내보내기)은 무료에서 구매 화면으로 이어지고, 닫으면 돌아온다.
    func testProOnlyItemsLeadToPaywall() {
        openMenu(.settings)
        for (name, el) in [("친구 색(구름)", button(startsWith: "토끼, 구름")), ("기록 내보내기", button(startsWith: "기록 내보내기"))] {
            scrollTo(el)
            XCTAssertTrue(el.waitForExistence(timeout: 5), "설정에 \(name) 가 없음")
            el.tap(); settle(3)
            let opened = buyButton.waitForExistence(timeout: 6)
            if !opened { evidence("pro-gate-\(name)") }
            XCTAssertTrue(opened, "무료에서 \(name) 를 눌렀는데 구매 화면이 열리지 않음")
            let close = paywallClose
            XCTAssertNotNil(close, "구매 화면에 닫기가 없음")
            close?.tap(); settle(1.5)
            XCTAssertFalse(buyButton.exists, "구매 화면이 닫히지 않음")
        }
        closeSettings()
    }

    /// 지나온 길의 '한 달 돌아보기'(프로)도 무료에서 구매 화면으로 이어진다.
    func testMonthlyLookbackIsProGated() {
        if homeIsEmpty { XCTAssertTrue(createGoal(direction: "달", step: "돌아보기")) }   // 주간 줄은 목표가 있어야 나온다
        let strip = app.buttons.matching(NSPredicate(format: "label CONTAINS '이번 주'")).firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 5)); strip.tap(); settle(2)
        let month = button(startsWith: "한 달 돌아보기")
        XCTAssertTrue(month.waitForExistence(timeout: 5), "지나온 길에 한 달 돌아보기가 없음")
        month.tap(); settle(3)
        let opened = buyButton.waitForExistence(timeout: 6)
        if !opened { evidence("month-gate") }
        XCTAssertTrue(opened, "무료에서 한 달 돌아보기를 눌렀는데 구매 화면이 열리지 않음")
        app.buttons["xmark.circle.fill"].tap(); settle(1)
        // 지난 주로 넘기기
        let prev = app.buttons["chevron.backward"]
        XCTAssertTrue(prev.waitForExistence(timeout: 3)); prev.tap(); settle(1)
        XCTAssertFalse(textExists("이번 주", timeout: 1) && !app.buttons["chevron.forward"].isEnabled, "이전 주를 눌렀는데 주가 바뀌지 않음")
        shot("path-prev-week")
        closeSheet()
    }

    /// 설정의 하위 화면이 열리고 돌아올 수 있다.
    func testSettingsSubscreensOpenAndReturn() {
        let screens: [(String, String)] = [("Siri와 단축어", "오늘 한 걸음 남기기"), ("백업 및 복원", "지금 백업"), ("앞으로 만들 기능", "만들고 있어요")]
        for (name, proof) in screens {
            openMenu(.settings)
            let b = app.buttons[name]
            scrollTo(b)
            XCTAssertTrue(b.waitForExistence(timeout: 5), "설정에 '\(name)' 가 없음")
            b.tap(); settle(2)
            let ok = anyExists(proof, timeout: 5)
            if !ok { evidence("sub-\(name)") }
            XCTAssertTrue(ok, "'\(name)' 를 눌렀는데 화면이 열리지 않음")
            let back = app.buttons["BackButton"]
            XCTAssertTrue(back.exists, "'\(name)' 화면에 돌아갈 버튼이 없음")
            back.tap(); settle(1)
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 4), "'\(name)' 에서 설정으로 돌아오지 못함")
            closeSettings()
            XCTAssertTrue(waitHome(8), "설정을 닫을 수 없음")
        }
        // 개발자 응원하기: 가격이 보이고 돌아올 수 있다(결제는 누르지 않는다)
        openMenu(.settings)
        button(startsWith: "개발자 응원하기").tap(); settle(3)
        XCTAssertTrue(app.buttons["응원하기"].waitForExistence(timeout: 6), "응원 화면이 열리지 않음")
        XCTAssertTrue(anyExists("$", timeout: 3) || anyExists("₩", timeout: 1), "응원 화면에 가격이 없음")
        app.buttons["BackButton"].tap(); settle(1)
        closeSettings()
    }

    /// 앱 비밀번호: 정하면 다시 켤 때 잠겨 있고, 맞는 번호로 열린다. 끝에 잠금을 푼다.
    func testPasscodeLocksApp() {
        openMenu(.settings)
        let set = app.buttons["비밀번호 설정"]
        scrollTo(set)
        XCTAssertTrue(set.waitForExistence(timeout: 5), "설정에 비밀번호 설정이 없음")
        set.tap(); settle(2)
        evidence("passcode-open")
        // 숫자판이 뜨는지
        let one = app.buttons["1"]
        XCTAssertTrue(one.waitForExistence(timeout: 5), "비밀번호 설정을 눌렀는데 번호 넣는 화면이 뜨지 않음")
        func enter(_ code: String) { for c in code { app.buttons[String(c)].tap(); settle(0.25) }; settle(1.2) }
        enter("1470"); enter("1470")     // 정하기 + 한 번 더
        evidence("passcode-set")
        closeSettings()
        relaunch()
        let locked = textExists("비밀번호 입력") && !isHome
        evidence("passcode-locked")
        XCTAssertTrue(locked, "비밀번호를 정했는데 다시 켜도 잠겨 있지 않음")
        enter("9999")
        XCTAssertFalse(isHome, "틀린 비밀번호로 앱이 열림")
        enter("1470")
        XCTAssertTrue(waitHome(8), "맞는 비밀번호를 넣었는데 열리지 않음")
        // 비밀번호를 지우면 다시 켜도 잠기지 않는다
        dismissTips(); openMenu(.settings)
        let off = app.buttons["비밀번호 삭제"]
        XCTAssertTrue(scrollTo(off), "비밀번호를 정했는데 지우는 버튼이 없음")
        off.tap(); settle(1.5)
        evidence("passcode-delete")
        if app.buttons["1"].exists { enter("1470") }
        else if app.sheets.buttons.firstMatch.exists { app.sheets.buttons.firstMatch.tap() }
        else if app.alerts.buttons.count > 0 { app.alerts.buttons.element(boundBy: app.alerts.buttons.count - 1).tap() }
        settle(1); closeSettings()
        app.terminate(); launch()
        XCTAssertTrue(waitHome(10), "비밀번호를 지웠는데 다시 켜니 홈이 나오지 않음")
        XCTAssertFalse(app.buttons["1"].exists, "비밀번호를 지웠는데 아직 잠겨 있음")
    }

    /// 매일 알림을 켜면 시간을 고를 수 있고, 껐다 켜도 켜져 있다. (알림이 실제로 오는지는 사람이 본다)
    func testDailyReminderSwitchPersists() {
        openMenu(.settings)
        let sw = app.switches["알림 켜기"].firstMatch
        scrollTo(sw)
        XCTAssertTrue(sw.waitForExistence(timeout: 5), "설정에 알림 켜기가 없음")
        if (sw.value as? String) == "0" { sw.switches.firstMatch.exists ? sw.switches.firstMatch.tap() : sw.tap() }
        settle(1.5); dismissSystemAlerts(); settle(1.5)
        let on = app.switches["알림 켜기"].firstMatch.value as? String
        evidence("reminder-on")
        XCTAssertEqual(on, "1", "알림을 켰는데(권한 허용) 스위치가 켜지지 않음")
        closeSettings()
        relaunch()
        openMenu(.settings)
        let sw2 = app.switches["알림 켜기"].firstMatch
        scrollTo(sw2)
        XCTAssertTrue(sw2.waitForExistence(timeout: 5))
        let kept = sw2.value as? String
        if kept == "1" { sw2.switches.firstMatch.exists ? sw2.switches.firstMatch.tap() : sw2.tap(); settle(1) }   // 되돌려 놓기
        closeSettings()
        XCTAssertEqual(kept, "1", "껐다 켜니 알림 설정이 꺼짐")
    }

    /// 친구를 콕 찌르고 꾹 눌러도 앱이 멀쩡하다. (쫀득한 움직임은 사람이 본다)
    func testPokingFriendKeepsAppAlive() {
        let friend = app.buttons["토끼"]
        XCTAssertTrue(friend.waitForExistence(timeout: 5), "홈에 친구가 없음")
        friend.tap(); settle(0.5); friend.press(forDuration: 1.0); settle(0.5)
        friend.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.25)))
        settle(1)
        XCTAssertEqual(app.state, .runningForeground, "친구를 만졌더니 앱이 꺼짐")
        XCTAssertTrue(isHome)
    }

    /// 말로 답하기: 마이크 버튼을 누르면 듣는 상태가 된다. (실제 말 알아듣기는 사람이 본다)
    func testVoiceAnswerButtonResponds() {
        if !homeIsEmpty { putDownAllGoals() }
        let stamp = String(Int(Date().timeIntervalSince1970) % 1_000_000)
        XCTAssertTrue(createGoal(direction: "말\(stamp)", step: "말하기\(stamp)"))
        startTalk(goal: "말하기\(stamp)")
        XCTAssertTrue(waitForTurn()); replyOptions().first?.tap()      // 못 했어요 → 적는 칸
        let mic = app.buttons["mic.fill"]
        XCTAssertTrue(mic.waitForExistence(timeout: 20), "글로 답하는 칸에 말로 답하기 버튼이 없음")
        let before = app.debugDescription.count
        mic.tap(); settle(2); dismissSystemAlerts(); settle(2); dismissSystemAlerts(); settle(2)
        evidence("voice-listening")
        XCTAssertEqual(app.state, .runningForeground, "말로 답하기를 눌렀더니 앱이 꺼짐")
        let changed = !app.buttons["mic.fill"].exists || app.debugDescription.count != before
        XCTAssertTrue(changed, "말로 답하기를 눌렀는데 아무 반응이 없음")
        app.terminate()
    }
}
