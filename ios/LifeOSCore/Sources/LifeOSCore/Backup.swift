import Foundation

public struct BackupStats: Sendable, Equatable {
    public let checkIns: Int, tasks: Int, journal: Int, photos: Int, memories: Int
}

/// Резервная копия `.lifeos`, совместимая с Android и веб-версией:
/// `BackupCrypto` поверх ZIP с `data.json` (формат `Codec`) и `photos/<имя>.jpg`.
public enum Backup {

    /// JSON-корень резервной копии.
    public static func json(_ d: LifeData, includePhotos: Bool, exportedAt: Int64 = nowMillis()) -> JSONDict {
        ["format": 1, "exportedAt": exportedAt,
         "checkins": d.checkIns.map(\.dict), "tasks": d.tasks.map(\.dict), "journal": d.journal.map(\.dict),
         "goals": d.goals.map(\.dict), "recovery": d.recovery.map(\.dict), "memories": d.memories.map(\.dict),
         "recommendations": d.recommendations.map(\.dict), "summaries": d.summaries.map(\.dict),
         "health": d.health.map(\.dict), "chat": d.chat.map(\.dict),
         "photos": includePhotos ? d.photos.map(\.dict) : [JSONDict]()]
    }

    /// Готовый зашифрованный файл. `photoBytes` возвращает расшифрованный JPEG по имени файла.
    public static func export(_ d: LifeData, password: String, includePhotos: Bool,
                              photoBytes: (String) -> Data?) throws -> (file: Data, stats: BackupStats) {
        var exported = d
        var files: [(name: String, data: Data)] = []
        var photos: [PhotoEntry] = []
        if includePhotos {
            for p in d.photos {
                guard let bytes = photoBytes(p.fileName) else { continue }
                photos.append(p)
                files.append(("photos/\(p.fileName).jpg", bytes))
            }
        }
        exported.photos = photos
        let jsonData = try JSONSerialization.data(withJSONObject: json(exported, includePhotos: includePhotos))
        files.insert(("data.json", jsonData), at: 0)
        let file = try BackupCrypto.encrypt(Zip.write(files), password: password)
        return (file, BackupStats(checkIns: d.checkIns.count, tasks: d.tasks.count, journal: d.journal.count,
                                  photos: photos.count, memories: d.memories.count))
    }

    public struct Imported: Sendable {
        public var data: LifeData
        /// имя файла из копии → JPEG
        public var photoBytes: [String: Data]
        public var stats: BackupStats {
            BackupStats(checkIns: data.checkIns.count, tasks: data.tasks.count, journal: data.journal.count,
                        photos: data.photos.count, memories: data.memories.count)
        }
    }

    public static func decode(_ file: Data, password: String) throws -> Imported {
        let zipBytes = try BackupCrypto.decrypt(file, password: password)
        let files = try Zip.read(zipBytes)
        guard let json = files["data.json"], let root = try JSONSerialization.jsonObject(with: json) as? JSONDict else {
            throw CodecError("В копии нет данных")
        }
        return try parse(root, files: files)
    }

    public static func parse(_ root: JSONDict, files: [String: Data] = [:]) throws -> Imported {
        func arr(_ k: String) -> [JSONDict] { root[k] as? [JSONDict] ?? [] }
        func list<T: DictCodable>(_ k: String) -> [T] { arr(k).compactMap { try? T(dict: $0) } }
        var d = LifeData()
        d.checkIns = (list("checkins") as [CheckIn]).sorted { $0.date < $1.date }
        d.tasks = list("tasks")
        d.journal = list("journal")
        d.goals = list("goals")
        d.recovery = (list("recovery") as [RecoveryLog]).sorted { $0.date < $1.date }
        d.memories = list("memories")
        d.recommendations = list("recommendations")
        d.summaries = list("summaries")
        d.health = list("health")
        d.chat = list("chat")
        var photoBytes: [String: Data] = [:]
        d.photos = (list("photos") as [PhotoEntry]).filter { p in
            guard let b = files["photos/\(p.fileName).jpg"] else { return false }
            photoBytes[p.fileName] = b
            return true
        }
        // Веб-версия хранит id задач/записей как Date.now(): ок для Int64, но дубли id в разных
        // источниках отсекаем, чтобы не потерять записи при замене по ключу.
        d.tasks = renumberDuplicates(d.tasks) { $0.id } set: { $0.id = $1 }
        d.journal = renumberDuplicates(d.journal) { $0.id } set: { $0.id = $1 }
        d.memories = renumberDuplicates(d.memories) { $0.id } set: { $0.id = $1 }
        d.recommendations = renumberDuplicates(d.recommendations) { $0.id } set: { $0.id = $1 }
        d.chat = renumberDuplicates(d.chat) { $0.id } set: { $0.id = $1 }
        d.goals = renumberDuplicates(d.goals) { $0.id } set: { $0.id = $1 }
        d.summaries = renumberDuplicates(d.summaries) { $0.id } set: { $0.id = $1 }
        d.photos = renumberDuplicates(d.photos) { $0.id } set: { $0.id = $1 }
        return Imported(data: d, photoBytes: photoBytes)
    }

    static func renumberDuplicates<T>(_ items: [T], id: (T) -> Int64, set: (inout T, Int64) -> Void) -> [T] {
        var seen = Set<Int64>()
        var next = (items.map(id).max() ?? 0) + 1
        return items.map { x in
            var x = x
            if id(x) <= 0 || seen.contains(id(x)) { set(&x, next); next += 1 }
            seen.insert(id(x))
            return x
        }
    }

    /// Читаемый текстовый экспорт дневника и опросов (без шифрования).
    public static func plainText(_ d: LifeData) -> String {
        var s = "LIFE OS — экспорт дневника\n\n"
        let byDate = Dictionary(grouping: d.journal, by: \.date)
        let checks = Dictionary(d.checkIns.map { ($0.date, $0) }, uniquingKeysWith: { _, b in b })
        for date in Set(byDate.keys).union(checks.keys).sorted(by: >) {
            s += "=== \(date) ===\n"
            if let c = checks[date] {
                func n(_ v: Int?) -> String { v.map(String.init) ?? "—" }
                s += "Сон: \(c.sleepHours.map(Fmt.compact) ?? "—") ч, энергия \(n(c.energy)), настроение \(n(c.mood)), стресс \(n(c.stress))\n"
                if !c.wins.isBlank { s += "Победы: \(c.wins)\n" }
                if !c.lessons.isBlank { s += "Уроки: \(c.lessons)\n" }
                if !c.gratitude.isBlank { s += "Благодарность: \(c.gratitude)\n" }
            }
            for e in (byDate[date] ?? []).sorted(by: { $0.createdAt < $1.createdAt }) { s += "— \(e.text)\n" }
            s += "\n"
        }
        return s
    }
}
