//
//  StepIntents.swift
//  Mochimo
//
//  "모찌모, 운동 오늘 했어" / "운동 오늘 못 했어" — 앱을 열지 않고 오늘의 한 걸음을 남긴다.
//  대화 화면이 저장하는 것과 같은 모양으로 남긴다(ConversationEngine.persist). 있었던 일을 글로 받으면 함께 적는다.
//  "모찌모, 운동 다음에 뭐 해보기로 했지" — 지난 기록의 '다음에 해볼 것' 을 글로 돌려준다.
//  비밀번호를 걸어 둔 사람의 기록은 Siri 로 읽어 주지 않는다.
//
//  Apple 의 일기(journal) 스키마는 쓰지 않는다 — 그 틀은 목표 없이 쓰는 자유 일기 한 편인데,
//  모찌모의 기록은 언제나 목표 하나에 달린 대화의 결과라 모양이 맞지 않는다.
//
//  목표는 Spotlight 에도 싣는다. Siri 는 색인된 것만 찾는다. 누르면 그 목표 얘기로 앱이 열린다.
//  비밀번호를 걸어 둔 사람의 목표는 싣지 않는다 — 잠금을 건 이유가 남이 못 보게 하려는 것이다.
//

import AppIntents
import CoreSpotlight
import CoreTransferable
import Foundation
import SwiftData

// MARK: - 앱 화면으로 넘기는 요청

@MainActor @Observable
final class StepRouter {
    static let shared = StepRouter()
    /// 열어 달라는 목표. TodayView 가 그 목표로 바꾸고 비운다.
    var goalText: String?
    /// 메뉴 · 단축키로 고른 일. TodayView 가 하고 비운다.
    var command: AppCommand?
}

/// 아이패드 키보드 · 맥 메뉴에서 부르는 일.
enum AppCommand: Equatable {
    case talk, addGoal, goals, lookBack, records, settings
}

// MARK: - 인텐트가 쓰는 저장소

/// 인텐트에 넘기는 저장소. 앱이 켜질 때 저장소를 열지 못했으면 `container` 가 비어 있다.
///
/// `ModelContainer` 를 바로 `@Dependency` 로 넘기면, 저장소를 못 연 날에는 넘길 것이 없어
/// 인텐트가 의존성을 읽는 순간 앱이 죽는다. 비어 있을 수 있는 상자로 감싸 늘 넘긴다.
final class IntentStore: Sendable {
    let container: ModelContainer?
    /// 이번 실행이 임시(메모리) 저장소로 열렸다(→ StoreFallback). 남겨도 앱이 꺼지면 사라진다.
    let isTemporary: Bool

    init(container: ModelContainer?, isTemporary: Bool) {
        self.container = container
        self.isTemporary = isTemporary
    }

    /// 읽기용. 저장소가 없으면 사용자에게 보일 말로 던진다.
    func readable() throws -> ModelContainer {
        guard let container else { throw IntentStoreError.unavailable }
        return container
    }

    /// 쓰기용. 임시 저장소면 남겨도 사라지니, 남겼다고 답하지 않고 던진다.
    func writable() throws -> ModelContainer {
        guard let container, !isTemporary else { throw IntentStoreError.unavailable }
        return container
    }
}

/// Siri · 단축어에 그대로 읽히는 말.
enum IntentStoreError: Error, CustomLocalizedStringResourceConvertible {
    case unavailable
    case locked

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unavailable:
            LocalizedStringResource("지금은 기록을 저장할 수 없어요. 모찌모 앱을 열어 확인해 주세요.",
                                    comment: "Siri: the app's data store could not be opened, so nothing can be saved now")
        case .locked:
            LocalizedStringResource("암호로 잠가 둔 기록은 Siri로 읽어 드리지 않아요. 앱에서 확인해 주세요.",
                                    comment: "Siri: records are passcode-locked, so they are not read aloud")
        }
    }
}

/// 앱을 암호로 잠가 뒀는지(→ DataManager.savedPasscode). 잠갔으면 Siri 로 기록을 읽지 않는다.
enum PasscodeLock {
    static var isOn: Bool { (UserDefaults.standard.string(forKey: "savedPasscode") ?? "").count == 4 }
}

