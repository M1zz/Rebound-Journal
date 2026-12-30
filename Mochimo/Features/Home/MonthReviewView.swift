//
//  MonthReviewView.swift
//  Mochimo
//
//  한 달 돌아보기 (프로). 한 달 동안 남긴 것을 한 장으로 본다.
//
//  기록 하나하나는 무료로 언제든 본다(지나온 길). 여기서 파는 것은 **모아 보는 눈**이다 —
//  기록한 날, 해낸 일, 넘어졌다가 다시 해낸 일, 가장 오래 붙든 목표, 그리고 이달의 한 줄.
//  숫자로 몰아세우지 않는다. 빈 달도 그대로 둔다.
//
//  들어오는 길은 지나온 길의 카드 하나뿐이다. 무료로 쓰는 사람이 그 카드를 눌렀을 때만 결제 화면이 뜬다
//  (→ docs/BUSINESS.md "페이월이 뜨는 자리").
//

import SwiftUI
import SwiftData
import LeeoKit

/// 한 달 치 기록을 모은 것. 화면과 떨어진 순수 계산이라 시험이 같은 함수를 부른다.
struct MonthReview: Equatable {
    /// 기록을 남긴 날 수.
    var recordedDays = 0
    /// 해낸 기록 수.
    var reached = 0
    /// 넘어졌던 일을 다시 해낸 기록 수.
    var reboundsOvercome = 0
    /// 가장 많이 기록한 목표.
    var topGoal: String?
    /// 이달의 한 줄 — 해낸 날 남긴 느낀 점 가운데 가장 최근 것. 없으면 아무 날의 가장 최근 것.
    var line: String?
    /// 그달의 기분을 날짜 순서로. 하루에 하나 — 그날 마지막으로 남긴 것. 0(힘듦) ~ 4(좋음).
    var moods: [Mood] = []

    struct Mood: Equatable {
        var day: Date
        var value: Int
    }

    var isEmpty: Bool { recordedDays == 0 }

