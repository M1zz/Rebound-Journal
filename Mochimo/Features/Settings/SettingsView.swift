//
//  SettingsView.swift
//  Mochimo
//
//  Created by hyunho lee on 12/5/24.
//

import SwiftUI
import SwiftData
import StoreKit
import TipKit
import LeeoKit

struct SettingsView: View {
    @EnvironmentObject private var manager: DataManager
    @EnvironmentObject private var store: LeeoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.modelContext) private var modelContext
    @Query private var journals: [JournalData]

    @State private var remindersTime: Date = Date()
    @State private var didConfigureTime: Bool = false
    /// LeeoKit 과 같은 키. 설정의 "버전" 행을 7번 탭하면 켜진다.
    @AppStorage("dev.masterMode") private var devMode = false
    @State private var voiceOn: Bool = true
    @State private var hapticOn: Bool = true
    @State private var speechStyle: SpeechStyle = .formal
    /// 익명 사용 통계를 보내는가. 저장은 '끄기' 키라 뒤집어서 든다 (→ UsageReporting).
    @AppStorage(UsageReporting.optOutKey) private var usageOptOut = false
    @AppStorage(PebbleSkin.storageKey) private var chosenSkin = PebbleSkin.free.rawValue
    @AppStorage(PebbleBuddy.storageKey) private var chosenBuddy = PebbleBuddy.default.rawValue
    @State private var isConfirmingPasscodeRemoval = false
    /// 비밀번호 정하기 화면. 설정 시트 위에 이 시트가 직접 띄운다 —
    /// 시트 아래 홈(RootView)이 덮개를 띄우려 하면 시트에 가려 아무 일도 일어나지 않는다.
    @State private var isSettingPasscode = false

    @State private var paywallFeature: ProFeature?
    @State private var isShowingPaywall = false
    /// 구독 관리 시트 (iOS). 맥은 App Store 구독 페이지를 연다.
    @State private var isManagingSubscription = false
    @State private var exportFile: ExportFile?
    @State private var exportFailed = false

    // 모든 기록 지우기 — 두 번 묻는다. 한 번은 무엇이 사라지는지, 한 번은 정말인지.
    @State private var isConfirmingErase = false
    @State private var isTypingEraseWord = false
    @State private var eraseWord = ""
    @State private var eraseResult: EraseResult?

    private let speechStyleTip = SpeechStyleSettingTip()

    var body: some View {
        NavigationStack {
            // 요금제와 응원 · 지원 · 정보 칸은 LeeoKit 이 모든 앱에서 같은 순서로 그린다. 여기는 이 앱만의 설정이다.
            LeeoSettingsList(MochimoSpec.self) {
                planSection
            } content: {
                buddySection
                if AppLanguage.isKorean {
                    // 존댓말·반말은 한국어에만 있는 구분이다. 다른 언어에서는
                    // 고를 것이 없으므로 아예 내보내지 않는다.
                    speechStyleSection
                }
                companionFeedbackSection
                recordsSection
                passcodeSection
                dailyRemindersSection
                usageSharingSection
                if devMode { usageStatsSection }
            }
            .scrollContentBackground(.hidden)
            .background(PebbleTheme.canvas.ignoresSafeArea())
            .navigationTitle("설정")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .leeoStyle(.pebble)
        .tint(PebbleTheme.key)
        .proPaywall(isPresented: $isShowingPaywall, feature: paywallFeature)
        .coverScreen(isPresented: $isSettingPasscode) {
            PasscodeView(setupMode: true)
                .environmentObject(manager)
                .foldConfined()
        }
        #if os(iOS)
        .manageSubscriptionsSheet(isPresented: $isManagingSubscription)
        #endif
        .sheet(item: $exportFile) { file in
            ShareSheet(items: [file.url])
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog(
            String(localized: "모든 기록을 지울까요?"),
            isPresented: $isConfirmingErase,
            titleVisibility: .visible
        ) {
            Button(String(localized: "지우기"), role: .destructive) {
                eraseWord = ""
                isTypingEraseWord = true
            }
            if store.hasPro {
                Button(String(localized: "먼저 내보내기")) { exportRecords() }
            }
            Button(String(localized: "취소"), role: .cancel) { }
        } message: {
            Text("목표와 남긴 기록이 모두 사라지고 되돌릴 수 없어요. iCloud로 이어진 다른 기기에서도 지워져요. 설정과 구매는 그대로 남아요.")
        }
        .alert(String(localized: "정말 지울까요?"), isPresented: $isTypingEraseWord) {
            TextField(String(localized: "지우기"), text: $eraseWord)
            Button(String(localized: "취소"), role: .cancel) { }
            Button(String(localized: "모두 지우기"), role: .destructive) { eraseAll() }
                .disabled(!isEraseWordTyped)
        } message: {
            Text("확인을 위해 '\(String(localized: "지우기"))'라고 적어 주세요.")
        }
        .alert(item: $eraseResult) { result in
            Alert(title: Text(result.title))
        }
        .alert(String(localized: "기록을 내보내지 못했어요"), isPresented: $exportFailed) {
            Button(String(localized: "확인"), role: .cancel) { }
        } message: {
            Text("잠시 후 다시 해 주세요.")
        }
        .confirmationDialog(
            String(localized: "정말 비밀번호를 삭제하고 보안을 낮추겠습니까?"),
            isPresented: $isConfirmingPasscodeRemoval,
            titleVisibility: .visible
        ) {
            Button(String(localized: "비밀번호 삭제"), role: .destructive) {
                manager.savedPasscode = ""
                // 잠금을 풀었으니 알림이 다시 목표를 불러도 된다.
                manager.refreshDailyReminders()
            }
            Button(String(localized: "취소"), role: .cancel) { }
        }
    }

    // MARK: - 공용 조각

    /// 눌러서 무언가를 하는 줄. 프로 전용이면 오른쪽에 '프로' 를 단다.
    private func row(_ title: LocalizedStringKey, icon: String, locked: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator().impactOccurred()
            action()
        } label: {
            HStack {
                LeeoRowLabel(title, systemImage: icon)
                Spacer()
                if locked { proBadge }
            }
        }
    }

    private var proBadge: some View {
        Text("프로")
            .font(.body)
            .foregroundStyle(PebbleTheme.key)
    }

    private func openPaywall(for feature: ProFeature?) {
        paywallFeature = feature
        isShowingPaywall = true
    }

    // MARK: - 요금제와 응원

    private var planSection: some View {
        LeeoPlanSection<MochimoSpec>(tiers: [LeeoPlan.mochimoPro.name], plan: store.hasPro ? .mochimoPro : nil,
                                     tipJar: store.tipJar, gifts: giftsForSale) {
            ProPaywall()
        } manage: {
            Button("구독 관리") { openSubscriptionManagement() }
        }
    }

    /// 파는 선물, 싼 것부터 (1개월 · 1년 · 평생). 선물 화면은 이 순서로 줄을 세우고 마지막 것을 골라 둔다.
    private var giftsForSale: [LeeoGiftStore] {
        let terms: [LeeoGiftTerm] = [.month, .year, .lifetime]
        return store.gifts.sorted { (terms.firstIndex(of: $0.config.term) ?? 0) < (terms.firstIndex(of: $1.config.term) ?? 0) }
    }

    private func openSubscriptionManagement() {
        #if os(iOS)
        isManagingSubscription = true
        #else
        if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
        #endif
    }

    // MARK: - 조약돌 말투
    //
    // 고르는 자리에서 **실제로 어떻게 말하는지 들려준다.** "존댓말/반말"이라는
    // 이름표만으로는 감이 오지 않고, 특히 반말은 낱말만 보면 무례하게 느껴져
    // 골라보기 전에 접는 사람이 있다. 조약돌이 실제로 하는 말을 밑에 깔아 두면
    // 고르기 전에 확인할 수 있다.
    private var speechStyleSection: some View {
        Section("말투") {
            VStack(alignment: .leading, spacing: 12) {
                TipView(speechStyleTip)
                    .tipBackground(PebbleTheme.surface)

                Picker("말투", selection: $speechStyle) {
                    ForEach(SpeechStyle.allCases) { style in
                        Text(style.name).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                // 고른 말투로 조약돌이 한마디 한다.
                Text(speechStyle.sample)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.easeOut(duration: 0.18), value: speechStyle)
                    // 옆으로 돌리기: 말투를 바꾸면 한마디가 고른 쪽에서 들어온다.
                    .leeoPan(SpeechStyle.allCases.firstIndex(of: speechStyle) ?? 0)
            }
        }
        // 저장소가 UserDefaults라 관찰 대상이 아니다. 아래 소리·촉감 토글과
        // 같은 이유로 화면 상태를 따로 들고 바뀔 때 옮겨 적는다.
        .onAppear { speechStyle = SpeechStyle.current }
        .onChange(of: speechStyle) { _, newValue in
            SpeechStyle.current = newValue
            // 고른 순간 한 번 울린다. 말투가 바뀌었다는 걸 손으로도 알린다.
            TypingFeedback.shared.tap()
        }
    }

    // MARK: - 친구 (누구나)

    private var buddySection: some View {
        Section("친구") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                ForEach(PebbleBuddy.allCases) { option in
                    let isSelected = (PebbleBuddy(rawValue: chosenBuddy) ?? .default) == option
                    Button {
                        chosenBuddy = option.rawValue
                        TypingFeedback.shared.tap()
                    } label: {
                        optionTile(isSelected: isSelected) {
                            PebbleView(mood: .resting, size: 46)
                                .environment(\.pebbleBuddy, option)
                        } caption: {
                            Text(option.name)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            skinPicker
        }
    }

    /// 친구·색 고르기의 한 칸. 그림 아래 이름, 고른 칸은 테두리로 알린다.
    private func optionTile(
        isSelected: Bool,
        @ViewBuilder picture: () -> some View,
        @ViewBuilder caption: () -> some View
    ) -> some View {
        VStack(spacing: 6) {
            // 토끼 귀가 솟는 만큼까지 자리를 잡아 칸 높이가 친구마다 같게 한다.
            picture()
                .frame(height: 62, alignment: .bottom)
            caption()
                .font(.body)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isSelected ? PebbleTheme.key : PebbleTheme.inkSoft)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? PebbleTheme.key.opacity(0.10) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? PebbleTheme.key : .clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
    }

    // MARK: - 친구 색 (프로)
    //
    // 잠긴 결도 **그대로 보여 준다.** 무엇을 고를 수 있는지 봐야 고르고 싶어진다.
    // 눌렀을 때만 페이월이 뜨고, 고른 결은 기억해 둔다 — 산 뒤에 다시 고르지 않아도 된다.
    private var skinPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("색 고르기")
                Spacer()
                if !store.hasPro { proBadge }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 12) {
                ForEach(PebbleSkin.allCases) { option in
                    skinOption(option)
                }
            }
        }
    }

    private func skinOption(_ option: PebbleSkin) -> some View {
        let chosen = PebbleSkin(rawValue: chosenSkin) ?? .free
        let isSelected = PebbleSkin.effective(chosen, hasPro: store.hasPro) == option
        let isLocked = option.requiresPro && !store.hasPro
        return Button {
            // 잠긴 결을 눌러도 골라 둔다. 사고 나면 바로 그 돌이 된다.
            chosenSkin = option.rawValue
            if isLocked {
                openPaywall(for: .pebbleSkin)
            } else {
                TypingFeedback.shared.tap()
            }
        } label: {
            optionTile(isSelected: isSelected) {
                PebbleView(mood: .resting, size: 46)
                    .environment(\.pebbleSkin, option)
            } caption: {
                HStack(spacing: 3) {
                    if isLocked {
                        Image(systemName: "lock.fill").imageScale(.small)
                    }
                    Text(option.name)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(isLocked ? Text("프로에서 열려요") : Text(verbatim: ""))
    }

    // MARK: - 조약돌 소리와 촉감
    //
    // 소리와 진동을 따로 둔다. 늦은 밤처럼 소리는 껐지만 촉감은 남기고 싶은
    // 자리가 이 앱에서는 오히려 흔하다.
    private var companionFeedbackSection: some View {
        Section {
            Toggle(isOn: $voiceOn) { Label("말할 때 소리", systemImage: "speaker.wave.2") }
            Toggle(isOn: $hapticOn) { Label("말할 때 진동", systemImage: "hand.tap") }
        }
        // 저장소가 UserDefaults라 관찰 대상이 아니다. 화면 상태를 따로 들고
        // 바뀔 때 옮겨 적는다. 계산 프로퍼티에 직접 Binding을 걸면 토글이
        // 다시 그려지지 않아 눌러도 제자리로 튕긴다.
        .onAppear {
            voiceOn = PebbleVoice.shared.isEnabled
            hapticOn = TypingFeedback.shared.isHapticEnabled
        }
        .onChange(of: voiceOn) { _, newValue in
            PebbleVoice.shared.isEnabled = newValue
        }
        .onChange(of: hapticOn) { _, newValue in
            TypingFeedback.shared.isHapticEnabled = newValue
            // 켠 직후 한 번 울려 어떤 느낌인지 바로 알게 한다.
            if newValue { TypingFeedback.shared.tap() }
        }
    }

    // MARK: - 기록 내보내기 (프로)

    private var recordsSection: some View {
        Section("기록") {
            row("기록 내보내기", icon: "square.and.arrow.up", locked: !store.hasPro) {
                exportRecords()
            }
            Button(role: .destructive) { isConfirmingErase = true } label: {
                Label("모든 기록 지우기", systemImage: "trash").foregroundStyle(.red)
            }
        }
    }

    /// 적은 낱말이 맞는지. 영어 화면에서는 번역된 낱말("Delete")을 적는다.
    private var isEraseWordTyped: Bool {
        let typed = eraseWord.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed == String(localized: "지우기") || typed == "지우기"
    }

    private func eraseAll() {
        guard isEraseWordTyped else { return }
        do {
            try DataEraser.eraseAll(modelContext: modelContext, legacyContainer: manager.container)
            eraseResult = .done
        } catch {
            eraseResult = .failed
        }
    }

    private func exportRecords() {
        guard store.allows(.export) else {
            openPaywall(for: .export)
            return
        }
        do {
            exportFile = ExportFile(url: try RecordExporter.file(journals: journals))
        } catch {
            exportFailed = true
        }
    }

    // MARK: - 매일 알림

    private var dailyRemindersSection: some View {
        Section("매일 알림") {
            Toggle(isOn: $manager.enableReminders.onChange { _ in
                manager.scheduleDailyReminderIfNeeded()
            }) { Label("알림 켜기", systemImage: "bell") }
            if manager.enableReminders {
                DatePicker(selection: $remindersTime.onChange { date in
                    manager.reminderTime = date.reminderTimeStorage
                    manager.scheduleDailyReminderIfNeeded()
                }, displayedComponents: .hourAndMinute) {
                    Label("시간", systemImage: "clock")
                }
            }
        }
        .onAppear {
            if !didConfigureTime {
                didConfigureTime = true
                if let storedTime = manager.reminderTime.time {
                    remindersTime = storedTime
                }
            }
        }
    }

    // MARK: - 익명 사용 통계
    //
    // **무엇을 보내는지 먼저 말하고, 그 옆에서 끌 수 있게 한다.** 기본은 보냄이다.

    private var usageSharingSection: some View {
        Section {
            Toggle(isOn: Binding(get: { !usageOptOut }, set: { usageOptOut = !$0 })) {
                Label("익명 사용 통계 보내기", systemImage: "chart.bar")
            }
        } header: {
            Text("사용 통계")
        } footer: {
            Text("앱을 연 날, 대화를 끝낸 날, 목표를 만든 것 같은 행동의 종류, 기록과 목표의 개수, 구매 화면을 본 것만 보냅니다. 적으신 내용은 한 글자도 나가지 않고, 누가 보냈는지는 이 기기에서 만든 무작위 번호로만 구분합니다.")
                .font(.body)
        }
    }

    // MARK: - 비밀번호

    private var passcodeSection: some View {
        Section("앱 비밀번호") {
            row("비밀번호 설정", icon: "circle.grid.3x3") {
                isSettingPasscode = true
            }
            if manager.savedPasscode.count == 4 {
                row("비밀번호 삭제", icon: "lock.slash") {
                    isConfirmingPasscodeRemoval = true
                }
            }
        }
    }

    /// FeedbackHub 로 올라간 사용 통계 대시보드 (개발자 모드에서만 보인다)
    private var usageStatsSection: some View {
        Section {
            NavigationLink {
                LeeoUsageStatsView<MochimoSpec>()
            } label: {
                Label("사용 통계 (개발자)", systemImage: "chart.bar.doc.horizontal")
            }
        }
    }
}

// MARK: - 지우기 결과

private enum EraseResult: Identifiable {
    case done, failed
    var id: Self { self }
    var title: String {
        switch self {
        case .done: String(localized: "모두 지웠어요.")
        case .failed: String(localized: "지우지 못했어요. 잠시 후 다시 해 주세요.")
        }
    }
}

// MARK: - 내보낸 파일

private struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// 파일을 넘기는 공유 시트. `ShareLink`는 누르기 전에 파일이 있어야 해서,
/// 누른 뒤에 파일을 만드는 이 자리에는 맞지 않는다.
#if os(iOS)
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#else
/// 맥: 만든 파일을 Finder 에서 바로 보여 준다. 공유 시트보다 맥에서 익숙한 길이다.
private struct ShareSheet: View {
    let items: [Any]

    var body: some View {
        ProgressView()
            .onAppear {
                let urls = items.compactMap { $0 as? URL }
                NSWorkspace.shared.activateFileViewerSelecting(urls)
            }
    }
}
#endif

#Preview {
    SettingsView()
        .environmentObject(DataManager(preview: true))
        .environmentObject(LeeoStore(config: MochimoSpec.paywall!))
}
