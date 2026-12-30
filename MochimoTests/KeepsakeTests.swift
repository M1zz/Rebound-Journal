//
//  KeepsakeTests.swift
//  모찌모
//
//  날마다 다른 친구 — 조용한 날 꺼내는 지난 기록, 날마다 차례로 넘어가는 말, 요일마다 다른 알림.
//  꺼내면 안 되는 것(오늘 쓴 말 · 지운 기록 · 엊그제 쓴 말)을 꺼내지 않는지도 본다.
//

import XCTest
@testable import Mochimo

final class KeepsakeTests: XCTestCase {

    private let cal = Calendar.current
    private lazy var now = cal.date(bySettingHour: 15, minute: 0, second: 0, of: Date())!

    private func daysAgo(_ n: Int) -> Date {
        cal.date(bySettingHour: 10, minute: 0, second: 0, of: cal.date(byAdding: .day, value: -n, to: now)!)!
    }

    private func journal(_ goal: String, daysAgo n: Int, reached: Bool = false,
                         review: String? = nil, deleted: Bool = false) -> JournalData {
        JournalData(id: UUID().uuidString, date: daysAgo(n), hasDeleted: deleted, isGoalIn: reached,
                    review: review, subGoal: goal)
    }

    // MARK: - 지난 기록 꺼내기

    func testNothingToBringBackForNewUser() {
        XCTAssertNil(ProgressObserver.keepsake(journals: [], now: now))
        // 엊그제 쓴 말은 되새김이 아니라 되풀이다.
        let recent = [journal("산책", daysAgo: 2, review: "비가 와서 못 나갔다")]
        XCTAssertNil(ProgressObserver.keepsake(journals: recent, now: now))
    }

    func testTodaysOwnWordsAreNotQuotedBack() {
        let today = [journal("산책", daysAgo: 0, review: "오늘은 나갔다")]
        XCTAssertNil(ProgressObserver.keepsake(journals: today, now: now))
    }

    func testWeekAgoTodayIsBroughtBack() throws {
        let journals = [journal("산책", daysAgo: 7, review: "비가 와서 못 나갔다")]
        let keepsake = try XCTUnwrap(ProgressObserver.keepsake(journals: journals, now: now))
        XCTAssertTrue(keepsake.line.contains("비가 와서 못 나갔다"))
        XCTAssertTrue(keepsake.line.contains("산책"))
        XCTAssertEqual(keepsake.day.map { cal.startOfDay(for: $0) }, cal.startOfDay(for: daysAgo(7)))
    }

    func testFartherAnniversaryWins() throws {
        let monthAgo = cal.date(byAdding: .month, value: -1, to: cal.startOfDay(for: now))!
        // 한 달 전에 같은 날짜가 없는 날(31일 등)에는 이 시험이 뜻이 없다.
        try XCTSkipIf(cal.component(.day, from: monthAgo) != cal.component(.day, from: now))
        let old = JournalData(id: UUID().uuidString, date: monthAgo.addingTimeInterval(3600 * 10), hasDeleted: false,
                              isGoalIn: false, review: "한 달 전의 말", subGoal: "독서")
        let journals = [journal("산책", daysAgo: 7, review: "일주일 전의 말"), old]
        let keepsake = try XCTUnwrap(ProgressObserver.keepsake(journals: journals, now: now))
        XCTAssertTrue(keepsake.line.contains("한 달 전의 말"))
    }

    func testDeletedRecordIsNeverBroughtBack() {
        let journals = [journal("산책", daysAgo: 7, review: "지운 말", deleted: true)]
        XCTAssertNil(ProgressObserver.keepsake(journals: journals, now: now))
    }

    func testMilestoneIsSaidOnlyOnTheDayItIsReached() throws {
        // 글 없이 남긴 날 아홉 + 오늘 = 열흘.
        var journals = (1...9).map { journal("산책", daysAgo: $0) }
        XCTAssertNil(ProgressObserver.keepsake(journals: journals, now: now), "오늘 남기기 전에는 말하지 않는다")
        journals.append(journal("산책", daysAgo: 0))
        let keepsake = try XCTUnwrap(ProgressObserver.keepsake(journals: journals, now: now))
        XCTAssertNil(keepsake.day)
        XCTAssertTrue(keepsake.line.contains("10"))
    }

    func testOldNotesTakeTurnsDayByDay() throws {
        let journals = [
            journal("산책", daysAgo: 20, review: "첫 번째 말"),
            journal("독서", daysAgo: 25, reached: true, review: "두 번째 말")
        ]
        let today = try XCTUnwrap(ProgressObserver.keepsake(journals: journals, now: now))
        let tomorrow = try XCTUnwrap(ProgressObserver.keepsake(
            journals: journals, now: cal.date(byAdding: .day, value: 1, to: now)!))
        XCTAssertNotEqual(today.line, tomorrow.line)
        // 같은 날에는 몇 번을 열어도 같은 말이다.
        XCTAssertEqual(today, ProgressObserver.keepsake(journals: journals, now: now.addingTimeInterval(600)))
    }

    // MARK: - 날마다 차례로 넘어가는 말

    func testPhrasesDoNotRepeatUntilAllAreUsed() {
        let picks = (100..<106).map { Phrasing.index(of: 6, seed: .init(day: $0, extra: "산책")) }
        XCTAssertEqual(Set(picks).count, 6, "엿새 동안 여섯 표현이 한 번씩 나온다")
        XCTAssertEqual(Phrasing.index(of: 1, seed: .init(day: 5)), 0)
        XCTAssertTrue((0..<3).contains(Phrasing.index(of: 3, seed: .init(day: -4, extra: "x"))))
    }

    func testSameDaySameGoalSamePhrase() {
        let seed = Phrasing.today(with: "산책", date: now)
        XCTAssertEqual(Phrasing.index(of: 6, seed: seed),
                       Phrasing.index(of: 6, seed: Phrasing.today(with: "산책", date: now.addingTimeInterval(60))))
    }

    // MARK: - 요일마다 다른 알림

    func testReminderDiffersDayToDay() {
        for goal in [nil, "물 마시기"] as [String?] {
            let week = ReminderLines.week(goal: goal, week: 3)
            XCTAssertEqual(week.count, 7)
            for (a, b) in zip(week, week.dropFirst()) { XCTAssertNotEqual(a, b) }
        }
    }

    func testReminderNamesGoalOnlyWhenGiven() {
        XCTAssertTrue(ReminderLines.week(goal: "물 마시기", week: 0).contains { $0.contains("물 마시기") })
        XCTAssertFalse(ReminderLines.week(goal: nil, week: 0).contains { $0.contains("'") && $0.contains("물 마시기") })
        XCTAssertEqual(ReminderLines.week(goal: "  ", week: 0), ReminderLines.week(goal: nil, week: 0))
    }

    func testReminderShiftsWeekToWeek() {
        let thisWeek = ReminderLines.week(goal: "물 마시기", week: 10)
        let nextWeek = ReminderLines.week(goal: "물 마시기", week: 11)
        XCTAssertEqual(nextWeek[0], thisWeek[1])
        XCTAssertNotEqual(thisWeek, nextWeek)
    }
}
