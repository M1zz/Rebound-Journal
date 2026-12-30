//
//  DataManager.swift
//  Mochimo
//
//  Created by hyunho lee on 2023/06/10.
//
//  기록 자체는 SwiftData(`JournalData`/`SubGoalData`)가 들고 있다. 여기 남은 건
//  화면 사이에서 함께 봐야 하는 몇 가지 상태뿐이다.
//
//   - 비밀번호 잠금
//   - 매일 알림
//   - 1.x 시절 CoreData 기록을 SwiftData로 옮기기
//

import SwiftUI
import CoreData
import SwiftData
import UserNotifications

/// 앱 전체를 덮는 화면. 지금은 잠금(비밀번호 입력) 화면만 이렇게 띄운다.
///
/// 저장하지 않는 값이라 케이스를 줄여도 기존 사용자에게 영향이 없다.
enum FullScreenMode: Int, Identifiable {
    case passcodeView
    var id: Int { rawValue }
}

final class DataManager: NSObject, ObservableObject {

    @Published var fullScreenMode: FullScreenMode?
    @Published var didEnterCorrectPasscode: Bool = false

    // ⚠️ 키 이름은 기존 사용자의 UserDefaults와 맞물려 있다. 바꾸지 않는다.
    @AppStorage("savedPasscode") var savedPasscode: String = ""
    @AppStorage("enableReminders") var enableReminders: Bool = false
    @AppStorage("reminderTime") var reminderTime: String = "9:00 AM"

    /// 1.x에서 쓰던 CoreData 저장소. 옮겨 올 기록을 읽는 데만 쓴다.
    ///
    /// ⚠️ 모델 이름 "Database"와 엔티티 `JournalEntry`는 이관이 기대는 값이다.
    let container: NSPersistentContainer = NSPersistentContainer(name: "Database")

    init(preview: Bool = false) {
        super.init()
        let description = container.persistentStoreDescriptions.first
        if preview {
            description?.url = URL(fileURLWithPath: "/dev/null")
        }
        description?.shouldMigrateStoreAutomatically = true
        description?.shouldInferMappingModelAutomatically = true

        container.loadPersistentStores { [weak self] _, error in
            // 옛 저장소를 못 열어도 앱은 그대로 쓸 수 있다. 옮겨 올 기록이 없는 것과 같다.
            if let error {
                debugPrint("CoreData 저장소를 열지 못함: \(error)")
                return
            }
            self?.container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        }
    }
}

// MARK: - 매일 알림

/// 매일 알림에 적을 말.
///
/// 예전에는 한 문장이 날마다 왔다. 같은 글이 매일 오면 읽지 않고 넘기게 된다.
/// 지금은 요일마다 다른 문장을 걸고, 지금 붙들고 있는 목표를 이름으로 부른다.
///
/// 재촉하지 않는다. "실패"를 꺼내지도, 미루지 말라고 다그치지도 않는다(§4·§5).
enum ReminderLines {

    /// 한 주 치(일요일부터) 문장. `week` 가 바뀌면 같은 요일에도 다른 문장이 온다.
    ///
    /// `goal` 이 없으면 목표를 부르지 않는 문장만 쓴다. 앱을 암호로 잠근 사람에게는
    /// 부르는 쪽에서 `goal` 을 주지 않는다 — 잠금 화면에 목표가 적혀 나오면 안 된다.
    static func week(goal: String?, week: Int) -> [String] {
        let plain = [
            Phrasing.say("오늘 어땠는지, 잠깐 같이 볼까요?", "오늘 어땠는지, 잠깐 같이 볼까?"),
            Phrasing.say("오늘 하루, 한 줄만 들려줄래요?", "오늘 하루, 한 줄만 들려줄래?"),
            Phrasing.say("오늘은 어떤 날이었어요?", "오늘은 어떤 날이었어?"),
            Phrasing.say("잠깐 들렀다 갈래요? 여기 있을게요.", "잠깐 들렀다 갈래? 여기 있을게.")
        ]
        var lines = plain
        if let goal = goal?.trimmingCharacters(in: .whitespacesAndNewlines), !goal.isEmpty {
            let named = [
                Phrasing.say(String(localized: "'\(goal)', 오늘은 어땠어요?"), String(localized: "'\(goal)', 오늘은 어땠어?")),
                Phrasing.say(String(localized: "'\(goal)' 얘기, 오늘 들려줄래요?"), String(localized: "'\(goal)' 얘기, 오늘 들려줄래?")),
                Phrasing.say(String(localized: "오늘 '\(goal)' 해봤어요? 어땠는지 궁금해요."), String(localized: "오늘 '\(goal)' 해봤어? 어땠는지 궁금해."))
            ]
            // 부르는 날과 안 부르는 날을 번갈아 둔다. 날마다 이름을 부르면 그것도 채근이다.
            lines = [plain[0], named[0], plain[1], named[1], plain[2], named[2], plain[3]]
        }
        return (0..<7).map { lines[($0 + max(week, 0)) % lines.count] }
    }
}

extension DataManager {

    /// 알림에서 부를 목표를 적어 두는 자리. 오늘 화면이 지금 얘기하는 목표를 여기 남긴다.
    static let reminderGoalKey = "reminder.goal"

