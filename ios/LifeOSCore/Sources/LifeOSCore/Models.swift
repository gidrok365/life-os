import Foundation

public typealias JSONDict = [String: Any]

/// Модель, которую можно записать в словарь формата `Codec` (Android `BackupManager.kt`) и прочитать из него.
/// Тот же формат используется и для резервных копий, и для зашифрованных записей в базе,
/// поэтому чтение терпимо к отсутствующим полям (как `optString`/`optInt` в Android).
public protocol DictCodable: Sendable {
    init(dict: JSONDict) throws
    var dict: JSONDict { get }
}

public struct CodecError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

// MARK: - Чтение словаря «как в org.json»

extension Dictionary where Key == String, Value == Any {
    func has(_ k: String) -> Bool { if let v = self[k], !(v is NSNull) { return true }; return false }
    func req(_ k: String) throws -> String {
        guard let v = self[k], !(v is NSNull) else { throw CodecError("нет поля \(k)") }
        if let s = v as? String { return s }
        return "\(v)"
    }
    func str(_ k: String, _ d: String = "") -> String {
        guard let v = self[k], !(v is NSNull) else { return d }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return d
    }
    func strOrNil(_ k: String) -> String? { has(k) ? str(k) : nil }
    func num(_ k: String) -> Double? {
        guard let v = self[k], !(v is NSNull) else { return nil }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        if let b = v as? Bool { return b ? 1 : 0 }
        return nil
    }
    func intOrNil(_ k: String) -> Int? { num(k).map { Int($0) } }
    func int(_ k: String, _ d: Int = 0) -> Int { intOrNil(k) ?? d }
    func int64OrNil(_ k: String) -> Int64? { num(k).map { Int64($0) } }
    func int64(_ k: String, _ d: Int64 = 0) -> Int64 { int64OrNil(k) ?? d }
    func bool(_ k: String, _ d: Bool = false) -> Bool {
        guard let v = self[k], !(v is NSNull) else { return d }
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.intValue != 0 }
        if let s = v as? String { return s == "true" }
        return d
    }
}

@inline(__always) func orNull(_ v: Any?) -> Any { v ?? NSNull() }

public func nowMillis() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

// MARK: - Сущности (паритет с Android `Entities.kt`)

/// Утренний опрос + вечерний отчёт за один день. Ключ — дата yyyy-MM-dd.
public struct CheckIn: DictCodable, Equatable, Hashable {
    public var date: String
    public var sleepHours: Double? = nil
    public var sleepQuality: Int? = nil
    public var energy: Int? = nil
    public var mood: Int? = nil
    public var stress: Int? = nil
    public var focus: Int? = nil
    public var morningIntention: String = ""
    public var morningDone: Bool = false
    public var eveningMood: Int? = nil
    public var eveningEnergy: Int? = nil
    public var dayRating: Int? = nil
    public var wins: String = ""
    public var lessons: String = ""
    public var gratitude: String = ""
    public var tomorrowFocus: String = ""
    public var eveningDone: Bool = false
    public var updatedAt: Int64 = nowMillis()

    public init(date: String, sleepHours: Double? = nil, sleepQuality: Int? = nil, energy: Int? = nil, mood: Int? = nil,
                stress: Int? = nil, focus: Int? = nil, morningIntention: String = "", morningDone: Bool = false,
                eveningMood: Int? = nil, eveningEnergy: Int? = nil, dayRating: Int? = nil, wins: String = "",
                lessons: String = "", gratitude: String = "", tomorrowFocus: String = "", eveningDone: Bool = false,
                updatedAt: Int64 = nowMillis()) {
        self.date = date; self.sleepHours = sleepHours; self.sleepQuality = sleepQuality; self.energy = energy
        self.mood = mood; self.stress = stress; self.focus = focus; self.morningIntention = morningIntention
        self.morningDone = morningDone; self.eveningMood = eveningMood; self.eveningEnergy = eveningEnergy
        self.dayRating = dayRating; self.wins = wins; self.lessons = lessons; self.gratitude = gratitude
        self.tomorrowFocus = tomorrowFocus; self.eveningDone = eveningDone; self.updatedAt = updatedAt
    }

    public init(dict o: JSONDict) throws {
        self.init(date: try o.req("date"), sleepHours: o.num("sleepHours"), sleepQuality: o.intOrNil("sleepQuality"),
                  energy: o.intOrNil("energy"), mood: o.intOrNil("mood"), stress: o.intOrNil("stress"),
                  focus: o.intOrNil("focus"), morningIntention: o.str("morningIntention"), morningDone: o.bool("morningDone"),
                  eveningMood: o.intOrNil("eveningMood"), eveningEnergy: o.intOrNil("eveningEnergy"),
                  dayRating: o.intOrNil("dayRating"), wins: o.str("wins"), lessons: o.str("lessons"),
                  gratitude: o.str("gratitude"), tomorrowFocus: o.str("tomorrowFocus"), eveningDone: o.bool("eveningDone"),
                  updatedAt: o.int64("updatedAt"))
    }

