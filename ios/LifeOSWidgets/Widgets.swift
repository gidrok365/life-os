import WidgetKit
import SwiftUI

// Виджеты читают только снимок из App Group (план на сегодня); базу и ключи не трогают.

private enum WColor {
    static let focus = Color(light: 0x127A50, dark: 0x79E5AE)
    static let rest = Color(light: 0x4453C9, dark: 0x8B9CF8)
    static let now = Color(light: 0x9A5B00, dark: 0xF4B860)
    static let text2 = Color(light: 0x4A5466, dark: 0xA3ACBD)
    static let surface2 = Color(light: 0xE4E8EF, dark: 0x1C2333)
    static func color(_ kind: String) -> Color {
        switch kind {
        case "task": focus
        case "pinned": now
        default: rest
        }
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { t in
            let h = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
    }
}

struct LifeEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct LifeProvider: TimelineProvider {
    func placeholder(in context: Context) -> LifeEntry { LifeEntry(date: Date(), snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (LifeEntry) -> Void) {
        completion(LifeEntry(date: Date(), snapshot: WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LifeEntry>) -> Void) {
        let snap = WidgetSnapshot.load()
        // Обновляем каждые 15 минут, чтобы «следующая задача» сдвигалась со временем.
        let now = Date()
        let entries = (0..<8).map { LifeEntry(date: now.addingTimeInterval(Double($0) * 900), snapshot: snap) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private func minutes(_ d: Date) -> Int {
    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
    return (c.hour ?? 0) * 60 + (c.minute ?? 0)
}
private func hm(_ m: Int) -> String { String(format: "%02d:%02d", min(m / 60, 23), m % 60) }
private func todayString(_ d: Date) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
}

struct EmptyWidgetText: View {
    var body: some View {
        Text("Откройте LIFE OS, чтобы увидеть план").font(.footnote).foregroundStyle(WColor.text2)
    }
}

struct PlanWidgetView: View {
    let entry: LifeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let s = entry.snapshot, s.date == todayString(entry.date) {
            let now = minutes(entry.date)
            let items = s.items.filter { ($0.end ?? 0) > now }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(s.readiness.map { "\($0)" } ?? "—").font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                    Text(s.modeTitle).font(.caption).foregroundStyle(WColor.text2).lineLimit(1)
                }
                if !s.showTasks {
                    Text("Задачи скрыты в настройках").font(.caption).foregroundStyle(WColor.text2)
                } else if items.isEmpty {
                    Text("На сегодня всё").font(.footnote).foregroundStyle(WColor.text2)
                } else {
                    ForEach(Array(items.prefix(family == .systemLarge ? 8 : 3).enumerated()), id: \.offset) { _, i in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(WColor.color(i.kind)).frame(width: 3, height: 14)
                            Text(i.start.map(hm) ?? "").font(.caption.monospacedDigit()).foregroundStyle(WColor.text2)
                            Text(i.title).font(.caption).lineLimit(1).strikethrough(i.done)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            EmptyWidgetText()
        }
    }
}

struct NextWidgetView: View {
    let entry: LifeEntry

    var body: some View {
        if let s = entry.snapshot, s.date == todayString(entry.date), s.showTasks {
            let now = minutes(entry.date)
            if let next = s.items.first(where: { ($0.kind == "task" || $0.kind == "pinned") && ($0.end ?? 0) > now && !$0.done }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((next.start ?? 0) <= now ? "Сейчас" : "Дальше в \(hm(next.start ?? 0))").font(.caption).foregroundStyle(WColor.now)
                    Text(next.title).font(.headline).lineLimit(3)
                    Spacer(minLength: 0)
                    if let e = next.end, let st = next.start { Text("\(e - st) мин").font(.caption).foregroundStyle(WColor.text2) }
                }
            } else {
                Text("Задач больше нет").font(.footnote).foregroundStyle(WColor.text2)
            }
        } else {
            EmptyWidgetText()
        }
    }
}

struct PlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LifeOSPlan", provider: LifeProvider()) { e in
            PlanWidgetView(entry: e).containerBackground(.fill.tertiary, for: .widget).widgetURL(URL(string: "lifeos://plan"))
        }
        .configurationDisplayName("План дня")
        .description("Готовность и ближайшие блоки плана.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct NextTaskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LifeOSNext", provider: LifeProvider()) { e in
            NextWidgetView(entry: e).containerBackground(.fill.tertiary, for: .widget).widgetURL(URL(string: "lifeos://plan"))
        }
        .configurationDisplayName("Следующая задача")
        .description("Что дальше по плану.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct LifeOSWidgetBundle: WidgetBundle {
    var body: some Widget {
        PlanWidget()
        NextTaskWidget()
    }
}
