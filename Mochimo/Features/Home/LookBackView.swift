//
//  LookBackView.swift
//  Mochimo
//
//  지나온 길. 주간 징검다리와 지금 향하는 곳을 모아 둔 화면.
//
//  홈에서 이걸 떼어낸 이유는, 앱을 열자마자 목록과 달력이 보이면 대화가 아니라
//  대시보드가 되기 때문이다. 이 앱에서 먼저 일어나야 하는 일은 조약돌이 말을
//  거는 것이고, 지나온 기록은 보고 싶을 때 찾아오면 된다.
//
//  여기서 목표를 고르면 화면이 닫히고 조약돌이 그 목표 얘기를 시작한다.
//  기록을 보다가 "이거 얘기해야겠다" 싶을 때 바로 이어지도록.
//

import SwiftUI
import SwiftData
import LeeoKit

struct LookBackView: View {

    @Environment(\.dismiss) private var dismiss
    @Query private var journals: [JournalData]
    @Query private var goals: [SubGoalData]
    @Query(sort: \LifeGoalData.reachedDate, order: .reverse) private var lifeGoals: [LifeGoalData]

    /// 시트로 열 때만 닫기 단추를 단다. 아이폰 듀오를 폈을 때 옆 판에 늘 서 있을 때는 닫을 것이 없다.
    var showsClose = true
    /// 목표를 골라 대화로 넘어갈 때.
    var onPickGoal: (String) -> Void

    @State private var weekStart: Date = WeekStones.startOfWeek(containing: Date())
    @State private var selectedDay: Date?
    @State private var expandedGoal: String?
    @State private var openLifeGoal: LifeGoalData?
    @State private var pendingTalk: String?
    @EnvironmentObject private var store: LeeoStore
    @State private var showsMonthReview = false
    @State private var showsPaywall = false

    private static let visibleNotes = 4

