import SwiftUI
import LifeOSCore

/// Цвета фаз сна. Отдых — барвинок, как во всём приложении.
enum SleepPalette {
    static let deep = Palette.rest
    static let core = Palette.focus
    static let rem = Color(light: 0xA33A93, dark: 0xE38BD6)
    static let awake = Color(light: 0xA7AEBB, dark: 0x5B6476)
}

/// Кольцо ночи: доля от цели сна, с прорисовкой при появлении.
struct NightRing<Center: View>: View {
    var progress: Double
    var tint: Color = Palette.focus
    var lineWidth: CGFloat = 14
    @ViewBuilder var center: Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(Palette.surface2, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, shown)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .onAppear { withAnimation(Motion.sweep(reduceMotion)) { shown = progress } }
        .onChange(of: progress) { _, v in withAnimation(Motion.sweep(reduceMotion)) { shown = v } }
    }
}

/// Полоса фаз сна с легендой.
struct StageBar: View {
    struct Segment: Identifiable {
        let id: String
        let title: String
        let seconds: TimeInterval
        let color: Color
    }

    let segments: [Segment]

    var body: some View {
        let total = max(1, segments.map(\.seconds).reduce(0, +))
        VStack(alignment: .leading, spacing: Space.s) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(segments) { s in
                        Rectangle().fill(s.color)
                            .frame(width: max(2, (geo.size.width - CGFloat(max(0, segments.count - 1)) * 2) * s.seconds / total))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            .accessibilityHidden(true)
            FlowLayout(spacing: Space.s) {
                ForEach(segments) { s in
                    HStack(spacing: Space.xs) {
                        Circle().fill(s.color).frame(width: 8, height: 8)
                        Text("\(s.title) \(SleepFormat.duration(s.seconds))")
                            .font(Typo.caption).foregroundStyle(Palette.text2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    static func segments(for night: SleepNight) -> [Segment]? {
        guard [.deep, .core, .rem].contains(where: { (night.stages[$0] ?? 0) > 0 }) else { return nil }
        let order: [(SleepStage, String, Color)] = [
            (.deep, "Глубокий", SleepPalette.deep), (.core, "Лёгкий", SleepPalette.core),
            (.rem, "REM", SleepPalette.rem), (.awake, "Пробуждения", SleepPalette.awake),
        ]
        return order.compactMap { stage, title, color in
            guard let s = night.stages[stage], s > 0 else { return nil }
            return Segment(id: stage.rawValue, title: title, seconds: s, color: color)
        }
    }
}

/// Форматирование для раздела «Сон».
enum SleepFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) мин" }
        if m == 0 { return "\(h) ч" }
        return "\(h) ч \(m) мин"
    }

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    static func date(fromId id: String) -> Date? {
        let p = id.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Days.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// «чт, 10 дек.»
    static func nightTitle(_ id: String) -> String {
        guard let d = date(fromId: id) else { return id }
        return dayFormatter.string(from: d)
    }

    nonisolated(unsafe) private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.calendar = Days.calendar
        f.timeZone = Days.calendar.timeZone; f.dateFormat = "HH:mm"; return f
    }()
    nonisolated(unsafe) private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.calendar = Days.calendar
        f.timeZone = Days.calendar.timeZone; f.dateFormat = "EE, d MMM"; return f
    }()
}
