import Foundation
import GRDB

/// Все данные пользователя в памяти (расшифрованные). Объёмы личного дневника небольшие,
/// поэтому экраны работают с этим снимком, а запись идёт сразу в базу.
public struct LifeData: Sendable, Equatable {
    public var checkIns: [CheckIn] = []        // по дате ↑
    public var tasks: [TaskItem] = []
    public var journal: [JournalEntry] = []    // новые сверху
    public var goals: [Goal] = []
    public var recovery: [RecoveryLog] = []    // по дате ↑
    public var memories: [MemoryItem] = []
    public var recommendations: [Recommendation] = []
    public var summaries: [Summary] = []       // новые сверху
    public var health: [HealthMetric] = []
    public var photos: [PhotoEntry] = []       // новые сверху
    public var chat: [ChatMessage] = []        // по времени ↑
    /// «Изменения за день» в плане (по времени ↑). Не входят в резервную копию.
    public var planLog: [PlanLogEntry] = []
    /// История синхронизаций и импорта здоровья (новые сверху).
    public var healthSyncs: [HealthSync] = []
    /// Пункты, ждущие проверки (импорт памяти, направления).
    public var review = ReviewBatch()
    public init() {}

    public func planLog(_ date: String) -> [PlanLogEntry] { planLog.filter { $0.date == date } }
    public func healthMetrics(for date: String) -> [HealthMetric] { health.filter { $0.date == date } }

    public func checkIn(_ date: String) -> CheckIn? { checkIns.last { $0.date == date } }
    public func recoveryLog(_ date: String) -> RecoveryLog? { recovery.last { $0.date == date } }
    public func tasks(for date: String) -> [TaskItem] { tasks.filter { $0.date == date } }
    public func health(for date: String) -> [String: Double] {
        Dictionary(health.filter { $0.date == date }.map { ($0.type, $0.value) }, uniquingKeysWith: { _, b in b })
    }
    public func recommendations(for date: String) -> [Recommendation] { recommendations.filter { $0.date == date } }
}

public enum RecordKind: String, CaseIterable, Sendable {
    case checkin, task, journal, goal, recovery, memory, recommendation, summary, health, photo, chat, settings
    case planlog, healthsync, review
}

/// Хранилище LIFE OS: SQLite (GRDB), каждая запись — AES-256-GCM-шифрованный JSON
/// в формате `Codec` Android. Явные миграции схемы через `DatabaseMigrator`.
public final class LifeStore: Sendable {
    public let dbQueue: DatabaseQueue
    let cipher: any FieldCipher

    /// path == nil — база в памяти (тесты).
    public init(path: String?, cipher: any FieldCipher) throws {
        var config = Configuration()
        config.label = "LifeOS"
        if let path {
            dbQueue = try DatabaseQueue(path: path, configuration: config)
        } else {
            dbQueue = try DatabaseQueue(configuration: config)
        }
        self.cipher = cipher
        try Self.migrator.migrate(dbQueue)
    }

