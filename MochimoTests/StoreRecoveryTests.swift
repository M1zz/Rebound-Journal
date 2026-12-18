//
//  StoreRecoveryTests.swift
//  모찌모
//
//  그룹 칸 시절 기록 되찾기 — 없는 것만 더하고, 두 번 돌려도 늘지 않고, 그룹 파일은 그대로.
//  저장소 자리 옮기기는 이동이 아니라 복사 — 옛 파일이 남는다.
//

import XCTest
import SwiftData
@testable import Mochimo

@MainActor
final class StoreRecoveryTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private let suite = "StoreRecoveryTests"
    private let schema = Schema([JournalData.self, SubGoalData.self, LifeGoalData.self, ObstacleData.self, RecordPhoto.self])
    /// 외부 저장(.default_SUPPORT)으로 빠질 만큼 큰 사진
    private let photo = Data(repeating: 7, count: 300_000)

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("StoreRecoveryTests-\(UUID().uuidString)")
        for dir in ["group", "app"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }

    private var group: URL { root.appendingPathComponent("group/default.store") }
    private var app: URL { root.appendingPathComponent("app/default.store") }

    private func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
    }

    /// id 마다 기록 · 작은 목표 · 삶의 목표 · 걸림돌 · 사진을 한 줄씩. 서로 같은 id 로 잇는다.
    private func makeStore(_ url: URL, ids: [String]) throws {
        let context = ModelContext(try open(url))
        for id in ids {
            context.insert(JournalData(id: id, date: .now, review: "review \(id)"))
            context.insert(SubGoalData(id: id, goalText: "goal \(id)", lifeGoalID: id, obstacleID: id))
            let life = LifeGoalData(title: "life \(id)")
            life.id = id
            context.insert(life)
            let obstacle = ObstacleData(lifeGoalID: id, text: "obstacle \(id)")
            obstacle.id = id
            context.insert(obstacle)
            let picture = RecordPhoto(recordID: id, data: photo)
            picture.id = id
            context.insert(picture)
        }
        try context.save()
    }

    private func ids<T: PersistentModel>(_: T.Type, _ id: KeyPath<T, String?>, in container: ModelContainer) throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<T>()).compactMap { $0[keyPath: id] }.sorted()
    }

    func test_addsOnlyMissingRowsOnceAndLeavesGroupFileAlone() throws {
        try makeStore(group, ids: ["A", "B"])
        try makeStore(app, ids: ["B", "C"])
        let groupBefore = try Data(contentsOf: group)
        let container = try open(app)

        XCTAssertEqual(StoreRecovery.run(into: container, opened: app, group: group, defaults: defaults), 5, "A 의 다섯 줄")
        XCTAssertTrue(defaults.bool(forKey: StoreRecovery.doneKey))

        // 열쇠를 지우고 다시 돌려도 더할 것이 없다
        defaults.removeObject(forKey: StoreRecovery.doneKey)
        XCTAssertEqual(StoreRecovery.run(into: container, opened: app, group: group, defaults: defaults), 0)

        XCTAssertEqual(try ids(JournalData.self, \.id, in: container), ["A", "B", "C"])
        XCTAssertEqual(try ids(SubGoalData.self, \.id, in: container), ["A", "B", "C"])
        XCTAssertEqual(try ids(LifeGoalData.self, \.id, in: container), ["A", "B", "C"])
        XCTAssertEqual(try ids(ObstacleData.self, \.id, in: container), ["A", "B", "C"])
        XCTAssertEqual(try ids(RecordPhoto.self, \.id, in: container), ["A", "B", "C"])

        let context = ModelContext(container)
        let recovered = try context.fetch(FetchDescriptor<SubGoalData>()).first { $0.id == "A" }
        XCTAssertEqual(recovered?.lifeGoalID, "A", "이음(id 문자열)도 그대로")
        let picture = try context.fetch(FetchDescriptor<RecordPhoto>()).first { $0.id == "A" }
        XCTAssertEqual(picture?.data, photo, "외부 저장 사진도 따라온다")
        XCTAssertEqual(try Data(contentsOf: group), groupBefore, "그룹 파일은 고치지 않는다")
    }

    func test_doesNothingAfterDone() throws {
        try makeStore(group, ids: ["A"])
        defaults.set(true, forKey: StoreRecovery.doneKey)
        XCTAssertEqual(StoreRecovery.run(into: try open(app), opened: app, group: group, defaults: defaults), 0)
    }

    func test_unreadableGroupFileMarksDone() throws {
        try Data("not a store".utf8).write(to: group)
        XCTAssertEqual(StoreRecovery.run(into: try open(app), opened: app, group: group, defaults: defaults), 0)
        XCTAssertTrue(defaults.bool(forKey: StoreRecovery.doneKey), "못 여는 파일은 다시 시도하지 않는다")
    }

    func test_copyStoreKeepsOldFiles() throws {
        try makeStore(group, ids: ["A"])
        XCTAssertTrue(StoreLocation.copyStore(from: group, to: app))
        XCTAssertTrue(FileManager.default.fileExists(atPath: group.path), "옛 파일은 백업으로 남는다")
        XCTAssertEqual(try ids(RecordPhoto.self, \.id, in: try open(app)), ["A"])
        let picture = try ModelContext(try open(app)).fetch(FetchDescriptor<RecordPhoto>()).first
        XCTAssertEqual(picture?.data, photo, "사진 폴더도 함께 복사된다")
    }
}
