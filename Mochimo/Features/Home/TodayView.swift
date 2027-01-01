//
//  TodayView.swift
//  Mochimo
//
//  첫 화면. 조약돌과 나누는 대화만 둔다.
//
//  목록도, 달력도, 통계도 여기 없다. 열자마자 그런 게 보이면 대화가 아니라
//  대시보드가 되고, 사용자는 읽을 거리부터 훑게 된다. 이 앱에서 먼저 일어나야
//  하는 일은 조약돌이 말을 거는 것이다.
//
//  대화도 여기서 한다. "이야기하기"를 누르면 다른 화면이 뜨지 않고 이 자리에서
//  말이 이어진다. 끝나면 무엇이 남았는지 보여주고, "마칠게요"를 누르면 인사로 돌아온다.
//
//  조약돌 아래에는 이번 주 징검다리를 작게 둔다. 숫자는 없고 돌의 밝기만 있다.
//  대화를 마치면 오늘 돌이 켜지는 게 여기서 바로 보인다.
//
//  지나온 기록은 `LookBackView`에 모아 두고 보고 싶을 때 찾아가게 했다.
//  거기서 목표를 고르면 화면이 닫히고 조약돌이 그 목표 얘기를 시작한다.
//
//  화면에 "실패", "슛", "골인", "리바운드"라는 낱말이 없다 (§4).
//

import SwiftUI
import SwiftData
import TipKit
import WidgetKit
import LeeoKit

struct TodayView: View {

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var manager: DataManager
    @Environment(\.pebbleSkin) private var skin
    @Environment(\.pebbleBuddy) private var buddy
    @Environment(\.foldLayout) private var fold
    @Query private var journals: [JournalData]
    @Query private var goals: [SubGoalData]

    /// 지금 이어지고 있는 대화. 있으면 홈 인사 대신 대화가 이 자리를 차지한다.
    @State private var conversation: GoalObservation?
    /// 대화 위에 남겨 둘, 홈에서 이미 오간 말.
    @State private var conversationPreface: [ConversationEngine.Utterance] = []
    /// '말로 남기기' 위젯으로 들어왔다. 답할 차례마다 마이크가 먼저 켜진다.
    @State private var listensFirst = false
    @State private var isAddingGoal = false
    @State private var isShowingSettings = false
    #if DEBUG
    @State private var isShowingGiftReview = false
    #endif
    @State private var isLookingBack = false
    @State private var isShowingAllRecords = false
    /// 남긴 것들을 열 때 먼저 보여 줄 날. 모찌모가 꺼낸 기록의 날이다.
    @State private var recordsFocusDay: Date?
    @State private var isShowingGoals = false
    /// 꿈을 찾아서가 옮겨 보낸 것. 있으면 가져올지 묻는다 (→ DreamImport.swift).
    @State private var dreamTransfer: DreamTransfer?
    /// 꿈을 찾아서에서 온 파일을 읽지 못했다는 알림.
    @State private var isShowingUnreadableDreams = false
    @MainActor private static var didReportUnreadableDreams = false
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var isShowingDebugPaywall = false
    #endif
    @State private var isShowingSalePaywall = false

    /// 지금 조약돌이 얘기하는 목표. nil이면 앱이 알아서 고른다.
    ///
    /// 고르는 행위 자체는 "실패했다"는 선언이 아니다. 무엇에 대해 얘기할지만
    /// 정하는 것이고, 관찰은 여전히 조약돌이 먼저 한다 (§5-A).
    @State private var selectedGoal: String?

    /// "이건 그만 물어봐요"를 누른 목표. 확인을 받으면 목록에서 뺀다.
    @State private var releasing: SubGoalData?

    /// 조약돌이 지금까지 건넨 말들. 답하면 뒤에 이어 붙는다.
    @State private var greeting: [GreetingLine] = []
    /// 이미 찍어서 보여준 인사말. 설정을 다녀와도 다시 타이핑하지 않는다.
    @State private var shownGreetings: Set<UUID> = []
    /// 지금 답을 기다리는 물음. 답하면 비운다.
    @State private var followUp: FollowUp?

    /// 말투. 문구는 `SpeechStyle.current`가 알아서 읽어가지만, **바뀌었다는 걸
    /// 화면이 알아야** 이미 찍어 놓은 말풍선을 다시 쓸 수 있다.
    @AppStorage(SpeechStyle.storageKey) private var speechStyle = SpeechStyle.formal.rawValue

