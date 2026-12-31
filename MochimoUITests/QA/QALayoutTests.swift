import XCTest

/// 다국어 화면을 눈으로 보다 찾은 잘림을 고정한다.
final class QALayoutTests: QACase {
    /// 목표 적기 둘째 화면까지 간다. 첫 화면의 닫기 자리를 돌려준다.
    func openSecondStep(lang: String, locale: String) -> CGRect {
        freshStart(lang: lang, locale: locale)
        replyOptions().first?.tap(); settle(2)
        XCTAssertTrue(waitForTurn())
        let first = app.buttons["xmark"].firstMatch.frame
        guard let f = replyField() else { XCTFail("[\(lang)] 목표 적는 칸이 안 나옴"); return first }
        f.tap(); f.typeText("Health"); settle(0.8)
        replyOptions().first?.tap(); settle(3); waitForTurn()
        shot("layout-\(lang)")
        return first
    }

    /// 자판이 올라와도 닫기(✕)가 시트 안에 온전히 보인다.
    func testCloseStaysVisibleOnSecondGoalStep() {
        let first = openSecondStep(lang: "ko", locale: "ko_KR")
        let now = app.buttons["xmark"].firstMatch.frame
        print("QAINFO close first=\(first) second=\(now)")
        XCTAssertGreaterThanOrEqual(now.minY, 59, "둘째 화면에서 닫기가 시트 위쪽(y=59) 밖으로 밀려 잘림")
    }

    /// 영어에서 입력 칸 아래 안내 글이 '…' 로 잘리지 않는다. 한 줄에 다 들어가는 너비인지 잰다.
    func testEnglishGoalHintIsNotTruncated() {
        _ = openSecondStep(lang: "en", locale: "en_US")
        let hint = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'If nothing comes to mind'")).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "안내 글을 못 찾음")
        let lines = (hint.frame.height / 18).rounded()
        let need = (hint.label as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 15)]).width
        print("QAINFO hint='\(hint.label)' frame=\(hint.frame) need=\(need) lines=\(lines)")
        XCTAssertLessThanOrEqual(need, hint.frame.width * lines + 8, "영어 안내 글이 자리보다 길어 잘림: \(hint.label)")
    }
}
