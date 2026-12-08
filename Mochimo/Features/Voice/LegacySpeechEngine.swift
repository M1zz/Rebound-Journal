//
//  LegacySpeechEngine.swift
//  Mochimo
//
//  iOS 18 ~ 25의 받아쓰기 — SFSpeechRecognizer.
//
//  기기 안에서만 받아쓴다(`requiresOnDeviceRecognition`). 서버 인식은 쓰지 않는다 —
//  "말한 것은 기기를 떠나지 않는다"는 약속이 OS 버전에 따라 달라지면 안 된다.
//  기기 안 인식이 없는 언어에서는 엔진을 만들지 않고, 대화는 글로 이어진다.
//  기기 안 인식에는 서버 인식의 1분 제한도 없다.
//
//  말이 한참 끊기면 인식기가 스스로 한 토막을 마무리한다. 그때는 그 토막을 확정하고
//  새 요청으로 이어 듣는다. 마이크는 그대로 열려 있어 사용자는 끊긴 줄 모른다.
//

import AVFoundation
import Foundation
import Speech

@MainActor
final class LegacySpeechEngine: SpeechEngine {

    private let recognizer: SFSpeechRecognizer
    private let report: (SpeechEvent) -> Void
    private let audioEngine = AVAudioEngine()
    private let feed = Feed()
    private var task: SFSpeechRecognitionTask?
    private var isFinishing = false
    /// 마이크 버스에 탭을 걸어 두었는가. 걸지 않았을 때는 입력 노드를 건드리지 않는다.
    private var hasTap = false
    /// 지금 토막에서 마지막으로 들린 흔들리는 글과, 토막을 시작한 때.
    private var pending = ""
    private var chunkStart = Date.now
    /// `finish()`가 마지막 토막을 기다리는 자리.
    private var lastWord: CheckedContinuation<Void, Never>?

    /// 이 기기 언어 가운데 기기 안에서 받아쓸 수 있는 말이 없으면 nil.
    init?(report: @escaping (SpeechEvent) -> Void) {
        let candidates = Locale.preferredLanguages.map(Locale.init(identifier:)) + [Locale.current]
        let usable = candidates.lazy
            .compactMap(SFSpeechRecognizer.init(locale:))
            .first { $0.isAvailable && $0.supportsOnDeviceRecognition }
        guard let usable else { return nil }
        recognizer = usable
        self.report = report
    }

    func begin() async throws {
        // 입력 노드를 처음 읽는 것부터 감싼다 — 마이크가 없거나 형식이 무효면 여기서도 예외가 난다
        // (→ ObjCGuard, `ModernSpeechEngine.startTap`).
        var node: AVAudioInputNode?
        var hasInput = false
        try ObjCGuard.perform {
            let found = self.audioEngine.inputNode
            let format = found.outputFormat(forBus: 0)
            hasInput = format.sampleRate > 0 && format.channelCount > 0
            node = found
        }
        guard hasInput, let input = node else { throw SpeechEngineError.noInput }

        listen()
        let block = Self.tapBlock(feed)
        try ObjCGuard.perform {
            // 같은 버스에 탭이 둘이면 예외다. 남은 것이 있을 수 있으니 먼저 걷는다.
            input.removeTap(onBus: 0)
            // 형식은 넘기지 않는다(nil = 버스의 지금 형식). 그사이 하드웨어 형식이 바뀌면 예외로 죽는다.
            input.installTap(onBus: 0, bufferSize: 4_096, format: nil, block: block)
            self.audioEngine.prepare()
        }
        hasTap = true
        // 엔진 켜기는 Swift 오류도 던지고 예외도 던진다. 둘 다 받는다.
        var startError: Error?
        do {
            try ObjCGuard.perform {
                do { try self.audioEngine.start() } catch { startError = error }
            }
        } catch {
            startError = error
        }
        if let startError {
            await cancel()
            throw startError
        }
    }

    func cancel() async {
        isFinishing = true
        tearDownAudio()
        task?.cancel()
        task = nil
        feed.request = nil
        release()
    }

    func finish() async {
        isFinishing = true
        tearDownAudio()

        if task != nil {
            feed.request?.endAudio()
            // 남은 말이 확정되기를 기다린다. 인식기가 답하지 않아도 화면을 붙잡지 않는다 —
            // 그때는 `SpeechCapture`가 흔들리던 글을 그대로 답으로 삼는다.
            let timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.release()
            }
            await withCheckedContinuation { lastWord = $0 }
            timeout.cancel()
        }
        task?.cancel()
        task = nil
        feed.request = nil
    }

    // MARK: - 인식

    private func listen() {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true   // 말하는 동안 화면에 글이 따라 나온다
        request.addsPunctuation = true
        feed.request = request
        pending = ""
        chunkStart = .now

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            // 인식기의 큐에서 불린다. 필요한 값만 꺼내 메인으로 넘긴다.
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let confidences = isFinal
                ? (result?.bestTranscription.segments.map { Double($0.confidence) } ?? [])
                : []
            let failed = error != nil
            Task { @MainActor [weak self] in
                self?.heard(text, isFinal: isFinal, confidences: confidences, failed: failed, from: request)
            }
        }
    }

    private func heard(_ text: String?, isFinal: Bool, confidences: [Double], failed: Bool,
                       from request: SFSpeechAudioBufferRecognitionRequest) {
        guard request === feed.request else { return }   // 이미 넘어간 토막의 늦은 알림

        if let text, !isFinal {
            pending = text
            report(.volatile(text))
            return
        }
        guard isFinal || failed else { return }

        // 토막이 끝났다. 확정 없이 오류로 닫혔어도(말이 없었다 등) 들린 데까지는 남긴다.
        report(.finalized(text ?? pending, confidences: confidences))
        task = nil
        if isFinishing {
            release()
        } else if failed, Date.now.timeIntervalSince(chunkStart) < 1 {
            // 열자마자 닫힌다 — 다시 열어도 같다. 맴돌지 않고 글로 넘긴다.
            feed.request = nil
            report(.failed)
        } else {
            listen()   // 이어 듣는다
        }
    }

    private func release() {
        lastWord?.resume()
        lastWord = nil
    }

    // MARK: - 마이크

    /// 탭을 걷고 엔진을 세운다. 여러 번 불러도 되고, 탭이 없어도 된다.
    private func tearDownAudio() {
        guard hasTap || audioEngine.isRunning else { return }
        hasTap = false
        // 둘을 따로 감싼다. 한 블록이면 탭 걷기가 어긋났을 때 엔진 세우기를 건너뛰어 마이크가 켜진 채 남는다.
        try? ObjCGuard.perform { self.audioEngine.inputNode.removeTap(onBus: 0) }
        try? ObjCGuard.perform { self.audioEngine.stop() }
    }

    /// 오디오 스레드와 메인이 함께 보는, 지금 듣고 있는 요청.
    private final class Feed: @unchecked Sendable {
        private let lock = NSLock()
        private var current: SFSpeechAudioBufferRecognitionRequest?
        var request: SFSpeechAudioBufferRecognitionRequest? {
            get { lock.withLock { current } }
            set { lock.withLock { current = newValue } }
        }
    }

    /// **오디오 스레드에서 돈다.** 메인 액터의 상태를 읽지 않게 격리 없는 정적 함수에서 만든다
    /// (→ `ModernSpeechEngine.tapBlock`).
    nonisolated private static func tapBlock(_ feed: Feed) -> AVAudioNodeTapBlock {
        { buffer, _ in feed.request?.append(buffer) }
    }
}