struct StepGoalEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("목표", comment: "Siri: one small goal")
    )
    static let defaultQuery = StepGoalQuery()

    let id: String
    let text: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(text)") }
}

extension StepGoalEntity: IndexedEntity {}

/// 단축어에서 글을 받는 동작으로 넘기면 목표 이름이 간다.
extension StepGoalEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.text)
    }
}

struct StepGoalQuery: EntityStringQuery {
    @Dependency private var store: IntentStore

    private func goals() throws -> [StepGoalEntity] { Self.goals(in: try store.readable()) }

    static func goals(in container: ModelContainer) -> [StepGoalEntity] {
        let all = (try? ModelContext(container).fetch(FetchDescriptor<SubGoalData>())) ?? []
        return all.compactMap { goal in
            guard let id = goal.id, let text = goal.goalText, !text.isEmpty else { return nil }
            return StepGoalEntity(id: id, text: text)
        }
    }

    /// 앱을 열 때 · 뒤로 보낼 때 Spotlight 의 목표를 새로 싣는다. 잠겨 있으면 지우기만 한다.
    static func reindex(_ container: ModelContainer, locked: Bool) async {
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: StepGoalEntity.self)
        guard !locked else { return }
        try? await index.indexAppEntities(goals(in: container))
        // Siri 문구의 '<목표>' 자리에 들어갈 이름을 지금 목표들로 바꾼다.
        MochimoShortcuts.updateAppShortcutParameters()
    }

    func entities(for identifiers: [String]) async throws -> [StepGoalEntity] {
        try goals().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [StepGoalEntity] {
        try goals().filter { $0.text.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [StepGoalEntity] { try goals() }
}

struct LogStepIntent: AppIntent {
    static let title = LocalizedStringResource("오늘 한 걸음 남기기", comment: "Siri: log today's step toward a goal")
    static let description = IntentDescription(
        LocalizedStringResource("오늘 목표를 디뎠는지 남깁니다.", comment: "Siri: log step description")
    )

    @Parameter(title: LocalizedStringResource("목표", comment: "Siri: goal parameter"),
               description: LocalizedStringResource("한 걸음을 남길 목표", comment: "Siri: goal parameter description"),
               requestValueDialog: IntentDialog(LocalizedStringResource("어떤 목표인가요?", comment: "Siri: ask which goal")))
    var goal: StepGoalEntity

    @Parameter(title: LocalizedStringResource("했어요", comment: "Siri: whether the goal was done today"),
               description: LocalizedStringResource("오늘 목표를 디뎠으면 켜고, 못 했으면 끕니다.", comment: "Siri: reached parameter description"),
               default: true)
    var reached: Bool

    @Parameter(title: LocalizedStringResource("있었던 일", comment: "Siri: what happened today (optional text)"),
               description: LocalizedStringResource("함께 남길 오늘 있었던 일", comment: "Siri: note parameter description"))
    var note: String?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$goal) 한 걸음 남기기") {
            \.$reached
            \.$note
        }
    }

    @Dependency private var store: IntentStore

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // 저장소를 못 열었거나 임시 저장소면 남겼다고 답하지 않는다 — 앱이 꺼지면 사라진다.
        let context = ModelContext(try store.writable())
        context.insert(JournalData(
            id: UUID().uuidString,
            date: Date(),
            hasDeleted: false,
            isGoalIn: reached,
            emotionValue: nil,
            emotionText: nil,
            review: note.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 },
            nextPlan: nil,
            isRebounded: false,
            purpose: nil,
            mainGoal: LifeGoalLink.lifeGoalTitle(forGoal: goal.text, in: context),
            subGoal: goal.text,
            linkedReboundId: nil,
            // 미해결 상태는 실패 기록에만 둔다(기존 스키마 규약).
            isResolved: reached ? nil : false,
            retryCount: nil
        ))
        try context.save()
        UsageReporting.logShot(isGoalIn: reached, resolvedRebound: false)
        return .result(dialog: reached
            ? IntentDialog(LocalizedStringResource("‘\(goal.text)’ 한 걸음 디뎠어요.", comment: "Siri: step done. Argument is the goal"))
            : IntentDialog(LocalizedStringResource("남겼어요. 헛디딘 날도 길의 일부예요. 앱에서 무엇이 막았는지 천천히 돌아봐요.", comment: "Siri: step missed, gentle")))
    }
}

