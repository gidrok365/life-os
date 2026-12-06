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

    var unfinished: [TaskItem] { model.tasksToday.filter { !$0.done } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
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
                if !unfinished.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Перенести на завтра").font(Typo.headline).foregroundStyle(Palette.text)
                            ForEach(unfinished) { t in
                                Toggle(isOn: Binding(get: { move.contains(t.id) }, set: { on in if on { move.insert(t.id) } else { move.remove(t.id) } })) {
                                    Text(t.title).font(Typo.body).foregroundStyle(Palette.text)
                                }
                                .frame(minHeight: Space.touch)
                            }
                        }
                    }
                }
                Button("Сохранить отчёт") {
                    model.saveEvening(c, options: .init(moveUnfinishedIds: move, focusAsTask: focusAsTask, lessonsToMemory: lessonsToMemory))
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
            move = Set(unfinished.map(\.id))
        }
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
