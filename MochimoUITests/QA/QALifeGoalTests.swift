import XCTest

/// 삶의 목표 안쪽(돌 놓기 · 치웠어요 · 이뤘어요 · 반말)과 목표 적기 안내 글이 실제로 읽히는지.
final class QALifeGoalTests: QACase {
    var stamp = ""
    override func setUp() {
        super.setUp()
        stamp = String(Int(Date().timeIntervalSince1970) % 1_000_000)
    }

    func button(contains s: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    /// 삶의 목표를 적고 그 화면에서 '가로막는 것' 하나를 더한다. 끝나면 삶의 목표 화면이다.
    func makeLifeGoal(_ life: String, obstacle: String) {
        openMenu(.goals)
        app.buttons["목표 추가"].tap(); settle(1)
        app.buttons["sparkles"].tap(); settle(2)
        guard let f = replyField() else { return XCTFail("삶의 목표 적는 칸이 안 나옴") }
        f.tap(); f.typeText(life); settle(0.8)
        guard let ok = replyOptions().first else { return XCTFail("삶의 목표를 마치는 버튼이 없음") }
        ok.tap(); settle(3)
        openLifeGoal(life)
        let plus = app.buttons["plus.circle.fill"]
        XCTAssertTrue(scrollTo(plus), "가로막는 것을 더하는 버튼이 없음")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: plus.frame.midY)).tap(); settle(0.8)
        app.typeText(obstacle); settle(0.5); plus.tap(); settle(1.5)
        openLifeGoal(life)      // 자판을 내리려고 다시 켜서 연다
    }

    func openLifeGoal(_ life: String) {
        app.terminate(); launch(); XCTAssertTrue(waitHome()); settle(3); dismissTips()
        openMenu(.goals)
        let row = button(contains: life)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "삶의 목표가 내 목표에 없음"); row.tap(); settle(2)
    }

    func confirmIfAsked() {
        if app.sheets.buttons.firstMatch.waitForExistence(timeout: 2) { app.sheets.buttons.firstMatch.tap(); settle(1.5) }
        else if app.alerts.buttons.count > 0 { app.alerts.buttons.element(boundBy: app.alerts.buttons.count - 1).tap(); settle(1.5) }
    }

    /// '돌 놓기' 로 내일 해볼 작은 일을 정하면 껐다 켜도 남는다.
    func testSteppingStonePersists() {
        freshStart()
        let life = "먼바다\(stamp)", stone = "저금통\(stamp)"
        makeLifeGoal(life, obstacle: "돈\(stamp)")
        let put = app.buttons["돌 놓기"]
        XCTAssertTrue(scrollTo(put), "'돌 놓기' 가 없음"); put.tap(); settle(2)
        evidence("stone-form")
        // 첫 적는 칸은 뒤에 깔린 삶의 목표의 것이다. 새로 뜬 시트는 자판이 올라와 있으니 그대로 적는다
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "돌 놓기를 눌렀는데 적는 칸이 안 나옴")
        app.typeText(stone); settle(0.8)
        evidence("stone-typed")
        guard let ok = replyOptions().first else { return XCTFail("돌 놓기를 마치는 버튼이 없음") }
        ok.tap(); settle(3); evidence("stone-after")
        openLifeGoal(life)
        var seen = anyExists(stone, timeout: 3)
        for _ in 0..<4 where !seen { app.swipeUp(); settle(0.5); seen = anyExists(stone, timeout: 1) }
        evidence("stone-relaunched")
        XCTAssertTrue(seen, "놓은 돌이 껐다 켜니 삶의 목표에 없음")
    }

    /// '치웠어요' 를 누르면 그 가로막는 것이 치운 것으로 바뀌고 껐다 켜도 그대로다.
    func testClearedObstaclePersists() {
        freshStart()
        let life = "높은산\(stamp)"
        makeLifeGoal(life, obstacle: "겁\(stamp)")
        let clear = app.buttons["치웠어요"]
        XCTAssertTrue(scrollTo(clear)); clear.tap(); settle(1); confirmIfAsked(); settle(1)
        evidence("cleared")
        XCTAssertFalse(clear.exists, "'치웠어요' 를 눌렀는데 아무 변화가 없음")
        openLifeGoal(life); _ = scrollTo(app.buttons["plus.circle.fill"]); evidence("cleared-relaunched")
        XCTAssertFalse(clear.exists, "껐다 켜니 치운 것이 되돌아옴")
    }

    /// 삶의 목표를 '이뤘어요' 로 마치면 껐다 켜도 이룬 것으로 남는다.
    func testAchievedLifeGoalPersists() {
        freshStart()
        let life = "그림전시\(stamp)"
        makeLifeGoal(life, obstacle: "시간\(stamp)")
        let done = app.buttons.matching(NSPredicate(format: "label CONTAINS '이뤘'")).firstMatch
        XCTAssertTrue(scrollTo(done), "'이뤘어요' 버튼이 없음")
        print("QAINFO achieve=\(done.label)")
        done.tap(); settle(1.5); evidence("achieve-tapped"); confirmIfAsked(); settle(2); evidence("achieve-after")
        app.terminate(); launch(); XCTAssertTrue(waitHome()); settle(3); dismissTips()
        // 앱이 "이룬 목표는 지나온 길에 남아요" 라고 말한다. 그 말대로 지나온 길에서 찾는다
        waitForTurn(); settle(2)      // 모찌가 말하는 동안에는 답이 없어 빈 홈인지 알 수 없다
        if homeIsEmpty { XCTAssertTrue(createGoal(direction: "길\(stamp)", step: "열기\(stamp)")) }   // 주간 줄은 목표가 있어야 나온다
        button(contains: "이번 주").tap(); settle(2)
        var seen = anyExists(life, timeout: 3)
        for _ in 0..<5 where !seen { app.swipeUp(); settle(0.6); seen = anyExists(life, timeout: 1) }
        evidence("achieve-relaunched")
        XCTAssertTrue(seen, "이룬 삶의 목표가 껐다 켠 지나온 길에 없음")
    }

    /// 반말로 바꾸면 삶의 목표 화면의 버튼과 글도 반말이다.
    func testCasualToneOnLifeGoalScreen() {
        freshStart()
        openMenu(.settings)
        let casual = app.buttons["반말"]
        XCTAssertTrue(scrollTo(casual)); casual.tap(); settle(1); closeSettings()
        makeLifeGoal("우주\(stamp)", obstacle: "거리\(stamp)")
        var labels = Set<String>()
        for i in 1...3 {
            shot("casual-life-\(i)")
            for el in app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex where el.exists && el.isHittable { labels.insert(el.label) }
            app.swipeUp(); settle(0.8)
        }
        let polite = labels.filter { $0.range(of: #"((?<!필)요|니다|죠)('|’|”)?([.?!~,…]|\n|$)"#, options: .regularExpression) != nil }.sorted()
        print("QAINFO life casual polite=\(polite) all=\(labels.sorted())")
        XCTAssertTrue(polite.isEmpty, "반말인데 삶의 목표 화면에 존댓말이 남음: \(polite)")
    }

    /// 목표 적기 둘째 화면의 안내 글이 아래 단추에 가리지 않고 읽힌다.
    func hintReadable(lang: String, locale: String, typed: String, starts: String) {
        freshStart(lang: lang, locale: locale)
        replyOptions().first?.tap(); settle(2); waitForTurn()
        guard let f = replyField() else { return XCTFail("[\(lang)] 목표 적는 칸이 안 나옴") }
        f.tap(); f.typeText(typed); settle(0.8)
        replyOptions().first?.tap(); settle(4); waitForTurn(); settle(2)
        evidence("hint-\(lang)")
        guard let field = replyField(), let next = replyOptions().first else { return XCTFail("[\(lang)] 둘째 화면이 안 나옴") }
        let hint = app.staticTexts.allElementsBoundByIndex.first { $0.exists && $0.frame.minY >= field.frame.maxY - 2 && $0.frame.height > 10 && $0.label.contains(starts) }
        print("QAINFO hint[\(lang)] '\(hint?.label ?? "-")' \(hint?.frame ?? .zero) button=\(next.frame)")
        XCTAssertNotNil(hint, "[\(lang)] 안내 글이 없음")
        XCTAssertLessThanOrEqual(hint?.frame.maxY ?? 0, next.frame.minY, "[\(lang)] 안내 글이 아래 단추에 가려 읽히지 않음")
        // 자리가 단추 위여도 잘려서 안 그려질 수 있다. 글 자리의 그림에 글자가 실제로 있는지 본다
        if let hint { XCTAssertGreaterThanOrEqual(inkedRows(hint.frame), 0.4, "[\(lang)] 안내 글이 화면에 그려지지 않음(잘림)") }
    }

    /// 그 자리에서 어두운 글자가 있는 줄의 비율(0~1). 온전히 보이는 글은 0.5 안팎이다.
    func inkedRows(_ r: CGRect) -> Double {
        let scale = XCUIScreen.main.screenshot().image.scale
        let box = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale).integral
        guard let cg = XCUIScreen.main.screenshot().image.cgImage?.cropping(to: box) else { return 0 }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 255, count: w * h)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return 0 }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return Double((0..<h).filter { y in px[(y * w)..<((y + 1) * w)].contains { $0 < 150 } }.count) / Double(h)
    }
    func testGoalHintIsReadableKorean() { hintReadable(lang: "ko", locale: "ko_KR", typed: "건강", starts: "떠오르") }
    func testGoalHintIsReadableEnglish() { hintReadable(lang: "en", locale: "en_US", typed: "Health", starts: "If nothing") }
}
