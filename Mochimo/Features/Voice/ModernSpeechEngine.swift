//
//  ModernSpeechEngine.swift
//  Mochimo
//
//  iOS 26부터의 받아쓰기 — SpeechAnalyzer.
//
//  SFSpeechRecognizer의 세션당 1분 제한이 없어서, 사용자가 천천히, 멈칫거리며 말해도
//  끊기지 않는다 — 막힌 얘기를 할 때 그렇게 말하게 된다.
//

import AVFoundation
import Foundation
import Speech

@available(iOS 26.0, macOS 26.0, *)
@MainActor
final class ModernSpeechEngine: SpeechEngine {

    private let locale: Locale
    private let report: (SpeechEvent) -> Void
    private let audioEngine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    /// `analyzer` 를 실제로 켰는가(`start(inputSequence:)` 가 끝났는가). 켜지 않은 분석기에
    /// '끝까지 확정하고 마치기' 를 부르면 돌아오지 않을 수 있어, 그때는 바로 취소한다.
    private var analyzerStarted = false
    private var transcriber: SpeechTranscriber?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var analyzerFormat: AVAudioFormat?
    /// 마이크 버스에 탭을 걸어 두었는가. 걸지 않았을 때는 입력 노드를 건드리지 않는다.
    private var hasTap = false
    /// `finish()` 나 `cancel()` 을 불렀다. 뒤에서 늦게 끝난 준비는 마이크를 켜지 않고 물러난다.
    private var isDone = false

    /// 이 기기 언어 가운데 받아쓰기가 아는 말이 없으면 nil.
    init?(report: @escaping (SpeechEvent) -> Void) async {
        guard let locale = await Self.spokenLocale() else { return nil }
        self.locale = locale
        self.report = report
    }

