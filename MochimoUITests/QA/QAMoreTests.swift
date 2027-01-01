import XCTest

/// 첫 안내 · 삶의 목표 · 목표 이름 고치기 · 반말 · 이번 달 기록한 날 · 설정의 나머지 버튼. (한국어 고정)
final class QAMoreTests: QACase {
    var stamp = ""
    override func setUp() {
        super.setUp()
        stamp = String(Int(Date().timeIntervalSince1970) % 1_000_000)
    }

    /// 새로 깐 앱: 첫 안내 세 장을 끝까지 넘기면 홈이 나오고, 다시 켜면 안내가 또 나오지 않는다.
    func testFirstGuideLeadsToHomeOnce() throws {
        launch()
        guard app.buttons["건너뛰기"].waitForExistence(timeout: 10) else { throw XCTSkip("새로 깐 앱이 아니라 첫 안내가 나오지 않음") }
        for page in 1...3 {
            XCTAssertTrue(anyExists("\(page) / 3", timeout: 4), "첫 안내 \(page)번째 장이 나오지 않음")
            guard let next = buttonsOnScreen({ $0.frame.minY > 700 && $0.frame.width > 300 }).last else { return XCTFail("\(page)번째 장에 넘기는 버튼이 없음") }
            print("QAINFO guide \(page) -> \(next.label)")
            next.tap(); settle(1.5)
        }
        dismissSystemAlerts()
        // 마지막 버튼은 '목표 하나 적어두기' 라 바로 목표 적기로 이어진다. 닫으면 홈이다
        XCTAssertTrue(waitForTurn(timeout: 10), "첫 안내를 끝냈는데 아무 화면도 이어지지 않음")
        evidence("guide-end")
        let field = replyField()
        XCTAssertNotNil(field, "'목표 하나 적어두기' 를 눌렀는데 목표 적는 칸이 안 나옴")
        for text in ["숨\(stamp)", "첫걸음\(stamp)"] {
            waitForTurn()
            guard let f = replyField() else { return XCTFail("목표 적는 칸이 안 나옴") }
            f.tap(); f.typeText(text); settle(0.8)
            guard let next = replyOptions().first else { return XCTFail("목표 적기에 다음 버튼이 없음") }
            next.tap(); settle(3)
        }
        XCTAssertTrue(waitHome(10), "첫 목표를 적었는데 홈이 나오지 않음")
        app.terminate(); launch()
        XCTAssertTrue(waitHome(10), "다시 켰는데 홈이 나오지 않음")
        XCTAssertFalse(app.buttons["건너뛰기"].exists, "다시 켰는데 첫 안내가 또 나옴")
        XCTAssertTrue(anyExists("첫걸음\(stamp)", timeout: 10), "안내를 따라 적은 첫 목표를 홈이 모름")
    }

