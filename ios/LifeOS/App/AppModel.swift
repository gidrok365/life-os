import Foundation
import SwiftUI
import WidgetKit
import LifeOSCore

enum Tab: Hashable { case today, plan, journal, more }

/// Действия, которые приходят извне: App Intents (Siri, «Команды»), уведомления.
enum PendingAction: Equatable {
    case voice
    case quickNote
    case newTask(String)
}

/// Единое состояние приложения. Данные — расшифрованный снимок из `LifeStore`; запись — сразу в базу.
@MainActor
@Observable
final class AppModel {
    private(set) var store: LifeStore?
    private(set) var photos: PhotoStore?
    var startupError: String?
    /// Ключ базы пропал из Keychain (переподпись другим Apple ID): старая база отложена, нужна резервная копия.
    var keyLostNotice = false

    private(set) var data = LifeData()
    private(set) var settings = AppSettings()

    var today = Days.today()
    var nowMin = Clock.nowMin()
    /// Момент, от которого построен план («перестроить от текущего времени» сдвигает его).
    var planFromMin = Clock.nowMin()

    var tab: Tab = .today
    var toast: String?
    var pending: PendingAction?
    var showVoice = false

    // ИИ
    var aiBusy = false
    var memorySuggestions: [String] = []
    var lastAiNotice = ""

    init() {}

    // MARK: - Запуск

    func start() {
        guard store == nil else { return }
        do {
            try DataLocation.prepare()
            if !Keychain.hasDatabaseKey, FileManager.default.fileExists(atPath: DataLocation.database.path) {
                DataLocation.setAsideUnreadableDatabase()
                keyLostNotice = true
            }
            let key = try Keychain.databaseKey()
            let cipher = AESGCMCipher(keyData: key)
            let s = try LifeStore(path: DataLocation.database.path, cipher: cipher)
            DataLocation.protectDatabaseFiles()
            store = s
            photos = PhotoStore(cipher: cipher)
            #if DEBUG
            TestSupport.applyLaunchArguments(self, store: s)
            nowMin = Clock.nowMin()
            planFromMin = nowMin
            #endif
            settings = try s.loadSettings()
            reload()
            IntentRouter.model = self
            if let q = IntentRouter.queued { pending = q; IntentRouter.queued = nil }
            importSharedInbox()
            refreshDay()
        } catch {
            startupError = "Не удалось открыть данные. Разблокируйте iPhone и откройте приложение снова."
        }
    }

    func reload() {
        guard let store else { return }
        do { data = try store.load() } catch { show("Ошибка чтения данных") }
        publishWidgetSnapshot()
    }

    /// Вызывается при возврате в приложение и раз в минуту.
    func refreshDay() {
        let newToday = Days.today()
        nowMin = Clock.nowMin()
        if newToday != today {
            today = newToday
            planFromMin = nowMin
        }
        if let store, (try? store.generateDueSummaries(today: today, settings: settings, current: data))?.isEmpty == false {
            reload()
        }
    }

