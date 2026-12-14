import XCTest

/// 앱이 켜지는지만 본다. 꼼꼼한 검사는 분리된 QA 세션이 QA/ 아래에 쓴다.
final class LaunchSmokeTests: XCTestCase {
    func testAppLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    }
}
