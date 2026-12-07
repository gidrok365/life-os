import SwiftUI
import LifeOSCore

/// Утренний опрос. Нетронутые шкалы = «нет данных»: значения не подставляются.
struct CheckInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var c = CheckIn(date: "")
    @State private var craving: Int?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Минута на себя: отметьте только то, что знаете. Пустое останется «нет данных».")
                    .font(Typo.body).foregroundStyle(Palette.text2)
                Card {
                    VStack(alignment: .leading, spacing: Space.l) {
                        OptionalStepper(title: "Сон", value: $c.sleepHours, identifier: "sleepHours")
                        if c.sleepHours == nil, let h = healthSleep {
                            Text("Из «\(HealthSource.title(h.source))»: \(String(format: "%.1f", h.value)) ч — учтено в плане. Укажите своё, если не так.")
                                .font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                        }
                        ScaleSlider(title: "Качество сна", value: $c.sleepQuality, identifier: "sleepQuality")
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: Space.l) {
                        ScaleSlider(title: "Энергия", value: $c.energy, low: "нет сил", high: "полон сил", identifier: "energy")
                        ScaleSlider(title: "Настроение", value: $c.mood, identifier: "mood")
                        ScaleSlider(title: "Стресс", value: $c.stress, low: "спокойно", high: "очень высокий", color: Palette.now, identifier: "stress")
                        ScaleSlider(title: "Фокус", value: $c.focus, low: "рассеян", high: "собран", identifier: "focus")
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        OptionalStepper(title: "Свободно для задач сегодня", value: freeHours, step: 0.5, range: 0...16, start: 4, identifier: "availableHours")
                        Text("План не возьмёт больше этого времени. Пусто — считаем по вашему дню.")
                            .font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if model.settings.recoveryEnabled {
                    Card {
                        ScaleSlider(title: "Тяга (\(model.settings.recoveryLabel.lowercased()))", value: $craving, low: "нет", high: "очень сильная",
                                    range: 0...10, color: Palette.rest, identifier: "craving")
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Намерение на день").font(Typo.headline).foregroundStyle(Palette.text)
                        FieldBox {
                            TextField("Например: спокойно закрыть главное до обеда", text: $c.morningIntention, axis: .vertical)
                                .lineLimit(2...5)
                                .accessibilityIdentifier("intention")
                        }
                    }
                }
                Button("Сохранить опрос") { save() }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("saveMorning")
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("Утренний опрос")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            c = model.checkInToday ?? CheckIn(date: model.today)
            craving = model.data.recoveryLog(model.today)?.craving
        }
    }

    var healthSleep: HealthMetric? {
        model.data.healthMetrics(for: model.today).first { $0.type == HealthType.sleepHours.rawValue }
    }

    var freeHours: Binding<Double?> {
        Binding(get: { c.availableMin.map { Double($0) / 60 } },
                set: { c.availableMin = $0.map { Int(($0 * 60).rounded()) } })
    }

    func save() {
        model.saveMorning(c)
        if model.settings.recoveryEnabled, craving != nil || model.data.recoveryLog(model.today) != nil {
            var r = model.data.recoveryLog(model.today) ?? RecoveryLog(date: model.today)
            r.craving = craving
            model.write { try $0.save(r) }
        }
        dismiss()
    }
}

