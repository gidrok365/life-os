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
        let speechAuth = await Self.requestSpeechAuthorization()
        guard speechAuth == .authorized else {
            state = .unavailable("Нет доступа к распознаванию речи. Разрешите в Настройках iOS или введите текст.")
            return
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else {
            state = .unavailable("Нет доступа к микрофону. Разрешите в Настройках iOS или введите текст.")
            return
        }
        // Пока шли запросы разрешений, пользователь мог закрыть экран или нажать ещё раз.
        guard state != .recording, engine == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            // Только на устройстве, если поддерживается: голос не уходит на серверы Apple.
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            let engine = AVAudioEngine()
            // Без доступного входа (звонок, занятый микрофон, отключённая гарнитура) формат нулевой,
            // и installTap роняет приложение. Проверяем заранее.
            guard Self.installTap(engine.inputNode, request: req) else {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                state = .unavailable("Микрофон сейчас занят или недоступен. Попробуйте ещё раз или введите текст.")
                return
            }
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
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.finish()
        engine = nil; request = nil; task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if state == .recording { state = .idle }
    }

    // Колбэки аудио и распознавания приходят не на главном потоке — создаём их вне MainActor.
    // Swift 6: замыкание, созданное внутри @MainActor-класса, наследует изоляцию главного потока,
    // а iOS вызывает колбэк разрешения на фоновой очереди — это и роняло приложение при нажатии на микрофон.
    // Поэтому колбэк создаётся в nonisolated-функции.
    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in c.resume(returning: status) }
        }
    }

    nonisolated private static func installTap(_ node: AVAudioInputNode, request: SFSpeechAudioBufferRecognitionRequest) -> Bool {
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        return true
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
