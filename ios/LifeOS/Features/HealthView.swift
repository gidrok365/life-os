import SwiftUI
import LifeOSCore

/// Здоровье: Apple Health (только чтение, если доступен в этой сборке) и ручной ввод. Без демо-данных.
struct HealthView: View {
    @Environment(AppModel.self) private var model
    @State private var status = ""
    @State private var type: HealthType = .weight
    @State private var value = ""
    @State private var date = Date()

    var today: [HealthMetric] { model.data.health.filter { $0.date == model.today } }
    var recent: [HealthMetric] { Array(model.data.health.filter { $0.date != model.today }.suffix(30).reversed()) }

    var body: some View {
        Form {
            Section {
                Toggle("Читать данные из Apple Health", isOn: Binding(get: { model.settings.healthKitEnabled }, set: { on in
                    if on {
                        Task {
                            if let err = await HealthService.requestAccess() { status = err; model.updateSettings { $0.healthKitEnabled = false } }
                            else { model.updateSettings { $0.healthKitEnabled = true }; status = "Доступ запрошен. Если данные не появились, проверьте разрешения в приложении «Здоровье»."; await model.syncHealth() }
                        }
                    } else { model.updateSettings { $0.healthKitEnabled = false } }
                }))
                if model.settings.healthKitEnabled {
                    Button("Обновить из Apple Health") { Task { await model.syncHealth(); status = "Обновлено." } }
                }
                if !status.isEmpty { Text(status).font(Typo.caption).foregroundStyle(Palette.text2) }
            } header: { Text("Apple Health") } footer: {
                Text("Только чтение: шаги, сон, пульс, пульс в покое, HRV, вес, тренировки, калории. Значения, которые вы ввели вручную, не перезаписываются.")
            }
            .formRow()

            Section("Сегодня") {
                if today.isEmpty { Text("Данных за сегодня нет.").foregroundStyle(Palette.text2) }
                ForEach(today, id: \.type) { m in metricRow(m) }
            }.formRow()

            Section {
                Picker("Показатель", selection: $type) {
                    ForEach(HealthType.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("Значение", text: $value).keyboardType(.decimalPad)
                DatePicker("Дата", selection: $date, in: ...Date(), displayedComponents: .date).environment(\.locale, Days.ru)
                Button("Сохранить") {
                    guard let v = Double(value.replacingOccurrences(of: ",", with: ".")), v >= 0 else { model.show("Введите число"); return }
                    let m = HealthMetric(date: Days.string(date), type: type.rawValue, value: v, source: "MANUAL")
                    model.write("Сохранено") { try $0.save(m) }
                    value = ""
                }
            } header: { Text("Ручной ввод") }
            .formRow()

            if !recent.isEmpty {
                Section("Ранее") { ForEach(recent, id: \.self) { m in metricRow(m, showDate: true) } }.formRow()
            }
        }
        .formStyle()
        .navigationTitle("Здоровье")
    }

    func metricRow(_ m: HealthMetric, showDate: Bool = false) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(HealthType(rawValue: m.type)?.title ?? m.type)
                Text((showDate ? Days.short(m.date) + ", " : "") + (m.source == "MANUAL" ? "вручную" : "Apple Health")).font(Typo.caption).foregroundStyle(Palette.text2)
            }
            Spacer()
            Text(Fmt.compact(m.value)).font(Typo.body.monospacedDigit().weight(.semibold))
        }
        .swipeActions {
            Button("Удалить", role: .destructive) { model.write { try $0.deleteHealth(date: m.date, type: m.type) } }
        }
    }
}
