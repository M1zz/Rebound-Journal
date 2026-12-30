//
//  Keepsake.swift
//  Mochimo
//
//  조용한 날, 모찌모가 지난 기록에서 하나를 꺼낸다.
//
//  오늘 얘기를 이미 남긴 날에는 모찌모가 더 물을 것이 없다. 그래서 예전에는
//  "오늘은 그냥 옆에 있을게요" 한 줄이 전부였고, 오래 쓴 사람일수록 다시 열 까닭이
//  없었다. 쌓인 기록은 찾아가야만 보였다.
//
//  이제 그 자리에서 내가 남긴 말 하나를 돌려준다. 지켜야 할 것은 그대로다.
//
//   - 평가하지 않는다. 내가 쓴 말을 그대로 인용할 뿐, 잘했다 못했다를 붙이지 않는다.
//   - 하나만 꺼낸다. 줄줄이 늘어놓으면 돌아보기가 아니라 보고서다.
//   - 하루 동안은 같은 것을 꺼낸다. 열 때마다 바뀌면 방금 읽은 말이 사라진다.
//   - 아무것도 요구하지 않는다. 보고 닫아도 되고, 눌러서 그날로 가도 된다.
//

import Foundation

struct Keepsake: Equatable {
    /// 모찌모가 하는 말.
    let line: String
    /// 꺼낸 기록이 있는 날. 그날의 기록으로 데려갈 때 쓴다. 날을 가리키지 않는 말이면 nil.
    let day: Date?
}

extension ProgressObserver {

    /// 이만큼의 날에 이야기를 남겼을 때 한 번 짚어 준다. 세어서 보여 주는 자리가 아니라,
    /// 그 날 하루만 지나가듯 말한다.
    static let keepsakeMilestones: Set<Int> = [10, 20, 30, 50, 75, 100, 150, 200, 250, 300, 365, 500, 730, 1000]

    /// 꺼낼 만큼 지난 기록이라고 보는 날 수. 엊그제 쓴 말을 돌려주면 되새김이 아니라 되풀이다.
    static let keepsakeMinimumAge = 14

    /// 오늘 꺼낼 지난 기록 하나. 꺼낼 것이 없으면 nil — 그때는 예전처럼 조용히 있는다.
    ///
    /// 고르는 차례:
    ///  1. 꼭 일 년 · 반년 · 석 달 · 한 달 · 일주일 전 오늘 남긴 말
    ///  2. 이야기 나눈 날이 딱 떨어지는 수가 된 날
    ///  3. 해낸 날에 적어 둔 말과 그냥 오래된 말을, 날마다 하나씩 돌아가며
    static func keepsake(
        journals: [JournalData],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Keepsake? {
        let today = calendar.startOfDay(for: now)
        let written = journals
            .filter { $0.isValidForDisplay && calendar.startOfDay(for: $0.dateUnwrapped) < today }
            .compactMap { journal -> Remembered? in
                guard let goal = nonEmptyText(journal.subGoal) ?? nonEmptyText(journal.mainGoal),
                      let said = nonEmptyText(journal.review) ?? nonEmptyText(journal.nextPlan) else { return nil }
                return Remembered(goal: goal, said: said, date: journal.dateUnwrapped, reached: journal.isGoalInUnwrapped)
            }
            .sorted { $0.date < $1.date }

        // 1. 돌아온 날. 가장 먼 날부터 본다 — 일 년 전 오늘은 일 년에 하루뿐이다.
        let anniversaries: [(DateComponents, String)] = [
            (DateComponents(year: -1), String(localized: "일 년 전 오늘")),
            (DateComponents(month: -6), String(localized: "반년 전 오늘")),
            (DateComponents(month: -3), String(localized: "석 달 전 오늘")),
            (DateComponents(month: -1), String(localized: "한 달 전 오늘")),
            (DateComponents(day: -7), String(localized: "일주일 전 오늘"))
        ]
        for (back, when) in anniversaries {
            guard let day = calendar.date(byAdding: back, to: today),
                  // 3월 31일에서 한 달을 빼면 2월 말이 된다. 날이 어긋나면 '오늘'이 아니다.
                  back.day != nil || calendar.component(.day, from: day) == calendar.component(.day, from: today),
                  let found = written.last(where: { calendar.isDate($0.date, inSameDayAs: day) }) else { continue }
            return Keepsake(line: quoteLine(found, when: when), day: found.date)
        }

        // 2. 이야기 나눈 날 수. 오늘 남겨서 그 수가 된 날에만 말한다.
        let live = journals.filter(\.isValidForDisplay)
        if live.contains(where: { calendar.isDate($0.dateUnwrapped, inSameDayAs: now) }) {
            let days = Set(live.map { calendar.startOfDay(for: $0.dateUnwrapped) }).count
            if keepsakeMilestones.contains(days) {
                return Keepsake(
                    line: Phrasing.say(
                        String(localized: "오늘로 우리가 이야기 나눈 날이 \(days)일이 됐어요.", locale: AppLanguage.locale),
                        String(localized: "오늘로 우리가 이야기 나눈 날이 \(days)일이 됐어.", locale: AppLanguage.locale)
                    ),
                    day: nil
                )
            }
        }

        // 3. 오래된 말 하나. 날마다 다음 것으로 넘어간다.
        let old = written.filter {
            (calendar.dateComponents([.day], from: calendar.startOfDay(for: $0.date), to: today).day ?? 0) >= keepsakeMinimumAge
        }
        guard !old.isEmpty else { return nil }
        let found = old[Phrasing.dayNumber(now, calendar: calendar) % old.count]

        if found.reached {
            let quote = condensedQuote(found.said)
            return Keepsake(
                line: Phrasing.say(
                    String(localized: "'\(found.goal)', 해낸 날엔 '\(quote)'라고 적으셨어요."),
                    String(localized: "'\(found.goal)', 해낸 날엔 '\(quote)'라고 적었어.")
                ),
                day: found.date
            )
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: found.date), to: today).day ?? 0
        let when = days <= 30 ? String(localized: "얼마 전에") : String(localized: "한참 전에")
        return Keepsake(line: quoteLine(found, when: when), day: found.date)
    }

    // MARK: 보조

    private struct Remembered {
        let goal: String
        let said: String
        let date: Date
        let reached: Bool
    }

    /// 어느 목표 얘기였는지 대고, 그때 쓴 말을 그대로 인용한다. 앱이 요약하면 남의 말이 된다.
    private static func quoteLine(_ found: Remembered, when: String) -> String {
        let quote = condensedQuote(found.said)
        return Phrasing.say(
            String(localized: "'\(found.goal)'에 대해 \(when) '\(quote)'라고 적으셨어요."),
            String(localized: "'\(found.goal)'에 대해 \(when) '\(quote)'라고 적었어.")
        ).fixingCase(around: when)
    }

    /// 인용할 만큼만 잘라낸다. 끝의 마침표는 뗀다 — 따옴표 안에 남으면 문장부호가 겹친다.
    private static func condensedQuote(_ text: String) -> String {
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = clean.last, ".!?…".contains(last) {
            clean.removeLast()
        }
        guard clean.count > 40 else { return clean }
        return clean.prefix(40).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private static func nonEmptyText(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
}