/// 지난 기록에 적어 둔 '다음에 해볼 것'. 친구가 다음 대화에서 "그거 해 봤어?" 하고 묻는 그 말이다.
struct NextPlanIntent: AppIntent {
    static let title = LocalizedStringResource("다음에 해볼 것", comment: "Siri: what I planned to try next")
    static let description = IntentDescription(
        LocalizedStringResource("지난 기록에 적어 둔 ‘다음에 해볼 것’을 알려 줍니다.", comment: "Siri: next plan description")
    )

    @Parameter(title: LocalizedStringResource("목표", comment: "Siri: goal parameter"),
               description: LocalizedStringResource("비워 두면 가장 최근 기록", comment: "Siri: goal is optional, latest record otherwise"))
    var goal: StepGoalEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$goal) 다음에 해볼 것")
    }

    @Dependency private var store: IntentStore

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard !PasscodeLock.isOn else { throw IntentStoreError.locked }
        let journals = (try? ModelContext(try store.readable()).fetch(FetchDescriptor<JournalData>())) ?? []
        guard let found = Self.latestPlan(in: journals, goal: goal?.text) else {
            return .result(value: "", dialog: IntentDialog(LocalizedStringResource("아직 다음에 해볼 것을 적어 둔 기록이 없어요.", comment: "Siri: no next plan written yet")))
        }
        return .result(
            value: found.plan,
            dialog: IntentDialog(LocalizedStringResource("‘\(found.goal)’에서 다음에 해볼 건 이거예요. \(found.plan)", comment: "Siri: next plan. Arguments: goal, plan text"))
        )
    }

    /// 지운 기록은 빼고, 가장 최근에 '다음에 해볼 것' 을 적은 기록. `goal` 을 주면 그 목표(작은 · 큰 목표)의 기록만.
    static func latestPlan(in journals: [JournalData], goal: String?) -> (goal: String, plan: String)? {
        journals
            .filter { $0.isValidForDisplay }
            .filter { goal == nil || $0.subGoalUnwrapped == goal || $0.mainGoalUnwrapped == goal }
            .sorted { $0.dateUnwrapped > $1.dateUnwrapped }
            .lazy
            .compactMap { journal -> (String, String)? in
                guard let plan = journal.nextPlan?.trimmingCharacters(in: .whitespacesAndNewlines), !plan.isEmpty else { return nil }
                return (journal.subGoalUnwrapped, plan)
            }
            .first
    }
}

/// Spotlight 에서 목표를 누르면 그 목표 얘기로 앱이 열린다.
struct OpenGoalIntent: OpenIntent {
    static let title = LocalizedStringResource("목표 열기", comment: "Siri/Spotlight: open a goal")
    static let description = IntentDescription(
        LocalizedStringResource("그 목표에 대해 모찌모와 이야기합니다.", comment: "Siri: open goal description")
    )

    @Parameter(title: LocalizedStringResource("목표", comment: "Siri: goal parameter"),
               description: LocalizedStringResource("이야기할 목표", comment: "Siri: open goal parameter description"))
    var target: StepGoalEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        StepRouter.shared.goalText = target.text
        return .result()
    }
}

struct MochimoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogStepIntent(),
            phrases: ["Save my step for today in \(.applicationName)", "Log \(\.$goal) in \(.applicationName)", "Log today’s step in \(.applicationName)"],
            shortTitle: "Log Today’s Step",
            systemImageName: "figure.walk"
        )
        AppShortcut(
            intent: NextPlanIntent(),
            phrases: [
                "What’s my next step in \(.applicationName)",
                "What’s my next step for \(\.$goal) in \(.applicationName)",
                "What did I plan to try next in \(.applicationName)"
            ],
            shortTitle: "Next Step",
            systemImageName: "arrow.turn.down.right"
        )
    }
}
