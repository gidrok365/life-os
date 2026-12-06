import SwiftUI
import LifeOSCore

/// Первый запуск: идея, дисклеймер (не медицинское приложение), имя и рабочий день, уведомления.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step = 0
    @State private var name = ""
    @State private var accepted = false
    @State private var start = 9 * 60
    @State private var end = 19 * 60

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    switch step {
                    case 0: welcome
                    case 1: disclaimer
                    default: profile
                    }
                }
                .padding(Space.screen)
            }
            footer
        }
        .screenBackground()
    }

    var welcome: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            DayDial(readiness: 72, mode: .normal,
                    blocks: [PlanBlock(start: 540, end: 630, kind: .task, title: ""), PlanBlock(start: 640, end: 700, kind: .task, title: ""),
                             PlanBlock(start: 780, end: 840, kind: .lunch, title: ""), PlanBlock(start: 900, end: 930, kind: .pinned, title: ""),
                             PlanBlock(start: 940, end: 1060, kind: .task, title: "")],
                    nowMin: 610, size: 220)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            Text("Ваш день на одном циферблате").font(Typo.display).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("Утром — короткий опрос. По нему LIFE OS оценит готовность и разложит задачи по дню: сложное — на пик энергии, паузы — вовремя. Вечером — две минуты на итоги.")
                .font(Typo.body).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
            Label("Всё хранится на iPhone в зашифрованном виде и работает без интернета.", systemImage: "lock.shield")
                .font(Typo.body).foregroundStyle(Palette.text)
        }
    }

    var disclaimer: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Image(systemName: "cross.case").font(.system(size: 40)).foregroundStyle(Palette.danger).accessibilityHidden(true)
            Text("Это не медицинское приложение").font(Typo.display).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("LIFE OS помогает планировать день и замечать закономерности. Оно не ставит диагнозы и не заменяет врача или психолога.")
                .font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            Card(tint: Palette.dangerSoft) {
                Text("При опасных симптомах (судороги, галлюцинации, боль в груди, спутанность сознания) или мыслях причинить себе вред звоните 112. В Польше кризисная линия — 116 123. Медицинская помощь важнее любых планов.")
                    .font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Я понимаю", isOn: $accepted).font(Typo.headline).accessibilityIdentifier("acceptDisclaimer")
        }
    }

    var profile: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Пара настроек").font(Typo.display).foregroundStyle(Palette.text)
            Card {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Как к вам обращаться").font(Typo.headline).foregroundStyle(Palette.text)
                    FieldBox { TextField("Имя (необязательно)", text: $name).accessibilityIdentifier("onboardingName") }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Рабочий день").font(Typo.headline).foregroundStyle(Palette.text)
                    MinutePicker(title: "Начало", minutes: start) { start = $0 }
                    MinutePicker(title: "Конец", minutes: end) { end = $0 }
                }
            }
            Text("Напоминания об утреннем опросе, перерывах и вечернем отчёте можно настроить позже. Сейчас iOS спросит разрешение на уведомления.")
                .font(Typo.caption).foregroundStyle(Palette.text2)
        }
    }

    var footer: some View {
        HStack(spacing: Space.s) {
            if step > 0 {
                Button("Назад") { step -= 1 }.buttonStyle(.secondary).frame(maxWidth: 120)
            }
            Button(step < 2 ? "Дальше" : "Начать") { next() }
                .buttonStyle(.primary)
                .disabled(step == 1 && !accepted)
                .accessibilityIdentifier("onboardingNext")
        }
        .padding(Space.screen)
        .background(Palette.background)
    }

    func next() {
        if step < 2 { step += 1; return }
        model.updateSettings {
            $0.userName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            $0.dayStartMin = start
            $0.dayEndMin = max(end, start + 60)
            $0.disclaimerAccepted = true
            $0.onboardingDone = true
        }
        Task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uitest-reset") { return }
            #endif
            _ = await Reminders.requestPermission()
            model.rescheduleNotifications()
        }
    }
}
