import Foundation
@preconcurrency import Speech
@preconcurrency import AVFoundation

/// Распознавание речи на устройстве (ru-RU). Если распознавание недоступно, остаётся текстовый ввод.
@MainActor
@Observable
final class SpeechInput {
    enum State: Equatable { case idle, recording, unavailable(String) }

    var state: State = .idle
    var transcript = ""

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))

    var onDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func toggle() async {
        if state == .recording { stop() } else { await start() }
    }

    func start() async {
        guard let recognizer, recognizer.isAvailable else {
            state = .unavailable("Распознавание речи недоступно. Введите текст вручную.")
            return
        }
        let speechAuth = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speechAuth == .authorized else {
            state = .unavailable("Нет доступа к распознаванию речи. Разрешите в Настройках iOS или введите текст.")
            return
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else {
            state = .unavailable("Нет доступа к микрофону. Разрешите в Настройках iOS или введите текст.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            // Только на устройстве, если поддерживается: голос не уходит на серверы Apple.
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            let engine = AVAudioEngine()
            Self.installTap(engine.inputNode, request: req)
            engine.prepare()
            try engine.start()
            self.engine = engine
            self.request = req
            let prefix = transcript.isEmpty ? "" : transcript + " "
            task = recognizer.recognitionTask(with: req, resultHandler: Self.handler { [weak self] text, final in
                guard let self else { return }
                if let text { self.transcript = prefix + text }
                if final { self.stop() }
            })
            state = .recording
        } catch {
            stop()
            state = .unavailable("Не удалось включить микрофон. Введите текст вручную.")
        }
    }

    func stop() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        engine = nil; request = nil; task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if state == .recording { state = .idle }
    }

    // Колбэки аудио и распознавания приходят не на главном потоке — создаём их вне MainActor.
    nonisolated private static func installTap(_ node: AVAudioInputNode, request: SFSpeechAudioBufferRecognitionRequest) {
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func handler(_ update: @escaping @MainActor @Sendable (String?, Bool) -> Void)
        -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let final = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in
                update(text, final)
            }
        }
    }
}
