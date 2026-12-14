import XCTest

/// 스토어가 약속한 핵심 기능을 첫 화면부터 결과가 보일 때까지 따라간다. (한국어 고정)
/// 시험마다 지금 해보는 목표를 모두 내려놓고 시작하고, 자기 이름표(stamp)가 붙은 자료만 본다.
final class QACoreTests: QACase {
    var stamp = ""
    var todayKo: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "M월 d일"
        return f.string(from: Date())
    }

    override func setUp() {
        super.setUp()
        stamp = String(Int(Date().timeIntervalSince1970) % 1_000_000)
        freshStart()
    }

    override func tearDown() {
        if app.state == .runningForeground, !isHome { app.terminate(); launch(); settle(4); dismissTips() }
        if app.state == .runningForeground { putDownAllGoals() }
        super.tearDown()
    }

    /// 남긴 것들에서 그 글이 든 기록의 메뉴(…) 버튼: 글 바로 위, 가장 가까운 것.
    func entryMenu(for fact: String) -> XCUIElement? {
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", fact)).firstMatch
        guard text.waitForExistence(timeout: 5) else { return nil }
        let y = text.frame.minY
        return app.buttons.containing(.image, identifier: "ellipsis").allElementsBoundByIndex
            .filter { $0.exists && $0.frame.minY < y && y - $0.frame.minY < 80 }
            .max { $0.frame.minY < $1.frame.minY }
    }

    /// 목표를 적으면 내 목표에 보이고, 껐다 켜도 남는다.
    func testGoalCreatedShowsInGoalsAndSurvivesRelaunch() {
        let goal = "걷기\(stamp)"
        XCTAssertTrue(createGoal(direction: "건강\(stamp)", step: goal), "빈 상태에서 목표를 적을 수 없음")
        openMenu(.goals)
        XCTAssertTrue(anyExists(goal), "적은 목표가 내 목표에 없음")
        if !anyExists("건강\(stamp)", timeout: 2) { evidence("goals-no-direction") }
        XCTAssertTrue(anyExists("건강\(stamp)"), "적은 '향하는 곳'이 내 목표에 없음")
        closeSheet()
        relaunch()
        openMenu(.goals)
        XCTAssertTrue(anyExists(goal), "껐다 켜니 목표가 사라짐")
        closeSheet()
    }

    /// 얘기를 끝내면 남긴 것들 · 지나온 길에 보이고, 오늘 칸이 채워지고, 껐다 켜도 남는다.
    func testReflectionSavedListedAndSurvivesRelaunch() {
        let goal = "읽기\(stamp)", fact = "피곤해서못읽음\(stamp)"
        XCTAssertTrue(createGoal(direction: "배움\(stamp)", step: goal))
        reflect(goal: goal, fact: fact, pick: 0)

        openMenu(.entries)
        XCTAssertTrue(textExists(fact), "방금 남긴 얘기가 남긴 것들에 없음")
        closeSheet()

        openMenu(.goals)
        let row = goalRows().first { $0.label.contains(goal) }
        XCTAssertNotNil(row, "내 목표에 그 목표 행이 없음")
        print("QAINFO row(fail-path)=\(row?.label ?? "-")")
        XCTAssertFalse(row?.label.contains("\(todayKo), 남긴 기록 없음") ?? true, "얘기를 남겼는데 오늘 칸이 비어 있음")
        closeSheet()

        relaunch()
        openMenu(.entries)
        XCTAssertTrue(textExists(fact), "껐다 켜니 남긴 얘기가 사라짐")
        closeSheet()
    }

    /// 해낸 날은 남기기만 한 날과 다르게 표시된다(스토어: 해낸 날은 쑥색, 남기기만 한 날은 콩고물색).
    func testMadeItDayIsMarkedDifferently() {
        let goal = "물마시기\(stamp)", fact = "아침에마심\(stamp)"
        XCTAssertTrue(createGoal(direction: "몸\(stamp)", step: goal))
        reflect(goal: goal, fact: fact, pick: 1)   // 두 번째 답 = 했다는 쪽
        openMenu(.goals)
        let row = goalRows().first { $0.label.contains(goal) }
        print("QAINFO row(made-path)=\(row?.label ?? "-")")
        XCTAssertNotNil(row)
        let l = row?.label ?? ""
        XCTAssertFalse(l.contains("\(todayKo), 남긴 기록 없음"), "했다고 남겼는데 오늘 칸이 비어 있음")
        XCTAssertFalse(l.contains("\(todayKo), 기록을 남긴 날"), "했다고 답했는데 오늘이 '남기기만 한 날'로 표시됨")
        shot("made-it-goals")
        closeSheet()
    }

    /// 친구가 지난번 얘기를 기억하고 먼저 꺼낸다.
    func testFriendRemembersLastTalk() {
        let goal = "산책\(stamp)", fact = "비가와서못나감\(stamp)"
        XCTAssertTrue(createGoal(direction: "쉼\(stamp)", step: goal))
        reflect(goal: goal, fact: fact, pick: 0)
        relaunch()
        startTalk(goal: goal)
        // 첫 답(못 했어요)을 고르면 지난 기록을 꺼낸다
        var seen = textExists(fact, timeout: 8)
        if !seen, waitForTurn(), let o = replyOptions().first { o.tap(); seen = textExists(fact, timeout: 15) }
        if !seen { evidence("remember-miss") }
        XCTAssertTrue(seen, "같은 목표로 다시 얘기했는데 지난번 얘기를 꺼내지 않음")
        app.terminate(); launch(); settle(4)
    }

    /// 남긴 얘기를 고치면 고친 글이 보이고, 껐다 켜도 남는다.
    func testEditEntryPersists() {
        let goal = "정리\(stamp)", fact = "미뤘음\(stamp)", added = "고침\(stamp)"
        XCTAssertTrue(createGoal(direction: "집\(stamp)", step: goal))
        reflect(goal: goal, fact: fact, pick: 0)
        openMenu(.entries)
        XCTAssertTrue(textExists(fact))
        // 맨 위(가장 새) 기록의 메뉴
        guard let more = entryMenu(for: fact) else { evidence("edit-nomenu"); return XCTFail("그 기록에 더 보기 메뉴가 없음") }
        more.tap()
        let edit = app.buttons["pencil"]
        XCTAssertTrue(edit.waitForExistence(timeout: 4), "고치기 메뉴가 없음"); edit.tap(); settle(1.5)
        let field = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", fact)).firstMatch.exists
            ? app.textViews.matching(NSPredicate(format: "value CONTAINS %@", fact)).firstMatch
            : app.textFields.matching(NSPredicate(format: "value CONTAINS %@", fact)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "고치기 화면에 남긴 글이 들어 있지 않음")
        field.tap(); field.typeText(added); settle(0.5)
        let save = app.buttons["이렇게 고칠게요"]
        if !save.isHittable, app.buttons["keyboard.chevron.compact.down"].exists { app.buttons["keyboard.chevron.compact.down"].tap(); settle(0.8) }
        if !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.waitForExistence(timeout: 4), "고치기 화면에 저장 버튼이 없음"); save.tap(); settle(2)
        if !textExists(added) { evidence("edit-miss") }
        XCTAssertTrue(textExists(added), "고친 글이 남긴 것들에 보이지 않음")
        closeSheet()
        relaunch()
        openMenu(.entries)
        XCTAssertTrue(textExists(added), "껐다 켜니 고친 글이 사라짐")
        closeSheet()
    }

    /// 남긴 얘기를 지우면 사라지고, 껐다 켜도 돌아오지 않는다.
    func testDeleteEntryPersists() {
        let goal = "청소\(stamp)", fact = "지울얘기\(stamp)"
        XCTAssertTrue(createGoal(direction: "집\(stamp)", step: goal))
        reflect(goal: goal, fact: fact, pick: 0)
        openMenu(.entries)
        XCTAssertTrue(textExists(fact))
        guard let more = entryMenu(for: fact) else { evidence("delete-nomenu"); return XCTFail("그 기록에 더 보기 메뉴가 없음") }
        more.tap()
        let del = app.buttons["trash"]
        XCTAssertTrue(del.waitForExistence(timeout: 4), "지우기 메뉴가 없음"); del.tap(); settle(1.2)
        // 확인 창이 있으면 확인
        if app.sheets.buttons.firstMatch.waitForExistence(timeout: 2) { shot("delete-confirm"); app.sheets.buttons.firstMatch.tap() }
        else if app.alerts.buttons.count > 0 { app.alerts.buttons.element(boundBy: app.alerts.buttons.count - 1).tap() }
        settle(2)
        XCTAssertFalse(textExists(fact, timeout: 2), "지웠는데 남긴 것들에 그대로 있음")
        shot("delete-1-after-delete")
        closeSheet()
        settle(5)        // 저장할 틈을 준다
        relaunch()
        openMenu(.entries)
        let back = textExists(fact, timeout: 3)
        if back { evidence("delete-2-back-after-relaunch") }
        XCTAssertFalse(back, "껐다 켜니 지운 얘기가 돌아옴")
        closeSheet()
    }

    /// 무료는 목표 세 개까지. 네 번째는 프로 안내가 나오고, 구매 화면이 가격과 함께 열리고 닫힌다.
    func testFreeLimitIsThreeGoals() {
        for i in 1...3 {
            XCTAssertTrue(createGoal(direction: "방향\(i)\(stamp)", step: "목표\(i)\(stamp)"), "무료인데 \(i)번째 목표를 적을 수 없음")
        }
        XCTAssertFalse(createGoal(direction: "방향4\(stamp)", step: "목표4\(stamp)"), "무료인데 네 번째 목표가 적힘(스토어: 세 개까지 무료)")
        shot("limit-ko")
        XCTAssertTrue(textExists("3개"), "한도 안내가 지금 목표 수(3개)를 말하지 않음")
        let opts = replyOptions()
        XCTAssertGreaterThanOrEqual(opts.count, 2, "한도 안내에 고를 답이 없음")
        opts[0].tap(); settle(4)   // 프로로 더 적을래요
        XCTAssertTrue(textExists("$", timeout: 10) || textExists("₩", timeout: 2), "구매 화면에 가격이 안 보임")
        shot("paywall-ko")
        let close = app.buttons["xmark.circle.fill"]
        XCTAssertTrue(close.waitForExistence(timeout: 3), "구매 화면에 닫기가 없음"); close.tap(); settle(1.5)
        app.terminate(); launch(); settle(4); dismissTips()
        openMenu(.goals)
        XCTAssertFalse(anyExists("목표4\(stamp)", timeout: 2), "막힌 네 번째 목표가 만들어져 있음")
        closeSheet()
    }

    /// 한도 안내가 알려 준 곳('지나온 길')에서 실제로 목표를 내려놓을 수 있다.
    func testLimitGuidancePointsToWorkingPlace() {
        for i in 1...3 { XCTAssertTrue(createGoal(direction: "길\(i)\(stamp)", step: "할일\(i)\(stamp)")) }
        XCTAssertFalse(createGoal(direction: "길4\(stamp)", step: "할일4\(stamp)"))
        XCTAssertTrue(textExists("지나온 길"), "한도 안내 문구가 바뀜 — 시험을 다시 볼 것")
        app.terminate(); launch(); settle(5); dismissTips()
        // 지나온 길 = 홈의 이번 주 찹쌀떡 줄을 누르면 열린다
        let strip = app.buttons.matching(NSPredicate(format: "label CONTAINS '이번 주'")).firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 5)); strip.tap(); settle(2)
        XCTAssertTrue(textExists("지나온 길"))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "할일1\(stamp)")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "지나온 길에 목표가 없음")
        // 보이는 버튼 · 밀기 · 길게 누르기 어느 쪽으로든 '내려놓기' 가 나오는가
        var found = anyExists("내려놓", timeout: 1)
        if !found { row.tap(); settle(1.5); app.swipeUp(); found = anyExists("내려놓", timeout: 1) }
        if !found { app.swipeDown(); settle(0.5); row.swipeLeft(); settle(1); found = anyExists("내려놓", timeout: 1) || app.buttons["hand.raised.slash"].exists }
        if !found { row.press(forDuration: 1.3); settle(1); found = anyExists("내려놓", timeout: 1) || app.buttons["hand.raised.slash"].exists }
        if !found { evidence("path-no-putdown") }
        XCTAssertTrue(found, "안내는 '지나온 길에서 내려놓으라' 는데 지나온 길에는 내려놓는 방법이 없음")
        app.terminate(); launch(); settle(4); dismissTips()
    }

    /// 목표를 내려놓아도 남긴 얘기는 그대로다.
    func testPutDownGoalKeepsEntries() {
        let goal = "일찍자기\(stamp)", fact = "늦게잠\(stamp)"
        XCTAssertTrue(createGoal(direction: "잠\(stamp)", step: goal))
        reflect(goal: goal, fact: fact, pick: 0)
        XCTAssertEqual(putDownAllGoals(matching: goal), 1, "내 목표에서 목표를 내려놓을 수 없음")
        openMenu(.goals)
        XCTAssertFalse(anyExists(goal, timeout: 2), "내려놓았는데 내 목표에 그대로 있음")
        closeSheet()
        relaunch()
        openMenu(.goals)
        XCTAssertFalse(anyExists(goal, timeout: 2), "껐다 켜니 내려놓은 목표가 돌아옴")
        closeSheet()
        openMenu(.entries)
        XCTAssertTrue(textExists(fact), "목표를 내려놓았더니 남긴 얘기가 사라짐")
        closeSheet()
    }
}
