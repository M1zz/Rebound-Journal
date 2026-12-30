//
//  StoneBridgeView.swift
//  Mochimo
//
//  한 주를 징검다리로 그린다.
//
//  돌을 일직선에 늘어놓지 않고 위아래로 조금씩 어긋나게 둔다. 줄을 맞추면
//  달력 격자가 되고, 격자는 빈칸을 만들고, 빈칸은 못 지킨 날처럼 읽힌다.
//  어긋나게 놓아야 개울을 건너는 돌로 보인다.
//
//  밟지 않은 돌도 그 자리에 그대로 있다. 흐리게 그릴 뿐 지우지 않는다.
//

import SwiftUI
import LeeoKit

struct StoneBridgeView: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    let days: [StoneDay]
    let title: String
    let canGoForward: Bool
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onSelect: (StoneDay) -> Void
    let selected: Date?

    private let stoneWidth: CGFloat = 40

    /// 주의 차례. 옆으로 돌릴 때 어느 쪽에서 들어올지 정한다.
    private var weekIndex: Int {
        Int(((days.first?.date.timeIntervalSinceReferenceDate ?? 0) / 604_800).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            ZStack {
                stream
                stones
                    // 옆으로 돌리기: 주를 넘기면 그 주의 돌이 넘긴 쪽에서 들어온다.
                    .leeoPan(weekIndex)
            }
            .frame(height: 106)
        }
    }

    // MARK: 머리

    private var header: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(PebbleTheme.label(14))
                .foregroundStyle(PebbleTheme.inkFaint)

            Spacer()

            Button(action: onPrevious) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PebbleTheme.inkFaint)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("이전 주"))
            Button(action: onNext) {
                Image(systemName: "chevron.forward")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(canGoForward ? PebbleTheme.inkFaint : PebbleTheme.hairline)
                    .frame(width: 44, height: 44)
            }
            .disabled(!canGoForward)
            .accessibilityLabel(Text("다음 주"))
        }
        .padding(.horizontal, 4)
    }

    // MARK: 개울

    /// 돌이 놓인 자리. 물빛을 따로 쓰지 않고 바탕보다 한 겹 낮은 면으로만 표현한다.
    /// 파란 물을 넣으면 따뜻한 흙색 팔레트에서 혼자 튄다.
    private var stream: some View {
        // 위아래 밝기 차를 두면 어긋나게 놓인 돌들이 서로 다른 색으로 보인다.
        // 균일하게 깔고 테두리로만 면을 구분한다.
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(PebbleTheme.surfaceMuted.opacity(0.7))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(PebbleTheme.hairline.opacity(0.7), lineWidth: 1)
            }
            // 돌을 위아래로 어긋나게 놓았으므로(±6/8) 개울이 그만큼 넓어야 한다.
            // 딱 맞추면 올라간 돌과 그 햇빛이 윗변에 닿아, 돌이 카드에 끼인 것처럼 보인다.
            .frame(height: 90)
    }

    // MARK: 돌

    private var stones: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                stone(day, index: index)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
    }

    private func stone(_ day: StoneDay, index: Int) -> some View {
        // 홀수 번째 돌을 살짝 내려 어긋나게 놓는다.
        let drop: CGFloat = index.isMultiple(of: 2) ? -6 : 8

        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if day.state == .reached {
                        // 닿은 날에만 햇빛이 든다. 번지면 옆 돌과 뭉쳐 하나로 보이므로
                        // 돌 크기를 크게 벗어나지 않게 좁혀 둔다.
                        Ellipse()
                            .fill(PebbleTheme.sprout.opacity(0.4))
                            .frame(width: stoneWidth * 1.15, height: stoneWidth * 0.9)
                            .blur(radius: 4)
                    }

                    MochiShape()
                        .fill(fill(for: day))
                        .frame(width: stoneWidth, height: stoneWidth * 0.76)
                        .overlay {
                            if day.state == .untouched {
                                // 밟지 않은 돌은 지우지 않고 윤곽만 남긴다.
                                MochiShape()
                                    .stroke(PebbleTheme.inkFaint.opacity(0.35), lineWidth: 1)
                                    .frame(width: stoneWidth, height: stoneWidth * 0.76)
                            }
                            if differentiateWithoutColor && day.state == .reached {
                                // '색상 없이 구별': 닿은 날과 남기기만 한 날은 밝기만 달라서 햇빛 표시를 얹는다.
                                Image(systemName: "sun.max.fill")
                                    .font(.system(size: stoneWidth * 0.32))
                                    .foregroundStyle(PebbleTheme.ink.opacity(0.7))
                            }
                        }

                    if isSelected(day) {
                        MochiShape()
                            .stroke(PebbleTheme.key, lineWidth: 2)
                            .frame(width: stoneWidth * 1.28, height: stoneWidth * 0.98)
                    }
                }
                .frame(height: stoneWidth)

                Text(day.weekdayLabel)
                    .font(PebbleTheme.label(11))
                    .foregroundStyle(
                        day.isToday ? PebbleTheme.key : PebbleTheme.inkFaint
                    )
            }
            .offset(y: drop)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.accessibilityDescription)
        .accessibilityAddTraits(isSelected(day) ? [.isSelected] : [])
    }

    private func isSelected(_ day: StoneDay) -> Bool {
        guard let selected else { return false }
        return Calendar.current.isDate(selected, inSameDayAs: day.date)
    }

    private func fill(for day: StoneDay) -> LinearGradient {
        day.stoneFill
    }
}

