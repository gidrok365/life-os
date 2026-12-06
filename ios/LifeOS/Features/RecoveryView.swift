import SwiftUI
import LifeOSCore

/// Трекер восстановления: счётчик дней, тяга, срыв, триггеры, симптомы.
/// Опасные симптомы → баннер 112 / 116 123 поверх всего.
struct RecoveryView: View {
    @Environment(AppModel.self) private var model
    @State private var log = RecoveryLog(date: "")
    @State private var loaded = false
    @State private var startDate = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if !model.settings.recoveryEnabled {
                    EmptyState(systemImage: "leaf", title: "Трекер восстановления выключен",
                               message: "Помогает отказаться от привычки: счётчик дней, тяга, триггеры. Данные считаются чувствительными и не уходят в облачный ИИ без отдельного согласия.",
                               actionTitle: "Включить") {
                        model.updateSettings { $0.recoveryEnabled = true; if $0.recoveryStart.isEmpty { $0.recoveryStart = model.today } }
                    }
                    .accessibilityIdentifier("enableRecovery")
                } else {
                    content
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Восстановление")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            log = model.data.recoveryLog(model.today) ?? RecoveryLog(date: model.today)
            startDate = Days.parse(model.settings.recoveryStart) ?? Date()
        }
    }

    var currentAlert: SafetyAlert? { Safety.checkSymptoms(log.symptomCodes) ?? Safety.checkText(log.note) }

    @ViewBuilder var content: some View {
        if let alert = currentAlert { SafetyBanner(alert: alert) }

        Card(level: .hero, padding: Space.l) {
            HStack(spacing: Space.l) {
                ZStack {
                    RingGauge(value: Double(min(model.recoveryDays ?? 0, 30)) / 30, color: Palette.rest, lineWidth: 10)
                    Text("\(model.recoveryDays ?? 0)").font(Typo.metric).foregroundStyle(Palette.text)
                }
                .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("дней без «\(model.settings.recoveryLabel.lowercased())»").font(Typo.headline).foregroundStyle(Palette.text)
                    Text("Кольцо заполняется за 30 дней. Срыв — не конец пути: счётчик начнётся заново, история останется.")
                        .font(Typo.caption).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)

        Card {
            VStack(alignment: .leading, spacing: Space.l) {
                ScaleSlider(title: "Тяга сегодня", value: $log.craving, low: "нет", high: "очень сильная", range: 0...10, color: Palette.rest, identifier: "recoveryCraving")
                Toggle("Был срыв", isOn: $log.lapse).font(Typo.body).accessibilityIdentifier("lapse")
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Триггеры").font(Typo.headline).foregroundStyle(Palette.text)
                    FieldBox { TextField("Что вызвало тягу: усталость, компания, стресс…", text: $log.triggers, axis: .vertical).lineLimit(1...4) }
                }
            }
        }

        Card {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Симптомы").font(Typo.headline).foregroundStyle(Palette.text)
                Text("Красным отмечены опасные — при них нужна медицинская помощь.").font(Typo.caption).foregroundStyle(Palette.text2)
                FlowLayout(spacing: Space.xs) {
                    ForEach(Safety.symptoms, id: \.code) { s in
                        let on = log.symptomCodes.contains(s.code)
                        Chip(title: s.title, selected: on, color: s.danger ? Palette.danger : Palette.rest,
                             systemImage: s.danger ? "exclamationmark.triangle" : nil) { toggle(s.code) }
                            .accessibilityIdentifier("symptom-\(s.code)")
                    }
                }
                FieldBox { TextField("Заметка", text: $log.note, axis: .vertical).lineLimit(1...4) }
            }
        }

        Button("Сохранить день") {
            var l = log
            l.date = model.today
            model.write("День отмечен") { try $0.save(l) }
        }
        .buttonStyle(PrimaryButtonStyle(color: Palette.rest))
        .accessibilityIdentifier("saveRecovery")

        Card {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Настройка").font(Typo.headline).foregroundStyle(Palette.text)
                FieldBox {
                    TextField("От чего отказываетесь", text: Binding(get: { model.settings.recoveryLabel }, set: { v in model.updateSettings { $0.recoveryLabel = v } }))
                }
                DatePicker("Начало", selection: $startDate, in: ...Date(), displayedComponents: .date)
                    .environment(\.locale, Days.ru)
                    .onChange(of: startDate) { _, d in model.updateSettings { $0.recoveryStart = Days.string(d) } }
                Button("Выключить трекер", role: .destructive) { model.updateSettings { $0.recoveryEnabled = false } }
                    .frame(minHeight: Space.touch)
            }
        }

        let history = model.data.recovery.suffix(14).reversed()
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                SectionHeader(title: "Последние дни")
                ForEach(Array(history), id: \.date) { r in
                    HStack {
                        Text(Days.short(r.date)).font(Typo.body.monospacedDigit()).foregroundStyle(Palette.text2)
                        Text(r.lapse ? "срыв" : "без срыва").font(Typo.body).foregroundStyle(r.lapse ? Palette.danger : Palette.text)
                        Spacer()
                        Text(r.craving.map { "тяга \($0)" } ?? "тяга —").font(Typo.caption).foregroundStyle(Palette.text2)
                    }
                    .frame(minHeight: 32)
                }
            }
        }
    }

    func toggle(_ code: String) {
        var codes = log.symptomCodes
        if let i = codes.firstIndex(of: code) { codes.remove(at: i) } else { codes.append(code) }
        log.symptoms = codes.joined(separator: ",")
    }
}
