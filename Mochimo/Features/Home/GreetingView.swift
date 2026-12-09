//
//  GreetingView.swift
//  Mochimo
//
//  홈에서 조약돌이 말을 거는 부분.
//
//  대화 화면과 달리 여기서는 **입력을 막지 않는다**. 홈은 차례를 주고받는 자리가
//  아니라 잠깐 들르는 자리라, 말이 끝나기를 기다리게 하면 열 때마다 붙잡히는 셈이 된다.
//  글자가 찍히는 동안에도 아래 목표 목록은 그대로 만질 수 있다.
//
//  타이핑은 앱을 연 뒤 한 번만 한다. 설정을 다녀오거나 대화를 닫고 돌아올 때마다
//  다시 찍히면 성가시다.
//

import SwiftUI

struct GreetingView: View {

    let lines: [GreetingLine]
    /// 지금 할 수 있는 답들. 비어 있으면 조약돌이 혼자 말하고 끝난다.
    let choices: [ReplyChoice]
    var onSelect: (ReplyChoice) -> Void
    /// 조약돌이 꺼낸 얘기 말고 내가 고를 수 있는 목표들. 누르면 그 얘기로 바로 대화가 열린다.
    var topics: [String] = []
    var onTopic: (String) -> Void = { _ in }
    /// 새 얘기를 적는 자리. 목표가 하나뿐이어도 다른 얘기로 넘어갈 길이 있어야 한다.
    var onNewTopic: (() -> Void)? = nil
    /// 글자가 늘어나는 동안 계속 불린다. 화면을 따라 내리는 데 쓴다.
    var onProgress: () -> Void = {}

    /// 이미 한 번 보여준 말들. 다시 들어와도 또 찍지 않는다.
    @Binding var shown: Set<UUID>

    @State private var typingID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(visible) { line in
                ChatBubble(speaker: .pebble) {
                    if line.id == typingID {
                        TypewriterText(text: line.text) {
                            shown.insert(line.id)
                            typingID = nil
                        }
                    } else {
                        Text(line.text)
                            .font(PebbleTheme.companionFont(17))
                            .foregroundStyle(PebbleTheme.ink)
                            .lineSpacing(5)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // 말이 다 끝난 뒤에 답할 자리를 연다. 질문이 찍히는 중에 선택지가 먼저
            // 떠 있으면 무엇에 답하는지 모른 채 누르게 된다.
            if isDone {
                answerArea
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: typingID)
        .animation(.easeOut(duration: 0.25), value: isDone)
        .task(id: lines.map(\.id)) { await reveal() }
        .onTapGesture { skip() }
    }

    private var visible: [GreetingLine] {
        lines.filter { shown.contains($0.id) || $0.id == typingID }
    }

    private var isDone: Bool {
        typingID == nil && lines.allSatisfy { shown.contains($0.id) }
    }

    // MARK: 답하기

    @ViewBuilder
    private var answerArea: some View {
        if !choices.isEmpty {
            ReplyOptions(choices: choices, onSelect: onSelect)
                .padding(.top, 16)
        }
        if !topics.isEmpty || onNewTopic != nil {
            TopicStrip(topics: topics, onSelect: onTopic, onNew: onNewTopic)
                .padding(.top, choices.isEmpty ? 16 : 8)
        }
    }

    // MARK: 등장

    /// 말들을 순서대로 하나씩 내보낸다.
    private func reveal() async {
        while !Task.isCancelled {
            guard let next = lines.first(where: { !shown.contains($0.id) }) else { return }

            // 홈에서는 뜸을 짧게 준다. 열자마자 점 세 개를 오래 보고 있으면 답답하다.
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            typingID = next.id
            onProgress()

            while !Task.isCancelled && typingID == next.id {
                try? await Task.sleep(for: .milliseconds(40))
                // 글자가 늘어나며 말풍선이 자라는 동안 화면도 같이 내린다.
                onProgress()
            }
            onProgress()
        }
    }

    private func skip() {
        guard let typingID else { return }
        TypingFeedback.shared.end()
        shown.insert(typingID)
        self.typingID = nil
    }
}

/// 다른 목표로 바로 얘기를 여는 작은 칩들.
///
/// 예전에는 메뉴 ▸ 내 목표 ▸ 목표 ▸ 다시 인사 ▸ 단추까지 다섯 걸음이었다.
/// 조약돌이 고른 얘기 바로 아래에 두어 한 번에 고르게 한다.
private struct TopicStrip: View {
    let topics: [String]
    var onSelect: (String) -> Void
    var onNew: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Phrasing.say("다른 얘기도 할 수 있어요", "다른 얘기도 할 수 있어"))
                .font(PebbleTheme.label(13))
                .foregroundStyle(PebbleTheme.inkFaint)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(topics, id: \.self) { topic in
                        Button {
                            TypingFeedback.shared.tap()
                            onSelect(topic)
                        } label: {
                            Text(topic)
                                .font(PebbleTheme.body(15))
                                .foregroundStyle(PebbleTheme.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(PebbleTheme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(PebbleTheme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("이 목표로 이야기해요"))
                    }
                    if let onNew {
                        Button {
                            TypingFeedback.shared.tap()
                            onNew()
                        } label: {
                            Label(String(localized: "새 얘기"), systemImage: "plus")
                                .font(PebbleTheme.body(15))
                                .foregroundStyle(PebbleTheme.key)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .overlay(Capsule().strokeBorder(PebbleTheme.key.opacity(0.5), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("새 목표를 적어요"))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
