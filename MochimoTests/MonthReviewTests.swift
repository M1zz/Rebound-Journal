//
//  MonthReviewTests.swift
//  모찌모
//
//  한 달 돌아보기(프로)가 그 달의 기록만, 지운 것은 빼고 세는지 본다.
//

import XCTest
@testable import Mochimo

final class MonthReviewTests: XCTestCase {

    private let cal = Calendar.current
    private lazy var month = cal.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!

    private func day(_ d: Int, month m: Int = 11, hour: Int = 10) -> Date {
        cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: hour))!
    }

    private func journal(_ goal: String, on date: Date, reached: Bool, review: String? = nil,
                         deleted: Bool = false, overcame: Bool = false, mood: Int? = nil) -> JournalData {
        JournalData(id: UUID().uuidString, date: date, hasDeleted: deleted, isGoalIn: reached, emotionValue: mood,
                    review: review, subGoal: goal, linkedReboundId: overcame ? UUID().uuidString : nil)
    }

    func testCountsOnlyThatMonthAndSkipsDeleted() {
        let journals = [
            journal("달리기", on: day(3), reached: true, review: "처음으로 5km"),
            journal("달리기", on: day(3, hour: 20), reached: false),
            journal("책 읽기", on: day(10), reached: true, review: "  ", overcame: true),
            journal("달리기", on: day(20), reached: false, review: "비가 와서 쉼"),
            journal("책 읽기", on: day(21), reached: true, deleted: true),
            journal("책 읽기", on: day(2, month: 12), reached: true),
        ]

        let review = MonthReview.make(journals: journals, month: month, calendar: cal)

        XCTAssertEqual(review.recordedDays, 3)
        XCTAssertEqual(review.reached, 2)
        XCTAssertEqual(review.reboundsOvercome, 1)
        XCTAssertEqual(review.topGoal, "달리기")
        // 해낸 날의 느낀 점이 먼저다. 빈칸만 있는 글은 건너뛴다.
        XCTAssertEqual(review.line, "처음으로 5km")
    }

    /// 기분은 날짜 순서로 하루에 하나(그날의 마지막), 고르지 않은 날과 지운 기록은 빠진다.
    func testMoodsFlowInDateOrderOnePerDay() {
        let review = MonthReview.make(journals: [
            journal("달리기", on: day(20), reached: true, mood: 4),
            journal("달리기", on: day(3, hour: 9), reached: false, mood: 0),
            journal("달리기", on: day(3, hour: 21), reached: true, mood: 3),
            journal("달리기", on: day(10), reached: true),
            journal("달리기", on: day(11), reached: true, deleted: true, mood: 1),
            journal("달리기", on: day(12), reached: true, mood: 9),
            journal("달리기", on: day(2, month: 12), reached: true, mood: 2),
        ], month: month, calendar: cal)
        XCTAssertEqual(review.moods, [3, 12, 20].enumerated().map { i, d in
            MonthReview.Mood(day: cal.startOfDay(for: day(d)), value: [3, 4, 4][i])
        })
    }

    func testEmptyMonth() {
        let review = MonthReview.make(journals: [journal("달리기", on: day(1, month: 10), reached: true)],
                                      month: month, calendar: cal)
        XCTAssertTrue(review.isEmpty)
        XCTAssertNil(review.topGoal)
        XCTAssertNil(review.line)
    }
}