    /// 목표 이름을 고치면 내 목표에 새 이름으로 보이고, 껐다 켜도 남는다.
    func testRenameGoalPersists() {
        freshStart()
        let goal = "달리기\(stamp)", added = "고친이름"
        XCTAssertTrue(createGoal(direction: "힘\(stamp)", step: goal))
        openMenu(.goals)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", goal)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.press(forDuration: 1.3); settle(1)
        let edit = app.buttons.matching(NSPredicate(format: "label CONTAINS '고치' OR identifier == 'pencil'")).firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 4), "목표를 길게 눌렀는데 이름을 고치는 항목이 없음"); edit.tap(); settle(1.5)
        evidence("rename-form")
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "(elementType == 49 OR elementType == 52) AND value CONTAINS %@", goal)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "고치는 칸에 지금 이름이 들어 있지 않음")
        field.tap(); field.typeText(added); settle(0.5)
        let save = app.alerts.buttons.count > 0 ? app.alerts.buttons.matching(NSPredicate(format: "NOT label CONTAINS '취소'")).firstMatch
            : app.buttons.matching(NSPredicate(format: "label CONTAINS '고칠' OR label IN {'저장', '완료', '확인'}")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 4), "이름 고치기에 저장하는 버튼이 없음"); save.tap(); settle(1.5)
        let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", goal, added)).firstMatch
        if !renamed.exists { evidence("rename-after") }
        XCTAssertTrue(renamed.waitForExistence(timeout: 4), "이름을 고쳤는데 내 목표에 그대로임")
        relaunch(); openMenu(.goals)
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), "껐다 켜니 고친 이름이 사라짐")
    }

    /// 삶의 목표를 적으면 내 삶의 목표에 보이고, '가로막는 것' 을 더한 것까지 껐다 켜도 남는다.
    func testLifeGoalAndObstaclePersist() { lifeGoalAndObstacle(leaveCalmly: false) }

    /// 같은 일을 하되 화면을 닫고 10초 기다렸다가 홈 화면으로 나간 뒤 끈다. 저장이 늦는 것인지 안 되는 것인지 가른다.
    func testObstaclePersistsAfterLeavingCalmly() { lifeGoalAndObstacle(leaveCalmly: true) }

    func lifeGoalAndObstacle(leaveCalmly: Bool) {
        freshStart()
        let life = "세계여행\(stamp)", block = "돈이모자람\(stamp)"
        openMenu(.goals)
        app.buttons["목표 추가"].tap(); settle(1)
        XCTAssertTrue(app.buttons["sparkles"].waitForExistence(timeout: 4), "목표 추가에 '삶의 목표 적기' 가 없음")
        app.buttons["sparkles"].tap(); settle(2)
        evidence("life-form")
        guard let f = replyField() else { return XCTFail("삶의 목표 적는 칸이 안 나옴") }
        f.tap(); f.typeText(life); settle(0.8)
        evidence("life-typed")
        guard let ok = replyOptions().first ?? buttonsOnScreen({ $0.label.contains("적") && $0.frame.width > 200 }).first else { return XCTFail("삶의 목표를 적고 마치는 버튼이 없음") }
        ok.tap(); settle(3)
        evidence("life-after")
        app.terminate(); launch(); XCTAssertTrue(waitHome()); settle(3); dismissTips()
        openMenu(.goals)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", life)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "적은 삶의 목표가 내 삶의 목표에 없음")
        row.tap(); settle(2)
        let plus = app.buttons["plus.circle.fill"]
        XCTAssertTrue(scrollTo(plus), "삶의 목표에 '가로막는 것' 을 더하는 버튼이 없음")
        let y = plus.frame.midY
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: y)).tap(); settle(0.8)
        app.typeText(block); settle(0.5)
        plus.tap(); settle(1.5)
        XCTAssertTrue(anyExists(block), "'가로막는 것' 을 더했는데 보이지 않음")
        evidence("life-obstacle")
        if leaveCalmly { closeSheet(); closeSheet(); settle(10); XCUIDevice.shared.press(.home); settle(3) }
        app.terminate(); launch(); XCTAssertTrue(waitHome()); settle(3); dismissTips()
        openMenu(.goals)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", life)).firstMatch.tap(); settle(2)
        settle(1); evidence("life-relaunched")
        XCTAssertTrue(anyExists(block), "껐다 켜니 더한 '가로막는 것' 이 사라짐")
    }

    /// 반말로 바꾸면 홈과 얘기에서 모찌가 반말로 말한다.
    func testCasualToneIsUsedInTalk() {
        freshStart()
        openMenu(.settings)
        let casual = app.buttons["반말"]
        XCTAssertTrue(scrollTo(casual)); casual.tap(); settle(1); closeSettings()
        app.terminate(); launch(); XCTAssertTrue(waitHome()); waitForTurn(); settle(3); dismissTips()
        var polite: [String] = []
        func look(_ step: String) {
            let texts = (app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex).filter { $0.exists }.map { $0.label }
            print("QAINFO tone \(step): \(texts)")
            // 말끝만 센다: 문장 부호 · 쉼표 · 줄바꿈 · 글 끝 앞의 '요'. '필요 없어' 의 '요' 는 말끝이 아니다
            for t in texts where t.range(of: #"((?<!필)요|니다|죠)('|’|”)?([.?!~,…]|\n|$)"#, options: .regularExpression) != nil { polite.append("[\(step)] \(t)") }
        }
        // 모찌가 건네는 말과 첫 답은 목표마다 달라지므로, 목표를 바꿔 가며 네 번 모은다
        for i in 1...4 {
            if i > 1 { putDownAllGoals(); relaunch() }
            XCTAssertTrue(createGoal(direction: "말투\(i)\(stamp)", step: i == 4 ? "반말로\(stamp)" : "연습\(i)\(stamp)"))
            waitForTurn(); settle(1.5); look("home-\(i)"); shot("casual-home-\(i)")
        }
        startTalk(goal: "반말로\(stamp)")
        var n = 0
        walkConversation(maxSteps: 12, pick: 0, text: { _ in "그냥 그랬어" }, stopWhen: {
            if self.isHome { return true }
            self.waitForTurn(); self.settle(0.8); n += 1; look("talk-\(n)"); return false
        })
        XCTAssertTrue(waitHome(), "반말로 한 얘기가 끝나지 않음")
        shot("casual-home")
        let uniq = Array(Set(polite)).sorted()
        XCTAssertTrue(uniq.isEmpty, "반말로 바꿨는데 존댓말이 섞임 \(uniq.count)곳: \(uniq.prefix(8))")
    }

    /// 지나온 길의 한 달 돌아보기 칸이 이번 달 기록한 날을 센다(2026.53.1 릴리즈 노트).
    func testMonthCountAppearsOnPath() {
        freshStart()
        let goal = "세기\(stamp)"
        XCTAssertTrue(createGoal(direction: "달\(stamp)", step: goal))
        reflect(goal: goal, fact: "센다\(stamp)")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '이번 주'")).firstMatch.tap(); settle(2)
        let month = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '한 달 돌아보기'")).firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        print("QAINFO month=\(month.label)"); shot("month-count")
        XCTAssertTrue(month.label.contains("1일"), "오늘 기록을 남겼는데 이번 달 기록한 날(1일)이 안 보임: \(month.label)")
    }

    /// 얘기 끝(마무리)에서 사진 칸을 누르면 사진을 고르고, 껐다 켜도 남긴 것들에 그 사진이 있다.
    func testPhotoButtonOpensPicker() {
        freshStart()
        XCTAssertTrue(createGoal(direction: "사진\(stamp)", step: "찍기\(stamp)"))
        startTalk(goal: "찍기\(stamp)")
        let photo = app.buttons["사진 붙이기"]
        walkConversation(maxSteps: 12, text: { _ in "사진붙임\(self.stamp)" }, stopWhen: { self.waitForTurn(); self.settle(1); return photo.exists || self.isHome })
        evidence("photo-step")
        XCTAssertTrue(photo.exists, "얘기 끝에 사진을 붙이는 버튼이 없음")
        photo.tap(); settle(4)
        evidence("photo-tapped")
        XCTAssertEqual(app.state, .runningForeground, "사진을 눌렀더니 앱이 꺼짐")
        // 사진 보관함(시스템 화면)의 첫 사진을 고른다
        let pic = app.images.matching(NSPredicate(format: "identifier BEGINSWITH 'PXGGridLayout'")).firstMatch
        XCTAssertTrue(pic.waitForExistence(timeout: 10), "사진 붙이기를 눌렀는데 사진 고르는 화면이 뜨지 않음")
        pic.tap(); settle(3)
        for n in ["추가", "완료"] where app.navigationBars.buttons[n].exists { app.navigationBars.buttons[n].tap(); settle(2) }
        evidence("photo-picked")
        XCTAssertTrue(app.buttons["사진 빼기"].waitForExistence(timeout: 5), "사진을 골랐는데 얘기에 붙지 않음")
        replyOptions().last?.tap()
        XCTAssertTrue(waitHome(), "사진을 붙인 얘기를 마칠 수 없음")
        relaunch(); openMenu(.entries)
        XCTAssertTrue(textExists("사진붙임\(stamp)"), "사진을 붙인 얘기가 남긴 것들에 없음")
        evidence("photo-relaunched")
        let kept = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '사진' AND NOT label BEGINSWITH '사진붙임'")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 5), "껐다 켜니 붙인 사진이 사라짐")
    }

    /// 설정의 나머지 버튼: 선물하기 · 내 데이터는 어디에 · 함께 쓰는 앱 · 피드백 보내기가 열리고 돌아온다.
    func testRemainingSettingsScreensOpenAndReturn() {
        freshStart()
        for (name, proof) in [("선물하기", "이렇게 전해져요"), ("내 데이터는 어디에", "내 iCloud에만"), ("함께 쓰는 앱", "다른 앱"), ("피드백 보내기", "문의 유형")] {
            openMenu(.settings)
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(scrollTo(b), "설정에 '\(name)' 가 없음"); b.tap(); settle(1.5)
            XCTAssertTrue(anyExists(proof, timeout: 6), "'\(name)' 를 눌렀는데 화면이 열리지 않음")
            app.buttons["BackButton"].tap(); settle(1)
            XCTAssertTrue(b.waitForExistence(timeout: 4), "'\(name)' 에서 설정으로 돌아오지 못함")
            closeSettings(); XCTAssertTrue(waitHome(8), "설정을 닫을 수 없음")
        }
    }

    /// 친구에게 소개하기는 공유 창을 열고, 모든 기록 지우기는 묻고 나서 그만두면 기록이 그대로다.
    func testShareAndEraseAllAskFirst() {
        freshStart()
        XCTAssertTrue(createGoal(direction: "지킴\(stamp)", step: "남김\(stamp)"))
        openMenu(.settings)
        let share = app.buttons["친구에게 소개하기"]
        XCTAssertTrue(scrollTo(share)); share.tap()
        XCTAssertTrue(app.cells["shareCell"].firstMatch.waitForExistence(timeout: 10) || app.cells["actionGroupCell"].firstMatch.exists, "친구에게 소개하기를 눌렀는데 공유 창이 안 뜸")
        app.terminate(); launch(); XCTAssertTrue(waitHome()); settle(2); dismissTips()
        openMenu(.settings)
        let erase = app.buttons["모든 기록 지우기"]
        XCTAssertTrue(scrollTo(erase)); erase.tap()
        XCTAssertTrue(anyExists("모든 기록을 지울까요?"), "모든 기록 지우기가 묻지 않음")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap(); settle(1)   // 바깥을 눌러 그만두기
        closeSettings(); openMenu(.goals)
        XCTAssertTrue(anyExists("남김\(stamp)"), "지우기를 그만뒀는데 목표가 사라짐")
    }
}
