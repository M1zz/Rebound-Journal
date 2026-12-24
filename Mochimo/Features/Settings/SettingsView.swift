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
        // LeeoKit 지원 섹션과 사용 통계는 NavigationLink 로 열리므로 스택이 필요하다
        NavigationStack {
            content
                .background(PebbleTheme.canvas.ignoresSafeArea())
        }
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
            }
            Button(String(localized: "취소"), role: .cancel) { }
        }
    }

    private var content: some View {
        VStack(alignment: .center, spacing: 0) {
            Capsule()
                .frame(width: 50, height: 5)
                .padding(12)
                .foregroundStyle(.secondary)
            ScrollView(.vertical, showsIndicators: false) {
                Spacer(minLength: 5)
                VStack {
                    // 설정 화면에서 요금제와 응원은 언제나 맨 위다. 친구는 그 바로 아래에서 반긴다.
                    sectionHeader(LeeoTipText.planSection)
                    proSection
                    sectionHeader(String(localized: "친구"))
                    buddySection
                    if AppLanguage.isKorean {
                        // 존댓말·반말은 한국어에만 있는 구분이다. 다른 언어에서는
                        // 고를 것이 없으므로 아예 내보내지 않는다.
                        speechStyleSection
                    }
                    skinSection
                    companionFeedbackSection
                    sectionHeader(String(localized: "기록"))
                    recordsSection
                    sectionHeader(String(localized: "앱 비밀번호"))
                    passcodeSection
                    sectionHeader(String(localized: "매일 알림"))
                    dailyRemindersSection
                    sectionHeader(String(localized: "사용 통계"))
                    usageSharingSection
                    sectionHeader(String(localized: "소식을 퍼뜨리세요"))
                    ratingShareSection
                    sectionHeader(String(localized: "지원 및 개인정보 보호"))
                    leeoSupportSection
                }
                .padding(.horizontal, 20)
                Spacer(minLength: 100)
            }
        }
        .padding(.top, 5)
        .onAppear {
            if !didConfigureTime {
                didConfigureTime = true
                if let storedTime = manager.reminderTime.time {
                    remindersTime = storedTime
                }
            }
        }
    }

    // MARK: - 공용 조각

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.system(.body, weight: .medium))
                .foregroundStyle(PebbleTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
    }

    private func card<Content: View>(bottomPadding: CGFloat = 40, @ViewBuilder _ content: () -> Content) -> some View {
        VStack { content() }
            .padding([.top, .bottom], 5)
            .background(PebbleTheme.surface
                .clipShape(RoundedRectangle(cornerRadius: PebbleTheme.cardRadius, style: .continuous))
                .shadow(color: Color(red: 0.65, green: 0.44, blue: 0.16).opacity(0.09), radius: 14, y: 6))
            .padding(.bottom, bottomPadding)
    }

    private func row(_ title: String, icon: String, locked: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator().impactOccurred()
            action()
        } label: {
            HStack {
                rowIcon(icon)
                Text(title).font(.body)
                Spacer()
                if locked {
                    proBadge
                }
                Image(systemName: "chevron.forward")
            }
            .foregroundStyle(.primary)
            .padding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack {
            rowIcon(icon)
            Text(title).font(.body)
            Spacer()
            // 제목은 옆 글자가 보여 주므로 감추되, VoiceOver 에는 읽히게 넘긴다.
            Toggle(title, isOn: isOn).labelsHidden()
        }
        .foregroundStyle(.primary)
        .padding()
    }

    private func rowIcon(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 22, height: 22, alignment: .center)
    }

    private var proBadge: some View {
        Text("프로")
            .font(PebbleTheme.label(11))
            .foregroundStyle(PebbleTheme.key)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(PebbleTheme.key.opacity(0.6), lineWidth: 1))
    }

    private func openPaywall(for feature: ProFeature?) {
        paywallFeature = feature
        isShowingPaywall = true
    }

    // MARK: - 요금제와 응원 (모찌모 프로 → 내 회원 카드 → 개발자 응원하기 → 선물하기 → 구매 복원)

    private var proSection: some View {
        card {
            proRows
            MemberCardRow(hasPro: store.hasPro)
            if let tipJar = store.tipJar {
                TipRow(tipJar: tipJar)
            }
            if let gift = store.gift, let last = store.gifts.last {
                GiftRows(gift: gift, last: last, gifts: store.gifts, hasPro: store.hasPro)
            }
            Divider().padding(.horizontal)
            restoreRow
        }
    }

    @ViewBuilder
    private var proRows: some View {
        if store.hasPro {
            // 프로를 쓰는 중에도 요금제를 다시 보고, 구독을 관리하고, 복원할 수 있어야 한다.
            // 이 길이 없으면 이미 구독한 계정(심사용 샌드박스 계정 포함)으로는 요금제 화면에 닿을 수 없다.
            HStack(spacing: 12) {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(PebbleTheme.key)
                Text("모찌모 프로를 쓰고 있어요. 고마워요.")
                    .font(.body)
                Spacer()
            }
            .padding()

            Divider().padding(.horizontal)
            proRow(icon: "list.bullet.rectangle", title: "요금제 보기") {
                openPaywall(for: nil)
            }

            Divider().padding(.horizontal)
            proRow(icon: "creditcard", title: "구독 관리") {
                openSubscriptionManagement()
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("모찌모 프로")
                    .font(PebbleTheme.title(20))
                    .foregroundStyle(PebbleTheme.ink)
                Text("목표를 제한 없이 적고, 친구 색을 고르고, 기록을 파일로 간직해요. 한 번 사면 계속 써요.")
                    .font(.subheadline)
                    .foregroundStyle(PebbleTheme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    openPaywall(for: nil)
                } label: {
                    Text("알아보기")
                        .font(PebbleTheme.label(15))
                        .foregroundStyle(PebbleTheme.onKey)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(PebbleTheme.key, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private var restoreRow: some View {
        Button {
            Task { await store.restore() }
        } label: {
            HStack {
                rowIcon("arrow.clockwise")
                Text("구매 복원").font(.body)
                Spacer()
                if store.isRestoring { ProgressView() }
            }
            .foregroundStyle(.primary)
            .padding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.isRestoring)
    }

    private func proRow(icon: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                rowIcon(icon)
                Text(title).font(.body)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        card {
            VStack(alignment: .leading, spacing: 12) {
                TipView(speechStyleTip)
                    .tipBackground(PebbleTheme.surface)

                HStack {
                    rowIcon("quote.bubble")
                    Text("말투").font(.body)
                    Spacer()
                }

                Picker("말투", selection: $speechStyle) {
                    ForEach(SpeechStyle.allCases) { style in
                        Text(style.name).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                // 고른 말투로 조약돌이 한마디 한다.
                Text(speechStyle.sample)
                    .font(.system(.subheadline, design: .serif))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.easeOut(duration: 0.18), value: speechStyle)
            }
            .foregroundStyle(.primary)
            .padding()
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
        card {
            VStack(alignment: .leading, spacing: 12) {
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
                                Text(option.name).font(PebbleTheme.label(12))
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
            .foregroundStyle(.primary)
            .padding()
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
    private var skinSection: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    rowIcon("paintpalette")
                    Text("색 고르기").font(.body)
                    Spacer()
                    if !store.hasPro { proBadge }
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 12) {
                    ForEach(PebbleSkin.allCases) { option in
                        skinOption(option)
                    }
                }
            }
            .foregroundStyle(.primary)
            .padding()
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
                        Image(systemName: "lock.fill").font(.system(size: 9))
                    }
                    Text(option.name)
                        .font(PebbleTheme.label(12))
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
        card {
            toggleRow(String(localized: "말할 때 소리"), icon: "speaker.wave.2", isOn: $voiceOn)
            Divider().padding(.horizontal)
            toggleRow(String(localized: "말할 때 진동"), icon: "hand.tap", isOn: $hapticOn)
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
        card {
            row(String(localized: "기록 내보내기"),
                icon: "square.and.arrow.up",
                locked: !store.hasPro) {
                exportRecords()
            }
            Divider().padding(.horizontal)
            row(String(localized: "모든 기록 지우기"), icon: "trash") {
                isConfirmingErase = true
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
        card {
            toggleRow(String(localized: "알림 켜기"), icon: "bell",
                      isOn: $manager.enableReminders.onChange { _ in
                          manager.scheduleDailyReminderIfNeeded()
                      })
            if manager.enableReminders {
                Divider().padding(.horizontal)
                HStack {
                    rowIcon("clock")
                    Text("시간").font(.body)
                    Spacer()
                    DatePicker(String(localized: "시간"), selection: $remindersTime.onChange { date in
                        manager.reminderTime = date.reminderTimeStorage
                        manager.scheduleDailyReminderIfNeeded()
                    }, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                }
                .foregroundStyle(.primary)
                .padding()
            }
        }
    }

    // MARK: - 익명 사용 통계
    //
    // **무엇을 보내는지 먼저 말하고, 그 옆에서 끌 수 있게 한다.** 기본은 보냄이다.

    private var usageSharingSection: some View {
        card {
            VStack(alignment: .leading, spacing: 0) {
                toggleRow(String(localized: "익명 사용 통계 보내기"), icon: "chart.bar",
                          isOn: Binding(get: { !usageOptOut }, set: { usageOptOut = !$0 }))
                Text("앱을 연 날, 대화를 끝낸 날, 목표를 만든 것 같은 행동의 종류, 기록과 목표의 개수, 구매 화면을 본 것만 보냅니다. 적으신 내용은 한 글자도 나가지 않고, 누가 보냈는지는 이 기기에서 만든 무작위 번호로만 구분합니다.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding([.horizontal, .bottom])
            }
        }
    }

    // MARK: - 비밀번호

    private var passcodeSection: some View {
        card {
            row(String(localized: "비밀번호 설정"), icon: "circle.grid.3x3") {
                isSettingPasscode = true
            }
            if manager.savedPasscode.count == 4 {
                Divider().padding(.horizontal)
                row(String(localized: "비밀번호 삭제"), icon: "lock.slash") {
                    isConfirmingPasscodeRemoval = true
                }
            }
        }
    }

    // MARK: - 평점과 공유

    private var ratingShareSection: some View {
        card {
            ShareLink(item: AppConfig.appStoreURL) {
                HStack {
                    rowIcon("square.and.arrow.up")
                    Text(String(localized: "앱 공유하기")).font(.body)
                    Spacer()
                    Image(systemName: "chevron.forward")
                }
                .foregroundStyle(.primary)
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - LeeoKit 지원 (피드백·리뷰 + 사용 통계)

    private var leeoSupportSection: some View {
        VStack {
            LeeoSupportSection<MochimoSpec>()
                .foregroundColor(Color("TextColor"))
                .padding()
            NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                .foregroundColor(Color("TextColor"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            if devMode {
                usageStatsRow
                    .foregroundColor(Color("TextColor"))
                    .padding()
            }
        }
        .padding([.top, .bottom], 5)
        .background(PebbleTheme.surface.cornerRadius(PebbleTheme.cardRadius)
            .shadow(color: Color.primary.opacity(0.07), radius: 10))
    }

    /// FeedbackHub 로 올라간 사용 통계 대시보드 (개발자 모드에서만 보인다)
    private var usageStatsRow: some View {
        NavigationLink {
            LeeoUsageStatsView<MochimoSpec>()
        } label: {
            Label(String(localized: "사용 통계 (개발자)"), systemImage: "chart.bar.doc.horizontal")
        }
    }
}

// MARK: - 프로 선물

/// 프로 선물 보내기 · 선물 코드 넣기. 요금제와 응원 카드 안, 응원하기 줄 아래에 선다.
/// 받는 사람은 평생 이용권을 산 것과 같아진다(`MochimoSpec.monetization` 의 `gift`).
///
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`) — 상품을 만들기 전에 빌드가 나가도 눌러도 안 되는 줄은 없다.
///    단, 이미 결제했거나 주고받은 선물이 있는 사람에게는 늘 보인다(코드를 다시 보거나 문의까지 갈 길이 있어야 한다).
/// ⚠️ 문구는 LeeoKit 카탈로그(`LeeoGiftText`)에 24개 언어로 이미 있다.
/// 보내는 선물은 평생 이용권과 구독(1개월 · 1년)을 한 화면에서 고른다(`LeeoGiftPickerView`).
/// ⚠️ 선물 엔진은 따로 관찰한다 — 상품은 앱이 뜬 뒤에 오는데 그 변화가 `LeeoStore` 로 전해지지 않는다.
///    첫 선물(받기 · 예전 기록)과 마지막 선물을 지켜본다. 상품은 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
private struct GiftRows: View {
    @ObservedObject var gift: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    let hasPro: Bool
    @State private var showSupport = false

    /// 보낼 수 있는 선물 — 판매가 열렸거나 보낸 · 보내는 중인 선물이 있는 것. 1개월 · 1년 · 평생 순서.
    private var senders: [LeeoGiftStore] {
        let terms: [LeeoGiftTerm] = [.month, .year, .lifetime]
        return gifts
            .filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
            .sorted { (terms.firstIndex(of: $0.config.term) ?? 0) < (terms.firstIndex(of: $1.config.term) ?? 0) }
    }

    var body: some View {
        let senders = self.senders
        if !senders.isEmpty || gift.redeemed != nil {
            Group {
                if !senders.isEmpty {
                    Divider().padding(.horizontal)
                    NavigationLink {
                        // 선물이 안 되면 결제 번호·코드를 붙여 문의하게 한다 — 막힌 사람을 놓치지 않게.
                        LeeoGiftPickerView<MochimoSpec>(gifts: senders, showsRedeemLink: false,
                                                        onContactSupport: { showSupport = true })
                            .leeoStyle(.pebble)
                    } label: {
                        giftRow(LeeoGiftText.sendEntry, icon: "gift.fill")
                    }
                }
                // 이미 프로인 사람은 받을 것이 없다 — 받은 적이 있으면 그 기록을 볼 수 있게만 남긴다.
                if !hasPro || gift.redeemed != nil {
                    Divider().padding(.horizontal)
                    NavigationLink {
                        LeeoGiftRedeemView<MochimoSpec>(gift: gift,
                                                           onContactSupport: { showSupport = true })
                            .leeoStyle(.pebble)
                    } label: {
                        giftRow(LeeoGiftText.redeemEntry, icon: "giftcard")
                    }
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showSupport) {
                NavigationStack {
                    LeeoFeedbackView<MochimoSpec>(initialType: .bug, extraInfo: gifts.flatMap(\.supportLines),
                                                     initialCategory: .purchase)
                        .leeoStyle(.pebble)
                }
                .arabicLayout()
            }
        }
    }

    private func giftRow(_ title: String, icon: String) -> some View {
        HStack {
            Image(systemName: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22, alignment: .center)
            Text(title).font(.body)
            Spacer()
            Image(systemName: "chevron.forward")
        }
        .foregroundStyle(.primary)
        .padding()
        .contentShape(Rectangle())
    }
}

/// 개발자 응원하기(팁). 요금제와 응원 카드 안, 프로 줄 아래에 선다. 아무것도 열지 않는다.
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`). 문구는 LeeoKit 카탈로그(`LeeoTipText`)에 있다.
/// ⚠️ 팁 엔진은 따로 관찰한다 — 상품이 앱이 뜬 뒤에 오는 것을 `LeeoStore` 는 알리지 않는다.
/// 내 회원 카드 — 요금제를 산 사람에게만 선다. 응원하기 줄과 같은 모양.
private struct MemberCardRow: View {
    let hasPro: Bool
    @ObservedObject private var membership = LeeoMembership.shared

    var body: some View {
        if hasPro, let grade = LeeoCardGrade.of(planID: LeeoPlan.mochimoPro.id, supporter: membership.supporter) {
            Divider().padding(.horizontal)
            NavigationLink {
                LeeoMemberCardView<MochimoSpec>(.mochimoPro) { ProPaywall() }
                    .leeoStyle(.pebble)
            } label: {
                HStack {
                    Image(systemName: "creditcard.fill")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 22, height: 22, alignment: .center)
                        .foregroundStyle(grade.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: LeeoPlan.mochimoPro.name).font(.body)
                        Text(LeeoMemberCardText.entry)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward")
                }
                .foregroundStyle(.primary)
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct TipRow: View {
    @ObservedObject var tipJar: LeeoTipJar

    var body: some View {
        if tipJar.isAvailable {
            Divider().padding(.horizontal)
            NavigationLink {
                LeeoTipJarView<MochimoSpec>(tipJar: tipJar)
                    .leeoStyle(.pebble)
            } label: {
                HStack {
                    Image(systemName: "heart.fill")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 22, height: 22, alignment: .center)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LeeoTipText.entry).font(.body)
                        Text(LeeoTipText.entrySubtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward")
                }
                .foregroundStyle(.primary)
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