    private let speechStyleTip = SpeechStyleTip()

    private var observation: GoalObservation {
        if let selectedGoal {
            ProgressObserver.observation(for: selectedGoal, journals: journals)
        } else {
            ProgressObserver.primaryObservation(goals: goals, journals: journals)
        }
    }

    /// 조용한 날 꺼낼 지난 기록 하나. 물을 것이 있는 날에는 꺼내지 않는다.
    private var keepsake: Keepsake? {
        guard selectedGoal == nil, case .quiet = observation.kind else { return nil }
        return ProgressObserver.keepsake(journals: journals)
    }

    /// 창이 넓다(아이패드 · 맥). 대화 옆에 지나온 길을 늘 세워 둔다.
    @State private var isWide = false

    /// 지나온 길이 옆 판에 이미 서 있는지. 그러면 여는 단추가 필요 없다.
    private var showsLookBeside: Bool { fold.isUnfolded || isWide }

    var body: some View {
        // 아이폰 듀오를 펴면 접힌 선 아래(가로면 왼쪽)에 조약돌과의 대화, 위(오른쪽)에 지나온 길이 선다.
        // 아이패드 · 맥처럼 창이 넓으면 대화 오른쪽에 지나온 길을 세운다.
        // 대화 판은 늘 같은 자리에 둔다. 창 폭이 바뀔 때 다른 뷰가 되면 하던 대화가 처음부터 다시 시작된다.
        FoldSplitView {
            HStack(spacing: 0) {
                todayStack
                    // 너무 넓으면 말풍선이 한 줄로 늘어져 읽기 어렵다.
                    .frame(maxWidth: isWide && !fold.isUnfolded ? 560 : .infinity)
                if isWide && !fold.isUnfolded {
                    Rectangle()
                        .fill(PebbleTheme.hairline)
                        .frame(width: 1)
                        .ignoresSafeArea()
                    lookBeside
                }
            }
        } result: {
            lookBeside
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.wideWidth } action: { isWide = $0 }
    }

    /// 이만큼 넓으면 두 판으로 나눈다. 아이패드 세로(820)는 나누고, 화면 분할로 좁아지면 한 판.
    private static let wideWidth: CGFloat = 760

    private var lookBeside: some View {
        LookBackView(showsClose: false, onPickGoal: choose(goal:))
            .environment(\.foldLayout, .single)
    }