extension StoneDay {

    /// 돌의 색.
    ///
    /// 닿지 못한 날에도 붉은색을 쓰지 않는다. 밝기만 다를 뿐 같은 돌이다 (§4).
    var stoneFill: LinearGradient {
        let colors: [Color] = switch state {
        case .reached:
            [PebbleTheme.sproutLit, PebbleTheme.sprout]
        case .recorded:
            [PebbleTheme.mochi.opacity(0.7), PebbleTheme.mochi]
        case .untouched:
            [PebbleTheme.hairline.opacity(0.5), PebbleTheme.hairline.opacity(0.35)]
        case .ahead:
            [PebbleTheme.hairline.opacity(0.22), PebbleTheme.hairline.opacity(0.16)]
        }

        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - 작은 징검다리

/// 한 주를 한 줄로 작게. 홈·대화 마무리·목표 목록처럼 곁들이는 자리에 쓴다.
///
/// 큰 징검다리(`StoneBridgeView`)와 같은 돌, 같은 색이다. 여기서 본 돌이
/// '지나온 길'의 돌과 같은 것이어야 이어진 기록으로 읽힌다.
/// 숫자는 두지 않는다 — 며칠 밟았는지는 돌의 밝기로만 보인다.
struct WeekStoneStrip: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    let days: [StoneDay]
    var stoneWidth: CGFloat = 34
    var showsWeekdays: Bool = true

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                VStack(spacing: 6) {
                    // 하루가 작은 찹쌀떡 하나.
                    MochiShape()
                        .fill(day.stoneFill)
                        .frame(width: stoneWidth, height: stoneWidth * 0.72)
                        .overlay {
                            if day.state == .untouched {
                                MochiShape()
                                    .stroke(PebbleTheme.inkFaint.opacity(0.45), style: .init(lineWidth: 1.5, dash: [3, 3]))
                            }
                            if day.isToday {
                                MochiShape()
                                    .stroke(PebbleTheme.key, lineWidth: stoneWidth > 26 ? 2 : 1.5)
                                    .padding(-stoneWidth * 0.1)
                            }
                            if differentiateWithoutColor && day.state == .reached {
                                Image(systemName: "sun.max.fill")
                                    .font(.system(size: stoneWidth * 0.32))
                                    .foregroundStyle(PebbleTheme.ink.opacity(0.7))
                            }
                        }
                        // 큰 징검다리처럼 어긋나게. 줄을 맞추면 달력 칸이 된다.
                        .offset(y: index.isMultiple(of: 2) ? -2 : 2)

                    if showsWeekdays {
                        Text(day.weekdayLabel)
                            .font(PebbleTheme.label(13))
                            .foregroundStyle(day.isToday ? PebbleTheme.key : PebbleTheme.inkFaint)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.accessibilityDescription)
            }
        }
    }
}
