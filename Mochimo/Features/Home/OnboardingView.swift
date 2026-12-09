//
//  OnboardingView.swift
//  Mochimo
//
//  처음 연 사람에게 세 장으로 알려 준다 — 누가 곁에 있는지, 무엇이 남는지,
//  그리고 첫 행동 하나(목표 하나 적어두기).
//
//  설명을 늘어놓지 않는다. 장마다 한 문장 제목과 한두 문장, 그리고 앱에서
//  실제로 보게 될 것(친구 · 말풍선 · 한 주의 찹쌀떡)을 작게 보여 준다.
//  한 번만 뜨고, 어느 장에서든 건너뛸 수 있다.
//

import SwiftUI

struct OnboardingView: View {

    /// 어떻게 나갔는지. 루트가 이걸 보고 목표 적기를 연다.
    enum Exit {
        case addGoal
        case later
        case skipped
    }

    let finish: (Exit) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = Self.firstStep

    private static let steps = 3

    /// 확인 · 스크린샷용: 실행 인자 `-debug.onboardingStep 2` 면 그 장부터 연다.
    private static var firstStep: Int {
        #if DEBUG
        min(max(UserDefaults.standard.integer(forKey: "debug.onboardingStep"), 0), steps - 1)
        #else
        0
        #endif
    }

    var body: some View {
        ZStack {
            PebbleTheme.canvas.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ViewThatFits(in: .vertical) {
                    page.frame(maxHeight: .infinity)
                    ScrollView { page }
                }
                .id(step)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
                footer
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.88), value: step)
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: - 틀

    private var header: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(0..<Self.steps, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? PebbleTheme.key : PebbleTheme.inkFaint.opacity(0.3))
                        .frame(width: index == step ? 18 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(step + 1) / \(Self.steps)"))

            Spacer()

            if step < Self.steps - 1 {
                Button("건너뛰기") { finish(.skipped) }
                    .font(PebbleTheme.label(15))
                    .foregroundStyle(PebbleTheme.inkSoft)
                    .frame(minHeight: 44)
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, PebbleTheme.gutter)
        .padding(.top, 8)
    }

    private var page: some View {
        Group {
            switch step {
            case 0: friend
            case 1: talk
            default: firstGoal
            }
        }
        .padding(.horizontal, PebbleTheme.gutter)
        .padding(.vertical, 20)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if step < Self.steps - 1 {
                primary("다음") { step += 1 }
            } else {
                primary("목표 하나 적어두기") { finish(.addGoal) }
                Button("나중에") { finish(.later) }
                    .font(PebbleTheme.label(15))
                    .foregroundStyle(PebbleTheme.inkSoft)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, PebbleTheme.gutter)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 520)
    }

    private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(PebbleTheme.body(17).weight(.semibold))
                .foregroundStyle(PebbleTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(MochiButtonStyle())
    }

    private func heading(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(spacing: 14) {
            Text(title)
                .font(PebbleTheme.title(26))
                .foregroundStyle(PebbleTheme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(PebbleTheme.body(17))
                .foregroundStyle(PebbleTheme.inkSoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 1. 곁에 있는 친구

    private var friend: some View {
        VStack(spacing: 32) {
            PebbleView(mood: .warm, size: 170)
                .accessibilityHidden(true)
            heading(
                "말랑한 친구가 기다리고 있었어요",
                "모찌모는 친구와 이야기하듯 하루를 돌아보는 일기장이에요. 뜻대로 안 된 날에도 괜찮아요."
            )
        }
    }

    // MARK: - 2. 친구가 먼저 묻고, 세 가지가 남는다

    private var talk: some View {
        VStack(spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom, spacing: 10) {
                    PebbleView(mood: .listening, size: 52)
                    ChatBubble(speaker: .pebble) {
                        Text("오늘 어땠는지, 잠깐 같이 볼까요?")
                            .font(PebbleTheme.companionFont(18))
                            .foregroundStyle(PebbleTheme.ink)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(Self.keeps, id: \.self) { label in
                        Text(LocalizedStringKey(label))
                            .font(PebbleTheme.label(14))
                            .foregroundStyle(PebbleTheme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(PebbleTheme.mochi.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
            .accessibilityHidden(true)

            heading(
                "친구가 먼저 물어봐요",
                "답을 고르거나 적으면 이 세 가지가 차곡차곡 남아요. 적기 힘든 날엔 말로 해도 돼요."
            )
        }
    }

    // MARK: - 3. 첫 행동

    private var firstGoal: some View {
        VStack(spacing: 32) {
            WeekStoneStrip(days: Self.sampleWeek, stoneWidth: 38, showsWeekdays: false)
                .frame(maxWidth: 360)
                .accessibilityHidden(true)
            heading(
                "향하는 곳 하나만 정해 볼까요?",
                "목표를 정해 두면 해낸 날도 막힌 날도 친구가 함께 지켜봐요."
            )
        }
    }

    /// 대화가 끝나면 남는 세 가지. 기록 화면의 제목과 같은 말이다.
    private static let keeps = ["있었던 일", "그때 기분", "다음에 해볼 것"]

    /// 보여 주기만 하는 한 주. 저장하지 않는다.
    private static var sampleWeek: [StoneDay] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let states: [StoneDay.State] = [.reached, .recorded, .untouched, .reached, .reached, .ahead, .ahead]
        return states.enumerated().map { index, state in
            StoneDay(
                date: calendar.date(byAdding: .day, value: index - 4, to: today) ?? today,
                state: state,
                isToday: index == 4
            )
        }
    }
}

#Preview {
    OnboardingView { _ in }
}