/// Вечерний отчёт: оценка дня, победы, уроки (в память), благодарность, фокус завтра, перенос невыполненного.
struct EveningView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var c = CheckIn(date: "")
    @State private var move: Set<Int64> = []
    @State private var focusAsTask = true
    @State private var lessonsToMemory = true
    @State private var loaded = false
    @State private var weeklyAdds: [Int64: [Int64: Double]] = [:]
    @State private var metricValues: [Int64: Double] = [:]

    var unfinished: [TaskItem] { model.tasksToday.filter { !$0.done } }
    var done: Int { model.tasksToday.filter(\.done).count }
    var goals: [Goal] { model.data.goals.filter { !$0.archived } }
    var manualGoals: [Goal] { goals.filter { $0.weekly.contains { $0.auto == .manual } } }
    var metricGoals: [Goal] { goals.filter { $0.metric != nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Card(tint: Palette.restSoft) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Итог дня").font(Typo.headline).foregroundStyle(Palette.text)
                        Text(model.tasksToday.isEmpty ? "Задач на сегодня не было." : "Сделано \(done) из \(model.tasksToday.count).")
                            .font(Typo.body).foregroundStyle(Palette.text)
                        Text(tomorrowNote).font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityIdentifier("dayResult")
                Card {
                    VStack(alignment: .leading, spacing: Space.l) {
                        ScaleSlider(title: "Оценка дня", value: $c.dayRating, color: Palette.rest, identifier: "dayRating")
                        ScaleSlider(title: "Настроение вечером", value: $c.eveningMood, color: Palette.rest, identifier: "eveningMood")
                        ScaleSlider(title: "Энергия вечером", value: $c.eveningEnergy, low: "нет сил", high: "полон сил", color: Palette.rest, identifier: "eveningEnergy")
                    }
                }
                textCard("Что получилось", "Победы дня, даже маленькие", $c.wins, "wins")
                VStack(alignment: .leading, spacing: Space.xs) {
                    textCard("Урок дня", "Что сделаю иначе", $c.lessons, "lessons")
                    Toggle("Сохранить урок в память", isOn: $lessonsToMemory).font(Typo.body).padding(.horizontal, Space.xxs)
                }
                textCard("Благодарность", "За что сегодня благодарны", $c.gratitude, "gratitude")
                VStack(alignment: .leading, spacing: Space.xs) {
                    textCard("Фокус завтра", "Одна главная задача", $c.tomorrowFocus, "tomorrowFocus")
                    Toggle("Сделать главной задачей на завтра", isOn: $focusAsTask).font(Typo.body).padding(.horizontal, Space.xxs)
                }
                if !manualGoals.isEmpty || !metricGoals.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Прогресс по целям").font(Typo.headline).foregroundStyle(Palette.text)
                            ForEach(manualGoals) { g in
                                ForEach(g.weekly.filter { $0.auto == .manual }) { w in
                                    OptionalStepper(title: "\(g.title): \(w.title)",
                                                    value: Binding(get: { weeklyAdds[g.id]?[w.id] },
                                                                   set: { weeklyAdds[g.id, default: [:]][w.id] = $0 }),
                                                    step: 1, range: 0...100, start: 1, unit: "сегодня")
                                }
                            }
                            ForEach(metricGoals) { g in
                                if let m = g.metric {
                                    OptionalStepper(title: "\(g.title): \(m.name)",
                                                    value: Binding(get: { metricValues[g.id] }, set: { metricValues[g.id] = $0 }),
                                                    step: Self.step(m.target ?? 10), range: 0...max((m.target ?? 10) * 3, 1), start: m.current ?? 0,
                                                    unit: m.unit)
                                }
                            }
                            Text("Пусто — не менялось. Шаги, сон и тренировки считаются сами из «Здоровья».")
                                .font(Typo.caption).foregroundStyle(Palette.text2)
                        }
                    }
                }
                if !unfinished.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Перенести на завтра").font(Typo.headline).foregroundStyle(Palette.text)
                            ForEach(unfinished) { t in
                                Toggle(isOn: Binding(get: { move.contains(t.id) }, set: { on in if on { move.insert(t.id) } else { move.remove(t.id) } })) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.title).font(Typo.body).foregroundStyle(Palette.text)
                                        if t.action != nil {
                                            Text("ежедневное — завтра создастся заново").font(Typo.caption).foregroundStyle(Palette.text2)
                                        }
                                    }
                                }
                                .frame(minHeight: Space.touch)
                            }
                        }
                    }
                }
                Button("Сохранить отчёт") {
                    let adds = weeklyAdds.mapValues { $0.filter { $0.value > 0 } }.filter { !$0.value.isEmpty }
                    model.saveEvening(c, options: .init(moveUnfinishedIds: move, focusAsTask: focusAsTask, lessonsToMemory: lessonsToMemory,
                                                        weeklyAdds: adds, metricValues: metricValues))
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(color: Palette.rest))
                .accessibilityIdentifier("saveEvening")
            }
            .padding(Space.screen)
        }
        .screenBackground()
        .navigationTitle("Вечерний отчёт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            c = model.checkInToday ?? CheckIn(date: model.today)
            move = Set(unfinished.filter { $0.action == nil }.map(\.id))
        }
    }

    var tomorrowNote: String {
        let planned = model.tasksToday.count
        if planned >= 3 && Double(done) / Double(planned) < 0.5 {
            return "Завтра план будет немного легче: сегодня получилось меньше половины — это нормально, подстроимся."
        }
        return "Завтра план учтёт сон, пульс и сегодняшний итог."
    }

    static func step(_ target: Double) -> Double {
        target >= 1000 ? 100 : target >= 100 ? 5 : target >= 10 ? 1 : 0.5
    }

    func textCard(_ title: String, _ prompt: String, _ text: Binding<String>, _ id: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(Typo.headline).foregroundStyle(Palette.text)
                FieldBox {
                    TextField(prompt, text: text, axis: .vertical).lineLimit(1...5).accessibilityIdentifier(id)
                }
            }
        }
    }
}
