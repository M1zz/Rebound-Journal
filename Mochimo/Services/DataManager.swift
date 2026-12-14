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

extension DataManager {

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
                self.addDailyReminder()
            }
        }
    }

    /// 알림을 켜 두었는데 걸린 것이 없거나 다음에 울릴 때가 없으면 다시 건다. 앱을 열 때마다 본다.
    ///
    /// 예전 판은 처음 값 "9:00 AM" 을 한국어 · 일본어 기기에서 읽지 못해 빈 시각으로 걸었다. 그렇게
    /// 걸린 알림은 영영 울리지 않는데, 스위치는 켜져 있어 사용자는 고장인 줄도 모른다. 읽는 법을
    /// 고친 것만으로는 이미 걸린 것이 낫지 않으므로 여기서 한 번 다시 건다.
    ///
    /// 허락을 새로 묻지 않는다 — 이미 받은 사람 것만 고친다. 묻는 것은 스위치를 켤 때의 일이다.
    func repairDailyReminderIfNeeded() {
        guard enableReminders else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            center.getPendingNotificationRequests { requests in
                let reminder = requests.first { $0.identifier == "reminder" }
                let fires = (reminder?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() != nil
                guard !fires else { return }
                DispatchQueue.main.async { self.addDailyReminder() }
            }
        }
    }

    private func addDailyReminder() {
        let center = UNUserNotificationCenter.current()

        let content = UNMutableNotificationContent()
        content.title = String(localized: "모찌모")
        // 재촉하지 않는다. "실패"를 꺼내지도, 미루지 말라고 다그치지도 않는다(§4·§5).
        content.body = String(localized: "오늘 어땠는지, 잠깐 같이 볼까요?")
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: reminderTime.dateComponents, repeats: true)
        center.add(UNNotificationRequest(identifier: "reminder", content: content, trigger: trigger)) { _ in }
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
