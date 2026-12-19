import XCTest

/// 새로 깐 앱에서 첫 목표를 적고, 얘기를 두 번 남기고, 하나를 지운 뒤 곧바로 앱을 꺼도
/// 지운 것은 되살아나지 않고 남긴 것은 그대로인지 본다. 시험용 시뮬레이터에서만 돈다(한국어).
final class FirstRecordUITests: QACase {
    func testDeletedRecordStaysDeletedAfterKill() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("사용자의 기록을 건드리지 않도록 시뮬레이터에서만 돈다")
        #else
        let stamp = String(Int(Date().timeIntervalSince1970) % 1_000_000)
        let goal = "산책\(stamp)", kept = "남길얘기\(stamp)", gone = "지울얘기\(stamp)"
        launch()
        if app.buttons["건너뛰기"].waitForExistence(timeout: 8) { app.buttons["건너뛰기"].tap() }
        settle(3); dismissSystemAlerts(); dismissTips()

        // 첫 화면: "적어볼게요" → 향하는 곳 → 작은 일. 두 번째부터는 ＋ 로 적는다.
        if app.buttons["적어볼게요"].waitForExistence(timeout: 8) {
            app.buttons["적어볼게요"].tap(); settle(3)
            for text in ["쉼\(stamp)", goal] {
                XCTAssertTrue(waitForTurn())
                let field = try XCTUnwrap(replyField(), "적는 칸이 없다")
                field.tap(); field.typeText(text); settle(0.8)
                try XCTUnwrap(replyOptions().first).tap(); settle(3)
            }
        } else {
            XCTAssertTrue(createGoal(direction: "쉼\(stamp)", step: goal))
        }
        XCTAssertTrue(waitHome()); dismissSystemAlerts(); dismissTips()

        reflect(goal: goal, fact: kept)
        reflect(goal: goal, fact: gone)

        openMenu(.entries)
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", gone)).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5), "남긴 얘기가 목록에 없다")
        let menu = app.buttons.containing(.image, identifier: "ellipsis").allElementsBoundByIndex
            .filter { $0.frame.minY < text.frame.minY && text.frame.minY - $0.frame.minY < 80 }
            .max { $0.frame.minY < $1.frame.minY }
        try XCTUnwrap(menu, "그 기록의 메뉴가 없다").tap()
        app.buttons["trash"].tap(); settle(1)
        if app.sheets.buttons.firstMatch.waitForExistence(timeout: 2) { app.sheets.buttons.firstMatch.tap() }
        else if app.alerts.buttons.count > 0 { app.alerts.buttons.element(boundBy: app.alerts.buttons.count - 1).tap() }
        XCTAssertTrue(text.waitForNonExistence(timeout: 5), "지웠는데 목록에 남아 있다")

        relaunch()
        openMenu(.entries)
        XCTAssertTrue(textExists(kept), "남긴 얘기가 사라졌다")
        XCTAssertFalse(textExists(gone, timeout: 2), "지운 얘기가 되살아났다")
        #endif
    }
}
