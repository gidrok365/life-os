import AppIntents
import SwiftUI

/// Мост между App Intents и интерфейсом: действие выполняется при открытии приложения.
@MainActor
enum IntentRouter {
    static weak var model: AppModel?
    static var queued: PendingAction?

    static func route(_ a: PendingAction) {
        if let model { model.pending = a } else { queued = a }
    }
}

struct QuickNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Быстрая запись"
    static let description = IntentDescription("Открывает LIFE OS для короткой записи в дневник.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.route(.quickNote)
        return .result()
    }
}

struct VoiceInputIntent: AppIntent {
    static let title: LocalizedStringResource = "Голосовой ввод"
    static let description = IntentDescription("Открывает голосовой ввод: самочувствие и задачи одной фразой.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.route(.voice)
        return .result()
    }
}

struct NewTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Новая задача"
    static let description = IntentDescription("Создаёт задачу в LIFE OS на сегодня.")
    static let openAppWhenRun = true

    @Parameter(title: "Задача", requestValueDialog: "Что нужно сделать?")
    var taskTitle: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.route(.newTask(taskTitle))
        return .result()
    }
}

struct LifeOSShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuickNoteIntent(), phrases: ["Быстрая запись в \(.applicationName)", "Запись в \(.applicationName)"],
                    shortTitle: "Быстрая запись", systemImageName: "square.and.pencil")
        AppShortcut(intent: VoiceInputIntent(), phrases: ["Голосовой ввод в \(.applicationName)", "Надиктовать в \(.applicationName)"],
                    shortTitle: "Голосовой ввод", systemImageName: "mic")
        AppShortcut(intent: NewTaskIntent(), phrases: ["Новая задача в \(.applicationName)", "Добавить задачу в \(.applicationName)"],
                    shortTitle: "Новая задача", systemImageName: "plus.circle")
    }
}