    public var dict: JSONDict {
        ["date": date, "sleepHours": orNull(sleepHours), "sleepQuality": orNull(sleepQuality), "energy": orNull(energy),
         "mood": orNull(mood), "stress": orNull(stress), "focus": orNull(focus), "morningIntention": morningIntention,
         "morningDone": morningDone, "eveningMood": orNull(eveningMood), "eveningEnergy": orNull(eveningEnergy),
         "dayRating": orNull(dayRating), "wins": wins, "lessons": lessons, "gratitude": gratitude,
         "tomorrowFocus": tomorrowFocus, "eveningDone": eveningDone, "updatedAt": updatedAt]
    }
}

public struct TaskItem: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var title: String
    public var notes: String = ""
    /// yyyy-MM-dd или nil (без даты)
    public var date: String? = nil
    /// 1 — низкий, 2 — средний, 3 — высокий
    public var priority: Int = 2
    public var estimateMin: Int = 30
    /// Требуемая энергия: 1 — лёгкая, 2 — средняя, 3 — тяжёлая
    public var energy: Int = 2
    /// Время начала в минутах от полуночи (после принятия плана или закреплённое)
    public var startMin: Int? = nil
    /// Время закреплено пользователем: план ставит задачу ровно на `startMin` и обходит её.
    public var fixed: Bool = false
    public var done: Bool = false
    public var goalId: Int64? = nil
    public var createdAt: Int64 = nowMillis()
    public var completedAt: Int64? = nil

    public init(id: Int64 = 0, title: String, notes: String = "", date: String? = nil, priority: Int = 2, estimateMin: Int = 30,
                energy: Int = 2, startMin: Int? = nil, fixed: Bool = false, done: Bool = false, goalId: Int64? = nil,
                createdAt: Int64 = nowMillis(), completedAt: Int64? = nil) {
        self.id = id; self.title = title; self.notes = notes; self.date = date; self.priority = priority
        self.estimateMin = estimateMin; self.energy = energy; self.startMin = startMin; self.fixed = fixed
        self.done = done; self.goalId = goalId; self.createdAt = createdAt; self.completedAt = completedAt
    }

    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), title: try o.req("title"), notes: o.str("notes"), date: o.strOrNil("date"),
                  priority: o.int("priority", 2), estimateMin: o.int("estimateMin", 30), energy: o.int("energy", 2),
                  startMin: o.intOrNil("startMin"), fixed: o.bool("fixed"), done: o.bool("done"),
                  goalId: o.int64OrNil("goalId"), createdAt: o.int64("createdAt"), completedAt: o.int64OrNil("completedAt"))
    }

    public var dict: JSONDict {
        ["id": id, "title": title, "notes": notes, "date": orNull(date), "priority": priority, "estimateMin": estimateMin,
         "energy": energy, "startMin": orNull(startMin), "fixed": fixed, "done": done, "goalId": orNull(goalId),
         "createdAt": createdAt, "completedAt": orNull(completedAt)]
    }
}

public struct JournalEntry: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var createdAt: Int64 = nowMillis()
    public var date: String
    public var text: String
    public var mood: Int? = nil
    public var tags: String = ""
    /// TEXT, VOICE, SHARE, EVENING
    public var source: String = "TEXT"

    public init(id: Int64 = 0, createdAt: Int64 = nowMillis(), date: String, text: String, mood: Int? = nil,
                tags: String = "", source: String = "TEXT") {
        self.id = id; self.createdAt = createdAt; self.date = date; self.text = text; self.mood = mood
        self.tags = tags; self.source = source
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), createdAt: o.int64("createdAt"), date: try o.req("date"), text: o.str("text"),
                  mood: o.intOrNil("mood"), tags: o.str("tags"), source: o.str("source", "TEXT"))
    }
    public var dict: JSONDict {
        ["id": id, "createdAt": createdAt, "date": date, "text": text, "mood": orNull(mood), "tags": tags, "source": source]
    }
}