    // 받아쓰기는 사용자가 실제로 말하는 언어를 따른다.
    // 기기 언어와 지역을 그대로 넘기면(예: 중국어 + 미국 지역) 인식 모델이 없다고 실패한다.
    // 그래서 기기 언어 순서대로 받아쓰기가 아는 가장 가까운 말을 고른다.
    private static func spokenLocale() async -> Locale? {
        let candidates = Locale.preferredLanguages.map(Locale.init(identifier:)) + [Locale.current]
        for candidate in candidates {
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: candidate) {
                return supported
            }
        }
        return nil
    }

    func begin() async throws {
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            // volatileResults — 말하는 동안 화면에 글이 따라 나온다. 사용자가 자기 말이
            // 잡히고 있다는 걸 눈으로 확인할 수 있어야 불안하지 않다.
            reportingOptions: [.volatileResults],
            attributeOptions: [.transcriptionConfidence]
        )
        self.transcriber = transcriber

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        analyzerStarted = false

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        inputContinuation = continuation

        resultsTask = Task { [weak self] in
            await self?.consume(transcriber)
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.prepareAssets(for: transcriber)
                guard !self.isDone else { return }
                self.analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
                    compatibleWith: [transcriber]
                )
                guard !self.isDone else { return }
                try await analyzer.start(inputSequence: stream)
                // 준비하는 사이 사용자가 멈췄다. 여기서 마이크를 켜면 화면은 멈춘 줄 아는데
                // 탭이 걸린 채 남고, 다음에 시작할 때 같은 버스에 탭을 또 걸다가 예외로 앱이 죽는다.
                // 멈추기는 이 분석기가 안 켜진 줄 알고 지나갔으니 여기서 끈다.
                guard !self.isDone else {
                    await analyzer.cancelAndFinishNow()
                    return
                }
                self.analyzerStarted = true
                try self.startTap()
            } catch {
                guard !self.isDone else { return }
                self.report(.failed)
            }
        }
    }

    /// 한국어 인식 모델이 없으면 내려받는다. 최초 1회만 걸린다.
    private func prepareAssets(for transcriber: SpeechTranscriber) async throws {
        if await AssetInventory.status(forModules: [transcriber]) != .installed,
           let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        try await AssetInventory.reserve(locale: locale)
    }

    func finish() async {
        isDone = true
        tearDownAudio()
        inputContinuation?.finish()
        inputContinuation = nil

        if analyzerStarted {
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        } else {
            // 준비 중에 멈췄다 — 분석기는 아직 켜지지 않았다. 켜지 않은 분석기에 확정을 부르면
            // 돌아오지 않아 `.finishing` 에 갇힐 수 있다. 확정할 말도 없으니 바로 끝낸다.
            await analyzer?.cancelAndFinishNow()
        }
        release()
    }

    func cancel() async {
        isDone = true
        tearDownAudio()
        inputContinuation?.finish()
        inputContinuation = nil
        resultsTask?.cancel()
        // 켠 분석기를 그냥 놓으면 모델을 쥔 채 남는다. 확정할 말은 없으니 바로 끝낸다.
        if analyzerStarted { await analyzer?.cancelAndFinishNow() }
        release()
    }

    private func release() {
        analyzerStarted = false
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
        transcriber = nil
    }

    // MARK: - 마이크

    /// 탭을 걷고 엔진을 세운다. 여러 번 불러도 되고, 탭이 없어도 된다.
    ///
    /// AVFAudio 는 어긋나면 NSException 을 던진다. 받아쓰기는 곁들이는 기능이라 잡아서 넘긴다
    /// (→ ObjCGuard).
    private func tearDownAudio() {
        guard hasTap || audioEngine.isRunning else { return }
        hasTap = false
        // 둘을 따로 감싼다. 한 블록이면 탭 걷기가 어긋났을 때 엔진 세우기를 건너뛰어 마이크가 켜진 채 남는다.
        try? ObjCGuard.perform { self.audioEngine.inputNode.removeTap(onBus: 0) }
        try? ObjCGuard.perform { self.audioEngine.stop() }
    }

    private func startTap() throws {
        // 입력 노드를 처음 읽는 것부터 감싼다 — 마이크가 없거나 형식이 무효면 여기서도 예외가 난다.
        var node: AVAudioInputNode?
        var hasInput = false
        try ObjCGuard.perform {
            let found = self.audioEngine.inputNode
            let format = found.outputFormat(forBus: 0)
            hasInput = format.sampleRate > 0 && format.channelCount > 0
            node = found
        }
        guard hasInput, let input = node else { throw SpeechEngineError.noInput }
        guard let continuation = inputContinuation else { return }

        let block = Self.tapBlock(target: analyzerFormat, continuation: continuation)
        try ObjCGuard.perform {
            // 같은 버스에 탭이 둘이면 예외다. 남은 것이 있을 수 있으니 먼저 걷는다.
            input.removeTap(onBus: 0)
            // 형식은 넘기지 않는다(nil = 버스의 지금 형식). 앞에서 읽어 둔 형식을 넘기면, 그사이
            // 블루투스 이어폰이 통화 모드로 바뀌는 등 하드웨어 형식이 달라졌을 때 "형식이
            // 하드웨어와 다르다" 는 예외로 죽는다. 변환은 블록이 받은 버퍼의 실제 형식으로 한다.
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
            tearDownAudio()
            throw startError
        }
    }

    /// 마이크가 버퍼를 건넬 때마다 부르는 블록. **오디오 스레드에서 돈다.**
    ///
    /// 그래서 이 블록은 메인 액터의 상태를 하나도 읽지 않는다. 필요한 것(목표 포맷 · 넘길 곳)은
    /// 탭을 걸 때 미리 받아 쥐고 들어간다.
    ///
    /// 예전에는 블록 안에서 `MainActor.assumeIsolated` 로 `converter` 를 읽었다.
    /// 오디오 스레드는 메인이 아니라서 그 자리에서 앱이 멈췄다(2.1.4 크래시 —
    /// AVFAudio 콜백 → `convert(_:)` → `assumeIsolated`). 메서드 안에서 만든 클로저는
    /// 메인 액터에 묶일 수 있으니, 블록은 격리 없는 정적 함수에서 만든다.
    nonisolated private static func tapBlock(
        target: AVAudioFormat?,
        continuation: AsyncStream<AnalyzerInput>.Continuation
    ) -> AVAudioNodeTapBlock {
        let bridge = TapBridge(target: target)
        return { buffer, _ in
            guard let prepared = bridge.convert(buffer) else { return }
            continuation.yield(AnalyzerInput(buffer: prepared))
        }
    }

    /// 마이크 포맷을 분석기가 받는 포맷으로 맞춘다. 오디오 스레드에서만 쓴다(탭 블록 하나가 쥔다).
    ///
    /// 변환기는 **들어온 버퍼의 형식**으로 만든다. 듣는 도중 마이크가 바뀌면(이어폰을 꽂거나 뺌)
    /// 형식도 바뀌는데, 처음 형식으로 만든 변환기에 다른 형식의 버퍼를 넣으면 한 조각도 못 건진다.
    private final class TapBridge: @unchecked Sendable {
        private let target: AVAudioFormat?
        private var converter: AVAudioConverter?
        private var source: AVAudioFormat?

        init(target: AVAudioFormat?) { self.target = target }

        func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
            guard let target, buffer.format != target else {
                return buffer   // 변환이 필요 없는 경우
            }
            guard buffer.format.sampleRate > 0, buffer.frameLength > 0 else { return nil }
            if converter == nil || source != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: target)
                source = buffer.format
            }
            guard let converter else { return nil }

            let ratio = target.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1_024
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }

            var consumed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if consumed {
                    status.pointee = .noDataNow
                    return nil
                }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            return error == nil && output.frameLength > 0 ? output : nil
        }
    }

    // MARK: - 결과

    private func consume(_ transcriber: SpeechTranscriber) async {
        do {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                if result.isFinal {
                    report(.finalized(text, confidences: result.text.runs.compactMap { $0.transcriptionConfidence }))
                } else {
                    report(.volatile(text))
                }
            }
        } catch {
            // 스트림이 끊겨도 지금까지 들은 말은 남는다.
            report(.volatile(""))
        }
    }
}
