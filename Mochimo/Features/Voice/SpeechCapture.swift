//
//  SpeechCapture.swift
//  Mochimo
//
//  음성 입력 (설계 고찰 §7, §8).
//
//  여기는 화면이 보는 상태(듣는 중 · 들린 글 · 신뢰도)만 쥔다. 실제로 듣는 일은
//  엔진이 한다 — iOS 26부터는 SpeechAnalyzer(`ModernSpeechEngine`), 그 아래는
//  SFSpeechRecognizer(`LegacySpeechEngine`). 화면은 어느 쪽인지 모른다.
//
//  어느 엔진이든 전사는 기기 안에서 끝나고, 오디오는 어디에도 저장하지 않는다.
//

import AVFoundation
import Foundation
import Speech

@MainActor
@Observable
final class SpeechCapture {

    enum Phase: Equatable {
        case idle
        /// 모델을 내려받거나 준비하는 중.
        case preparing
        case listening
        case finishing
        /// 마이크나 인식 권한이 없다. 텍스트로만 진행한다.
        case unavailable(String)
    }

    private(set) var phase: Phase = .idle

    /// 확정된 문장. 사용자가 말을 마치면 이게 답이 된다.
    private(set) var finalizedText: String = ""
    /// 아직 확정되지 않은, 실시간으로 흔들리는 부분.
    private(set) var volatileText: String = ""

    /// 0 ~ 1. 낮으면 재요청 대신 패러프레이즈 재확인으로 넘긴다 (§7).
    private(set) var confidence: Double?

    /// 이 값 아래면 정리해서 되묻는다.
    static let confidenceFloor: Double = 0.62

    var displayText: String {
        volatileText.isEmpty ? finalizedText
            : (finalizedText.isEmpty ? volatileText : finalizedText + " " + volatileText)
    }

    var isListening: Bool { phase == .listening }

    /// 되물어야 하는 상태인지. 인식이 흐릿할 때만 true.
    var needsConfirmation: Bool {
        guard let confidence else { return false }
        return confidence < Self.confidenceFloor && !finalizedText.isEmpty
    }

    // MARK: 내부

    private var engine: (any SpeechEngine)?
    /// 듣기를 한 번 시작할 때마다 오르는 번호. 준비(권한 창 · 모델 받기 · 세션 열기)는 오래 걸릴 수
    /// 있어서, 그사이 사용자가 멈추거나 다시 시작하면 늦게 끝난 옛 준비가 마이크를 켜면 안 된다.
    /// 번호가 달라졌으면 그 준비는 아무것도 하지 않고 물러나고, 옛 엔진의 늦은 알림도 버린다.
    private var generation = 0
    /// `stop()` 이 엔진의 남은 말을 확정하는 동안, 그 엔진의 번호.
    private var finishingGeneration: Int?
    private var confidenceSamples: [Double] = []

    // MARK: - 시작 / 정지

    func start() async {
        guard phase == .idle || isFailed else { return }
        reset()
        generation += 1
        // 이 시작의 번호. 아래에서 기다리는 사이(권한 창 · 언어 고르기 · 세션 열기) 사용자가 멈추거나
        // 화면을 닫으면 번호가 오른다. 그러면 깨어난 뒤에 마이크를 켜지 않고 물러난다 — 안 그러면
        // 화면이 사라진 뒤에 마이크가 켜지고, 세션이 녹음용으로 남아 조약돌 목소리가 조용해진다.
        let session = generation
        // 지난번이 어긋난 채 끝났으면 엔진이 남아 있을 수 있다. 깨끗이 하고 시작한다.
        await discardEngine()
        guard generation == session else { return }
        phase = .preparing

        let allowed = await requestPermission()
        guard generation == session else { return }
        guard allowed else {
            // 권한이 없어도 대화는 계속된다. 텍스트 입력이 늘 열려 있다.
            phase = .unavailable(String(localized: "마이크를 쓸 수 없어요. 적어주셔도 괜찮아요."))
            return
        }

        do {
            try await beginSession(session)
            guard generation == session else { return }
            phase = .listening
        } catch {
            guard generation == session else { return }
            await fail()
        }
    }

    /// 듣기를 열다가 어긋났다. 마이크 · 엔진 · 세션을 모두 놓고 텍스트로만 간다.
    ///
    /// 세션을 녹음용으로 붙잡은 채 두면 조약돌 목소리가 계속 비켜서 있게 된다.
    private func fail() async {
        generation += 1
        await discardEngine()
        if AudioSessionQueue.isRecording {
            try? await AudioSessionQueue.close()
            AudioSessionQueue.isRecording = false
        }
        phase = .unavailable(String(localized: "지금은 듣기가 어려워요. 적어주셔도 괜찮아요."))
    }

