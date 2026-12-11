import Foundation
import SwiftUI
import WidgetKit
import LifeOSCore

enum Tab: Hashable { case today, plan, course, journal, more }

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
    var courseSection = "course"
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
    /// Поправка дня: сон, пульс в покое, вчерашний итог, свободное время — с причинами.
    var dayAdjust: DayAdjust { DayCycle.adjust(data, recoveryEnabled: settings.recoveryEnabled, date: today) }
    var mode: DayMode { dayAdjust.mode }
    var tasksToday: [TaskItem] { data.tasks(for: today) }

    var plan: PlanResult {
        let a = dayAdjust
        return PlanBuilder.build(tasks: tasksToday, mode: a.mode, dayStart: settings.dayStartMin, dayEnd: settings.dayEndMin,
                                 lunch: settings.lunchMin, nowMin: planFromMin,
                                 options: PlanOptions(factor: a.factor, capMin: a.availableMin, maxTasks: a.maxTasks))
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
        let p = plan
        guard !p.overflow.isEmpty else { return }
        let d = today
        var why: [Int64: String] = [:]
        for t in p.overflow { why[t.id] = "перенесено с \(Days.short(d)): " + (p.why[t.id] ?? "не поместилось") }
        write("Перенесено на завтра: \(p.overflow.count)") { s in
            try s.move(p.overflow, to: Days.add(d, days: 1), why: why)
            try s.logPlan(p.overflow.map { "«\($0.title)» перенесено на завтра — \(p.why[$0.id] ?? "не поместилось")." }, date: d)
        }
    }

    /// «Пересчитать день»: ежедневные действия целей по состоянию (полный или короткий вариант).
    @discardableResult
    func syncDay(announce: Bool = true) -> [String] {
        guard let store else { return [] }
        var changes: [String] = []
        do {
            changes = try store.syncGoalActions(date: today, current: data, recoveryEnabled: settings.recoveryEnabled)
            reload()
        } catch { show("Не удалось пересчитать план") }
        if announce {
            show(changes.isEmpty ? "План уже соответствует состоянию и целям" : "Изменений: \(changes.count) — причины в «Почему план такой»")
        }
        return changes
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
        write("Состояние сохранено") { try $0.save(c) }
        syncDay(announce: false)
        planFromMin = Clock.nowMin()
        Task { await generateRecommendations() }
    }

    func saveEvening(_ c: CheckIn, options: LifeStore.EveningOptions) {
        write("День сохранён. Хорошего отдыха.") { try $0.saveEvening(c, options: options, tasks: data.tasks, goals: data.goals) }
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

    /// Чтение Apple Health (сюда же попадают данные браслета через его приложение, например Mi Fitness).
    /// Первый раз — за 14 дней (нужна норма пульса в покое), дальше — за 3 последних дня.
    func syncHealth() async {
        guard settings.healthKitEnabled else { return }
        let from = Days.add(today, days: -14)
        let hasRecent = data.health.contains { $0.source == HealthSource.healthKit && $0.date >= from }
        let n = hasRecent ? 3 : 14
        var metrics: [HealthMetric] = []
        var sources = Set<String>()
        for i in 0..<n {
            let r = await HealthService.metrics(for: Days.add(today, days: -i))
            metrics += r.metrics
            sources.formUnion(r.sources)
        }
        let manual = Set(data.health.filter { $0.source == HealthSource.manual }.map { $0.date + "|" + $0.type })
        let kept = metrics.filter { manual.contains($0.date + "|" + $0.type) }.count
        let current = Dictionary(data.health.map { ($0.date + "|" + $0.type, $0.value) }, uniquingKeysWith: { _, b in b })
        let toSave = metrics.filter { !manual.contains($0.date + "|" + $0.type) }
        let changed = toSave.filter { current[$0.date + "|" + $0.type] != $0.value }
        guard !toSave.isEmpty else { return }
        let note = sources.isEmpty ? "" : "источники: " + sources.sorted().joined(separator: ", ")
        write { s in
            try s.save(health: toSave)
            if !changed.isEmpty {
                try s.save(HealthSync(source: HealthSource.healthKit, days: n, values: changed.count, kept: kept, note: note))
            }
        }
        if changed.contains(where: { $0.date == today }) { syncDay(announce: false) }
    }

    /// Импорт файла экспорта «Здоровья» или текста CSV. Ручные значения сохраняются.
    func importHealth(_ rows: [String: HealthRow], source: String, note: String, label: String) {
        guard let store else { return }
        do {
            let r = try store.importHealth(rows, source: source, note: note, current: data)
            reload()
            if r.values > 0 {
                let ch = syncDay(announce: false)
                show("\(label): \(r.values) значений" + (r.kept > 0 ? ", ручные сохранены" : "") + (ch.isEmpty ? "" : ". План поправлен"))
            } else {
                show("\(label): подходящих данных не найдено")
            }
        } catch { show("Не удалось сохранить импорт") }
    }

    func saveManualHealth(date: String, values: [HealthType: Double]) {
        let list = values.map { HealthMetric(date: date, type: $0.key.rawValue, value: $0.value, source: HealthSource.manual) }
        write("Сохранено вручную: \(Days.short(date))") { s in
            try s.save(health: list)
            try s.save(HealthSync(source: HealthSource.manual, days: 1, values: list.count))
        }
        if date == today { syncDay(announce: false) }
    }

    // MARK: - Цели и проверка

    /// +1 к недельной цели, которая считается вручную.
    func weekIncrement(_ g: Goal, _ w: WeeklyTarget, by v: Double = 1) {
        var g = g
        g.weekLog[Days.weekStart(today), default: [:]][String(w.id), default: 0] += v
        write { try $0.save(g) }
    }

    func saveGoal(_ g: Goal) {
        write("Цель сохранена") { try $0.save(g) }
        syncDay(announce: false)
    }

    /// Добавляет пункты в очередь проверки (импорт памяти или направления).
    func addToReview(_ batch: ReviewBatch) {
        var r = data.review
        let have = Set(r.items.map { $0.text.lowercased() } + data.goals.map { $0.title.lowercased() })
        r.items += batch.items.filter { !have.contains($0.text.lowercased()) }
        r.chess += batch.chess
        write { try $0.save(r) }
    }

    func updateReview(_ r: ReviewBatch) { write { try $0.save(r) } }

    func applyReview() -> (goals: Int, memories: Int) {
        guard let store else { return (0, 0) }
        let sel = data.review.items.filter { $0.accept && !$0.text.isEmpty }
        do {
            let a = try store.applyReview(sel)
            reload()
            if let label = a.recoveryLabel {
                updateSettings { s in
                    s.recoveryEnabled = true
                    s.recoveryLabel = label
                    if s.recoveryStart.isEmpty { s.recoveryStart = today }
                }
            }
            syncDay(announce: false)
            show("Сохранено: целей \(a.goals.count), записей в память \(a.memories.count)")
            return (a.goals.count, a.memories.count)
        } catch {
            show("Не удалось сохранить")
            return (0, 0)
        }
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
