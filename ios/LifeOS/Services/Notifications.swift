import Foundation
import UserNotifications
import LifeOSCore

/// Локальные уведомления. Текст нейтральный: на экране блокировки нет личных данных.
enum Reminders {
    static var center: UNUserNotificationCenter { .current() }

    static func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func status() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    private static func content(_ body: String) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = "LIFE OS"
        c.body = body
        c.sound = .default
        // Скрываем подробности в превью на заблокированном экране.
        c.threadIdentifier = "lifeos"
        return c
    }

    /// Полная пересборка расписания по настройкам и принятому плану.
    static func reschedule(settings s: AppSettings, tasksToday: [TaskItem], today: String, nowMin: Int) async {
        center.removeAllPendingNotificationRequests()
        let st = await status()
        guard st == .authorized || st == .provisional else { return }

        for r in ReminderType.allCases where r != .taskStart && s.isOn(r) {
            let m = s.time(r)
            if s.isQuiet(m) { continue }
            var dc = DateComponents()
            dc.hour = m / 60
            dc.minute = m % 60
            if r == .weekly { dc.weekday = 1 } // воскресенье
            let req = UNNotificationRequest(identifier: "lifeos.\(r.rawValue)", content: content(r.notificationBody),
                                            trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true))
            try? await center.add(req)
        }

        if s.isOn(.taskStart) {
            for t in tasksToday where !t.done {
                guard let start = t.startMin, start > nowMin, !s.isQuiet(start), let date = Days.date(today, minutes: start) else { continue }
                let dc = Days.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                let req = UNNotificationRequest(identifier: "lifeos.task.\(t.id)", content: content(ReminderType.taskStart.notificationBody),
                                                trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false))
                try? await center.add(req)
            }
        }
    }

    static func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }
}
