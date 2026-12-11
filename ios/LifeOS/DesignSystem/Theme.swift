import SwiftUI
import UIKit

/// Токены дизайна LIFE OS. Экраны берут цвета, отступы, радиусы и шрифты только отсюда.
enum Theme {
    // MARK: Цвета (тёмная / светлая)

    enum Palette {
        static let background = dynamic(dark: 0x0B0D12, light: 0xF3F4F7)
        static let surface = dynamic(dark: 0x151922, light: 0xFFFFFF)
        static let surfaceRaised = dynamic(dark: 0x1D2230, light: 0xECEEF3)
        static let hairline = dynamic(dark: 0x262C3A, light: 0xDDE1E8)
        static let text = dynamic(dark: 0xF5F7FA, light: 0x10131A)
        static let textSecondary = dynamic(dark: 0x9AA3B5, light: 0x535B6B)
        /// Основной акцент: сон, прогресс.
        static let primary = dynamic(dark: 0x79E5AE, light: 0x13865A)
        /// Вторичный: глубокий сон, отбой.
        static let secondary = dynamic(dark: 0x8B9CF8, light: 0x4352C9)
        static let warning = dynamic(dark: 0xF4B860, light: 0x9A5B00)
        static let rem = dynamic(dark: 0xE38BD6, light: 0xA33A93)
        static let awake = dynamic(dark: 0x5B6476, light: 0xA7AEBB)
        /// Текст на кнопке с фоном `primary`.
        static let onPrimary = dynamic(dark: 0x0B0D12, light: 0xFFFFFF)

        private static func dynamic(dark: UInt32, light: UInt32) -> Color {
            Color(UIColor { traits in
                UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
            })
        }
    }

    // MARK: Отступы (сетка 4/8)

    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 40
    }

    enum Radius {
        static let chip: CGFloat = 10
        static let control: CGFloat = 14
        static let card: CGFloat = 24
    }

    /// Минимальный размер касаемого элемента.
    static let minTap: CGFloat = 44

    // MARK: Типографика (Dynamic Type)

    enum Typography {
        static let screenTitle = Font.system(.largeTitle, design: .rounded).weight(.bold)
        static let sectionTitle = Font.system(.title3, design: .rounded).weight(.semibold)
        static let metricHero = Font.system(.largeTitle, design: .rounded).weight(.semibold).monospacedDigit()
        static let metric = Font.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()
        static let body = Font.system(.body)
        static let caption = Font.system(.footnote).weight(.medium)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Форматирование чисел и дат для раздела «Сон» (русский язык).
enum SleepFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) мин" }
        if m == 0 { return "\(h) ч" }
        return "\(h) ч \(m) мин"
    }

    static func hours(_ seconds: TimeInterval) -> String {
        String(format: "%.1f", seconds / 3600).replacingOccurrences(of: ".", with: ",")
    }

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    /// "чт, 10 дек." для id ночи "2026-12-10".
    static func nightTitle(_ id: String, calendar: Calendar) -> String {
        guard let date = date(fromId: id, calendar: calendar) else { return id }
        return dayFormatter.string(from: date)
    }

    static func shortDay(_ id: String, calendar: Calendar) -> String {
        guard let date = date(fromId: id, calendar: calendar) else { return id }
        return String(calendar.component(.day, from: date))
    }

    static func date(fromId id: String, calendar: Calendar) -> Date? {
        let p = id.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    static func todayTitle() -> String { longDayFormatter.string(from: Date()).capitalizedFirst }

    private static let ru = Locale(identifier: "ru_RU")
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = ru; f.dateFormat = "HH:mm"; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = ru; f.dateFormat = "EE, d MMM"; return f
    }()
    private static let longDayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = ru; f.dateFormat = "EEEE, d MMMM"; return f
    }()
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