    /// 알림을 켜면 그때 허락을 묻는다. 거절하면 스위치를 다시 끈다 — 켜져 있는데
    /// 알림이 오지 않으면 고장 난 것처럼 보인다.
    func scheduleDailyReminderIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        guard enableReminders else { return }

        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            DispatchQueue.main.async {
                guard granted else {
                    self.enableReminders = false
                    return
                }
                self.addDailyReminders()
            }
        }
    }

    /// 알림을 켜 두었으면 한 주 치를 다시 건다. 앱을 열 때, 얘기하는 목표가 바뀔 때, 잠금을 바꿀 때 부른다.
    ///
    /// 다시 거는 까닭이 셋이다. 주가 바뀌면 같은 요일에도 다른 문장이 오게 하고, 부르는 목표를
    /// 지금 것으로 맞추고, 예전 판이 잘못 건 알림(읽지 못한 시각으로 걸려 영영 울리지 않던 것)을 고친다.
    ///
    /// 허락을 새로 묻지 않는다 — 이미 받은 사람 것만 고친다. 묻는 것은 스위치를 켤 때의 일이다.
    func refreshDailyReminders() {
        guard enableReminders else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            DispatchQueue.main.async { self.addDailyReminders() }
        }
    }

    /// 알림에서 부를 목표를 바꾼다. 바뀌었을 때만 다시 건다.
    func setReminderGoal(_ goal: String?) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.reminderGoalKey) != goal else { return }
        defaults.set(goal, forKey: Self.reminderGoalKey)
        refreshDailyReminders()
    }

    /// 요일마다 하나씩, 매주 되풀이되게 건다. 앱을 오래 열지 않아도 알림은 끊기지 않는다.
    private func addDailyReminders() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        // 잠근 사람의 목표는 잠금 화면에 올리지 않는다.
        let goal = savedPasscode.count == 4 ? nil : UserDefaults.standard.string(forKey: Self.reminderGoalKey)
        let week = Calendar.current.component(.weekOfYear, from: Date())
        let time = reminderTime.dateComponents

        for (offset, body) in ReminderLines.week(goal: goal, week: week).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "모찌모")
            content.body = body
            content.sound = .default
            var when = DateComponents(hour: time.hour, minute: time.minute)
            when.weekday = offset + 1
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
            center.add(UNNotificationRequest(identifier: "reminder.\(offset + 1)", content: content, trigger: trigger)) { _ in }
        }
    }
}

// MARK: - CoreData → SwiftData 이관

extension DataManager {

    /// 1.x 저장소가 열려 있고 `JournalEntry` 를 읽을 수 있는지.
    static func canReadLegacyEntries(in container: NSPersistentContainer) -> Bool {
        !container.persistentStoreCoordinator.persistentStores.isEmpty
            && container.managedObjectModel.entitiesByName["JournalEntry"] != nil
    }

    /// 옛 기록을 한 번 다 옮겼는지. 옮긴 뒤로는 옛 저장소를 다시 보지 않는다.
    static let legacyImportDoneKey = "legacyCoreDataImported"

    /// CoreData 기록을 SwiftData 로 옮긴다. 한 번만.
    ///
    /// 앱을 열 때마다 불리지만, 다 옮기고 나면 다시 보지 않는다. 예전에는 "SwiftData 에 없는 id"를
    /// 매번 다시 옮겼는데, 그러면 사용자가 지운 옛 기록도 SwiftData 에 없으니 다음에 켤 때 되살아났다.
    func migrateCoreDataToSwiftData(nsContext: NSManagedObjectContext, modelContext: ModelContext) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.legacyImportDoneKey) else { return }
        // 옛 저장소를 읽지 못했으면 다음에 다시 해 본다.
        guard let pending = coreDataEntriesNotYetMigrated(context: nsContext, modelContext: modelContext) else { return }
        guard !pending.isEmpty else {
            defaults.set(true, forKey: Self.legacyImportDoneKey)
            return
        }

        for item in pending {
            modelContext.insert(JournalData(
                id: item.id,
                date: item.date,
                hasDeleted: item.hasDeleted,
                isGoalIn: item.moodLevel == 1,
                emotionValue: 0,
                emotionText: item.moodText,
                review: item.text,
                nextPlan: item.reboundText,
                isRebounded: item.isRebounded,
                purpose: nil,
                mainGoal: nil,
                subGoal: nil
            ))
        }
        do {
            try modelContext.save()
            defaults.set(true, forKey: Self.legacyImportDoneKey)
            debugPrint("CoreData 기록 \(pending.count)개를 옮김")
        } catch {
            debugPrint("CoreData 기록을 옮기다 저장 실패: \(error)")
        }
    }

    /// 옮길 옛 기록. 옛 저장소를 읽지 못하면 nil.
    private func coreDataEntriesNotYetMigrated(context: NSManagedObjectContext, modelContext: ModelContext) -> [JournalEntry]? {
        // 옛 저장소를 열지 못했으면(위 `loadPersistentStores` 실패) 옮길 것이 없다. 모델에 엔티티가
        // 없는 채로 fetch 를 돌리면 Swift 오류가 아니라 NSException 이 나와 앱이 켜지다 죽는다.
        guard Self.canReadLegacyEntries(in: container) else { return nil }
        do {
            let migrated = Set(try modelContext.fetch(FetchDescriptor<JournalData>()).compactMap(\.id))
            let entries = try context.fetch(NSFetchRequest<JournalEntry>(entityName: "JournalEntry"))
            let ids = Self.legacyIDsToImport(entries.compactMap(\.id), alreadyImported: migrated)
            return entries.filter { entry in entry.id.map { ids.contains($0) } ?? false }
        } catch {
            debugPrint("이관할 CoreData 기록을 읽지 못함: \(error)")
            return nil
        }
    }

    /// 옮길 옛 기록의 id.
    ///
    /// 하나라도 이미 SwiftData 에 있으면 예전 버전에서 다 옮긴 것이다(저장은 한꺼번에 된다).
    /// 그때 없는 것은 사용자가 지운 것이므로 다시 옮기지 않는다.
    static func legacyIDsToImport(_ legacy: [String], alreadyImported: Set<String>) -> Set<String> {
        guard !legacy.contains(where: { alreadyImported.contains($0) }) else { return [] }
        return Set(legacy)
    }
}
