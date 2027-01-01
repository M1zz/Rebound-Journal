import XCTest

/// QA 세션 공용 도구. 앱 소스를 모르는 채로 화면만 보고 쓴다.
class QACase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func launch(lang: String = "ko", locale: String = "ko_KR", extra: [String] = []) {
        app.launchArguments = ["-AppleLanguages", "(\(lang))", "-AppleLocale", locale] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "앱이 켜지지 않음")
    }

    /// 화면 계층을 로그에, 스크린샷을 결과 묶음에 남긴다.
    func dump(_ name: String) {
        print("QADUMP-BEGIN \(name)\n\(app.debugDescription)\nQADUMP-END \(name)")
        shot(name)
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// 시스템 알림창(알림 · 마이크 권한 등)이 떠 있으면 허용 쪽을 누른다.
    func dismissSystemAlerts() {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = sb.alerts.firstMatch
            guard alert.waitForExistence(timeout: 1.5) else { return }
            let buttons = alert.buttons
            let allowNames = ["허용", "Allow", "앱을 사용하는 동안 허용", "Allow While Using App", "확인", "OK"]
            var tapped = false
            for n in allowNames {
                let b = buttons.matching(NSPredicate(format: "label == %@", n)).firstMatch
                if b.exists { b.tap(); tapped = true; break }
            }
            if !tapped { buttons.element(boundBy: buttons.count - 1).tap() }
        }
    }

    func settle(_ s: TimeInterval = 1.0) { Thread.sleep(forTimeInterval: s) }

    /// 화면을 한 번만 떠서 조건에 맞는 버튼을 찾는다(요소마다 묻는 것보다 훨씬 빠르다). 눌리는지는 실제 요소로 다시 본다.
    func buttonsOnScreen(_ ok: (XCUIElementSnapshot) -> Bool) -> [XCUIElement] {
        guard let snap = try? app.snapshot() else { return [] }
        var all: [XCUIElementSnapshot] = []
        func walk(_ s: XCUIElementSnapshot) { if s.elementType == .button { all.append(s) }; s.children.forEach(walk) }
        walk(snap)
        return all.enumerated().filter { ok($0.element) }.compactMap { _, s in
            let same = all.filter { $0.label == s.label && $0.identifier == s.identifier }
            let i = same.firstIndex { $0.frame == s.frame } ?? 0
            let q = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == %@", s.label, s.identifier))
            let el = same.count == 1 ? q.firstMatch : q.element(boundBy: i)
            return el.exists && el.isHittable ? el : nil
        }
    }

    /// 대화에서 지금 고를 수 있는 답(화면 아래쪽의 넓은 버튼).
    func replyOptions() -> [XCUIElement] {
        buttonsOnScreen { $0.frame.minY > 420 && $0.frame.minY < 900 && $0.frame.width > 300 }
    }

    func replyField() -> XCUIElement? {
        for f in [app.textFields.firstMatch, app.textViews.firstMatch] where f.exists && f.isHittable { return f }
        return nil
    }

    /// 답할 차례가 올 때까지(고를 답 또는 적는 칸) 기다린다.
    @discardableResult
    func waitForTurn(timeout: TimeInterval = 20) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if replyField() != nil || !replyOptions().isEmpty { return true }
            settle(0.5)
        }
        return false
    }

    /// 대화를 끝까지 걷는다. 고르는 답은 pick 번째, 적는 답은 text(step) 을 쓴다. 적은 글 목록을 돌려준다.
    @discardableResult
    func walkConversation(maxSteps: Int = 16, pick: Int = 0, dumpTyped: Bool = false,
                          text: (Int) -> String = { "큐에이 답 \($0)번" },
                          stopWhen: (() -> Bool)? = nil) -> [String] {
        var typed: [String] = []
        for i in 0..<maxSteps {
            if let stop = stopWhen, stop() { break }
            guard waitForTurn() else { print("QAWALK \(i) 답할 차례가 오지 않음"); break }
            settle(0.6)
            let opts = replyOptions()
            let prog = app.otherElements.matching(NSPredicate(format: "label CONTAINS '단계' OR label CONTAINS 'step' OR label CONTAINS 'Step'")).firstMatch
            let texts = app.staticTexts.allElementsBoundByIndex.filter { $0.frame.minY > 200 && $0.frame.minY < 900 }.suffix(3).map { $0.label }
            print("QAWALK \(i) prog=\(prog.exists ? prog.label : "-") texts=\(texts) opts=\(opts.map { $0.label }) field=\(replyField() != nil)")
            if let f = replyField() {
                let already = (f.value as? String).map { v in typed.contains { v.contains($0) } } ?? false
                if already, let next = opts.first {
                    next.tap()          // 적는 칸 + '다음' 버튼 꼴(목표 적기)
                } else {
                    let t = text(i)
                    f.tap(); f.typeText(t); typed.append(t)
                    if dumpTyped { settle(0.8); compactDump("walk-typed-\(i)") }
                    settle(0.8)
                    if let next = replyOptions().first { next.tap() }
                    else {
                        f.typeText("\n"); settle(1.0)
                        let send = app.buttons["arrow.up"]
                        if send.exists && send.isHittable { send.tap() }
                    }
                }
            } else if !opts.isEmpty {
                opts[min(pick, opts.count - 1)].tap()
            }
            settle(1.0)
        }
        return typed
    }

    /// 베타 테스터 초대 카드가 떠 있으면 닫는다.
    @discardableResult
    func closeBetaCard() -> Bool {
        guard let later = buttonsOnScreen({ ["다음에 할게요", "Maybe later", "Maybe Later", "Not now", "Not Now"].contains($0.label) }).first else { return false }
        print("QAINFO beta-card closed: \(later.label)"); shot("beta-card"); later.tap(); settle(1)
        return true
    }

    /// 홈에 뜨는 안내 풍선(말투 · Siri 등)을 닫는다. 없으면 아무 일도 하지 않는다.
    func dismissTips() {
        closeBetaCard()
        for _ in 0..<3 {
            settle(0.8)
            guard let tip = buttonsOnScreen({ $0.identifier.hasPrefix("xmark") && $0.frame.width < 30 }).first else { return }
            tip.tap()
        }
    }

    /// 홈에서 모찌가 묻는 목표를 내려놓는다(기록은 남는다). 내려놓을 것이 없으면 false.
    func putDownOfferedGoal() -> Bool {
        let stop = app.buttons.matching(NSPredicate(format: "label IN {'이건 그만 물어봐요', '이건 그만 물어봐'}")).firstMatch
        guard stop.waitForExistence(timeout: 8) else { return false }
        stop.tap()
        let ok = app.buttons["내려놓기"]
        guard ok.waitForExistence(timeout: 4) else { return false }
        ok.tap(); settle(1.5)
        return true
    }

    enum Menu: String { case goals = "flag", entries = "list.bullet", settings = "gearshape" }

    /// 홈 오른쪽 위 메뉴에서 화면을 연다. 문구가 아니라 아이콘 이름으로 찾아 언어와 무관하다.
    func openMenu(_ m: Menu) {
        dismissTips()
        let more = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "홈의 더 보기 버튼이 없음")
        more.tap()
        let item = app.buttons[m.rawValue]
        // 누르는 순간 초대 카드가 끼어들었으면 닫고 한 번 더 연다
        if !item.waitForExistence(timeout: 3), closeBetaCard() { more.tap() }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "메뉴에 \(m) 항목이 없음")
        item.tap(); settle(1.5)
    }

    /// 구매 화면의 닫기(큰 ✕). 뒤에 깔린 설정의 안내 풍선도 같은 그림의 작은 ✕ 를 가져서 크기로 가른다.
    var paywallClose: XCUIElement? {
        buttonsOnScreen { $0.identifier == "xmark.circle.fill" && $0.frame.width > 40 && $0.frame.minY < 200 }.first
    }

    /// 열려 있는 시트를 닫는다.
    func closeSheet() {
        // 시트가 겹쳐 있으면 닫기도 여럿이라, 맨 위 것(눌리는 것)을 누른다
        guard app.buttons.matching(identifier: "xmark").firstMatch.waitForExistence(timeout: 3) else { return }
        app.buttons.matching(identifier: "xmark").allElementsBoundByIndex.last { $0.exists && $0.isHittable }?.tap()
        settle(1.0)
    }

    /// '내 목표' 목록의 목표 행(주간 찹쌀떡이 붙은 큰 행).
    func goalRows() -> [XCUIElement] {
        app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.frame.height > 140 && $0.frame.width > 380 && $0.frame.minY > 130 && $0.frame.minY < 800 }
    }

    /// 지금 해보는 목표를 모두 내려놓는다(기록은 남는다). 내려놓은 수를 돌려준다. 홈에서 부른다.
    @discardableResult
    func putDownAllGoals(matching name: String? = nil) -> Int {
        openMenu(.goals)
        var n = 0
        for _ in 0..<14 {
            func find() -> [XCUIElement] { goalRows().filter { name == nil || $0.label.contains(name!) } }
            var rows = find()
            // 삶의 목표가 쌓이면 목표 행이 화면 아래로 밀린다. 내려가며 찾는다
            for _ in 0..<5 where rows.isEmpty { app.swipeUp(velocity: .slow); settle(0.8); rows = find() }
            guard let row = rows.first else { break }
            row.press(forDuration: 1.2)
            let item = app.buttons["hand.raised.slash"]
            guard item.waitForExistence(timeout: 4) else { print("QA 내려놓기 메뉴가 없음"); break }
            item.tap(); settle(1.0)
            // 확인 창이 뜨면 확인한다
            let confirm = app.sheets.buttons.firstMatch
            if confirm.waitForExistence(timeout: 2) { confirm.tap() }
            else if app.alerts.buttons.count > 0 { app.alerts.buttons.element(boundBy: app.alerts.buttons.count - 1).tap() }
            settle(1.5); n += 1
        }
        closeSheet()
        return n
    }

    // MARK: - 사용자 흐름

    var isHome: Bool {
        let b = app.navigationBars.buttons.firstMatch
        return b.exists && b.isHittable
    }

    func waitHome(_ timeout: TimeInterval = 20) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if isHome { return true }; settle(0.5) }
        return false
    }

    /// 처음 깐 앱이면 첫 안내를 오른쪽 위 '건너뛰기' 로 넘긴다. 언어와 무관하게 자리로 찾는다.
    func passOnboarding() {
        let end = Date().addingTimeInterval(12)
        while Date() < end, !isHome {
            let wide = app.buttons.allElementsBoundByIndex.contains { $0.exists && $0.frame.minY > 780 && $0.frame.width > 300 }
            let skip = app.buttons.allElementsBoundByIndex.first { $0.exists && $0.frame.maxY < 130 && $0.frame.maxX > 380 && $0.isHittable }
            if wide, let skip { skip.tap(); settle(1); break }
            settle(0.4)
        }
        XCTAssertTrue(waitHome(), "첫 안내를 넘겼는데 홈이 나오지 않음")
        waitForTurn(timeout: 15)
        dismissSystemAlerts(); dismissTips()
    }

    /// 목표가 하나도 없는 홈인가: ＋ 가 없고 고를 답이 하나('적어볼게요')뿐이다.
    var homeIsEmpty: Bool {
        !app.buttons.containing(.image, identifier: "plus").firstMatch.exists && replyOptions().count == 1
    }

    /// 깨끗한 시작: 켜고, 첫 안내를 넘기고, 지금 해보는 목표가 있으면 모두 내려놓는다(기록은 남는다).
    func freshStart(lang: String = "ko", locale: String = "ko_KR") {
        launch(lang: lang, locale: locale)
        passOnboarding()
        if !homeIsEmpty { putDownAllGoals() }
    }

    /// 설정처럼 긴 목록에서 el 이 가운데쯤 보일 때까지 내려간다. (화면 밖 줄은 아직 없는 요소라 내려가며 찾는다)
    @discardableResult
    func scrollTo(_ el: XCUIElement, max: Int = 14) -> Bool {
        for _ in 0..<max {
            if el.exists, el.frame.minY > 140, el.frame.maxY < 880, el.isHittable { return true }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.70))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.45)))
            settle(0.4)
        }
        return el.exists && el.isHittable
    }

    /// 설정 시트의 닫기(위쪽 귀퉁이의 36x36 단추)를 누른다.
    func closeSettings() {
        let x = app.buttons.allElementsBoundByIndex.first { $0.exists && $0.frame.maxY < 135 && $0.frame.width < 50 && $0.frame.height < 50 && $0.isHittable }
        x?.tap(); settle(1)
    }

    func relaunch(lang: String = "ko", locale: String = "ko_KR") {
        app.terminate()
        launch(lang: lang, locale: locale)
        settle(1); waitForTurn(timeout: 12); dismissSystemAlerts(); dismissTips()
    }

    /// 첫 목표는 홈의 '적어볼게요' 로, 두 번째부터는 홈의 '새 얘기'(＋) 로 목표를 적는다. 한도에 걸려 적는 칸이 안 나오면 false.
    @discardableResult
    func createGoal(direction: String, step: String) -> Bool {
        dismissTips()
        let plus = app.buttons.containing(.image, identifier: "plus").firstMatch
        waitForTurn()
        if homeIsEmpty { replyOptions()[0].tap(); settle(1) }
        else { XCTAssertTrue(plus.waitForExistence(timeout: 10), "홈에 새 얘기(＋) 버튼이 없음"); plus.tap() }
        let end = Date().addingTimeInterval(15)
        while Date() < end, replyField() == nil, replyOptions().count < 2 { settle(0.5) }
        guard let f = replyField() else { return false }
        f.tap(); f.typeText(direction); settle(0.8)
        guard let next = replyOptions().first else { XCTFail("목표 적기에 다음 버튼이 없음"); return false }
        next.tap(); settle(3)
        guard waitForTurn(), let f2 = replyField() else { XCTFail("작은 일 적는 칸이 안 나옴"); return false }
        f2.tap(); f2.typeText(step); settle(0.8)
        guard let done = replyOptions().first else { XCTFail("작은 일 적기에 끝내는 버튼이 없음"); return false }
        done.tap(); settle(3)
        _ = waitHome()
        dismissTips()
        return true
    }

    /// 홈에서 그 목표 얘기를 시작한다(칩이 있으면 칩, 없으면 모찌가 묻는 첫 답).
    func startTalk(goal: String) {
        dismissTips()
        let chip = app.buttons[goal]
        if chip.waitForExistence(timeout: 3) { chip.tap() }
        else {
            XCTAssertTrue(waitForTurn(), "홈에 고를 답이 없음")
            replyOptions().first?.tap()
        }
        let end = Date().addingTimeInterval(10)
        while Date() < end, isHome { settle(0.5) }
        XCTAssertFalse(isHome, "얘기가 시작되지 않음")
    }

    /// 얘기를 끝까지 한다. 적은 글 목록을 돌려준다.
    @discardableResult
    func reflect(goal: String, fact: String, pick: Int = 0) -> [String] {
        startTalk(goal: goal)
        let typed = walkConversation(maxSteps: 14, pick: pick, text: { _ in fact }, stopWhen: { self.isHome })
        XCTAssertTrue(waitHome(), "얘기를 마쳤는데 홈으로 돌아오지 않음")
        dismissTips()
        return typed
    }

    func textExists(_ part: String, timeout: TimeInterval = 6) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch.waitForExistence(timeout: timeout)
    }

    func anyExists(_ part: String, timeout: TimeInterval = 6) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch.waitForExistence(timeout: timeout)
    }

    /// 실패했을 때 화면 계층과 스크린샷을 남긴다.
    func evidence(_ name: String) { compactDump(name) }

    /// 이름 · 값 · 식별자가 있는 요소만 한 줄씩.
    func compactDump(_ name: String) {
        shot(name)
        guard let snap = try? app.snapshot() else { print("QADUMP-FAIL \(name)"); return }
        var lines: [String] = []
        func walk(_ s: XCUIElementSnapshot) {
            let t = s.elementType, f = s.frame
            let on = f.maxY > 0 && f.minY < 932 && f.maxX > 0 && f.minX < 430
            if on && t != .image && t != .key && (!s.label.isEmpty || s.value != nil || [.textField, .textView, .switch].contains(t)) {
                var l = "\(t.rawValue)"
                if !s.label.isEmpty { l += " L='\(s.label.prefix(160))'" }
                if let v = s.value { l += " V='\(String(describing: v).prefix(80))'" }
                if !s.identifier.isEmpty { l += " id=\(s.identifier)" }
                if !s.isEnabled { l += " DISABLED" }
                if s.isSelected { l += " SELECTED" }
                l += " [\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))]"
                lines.append(l)
            }
            for c in s.children { walk(c) }
        }
        walk(snap)
        print("QADUMP-BEGIN \(name)\n" + lines.joined(separator: "\n") + "\nQADUMP-END \(name)")
    }
}
