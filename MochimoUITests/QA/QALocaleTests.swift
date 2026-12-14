import XCTest

/// 언어별로 주요 화면을 돌며 번역 안 된 글 · 키 그대로 보이는 글을 잡고 스크린샷을 남긴다.
/// 문구가 아니라 자리 · 아이콘 이름으로 찾는다.
final class QALocaleTests: QACase {

    /// 지금 화면에 보이는 글(버튼 · 글자).
    func visibleLabels() -> [String] {
        guard let snap = try? app.snapshot() else { return [] }
        var out: [String] = []
        func walk(_ s: XCUIElementSnapshot) {
            let f = s.frame
            if f.maxY > 0 && f.minY < 932 && [.staticText, .button, .switch, .textField, .textView, .other].contains(s.elementType) && !s.label.isEmpty { out.append(s.label) }
            for c in s.children { walk(c) }
        }
        walk(snap)
        return Array(Set(out))
    }

    func hasHangul(_ s: String) -> Bool { s.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x3131...0x318E).contains($0.value) } }
    func looksLikeKey(_ s: String) -> Bool { s.range(of: #"^[a-z][a-zA-Z0-9]*([._][a-zA-Z0-9]+)+$"#, options: .regularExpression) != nil }

    var problems: [String] = []
    func check(_ screen: String, allowHangul: Bool) {
        shot(screen)
        for l in visibleLabels() {
            if looksLikeKey(l) { problems.append("[\(screen)] 키가 그대로 보임: \(l)") }
            // 시험들이 남긴 사용자 글(한글+이름표 숫자)은 번역 대상이 아니다
            let own = l.replacingOccurrences(of: #"[가-힣]+\d{5,6}"#, with: "", options: .regularExpression)
            if !allowHangul && hasHangul(own) { problems.append("[\(screen)] 한글이 보임: \(l.prefix(80))") }
        }
    }

    func tour(lang: String, locale: String, allowHangul: Bool) {
        let stamp = String(Int(Date().timeIntervalSince1970) % 1_000_000)
        freshStart(lang: lang, locale: locale)
        check("\(lang)-01-home-empty", allowHangul: allowHangul)

        // 목표 적기 → 얘기 한 바퀴
        let plus = app.buttons.containing(.image, identifier: "plus").firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 10)); plus.tap(); settle(3)
        check("\(lang)-02-goal-form-1", allowHangul: allowHangul)
        XCTAssertNotNil(replyField(), "[\(lang)] 목표 적는 칸이 안 나옴")
        replyField()?.tap(); replyField()?.typeText("Health \(stamp)"); settle(0.8)
        replyOptions().first?.tap(); settle(3); _ = waitForTurn()
        check("\(lang)-03-goal-form-2", allowHangul: allowHangul)
        replyField()?.tap(); replyField()?.typeText("Walk \(stamp)"); settle(0.8)
        replyOptions().first?.tap(); settle(3)
        XCTAssertTrue(waitHome(), "[\(lang)] 목표를 적고 홈으로 돌아오지 않음")
        dismissTips()
        check("\(lang)-04-home-goal", allowHangul: allowHangul)

        XCTAssertTrue(waitForTurn()); replyOptions().first?.tap(); settle(1)
        var step = 0
        walkConversation(maxSteps: 12, pick: 1, text: { _ in "Went fine \(stamp)" }, stopWhen: {
            step += 1
            if !self.isHome && self.waitForTurn(timeout: 15) { self.check("\(lang)-05-talk-\(step)", allowHangul: allowHangul) }
            return self.isHome && step > 1
        })
        XCTAssertTrue(waitHome(), "[\(lang)] 얘기를 마치고 홈으로 돌아오지 않음")
        dismissTips()
        check("\(lang)-06-home-after", allowHangul: allowHangul)

        openMenu(.goals); check("\(lang)-07-goals", allowHangul: allowHangul); closeSheet()
        // 남긴 것들에는 예전 사용자 글(한글)이 있을 수 있어 한글 검사는 하지 않고 그림만 남긴다
        openMenu(.entries); check("\(lang)-08-entries", allowHangul: true)
        XCTAssertTrue(textExists("Went fine \(stamp)"), "[\(lang)] 남긴 얘기가 남긴 것들에 없음"); closeSheet()

        // 지나온 길
        let strip = app.buttons.allElementsBoundByIndex.first { $0.frame.minY > 280 && $0.frame.minY < 340 && $0.frame.width > 300 }
        XCTAssertNotNil(strip, "[\(lang)] 홈에 주간 줄이 없음")
        strip?.tap(); settle(2); check("\(lang)-09-path", allowHangul: allowHangul); closeSheet()

        // 설정 위에서 아래까지
        openMenu(.settings)
        for i in 1...6 { check("\(lang)-10-settings-\(i)", allowHangul: allowHangul); app.swipeUp(); settle(0.8) }
        for _ in 1...7 { app.swipeDown(); settle(0.3) }
        // 구매 화면(설정 맨 위 버튼)
        settle(1)
        let learn = app.buttons.allElementsBoundByIndex.first { $0.exists && $0.isHittable && $0.frame.minY > 190 && $0.frame.minY < 262 && $0.frame.minX < 60 && $0.frame.width < 220 }
        if let learn {
            learn.tap(); settle(4); check("\(lang)-11-paywall", allowHangul: allowHangul)
            app.swipeUp(); settle(1); check("\(lang)-12-paywall-2", allowHangul: allowHangul)
            if app.buttons["xmark.circle.fill"].exists { app.buttons["xmark.circle.fill"].tap(); settle(1) }
        } else { print("QAINFO L10N-SKIP [\(lang)] 구매 화면을 열 버튼을 못 찾음(시험 한계) — 구매 화면은 이 언어에서 보지 못함") }

        app.terminate(); launch(lang: lang, locale: locale); settle(4); dismissTips(); putDownAllGoals()
        for p in problems { print("QAINFO L10N \(p)") }
        XCTAssertTrue(problems.isEmpty, "[\(lang)] 번역 문제 \(problems.count)건: \(problems.prefix(6).joined(separator: " / "))")
    }

    func testEnglishTour() { tour(lang: "en", locale: "en_US", allowHangul: false) }
    func testKoreanTour() { tour(lang: "ko", locale: "ko_KR", allowHangul: true) }
}