    /// 확정할 말 없이 엔진을 바로 놓는다.
    private func discardEngine() async {
        guard let engine else { return }
        self.engine = nil
        await engine.cancel()
    }

    /// 듣기를 멈추고 남은 말을 확정한다.
    func stop() async {
        guard phase == .listening || phase == .preparing else { return }
        phase = .finishing
        // 아직 준비 중이던 것이 있으면 늦게 끝나도 마이크를 켜지 못하게 한다.
        // 다만 지금 엔진이 마저 확정하는 말은 받아야 하니, 그 번호는 확정이 끝날 때까지 열어 둔다.
        finishingGeneration = generation
        generation += 1

        if let engine {
            self.engine = nil
            await engine.finish()
        }
        finishingGeneration = nil

        // 확정되지 않은 꼬리도 버리지 않는다. 사용자가 말한 건 말한 것이다.
        if !volatileText.isEmpty {
            finalizedText = displayText
            volatileText = ""
        }
        finalizedText = finalizedText.trimmingCharacters(in: .whitespacesAndNewlines)

        // 메인 스레드에서 끄지 않는다. 조약돌 목소리가 켜 둔 세션이 살아 있을 수 있다.
        try? await AudioSessionQueue.close()
        AudioSessionQueue.isRecording = false
        phase = .idle
    }

    func reset() {
        finalizedText = ""
        volatileText = ""
        confidence = nil
        confidenceSamples = []
    }

    private var isFailed: Bool {
        if case .unavailable = phase { return true }
        return false
    }

    // MARK: - 권한

    private func requestPermission() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speech else { return false }

        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - 세션

    private func beginSession(_ session: Int) async throws {
        guard let engine = await makeEngine(session) else { throw SpeechEngineError.unsupportedLanguage }
        guard generation == session else { throw CancellationError() }
        AudioSessionQueue.isRecording = true
        do {
            try await AudioSessionQueue.openForRecording()
        } catch {
            AudioSessionQueue.isRecording = false
            throw error
        }
        // 세션을 여는 사이 멈췄다. 방금 연 녹음용 세션을 도로 닫고 물러난다.
        guard generation == session else {
            try? await AudioSessionQueue.close()
            AudioSessionQueue.isRecording = false
            throw CancellationError()
        }
        self.engine = engine
        try await engine.begin()
    }

    private func makeEngine(_ session: Int) async -> (any SpeechEngine)? {
        // 옛 시작의 엔진이 늦게 알려도 지금 화면에 섞이지 않게, 알림에 번호를 붙인다.
        let report: (SpeechEvent) -> Void = { [weak self] in self?.apply($0, session: session) }
        if #available(iOS 26.0, macOS 26.0, *) {
            return await ModernSpeechEngine(report: report)
        }
        return LegacySpeechEngine(report: report)
    }

    // MARK: - 결과

    private func apply(_ event: SpeechEvent, session: Int) {
        guard generation == session || finishingGeneration == session else { return }
        switch event {
        case .volatile(let text):
            volatileText = text
        case .finalized(let text, let confidences):
            if !text.isEmpty {
                finalizedText = finalizedText.isEmpty ? text : finalizedText + " " + text
            }
            volatileText = ""
            absorb(confidences)
        case .failed:
            guard generation == session else { return }
            Task {
                guard self.generation == session else { return }
                await self.fail()
            }
        }
    }

    /// 구간별 신뢰도를 평균 낸다. 낮으면 §7의 재확인 흐름으로 넘어간다.
    private func absorb(_ values: [Double]) {
        guard !values.isEmpty else { return }
        confidenceSamples.append(contentsOf: values)
        confidence = confidenceSamples.reduce(0, +) / Double(confidenceSamples.count)
    }
}

// MARK: - 엔진

/// 엔진이 들은 것을 알리는 말.
enum SpeechEvent {
    /// 아직 흔들리는 글. 다음 알림이 이것을 통째로 바꾼다.
    case volatile(String)
    /// 확정된 한 토막. 앞서 확정된 글 뒤에 붙는다.
    case finalized(String, confidences: [Double])
    /// 듣기를 시작한 뒤에 실패했다.
    case failed
}

/// 마이크를 열고 들은 말을 글로 알린다. 오디오 세션은 `SpeechCapture`가 열고 닫는다.
///
/// 한 엔진은 한 번만 듣는다. `finish()` 나 `cancel()` 뒤에는 다시 쓰지 않는다.
@MainActor
protocol SpeechEngine: AnyObject {
    func begin() async throws
    /// 마이크를 닫고 남은 말을 마저 알린 뒤 돌아온다.
    func finish() async
    /// 확정할 말 없이 마이크와 인식을 바로 놓는다. 준비 중이어도, 여러 번 불러도 된다.
    func cancel() async
}

enum SpeechEngineError: Error {
    case noInput
    case unsupportedLanguage
}