    private var todayStack: some View {
        NavigationStack {
            ZStack {
                PebbleTheme.canvas.ignoresSafeArea()

                // 조약돌은 스크롤 밖에 둔다. 대화 상대가 화면에서 밀려 나가면
                // 혼잣말하는 화면이 된다. 말풍선만 그 아래에서 흐른다.
                if let conversation {
                    ConversationView(
                        observation: conversation,
                        journals: journals,
                        preface: conversationPreface,
                        listensFirst: listensFirst,
                        onFinish: endConversation
                    )
                    .id(conversation.id)
                    .transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        companionArea
                        weekArea
                            .padding(.top, 12)
                            .padding(.bottom, 28)
                        tipArea
                        conversationArea
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: conversation?.id)
            .onOpenURL(perform: enter(from:))
            // 할인 기간이면 앱을 연 뒤 한 번 할인 배너를 띄운다. 단추는 프로 요금제를 연다 (LeeoKit).
            .leeoSaleBanner { isShowingSalePaywall = true }
            .proPaywall(isPresented: $isShowingSalePaywall)
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { checkDreamTransfer() }
            }
            // Spotlight · Siri 에서 목표를 눌러 들어왔을 때 (→ StepIntents.swift)
            .onChange(of: StepRouter.shared.goalText, initial: true) { _, text in
                guard let text else { return }
                selectedGoal = text
                StepRouter.shared.goalText = nil
            }
            // 메뉴 · 키보드 단축키 (→ AppCommands.swift)
            .onChange(of: StepRouter.shared.command) { _, command in
                guard let command else { return }
                StepRouter.shared.command = nil
                run(command)
            }
            #if DEBUG
            // 확인·스크린샷용: 실행 인자 `-debug.open settings|addGoal|lookBack|records|goals|paywall`
            .task { openDebugScreen() }
            .proPaywall(isPresented: $isShowingDebugPaywall)
            #endif
            // 첫 화면에 앱 이름을 적지 않는다. 맥에서는 창 제목이라 그대로 둔다.
            #if os(macOS)
            .navigationTitle("모찌모")
            #else
            .navigationTitle("")
            #endif
            .inlineNavigationTitle()
            .toolbar { toolbarItems }
            .navigationBarBackground(PebbleTheme.canvas)
        }
        // 조약돌이 꺼낸 얘기를 그만 듣고 싶을 때. 처음에 아무렇게나 적은 목표에
        // 매일 붙잡히지 않게 한다. 지우고 나면 조약돌이 다른 얘기를 고른다.
        .releaseGoalDialog($releasing) {
            selectedGoal = nil
            resetGreeting()
        }
        .sheet(isPresented: $isAddingGoal, onDismiss: resetGreeting) {
            AddGoalView()
                .arabicLayout()
        }
        .sheet(isPresented: $isLookingBack) {
            LookBackView(onPickGoal: choose(goal:))
                .arabicLayout()
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
                .arabicLayout()
                #if os(macOS)
                // 맥의 시트는 내용 크기를 따르는데 목록은 제 높이가 없다. 정해 주지 않으면 제목과 닫기만 남고 접힌다.
                .frame(width: 520, height: 640)
                #endif
        }
        .sheet(isPresented: $isShowingAllRecords, onDismiss: { recordsFocusDay = nil }) {
            AllRecordsView(focusDay: recordsFocusDay)
                .arabicLayout()
        }
        #if DEBUG
        .sheet(isPresented: $isShowingGiftReview) {
            GiftReviewShot()
        }
        #endif
        .sheet(isPresented: $isShowingGoals) {
            GoalsView(onTalk: choose(goal:))
                .arabicLayout()
        }
        .sheet(isPresented: Binding(
            get: { dreamTransfer != nil },
            set: { if !$0 { dreamTransfer = nil } }
        )) {
            if let dreamTransfer {
                DreamImportSheet(transfer: dreamTransfer) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { isShowingGoals = true }
                }
                .arabicLayout()
            }
        }
        .alert("꿈을 찾아서에서 온 파일을 읽지 못했어요", isPresented: $isShowingUnreadableDreams) {
        } message: {
            Text("파일은 그대로 두었어요. 두 앱을 모두 최신으로 올린 뒤, 꿈을 찾아서에서 다시 옮겨 주세요.")
        }
        #if DEBUG
        .task { await openScreenshotScene() }
        .onReceive(NotificationCenter.default.publisher(for: MochiDemo.step)) { note in
            switch note.object as? String {
            case "talk":
                conversationPreface = []
                conversation = observation
            case "lookBack":
                endConversation()
                isLookingBack = true
            default: break
            }
        }
        #endif
    }

    #if DEBUG
    /// `-shot <화면>` 으로 켜면 그 화면을 연다 (→ ScreenshotMode.swift).
    private func openScreenshotScene() async {
        guard let scene = ScreenshotMode.scene, scene != "home" else { return }
        if scene == "demo" { MochiDemo.start(); return }
        try? await Task.sleep(for: .seconds(1))
        switch scene {
        case "conversation", "writing":
            // 스크린샷은 대화만 담는다. 홈 인사가 위에 붙으면 다른 목표 얘기가 섞일 수 있다.
            conversationPreface = []
            conversation = observation
        case "lookBack": isLookingBack = true
        case "records": isShowingAllRecords = true
        case "addGoal": isAddingGoal = true
        case "settings": isShowingSettings = true
        // 선물 상품의 심사 이미지 — 결제 없이 선물 화면을 그대로 그린다.
        case "gift": isShowingGiftReview = true
        default: break
        }
    }
    #endif

    // MARK: - 조약돌

    private var companionArea: some View {
        InteractivePebble(mood: observation.pebbleMood, size: 140)
            .padding(.top, 20)
    }

    // MARK: - 이번 주

    /// 조약돌 아래의 작은 징검다리. 누르면 '지나온 길'로 간다.
    /// 지나온 길이 옆 판에 서 있으면 같은 주의 돌이 거기 이미 있으니 그리지 않는다.
    @ViewBuilder
    private var weekArea: some View {
        if !isFirstMeeting && !showsLookBeside {
            Button {
                isLookingBack = true
            } label: {
                VStack(spacing: 10) {
                    WeekStoneStrip(days: WeekStones.thisWeek(journals: journals))
                        .frame(maxWidth: 340)
                    Text(String(localized: "이번 주"))
                        .font(PebbleTheme.label(13))
                        .foregroundStyle(PebbleTheme.inkSoft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("지나온 길을 열어요"))
        }
    }

    // MARK: - 안내

    /// 말투 안내. 메뉴 단추에 말풍선으로 띄우면 iOS 26 에서 배경 없이 그려져
    /// 조약돌 위에 글자만 겹쳤다. 그래서 화면 안의 카드로 두고, 설정으로 바로
    /// 가는 단추를 붙인다. 안내만 읽고 어디로 가야 할지 모르면 광고가 된다.
    private var tipArea: some View {
        TipView(speechStyleTip) { action in
            guard action.id == SpeechStyleTip.openSettings else { return }
            speechStyleTip.invalidate(reason: .actionPerformed)
            isShowingSettings = true
        }
        .tipBackground(PebbleTheme.surface)
        // 시스템 초록이 아니라 앱의 색으로. 혼자 다른 색이면 광고처럼 보인다.
        .tint(PebbleTheme.key)
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
    }

    // MARK: - 대화 잇기

    /// 홈 인사에서 대화로 넘어간다. 지금까지 오간 말을 위에 남겨 이어 붙인다.
    private func startConversation(_ observation: GoalObservation, answered: String?) {
        var preface = greeting.map { ConversationEngine.Utterance(speaker: .pebble, text: $0.text) }
        if let answered {
            preface.append(ConversationEngine.Utterance(speaker: .user, text: answered))
        }
        conversationPreface = preface
        conversation = observation
    }

    /// 내가 고른 목표로 바로 얘기를 연다.
    ///
    /// 고르고 나서 조약돌이 다시 인사하고 단추를 한 번 더 누르게 하면, 이미 정한
    /// 얘기를 두 번 고르는 셈이다. 대화 중이면(펼친 화면의 옆 판) 지금 대화는 두고
    /// 다음 인사의 주제만 바꾼다.
    private func choose(goal: String) {
        guard conversation == nil else {
            selectedGoal = goal
            return
        }
        startConversation(ProgressObserver.observation(for: goal, journals: journals), answered: goal)
    }

    /// 조약돌이 꺼낸 얘기 말고 고를 수 있는 목표들. 물음에 답하는 중에는 두지 않는다.
    private var otherTopics: [String] {
        guard followUp == nil, !isFirstMeeting else { return [] }
        let current = observation.goal
        return goals
            .sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
            .compactMap(\.goalText)
            .filter { !$0.isEmpty && $0 != current }
    }

    /// 메뉴나 단축키로 고른 일. 대화 중에는 다른 데로 가는 문을 닫아 둔다 (도구 모음과 같다).
    private func run(_ command: AppCommand) {
        guard conversation == nil else { return }
        switch command {
        case .talk:
            if observation.invitesConversation {
                startConversation(observation, answered: nil)
            } else if let goal = goals.compactMap(\.goalText).first(where: { !$0.isEmpty }) {
                choose(goal: goal)
            } else {
                isAddingGoal = true
            }
        case .addGoal: isAddingGoal = true
        case .goals: isShowingGoals = true
        case .lookBack: if !showsLookBeside { isLookingBack = true }
        case .records: isShowingAllRecords = true
        case .settings: isShowingSettings = true
        }
    }

    private func endConversation() {
        conversation = nil
        conversationPreface = []
        listensFirst = false
        // 대화가 끝나면 선택을 놓는다. 다음에 열었을 때 조약돌이 다시 스스로
        // 고르게 두어야, 사용자가 고른 목표에 계속 매여 있지 않는다.
        selectedGoal = nil
        resetGreeting()
        // 조약돌이 말하는 걸 한 번 겪었다. 이제 "말투를 바꿀 수 있다"는
        // 안내가 뜻을 갖는다.
        Task { await SpeechStyleTip.conversationFinished.donate() }
        UsageReporting.logConversationFinished()
    }

    // MARK: - 대화

    /// §5-A. 앱이 먼저, 중립적으로 말한다. 사용자는 아무것도 선언하지 않아도 된다.
    ///
    /// 매듭짓지 못한 기록이 있으면 그것부터 묻고, 없으면 오늘 상태를 전한다.
    private var conversationArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    GreetingView(
                        lines: greeting,
                        choices: choices,
                        onSelect: handle(choice:),
                        topics: otherTopics,
                        onTopic: choose(goal:),
                        onNewTopic: isFirstMeeting || followUp != nil ? nil : { isAddingGoal = true },
                        // 글자가 늘어나는 동안에도 따라 내려간다. 새 말이 시작할 때만
                        // 맞추면 긴 말풍선이 자라면서 화면 아래로 빠져나간다.
                        onProgress: { scrollToLatest(proxy, animated: false) },
                        shown: $shownGreetings
                    )
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomAnchor)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 48)
            }
            .scrollIndicators(.hidden)
            .conversationScrollEdge()
            // 위에 붙여 둔다. 아래에 붙이면 대화가 한두 마디일 때 조약돌과
            // 첫 말풍선 사이가 통째로 빈다.
            .onAppear {
                buildGreetingIfNeeded()
                // 인사를 만드는 쪽에 두지 않는다. 그쪽은 처음 만나는 자리에서
                // 일찍 빠져나가고, 그러면 아직 아무것도 없는 사람의 홈 화면에만
                // 조약돌이 나타나지 않는다. 가장 필요한 사람에게 없는 셈이다.
                publishToWidget()
            }
            // 기록이 바뀌면 관찰도 바뀐다. 홈 화면의 조약돌도 같이 따라와야
            // 어제 얘기를 오늘까지 하고 있지 않는다.
            .onChange(of: journals.count) { _, _ in publishToWidget() }
            .onChange(of: goals.count) { _, _ in publishToWidget() }
            .onChange(of: speechStyle) { _, _ in publishToWidget() }
            .onChange(of: skin) { _, _ in publishToWidget() }
            .onChange(of: greeting.count) { _, _ in scrollToLatest(proxy, animated: true) }
            // 목표가 바뀌면 주제가 바뀐다. 다시 찍어서 바뀌었다는 걸 눈에 보이게 한다.
            .onChange(of: selectedGoal) { _, _ in rebuildForSelection() }
            // '내 목표'에서 내려놓거나 이름을 고쳤으면 옛 이름으로 더 묻지 않는다.
            .onChange(of: Set(goals.compactMap(\.goalText))) { _, texts in
                if let selectedGoal, !texts.contains(selectedGoal) { self.selectedGoal = nil }
                resetGreeting()
            }
            // 말투가 바뀌면 처음부터 다시 인사한다.
            //
            // 이미 나온 말풍선의 글자만 조용히 갈아끼울 수도 있지만, 그러면
            // 방금 읽은 문장이 눈앞에서 다른 문장으로 바뀐다. 다시 인사하게
            // 두는 편이 낫다. 바뀐 말투를 곧바로 들려주는 자리도 되고,
            // 되돌리고 싶으면 그 자리에서 판단할 수 있다.
            .onChange(of: speechStyle) { _, _ in resetGreeting() }
        }
    }

    private static let bottomAnchor = "bottom"

    /// 마지막 말이 화면에 남도록 맞춘다.
    ///
    /// 내용이 화면보다 짧으면 스크롤할 것이 없어 아무 일도 일어나지 않는다.
    /// 그래서 말이 적을 때는 조약돌 바로 아래에 붙어 있고, 길어질 때만 따라간다.
    private func scrollToLatest(_ proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.easeOut(duration: 0.28)) {
                proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
        }
    }

    /// 아직 아무 기록도 목표도 없는 상태. 조약돌과 처음 만나는 자리다.
    private var isFirstMeeting: Bool {
        goals.isEmpty && journals.isEmpty
    }

    /// 지금 할 수 있는 답들.
    private var choices: [ReplyChoice] {
        if followUp != nil {
            // 됐다/안 됐다로만 물으면 실제 상태가 안 담긴다. 안 된 이유가
            // 하나가 아니라서다 — 잊은 것과 미루는 것은 다른 얘기다.
            return [
                ReplyChoice(id: "done", label: Phrasing.say("했어요, 기록만 못 했고요", "했어, 기록만 못 했고")),
                ReplyChoice(id: "forgot", label: Phrasing.say("잊고 있었어요", "잊고 있었어")),
                ReplyChoice(id: "postponed", label: Phrasing.say("자꾸 미루게 돼요", "자꾸 미루게 돼")),
                ReplyChoice(id: "later", label: Phrasing.say("지금은 그냥 둘래요", "지금은 그냥 둘래"))
            ]
        }
        if isFirstMeeting {
            // "나중에요"를 따로 두지 않는다. 눌러도 조약돌이 한마디 하고 끝이라
            // 아무 일도 일어나지 않는 장식이 된다. 안 누르는 것이 이미 나중이다.
            return [ReplyChoice(id: "start", label: Phrasing.say("적어볼게요", "적어볼게"), isPrimary: true)]
        }
        if let invitation = observation.invitation {
            var replies = [ReplyChoice(id: "talk", label: invitation, isPrimary: true)]
            // 아직 못 한 얘기에만 둔다. 해낸 날에 "그만 물어봐요"는 어울리지 않는다.
            if case .reached = observation.kind {} else if observation.goal != nil {
                replies.append(ReplyChoice(id: "release", label: Phrasing.say("이건 그만 물어봐요", "이건 그만 물어봐")))
            }
            return replies
        }
        if case .noGoalYet = observation.kind {
            return [ReplyChoice(id: "addGoal", label: String(localized: "목표 하나 적어두기"), isPrimary: true)]
        }
        if let keepsake {
            // 꺼낸 말이 어느 날 것인지 보러 갈 수 있다. 안 눌러도 된다.
            let label = keepsake.day == nil
                ? Phrasing.say("남긴 것들 볼래요", "남긴 것들 볼래")
                : Phrasing.say("그날 기록 볼래요", "그날 기록 볼래")
            return [ReplyChoice(id: "keepsake", label: label)]
        }
        return []
    }

    // MARK: - 위젯

    /// 홈 화면의 조약돌이 지금 무슨 말을 걸지 적어 둔다.
    ///
    /// 문장을 여기서 만드는 이유는 `PebbleSnapshot`에 적어 뒀다 — 관찰하는 곳이
    /// 둘이면 앱과 위젯이 서로 다른 말을 하게 된다.
    ///
    /// 관찰 문장이 있으면 그걸 그대로 옮긴다. 위젯용으로 따로 짧게 줄이지 않는다.
    /// 홈 화면에서 본 말과 앱을 열었을 때의 첫마디가 같아야 이어진 것으로 읽힌다.
    private func publishToWidget() {
        let current = observation
        let snapshot = PebbleSnapshot(
            line: current.headline,
            action: Phrasing.say("오늘 남기러 가기", "오늘 남기러 가자"),
            mood: current.pebbleMood,
            updatedAt: Date(),
            skin: skin,
            buddy: buddy
        )
        PebbleSnapshot.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        // 알림도 지금 얘기하는 목표를 부른다. 없으면 가장 최근에 적은 목표.
        let newest = goals.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }?.goalText
        manager.setReminderGoal(current.goal ?? newest)
    }

    /// 위젯을 눌러 들어왔을 때.
    ///
    /// 홈 화면에서 "남기러 가기"를 눌렀는데 앱이 인사만 하고 가만히 있으면
    /// 한 번 더 눌러야 한다. 누른 사람은 이미 남길 마음으로 들어온 것이니
    /// 바로 그 자리로 데려간다.
    private func checkDreamTransfer() {
        #if DEBUG
        if ScreenshotMode.isActive { return }
        #endif
        guard dreamTransfer == nil, conversation == nil else { return }
        #if DEBUG
        // 확인용: `-debug.importDreams YES` 면 묻지 않고 가져온다.
        if UserDefaults.standard.bool(forKey: "debug.importDreams"), let transfer = DreamImport.pending() {
            if DreamImport.run(transfer, into: modelContext) != nil { DreamImport.discardAfterImport() }
            return
        }
        #endif
        Task {
            let pending = await DreamImport.pendingInBackground()
            // 읽는 사이 대화가 열렸거나 이미 묻고 있으면 끼어들지 않는다.
            guard dreamTransfer == nil, conversation == nil else { return }
            switch pending {
            case .transfer(let transfer):
                dreamTransfer = transfer
            case .unreadable:
                // 앞으로 올 때마다 다시 읽으니, 이번 실행에 한 번만 알린다.
                guard !Self.didReportUnreadableDreams else { return }
                Self.didReportUnreadableDreams = true
                isShowingUnreadableDreams = true
            case nil:
                break
            }
        }
    }

    private func enter(from url: URL) {
        // 꿈을 찾아서의 '모찌모로 옮기기' 가 연다. 파일은 이미 App Group 에 와 있다.
        if url.host() == "import-dreams" {
            checkDreamTransfer()
            return
        }
        guard PebbleLink.isRecord(url) else { return }
        listensFirst = PebbleLink.wantsVoice(url)
        if observation.invitesConversation {
            guard conversation == nil else { return }
            startConversation(observation, answered: nil)
        } else {
            // 아직 향하는 곳이 없으면 적을 것부터 정해야 한다.
            isAddingGoal = true
        }
    }

    private func handle(choice: ReplyChoice) {
        switch choice.id {
        case "done": handle(answer: .done)
        case "forgot": handle(answer: .forgot)
        case "postponed": handle(answer: .postponed, label: choice.label)
        case "later": handle(answer: .later)
        case "start", "addGoal": isAddingGoal = true
        case "keepsake":
            recordsFocusDay = keepsake?.day
            isShowingAllRecords = true
        case "release":
            releasing = goals.first { $0.goalText == observation.goal }
        default: startConversation(observation, answered: choice.label)
        }
    }

    /// 인사말은 상태로 들고 간다.
    ///
    /// 매번 다시 계산하면 답한 순간 질문 말풍선이 목록에서 빠져 화면에서 사라진다.
    /// 방금 나눈 말이 없어지면 대화가 아니라 공지처럼 읽힌다.
    private func buildGreetingIfNeeded() {
        guard greeting.isEmpty else { return }

        // 처음 만나는 자리에서는 관찰부터 들이밀지 않고 인사부터 한다.
        guard !isFirstMeeting else {
            greeting = HomeGreeting.introduction()
            return
        }

        let pending = selectedGoal == nil
            ? ProgressObserver.unresolved(journals: journals, goals: goals)
            : nil
        followUp = pending.flatMap { HomeGreeting.followUp(for: $0) }
        greeting = HomeGreeting.lines(
            observation: observation,
            followUp: followUp,
            goalCount: goals.count,
            keepsake: keepsake
        )
    }

    private func rebuildForSelection() {
        followUp = nil
        shownGreetings = []
        greeting = HomeGreeting.lines(
            observation: observation,
            followUp: nil,
            goalCount: goals.count
        )
    }

    /// 기록이 바뀌었으니 처음부터 다시 말을 걸게 한다.
    private func resetGreeting() {
        greeting = []
        shownGreetings = []
        followUp = nil
        buildGreetingIfNeeded()
    }

    // MARK: - 매듭짓기

    /// 매듭짓지 못한 기록에 대한 답을 처리한다.
    ///
    /// "해냈어요"는 그 기록을 닫고 성공으로 남긴다. 스키마에 있던
    /// `isResolved`/`linkedReboundId`가 여기서 처음으로 쓰인다 — 막힌 기록과
    /// 그걸 넘어선 기록이 이어져야 나중에 "그때 이렇게 넘겼다"를 꺼낼 수 있다.
    private func handle(answer: FollowUp.Answer, label: String? = nil) {
        guard let pending = followUp else { return }
        followUp = nil

        // 답을 들었으면 그 물음은 끝난다. 내일 같은 걸 또 묻지 않는다.
        if let asked = journals.first(where: { $0.id == pending.journalID }) {
            if answer == .later {
                ProgressObserver.postponeFollowUp(asked)
            } else {
                ProgressObserver.closeFollowUp(asked)
            }
        }

        switch answer {
        case .done:
            resolve(pending)
            answerBack(HomeGreeting.reply(to: answer, goal: pending.goal), thenTellToday: true)

        case .forgot:
            // 잊은 건 캐물을 게 없다. 의지가 아니라 눈에 띄지 않았던 문제라
            // 여기서 실패 분석으로 끌고 들어가면 없는 잘못을 만드는 셈이 된다.
            answerBack(HomeGreeting.reply(to: answer, goal: pending.goal), thenTellToday: true)

        case .postponed:
            // 자꾸 미뤄진다는 건 그 일이 아직 크다는 뜻이다. 여기가 §6의
            // 쪼개기가 필요한 자리라 대화로 넘긴다.
            // 재도전하라고 말하지는 않는다. 얘기할 자리만 연다 (§4).
            startConversation(
                GoalObservation(kind: .notReached(goal: pending.goal, daysAgo: ProgressObserver.quietDays)),
                answered: label
            )

        case .later:
            answerBack(HomeGreeting.reply(to: answer, goal: pending.goal), thenTellToday: false)
        }
    }

    /// 조약돌의 대답을 이어 붙인다. 물음만 있고 답이 없으면 대화가 끊긴 것처럼 남는다.
    private func answerBack(_ reply: String, thenTellToday: Bool) {
        greeting.append(GreetingLine(text: reply))
        guard thenTellToday else { return }
        // 매듭이 지어졌으니 이제 오늘 얘기를 한다.
        greeting.append(contentsOf: HomeGreeting.lines(
            observation: observation,
            followUp: nil,
            goalCount: goals.count,
            keepsake: keepsake
        ))
    }

    private func resolve(_ followUp: FollowUp) {
        guard let blocked = journals.first(where: { $0.id == followUp.journalID }) else { return }

        blocked.isResolved = true
        blocked.resolvedDate = Date()
        UsageReporting.log(.reboundResolved)

        // 넘어선 기록을 따로 남긴다. 막힌 기록을 성공으로 덮어쓰면 그때 무엇이
        // 막혔는지가 사라져서, 다음에 같은 데서 막혔을 때 꺼낼 게 없어진다.
        modelContext.insert(
            JournalData(
                id: UUID().uuidString,
                date: Date(),
                hasDeleted: false,
                isGoalIn: true,
                emotionValue: nil,
                emotionText: nil,
                review: nil,
                nextPlan: nil,
                isRebounded: true,
                purpose: nil,
                mainGoal: blocked.mainGoal,
                subGoal: followUp.goal,
                linkedReboundId: followUp.journalID,
                isResolved: nil,
                retryCount: nil
            )
        )
        // 막힌 기록을 닫은 것과 넘어선 기록이 짝으로 남아야 한다. 한 번에 내린다.
        modelContext.saveNow()
    }

    // MARK: - 도구 모음

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        // 대화 중에는 다른 데로 가는 문을 닫아 둔다. 대화 위에 시트가 겹치면 어디에
        // 있는지 헷갈린다. 멈추고 싶으면 대화 안의 "여기까지"가 있다.
        if conversation == nil {
            navigationItems
        }
    }

    @ToolbarContentBuilder
    private var navigationItems: some ToolbarContent {
        ToolbarItem(placement: .trailingBar) {
            Menu {
                // 지금 향하는 곳들을 보고 이름을 고치거나 내려놓는 자리.
                Button {
                    isShowingGoals = true
                } label: {
                    Label("내 목표", systemImage: "flag")
                }
                // 정리되지 않은 원본. "지금까지 뭘 적었지?"를 훑는 자리다.
                Button {
                    isShowingAllRecords = true
                } label: {
                    Label("남긴 것들", systemImage: "list.bullet")
                }
                // 소리·진동 켜고 끄기는 설정 화면에 있다. 메뉴에도 두면
                // 같은 스위치가 두 군데 있게 되어 어느 쪽이 진짜인지 헷갈린다.
                Button {
                    isShowingSettings = true
                } label: {
                    Label("설정", systemImage: "gearshape")
                }

                #if DEBUG
                Section("개발용") {
                    Button {
                        SampleDataGenerator.generateAllSampleData(context: modelContext)
                        resetGreeting()
                    } label: {
                        Label("샘플 데이터 생성", systemImage: "cylinder.fill")
                    }
                    Button(role: .destructive) {
                        SampleDataGenerator.clearAllData(context: modelContext)
                        resetGreeting()
                    } label: {
                        Label("모든 데이터 삭제", systemImage: "trash")
                    }
                }
                #endif
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(PebbleTheme.inkSoft)
            }
            .accessibilityLabel(Text("더 보기"))
            .accessibilityInputLabels([Text("더 보기"), Text("메뉴")])
        }
    }

    #if DEBUG
    private func openDebugScreen() {
        // 기록이 있는 홈을 보려면 `-debug.sample YES` (비어 있을 때만 채운다).
        if UserDefaults.standard.bool(forKey: "debug.sample"), journals.isEmpty, goals.isEmpty {
            SampleDataGenerator.generateAllSampleData(context: modelContext)
            resetGreeting()
        }
        switch UserDefaults.standard.string(forKey: "debug.open") {
        case "settings": isShowingSettings = true
        case "addGoal": isAddingGoal = true
        case "lookBack": isLookingBack = true
        case "records": isShowingAllRecords = true
        case "goals", "lifeGoal": isShowingGoals = true
        case "paywall": isShowingDebugPaywall = true
        default: break
        }
    }
    #endif
}

#if DEBUG
/// `-shot gift`: 인앱 상품 심사용 그림. 결제하지 않는 미리보기라 StoreKit 상품이 없어도 그려진다.
private struct GiftReviewShot: View {
    @EnvironmentObject private var store: LeeoStore

    var body: some View {
        NavigationStack {
            if let gift = store.gift {
                LeeoGiftView<MochimoSpec>(previewPrice: "$9.99", gift: gift)
                    .leeoStyle(.pebble)
            }
        }
    }
}
#endif