public struct Goal: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var title: String
    public var description: String = ""
    /// WEEK, MONTH, QUARTER, YEAR, LIFE
    public var horizon: String = "MONTH"
    public var progress: Int = 0
    public var targetDate: String? = nil
    public var archived: Bool = false
    public var createdAt: Int64 = nowMillis()

    public init(id: Int64 = 0, title: String, description: String = "", horizon: String = "MONTH", progress: Int = 0,
                targetDate: String? = nil, archived: Bool = false, createdAt: Int64 = nowMillis()) {
        self.id = id; self.title = title; self.description = description; self.horizon = horizon
        self.progress = progress; self.targetDate = targetDate; self.archived = archived; self.createdAt = createdAt
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), title: try o.req("title"), description: o.str("description"),
                  horizon: o.str("horizon", "MONTH"), progress: o.int("progress"), targetDate: o.strOrNil("targetDate"),
                  archived: o.bool("archived"), createdAt: o.int64("createdAt"))
    }
    public var dict: JSONDict {
        ["id": id, "title": title, "description": description, "horizon": horizon, "progress": progress,
         "targetDate": orNull(targetDate), "archived": archived, "createdAt": createdAt]
    }

    public static let horizons: [(code: String, title: String)] = [
        ("WEEK", "Неделя"), ("MONTH", "Месяц"), ("QUARTER", "Квартал"), ("YEAR", "Год"), ("LIFE", "Жизнь"),
    ]
    public var horizonTitle: String { Goal.horizons.first { $0.code == horizon }?.title ?? horizon }
}

public struct RecoveryLog: DictCodable, Equatable, Hashable {
    public var date: String
    public var craving: Int? = nil
    public var lapse: Bool = false
    public var triggers: String = ""
    /// коды симптомов через запятую
    public var symptoms: String = ""
    public var note: String = ""
    public var updatedAt: Int64 = nowMillis()

    public init(date: String, craving: Int? = nil, lapse: Bool = false, triggers: String = "", symptoms: String = "",
                note: String = "", updatedAt: Int64 = nowMillis()) {
        self.date = date; self.craving = craving; self.lapse = lapse; self.triggers = triggers
        self.symptoms = symptoms; self.note = note; self.updatedAt = updatedAt
    }
    public init(dict o: JSONDict) throws {
        // Веб-версия хранит симптомы массивом — принимаем оба вида.
        var sym = o.str("symptoms")
        if let arr = o["symptoms"] as? [Any] { sym = arr.compactMap { $0 as? String }.joined(separator: ",") }
        self.init(date: try o.req("date"), craving: o.intOrNil("craving"), lapse: o.bool("lapse"),
                  triggers: o.str("triggers"), symptoms: sym, note: o.str("note"), updatedAt: o.int64("updatedAt"))
    }
    public var dict: JSONDict {
        ["date": date, "craving": orNull(craving), "lapse": lapse, "triggers": triggers, "symptoms": symptoms,
         "note": note, "updatedAt": updatedAt]
    }
    public var symptomCodes: [String] { symptoms.split(separator: ",").map(String.init).filter { !$0.isEmpty } }
}

public struct MemoryItem: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    /// FACT, PREFERENCE, PATTERN, GOAL, PERSON, HEALTH, LESSON
    public var category: String = "FACT"
    public var content: String
    /// USER, EVENING, AI, LOCAL
    public var source: String = "USER"
    public var sensitive: Bool = false
    public var pinned: Bool = false
    public var createdAt: Int64 = nowMillis()
    public var updatedAt: Int64 = nowMillis()

    public init(id: Int64 = 0, category: String = "FACT", content: String, source: String = "USER", sensitive: Bool = false,
                pinned: Bool = false, createdAt: Int64 = nowMillis(), updatedAt: Int64 = nowMillis()) {
        self.id = id; self.category = category; self.content = content; self.source = source
        self.sensitive = sensitive; self.pinned = pinned; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), category: o.str("category", "FACT"), content: try o.req("content"),
                  source: o.str("source", "USER"), sensitive: o.bool("sensitive"), pinned: o.bool("pinned"),
                  createdAt: o.int64("createdAt"), updatedAt: o.int64("updatedAt"))
    }
    public var dict: JSONDict {
        ["id": id, "category": category, "content": content, "source": source, "sensitive": sensitive,
         "pinned": pinned, "createdAt": createdAt, "updatedAt": updatedAt]
    }
}

public struct Recommendation: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var createdAt: Int64 = nowMillis()
    public var date: String
    public var text: String
    /// LOCAL или имя провайдера ИИ
    public var source: String = "LOCAL"
    /// nil, HELPFUL, USELESS, DONE
    public var reaction: String? = nil

    public init(id: Int64 = 0, createdAt: Int64 = nowMillis(), date: String, text: String, source: String = "LOCAL",
                reaction: String? = nil) {
        self.id = id; self.createdAt = createdAt; self.date = date; self.text = text; self.source = source
        self.reaction = reaction
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), createdAt: o.int64("createdAt"), date: try o.req("date"), text: o.str("text"),
                  source: o.str("source", "LOCAL"), reaction: o.strOrNil("reaction"))
    }
    public var dict: JSONDict {
        ["id": id, "createdAt": createdAt, "date": date, "text": text, "source": source, "reaction": orNull(reaction)]
    }
}

