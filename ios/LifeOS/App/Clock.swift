import Foundation
import LifeOSCore

/// Текущее время в минутах. В UI-тестах может быть зафиксировано для воспроизводимых скриншотов.
enum Clock {
    nonisolated(unsafe) static var overrideMin: Int?
    static func nowMin() -> Int { overrideMin ?? Days.nowMin() }
}
