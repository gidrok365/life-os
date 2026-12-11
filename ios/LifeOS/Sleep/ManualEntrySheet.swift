import SwiftUI
import LifeOSCore

/// Ручной ввод ночи.
struct ManualEntrySheet: View {
    @EnvironmentObject private var model: SleepModel
    @Environment(\.dismiss) private var dismiss

    @State private var bedtime: Date = ManualEntrySheet.defaultTime(hour: 23, dayOffset: -1)
    @State private var wake: Date = ManualEntrySheet.defaultTime(hour: 7, dayOffset: 0)
    @State private var rateQuality = false
    @State private var quality = 7.0
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Отбой", selection: $bedtime)
                    DatePicker("Подъём", selection: $wake)
                } footer: {
                    Text("Сон: \(SleepFormat.duration(max(0, wake.timeIntervalSince(bedtime))))")
                }
                Section {
                    Toggle("Оценить качество", isOn: $rateQuality)
                    if rateQuality {
                        VStack(alignment: .leading) {
                            Text("Качество: \(Int(quality)) из 10").monospacedDigit()
                            Slider(value: $quality, in: 1...10, step: 1)
                                .accessibilityValue("\(Int(quality)) из 10")
                        }
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(Theme.Palette.warning) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Palette.background)
            .navigationTitle("Ночь вручную")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить", action: save).accessibilityIdentifier("saveManual")
                }
            }
        }
    }

    private func save() {
        let length = wake.timeIntervalSince(bedtime)
        guard length > 0 else { error = "Подъём должен быть позже отбоя."; return }
        guard length <= 16 * 3600 else { error = "Ночь длиннее 16 часов — проверьте даты."; return }
        guard wake <= Date().addingTimeInterval(5 * 60) else { error = "Подъём не может быть в будущем."; return }
        do {
            try model.saveManual(bedtime: bedtime, wake: wake, quality: rateQuality ? Int(quality) : nil)
            dismiss()
        } catch {
            self.error = "Не удалось сохранить ночь."
        }
    }

    static func defaultTime(hour: Int, dayOffset: Int) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date())) ?? Date()
        let date = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? Date()
        return min(date, Date())
    }
}

/// Подробности ночи.
struct NightDetailSheet: View {
    @EnvironmentObject private var model: SleepModel
    @Environment(\.dismiss) private var dismiss
    let night: SleepNight
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    LastNightCard(night: night, calendar: model.calendar)
                    Card {
                        row("Время в постели", SleepFormat.duration(night.timeInBed))
                        row("Сон", night.inBedOnly ? "нет данных" : SleepFormat.duration(night.asleep))
                        if let awake = night.stages[.awake] { row("Пробуждения", SleepFormat.duration(awake)) }
                        row("Источник", night.source)
                    }
                    if night.isManual {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Удалить ночь", systemImage: "trash")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(Theme.Space.m)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle(SleepFormat.nightTitle(night.id, calendar: model.calendar))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .confirmationDialog("Удалить эту ночь?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    try? model.deleteManual(id: night.id)
                    dismiss()
                }
            }
        }
        .presentationDetents([.large])
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.Palette.textSecondary)
            Spacer()
            Text(value).foregroundStyle(Theme.Palette.text).monospacedDigit()
        }
        .font(Theme.Typography.body)
        .frame(minHeight: Theme.minTap)
    }
}
