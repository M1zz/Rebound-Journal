//
//  RootView.swift
//  Mochimo
//
//  새 진입점. 화면은 `TodayView`로 갈아끼웠지만, 기존 앱이 하던 두 가지 일은
//  그대로 남겨야 한다.
//
//   1. CoreData → SwiftData 이관. 예전 버전에서 쓴 기록이 여기서 넘어온다.
//   2. 비밀번호 잠금. 막힌 얘기를 적어두는 앱이라 이건 오히려 더 중요하다.
//

import SwiftUI
import SwiftData
import LeeoKit

struct RootView: View {

    @EnvironmentObject var manager: DataManager
    @Environment(\.modelContext) private var modelContext
    @Environment(\.managedObjectContext) private var coreDataContext
    @Environment(\.scenePhase) private var scenePhase

    @Query private var journals: [JournalData]
    @Query private var subGoals: [SubGoalData]

    /// 첫 실행 안내를 본 적이 있는지. 한 번 보면(건너뛰어도) 다시 띄우지 않는다.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showsOnboarding = false
    @State private var onboardingExit: OnboardingView.Exit?

    var body: some View {
        TodayView()
            .coverScreen(item: $manager.fullScreenMode) { mode in
                switch mode {
                case .passcodeView:
                    PasscodeView()
                        .environmentObject(manager)
                        .foldConfined()
                case .setupPasscodeView:
                    PasscodeView(setupMode: true)
                        .environmentObject(manager)
                        .foldConfined()
                }
            }
            .coverScreen(isPresented: $showsOnboarding, onDismiss: afterOnboarding) {
                OnboardingView { exit in
                    onboardingExit = exit
                    hasSeenOnboarding = true
                    showsOnboarding = false
                }
                .arabicLayout()
                .interactiveDismissDisabled()
            }
            // 이전 기록이 iCloud 에서 늦게 내려오면 쓰던 사람이다 — 안내를 거둔다.
            .onChange(of: journals.isEmpty && subGoals.isEmpty) { _, empty in
                guard !empty, showsOnboarding, !Self.forceOnboarding else { return }
                hasSeenOnboarding = true
                showsOnboarding = false
            }
            .onAppear {
                if manager.savedPasscode.count == 4 && !manager.didEnterCorrectPasscode {
                    manager.fullScreenMode = .passcodeView
                }
                manager.migrateCoreDataToSwiftData(
                    nsContext: coreDataContext,
                    modelContext: modelContext
                )
                // 켜 둔 알림이 실제로 걸려 있는지 본다 (→ DataManager.repairDailyReminderIfNeeded).
                manager.repairDailyReminderIfNeeded()
                // 조약돌 목소리로 쓸 소리 알갱이를 미리 만들어 둔다.
                // 첫 말풍선이 찍히기 전에 준비돼 있어야 첫 마디부터 소리가 난다.
                PebbleVoice.shared.prepare()
                // FeedbackHub 사용 통계 스냅샷 (LeeoKit 이 12시간 간격으로 스로틀)
                UsageReporting.reportSnapshot(journals: journals, subGoals: subGoals)
            }
            // Siri · Spotlight 가 목표를 찾게 한다 (→ StepIntents.swift)
            .task {
                decideOnboarding()
                await reindexGoals()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { Task { await reindexGoals() } }
            }
    }

    /// 처음 연 사람에게만 안내를 띄운다. 이관(onAppear)이 끝난 뒤에 부르므로 예전 기록이 있으면 여기서 보인다.
    private func decideOnboarding() {
        if Self.forceOnboarding { showsOnboarding = true; return }
        guard !hasSeenOnboarding else { return }
        #if DEBUG
        if ScreenshotMode.isActive { return }
        #endif
        // 기록 · 목표 · 암호가 있으면 쓰던 사람이다. 안내 없이 지나가고 다시 묻지 않는다.
        guard journals.isEmpty, subGoals.isEmpty, manager.savedPasscode.isEmpty else {
            hasSeenOnboarding = true
            return
        }
        showsOnboarding = true
    }

    /// 확인 · 스크린샷용: 실행 인자 `-ForceOnboarding` 이면 쓰던 사람이어도 안내를 띄운다. 출시 빌드에서는 늘 거짓.
    private static var forceOnboarding: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ForceOnboarding")
        #else
        false
        #endif
    }

    /// 덮개가 다 내려간 뒤에 목표 적기를 연다. 내려가는 중에 시트를 띄우면 뜨지 않는다.
    private func afterOnboarding() {
        if onboardingExit == .addGoal { StepRouter.shared.command = .addGoal }
        onboardingExit = nil
    }

    private func reindexGoals() async {
        await StepGoalQuery.reindex(modelContext.container, locked: manager.savedPasscode.count == 4)
    }
}