    var body: some View {
        ZStack {
            PebbleTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                ScrollView {
                    VStack(spacing: 30) {
                        bridgeArea
                        monthReviewCard
                        reachedLifeArea
                        goalsArea
                        Color.clear.frame(height: 24)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                }
                .scrollIndicators(.hidden)
            }
        }
        // 손잡이를 띄운다. 위쪽에 아무 표시가 없으면 시트가 아니라 그냥
        // 위가 잘린 화면으로 읽힌다.
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsMonthReview) { MonthReviewView().arabicLayout() }
        .proPaywall(isPresented: $showsPaywall, feature: .monthReview)
    }

    // MARK: - 한 달 돌아보기 (프로)
    //
    // 무료로 쓰는 사람에게는 이 카드를 눌렀을 때만 결제 화면이 뜬다. 스스로 손을 뻗은 자리다.

    /// 이번 달에 기록을 남긴 날 수. 잠긴 카드의 맛보기 한 줄에 쓴다 (셈은 한 달 돌아보기와 같다).
    private var recordedDaysThisMonth: Int {
        MonthReview.make(journals: journals, month: Date()).recordedDays
    }

    private var monthReviewCard: some View {
        Button {
            TypingFeedback.shared.tap()
            if store.allows(.monthReview) { showsMonthReview = true } else { showsPaywall = true }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .foregroundStyle(PebbleTheme.key)
                VStack(alignment: .leading, spacing: 2) {
                    Text("한 달 돌아보기")
                        .font(PebbleTheme.body(16))
                        .foregroundStyle(PebbleTheme.ink)
                    // 맛보기: 잠겨 있어도 내 기록으로 센 숫자 하나는 보인다. 나머지는 프로에서 열린다.
                    if !store.allows(.monthReview), recordedDaysThisMonth > 0 {
                        Text("이번 달 기록한 날 \(recordedDaysThisMonth)일")
                            .font(PebbleTheme.body(16))
                            .foregroundStyle(PebbleTheme.inkSoft)
                    }
                }
                Spacer(minLength: 8)
                if !store.allows(.monthReview) {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(PebbleTheme.inkFaint)
                        .accessibilityLabel(Text("모찌모 프로"))
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(PebbleTheme.inkFaint)
            }
            .padding(16)
            .background(PebbleTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack {
            Text("지나온 길")
                .font(PebbleTheme.title(20))
                .foregroundStyle(PebbleTheme.ink)
            Spacer()
            if showsClose {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PebbleTheme.inkFaint)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(Text("닫기"))
            } else {
                // 단추가 있을 때와 머리 높이를 맞춘다.
                Color.clear.frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, PebbleTheme.sheetHeaderTop)
    }

    // MARK: - 징검다리

    /// 한 주를 돌 일곱 개로 본다. 돌 하나를 누르면 그날 남긴 게 아래에 열린다.
    private var bridgeArea: some View {
        let days = WeekStones.days(weekStarting: weekStart, journals: journals)

        return VStack(spacing: 10) {
            StoneBridgeView(
                days: days,
                title: WeekStones.title(for: weekStart),
                canGoForward: WeekStones.canGoForward(from: weekStart),
                onPrevious: { moveWeek(-1) },
                onNext: { moveWeek(1) },
                onSelect: selectDay,
                selected: selectedDay
            )

            if let selectedDay {
                dayNotes(for: selectedDay)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func moveWeek(_ delta: Int) {
        guard delta < 0 || WeekStones.canGoForward(from: weekStart) else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            weekStart = WeekStones.week(weekStart, movedBy: delta)
            selectedDay = nil
        }
    }

    private func selectDay(_ day: StoneDay) {
        guard day.state != .ahead else { return }
        TypingFeedback.shared.tap()
        withAnimation(.easeInOut(duration: 0.22)) {
            selectedDay = (selectedDay.map { Calendar.current.isDate($0, inSameDayAs: day.date) } ?? false)
                ? nil
                : day.date
        }
    }

    /// 그날 밟은 돌에 무엇이 있었는지.
    @ViewBuilder
    private func dayNotes(for day: Date) -> some View {
        let entries = ProgressObserver.notes(on: day, journals: journals)

        SoftCard(background: PebbleTheme.surfaceMuted) {
            VStack(alignment: .leading, spacing: 14) {
                Text(dayTitle(day))
                    .font(PebbleTheme.label(12))
                    .foregroundStyle(PebbleTheme.inkFaint)

                if entries.isEmpty {
                    // 빈 날을 나무라지 않는다. 돌은 그대로 거기 있다.
                    Text(Phrasing.say(
                        "이날은 지나갔어요. 괜찮아요, 그대로 남아 있어요.",
                        "이날은 지나갔어. 괜찮아, 그대로 남아 있어."
                    ))
                        .font(PebbleTheme.body(15))
                        .foregroundStyle(PebbleTheme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(entry.note.reached
                                          ? PebbleTheme.key
                                          : PebbleTheme.inkFaint.opacity(0.4))
                                    .frame(width: 6, height: 6)
                                Text(entry.goal)
                                    .font(PebbleTheme.label(13))
                                    .foregroundStyle(PebbleTheme.inkSoft)
                            }
                            if let review = entry.note.review {
                                Text(review)
                                    .font(PebbleTheme.body(15))
                                    .foregroundStyle(PebbleTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let plan = entry.note.plan {
                                planRow(plan)
                            }
                            MoodDrawingThumbnail(journalID: entry.note.journalID)
                        }
                    }
                }
            }
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "오늘") }
        if calendar.isDateInYesterday(day) { return String(localized: "어제") }
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEEE")
        return formatter.string(from: day)
    }

    // MARK: - 이룬 삶의 목표
    //
    // 건너간 개울. 여기 있는 건 지워지지 않는다 — 눌러서 무엇을 넘어 왔는지 다시 본다.

    @ViewBuilder
    private var reachedLifeArea: some View {
        let reached = lifeGoals.filter(\.isReached)
        if !reached.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("이룬 삶의 목표")
                    .font(PebbleTheme.label(14))
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(PebbleTheme.inkFaint)
                    .padding(.horizontal, 4)
                ForEach(reached, id: \.persistentModelID) { life in
                    Button {
                        openLifeGoal = life
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(PebbleTheme.sunlight)
                            Text(life.titleUnwrapped)
                                .font(PebbleTheme.body(16))
                                .foregroundStyle(PebbleTheme.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            if let date = life.reachedDate {
                                Text(date, format: .dateTime.year().month().day())
                                    .font(PebbleTheme.label(12))
                                    .foregroundStyle(PebbleTheme.inkFaint)
                            }
                        }
                        .padding(16)
                        .background(PebbleTheme.mochi.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .sheet(item: $openLifeGoal.droppingGone(), onDismiss: {
                if let pendingTalk {
                    self.pendingTalk = nil
                    onPickGoal(pendingTalk)
                    dismiss()
                }
            }) { life in
                LifeGoalView(lifeGoal: life) { stone in
                    pendingTalk = stone
                    openLifeGoal = nil
                }
                .arabicLayout()
            }
        }
    }

    // MARK: - 목표

    private var goalsArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 목표를 더하고 내려놓는 일은 '내 목표'에서 한다. 여기는 돌아보는 곳이다.
            Text("지금 해보려는 것")
                .font(PebbleTheme.label(14))
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(PebbleTheme.inkFaint)
                .padding(.horizontal, 4)

            if goals.isEmpty {
                Text(Phrasing.say("아직 해보려는 게 없어요.", "아직 해보려는 게 없어."))
                    .font(PebbleTheme.body(15))
                    .foregroundStyle(PebbleTheme.inkFaint)
                    .padding(.horizontal, 4)
            }

            // `\.persistentModelID`로 묶는다. `SubGoalData`에는 자체 `id: String?`가
            // 있어서 Identifiable의 ID가 그쪽으로 잡히는데, 이 값이 nil인 행이
            // 섞여 있으면 ForEach가 전부 같은 항목으로 보고 첫 줄만 반복해서 그린다.
            ForEach(goals, id: \.persistentModelID) { goal in
                VStack(spacing: 0) {
                    goalRow(goal)
                    if expandedGoal == (goal.goalText ?? "") {
                        notes(for: goal.goalText ?? "")
                    }
                }
            }
        }
    }

    private func goalRow(_ goal: SubGoalData) -> some View {
        let text = goal.goalText ?? ""
        let lastTouched = journals
            .filter { $0.isValidForDisplay && $0.subGoalUnwrapped == text }
            .map(\.dateUnwrapped)
            .max()
        let isExpanded = expandedGoal == text

        return Button {
            expand(text)
        } label: {
            HStack(spacing: 14) {
                // 최근에 해냈으면 따뜻한 점, 아니면 조용한 점. 색으로만 알린다.
                Circle()
                    .fill(dotColor(for: text))
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 3) {
                    Text(text)
                        .font(PebbleTheme.body(16))
                        .foregroundStyle(PebbleTheme.ink)
                    if let lastTouched {
                        Text(relative(lastTouched))
                            .font(PebbleTheme.label(12))
                            .foregroundStyle(PebbleTheme.inkFaint)
                    } else {
                        Text("아직 기록 없음")
                            .font(PebbleTheme.label(12))
                            .foregroundStyle(PebbleTheme.inkFaint)
                    }
                }
                Spacer()

                // 펼친 목표에만 표식을 둔다. 나머지에 아무 표시가 없어야 목록이
                // "밀린 일 목록"으로 읽히지 않는다.
                if isExpanded {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PebbleTheme.key)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(PebbleTheme.gutter)
            .background(isExpanded ? PebbleTheme.key.opacity(0.10) : PebbleTheme.surface)
            // 펼쳐지면 아래로 기록이 붙으므로 아랫모서리를 각지게 둔다.
            .clipShape(
                .rect(
                    topLeadingRadius: PebbleTheme.cardRadius,
                    bottomLeadingRadius: isExpanded ? 0 : PebbleTheme.cardRadius,
                    bottomTrailingRadius: isExpanded ? 0 : PebbleTheme.cardRadius,
                    topTrailingRadius: PebbleTheme.cardRadius,
                    style: .continuous
                )
            )
            .overlay {
                UnevenRoundedRectangle(
                    topLeadingRadius: PebbleTheme.cardRadius,
                    bottomLeadingRadius: isExpanded ? 0 : PebbleTheme.cardRadius,
                    bottomTrailingRadius: isExpanded ? 0 : PebbleTheme.cardRadius,
                    topTrailingRadius: PebbleTheme.cardRadius,
                    style: .continuous
                )
                .strokeBorder(
                    isExpanded ? PebbleTheme.key : PebbleTheme.hairline,
                    lineWidth: isExpanded ? 1.5 : 1
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isExpanded ? [.isSelected] : [])
    }

    /// 고른 목표의 기록을 펼친다.
    ///
    /// 성적표가 아니라 **내가 쓴 이야기**로 보여야 한다. 그래서 횟수·달성률·연속
    /// 일수를 두지 않고, 언제 무엇이 막혔고 다음에 뭘 해보기로 했는지만 적는다.
    /// 닿았는지 여부도 글자가 아니라 점의 색으로만 알린다 (§4·§6).
    @ViewBuilder
    private func notes(for goal: String) -> some View {
        let entries = ProgressObserver.notes(for: goal, journals: journals)

        VStack(alignment: .leading, spacing: 0) {
            if entries.isEmpty {
                Text(Phrasing.say("아직 남긴 이야기가 없어요.", "아직 남긴 이야기가 없어."))
                    .font(PebbleTheme.label(13))
                    .foregroundStyle(PebbleTheme.inkFaint)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
            } else {
                // 최근 것부터 몇 개만. 전부 늘어놓으면 그 자체로 밀린 목록이 된다.
                ForEach(Array(entries.prefix(Self.visibleNotes).enumerated()), id: \.offset) { _, note in
                    noteRow(note)
                }
                if entries.count > Self.visibleNotes {
                    Text(Phrasing.say(
                        String(localized: "이전 이야기 \(entries.count - Self.visibleNotes)개는 접어뒀어요.", locale: AppLanguage.locale),
                        String(localized: "이전 이야기 \(entries.count - Self.visibleNotes)개는 접어뒀어.", locale: AppLanguage.locale)
                    ))
                        .font(PebbleTheme.label(12))
                        .foregroundStyle(PebbleTheme.inkFaint)
                        .padding(.horizontal, 22)
                        .padding(.bottom, 10)
                }
            }

            // 보다가 얘기하고 싶어지는 자리. 여기서 바로 대화로 넘어간다.
            ReplyOptions(choices: [
                ReplyChoice(id: "talk", label: Phrasing.say("이 얘기 할래요", "이 얘기 할래"), isPrimary: true)
            ]) { _ in
                onPickGoal(goal)
                dismiss()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .padding(.top, entries.isEmpty ? 0 : 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PebbleTheme.surfaceMuted)
        .clipShape(
            .rect(
                topLeadingRadius: 0,
                bottomLeadingRadius: PebbleTheme.cardRadius,
                bottomTrailingRadius: PebbleTheme.cardRadius,
                topTrailingRadius: 0,
                style: .continuous
            )
        )
        .padding(.horizontal, 10)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func noteRow(_ note: PreviousNote) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(note.reached ? PebbleTheme.key : PebbleTheme.inkFaint.opacity(0.4))
                .frame(width: 6, height: 6)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 4) {
                Text(relative(note.date))
                    .font(PebbleTheme.label(11))
                    .foregroundStyle(PebbleTheme.inkFaint)

                if let review = note.review {
                    Text(review)
                        .font(PebbleTheme.body(15))
                        .foregroundStyle(PebbleTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let plan = note.plan {
                    planRow(plan)
                }
                MoodDrawingThumbnail(journalID: note.journalID, height: 70)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }

    /// 그때 스스로 정한 다음 걸음. 앱이 정해준 게 아니라는 게 중요하다 (§6).
    private func planRow(_ plan: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: "arrow.turn.down.right")
                .flipsForRightToLeftLayoutDirection(true)
                .font(.system(size: 10))
                .foregroundStyle(PebbleTheme.key)
                .padding(.top, 3)
            Text(plan)
                .font(PebbleTheme.body(14))
                .foregroundStyle(PebbleTheme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func expand(_ goal: String) {
        withAnimation(.easeInOut(duration: 0.28)) {
            expandedGoal = (expandedGoal == goal) ? nil : goal
        }
    }

    private func dotColor(for goal: String) -> Color {
        let latest = journals
            .filter { $0.isValidForDisplay && $0.subGoalUnwrapped == goal }
            .max { $0.dateUnwrapped < $1.dateUnwrapped }
        guard let latest else { return PebbleTheme.hairline }
        // 닿지 못한 기록도 회색일 뿐, 붉은색을 쓰지 않는다. 경고가 아니라 상태다.
        return latest.isGoalInUnwrapped ? PebbleTheme.key : PebbleTheme.inkFaint.opacity(0.45)
    }

    /// `RelativeDateTimeFormatter`를 그대로 쓰면 방금 만든 기록이 "0초 후에"로 나온다.
    /// 날짜 단위로 끊어서 사람이 말하듯 적는다.
    private func relative(_ date: Date) -> String {
        LeftAgo.label(for: date)
    }
}
