//
//  AdoptDirectionTests.swift
//  모찌모
//
//  목표를 적을 때 답한 '향하는 곳'은 내 삶의 목표로 남는다 — 비면 두지 않고, 같은 이름은 겹치지 않는다.
//

import XCTest
import SwiftData
@testable import Mochimo

@MainActor
final class AdoptDirectionTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: LifeGoalData.self, configurations: config)
    }

    private var lifeGoals: [LifeGoalData] { (try? context.fetch(FetchDescriptor<LifeGoalData>())) ?? [] }

    func test_향하는_곳을_삶의_목표로_남긴다() {
        let life = LifeGoalLink.adoptDirection("  건강하게 살기 \n", in: context)
        XCTAssertEqual(life?.title, "건강하게 살기")
        XCTAssertEqual(lifeGoals.count, 1)
        XCTAssertTrue(lifeGoals[0].isActive)
    }

    func test_비어_있으면_아무것도_남기지_않는다() {
        XCTAssertNil(LifeGoalLink.adoptDirection("   ", in: context))
        XCTAssertTrue(lifeGoals.isEmpty)
    }

    func test_같은_이름이_있으면_겹치지_않고_그것을_쓴다() {
        let first = LifeGoalLink.adoptDirection("건강", in: context)
        let again = LifeGoalLink.adoptDirection(" 건강 ", in: context)
        XCTAssertEqual(lifeGoals.count, 1)
        XCTAssertEqual(first?.id, again?.id)
    }

    func test_내려놓았던_같은_목표는_다시_꺼낸다() {
        let resting = LifeGoalData(title: "건강")
        resting.restingDate = Date()
        context.insert(resting)
        let life = LifeGoalLink.adoptDirection("건강", in: context)
        XCTAssertEqual(lifeGoals.count, 1)
        XCTAssertTrue(life?.isActive ?? false)
    }
}