public struct Summary: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    /// WEEK или MONTH
    public var period: String
    public var periodStart: String
    public var text: String
    public var createdAt: Int64 = nowMillis()

    public init(id: Int64 = 0, period: String, periodStart: String, text: String, createdAt: Int64 = nowMillis()) {
        self.id = id; self.period = period; self.periodStart = periodStart; self.text = text; self.createdAt = createdAt
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), period: try o.req("period"), periodStart: try o.req("periodStart"),
                  text: o.str("text"), createdAt: o.int64("createdAt"))
    }
    public var dict: JSONDict {
        ["id": id, "period": period, "periodStart": periodStart, "text": text, "createdAt": createdAt]
    }
}

public enum HealthType: String, CaseIterable, Sendable {
    case steps = "STEPS", sleepHours = "SLEEP_HOURS", hrAvg = "HR_AVG", hrRest = "HR_REST", hrv = "HRV"
    case weight = "WEIGHT", exerciseMin = "EXERCISE_MIN", activeKcal = "ACTIVE_KCAL", totalKcal = "TOTAL_KCAL"

    public var title: String {
        switch self {
        case .steps: "Шаги"
        case .sleepHours: "Сон, ч"
        case .hrAvg: "Пульс средний"
        case .hrRest: "Пульс в покое"
        case .hrv: "HRV, мс"
        case .weight: "Вес, кг"
        case .exerciseMin: "Тренировки, мин"
        case .activeKcal: "Активные ккал"
        case .totalKcal: "Всего ккал"
        }
    }
}

public struct HealthMetric: DictCodable, Equatable, Hashable {
    public var date: String
    /// STEPS, SLEEP_HOURS, HR_AVG, HR_REST, HRV, WEIGHT, EXERCISE_MIN, ACTIVE_KCAL, TOTAL_KCAL
    public var type: String
    public var value: Double
    /// MANUAL, HEALTH_CONNECT (Android) или HEALTHKIT (iOS)
    public var source: String = "MANUAL"
    public var updatedAt: Int64 = nowMillis()

    public init(date: String, type: String, value: Double, source: String = "MANUAL", updatedAt: Int64 = nowMillis()) {
        self.date = date; self.type = type; self.value = value; self.source = source; self.updatedAt = updatedAt
    }
    public init(dict o: JSONDict) throws {
        self.init(date: try o.req("date"), type: try o.req("type"), value: o.num("value") ?? 0,
                  source: o.str("source", "MANUAL"), updatedAt: o.int64("updatedAt"))
    }
    public var dict: JSONDict {
        ["date": date, "type": type, "value": value, "source": source, "updatedAt": updatedAt]
    }
}

public struct PhotoEntry: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var createdAt: Int64 = nowMillis()
    public var date: String
    /// имя зашифрованного файла во внутреннем хранилище
    public var fileName: String
    public var caption: String = ""

    public init(id: Int64 = 0, createdAt: Int64 = nowMillis(), date: String, fileName: String, caption: String = "") {
        self.id = id; self.createdAt = createdAt; self.date = date; self.fileName = fileName; self.caption = caption
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), createdAt: o.int64("createdAt"), date: try o.req("date"),
                  fileName: try o.req("fileName"), caption: o.str("caption"))
    }
    public var dict: JSONDict {
        ["id": id, "createdAt": createdAt, "date": date, "fileName": fileName, "caption": caption]
    }
}

public struct ChatMessage: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var createdAt: Int64 = nowMillis()
    /// user / assistant
    public var role: String
    public var text: String
    public var provider: String = "LOCAL"
    public var notice: String = ""

    public init(id: Int64 = 0, createdAt: Int64 = nowMillis(), role: String, text: String, provider: String = "LOCAL",
                notice: String = "") {
        self.id = id; self.createdAt = createdAt; self.role = role; self.text = text; self.provider = provider
        self.notice = notice
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), createdAt: o.int64("createdAt"), role: try o.req("role"), text: o.str("text"),
                  provider: o.str("provider", "LOCAL"), notice: o.str("notice"))
    }
    public var dict: JSONDict {
        ["id": id, "createdAt": createdAt, "role": role, "text": text, "provider": provider, "notice": notice]
    }
}
