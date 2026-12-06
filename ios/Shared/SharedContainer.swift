import Foundation

/// Общий контейнер App Group для виджетов и Share Extension.
/// SideStore/AltStore при подписи бесплатным Apple ID меняют идентификатор группы
/// и записывают настоящий в Info.plist (ключ `ALTAppGroups`) — читаем его первым.
enum SharedContainer {
    static let defaultGroup = "group.com.lifeos.personal"

    static var groupId: String {
        (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.first ?? defaultGroup
    }

    /// nil — App Groups недоступны (основная сборка или подпись без группы).
    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)
    }

    static var snapshotURL: URL? { url?.appendingPathComponent("widget-snapshot.json") }
    static var inboxURL: URL? { url?.appendingPathComponent("share-inbox.json") }
}

/// Минимальный снимок для виджетов: только то, что пользователь разрешил показывать.
struct WidgetSnapshot: Codable, Sendable {
    struct Item: Codable, Sendable, Hashable {
        var title: String
        var start: Int?
        var end: Int?
        var kind: String
        var done: Bool
    }
    var date: String
    var readiness: Int?
    var modeTitle: String
    var showTasks: Bool
    var items: [Item]
    var updatedAt: Date

    static func load() -> WidgetSnapshot? {
        guard let u = SharedContainer.snapshotURL, let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }

    func save() {
        guard let u = SharedContainer.snapshotURL, let d = try? JSONEncoder().encode(self) else { return }
        // Виджет должен читать снимок и при заблокированном экране после первой разблокировки.
        try? d.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Текст/ссылки, переданные через «Поделиться», ждут переноса в дневник.
struct SharedInboxItem: Codable, Sendable {
    var text: String
    var createdAt: Date
}

enum SharedInbox {
    static func append(_ text: String) {
        guard let u = SharedContainer.inboxURL else { return }
        var items = (try? JSONDecoder().decode([SharedInboxItem].self, from: Data(contentsOf: u))) ?? []
        items.append(SharedInboxItem(text: text, createdAt: Date()))
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: u, options: [.atomic, .completeFileProtection]) }
    }

    static func drain() -> [SharedInboxItem] {
        guard let u = SharedContainer.inboxURL, let d = try? Data(contentsOf: u),
              let items = try? JSONDecoder().decode([SharedInboxItem].self, from: d) else { return [] }
        try? FileManager.default.removeItem(at: u)
        return items
    }
}
