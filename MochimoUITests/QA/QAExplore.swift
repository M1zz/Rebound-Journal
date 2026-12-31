import XCTest

/// 화면을 배우기 위한 탐색기. 단언은 없다. QA_STEPS 환경 변수의 단계를 차례로 실행한다.
/// 단계: launch:ko | term | tap:글 | tapc:글(포함) | tapxy:0.5,0.5 | type:글 | dump:이름 | shot:이름
///       | wait:초 | alerts | swipeup | swipedown | swipeleft | back | home
final class QAExplore: QACase {
    func testScript() {
        continueAfterFailure = true
        let steps = (ProcessInfo.processInfo.environment["QA_STEPS"] ?? "launch:ko;wait:3;alerts;dump:first").components(separatedBy: ";")
        for raw in steps {
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            let cmd = parts[0], arg = parts.count > 1 ? parts[1] : ""
            switch cmd {
            case "launch":
                let loc = ["ko": "ko_KR", "en": "en_US", "ar": "ar_SA"][arg] ?? "en_US"
                launch(lang: arg, locale: loc)
            case "term": app.terminate()
            case "tap", "tapc":
                let p = cmd == "tap" ? NSPredicate(format: "label == %@", arg) : NSPredicate(format: "label CONTAINS %@", arg)
                var el = app.buttons.matching(p).firstMatch
                if !el.waitForExistence(timeout: 4) { el = app.descendants(matching: .any).matching(p).firstMatch }
                if el.waitForExistence(timeout: 2) { el.tap() } else { print("QASTEP-MISS \(raw)") }
            case "tapn":
                let a = arg.components(separatedBy: ",")
                let el = app.buttons.matching(NSPredicate(format: "label == %@", a[0])).element(boundBy: Int(a[1]) ?? 0)
                if el.waitForExistence(timeout: 4) { el.tap() } else { print("QASTEP-MISS \(raw)") }
            case "press":
                let el = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", arg)).firstMatch
                if el.waitForExistence(timeout: 4) { el.press(forDuration: 1.2) } else { print("QASTEP-MISS \(raw)") }
            case "pick":
                // 답 고르기: 화면 아래쪽의 넓은 버튼 중 N번째
                let all = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.frame.minY > 420 && $0.frame.width > 300 && $0.frame.minY < 900 }
                let i = Int(arg) ?? 0
                if i < all.count { print("QASTEP-PICK \(all[i].label)"); all[i].tap() } else { print("QASTEP-MISS \(raw) (\(all.count))") }
            case "field":
                var f = app.textViews.firstMatch
                if !f.exists { f = app.textFields.firstMatch }
                if f.waitForExistence(timeout: 3) { f.tap(); f.typeText(arg) } else { print("QASTEP-MISS \(raw)") }
            case "walk":
                let log = walkConversation(maxSteps: Int(arg) ?? 10, pick: 0, dumpTyped: false)
                print("QAWALK-DONE steps=\(log.count)")
            case "swipeOn":
                let el = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", arg)).firstMatch
                if el.waitForExistence(timeout: 4) { el.swipeLeft() } else { print("QASTEP-MISS \(raw)") }
            case "tips": dismissTips()
            case "start": launch(); passOnboarding()
            case "goal": print("QASTEP-GOAL \(createGoal(direction: "방향\(arg)", step: arg))")
            case "menu": openMenu(["goals": .goals, "entries": .entries, "settings": .settings][arg]!)
            case "find": print("QASTEP-FIND \(arg) \(scrollTo(app.buttons[arg]))")
            case "closeSettings": closeSettings()
            case "putdown":
                for i in 0..<(Int(arg) ?? 1) {
                    if !putDownOfferedGoal() { print("QASTEP-PUTDOWN stop at \(i)"); break }
                    app.terminate(); launch(); settle(5); dismissTips()
                }
            case "clearGoals": print("QASTEP-CLEARED \(putDownAllGoals())")
            case "tapxy":
                let c = arg.split(separator: ",").compactMap { Double($0) }
                app.coordinate(withNormalizedOffset: CGVector(dx: c[0], dy: c[1])).tap()
            case "type": app.typeText(arg.replacingOccurrences(of: "\\n", with: "\n"))
            case "dump": compactDump(arg)
            case "shot": shot(arg)
            case "wait": settle(Double(arg) ?? 1)
            case "alerts": dismissSystemAlerts()
            case "swipeup": app.swipeUp()
            case "swipedown": app.swipeDown()
            case "swipeleft": app.swipeLeft()
            case "back": app.navigationBars.buttons.element(boundBy: 0).tap()
            case "home": XCUIDevice.shared.press(.home)
            default: print("QASTEP-UNKNOWN \(raw)")
            }
            settle(0.7)
        }
    }
}
