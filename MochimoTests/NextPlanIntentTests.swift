//
//  NextPlanIntentTests.swift
//  모찌모
//
//  Siri '다음에 해볼 것' — 지운 기록 · 빈 계획은 건너뛰고, 가장 최근 것을, 고른 목표 안에서.
//

import XCTest
@testable import Mochimo

final class NextPlanIntentTests: XCTestCase {

    private func journal(_ goal: String, plan: String?, daysAgo: Int, deleted: Bool = false) -> JournalData {
        JournalData(id: UUID().uuidString, date: Date().addingTimeInterval(Double(-daysAgo) * 86_400),
                    hasDeleted: deleted, nextPlan: plan, subGoal: goal)
    }

    func test_가장_최근에_적은_계획을_고른다() {
        let journals = [
            journal("운동", plan: "아침에 10분 걷기", daysAgo: 3),
            journal("독서", plan: "  ", daysAgo: 0),
            journal("운동", plan: "저녁에 스트레칭", daysAgo: 1, deleted: true),
            journal("독서", plan: "자기 전에 한 쪽", daysAgo: 2)
        ]
        XCTAssertEqual(NextPlanIntent.latestPlan(in: journals, goal: nil)?.plan, "자기 전에 한 쪽")
        XCTAssertEqual(NextPlanIntent.latestPlan(in: journals, goal: "운동")?.plan, "아침에 10분 걷기")
        XCTAssertNil(NextPlanIntent.latestPlan(in: journals, goal: "명상"))
    }
}
