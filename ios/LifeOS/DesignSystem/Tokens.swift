import SwiftUI
import UIKit

// Дизайн-система LIFE OS: «Циферблат дня». Экраны используют только эти токены и компоненты.

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    /// Цвет для светлой и тёмной темы («туман» и «ночь»).
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// Цвет несёт смысл: мята — фокус и готовность, барвинок — отдых, янтарь — «сейчас» и закреплённое время.
enum Palette {
    static let background = Color(light: 0xEEF1F5, dark: 0x0A0E17)
    static let surface = Color(light: 0xFFFFFF, dark: 0x141A26)
    static let surface2 = Color(light: 0xE4E8EF, dark: 0x1C2333)
    static let hairline = Color(light: 0xD5DBE5, dark: 0x262F42)
    static let text = Color(light: 0x10151F, dark: 0xF5F7FA)
    static let text2 = Color(light: 0x4A5466, dark: 0xA3ACBD)
    static let focus = Color(light: 0x127A50, dark: 0x79E5AE)
    static let focusSoft = Color(light: 0xD6F2E4, dark: 0x173A2C)
    static let rest = Color(light: 0x4453C9, dark: 0x8B9CF8)
    static let restSoft = Color(light: 0xE1E5FB, dark: 0x232B4D)
    static let now = Color(light: 0x9A5B00, dark: 0xF4B860)
    static let nowSoft = Color(light: 0xFBEBD0, dark: 0x3A2C14)
    static let danger = Color(light: 0xB42323, dark: 0xFF7A7A)
    static let dangerSoft = Color(light: 0xFBE1E1, dark: 0x3D1A1E)
    /// Текст на заливке акцентным цветом.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x0A0E17)
}

/// Сетка 4/8.
enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 40
    /// Поля экрана.
    static let screen: CGFloat = 20
    /// Минимальный размер касаемой области.
    static let touch: CGFloat = 44
}

/// Радиусы по иерархии.
enum Radius {
    static let hero: CGFloat = 28
    static let card: CGFloat = 20
    static let row: CGFloat = 14
    static let field: CGFloat = 12
}

/// Шесть стилей на базе Dynamic Type. Цифры — моноширинные.
enum Typo {
    static let display = Font.system(.largeTitle, design: .rounded).weight(.bold)
    static let title = Font.system(.title2, design: .rounded).weight(.semibold)
    static let headline = Font.system(.headline)
    static let body = Font.system(.body)
    static let caption = Font.system(.footnote)
    static let metric = Font.system(.title, design: .rounded).weight(.semibold).monospacedDigit()
}

/// Движение с учётом «Уменьшения движения».
enum Motion {
    static func spring(_ reduce: Bool) -> Animation? { reduce ? nil : .spring(response: 0.45, dampingFraction: 0.85) }
    static func sweep(_ reduce: Bool) -> Animation? { reduce ? nil : .easeOut(duration: 1.1) }
    static func quick(_ reduce: Bool) -> Animation? { reduce ? nil : .easeInOut(duration: 0.2) }
}

extension View {
    /// Фон экрана.
    func screenBackground() -> some View {
        background(Palette.background.ignoresSafeArea()).keyboardDoneButton().modifier(AdaptiveTitle())
    }

    /// Кнопка «Готово» над клавиатурой: многострочные поля не закрывают клавиатуру по Return.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .accessibilityIdentifier("keyboardDone")
            }
        }
    }

    /// Фон для Form/List в стиле системы.
    func formStyle() -> some View {
        scrollContentBackground(.hidden).background(Palette.background.ignoresSafeArea()).keyboardDoneButton().modifier(AdaptiveTitle())
    }

    /// Строка формы на поверхности.
    func formRow() -> some View { listRowBackground(Palette.surface) }
}

/// При размерах шрифта для доступности большой заголовок навигации обрезается («Восстановл…»),
/// поэтому переключаемся на компактный.
struct AdaptiveTitle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View {
        if size.isAccessibilitySize {
            content.navigationBarTitleDisplayMode(.inline)
        } else {
            content
        }
    }
}