    public static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        // Никогда не удаляем базу при смене схемы: только явные шаги миграции.
        m.registerMigration("v1_records") { db in
            try db.create(table: "records") { t in
                t.column("kind", .text).notNull()
                t.column("key", .text).notNull()
                t.column("date", .text)
                t.column("payload", .blob).notNull()
                t.column("updatedAt", .integer).notNull().defaults(to: 0)
                t.primaryKey(["kind", "key"])
            }
        }
        m.registerMigration("v2_date_index") { db in
            try db.create(index: "records_kind_date", on: "records", columns: ["kind", "date"])
        }
        return m
    }

    public func appliedMigrations() throws -> [String] {
        try dbQueue.read { try Self.migrator.appliedMigrations($0) }
    }

    // MARK: - Низкий уровень

    private func encode(_ dict: JSONDict) throws -> Data {
        try cipher.seal(JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]))
    }
    private func decode(_ blob: Data) throws -> JSONDict {
        guard let o = try JSONSerialization.jsonObject(with: cipher.open(blob)) as? JSONDict else { throw CodecError("запись повреждена") }
        return o
    }

    static func key(_ kind: RecordKind, _ dict: JSONDict) -> String {
        switch kind {
        case .checkin, .recovery: dict.str("date")
        case .health: dict.str("date") + "|" + dict.str("type")
        case .settings: "app"
        default: String(dict.int64("id"))
        }
    }

    private func put(_ db: Database, _ kind: RecordKind, _ dict: JSONDict) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO records(kind, key, date, payload, updatedAt) VALUES (?, ?, ?, ?, ?)",
                       arguments: [kind.rawValue, Self.key(kind, dict), dict.strOrNil("date"), try encode(dict), nowMillis()])
    }

    private func rows(_ db: Database, _ kind: RecordKind) throws -> [JSONDict] {
        try Row.fetchAll(db, sql: "SELECT payload FROM records WHERE kind = ?", arguments: [kind.rawValue]).compactMap { row in
            // Повреждённую запись пропускаем, не роняя всё приложение.
            try? decode(row["payload"])
        }
    }

    private func items<T: DictCodable>(_ db: Database, _ kind: RecordKind) throws -> [T] {
        try rows(db, kind).compactMap { try? T(dict: $0) }
    }

    private func nextId(_ db: Database, _ kind: RecordKind) throws -> Int64 {
        let keys = try String.fetchAll(db, sql: "SELECT key FROM records WHERE kind = ?", arguments: [kind.rawValue])
        return (keys.compactMap { Int64($0) }.max() ?? 0) + 1
    }

    // MARK: - Чтение

    public func load() throws -> LifeData {
        try dbQueue.read { db in
            var d = LifeData()
            d.checkIns = try items(db, .checkin).sorted { $0.date < $1.date }
            d.tasks = try items(db, .task).sorted { $0.id < $1.id }
            d.journal = try items(db, .journal).sorted { ($0.date, $0.createdAt, $0.id) > ($1.date, $1.createdAt, $1.id) }
            d.goals = try items(db, .goal).sorted { $0.id < $1.id }
            d.recovery = try items(db, .recovery).sorted { $0.date < $1.date }
            d.memories = try items(db, .memory).sorted { ($0.pinned ? 1 : 0, $0.updatedAt) > ($1.pinned ? 1 : 0, $1.updatedAt) }
            d.recommendations = try items(db, .recommendation).sorted { $0.id < $1.id }
            d.summaries = try items(db, .summary).sorted { ($0.periodStart, $0.id) > ($1.periodStart, $1.id) }
            d.health = try items(db, .health).sorted { ($0.date, $0.type) < ($1.date, $1.type) }
            d.photos = try items(db, .photo).sorted { $0.createdAt > $1.createdAt }
            d.chat = try items(db, .chat).sorted { $0.id < $1.id }
            d.planLog = try items(db, .planlog).sorted { ($0.at, $0.id) < ($1.at, $1.id) }
            d.healthSyncs = try items(db, .healthsync).sorted { $0.at > $1.at }
            d.review = (try items(db, .review) as [ReviewBatch]).first ?? ReviewBatch()
            return d
        }
    }

    public func loadSettings() throws -> AppSettings {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT payload FROM records WHERE kind = 'settings' AND key = 'app'") else { return AppSettings() }
            let data = try cipher.open(row["payload"])
            return (try? JSONDecoder().decode(AppSettings.self, from: data)) ?? AppSettings()
        }
    }

    public func saveSettings(_ s: AppSettings) throws {
        let payload = try cipher.seal(JSONEncoder().encode(s))
        try dbQueue.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO records(kind, key, date, payload, updatedAt) VALUES ('settings', 'app', NULL, ?, ?)",
                           arguments: [payload, nowMillis()])
        }
    }

    // MARK: - Запись

    /// Сохраняет запись. Если id == 0, присваивает новый. Возвращает сохранённую копию.
    @discardableResult
    public func save(_ t: TaskItem) throws -> TaskItem { try saveWithId(t, .task) { $0.id = $1 } }
    @discardableResult
    public func save(_ e: JournalEntry) throws -> JournalEntry { try saveWithId(e, .journal) { $0.id = $1 } }
    @discardableResult
    public func save(_ g: Goal) throws -> Goal { try saveWithId(g, .goal) { $0.id = $1 } }
    @discardableResult
    public func save(_ m: MemoryItem) throws -> MemoryItem {
        var m = m; m.updatedAt = nowMillis()
        return try saveWithId(m, .memory) { $0.id = $1 }
    }
    @discardableResult
    public func save(_ r: Recommendation) throws -> Recommendation { try saveWithId(r, .recommendation) { $0.id = $1 } }
    @discardableResult
    public func save(_ s: Summary) throws -> Summary { try saveWithId(s, .summary) { $0.id = $1 } }
    @discardableResult
    public func save(_ p: PhotoEntry) throws -> PhotoEntry { try saveWithId(p, .photo) { $0.id = $1 } }
    @discardableResult
    public func save(_ c: ChatMessage) throws -> ChatMessage { try saveWithId(c, .chat) { $0.id = $1 } }

    public func save(_ c: CheckIn) throws {
        var c = c; c.updatedAt = nowMillis()
        try dbQueue.write { try put($0, .checkin, c.dict) }
    }
    public func save(_ r: RecoveryLog) throws {
        var r = r; r.updatedAt = nowMillis()
        try dbQueue.write { try put($0, .recovery, r.dict) }
    }
    public func save(_ h: HealthMetric) throws {
        try dbQueue.write { try put($0, .health, h.dict) }
    }
    /// Несколько значений здоровья одной транзакцией (импорт за 60 дней).
    public func save(health list: [HealthMetric]) throws {
        try dbQueue.write { db in for h in list { try put(db, .health, h.dict) } }
    }
    @discardableResult
    public func save(_ e: PlanLogEntry) throws -> PlanLogEntry { try saveWithId(e, .planlog) { $0.id = $1 } }
    @discardableResult
    public func save(_ e: HealthSync) throws -> HealthSync {
        let saved = try saveWithId(e, .healthsync) { $0.id = $1 }
        // Храним последние 20 синхронизаций.
        let all: [HealthSync] = try dbQueue.read { try items($0, .healthsync) }
        for old in all.sorted(by: { $0.at > $1.at }).dropFirst(20) { try delete(.healthsync, key: String(old.id)) }
        return saved
    }
    public func save(_ r: ReviewBatch) throws {
        if r.items.isEmpty { try clear(.review); return }
        try dbQueue.write { try put($0, .review, r.dict) }
    }

    private func saveWithId<T: DictCodable>(_ v: T, _ kind: RecordKind, _ setId: (inout T, Int64) -> Void) throws -> T {
        try dbQueue.write { db in
            var v = v
            if v.dict.int64("id") == 0 { setId(&v, try nextId(db, kind)) }
            try put(db, kind, v.dict)
            return v
        }
    }

    public func delete(_ kind: RecordKind, key: String) throws {
        _ = try dbQueue.write { try $0.execute(sql: "DELETE FROM records WHERE kind = ? AND key = ?", arguments: [kind.rawValue, key]) }
    }
    public func deleteTask(_ id: Int64) throws { try delete(.task, key: String(id)) }
    public func deleteJournal(_ id: Int64) throws { try delete(.journal, key: String(id)) }
    public func deleteGoal(_ id: Int64) throws { try delete(.goal, key: String(id)) }
    public func deleteMemory(_ id: Int64) throws { try delete(.memory, key: String(id)) }
    public func deletePhoto(_ id: Int64) throws { try delete(.photo, key: String(id)) }
    public func deleteHealth(date: String, type: String) throws { try delete(.health, key: date + "|" + type) }

    public func clear(_ kind: RecordKind) throws {
        _ = try dbQueue.write { try $0.execute(sql: "DELETE FROM records WHERE kind = ?", arguments: [kind.rawValue]) }
    }

    /// Полное удаление всех данных (настройки тоже).
    public func wipe() throws {
        _ = try dbQueue.write { try $0.execute(sql: "DELETE FROM records") }
    }

    /// Атомарная замена всех данных (импорт резервной копии). Настройки не трогаются.
    public func replaceAll(_ d: LifeData) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM records WHERE kind <> 'settings'")
            for x in d.checkIns { try put(db, .checkin, x.dict) }
            for x in d.tasks { try put(db, .task, x.dict) }
            for x in d.journal { try put(db, .journal, x.dict) }
            for x in d.goals { try put(db, .goal, x.dict) }
            for x in d.recovery { try put(db, .recovery, x.dict) }
            for x in d.memories { try put(db, .memory, x.dict) }
            for x in d.recommendations { try put(db, .recommendation, x.dict) }
            for x in d.summaries { try put(db, .summary, x.dict) }
            for x in d.health { try put(db, .health, x.dict) }
            for x in d.photos { try put(db, .photo, x.dict) }
            for x in d.chat { try put(db, .chat, x.dict) }
        }
    }
}
