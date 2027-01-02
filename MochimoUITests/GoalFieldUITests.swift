import XCTest

/// 목표 적기 둘째 화면에서 자판이 올라와도 적는 칸이 아래까지 통째로 보이는지.
/// 칸(카드)은 글자 둘레로 24pt 여백을 두므로, 그 여백까지 밀리는 자리 안에 있어야 모서리가 잘리지 않는다.
final class GoalFieldUITests: QACase {
    private func fieldIsWhole(lang: String, locale: String, typed: String) {
        freshStart(lang: lang, locale: locale)
        replyOptions().first?.tap(); settle(2); waitForTurn()
        guard let first = replyField() else { return XCTFail("[\(lang)] 목표 적는 칸이 안 나옴") }
        first.tap(); first.typeText(typed); settle(0.8)
        replyOptions().first?.tap(); settle(4); waitForTurn(); settle(1)
        shot("goal-field-\(lang)")
        guard let field = replyField() else { return XCTFail("[\(lang)] 둘째 화면이 안 나옴") }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "[\(lang)] 자판이 올라와 있지 않아 가려낼 수 없음")
        let area = app.scrollViews.allElementsBoundByIndex.filter { $0.frame.contains(CGPoint(x: field.frame.midX, y: field.frame.midY)) }
            .min { $0.frame.height < $1.frame.height }
        guard let area else { return XCTFail("[\(lang)] 밀리는 자리를 못 찾음") }
        XCTAssertLessThanOrEqual(field.frame.maxY + 24, area.frame.maxY + 0.5, "[\(lang)] 적는 칸 아래가 잘림")
    }

    func testFieldIsWholeEnglish() { fieldIsWhole(lang: "en", locale: "en_US", typed: "Health 899125") }
    func testFieldIsWholeGerman() { fieldIsWhole(lang: "de", locale: "de_DE", typed: "Mehr Bewegung im Alltag") }
    func testFieldIsWholeKorean() { fieldIsWhole(lang: "ko", locale: "ko_KR", typed: "건강") }
}