    static func make(journals: [JournalData], month: Date, calendar: Calendar = .current) -> MonthReview {
        let inMonth = journals
            .filter { !$0.hasDeletedUnwrapped }
            .filter { $0.date.map { calendar.isDate($0, equalTo: month, toGranularity: .month) } ?? false }
            .sorted { $0.dateUnwrapped > $1.dateUnwrapped }

        var review = MonthReview()
        review.recordedDays = Set(inMonth.map { calendar.startOfDay(for: $0.dateUnwrapped) }).count
        review.reached = inMonth.filter(\.isGoalInUnwrapped).count
        review.reboundsOvercome = inMonth.filter { $0.isGoalInUnwrapped && $0.linkedReboundId != nil }.count

        let goals = inMonth.compactMap { nonEmpty($0.subGoal) }
        let counts = Dictionary(goals.map { ($0, 1) }, uniquingKeysWith: +)
        // 같은 수면 이달에 더 최근에 붙든 것.
        review.topGoal = goals.first { counts[$0] == counts.values.max() }

        review.line = inMonth.filter(\.isGoalInUnwrapped).lazy.compactMap { nonEmpty($0.review) }.first
            ?? inMonth.lazy.compactMap { nonEmpty($0.review) }.first

        // inMonth 는 최근 것부터라 날마다 처음 만나는 것이 그날의 마지막 기분이다.
        let byDay = Dictionary(inMonth.compactMap { journal in
            journal.emotionValue.map { (calendar.startOfDay(for: journal.dateUnwrapped), min(max($0, 0), 4)) }
        }, uniquingKeysWith: { latest, _ in latest })
        review.moods = byDay.map { Mood(day: $0.key, value: $0.value) }.sorted { $0.day < $1.day }
        return review
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

struct MonthReviewView: View {

    @Environment(\.dismiss) private var dismiss
    @Query private var journals: [JournalData]
    @State private var month = Date()

    private let calendar = Calendar.current

    var body: some View {
        let review = MonthReview.make(journals: journals, month: month, calendar: calendar)

        ZStack {
            PebbleTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        monthPicker

                        VStack(alignment: .leading, spacing: 18) {
                            if review.isEmpty {
                                SoftCard(background: PebbleTheme.surfaceMuted) {
                                    Text("이달 기록 없음")
                                        .font(PebbleTheme.body(16))
                                        .foregroundStyle(PebbleTheme.inkSoft)
                                }
                            } else {
                                counts(review)
                                // 하나뿐이면 흐름이 아니다.
                                if review.moods.count > 1 { MoodFlow(moods: review.moods) }
                                if let goal = review.topGoal {
                                    block(title: String(localized: "가장 많이 붙든 목표"), text: goal)
                                }
                                if let line = review.line {
                                    block(title: String(localized: "이달의 한 줄"), text: line)
                                }
                            }
                        }
                        // 옆으로 돌리기: 달을 넘기면 그달의 내용이 넘긴 쪽에서 들어온다.
                        .leeoPan(monthIndex)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack {
            Text("한 달 돌아보기")
                .font(PebbleTheme.title(20))
                .foregroundStyle(PebbleTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PebbleTheme.inkFaint)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel(Text("닫기"))
        }
        .padding(.horizontal, 18)
        .padding(.top, PebbleTheme.sheetHeaderTop)
    }

    // MARK: - 달 고르기

    private var canGoForward: Bool {
        !calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    private var monthPicker: some View {
        HStack {
            Button { move(-1) } label: {
                Image(systemName: "chevron.backward").frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("이전 달"))
            Spacer()
            Text(monthTitle)
                .font(PebbleTheme.label(16))
                .foregroundStyle(PebbleTheme.ink)
            Spacer()
            Button { move(1) } label: {
                Image(systemName: "chevron.forward").frame(width: 44, height: 44)
            }
            .disabled(!canGoForward)
            .accessibilityLabel(Text("다음 달"))
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(PebbleTheme.key)
    }

    /// 달의 차례. 옆으로 돌릴 때 어느 쪽에서 들어올지 정한다.
    private var monthIndex: Int {
        calendar.component(.year, from: month) * 12 + calendar.component(.month, from: month)
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: month)
    }

    private func move(_ delta: Int) {
        guard delta < 0 || canGoForward, let moved = calendar.date(byAdding: .month, value: delta, to: month) else { return }
        TypingFeedback.shared.tap()
        withAnimation(.easeInOut(duration: 0.22)) { month = moved }
    }

    // MARK: - 조각

    private func counts(_ review: MonthReview) -> some View {
        HStack(spacing: 10) {
            tile(review.recordedDays, String(localized: "기록한 날"))
            tile(review.reached, String(localized: "해낸 일"))
            tile(review.reboundsOvercome, String(localized: "다시 해낸 일"))
        }
    }

    private func tile(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 6) {
            Text(value, format: .number)
                .font(PebbleTheme.title(28))
                .foregroundStyle(PebbleTheme.key)
                // 달을 넘기면 숫자가 굴러서 바뀐다.
                .leeoRolling(value)
            Text(label)
                .font(PebbleTheme.label(12))
                .foregroundStyle(PebbleTheme.inkFaint)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(PebbleTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func block(title: String, text: String) -> some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(PebbleTheme.label(17))
                    .foregroundStyle(PebbleTheme.inkFaint)
                Text(text)
                    .font(PebbleTheme.body(17))
                    .foregroundStyle(PebbleTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 그달의 기분을 징검돌로 놓는다. 좋은 날은 높고 밝게, 힘든 날은 낮고 짙게 — 색을 못 가려도 높낮이로 읽힌다.
/// 평균도 점수도 적지 않는다. 기록이 없는 날은 비워 두지 않고 다음 돌로 잇는다.
private struct MoodFlow: View {
    let moods: [MonthReview.Mood]

    private static let colors = [PebbleTheme.pebbleShade, PebbleTheme.pebbleMid, PebbleTheme.sproutLit,
                                 PebbleTheme.mochi, PebbleTheme.sunlight]

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("기분 흐름")
                    .font(PebbleTheme.label(17))
                    .foregroundStyle(PebbleTheme.inkFaint)
                HStack(spacing: 2) {
                    ForEach(moods, id: \.day) { mood in
                        Ellipse()
                            .fill(Self.colors[mood.value])
                            .overlay { Ellipse().strokeBorder(PebbleTheme.inkFaint.opacity(0.35), lineWidth: 1) }
                            .frame(maxWidth: 28)
                            .frame(height: 14)
                            .offset(y: CGFloat(2 - mood.value) * 13)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 70)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("기분 흐름"))
        .accessibilityValue(Text(verbatim: spoken))
    }

    /// "11월 3일 괜찮아요, 11월 5일 좋아요"
    private var spoken: String {
        let steps = ConversationScript.emotionSteps
        return moods.map { mood in
            let day = mood.day.formatted(.dateTime.month().day().locale(AppLanguage.locale))
            return "\(day) \(steps[mood.value].label)"
        }
        .joined(separator: ", ")
    }
}