    func show(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if toast == text { toast = nil }
        }
    }

    /// Выполняет запись и перечитывает снимок.
    func write(_ ok: String? = nil, _ body: (LifeStore) throws -> Void) {
        guard let store else { return }
        do {
            try body(store)
            reload()
            if let ok { show(ok) }
        } catch {
            show("Не удалось сохранить")
        }
    }

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        var s = settings
        change(&s)
        guard s != settings else { return }
        settings = s
        try? store?.saveSettings(s)
        publishWidgetSnapshot()
    }

    // MARK: - Производные значения

    var checkInToday: CheckIn? { data.checkIn(today) }
    var healthToday: [String: Double] { data.health(for: today) }
    var readiness: Int? { LocalEngine.readiness(checkInToday, health: healthToday) }
    var mode: DayMode { LocalEngine.mode(readiness) }
    var tasksToday: [TaskItem] { data.tasks(for: today) }

    var plan: PlanResult {
        PlanBuilder.build(tasks: tasksToday, mode: mode, dayStart: settings.dayStartMin, dayEnd: settings.dayEndMin,
                          lunch: settings.lunchMin, nowMin: planFromMin)
    }

    /// Главные задачи на сегодня: сначала по времени, затем по приоритету.
    var topTasks: [TaskItem] {
        tasksToday.filter { !$0.done }.sorted {
            ($0.startMin ?? 9999, -$0.priority, $0.id) < ($1.startMin ?? 9999, -$1.priority, $1.id)
        }
    }

    var safetyAlert: SafetyAlert? { LifeLogic.safetyAlert(data, settings: settings, today: today) }
    var dayContext: DayContext { LifeLogic.dayContext(data, settings: settings, today: today, nowMin: nowMin) }
    var patterns: [String] { LifeLogic.patterns(data, today: today) }
    var recoveryDays: Int? { LifeLogic.recoveryDays(data, settings: settings, today: today) }
    func goalTitle(_ id: Int64?) -> String? { id.flatMap { gid in data.goals.first { $0.id == gid }?.title } }

    /// Главное действие на «Сегодня» — зависит от времени суток и того, что уже сделано.
    enum NextStep { case morning, plan, evening, done }
    var nextStep: NextStep {
        let c = checkInToday
        if !(c?.morningDone ?? false) && nowMin < 17 * 60 { return .morning }
        if nowMin >= 18 * 60 && !(c?.eveningDone ?? false) { return .evening }
        if !(c?.morningDone ?? false) { return .morning }
        if c?.eveningDone ?? false { return .done }
        return .plan
    }

    // MARK: - Задачи и план

    func toggle(_ t: TaskItem) { write { try $0.toggleTask(t) } }

    func save(_ t: TaskItem) { write("Задача сохранена") { try $0.save(t) } }

    func deleteTask(_ t: TaskItem) { write("Задача удалена") { try $0.deleteTask(t.id) } }

    func rebuildFromNow() {
        nowMin = Clock.nowMin()
        planFromMin = nowMin
        show("План перестроен от \(Days.hm(nowMin))")
    }

    func moveOverflowToTomorrow() {
        let overflow = plan.overflow
        guard !overflow.isEmpty else { return }
        write("Перенесено на завтра: \(overflow.count)") { try $0.move(overflow, to: Days.add(today, days: 1)) }
    }

    func acceptPlan() {
        let p = plan
        write("План принят. Напомню о начале задач.") { try $0.accept(p, tasks: tasksToday) }
        rescheduleNotifications()
    }

    // MARK: - Опросы и записи

    func saveMorning(_ c: CheckIn) {
        var c = c
        c.morningDone = true
        write("Утренний опрос сохранён") { try $0.save(c) }
        planFromMin = Clock.nowMin()
        Task { await generateRecommendations() }
    }

    func saveEvening(_ c: CheckIn, options: LifeStore.EveningOptions) {
        write("Вечерний отчёт сохранён") { try $0.saveEvening(c, options: options, tasks: data.tasks) }
    }

    func addJournal(_ text: String, mood: Int? = nil, source: String = "TEXT") {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        write("Запись добавлена") { try $0.save(JournalEntry(date: today, text: t, mood: mood, source: source)) }
    }

    func addPhoto(_ jpeg: Data, caption: String) {
        guard let photos else { return }
        write("Фото сохранено") { store in
            let name = try photos.save(jpeg: jpeg)
            try store.save(PhotoEntry(date: today, fileName: name, caption: caption))
        }
    }

    func deletePhoto(_ p: PhotoEntry) {
        photos?.delete(p.fileName)
        write("Фото удалено") { try $0.deletePhoto(p.id) }
    }

    func applyParsed(_ p: ParsedInput, tasks: [String], saveJournal: Bool) {
        write("Сохранено") { try $0.applyParsed(p, acceptedTasks: tasks, saveJournal: saveJournal, recoveryEnabled: settings.recoveryEnabled, today: today, current: data) }
    }

    func react(_ r: Recommendation, _ reaction: String) {
        var r = r
        r.reaction = r.reaction == reaction ? nil : reaction
        write { try $0.save(r) }
    }

    func importSharedInbox() {
        let items = SharedInbox.drain()
        guard !items.isEmpty else { return }
        write("Добавлено из «Поделиться»: \(items.count)") { s in
            for i in items { try s.save(JournalEntry(date: Days.today(i.createdAt), text: i.text, source: "SHARE")) }
        }
    }

    // MARK: - Здоровье

    func syncHealth() async {
        guard settings.healthKitEnabled else { return }
        var days: [String] = []
        for i in 0..<3 { days.append(Days.add(today, days: -i)) }
        var metrics: [HealthMetric] = []
        for d in days { metrics += await HealthService.metrics(for: d) }
        let manual = Set(data.health.filter { $0.source == "MANUAL" }.map { $0.date + $0.type })
        let toSave = metrics.filter { !manual.contains($0.date + $0.type) }
        guard !toSave.isEmpty else { return }
        write { s in for m in toSave { try s.save(m) } }
    }

    // MARK: - ИИ и рекомендации

    func generateRecommendations() async {
        let local = LocalEngine.recommendations(dayContext)
        var lines = local
        var source = "LOCAL"
        lastAiNotice = ""
        if settings.aiProvider != .local {
            let q = "Дай 3–5 конкретных рекомендаций на сегодня с учётом состояния, плана и истории реакций на прошлые советы."
            let prompt = aiContext(q) + "\n\nЗапрос: " + q
            aiBusy = true
            let (reply, reason) = await AiService.complete(settings: settings, system: ContextBuilder.systemPrompt, messages: [AiMessage(role: "user", text: prompt)])
            aiBusy = false
            if let reply {
                recordUsage(reply)
                let clean = ContextBuilder.extractMemorySuggestions(reply.text).clean
                let parsed = ContextBuilder.splitRecommendations(clean)
                lines = parsed.isEmpty ? [clean] : parsed
                source = settings.aiProvider.rawValue
            } else {
                lastAiNotice = "ИИ недоступен: \(reason). Показаны рекомендации локального алгоритма."
            }
        }
        write { try $0.replaceRecommendations(lines, source: source, date: today, current: data) }
    }

    func aiContext(_ question: String) -> String {
        ContextBuilder.build(LifeLogic.contextData(data, settings: settings, today: today),
                             allowed: AiProtocol.effectiveCategories(settings), question: question, today: today)
    }

    private func recordUsage(_ r: AiReply) {
        let month = AiProtocol.currentMonth()
        updateSettings { s in
            if s.usageMonth != month { s.usageMonth = month; s.tokensThisMonth = 0 }
            s.tokensThisMonth += r.inputTokens + r.outputTokens
        }
    }

    func ask(_ question: String) async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let store else { return }
        memorySuggestions = []
        _ = try? store.save(ChatMessage(role: "user", text: q))
        reload()

        if let m = q.range(of: "^\\s*запомни[,:]?\\s+", options: [.regularExpression, .caseInsensitive]) {
            let fact = String(q[m.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            write { s in
                try s.save(MemoryItem(content: fact, source: "USER"))
                try s.save(ChatMessage(role: "assistant", text: "Сохранено в память: «\(fact)». Посмотреть и изменить — раздел «Память»."))
            }
            return
        }

        let ctx = dayContext, pats = patterns, last = data.summaries.first?.text
        let local = { LocalEngine.chatReply(q, ctx: ctx, patterns: pats, lastSummary: last) }
        if settings.aiProvider == .local {
            write { try $0.save(ChatMessage(role: "assistant", text: local())) }
            return
        }
        // История: последние реплики, без текущего сообщения, начиная с реплики пользователя.
        var history = data.chat.suffix(9).dropLast().map { AiMessage(role: $0.role, text: String($0.text.prefix(1500))) }
        while let f = history.first, f.role != "user" { history.removeFirst() }
        let prompt = "Контекст пользователя:\n" + aiContext(q) + "\n\nСообщение пользователя: " + q
        aiBusy = true
        let (reply, reason) = await AiService.complete(settings: settings, system: ContextBuilder.systemPrompt,
                                                       messages: Array(history) + [AiMessage(role: "user", text: prompt)])
        aiBusy = false
        if let reply {
            recordUsage(reply)
            let (clean, mems) = ContextBuilder.extractMemorySuggestions(reply.text)
            memorySuggestions = mems
            write { try $0.save(ChatMessage(role: "assistant", text: clean, provider: settings.aiProvider.rawValue)) }
        } else {
            let notice = "ИИ недоступен: \(reason). Ответил локальный алгоритм."
            write { try $0.save(ChatMessage(role: "assistant", text: local(), provider: "LOCAL", notice: notice)) }
        }
    }

    func acceptMemorySuggestion(_ text: String) {
        memorySuggestions.removeAll { $0 == text }
        write("Сохранено в память") { try $0.save(MemoryItem(content: text, source: "AI")) }
    }

    func declineMemorySuggestion(_ text: String) { memorySuggestions.removeAll { $0 == text } }

    func clearChat() { write("Переписка очищена") { try $0.clear(.chat) } }

    /// «Проверить подключение»: короткий запрос без личных данных.
    func testConnection() async -> String {
        if settings.aiProvider == .local { return "Выбран локальный алгоритм — подключение не требуется." }
        aiBusy = true
        let (reply, reason) = await AiService.complete(settings: settings, system: "Ответь одним словом.",
                                                       messages: [AiMessage(role: "user", text: "Скажи «работает»." )])
        aiBusy = false
        if let reply { recordUsage(reply); return "Подключение работает: «\(reply.text.prefix(40))»" }
        return "Не удалось: \(reason)."
    }

    // MARK: - Резервные копии и удаление

    func exportBackup(password: String, includePhotos: Bool) throws -> (URL, BackupStats) {
        let photos = self.photos
        let (file, stats) = try Backup.export(data, password: password, includePhotos: includePhotos) { photos?.load($0) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lifeos-\(today).lifeos")
        try file.write(to: url, options: [.atomic, .completeFileProtection])
        return (url, stats)
    }

    func importBackup(_ file: Data, password: String) throws -> BackupStats {
        guard let store, let photos else { throw CocoaError(.fileReadUnknown) }
        let imp = try Backup.decode(file, password: password)
        var d = imp.data
        // Фото перешифровываются ключом этого устройства.
        d.photos = d.photos.compactMap { p in
            guard let bytes = imp.photoBytes[p.fileName], let name = try? photos.save(jpeg: bytes) else { return nil }
            var p = p; p.fileName = name; return p
        }
        let old = data.photos
        try store.replaceAll(d)
        old.forEach { photos.delete($0.fileName) }
        reload()
        rescheduleNotifications()
        return imp.stats
    }

    func plainTextExport() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lifeos-journal-\(today).txt")
        do { try Backup.plainText(data).write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }

    func wipeEverything() {
        try? store?.wipe()
        photos?.deleteAll()
        DataLocation.removeUnreadableDatabases()
        Keychain.clearAPIKeys()
        Reminders.cancelAll()
        settings = AppSettings()
        memorySuggestions = []
        reload()
        tab = .today
    }

    // MARK: - Уведомления и виджеты

    func rescheduleNotifications() {
        let s = settings, t = tasksToday, d = today, n = Clock.nowMin()
        Task { await Reminders.reschedule(settings: s, tasksToday: t, today: d, nowMin: n) }
    }

    func publishWidgetSnapshot() {
        guard SharedContainer.url != nil else { return }
        let p = plan
        let items = p.blocks.map { b -> WidgetSnapshot.Item in
            let done = b.taskId.flatMap { id in data.tasks.first { $0.id == id }?.done } ?? false
            return WidgetSnapshot.Item(title: b.title, start: b.start, end: b.end, kind: b.kind.rawValue, done: done)
        }
        WidgetSnapshot(date: today, readiness: readiness, modeTitle: mode.title, showTasks: settings.widgetShowTasks,
                       items: settings.widgetShowTasks ? items : [], updatedAt: Date()).save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
